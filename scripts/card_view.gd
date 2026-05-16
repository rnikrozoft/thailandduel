class_name CardView
extends Control

const CARD_SIZE := Vector2(200, 280)
const DRAG_START_THRESHOLD := 10.0
const REORDER_DRAG_THRESHOLD := 14.0
## กดค้างแล้วไม่ขยับ → แสดง popup รายละเอียด
const LONG_PRESS_DETAIL_SEC := 0.38

var data: CardData
## ค่าบนสนามระหว่างรอบ (แยกจาก CardData resource)
var runtime_hp: int = -1
var runtime_attack: int = -1
## บัฟถาวรข้ามรอบ (จากสกิลประเภท permanent — ดู BoardUnitStats)
var permanent_attack_bonus: int = 0
var permanent_hp_bonus: int = 0
var board_instance_id: String = ""
var board_slot: int = -1
var face_up: bool = true
## เปิดเมื่อการ์ดอยู่บนสนามและเฟสอนุญาต — คลิกลากเพื่อสลับตำแหน่ง (ลากไกล+ปล่อยบนร้าน = ขาย)
var board_reorder_enabled: bool = false

var _press_global: Vector2
## กดซ้ายบนการ์ดแล้ว — รับปล่อยปุ่มใน _input ด้วย เพราะเคอร์เซอร์อาจออกนอกการ์ด / ScrollContainer แย่ง drag
var _armed_left_click: bool = false
var _long_press_detail_timer: Timer
var _detail_popup_shown: bool = false
var _interaction_enabled: bool = true
var _detail_preview: bool = false
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO
var _drag_home_parent: Node = null
var _drag_home_index: int = 0

var _back_layer: TextureRect
var _root_panel: PanelContainer
var _name_label: Label
var _subtitle_label: Label
var _cost_label: Label
var _atk_label: Label
var _hp_label: Label
var _ability_label: Label
var _faction_bottom: Label
var _faction_icon: ColorRect
var _art_region: ColorRect
var _stats_row: HBoxContainer
var _ability_wrap: PanelContainer
## ชั้นรับคลิกเมาส์ทับทั้งใบ (Control เปล่า — บางแพลตฟอร์มไม่รับคลิกที่ ColorRect โปร่งใส)
var _hit_area: Control

## ย่อขนาดด้วย layout เท่านั้น (ไม่ใช้ scale — scale ทำให้คลิกเมาส์ไม่ตรงภาพ)
## row_cap: ย่อเพิ่มเมื่อแถวใบเยอะให้พอดีความกว้าง (0–1)
func configure_responsive_scale(viewport_width: float, row_cap: float = 1.0) -> void:
	var mult := 1.0
	if viewport_width < 400.0:
		mult = 0.66
	elif viewport_width < 540.0:
		mult = 0.78
	elif viewport_width < 720.0:
		mult = 0.88
	elif viewport_width < 960.0:
		mult = 0.94
	mult = clampf(minf(mult, row_cap), 0.24, 1.0)
	pivot_offset = Vector2.ZERO
	scale = Vector2.ONE
	var scaled := CARD_SIZE * mult
	custom_minimum_size = scaled
	size = scaled
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	update_minimum_size()


func _get_minimum_size() -> Vector2:
	if custom_minimum_size.x > 0.0 or custom_minimum_size.y > 0.0:
		return custom_minimum_size
	return CARD_SIZE


func _ready() -> void:
	scale = Vector2.ONE
	custom_minimum_size = Vector2.ZERO
	size = CARD_SIZE
	focus_mode = Control.FOCUS_CLICK
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)
	set_process_input(false)
	_long_press_detail_timer = Timer.new()
	_long_press_detail_timer.one_shot = true
	_long_press_detail_timer.wait_time = LONG_PRESS_DETAIL_SEC
	_long_press_detail_timer.timeout.connect(_on_long_press_detail_timeout)
	add_child(_long_press_detail_timer)
	_build_ui()
	if data != null:
		_apply_data()
	_refresh_face()


func setup(card: CardData) -> void:
	data = card
	if is_node_ready():
		_apply_data()


func _apply_data() -> void:
	if data == null or _cost_label == null:
		return
	_name_label.text = data.display_name
	_subtitle_label.text = data.subtitle
	_name_label.visible = false
	_subtitle_label.visible = false
	_cost_label.text = str(data.cost)
	_faction_bottom.text = data.faction
	_faction_bottom.visible = false
	_ability_label.text = data.ability_text
	_refresh_stat_labels()
	_faction_icon.color = _faction_color(data.faction)
	tooltip_text = "%s · %s · %s" % [data.display_name, data.card_type, data.faction]
	if _ability_wrap != null:
		_ability_wrap.visible = false

func _faction_color(faction: String) -> Color:
	match faction.to_lower():
		"prayut":
			return Color(0.45, 0.55, 0.35)
		"thaksin":
			return Color(0.75, 0.25, 0.25)
		"thanathorn":
			return Color(0.35, 0.45, 0.75)
		"bigpom":
			return Color(0.55, 0.4, 0.65)
		"chuan":
			return Color(0.85, 0.75, 0.35)
		"neutral":
			return Color(0.55, 0.55, 0.58)
		_:
			return Color(0.4, 0.42, 0.48)

func _make_subtree_ignore_mouse(root: Control) -> void:
	var stack: Array[Control] = [root]
	while not stack.is_empty():
		var node: Control = stack.pop_back()
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for child in node.get_children():
			if child is Control:
				stack.append(child)

func _stat_badge(is_atk: bool) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.11, 0.15)
	sb.border_color = Color(0.82, 0.55, 0.2) if is_atk else Color(0.72, 0.22, 0.22)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(48, 40)
	var l := Label.new()
	l.name = "Label"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Color(0.98, 0.98, 1))
	p.add_child(l)
	return p

func _build_ui() -> void:
	_root_panel = PanelContainer.new()
	_root_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_panel.offset_left = 3
	_root_panel.offset_top = 3
	_root_panel.offset_right = -3
	_root_panel.offset_bottom = -3
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12)
	sb.border_color = Color(0.18, 0.2, 0.26)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	_root_panel.add_theme_stylebox_override("panel", sb)
	add_child(_root_panel)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_root_panel.add_child(margin)

	var v := VBoxContainer.new()
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	margin.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	v.add_child(top)

	var cost_panel := PanelContainer.new()
	var c_sb := StyleBoxFlat.new()
	c_sb.bg_color = Color(0.12, 0.14, 0.2)
	c_sb.border_color = Color(0.75, 0.62, 0.28)
	c_sb.set_border_width_all(2)
	c_sb.set_corner_radius_all(4)
	cost_panel.add_theme_stylebox_override("panel", c_sb)
	cost_panel.custom_minimum_size = Vector2(44, 44)
	top.add_child(cost_panel)
	_cost_label = Label.new()
	_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cost_label.add_theme_font_size_override("font_size", 20)
	_cost_label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.98))
	cost_panel.add_child(_cost_label)

	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(top_spacer)

	_faction_icon = ColorRect.new()
	_faction_icon.custom_minimum_size = Vector2(40, 40)
	_faction_icon.color = Color(0.5, 0.5, 0.55)
	top.add_child(_faction_icon)

	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.add_theme_font_size_override("font_size", 15)
	_name_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_name_label.visible = false
	v.add_child(_name_label)

	_subtitle_label = Label.new()
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_font_size_override("font_size", 11)
	_subtitle_label.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	_subtitle_label.visible = false
	v.add_child(_subtitle_label)

	_art_region = ColorRect.new()
	_art_region.custom_minimum_size = Vector2(0, 72)
	_art_region.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_region.color = Color(0.05, 0.06, 0.09)
	v.add_child(_art_region)

	_stats_row = HBoxContainer.new()
	_stats_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_row.add_theme_constant_override("separation", 10)
	_stats_row.custom_minimum_size.y = 40
	v.add_child(_stats_row)

	var atk_panel := _stat_badge(true)
	_stats_row.add_child(atk_panel)
	_atk_label = atk_panel.get_node("Label")

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_row.add_child(spacer)

	var hp_panel := _stat_badge(false)
	_stats_row.add_child(hp_panel)
	_hp_label = hp_panel.get_node("Label")

	_ability_wrap = PanelContainer.new()
	var a_sb := StyleBoxFlat.new()
	a_sb.bg_color = Color(0.06, 0.07, 0.1)
	a_sb.border_color = Color(0.2, 0.22, 0.28)
	a_sb.set_border_width_all(1)
	_ability_wrap.add_theme_stylebox_override("panel", a_sb)
	_ability_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ability_wrap.visible = false
	v.add_child(_ability_wrap)

	_ability_label = Label.new()
	_ability_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ability_label.add_theme_font_size_override("font_size", 10)
	_ability_label.add_theme_color_override("font_color", Color(0.88, 0.9, 0.94))
	_ability_wrap.add_child(_ability_label)

	_faction_bottom = Label.new()
	_faction_bottom.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_faction_bottom.add_theme_font_size_override("font_size", 10)
	_faction_bottom.add_theme_color_override("font_color", Color(0.65, 0.68, 0.75))
	_faction_bottom.visible = false
	v.add_child(_faction_bottom)

	_back_layer = TextureRect.new()
	_back_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_back_layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_back_layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_back_layer.texture = load("res://assets/Screenshot 2026-05-16 124303.png") as Texture2D
	_back_layer.visible = false
	add_child(_back_layer)
	_back_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_back_layer.gui_input.connect(_on_back_gui_input)

	_make_subtree_ignore_mouse(_root_panel)

	_hit_area = Control.new()
	_hit_area.name = "HitArea"
	_hit_area.mouse_filter = Control.MOUSE_FILTER_STOP
	_hit_area.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hit_area.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hit_area.gui_input.connect(_on_hit_area_gui_input)
	add_child(_hit_area)
	move_child(_hit_area, -1)

	call_deferred("_deferred_apply_viewport_scale")


func _deferred_apply_viewport_scale() -> void:
	if _detail_preview:
		apply_detail_preview_scale()
		return
	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null and arena.has_method("_apply_scale_to_card"):
		arena._apply_scale_to_card(self)
		return
	var vp := get_viewport()
	if vp:
		configure_responsive_scale(vp.get_visible_rect().size.x, 0.45)

func _refresh_face() -> void:
	_back_layer.visible = not face_up
	_root_panel.visible = face_up
	if _hit_area != null:
		_hit_area.visible = face_up
		_hit_area.mouse_filter = Control.MOUSE_FILTER_STOP if face_up else Control.MOUSE_FILTER_IGNORE
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_interaction_enabled(enabled: bool) -> void:
	_interaction_enabled = enabled
	if _hit_area != null:
		_hit_area.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
		_hit_area.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if enabled else Control.CURSOR_ARROW


func is_detail_preview() -> bool:
	return _detail_preview


func get_board_attack() -> int:
	if runtime_attack >= 0:
		return runtime_attack
	return _effective_attack()


func get_board_hp() -> int:
	if runtime_hp >= 0:
		return runtime_hp
	return _effective_hp()


func get_effective_attack() -> int:
	return _effective_attack()


func get_effective_hp() -> int:
	return _effective_hp()


func _effective_attack() -> int:
	if data == null:
		return 0
	return data.attack + permanent_attack_bonus


func _effective_hp() -> int:
	if data == null:
		return 0
	return data.hp + permanent_hp_bonus


func apply_shop_board_stats() -> void:
	if data == null:
		return
	set_runtime_attack(get_effective_attack())
	set_runtime_hp(get_effective_hp())


func set_runtime_hp(value: int) -> void:
	runtime_hp = maxi(0, value)
	_refresh_stat_labels()


func set_runtime_attack(value: int) -> void:
	runtime_attack = maxi(0, value)
	_refresh_stat_labels()


func reset_board_state() -> void:
	runtime_hp = -1
	runtime_attack = -1
	permanent_attack_bonus = 0
	permanent_hp_bonus = 0
	board_instance_id = ""
	board_slot = -1


func assign_board_identity(slot: int) -> void:
	if data == null:
		return
	board_slot = slot
	board_instance_id = "%s_%d" % [data.id, slot]
	apply_shop_board_stats()


func _refresh_stat_labels() -> void:
	if data == null or _atk_label == null or _hp_label == null:
		return
	var show_stats := data.attack > 0 or data.hp > 0 or runtime_hp >= 0 or runtime_attack >= 0
	if show_stats:
		_atk_label.text = str(get_board_attack())
		_hp_label.text = str(get_board_hp())
	else:
		_atk_label.text = "–"
		_hp_label.text = "–"


func set_detail_preview(enabled: bool) -> void:
	_detail_preview = enabled
	if enabled and is_node_ready():
		apply_detail_preview_scale()


func apply_detail_preview_scale() -> void:
	pivot_offset = Vector2.ZERO
	scale = Vector2.ONE
	custom_minimum_size = CARD_SIZE
	size = CARD_SIZE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	update_minimum_size()


func toggle_face() -> void:
	face_up = not face_up
	_refresh_face()


func _hide_detail_popup() -> void:
	_detail_popup_shown = false
	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null and arena.has_method("hide_card_detail"):
		arena.hide_card_detail()


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _process(_delta: float) -> void:
	if not _dragging:
		return
	global_position = get_global_mouse_position() + _drag_offset
	# ตอนลากปล่อยเมาส์นอกการ์ด — _input อาจไม่ถูกเรียก จึงเช็คปุ่มโดยตรง
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_end_drag()


func _input(event: InputEvent) -> void:
	if _dragging:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_end_drag()
			_mark_input_handled()
		return
	if not _armed_left_click:
		return
	if not face_up:
		_reset_left_armed()
		return
	if event is InputEventMouseMotion:
		if get_global_mouse_position().distance_to(_press_global) >= DRAG_START_THRESHOLD:
			_long_press_detail_timer.stop()
			_hide_detail_popup()
			_start_drag()
			_mark_input_handled()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_finish_left_pointer(event)


func _finish_left_pointer(_event: InputEvent) -> void:
	if _dragging:
		_end_drag()
		return
	if not _armed_left_click:
		return
	_long_press_detail_timer.stop()
	_hide_detail_popup()
	_armed_left_click = false
	set_process_input(false)
	_mark_input_handled()


func _start_drag() -> void:
	if _dragging or _drag_home_parent != null:
		return
	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null and arena.has_method("can_start_card_drag"):
		if not arena.can_start_card_drag(self):
			return
	_hide_detail_popup()
	_dragging = true
	_armed_left_click = false
	set_process_input(true)
	_drag_home_parent = get_parent()
	_drag_home_index = get_index()
	_drag_offset = global_position - get_global_mouse_position()
	var layer: Node = _drag_home_parent
	if arena != null and arena.has_method("get_drag_layer"):
		layer = arena.get_drag_layer()
	var gp := global_position
	_drag_home_parent.remove_child(self)
	(layer as Node).add_child(self)
	global_position = gp
	z_index = 256
	modulate = Color(1.0, 1.0, 1.0, 0.9)
	if _hit_area != null:
		_hit_area.mouse_default_cursor_shape = Control.CURSOR_DRAG
	set_process(true)


func _end_drag() -> void:
	if not _dragging:
		return
	_hide_detail_popup()
	_dragging = false
	set_process(false)
	z_index = 0
	modulate = Color.WHITE
	if _hit_area != null:
		_hit_area.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var release_global := get_global_mouse_position()
	var home_parent := _drag_home_parent
	var home_index := _drag_home_index
	_drag_home_parent = null
	_drag_home_index = 0
	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null and arena.has_method("handle_card_drop"):
		arena.handle_card_drop(self, release_global, home_parent, home_index)
	elif home_parent != null and is_instance_valid(home_parent):
		home_parent.add_child(self)
		home_parent.move_child(self, clampi(home_index, 0, home_parent.get_child_count() - 1))


func cancel_drag_and_return_home() -> void:
	if not _dragging and _drag_home_parent == null:
		return
	var home_parent := _drag_home_parent
	var home_index := _drag_home_index
	_dragging = false
	set_process(false)
	set_process_input(false)
	z_index = 0
	modulate = Color.WHITE
	_drag_home_parent = null
	_drag_home_index = 0
	if _hit_area != null:
		_hit_area.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if get_parent() != null:
		get_parent().remove_child(self)
	if home_parent != null and is_instance_valid(home_parent):
		home_parent.add_child(self)
		home_parent.move_child(self, clampi(home_index, 0, home_parent.get_child_count() - 1))


func _on_long_press_detail_timeout() -> void:
	if not _armed_left_click or not face_up or _dragging:
		return
	if get_global_mouse_position().distance_to(_press_global) >= DRAG_START_THRESHOLD:
		return
	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null and arena.has_method("show_card_detail"):
		arena.show_card_detail(self)
		_detail_popup_shown = true
	_mark_input_handled()


func _reset_left_armed() -> void:
	if _long_press_detail_timer:
		_long_press_detail_timer.stop()
	_hide_detail_popup()
	_armed_left_click = false
	set_process_input(false)
	if _dragging:
		cancel_drag_and_return_home()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_reset_left_armed()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_left_armed()


func _on_hit_area_gui_input(event: InputEvent) -> void:
	if not face_up or not _interaction_enabled:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			accept_event()
			toggle_face()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		accept_event()
		if event.pressed:
			_press_global = get_global_mouse_position()
			_detail_popup_shown = false
			_armed_left_click = true
			_long_press_detail_timer.start()
			set_process_input(true)
		elif _armed_left_click:
			_finish_left_pointer(event)
	elif event is InputEventMouseMotion and _armed_left_click:
		if get_global_mouse_position().distance_to(_press_global) >= DRAG_START_THRESHOLD:
			_long_press_detail_timer.stop()
			_hide_detail_popup()


func reorder_at_global_x(mouse_x: float) -> void:
	var row := get_parent()
	if row == null:
		return
	var target_idx := 0
	for i in row.get_child_count():
		var sib: Control = row.get_child(i) as Control
		if sib == self:
			continue
		var mid_x := sib.global_position.x + sib.size.x * 0.5
		if mouse_x > mid_x:
			target_idx = i + 1
	target_idx = clampi(target_idx, 0, row.get_child_count() - 1)
	row.move_child(self, target_idx)


func _reorder_within_parent_row() -> void:
	reorder_at_global_x(get_global_mouse_position().x)


func _on_back_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			toggle_face()


func play_attack_lunge(target: CardView) -> void:
	if target == null:
		return
	var aim := target.global_position + target.size * 0.5 - size * 0.5
	await _run_attack_lunge(aim)
	await target.play_impact_shake()


func play_attack_lunge_to_center(target_global_center: Vector2) -> void:
	await _run_attack_lunge(target_global_center - size * 0.5)


func _run_attack_lunge(aim_top_left: Vector2) -> void:
	if _dragging:
		return
	var arena := get_tree().get_first_node_in_group("arena")
	var layer: Node = get_parent()
	if arena != null and arena.has_method("get_drag_layer"):
		layer = arena.get_drag_layer()
	if layer == null:
		return
	var home_parent := get_parent()
	var home_index := get_index()
	var start_global := global_position
	var hit_global := start_global.lerp(aim_top_left, 0.78)
	var orig_modulate := modulate
	home_parent.remove_child(self)
	layer.add_child(self)
	global_position = start_global
	z_index = 200
	modulate = Color(1.12, 1.08, 0.92)
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_BACK)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "global_position", hit_global, 0.14)
	tween.tween_property(self, "modulate", Color(1.35, 1.15, 0.7), 0.05)
	tween.tween_property(self, "global_position", start_global, 0.2).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(self, "modulate", orig_modulate, 0.2)
	await tween.finished
	if is_instance_valid(home_parent):
		if get_parent() != null:
			get_parent().remove_child(self)
		home_parent.add_child(self)
		home_parent.move_child(self, clampi(home_index, 0, maxi(0, home_parent.get_child_count() - 1)))
		position = Vector2.ZERO
	z_index = 0
	if arena != null and arena.has_method("_refresh_row_layouts"):
		arena.call_deferred("_refresh_row_layouts")


func play_impact_shake() -> void:
	var orig_pos := position
	var orig_mod := modulate
	var tween := create_tween()
	tween.tween_property(self, "position", orig_pos + Vector2(10, 0), 0.04)
	tween.tween_property(self, "modulate", Color(1.4, 0.55, 0.5), 0.04)
	tween.tween_property(self, "position", orig_pos + Vector2(-8, 2), 0.05)
	tween.tween_property(self, "position", orig_pos, 0.06)
	tween.parallel().tween_property(self, "modulate", orig_mod, 0.08)
	await tween.finished
