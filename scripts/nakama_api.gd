extends Node
## Autoload: Nakama REST + WebSocket (matchmaker, authoritative match).

signal session_ready
signal session_failed(message: String)
signal socket_connected
signal socket_failed(message: String)
signal pvp_matched(match)
signal pvp_match_ready(player_count: int)
signal pvp_opponent_board(board: Dictionary)
signal pvp_battle_result(result: Dictionary, turn: int)

const DEFAULT_HOST := "127.0.0.1"
const DEFAULT_PORT := 7350
const DEFAULT_SERVER_KEY := "defaultkey"
const DEVICE_ID_PATH := "user://nakama_device_id.txt"

const OP_COMMIT_BOARD := 1
const OP_BATTLE_RESULT := 2
const OP_OPPONENT_BOARD := 3
const OP_MATCH_READY := 4

var host: String = DEFAULT_HOST
var port: int = DEFAULT_PORT
var server_key: String = DEFAULT_SERVER_KEY
var use_ssl: bool = false

var _nakama_core
var _client
var _session
var _socket
var _device_id: String = ""
var _matchmaker_ticket: String = ""
var _pvp_match
var _pvp_players_in_match: int = 0
var _pvp_match_ready_server: bool = false
var _rpc_busy: bool = false


func _ready() -> void:
	_device_id = _load_or_create_device_id()
	_nakama_core = get_node("/root/Nakama")
	var scheme := "https" if use_ssl else "http"
	_client = _nakama_core.create_client(server_key, host, port, scheme, 15)


func is_authenticated() -> bool:
	return _session != null and _session.valid and not _session.expired


func is_socket_connected() -> bool:
	return _socket != null and _socket.is_connected_to_host()


func is_pvp_match_ready() -> bool:
	return _pvp_match_ready_server


func get_user_id() -> String:
	if _session == null:
		return ""
	return _session.user_id


func get_pvp_match_id() -> String:
	if _pvp_match == null:
		return ""
	return _pvp_match.match_id


func ensure_session() -> bool:
	if is_authenticated():
		return true
	var sess = await _client.authenticate_device_async(_device_id, null, true)
	if sess == null or sess.is_exception() or not sess.valid:
		var msg := "authenticate failed"
		if sess != null and sess.is_exception():
			msg = str(sess.get_exception())
		session_failed.emit(msg)
		return false
	_session = sess
	session_ready.emit()
	return true


func ensure_socket() -> bool:
	if not await ensure_session():
		return false
	if is_socket_connected():
		return true
	if _socket == null:
		_socket = _nakama_core.create_socket_from(_client)
		_socket.received_matchmaker_matched.connect(_on_matchmaker_matched)
		_socket.received_match_state.connect(_on_match_state)
		_socket.received_match_presence.connect(_on_match_presence)
		_socket.closed.connect(_on_socket_closed)
	var connected = await _socket.connect_async(_session, true, 10)
	if connected.is_exception():
		socket_failed.emit(str(connected.get_exception()))
		return false
	socket_connected.emit()
	return true


func rpc_dict(rpc_name: String, payload: Dictionary) -> Dictionary:
	return await _rpc_request(rpc_name, payload, true)


func _rpc_request(rpc_name: String, payload: Dictionary, respect_busy: bool) -> Dictionary:
	if respect_busy and _rpc_busy:
		push_warning("NakamaApi: RPC already in flight (%s blocked)" % rpc_name)
		return {}
	if respect_busy:
		_rpc_busy = true
	var body := JSON.stringify(payload) if not payload.is_empty() else ""
	var api_rpc = await _client.rpc_async(_session, rpc_name, body)
	if respect_busy:
		_rpc_busy = false
	if api_rpc == null or api_rpc.is_exception():
		return {}
	if api_rpc.payload.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(api_rpc.payload)
	if parsed is Dictionary:
		return parsed
	if parsed is Array:
		return {"items": parsed}
	return {}


func health_check() -> bool:
	if not await ensure_session():
		return false
	var res := await rpc_dict("health", {})
	return res.get("status", "") == "ok"


func pvp_join_matchmaker() -> bool:
	if not await ensure_socket():
		return false
	if not _matchmaker_ticket.is_empty():
		return true
	var ticket = await _socket.add_matchmaker_async("*", 2, 2)
	if ticket.is_exception():
		return false
	_matchmaker_ticket = ticket.ticket
	return true


func pvp_leave_matchmaker() -> void:
	if _socket != null and not _matchmaker_ticket.is_empty():
		await _socket.remove_matchmaker_async(_matchmaker_ticket)
	_matchmaker_ticket = ""
	_pvp_players_in_match = 0
	if _socket != null and _pvp_match != null and not _pvp_match.match_id.is_empty():
		await _socket.leave_match_async(_pvp_match.match_id)
	_pvp_match = null


func pvp_send_commit(board: Dictionary) -> bool:
	if _socket == null or _pvp_match == null:
		push_warning("pvp_send_commit: no active match")
		return false
	var payload := JSON.stringify({"board": board})
	await _socket.send_match_state_async(_pvp_match.match_id, OP_COMMIT_BOARD, payload)
	return true


func pvp_commit_turn_rpc(board: Dictionary) -> Dictionary:
	var payload := {"board": board}
	var mid := get_pvp_match_id()
	if not mid.is_empty():
		payload["match_id"] = mid
	return await _rpc_request("pvp_commit_turn", payload, false)


func pvp_poll_rpc(seen_turn: int) -> Dictionary:
	return await _rpc_request("pvp_poll", {"seen_turn": seen_turn}, false)


func _on_matchmaker_matched(matched) -> void:
	_matchmaker_ticket = ""
	var match = await _socket.join_matched_async(matched)
	if match.is_exception():
		push_error("join match failed: %s" % match.get_exception())
		return
	_pvp_match = match
	_pvp_players_in_match = 1
	_pvp_match_ready_server = false
	_check_match_distinct_users(match)
	pvp_matched.emit(match)


func _on_match_presence(event) -> void:
	if event == null or event.is_exception():
		return
	if _pvp_match == null:
		return
	var joins: Array = event.joins if event.joins else []
	var leaves: Array = event.leaves if event.leaves else []
	_pvp_players_in_match = maxi(0, _pvp_players_in_match + joins.size() - leaves.size())
	# Ready only when server broadcasts OpMatchReady (two distinct Nakama users).


func _on_match_state(state) -> void:
	if state == null or state.is_exception():
		return
	var op: int = int(state.op_code)
	var raw_data: Variant = state.data
	var data_text: String = String(raw_data)
	if data_text.is_empty():
		return
	var parsed: Variant = JSON.parse_string(data_text)
	if not parsed is Dictionary:
		push_warning("match_state: invalid json opcode=%d" % op)
		return
	var msg: Dictionary = parsed
	var sender_id := ""
	if state.presence != null:
		sender_id = str(state.presence.user_id)

	match op:
		OP_COMMIT_BOARD:
			if sender_id != get_user_id():
				var board: Variant = msg.get("board", {})
				if board is Dictionary:
					pvp_opponent_board.emit(board)
		OP_OPPONENT_BOARD:
			var board_ob: Variant = msg.get("board", {})
			if board_ob is Dictionary:
				pvp_opponent_board.emit(board_ob)
		OP_BATTLE_RESULT:
			var result: Variant = msg.get("result", {})
			var turn := int(msg.get("turn", 0))
			if result is Dictionary:
				var payload: Dictionary = (result as Dictionary).duplicate(true)
				var eb: Variant = msg.get("enemy_board")
				if eb is Dictionary:
					payload["enemy_board"] = eb
				pvp_battle_result.emit(payload, turn)
		OP_MATCH_READY:
			var count := int(msg.get("players", 2))
			_pvp_players_in_match = maxi(_pvp_players_in_match, count)
			if count >= 2:
				_pvp_match_ready_server = true
				pvp_match_ready.emit(count)
		_:
			push_warning("match_state: unknown opcode %d" % op)


func _on_socket_closed() -> void:
	_pvp_match = null
	_matchmaker_ticket = ""
	_pvp_players_in_match = 0
	_pvp_match_ready_server = false


func _load_or_create_device_id() -> String:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--nakama-device-id="):
			return arg.trim_prefix("--nakama-device-id=")
	var env_id := OS.get_environment("NAKAMA_DEVICE_ID")
	if not env_id.is_empty():
		return env_id

	var path := DEVICE_ID_PATH
	if OS.is_debug_build():
		# Two editor instances share user:// — use one file per process for local PvP.
		path = "user://nakama_device_id_%d.txt" % OS.get_process_id()

	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			var id := f.get_as_text().strip_edges()
			if not id.is_empty():
				return id
	var new_id := "td_%s_%d" % [
		str(Time.get_unix_time_from_system()).replace(".", "_"),
		randi() % 100000,
	]
	var w := FileAccess.open(path, FileAccess.WRITE)
	if w:
		w.store_string(new_id)
	return new_id


func _check_match_distinct_users(match) -> void:
	if match == null:
		return
	var users: Dictionary = {}
	users[get_user_id()] = true
	var presences: Variant = match.presences
	if presences is Array:
		for p in presences:
			if p != null:
				users[str(p.user_id)] = true
	if users.size() < 2:
		push_warning(
			"PvP: Nakama user เดียวกันในแมตช์ (%s) — ปิดทั้งสองเกมแล้วรันใหม่ (debug ใช้ device id คนละ process)"
			% get_user_id()
		)
