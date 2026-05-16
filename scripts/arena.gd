extends Control

const CardViewScene := preload("res://scenes/card_view.tscn")
const BattlePlaybackClass := preload("res://scripts/battle_playback.gd")
const ShopWeightedRollClass := preload("res://scripts/shop_weighted_roll.gd")
const _BoardUnitStats := preload("res://scripts/board_unit_stats.gd")

const MAX_HAND_FOR_SHOP := 10
const MAX_BOARD_CARDS := 6
const SHOP_OFFER_COUNT := 5
const PREPARE_DURATION_SEC := 60.0
const SELL_GOLD_REFUND := 1
const TURN_START_GOLD := 4
const WIN_GOLD_BONUS := 2
const SHOP_UPGRADE_BASE_COST := 2
const SHOP_UPGRADE_STEP := 2
const FREE_UPGRADE_TURN := 2
const SHOP_LEVEL_MAX := 5
## จำนวนการ์ดสูงสุดในแถวร้าน (ใช้คำนวณ scale ร่วม — ไม่ให้โซนขยับเมื่อย้ายการ์ด)
const MAX_SHOP_ROW_CARDS := 5
const CARD_ROW_CHROME := 12.0
const ROW_CARD_GAP := 40
const HAND_CARD_GAP := 32
const ROW_LAYOUT_MARGIN := 20.0
const COMBAT_CARD_ROW_VH_RATIO := 0.19
const PREPARE_CARD_ROW_VH_RATIO := 0.155
const SLOT_COL_PREFIX := "SlotCol_"

enum Phase { PREPARE, COMBAT }

const PLAYER_LEADER_HP := 25
const ENEMY_LEADER_HP := 25

@onready var hand_row: HBoxContainer = %HandRow
@onready var board_row: HBoxContainer = %BoardRow
@onready var shop_row: HBoxContainer = %ShopRow
@onready var shop_panel: PanelContainer = %ShopPanel
@onready var arena_panel: PanelContainer = %ArenaPanel
@onready var hand_panel: PanelContainer = %HandPanel
@onready var lock_shop_btn: Button = %LockShopBtn
@onready var upgrade_shop_btn: Button = %UpgradeShopBtn
@onready var reroll_shop_btn: Button = %RerollShopBtn
@onready var end_turn_btn: Button = %EndTurnBtn
@onready var gold_display: Label = %GoldDisplay
@onready var shop_level_label: Label = %ShopLevelLabel
@onready var enemy_slot: PanelContainer = %EnemySlot
@onready var deck_label: Label = %DeckCount
@onready var hand_count_label: Label = %HandCount
@onready var prepare_label: Label = %PrepareCountdown
@onready var _player_hp_label: Label = %PlayerHpLabel
@onready var _pvp_join_btn: Button = %PvpJoinBtn
@onready var _pvp_leave_btn: Button = %PvpLeaveBtn
@onready var _pvp_status_label: Label = %PvpStatusLabel
@onready var hint: Label = %Hint
@onready var _shop_scroll: ScrollContainer = %ShopScroll
@onready var _board_scroll: ScrollContainer = %BoardScroll
@onready var _hand_scroll: ScrollContainer = %HandScroll
@onready var _center_column: VBoxContainer = $MainMargins/RootHBox/CenterColumn
@onready var _drag_layer: Control = $DragLayer
@onready var _detail_popup: CardDetailPopup = %CardDetailPopup
@onready var _nakama: Node = get_node("/root/NakamaApi")
@onready var _battle_overlay: VBoxContainer = %BattleOverlay
@onready var _battle_log_label: Label = %BattleLogLabel
@onready var _battle_timer_label: Label = %BattleTimerLabel
@onready var _player_leader_battle: Label = %PlayerLeaderBattle
@onready var _enemy_leader_battle: Label = %EnemyLeaderBattle
@onready var _enemy_scroll: ScrollContainer = %EnemyScroll
@onready var _enemy_row: HBoxContainer = %EnemyRow

var _deck: Array[CardData] = []
var _card_catalog: Dictionary = {}
var _phase: Phase = Phase.PREPARE
var _prepare_remaining: float = PREPARE_DURATION_SEC
var _board_reorder_locked: bool = false
var _layout_play_width: float = 1000.0
var _gold: int = 0
var _shop_locked: bool = false
var _shop_level: int = 1
var _player_leader_hp: int = PLAYER_LEADER_HP
var _enemy_leader_hp: int = ENEMY_LEADER_HP
var _resolving_battle: bool = false
var _last_enemy_snapshot: Dictionary = {}
var _battle_elapsed: float = 0.0
var _match_turn: int = 0
var _upgrades_bought_this_turn: int = 0
var _free_upgrade_used_this_turn: bool = false
var _game_over: bool = false
var _pvp_mode: bool = false
var _pvp_in_queue: bool = false
var _pvp_match_id: String = ""
var _pvp_seen_turn: int = 0
var _pvp_committed: bool = false
var _pvp_turn_resolved: bool = false
var _pre_battle_board_snapshot: Dictionary = {}
## Cancels in-flight shop rolls when a newer prepare/reroll starts (avoids duplicate cards).
var _shop_roll_generation: int = 0

func _ready() -> void:
	add_to_group("arena")
	_build_prototype_deck()
	_shuffle_deck()
	_start_prepare_phase()
	_update_deck_ui()
	_update_hand_ui()
	_update_gold_ui()
	_update_phase_ui()
	_update_shop_controls()
	hint.text = "ลากการ์ดวางโซนเป้าหมาย · ร้าน→มือ · มือ→สนาม · ลากมาร้าน=ขาย · กดค้างดูความสามารถ"
	get_viewport().size_changed.connect(_on_viewport_resized)
	_setup_scroll_containers()
	_apply_responsive_layout()
	call_deferred("_apply_responsive_layout")
	call_deferred("_connect_nakama")
	_update_pvp_status_ui()


func _connect_nakama() -> void:
	if _nakama == null:
		_update_pvp_status_ui()
		return
	if not _nakama.pvp_matched.is_connected(_on_nakama_pvp_matched):
		_nakama.pvp_matched.connect(_on_nakama_pvp_matched)
		_nakama.pvp_match_ready.connect(_on_nakama_pvp_match_ready)
		_nakama.pvp_opponent_board.connect(_on_nakama_pvp_opponent_board)
		_nakama.pvp_battle_result.connect(_on_nakama_pvp_battle_result)
	var ok: bool = await _nakama.ensure_socket()
	if ok:
		hint.text = "เชื่อม Nakama แล้ว · กดหาคู่ PvP แล้วรอจับคู่ก่อนเล่น"
	else:
		hint.text = "ออฟไลน์ (ไม่มี Nakama) · รัน docker compose ที่ thailandduel-backend"
	_update_pvp_status_ui()


func _setup_scroll_containers() -> void:
	for scroll in [_shop_scroll, _board_scroll, _hand_scroll, _enemy_scroll]:
		if scroll != null:
			scroll.scroll_deadzone = 24
	shop_row.add_theme_constant_override("separation", ROW_CARD_GAP)
	board_row.add_theme_constant_override("separation", ROW_CARD_GAP)
	hand_row.add_theme_constant_override("separation", HAND_CARD_GAP)
	if _enemy_row != null:
		_enemy_row.add_theme_constant_override("separation", ROW_CARD_GAP)
	_ensure_board_slot_columns()


func _ensure_board_slot_columns() -> void:
	_setup_board_slot_columns(board_row)
	if _enemy_row != null:
		_setup_board_slot_columns(_enemy_row)


func _setup_board_slot_columns(row: HBoxContainer) -> void:
	if row == null:
		return
	if row.get_child_count() == MAX_BOARD_CARDS:
		var first := row.get_child(0)
		if first != null and str(first.name).begins_with(SLOT_COL_PREFIX):
			return
	var cards: Array[CardView] = []
	for c in row.get_children().duplicate():
		if c is CardView:
			cards.append(c as CardView)
			row.remove_child(c)
	for c in row.get_children().duplicate():
		row.remove_child(c)
		c.queue_free()
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in MAX_BOARD_CARDS:
		var col := CenterContainer.new()
		col.name = "%s%d" % [SLOT_COL_PREFIX, i]
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)
	for card in cards:
		var slot := card.board_slot
		if slot < 0 or slot >= MAX_BOARD_CARDS:
			slot = _first_empty_slot_in_row(row)
		if slot >= 0:
			_place_card_in_slot(row, card, slot)


func _slot_column(row: HBoxContainer, slot: int) -> CenterContainer:
	if row == null or slot < 0 or slot >= MAX_BOARD_CARDS:
		return null
	if row.get_child_count() != MAX_BOARD_CARDS:
		_setup_board_slot_columns(row)
	return row.get_child(slot) as CenterContainer


func _card_in_slot_column(col: CenterContainer) -> CardView:
	if col == null:
		return null
	for c in col.get_children():
		if c is CardView:
			return c as CardView
	return null


func _first_empty_slot_in_row(row: HBoxContainer, exclude: Array = []) -> int:
	for s in range(MAX_BOARD_CARDS):
		if s in exclude:
			continue
		var col := _slot_column(row, s)
		if col != null and col.get_child_count() == 0:
			return s
	return -1


func _board_card_count(row: HBoxContainer) -> int:
	var n := 0
	for s in range(MAX_BOARD_CARDS):
		var col := _slot_column(row, s)
		if col != null and col.get_child_count() > 0:
			n += 1
	return n


func _board_slot_from_global_x(row: HBoxContainer, global_x: float) -> int:
	var best := 0
	var best_dist := INF
	for s in range(MAX_BOARD_CARDS):
		var col := _slot_column(row, s)
		if col == null:
			continue
		var rect := col.get_global_rect()
		var center_x := rect.position.x + rect.size.x * 0.5
		var d := absf(global_x - center_x)
		if d < best_dist:
			best_dist = d
			best = s
	return best


func _place_card_in_slot(row: HBoxContainer, card: CardView, slot: int) -> void:
	if card == null or row == null:
		return
	slot = clampi(slot, 0, MAX_BOARD_CARDS - 1)
	var col := _slot_column(row, slot)
	if col == null:
		return
	if card.get_parent():
		card.get_parent().remove_child(card)
	var displaced := _card_in_slot_column(col)
	if displaced != null and displaced != card:
		col.remove_child(displaced)
		var from_slot := card.board_slot
		if from_slot >= 0 and from_slot < MAX_BOARD_CARDS and from_slot != slot:
			var from_col := _slot_column(row, from_slot)
			if from_col != null and from_col.get_child_count() == 0:
				from_col.add_child(displaced)
				displaced.board_slot = from_slot
		else:
			var empty := _first_empty_slot_in_row(row, [slot])
			if empty >= 0:
				_place_card_in_slot(row, displaced, empty)
			else:
				displaced.queue_free()
	col.add_child(card)
	card.board_slot = slot
	if card.board_instance_id.is_empty() and card.data != null:
		card.assign_board_identity(slot)


func _is_player_board_column(parent: Node) -> bool:
	return parent is CenterContainer and parent.get_parent() == board_row


func _is_card_on_player_board(view: CardView) -> bool:
	if view == null:
		return false
	var p := view.get_parent()
	return p == board_row or _is_player_board_column(p)


func _player_board_slot_from_parent(parent: Node) -> int:
	if parent is CenterContainer and parent.get_parent() == board_row:
		return parent.get_index()
	return -1


func _for_each_card_in_row(row: HBoxContainer, fn: Callable) -> void:
	if row == null:
		return
	_ensure_board_slot_columns()
	for s in range(MAX_BOARD_CARDS):
		var col := _slot_column(row, s)
		if col == null:
			continue
		for c in col.get_children():
			if c is CardView:
				fn.call(c)


func _clear_cards_from_slot_row(row: HBoxContainer) -> void:
	if row == null:
		return
	_ensure_board_slot_columns()
	for s in range(MAX_BOARD_CARDS):
		var col := _slot_column(row, s)
		if col == null:
			continue
		for c in col.get_children().duplicate():
			col.remove_child(c)
			c.queue_free()


func _on_viewport_resized() -> void:
	_apply_responsive_layout()


func _apply_responsive_layout() -> void:
	var vp := get_viewport().get_visible_rect().size
	_layout_play_width = clampf(vp.x - 320.0, 400.0, 1400.0)
	call_deferred("_layout_refine_start")


func _layout_refine_start() -> void:
	_sync_card_row_heights()
	_apply_card_scale_to_all()
	_refresh_row_layouts()
	call_deferred("_layout_refine_pass2")


func _layout_refine_pass2() -> void:
	_sync_card_row_heights()
	_apply_card_scale_to_all()
	_refresh_row_layouts()


func _refresh_row_layouts() -> void:
	_layout_row_in_scroll(_shop_scroll, shop_row)
	_layout_row_in_scroll(_board_scroll, board_row)
	_layout_row_in_scroll(_hand_scroll, hand_row)
	if _battle_overlay != null and _battle_overlay.visible and _enemy_scroll != null:
		_layout_row_in_scroll(_enemy_scroll, _enemy_row)


func _card_row_slot_height() -> float:
	var vh := get_viewport().get_visible_rect().size.y
	var ratio := COMBAT_CARD_ROW_VH_RATIO if _phase == Phase.COMBAT else PREPARE_CARD_ROW_VH_RATIO
	var max_h := 200.0 if _phase == Phase.COMBAT else 172.0
	return clampf(vh * ratio, 104.0, max_h)


func _sync_card_row_heights() -> void:
	var h := _card_row_slot_height()
	for scroll in [_shop_scroll, _board_scroll, _hand_scroll]:
		if scroll != null:
			scroll.custom_minimum_size.y = h
	if _battle_overlay != null and _battle_overlay.visible and _enemy_scroll != null:
		_enemy_scroll.custom_minimum_size.y = h


func _viewport_width_mult(viewport_width: float) -> float:
	if viewport_width < 400.0:
		return 0.66
	if viewport_width < 540.0:
		return 0.78
	if viewport_width < 720.0:
		return 0.88
	if viewport_width < 960.0:
		return 0.94
	return 1.0


func _shop_row_card_count_for_scale() -> int:
	var n := shop_row.get_child_count()
	return n if n > 0 else MAX_SHOP_ROW_CARDS


func _unified_card_scale_cap() -> float:
	var vw := get_viewport().get_visible_rect().size.x
	var mult := _viewport_width_mult(vw)
	var n := float(_shop_row_card_count_for_scale())
	var sw := _inner_row_budget_width(_shop_scroll)
	var sep := float(ROW_CARD_GAP)
	var gaps := sep * maxf(0.0, n - 1.0)
	var w_cap := maxf(48.0, sw - gaps - ROW_LAYOUT_MARGIN) / (n * CardView.CARD_SIZE.x)
	var h_cap := (_card_row_slot_height() - CARD_ROW_CHROME) / CardView.CARD_SIZE.y
	return clampf(minf(mult, minf(w_cap, h_cap)), 0.26, 1.0)


func _layout_row_in_scroll(scroll: ScrollContainer, row: HBoxContainer) -> void:
	if scroll == null or row == null:
		return
	var host := row.get_parent()
	if host is CenterContainer:
		(host as CenterContainer).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(host as CenterContainer).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		(host as CenterContainer).mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.alignment = BoxContainer.ALIGNMENT_BEGIN


func _inner_row_budget_width(scroll: ScrollContainer) -> float:
	var inner := maxf(80.0, _layout_play_width - 72.0)
	var sw := scroll.size.x
	if sw < 12.0:
		return inner
	return minf(sw, inner)


func _apply_card_scale_to_all() -> void:
	var vw := get_viewport().get_visible_rect().size.x
	var cap := _unified_card_scale_cap()
	for row in [shop_row, hand_row]:
		for ch in row.get_children():
			if ch is CardView:
				(ch as CardView).configure_responsive_scale(vw, cap)
	for slot_row in [board_row, _enemy_row]:
		if slot_row == null:
			continue
		_for_each_card_in_row(slot_row, func(ch: CardView) -> void:
			ch.configure_responsive_scale(vw, cap)
		)


func _apply_scale_to_card(card: CardView) -> void:
	if card.is_detail_preview():
		card.apply_detail_preview_scale()
		return
	var vw := get_viewport().get_visible_rect().size.x
	card.configure_responsive_scale(vw, _unified_card_scale_cap())


func _process(delta: float) -> void:
	if _phase != Phase.PREPARE:
		return
	# PvP: combat starts only after both players commit (server resolve), not on local timer.
	if _pvp_mode:
		_update_phase_ui()
		return
	_prepare_remaining -= delta
	if _prepare_remaining <= 0.0:
		_prepare_remaining = 0.0
		_enter_combat_phase()
	_update_phase_ui()


func _start_prepare_phase() -> void:
	_phase = Phase.PREPARE
	_prepare_remaining = PREPARE_DURATION_SEC
	_pvp_committed = false
	_pvp_turn_resolved = false
	_board_reorder_locked = false
	_shop_locked = false
	_shop_level = 1
	_upgrades_bought_this_turn = 0
	_free_upgrade_used_this_turn = false
	if _match_turn == 0:
		_match_turn = 1
		_player_leader_hp = PLAYER_LEADER_HP
	_gold += TURN_START_GOLD
	_hide_battle_ui()
	shop_panel.visible = true
	arena_panel.visible = true
	hand_panel.visible = true
	if lock_shop_btn != null:
		lock_shop_btn.button_pressed = false
	_update_shop_controls()
	_sync_board_reorder_flags()
	_sync_opponent_zone_visibility()
	if not _game_over:
		_shop_roll_generation += 1
		_clear_shop_offerings(true)
		var roll_gen := _shop_roll_generation
		call_deferred("_deferred_roll_shop", roll_gen)
	_update_gold_ui()
	_sync_phase_layout()


func _deferred_roll_shop(roll_gen: int) -> void:
	if _game_over or roll_gen != _shop_roll_generation:
		return
	await _roll_shop(roll_gen)


func _enter_combat_phase() -> void:
	if _phase == Phase.COMBAT:
		return
	_clear_shop_offerings(true)
	_phase = Phase.COMBAT
	_board_reorder_locked = true
	shop_panel.visible = false
	_update_shop_controls()
	_sync_board_reorder_flags()
	_sync_opponent_zone_visibility()
	_update_deck_ui()
	_update_phase_ui()
	_sync_phase_layout()
	call_deferred("_refresh_row_layouts")


func _sync_phase_layout() -> void:
	var in_combat := _phase == Phase.COMBAT
	if hand_panel:
		hand_panel.visible = not in_combat
	if _battle_overlay:
		if in_combat:
			_battle_overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_battle_overlay.size_flags_stretch_ratio = 2.2
		else:
			_battle_overlay.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			_battle_overlay.size_flags_stretch_ratio = 1.0
	call_deferred("_layout_refine_start")


func _sync_opponent_zone_visibility() -> void:
	if enemy_slot == null:
		return
	var active := _phase == Phase.COMBAT
	var battle_cards := _battle_overlay != null and _battle_overlay.visible
	enemy_slot.visible = active and not battle_cards
	if active:
		enemy_slot.modulate = Color(1.15, 1.0, 1.0, 1.0)
	else:
		enemy_slot.modulate = Color(0.75, 0.75, 0.78, 1.0)


func _can_reorder_board() -> bool:
	return _phase == Phase.PREPARE and not _board_reorder_locked


func _sync_board_reorder_flags() -> void:
	var allow := _can_reorder_board()
	_for_each_card_in_row(board_row, func(c: CardView) -> void:
		c.board_reorder_enabled = allow
	)


func _lock_board_reorder() -> void:
	_board_reorder_locked = true
	_sync_board_reorder_flags()


func _update_phase_ui() -> void:
	if _phase == Phase.PREPARE:
		if _pvp_mode:
			if _pvp_committed:
				prepare_label.text = "รอคู่แข่งกดจบเทิร์น..."
			else:
				prepare_label.text = "เตรียมตัว — จัดกระดานแล้วกดจบเทิร์น"
			prepare_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.45))
		else:
			var s := maxi(0, int(_prepare_remaining))
			var minutes := int(floor(float(s) / 60.0))
			var secs := s % 60
			prepare_label.text = "เตรียม: %d:%02d" % [minutes, secs]
			prepare_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.45))
	else:
		prepare_label.text = "ต่อสู้"
		prepare_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.95))


func _update_hand_ui() -> void:
	var n := hand_row.get_child_count()
	hand_count_label.text = "มือ: %d" % n
	if n > MAX_HAND_FOR_SHOP:
		hand_count_label.add_theme_color_override("font_color", Color(1.0, 0.65, 0.45))
	else:
		hand_count_label.add_theme_color_override("font_color", Color(0.65, 0.85, 0.75))


func _update_gold_ui() -> void:
	if gold_display != null:
		gold_display.text = str(_gold)
	_update_player_hp_ui()


func _update_player_hp_ui() -> void:
	if _player_hp_label == null:
		return
	_player_hp_label.text = "เลือด: %d / %d" % [_player_leader_hp, PLAYER_LEADER_HP]
	if _player_leader_hp <= 8:
		_player_hp_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.5))
	elif _player_leader_hp <= 15:
		_player_hp_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.45))
	else:
		_player_hp_label.add_theme_color_override("font_color", Color(0.65, 0.85, 0.75))


func _update_shop_controls() -> void:
	var prep := _phase == Phase.PREPARE
	if shop_level_label != null:
		shop_level_label.text = "ร้าน Lv.%d" % _shop_level
	if lock_shop_btn != null:
		lock_shop_btn.visible = prep
		lock_shop_btn.disabled = not prep
	if upgrade_shop_btn != null:
		upgrade_shop_btn.visible = prep
		var up_cost := _next_upgrade_cost()
		upgrade_shop_btn.disabled = not prep or _shop_locked or _shop_level >= SHOP_LEVEL_MAX or _game_over
		if prep and _shop_level < SHOP_LEVEL_MAX:
			upgrade_shop_btn.text = "upgrade (ฟรี)" if up_cost == 0 else "upgrade (%d)" % up_cost
	if reroll_shop_btn != null:
		reroll_shop_btn.visible = prep
		reroll_shop_btn.disabled = not prep or _shop_locked
	for c in shop_row.get_children():
		if c is CardView:
			(c as CardView).modulate = Color(0.55, 0.55, 0.58, 1.0) if _shop_locked else Color.WHITE


func _shop_offer_count_for_level() -> int:
	return SHOP_OFFER_COUNT


func get_drag_layer() -> Control:
	return _drag_layer


func can_start_card_drag(view: CardView) -> bool:
	if _resolving_battle:
		return false
	if _phase != Phase.PREPARE:
		return _is_card_on_player_board(view) and _can_reorder_board()
	if _shop_locked:
		var p := view.get_parent()
		return p == hand_row or _is_card_on_player_board(view)
	return true


func is_point_on_board_global(p: Vector2) -> bool:
	return arena_panel.get_global_rect().has_point(p)


func is_point_in_hand_global(p: Vector2) -> bool:
	return hand_panel.get_global_rect().has_point(p)


func is_point_in_shop_global(p: Vector2) -> bool:
	if shop_panel == null:
		return false
	return shop_panel.get_global_rect().has_point(p)


func handle_card_drop(view: CardView, global_pos: Vector2, home_parent: Node, home_index: int) -> void:
	if view == null or home_parent == null:
		return
	if view.get_parent() != null:
		view.get_parent().remove_child(view)

	var on_shop := is_point_in_shop_global(global_pos)
	var on_hand := is_point_in_hand_global(global_pos)
	var on_board := is_point_on_board_global(global_pos)
	var handled := false

	if home_parent == shop_row:
		if on_hand:
			handled = _try_buy_card(view)
		if not handled:
			_restore_card_to_row(view, shop_row, home_index)
	elif home_parent == hand_row:
		if on_shop and not _shop_locked:
			_sell_card(view)
			handled = true
		elif on_board:
			handled = _try_play_card(view)
		if not handled:
			_restore_card_to_row(view, hand_row, home_index)
	elif home_parent == board_row or _is_player_board_column(home_parent):
		if on_shop and not _shop_locked:
			_sell_card(view)
			handled = true
		elif on_board:
			var slot := _board_slot_from_global_x(board_row, global_pos.x)
			_place_card_in_slot(board_row, view, slot)
			view.board_reorder_enabled = _can_reorder_board()
			_sync_board_identities()
			handled = true
		if not handled:
			var col := home_parent as CenterContainer
			if col != null and _is_player_board_column(col):
				col.add_child(view)
				view.board_slot = col.get_index()
			else:
				_restore_card_to_row(view, board_row, home_index)
	else:
		view.queue_free()

	call_deferred("_refresh_row_layouts")
	call_deferred("_apply_card_scale_to_all")


func _restore_card_to_row(view: CardView, row: HBoxContainer, index: int) -> void:
	row.add_child(view)
	var idx := clampi(index, 0, maxi(0, row.get_child_count() - 1))
	row.move_child(view, idx)


func consume_sell_drop_if_on_shop(view: CardView, release_global: Vector2) -> bool:
	if _phase != Phase.PREPARE or _shop_locked:
		return false
	if not is_point_in_shop_global(release_global):
		return false
	var p := view.get_parent()
	if p != hand_row and not _is_card_on_player_board(view):
		return false
	_sell_card(view)
	return true


func show_card_detail(card: CardView) -> void:
	if _detail_popup != null:
		_detail_popup.show_for_card(card)


func hide_card_detail() -> void:
	if _detail_popup != null:
		_detail_popup.hide_popup()


func _sell_card(view: CardView) -> void:
	if view == null:
		return
	var p := view.get_parent()
	if p != null:
		p.remove_child(view)
	var d: CardData = view.data
	if d != null:
		_deck.append(d)
	view.queue_free()
	_gold += SELL_GOLD_REFUND
	_update_gold_ui()
	_update_hand_ui()
	_update_deck_ui()
	_sync_board_reorder_flags()
	call_deferred("_refresh_row_layouts")
	hint.text = "ขายการ์ด — ได้เงิน +%d" % SELL_GOLD_REFUND


func _clear_shop_offerings(return_to_deck: bool) -> void:
	var kids := shop_row.get_children().duplicate()
	for c in kids:
		if c is CardView:
			var v := c as CardView
			if return_to_deck and v.data != null:
				_deck.append(v.data)
		shop_row.remove_child(c)
		c.queue_free()


func _roll_shop(roll_gen: int = -1) -> void:
	if _game_over:
		return
	if roll_gen >= 0 and roll_gen != _shop_roll_generation:
		return
	_clear_shop_offerings(true)
	if roll_gen >= 0 and roll_gen != _shop_roll_generation:
		return
	_shuffle_deck()
	var n_offers := mini(_shop_offer_count_for_level(), _deck.size())
	if n_offers <= 0:
		_update_deck_ui()
		_update_shop_controls()
		return
	var entries: Array = []
	for i in _deck.size():
		entries.append({"index": i, "cost": _deck[i].cost})
	var indices: Array[int] = await _pick_shop_indices(n_offers, entries)
	if roll_gen >= 0 and roll_gen != _shop_roll_generation:
		return
	if indices.size() > SHOP_OFFER_COUNT:
		indices = indices.slice(0, SHOP_OFFER_COUNT)
	indices.sort()
	indices.reverse()
	for idx in indices:
		if roll_gen >= 0 and roll_gen != _shop_roll_generation:
			return
		if shop_row.get_child_count() >= SHOP_OFFER_COUNT:
			break
		if idx < 0 or idx >= _deck.size():
			continue
		var d: CardData = _deck[idx]
		_deck.remove_at(idx)
		var card: CardView = CardViewScene.instantiate() as CardView
		shop_row.add_child(card)
		card.setup(d)
		card.board_reorder_enabled = false
	_update_deck_ui()
	_update_shop_controls()
	call_deferred("_apply_card_scale_to_all")


func _sanitize_shop_indices(raw: Array, deck_size: int, max_count: int) -> Array[int]:
	var out: Array[int] = []
	var seen: Dictionary = {}
	for item in raw:
		var idx := int(item)
		if idx < 0 or idx >= deck_size or seen.has(idx):
			continue
		seen[idx] = true
		out.append(idx)
		if out.size() >= max_count:
			break
	return out


func _pick_shop_indices(count: int, entries: Array) -> Array[int]:
	var deck_size := entries.size()
	var seed_val: int = randi()
	if _nakama != null and await _nakama.ensure_session():
		var res: Dictionary = await _nakama.rpc_dict("shop_roll", {
			"shop_level": _shop_level,
			"count": count,
			"seed": seed_val,
			"entries": entries,
		})
		if res.has("indices"):
			var parsed := _sanitize_shop_indices(res["indices"] as Array, deck_size, count)
			if not parsed.is_empty():
				return parsed
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	return ShopWeightedRollClass.pick_indices(_shop_level, entries, count, rng)


func _next_upgrade_cost() -> int:
	if _match_turn == FREE_UPGRADE_TURN and not _free_upgrade_used_this_turn:
		return 0
	return SHOP_UPGRADE_BASE_COST + _upgrades_bought_this_turn * SHOP_UPGRADE_STEP


func _try_buy_card(view: CardView) -> bool:
	if _phase != Phase.PREPARE or _shop_locked:
		return false
	if view.data != null and view.data.cost > _gold:
		hint.text = "เงินไม่พอ (มี %d ต้องการ %d)" % [_gold, view.data.cost]
		return false
	if hand_row.get_child_count() >= MAX_HAND_FOR_SHOP:
		hint.text = "มือเต็ม %d ใบ — ซื้อจากร้านไม่ได้" % MAX_HAND_FOR_SHOP
		return false
	if view.data != null:
		_gold -= view.data.cost
	hand_row.add_child(view)
	_update_hand_ui()
	_update_gold_ui()
	_update_deck_ui()
	hint.text = "ซื้อการ์ดแล้ว"
	return true


func _try_play_card(view: CardView) -> bool:
	if _board_card_count(board_row) >= MAX_BOARD_CARDS:
		hint.text = "สนามเต็มแล้ว (สูงสุด %d ใบ)" % MAX_BOARD_CARDS
		return false
	var slot := _first_empty_slot_in_row(board_row)
	if slot < 0:
		hint.text = "สนามเต็มแล้ว (สูงสุด %d ใบ)" % MAX_BOARD_CARDS
		return false
	_place_card_in_slot(board_row, view, slot)
	var perm := _BoardUnitStats.permanent_bonus_from_skills(view.data)
	_BoardUnitStats.apply_permanent(view, perm)
	view.apply_shop_board_stats()
	view.board_reorder_enabled = _can_reorder_board()
	_sync_board_identities()
	_update_hand_ui()
	hint.text = "ลงสนามแล้ว"
	return true


func _on_lock_shop_pressed() -> void:
	if _phase != Phase.PREPARE:
		return
	_shop_locked = lock_shop_btn.button_pressed
	_update_shop_controls()
	hint.text = "ล็อกร้านแล้ว — ซื้อ/สุ่ม/อัปเกรดไม่ได้" if _shop_locked else "ปลดล็อกร้านแล้ว"


func _on_upgrade_shop_pressed() -> void:
	if _phase != Phase.PREPARE or _shop_locked or _game_over:
		return
	if _shop_level >= SHOP_LEVEL_MAX:
		hint.text = "ร้านเลเวลสูงสุดแล้ว"
		return
	var cost := _next_upgrade_cost()
	if cost > 0 and _gold < cost:
		hint.text = "เงินไม่พออัปเกรด (ต้องการ %d)" % cost
		return
	if cost > 0:
		_gold -= cost
	else:
		_free_upgrade_used_this_turn = true
	_upgrades_bought_this_turn += 1
	_shop_level += 1
	_update_gold_ui()
	_update_shop_controls()
	hint.text = "อัปเกรดร้านเป็น Lv.%d แล้ว (การ์ดในร้านเดิม)" % _shop_level


func _on_reroll_shop_pressed() -> void:
	if _phase != Phase.PREPARE or _shop_locked:
		return
	if _deck.is_empty() and shop_row.get_child_count() == 0:
		hint.text = "สำรับไม่มีการ์ด — สุ่มร้านไม่ได้"
		return
	_shop_roll_generation += 1
	var roll_gen := _shop_roll_generation
	await _roll_shop(roll_gen)
	if roll_gen != _shop_roll_generation:
		return
	hint.text = "สุ่มร้านใหม่แล้ว"


func _build_prototype_deck() -> void:
	_deck.clear()
	_card_catalog.clear()
	var entries: Array[Dictionary] = [
		{
			"id": "prayut_leader",
			"display_name": "ลุงตู่ นายก 8 ปี",
			"subtitle": "Leader — คุมจังหวะปิดเกม",
			"faction": "Prayut",
			"card_type": "Leader",
			"cost": 6,
			"attack": 8,
			"hp": 12,
			"ability_text": "เมื่อเข้าสนาม: สตั้นยูนิตศัตรูทั้งหมด 1 เทิร์น (โปรโตไทป์)"
		},
		{
			"id": "prayut_guard",
			"display_name": "พี่ทหารคุมเวที",
			"subtitle": "ยูนิตสายต้านหน้า",
			"faction": "Prayut",
			"card_type": "Unit",
			"cost": 2,
			"attack": 3,
			"hp": 5,
			"is_defender": true,
			"ability_text": "กายาด: ศัตรูที่โจมตีใบนี้ พลังโจมตี -1 (โปรโตไทป์)"
		},
		{
			"id": "thaksin_leader",
			"display_name": "ทักษิณ รีโมตคอนโทรล",
			"subtitle": "Leader — เศรษฐกิจหมุนเครื่อง",
			"faction": "Thaksin",
			"card_type": "Leader",
			"cost": 5,
			"attack": 6,
			"hp": 9,
			"ability_text": "ทุกครั้งที่คุณใช้สกิล: ได้ resource +1 (โปรโตไทป์)"
		},
		{
			"id": "thaksin_billion",
			"display_name": "แจกเงินหมื่น",
			"subtitle": "สกิลเร่งทรัพยากร",
			"faction": "Thaksin",
			"card_type": "Skill",
			"cost": 3,
			"attack": 0,
			"hp": 0,
			"ability_text": "ได้ resource +2 ในเทิร์นนี้ (โปรโตไทป์)"
		},
		{
			"id": "thanathorn_mob",
			"display_name": "ม็อบ ทีมดีเบต",
			"subtitle": "จังหวะไวรัล",
			"faction": "Thanathorn",
			"card_type": "Unit",
			"cost": 3,
			"attack": 4,
			"hp": 5,
			"skills": ["rally_on_third_hit"],
			"ability_text": "โดนโจมตีครบ 3 ครั้ง: พันธมิตรบนสนาม +1 ATK"
		},
		{
			"id": "neutral_reporter",
			"display_name": "นักข่าวจอมแฉ",
			"subtitle": "Neutral tech",
			"faction": "Neutral",
			"card_type": "Unit",
			"cost": 2,
			"attack": 2,
			"hp": 2,
			"ability_text": "เปิดเผยการ์ดลับในมือศัตรู 1 ใบ (โปรโตไทป์)"
		},
		{
			"id": "bigpom_leader",
			"display_name": "บิ๊กป้อม พี่ใหญ่",
			"subtitle": "Leader — แทงค์แห่งสถาบัน",
			"faction": "BigPom",
			"card_type": "Leader",
			"cost": 6,
			"attack": 8,
			"hp": 13,
			"ability_text": "ยูนิตฝ่ายเรา +1 HP (โปรโตไทป์)"
		},
		{
			"id": "chuan_leader",
			"display_name": "ชวน นักอภิปรายระดับตำนาน",
			"subtitle": "Leader — ลดเกียรติฝ่ายตรงข้าม",
			"faction": "Chuan",
			"card_type": "Leader",
			"cost": 5,
			"attack": 5,
			"hp": 11,
			"ability_text": "เมื่อเข้าสนาม: ศัตรูทั้งหมด -1 attack (โปรโตไทป์)"
		},
	]
	for d in entries:
		var c := CardData.new()
		c.id = d["id"]
		c.display_name = d["display_name"]
		c.subtitle = d["subtitle"]
		c.faction = d["faction"]
		c.card_type = d["card_type"]
		c.cost = d["cost"]
		c.attack = d["attack"]
		c.hp = d["hp"]
		c.ability_text = d["ability_text"]
		c.is_defender = bool(d.get("is_defender", false))
		var skill_list: Array = d.get("skills", [])
		if skill_list is Array:
			c.skills = PackedStringArray(skill_list)
		_deck.append(c)
		_card_catalog[c.id] = c
	var more := _deck.duplicate()
	_deck.append_array(more)


func _shuffle_deck() -> void:
	_deck.shuffle()


func draw_card_allow_overflow() -> bool:
	if _deck.is_empty():
		return false
	var d: CardData = _deck.pop_back()
	var card: CardView = CardViewScene.instantiate() as CardView
	hand_row.add_child(card)
	card.setup(d)
	card.board_reorder_enabled = false
	_apply_scale_to_card(card)
	_update_deck_ui()
	_update_hand_ui()
	call_deferred("_refresh_row_layouts")
	return true


func add_card_to_hand_from_effect(card_data: CardData) -> void:
	if card_data == null:
		return
	var card: CardView = CardViewScene.instantiate() as CardView
	hand_row.add_child(card)
	card.setup(card_data)
	card.board_reorder_enabled = false
	_apply_scale_to_card(card)
	_update_hand_ui()
	call_deferred("_refresh_row_layouts")


func _on_end_turn_pressed() -> void:
	if _game_over or _resolving_battle or _pvp_committed:
		return
	if not _pvp_mode:
		hint.text = "กด「หาคู่ PvP」และรอจับคู่ก่อนจบเทิร์น"
		return
	if _nakama != null and not _nakama.is_pvp_match_ready():
		hint.text = "รอผู้เล่นคนที่ 2 (บัญชี Nakama คนละคน) — ปิดแล้วรันสองเกมใหม่"
		return
	if _board_card_count(board_row) == 0:
		hint.text = "ลงการ์ดบนสนามก่อนจบเทิร์น"
		return
	_lock_board_reorder()
	_resolve_turn_on_server()


func _resolve_turn_on_server() -> void:
	await _resolve_turn_pvp()


func _resolve_turn_pvp() -> void:
	if _nakama == null or not await _nakama.ensure_socket():
		_finish_pvp_commit_failed()
		return

	_pvp_committed = true
	_pvp_turn_resolved = false
	_update_pvp_status_ui()

	var board := _build_player_snapshot()
	if not await _nakama.pvp_send_commit(board):
		_pvp_committed = false
		_update_pvp_status_ui()
		_finish_pvp_commit_failed()
		return

	hint.text = "ส่งกระดานแล้ว — รอคู่แข่งกดจบเทิร์น (ยังอยู่เฟสเตรียม)"
	await _wait_pvp_battle_result(board)


func _wait_pvp_battle_result(board: Dictionary) -> void:
	var deadline := Time.get_ticks_msec() + 30000
	while _pvp_committed and not _pvp_turn_resolved and Time.get_ticks_msec() < deadline:
		if _nakama != null:
			var poll: Dictionary = await _nakama.pvp_poll_rpc(_pvp_seen_turn)
			if _poll_has_fresh_battle(poll):
				await _begin_pvp_battle(_merge_poll_battle_payload(poll), int(poll.get("turn", 0)))
				return
			if poll.get("opponent_ready", false):
				var opp: Variant = poll.get("opponent_board")
				if opp is Dictionary and not (opp as Dictionary).is_empty():
					_stash_opponent_board(opp as Dictionary)
					hint.text = "คู่แข่งจบเทิร์นแล้ว — รอคำนวณผล..."
		await get_tree().create_timer(0.5).timeout
	if _pvp_turn_resolved or not _pvp_committed:
		return
	var rpc_res: Dictionary = await _nakama.pvp_commit_turn_rpc(board)
	if _poll_has_fresh_battle(rpc_res):
		await _begin_pvp_battle(_merge_poll_battle_payload(rpc_res), int(rpc_res.get("turn", 0)))
		return
	if not rpc_res.is_empty() and rpc_res.get("waiting_opponent", false):
		hint.text = "รอคู่แข่งอีกฝ่าย (RPC)..."
		await get_tree().create_timer(2.0).timeout
		var poll2: Dictionary = await _nakama.pvp_poll_rpc(_pvp_seen_turn)
		if _poll_has_fresh_battle(poll2):
			await _begin_pvp_battle(_merge_poll_battle_payload(poll2), int(poll2.get("turn", 0)))
			return
	_cancel_pvp_commit_wait(
		"ไม่ได้รับผลต่อสู้ — ตรวจ docker compose up --build และ Nakama log (pvp resolved)"
	)


func _poll_has_fresh_battle(poll: Dictionary) -> bool:
	if poll.is_empty() or not poll.get("resolved", false):
		return false
	var turn := int(poll.get("turn", 0))
	return turn > _pvp_seen_turn


func _merge_poll_battle_payload(poll: Dictionary) -> Dictionary:
	var inner: Variant = poll.get("result", {})
	if inner is not Dictionary:
		return {}
	var payload: Dictionary = (inner as Dictionary).duplicate(true)
	var eb: Variant = poll.get("enemy_board")
	if eb is Dictionary:
		payload["enemy_board"] = eb
	return payload


func _combat_enemy_board_from_payload(payload: Dictionary) -> Dictionary:
	var eb: Variant = payload.get("enemy_board")
	if eb is Dictionary and not (eb as Dictionary).is_empty():
		return eb as Dictionary
	var post: Dictionary = payload.get("enemy", {})
	if post is Dictionary and not post.is_empty():
		var units: Array = post.get("units", []) as Array
		if not units.is_empty():
			return post
	return {}


func _begin_pvp_battle(result: Dictionary, resolved_turn: int = -1) -> void:
	if _resolving_battle:
		return
	if resolved_turn > 0:
		_pvp_seen_turn = maxi(_pvp_seen_turn, resolved_turn)
	_pvp_committed = false
	_pvp_turn_resolved = true
	var enemy: Dictionary = _combat_enemy_board_from_payload(result)
	_last_enemy_snapshot = enemy
	_enter_combat_phase()
	_resolving_battle = true
	_update_pvp_status_ui()
	_show_battle_ui(enemy)
	await _play_battle_result(result)
	_resolving_battle = false
	_update_pvp_status_ui()


func _finish_pvp_commit_failed() -> void:
	hint.text = "ไม่มี Nakama — รัน docker compose ที่ thailandduel-backend"


func _cancel_pvp_commit_wait(message: String) -> void:
	_pvp_committed = false
	_board_reorder_locked = false
	_sync_board_reorder_flags()
	hint.text = message
	_update_pvp_status_ui()


func _on_nakama_pvp_match_ready(_count: int) -> void:
	_update_pvp_status_ui()
	if _pvp_mode:
		hint.text = "ครบ 2 คนแล้ว — เตรียมกระดานแล้วกดจบเทิร์น"


func _on_nakama_pvp_opponent_board(board: Dictionary) -> void:
	# Keep hidden during prepare so the player still planning cannot peek.
	_stash_opponent_board(board)
	if _pvp_committed and _phase == Phase.PREPARE:
		hint.text = "คู่แข่งจบเทิร์นแล้ว — รอเซิร์ฟเวอร์คำนวณผล..."
	elif not _pvp_committed and _phase == Phase.PREPARE:
		hint.text = "คู่แข่งจบเทิร์นแล้ว — จัดกระดานของคุณแล้วกดจบเทิร์น"


func _on_nakama_pvp_battle_result(result: Dictionary, turn: int) -> void:
	if not _pvp_mode:
		return
	if _resolving_battle:
		return
	await _begin_pvp_battle(result, turn)


func _sync_pvp_seen_turn_from_server() -> void:
	if _nakama == null:
		return
	call_deferred("_sync_pvp_seen_turn_from_server_async")


func _sync_pvp_seen_turn_from_server_async() -> void:
	if _nakama == null or not await _nakama.ensure_session():
		return
	var poll: Dictionary = await _nakama.pvp_poll_rpc(_pvp_seen_turn)
	var turn := int(poll.get("turn", 0))
	if turn > _pvp_seen_turn:
		_pvp_seen_turn = turn


func _play_battle_result(result: Dictionary) -> void:
	if result.is_empty():
		_set_battle_log("ไม่มีผลต่อสู้จากเซิร์ฟเวอร์")
		_hide_battle_ui()
		return
	# Combat is visual only — layout + shop stats restore after playback.
	_pre_battle_board_snapshot = _build_board_layout_snapshot()
	var playback: RefCounted = BattlePlaybackClass.new()
	await playback.play(self, result)
	_apply_battle_result(result)


func _finish_battle_offline() -> void:
	_cancel_pvp_commit_wait("ไม่มี Nakama — รัน docker compose ที่ thailandduel-backend")
	_resolving_battle = false
	_hide_battle_ui()


func _set_battle_hint(text: String) -> void:
	_set_battle_log(text)


func _set_battle_log(text: String) -> void:
	if _battle_log_label:
		_battle_log_label.text = text
	if hint:
		hint.text = text


func _update_battle_hud() -> void:
	if _player_leader_battle:
		_player_leader_battle.text = "คุณ HP %d" % _player_leader_hp
	if _enemy_leader_battle:
		_enemy_leader_battle.text = "คู่แข่ง HP %d" % _enemy_leader_hp
	_update_player_hp_ui()


func _reset_battle_timer() -> void:
	_battle_elapsed = 0.0
	_update_battle_timer_label()


func _advance_battle_timer() -> void:
	_battle_elapsed += BattlePlaybackClass.EVENT_PAUSE_SEC
	_update_battle_timer_label()


func _update_battle_timer_label() -> void:
	if _battle_timer_label:
		_battle_timer_label.text = "%.1fs" % _battle_elapsed


func _show_battle_ui(enemy_snapshot: Dictionary) -> void:
	if _battle_overlay:
		_battle_overlay.visible = true
	_spawn_enemy_from_snapshot(enemy_snapshot)
	_update_battle_hud()
	_reset_battle_timer()
	_sync_opponent_zone_visibility()
	_sync_phase_layout()
	call_deferred("_layout_refine_start")


func _hide_battle_ui() -> void:
	_clear_enemy_board()
	if _battle_overlay:
		_battle_overlay.visible = false
	_sync_opponent_zone_visibility()
	_sync_phase_layout()


func _clear_enemy_board() -> void:
	_clear_cards_from_slot_row(_enemy_row)


func _find_card_data_by_id(card_id: String) -> CardData:
	if _card_catalog.has(card_id):
		return _card_catalog[card_id] as CardData
	for c in _deck:
		if c != null and c.id == card_id:
			return c
	return null


func _stash_opponent_board(board: Dictionary) -> void:
	if board.is_empty():
		return
	_last_enemy_snapshot = board
	_enemy_leader_hp = int(board.get("leader_hp", _enemy_leader_hp))
	# Never reveal opponent row during prepare (fairness).
	if _phase == Phase.PREPARE:
		_clear_enemy_board()
		if _battle_overlay:
			_battle_overlay.visible = false


func _spawn_enemy_from_snapshot(snapshot: Dictionary) -> void:
	_clear_enemy_board()
	if _enemy_row == null:
		return
	var units: Array = snapshot.get("units", []) as Array
	for u in units:
		if u is not Dictionary:
			continue
		var card_id: String = str(u.get("card_id", ""))
		var template := _find_card_data_by_id(card_id)
		if template == null:
			continue
		var slot := clampi(int(u.get("slot", 0)), 0, MAX_BOARD_CARDS - 1)
		var card: CardView = CardViewScene.instantiate() as CardView
		card.setup(template)
		card.board_slot = slot
		card.board_instance_id = str(u.get("instance_id", ""))
		card.set_runtime_hp(int(u.get("hp", template.hp)))
		card.board_reorder_enabled = false
		card.set_interaction_enabled(false)
		_place_card_in_slot(_enemy_row, card, slot)
		_apply_scale_to_card(card)


func _highlight_battle_slot(slot: int) -> void:
	_flash_card(_find_board_card_at_slot(slot))
	_flash_card(_find_enemy_card_at_slot(slot))


func _play_attack_animation(ev: Dictionary) -> void:
	var atk_owner: String = str(ev.get("owner", ""))
	var atk_id: String = str(ev.get("instance_id", ""))
	var atk_slot := int(ev.get("slot", -1))
	var attacker := _find_card_for_battle_side(atk_owner, atk_id, atk_slot)
	if attacker == null:
		return
	var tgt_id: String = str(ev.get("target_instance_id", ""))
	if tgt_id.is_empty():
		var leader_side: String = str(ev.get("target_owner", ""))
		var leader_lbl: Label = _player_leader_battle if leader_side == "player" else _enemy_leader_battle
		if leader_lbl != null:
			var center := leader_lbl.global_position + leader_lbl.size * 0.5
			await attacker.play_attack_lunge_to_center(center)
			_flash_label(leader_lbl)
		return
	var tgt_owner: String = str(ev.get("target_owner", ""))
	var tgt_slot := int(ev.get("target_slot", -1))
	var target := _find_card_for_battle_side(tgt_owner, tgt_id, tgt_slot)
	if target != null:
		await attacker.play_attack_lunge(target)
	else:
		var aim := _battle_slot_global_center(tgt_owner, tgt_slot)
		if aim != Vector2.ZERO:
			await attacker.play_attack_lunge_to_center(aim)


func _flash_label(lbl: Label) -> void:
	if lbl == null:
		return
	var orig := lbl.modulate
	var tween := lbl.create_tween()
	tween.tween_property(lbl, "modulate", Color(1.45, 0.55, 0.5), 0.08)
	tween.tween_property(lbl, "modulate", orig, 0.2)


func _find_card_by_owner(owner: String, instance_id: String) -> CardView:
	return _find_card_for_battle_side(owner, instance_id, -1)


func _find_card_for_battle_side(side: String, instance_id: String, slot: int) -> CardView:
	if side == "player":
		return _find_board_card(instance_id, slot)
	return _find_enemy_card(instance_id, slot)


func _battle_slot_global_center(side: String, slot: int) -> Vector2:
	if slot < 0 or slot >= MAX_BOARD_CARDS:
		return Vector2.ZERO
	var row: HBoxContainer = board_row if side == "player" else _enemy_row
	if row == null:
		return Vector2.ZERO
	var col := _slot_column(row, slot)
	if col == null:
		return Vector2.ZERO
	var rect := col.get_global_rect()
	return rect.position + rect.size * 0.5


func _unit_is_defender(data: CardData) -> bool:
	if data == null:
		return false
	return data.is_defender or data.id == "prayut_guard"


func _flash_card(card: CardView) -> void:
	if card == null:
		return
	var orig := card.modulate
	var tween := card.create_tween()
	tween.tween_property(card, "modulate", Color(1.45, 1.25, 0.65), 0.1)
	tween.tween_property(card, "modulate", orig, 0.22)


func _build_board_layout_snapshot() -> Dictionary:
	var units: Array = []
	for slot in range(MAX_BOARD_CARDS):
		var col := _slot_column(board_row, slot)
		if col == null:
			continue
		var card := _card_in_slot_column(col)
		if card == null or card.data == null:
			continue
		units.append({
			"instance_id": card.board_instance_id if card.board_instance_id else "%s_%d" % [card.data.id, slot],
			"card_id": card.data.id,
			"slot": slot,
			"permanent_bonus": _BoardUnitStats.serialize_permanent(card),
			"card_type": card.data.card_type,
			"is_defender": _unit_is_defender(card.data),
			"skills": _skills_for_card(card.data),
		})
	return {"leader_hp": _player_leader_hp, "units": units}


func _build_player_snapshot() -> Dictionary:
	var layout := _build_board_layout_snapshot()
	var units: Array = []
	for u in layout.get("units", []):
		if u is not Dictionary:
			continue
		var ud: Dictionary = u as Dictionary
		var card_id: String = str(ud.get("card_id", ""))
		var template := _find_card_data_by_id(card_id)
		if template == null:
			continue
		var perm: Dictionary = ud.get("permanent_bonus", _BoardUnitStats.empty_permanent_bonus())
		if perm is not Dictionary:
			perm = _BoardUnitStats.empty_permanent_bonus()
		var eff := _BoardUnitStats.effective_stats(template, perm)
		units.append({
			"instance_id": ud.get("instance_id", ""),
			"card_id": card_id,
			"slot": int(ud.get("slot", 0)),
			"attack": eff.attack,
			"hp": eff.hp,
			"max_hp": template.hp,
			"card_type": ud.get("card_type", template.card_type),
			"is_defender": ud.get("is_defender", false),
			"skills": ud.get("skills", []),
		})
	return {"leader_hp": _player_leader_hp, "units": units}


func _skills_for_card(data: CardData) -> Array:
	var out: Array = []
	if data == null:
		return out
	for s in data.skills:
		out.append(str(s))
	return out


func _restore_player_board_from_snapshot(snapshot: Dictionary) -> void:
	if snapshot.is_empty():
		return
	_clear_cards_from_slot_row(board_row)
	var units: Array = snapshot.get("units", []) as Array
	for u in units:
		if u is Dictionary:
			_spawn_board_unit_from_dict(u as Dictionary)
	_sync_board_identities()
	_sync_board_reorder_flags()


func _spawn_board_unit_from_dict(u: Dictionary) -> void:
	if _board_card_count(board_row) >= MAX_BOARD_CARDS:
		return
	var card_id: String = str(u.get("card_id", ""))
	var template := _find_card_data_by_id(card_id)
	if template == null:
		return
	var slot := clampi(int(u.get("slot", 0)), 0, MAX_BOARD_CARDS - 1)
	var col := _slot_column(board_row, slot)
	if col == null or col.get_child_count() > 0:
		return
	var card: CardView = CardViewScene.instantiate() as CardView
	card.setup(template)
	card.board_slot = slot
	var iid := str(u.get("instance_id", ""))
	if iid.is_empty():
		iid = "%s_%d" % [card_id, card.board_slot]
	card.board_instance_id = iid
	var perm: Variant = u.get("permanent_bonus", _BoardUnitStats.empty_permanent_bonus())
	if perm is Dictionary:
		_BoardUnitStats.apply_permanent(card, perm as Dictionary)
	else:
		_BoardUnitStats.apply_permanent(card, _BoardUnitStats.permanent_bonus_from_skills(template))
	card.apply_shop_board_stats()
	card.board_reorder_enabled = _can_reorder_board()
	card.set_interaction_enabled(true)
	_place_card_in_slot(board_row, card, slot)
	_apply_scale_to_card(card)


func _apply_skill_trigger_event(ev: Dictionary) -> void:
	var side: String = str(ev.get("owner", ""))
	var card: CardView = null
	if side == "player":
		card = _find_board_card(str(ev.get("instance_id", "")), int(ev.get("slot", -1)))
	elif side == "enemy":
		card = _find_enemy_card(str(ev.get("instance_id", "")))
	if card == null:
		return
	if ev.has("attack_after"):
		card.set_runtime_attack(int(ev.get("attack_after", 0)))
	if ev.has("hp_after"):
		card.set_runtime_hp(int(ev.get("hp_after", 0)))


func _apply_unit_attack_update_event(ev: Dictionary) -> void:
	var side: String = str(ev.get("owner", ""))
	var card: CardView = null
	if side == "player":
		card = _find_board_card(str(ev.get("instance_id", "")), int(ev.get("slot", -1)))
	elif side == "enemy":
		card = _find_enemy_card(str(ev.get("instance_id", "")))
	if card:
		card.set_runtime_attack(int(ev.get("attack_after", 0)))


func _apply_unit_damage_event(ev: Dictionary) -> void:
	var side: String = str(ev.get("owner", ""))
	var card: CardView = null
	if side == "player":
		card = _find_board_card(str(ev.get("instance_id", "")), int(ev.get("slot", -1)))
	elif side == "enemy":
		card = _find_enemy_card(str(ev.get("instance_id", "")))
	if card:
		card.set_runtime_hp(int(ev.get("hp_after", 0)))


func _apply_unit_died_event(ev: Dictionary) -> void:
	var side: String = str(ev.get("owner", ""))
	var iid := str(ev.get("instance_id", ""))
	var card: CardView = null
	if side == "player":
		card = _find_board_card(iid, int(ev.get("slot", -1)))
	elif side == "enemy":
		card = _find_enemy_card(iid)
	if card != null:
		_remove_card_from_board(card)


func _remove_card_from_board(card: CardView) -> void:
	var p := card.get_parent()
	if p != null:
		p.remove_child(card)
	card.queue_free()
	call_deferred("_refresh_row_layouts")


func _apply_leader_damage_event(ev: Dictionary) -> void:
	var side: String = str(ev.get("owner", ""))
	var hp_after := int(ev.get("hp_after", 0))
	if side == "player":
		_player_leader_hp = hp_after
	elif side == "enemy":
		_enemy_leader_hp = hp_after
	_update_battle_hud()


func _find_board_card(instance_id: String, slot: int = -1) -> CardView:
	if not instance_id.is_empty():
		for s in range(MAX_BOARD_CARDS):
			var col := _slot_column(board_row, s)
			var card := _card_in_slot_column(col)
			if card != null and card.board_instance_id == instance_id:
				return card
	if slot >= 0:
		return _find_board_card_at_slot(slot)
	return null


func _find_enemy_card(instance_id: String, slot: int = -1) -> CardView:
	if _enemy_row == null:
		return null
	if not instance_id.is_empty():
		for s in range(MAX_BOARD_CARDS):
			var col := _slot_column(_enemy_row, s)
			var card := _card_in_slot_column(col)
			if card != null and card.board_instance_id == instance_id:
				return card
	if slot >= 0:
		return _find_enemy_card_at_slot(slot)
	return null


func _find_board_card_at_slot(slot: int) -> CardView:
	var col := _slot_column(board_row, slot)
	return _card_in_slot_column(col)


func _find_enemy_card_at_slot(slot: int) -> CardView:
	var col := _slot_column(_enemy_row, slot)
	return _card_in_slot_column(col)


func _sync_enemy_board_from_result(enemy: Dictionary) -> void:
	if _enemy_row == null:
		return
	var alive_ids: Dictionary = {}
	for u in enemy.get("units", []):
		if u is Dictionary:
			var hp := int(u.get("hp", 0))
			var iid: String = str(u.get("instance_id", ""))
			if hp > 0 and not iid.is_empty():
				alive_ids[iid] = u
	_for_each_card_in_row(_enemy_row, func(card: CardView) -> void:
		var iid := card.board_instance_id
		if not alive_ids.has(iid):
			_remove_card_from_board(card)
		else:
			var u: Dictionary = alive_ids[iid]
			card.set_runtime_hp(int(u.get("hp", card.get_board_hp())))
			card.set_runtime_attack(int(u.get("attack", card.get_board_attack())))
	)


func _sync_board_identities() -> void:
	for slot in range(MAX_BOARD_CARDS):
		var col := _slot_column(board_row, slot)
		if col == null:
			continue
		var card := _card_in_slot_column(col)
		if card == null:
			continue
		card.board_slot = slot
		if card.board_instance_id.is_empty():
			card.assign_board_identity(slot)


func _apply_battle_result(result: Dictionary) -> void:
	var player: Dictionary = result.get("player", {})
	var enemy: Dictionary = result.get("enemy", {})
	_player_leader_hp = int(player.get("leader_hp", _player_leader_hp))
	_enemy_leader_hp = int(enemy.get("leader_hp", _enemy_leader_hp))
	_update_player_hp_ui()

	_restore_player_board_from_snapshot(_pre_battle_board_snapshot)
	_pre_battle_board_snapshot = {}
	call_deferred("_refresh_row_layouts")

	var winner: String = result.get("winner", "draw")
	match winner:
		"player":
			_set_battle_hint("ชนะรอบนี้! Leader เรา %d · ศัตรู %d" % [_player_leader_hp, _enemy_leader_hp])
		"enemy":
			_set_battle_hint("แพ้รอบนี้ Leader เรา %d · ศัตรู %d" % [_player_leader_hp, _enemy_leader_hp])
		_:
			_set_battle_hint("เสมอ — Leader เรา %d · ศัตรู %d" % [_player_leader_hp, _enemy_leader_hp])

	if _player_leader_hp <= 0:
		_game_over_lose()
		return

	await get_tree().create_timer(1.2).timeout
	_start_next_round_after_battle(winner)


func _start_next_round_after_battle(turn_winner: String) -> void:
	if _game_over:
		return
	if turn_winner == "player":
		_gold += WIN_GOLD_BONUS
	_match_turn += 1
	_start_prepare_phase()
	_update_gold_ui()
	match turn_winner:
		"player":
			hint.text = "ชนะเทิร์น +%d ทอง · เทิร์น %d · HP %d" % [WIN_GOLD_BONUS, _match_turn, _player_leader_hp]
		"draw":
			hint.text = "เสมอเทิร์น — ไม่ได้ไม่เสีย · เทิร์น %d · HP %d" % [_match_turn, _player_leader_hp]
		_:
			hint.text = "แพ้เทิร์น · เทิร์น %d · HP %d" % [_match_turn, _player_leader_hp]


func _game_over_lose() -> void:
	_game_over = true
	_resolving_battle = false
	_hide_battle_ui()
	if end_turn_btn:
		end_turn_btn.disabled = true
	_set_battle_log("เลือดหมด — แพ้! กดรีเซ็ตเพื่อเล่นใหม่")
	hint.text = "Game Over — เลือดหมด (กดรีเซ็ต)"


func _on_pvp_join_pressed() -> void:
	if _pvp_mode or _pvp_in_queue:
		return
	if _nakama == null or not await _nakama.ensure_socket():
		hint.text = "ต้องเชื่อม Nakama socket ก่อน (docker compose up)"
		return
	var ok: bool = await _nakama.pvp_join_matchmaker()
	if not ok:
		hint.text = "เข้า matchmaker ไม่สำเร็จ"
		return
	_pvp_in_queue = true
	_update_pvp_status_ui()
	hint.text = "รอคู่ใน matchmaker (2/2)..."


func _on_pvp_leave_pressed() -> void:
	await _leave_pvp_queue_and_match()
	hint.text = "ออกจากคิวแล้ว — กดหาคู่ PvP เพื่อเล่นอีกครั้ง"


func _on_nakama_pvp_matched(_match) -> void:
	_enter_pvp_match(_nakama.get_pvp_match_id())


func _enter_pvp_match(match_id: String) -> void:
	_pvp_in_queue = false
	_pvp_mode = true
	_pvp_match_id = match_id
	_pvp_seen_turn = 0
	_pvp_turn_resolved = false
	_prepare_remaining = PREPARE_DURATION_SEC
	_enemy_leader_hp = ENEMY_LEADER_HP
	_last_enemy_snapshot = {"leader_hp": _enemy_leader_hp, "units": []}
	_sync_pvp_seen_turn_from_server()
	_update_pvp_status_ui()
	hint.text = "จับคู่แล้ว! รอผู้เล่นคนที่ 2..."
	if _nakama != null and _nakama.is_pvp_match_ready():
		hint.text = "จับคู่ครบ 2 คน — เตรียมกระดานแล้วกดจบเทิร์น"


func _leave_pvp_queue_and_match() -> void:
	_pvp_in_queue = false
	_pvp_committed = false
	if _nakama != null:
		_nakama.pvp_leave_matchmaker()
	_pvp_mode = false
	_pvp_match_id = ""
	_pvp_seen_turn = 0
	_update_pvp_status_ui()


func _update_pvp_status_ui() -> void:
	if _pvp_status_label:
		if _pvp_mode:
			_pvp_status_label.text = "PvP: ในแมตช์ (socket)"
		elif _pvp_in_queue:
			_pvp_status_label.text = "PvP: matchmaker..."
		else:
			_pvp_status_label.text = "PvP: ยังไม่จับคู่"
	if _pvp_join_btn:
		_pvp_join_btn.disabled = _pvp_mode or _pvp_in_queue
	if _pvp_leave_btn:
		_pvp_leave_btn.disabled = not _pvp_mode and not _pvp_in_queue
	if end_turn_btn and not _game_over:
		var can_end := _pvp_mode and not _resolving_battle and not _pvp_committed
		if _nakama != null:
			can_end = can_end and _nakama.is_pvp_match_ready()
		end_turn_btn.disabled = not can_end


func _on_reset_pressed() -> void:
	await _leave_pvp_queue_and_match()
	_resolving_battle = false
	_game_over = false
	_match_turn = 0
	_upgrades_bought_this_turn = 0
	_free_upgrade_used_this_turn = false
	_hide_battle_ui()
	if end_turn_btn:
		end_turn_btn.disabled = false
	_player_leader_hp = PLAYER_LEADER_HP
	_enemy_leader_hp = ENEMY_LEADER_HP
	_gold = 0
	_clear_cards_from_slot_row(board_row)
	for c in hand_row.get_children():
		hand_row.remove_child(c)
		c.queue_free()
	_clear_shop_offerings(false)
	_build_prototype_deck()
	_shuffle_deck()
	_start_prepare_phase()
	_update_deck_ui()
	_update_hand_ui()
	_update_gold_ui()
	_update_phase_ui()
	_update_pvp_status_ui()
	hint.text = "รีเซ็ตแล้ว — กดหาคู่ PvP เพื่อเล่น"
	_apply_responsive_layout()


func _update_deck_ui() -> void:
	deck_label.text = "สำรับ: %d" % _deck.size()
