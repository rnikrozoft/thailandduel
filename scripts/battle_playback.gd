class_name BattlePlayback
extends RefCounted
## เล่น timeline events จากผลต่อสู้ PvP บน Arena.

const EVENT_PAUSE_SEC := 0.55


func play(arena: Node, result: Dictionary) -> void:
	if arena == null or result.is_empty():
		return
	if arena.has_method("_reset_battle_timer"):
		arena.call("_reset_battle_timer")
	var events: Array = result.get("events", []) as Array
	for ev in events:
		if ev is Dictionary:
			_show_event(arena, ev)
			if arena.has_method("_advance_battle_timer"):
				arena.call("_advance_battle_timer")
			if arena.has_method("get_tree"):
				await arena.get_tree().create_timer(EVENT_PAUSE_SEC).timeout
	if arena.has_method("_apply_battle_result"):
		arena.call("_apply_battle_result", result)


func _show_event(arena: Node, ev: Dictionary) -> void:
	var t: String = str(ev.get("type", ""))
	var msg: String = str(ev.get("message", ""))
	var slot := int(ev.get("slot", 0))
	match t:
		"combat_start":
			_log(arena, "เริ่มต่อสู้! (ซ้ายตรงซ้าย · สลับสล็อตซ้ายไปขวา)")
		"board_rush":
			var rush_owner: String = str(ev.get("owner", ""))
			var who_r := "คุณ" if rush_owner == "player" else "ศัตรู"
			_log(arena, "%s บุกรวม ATK %d (สนามศัตรูว่าง)" % [who_r, int(ev.get("amount", 0))])
		"turn_draw":
			_log(arena, "สนามว่างทั้งคู่ — เสมอเทิร์น (ไม่ได้ไม่เสีย)")
		"initiative":
			_log(arena, _initiative_text(ev))
		"unit_attack":
			if arena.has_method("_play_attack_animation"):
				await arena.call("_play_attack_animation", ev)
			_log(arena, _attack_text(ev))
		"skill_trigger":
			var skill_id: String = str(ev.get("skill_id", ev.get("reason", "")))
			var who_s := "คุณ" if str(ev.get("owner", "")) == "player" else "ศัตรู"
			_log(arena, "สกิล [%s] — %s" % [skill_id, who_s])
			if arena.has_method("_apply_skill_trigger_event"):
				arena.call("_apply_skill_trigger_event", ev)
		"unit_attack_update":
			if arena.has_method("_apply_unit_attack_update_event"):
				arena.call("_apply_unit_attack_update_event", ev)
			var atk_owner: String = str(ev.get("owner", ""))
			var who_a := "คุณ" if atk_owner == "player" else "ศัตรู"
			_log(arena, "%s เหลือพลังโจมตี %d" % [who_a, int(ev.get("attack_after", 0))])
		"unit_damage":
			var owner: String = str(ev.get("owner", ""))
			var who := "คุณ" if owner == "player" else "ศัตรู"
			_log(arena, "%s โดน %d เหลือ HP %d" % [
				who, int(ev.get("amount", 0)), int(ev.get("hp_after", 0))
			])
			if arena.has_method("_apply_unit_damage_event"):
				arena.call("_apply_unit_damage_event", ev)
		"unit_died":
			var owner_d: String = str(ev.get("owner", ""))
			var who_d := "คุณ" if owner_d == "player" else "ศัตรู"
			_log(arena, "การ์ด %s ถูกทำลาย" % who_d)
			if arena.has_method("_apply_unit_died_event"):
				arena.call("_apply_unit_died_event", ev)
		"leader_damage":
			var owner_l: String = str(ev.get("owner", ""))
			var target := "Leader คุณ" if owner_l == "player" else "Leader ศัตรู"
			_log(arena, "%s โดน -%d (เหลือ %d)" % [
				target, int(ev.get("amount", 0)), int(ev.get("hp_after", 0))
			])
			if arena.has_method("_apply_leader_damage_event"):
				arena.call("_apply_leader_damage_event", ev)
		"combat_end":
			_log(arena, "จบการต่อสู้")
		"slot_fight":
			_log(arena, "สล็อต %d — ชนกัน" % slot)
			if arena.has_method("_highlight_battle_slot"):
				arena.call("_highlight_battle_slot", slot)
		_:
			if not msg.is_empty():
				_log(arena, msg)


func _initiative_text(ev: Dictionary) -> String:
	var who := "คุณ" if str(ev.get("owner", "")) == "player" else "ศัตรู"
	var reason: String = str(ev.get("reason", ""))
	match reason:
		"more_units":
			return "%s ออกก่อน — การ์ดบนสนามมากกว่า" % who
		"first_atk":
			return "%s ออกก่อน — ATK ใบซ้ายสุดสูงกว่า" % who
		"total_power":
			return "%s ออกก่อน — พลังรวมสูงกว่า" % who
		"random":
			return "%s ออกก่อน — สุ่ม" % who
		_:
			return "%s ได้เริ่ม Action ก่อน" % who


func _attack_text(ev: Dictionary) -> String:
	var who := "คุณ" if str(ev.get("owner", "")) == "player" else "ศัตรู"
	var strike := int(ev.get("amount", 0))
	var atk_after := int(ev.get("attack_after", -1))
	var tgt_id: String = str(ev.get("target_instance_id", ""))
	if tgt_id.is_empty():
		return "%s โจมตี Leader" % who
	var tgt_owner: String = str(ev.get("target_owner", ""))
	var tgt_who := "คุณ" if tgt_owner == "player" else "ศัตรู"
	if atk_after >= 0:
		return "%s โจมตี %s (%d) → เหลือ ATK %d" % [who, tgt_who, strike, atk_after]
	return "%s โจมตีการ์ด %s" % [who, tgt_who]


func _log(arena: Node, text: String) -> void:
	if arena.has_method("_set_battle_log"):
		arena.call("_set_battle_log", text)
	elif arena.has_method("_set_battle_hint"):
		arena.call("_set_battle_hint", text)
