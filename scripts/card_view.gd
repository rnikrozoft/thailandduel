class_name CardView
extends Control

signal activated(view: CardView)

const CARD_SIZE := Vector2(200, 280)
const REORDER_DRAG_THRESHOLD := 14.0
## ลากจากมือ/สนามแล้วปล่อยบนร้าน — ขายการ์ด (Arena.consume_sell_drop_if_on_shop)
const SELL_DRAG_THRESHOLD := 28.0
## กดค้างบนหน้าการ์ด → พลิกดูหลัง (ไม่ส่ง activated)
const LONG_PRESS_FLIP_SEC := 0.45

var data: CardData
var face_up: bool = true
## เปิดเมื่อการ์ดอยู่บนสนามและเฟสอนุญาต — คลิกลากเพื่อสลับตำแหน่ง (ลากไกล+ปล่อยบนร้าน = ขาย)
var board_reorder_enabled: bool = false

var _press_global: Vector2
## กดซ้ายบนการ์ดแล้ว — รับปล่อยปุ่มใน _input ด้วย เพราะเคอร์เซอร์อาจออกนอกการ์ด / ScrollContainer แย่ง drag
var _armed_left_click: bool = false
var _long_press_flip_timer: Timer
## long-press พลิกแล้ว — ปล่อยปุ่มครั้งนี้ไม่ส่ง activated
var _long_press_flip_consumed: bool = false

var _back_layer: TextureRect
var _root_panel: PanelContainer
var _name_label: Label
var _subtitle_label: Label
var _type_banner: Label
var _cost_label: Label
var _atk_label: Label
var _hp_label: Label
var _ability_label: Label
var _faction_bottom: Label
var _faction_icon: ColorRect
var _art_region: ColorRect

## scale ทั้งใบ — ขนาดในเลย์เอาต์ใช้ _get_minimum_size() ให้สอดคล้อง (ไม่ลากแผงเลื่อนเพราะ layout ยัง 200px)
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
	pivot_offset = CARD_SIZE * 0.5
	scale = Vector2(mult, mult)
	custom_minimum_size = Vector2.ZERO
	update_minimum_size()


func _get_minimum_size() -> Vector2:
	return Vector2(CARD_SIZE.x * scale.x, CARD_SIZE.y * scale.y)


func _ready() -> void:
	scale = Vector2.ONE
	custom_minimum_size = Vector2.ZERO
	size = CARD_SIZE
	focus_mode = Control.FOCUS_CLICK
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process_input(false)
	_long_press_flip_timer = Timer.new()
	_long_press_flip_timer.one_shot = true
	_long_press_flip_timer.wait_time = LONG_PRESS_FLIP_SEC
	_long_press_flip_timer.timeout.connect(_on_long_press_flip_timeout)
	add_child(_long_press_flip_timer)
	_build_ui()
	_refresh_face()

func setup(card: CardData) -> void:
	data = card
	if not is_node_ready():
		await ready
	_apply_data()

func _apply_data() -> void:
	if data == null:
		return
	_name_label.text = data.display_name
	_subtitle_label.text = data.subtitle
	_type_banner.text = data.card_type
	_cost_label.text = str(data.cost)
	_faction_bottom.text = data.faction
	_ability_label.text = data.ability_text
	var show_stats := data.attack > 0 or data.hp > 0
	var stats_row: Control = _atk_label.get_parent().get_parent() as Control
	stats_row.visible = show_stats
	if show_stats:
		_atk_label.text = str(data.attack)
		_hp_label.text = str(data.hp)
	_faction_icon.color = _faction_color(data.faction)
	tooltip_text = "%s\n%s" % [data.display_name, data.ability_text]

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
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_root_panel.add_child(margin)

	var v := VBoxContainer.new()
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

	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(center)
	var type_wrap := PanelContainer.new()
	var t_sb := StyleBoxFlat.new()
	t_sb.bg_color = Color(0.06, 0.07, 0.1)
	t_sb.border_color = Color(0.25, 0.28, 0.35)
	t_sb.set_border_width_all(1)
	t_sb.set_corner_radius_all(2)
	type_wrap.add_theme_stylebox_override("panel", t_sb)
	center.add_child(type_wrap)
	_type_banner = Label.new()
	_type_banner.add_theme_font_size_override("font_size", 11)
	_type_banner.add_theme_color_override("font_color", Color(0.92, 0.92, 0.96))
	type_wrap.add_child(_type_banner)

	_faction_icon = ColorRect.new()
	_faction_icon.custom_minimum_size = Vector2(40, 40)
	_faction_icon.color = Color(0.5, 0.5, 0.55)
	top.add_child(_faction_icon)

	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.add_theme_font_size_override("font_size", 15)
	_name_label.add_theme_color_override("font_color", Color(1, 1, 1))
	v.add_child(_name_label)

	_subtitle_label = Label.new()
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_font_size_override("font_size", 11)
	_subtitle_label.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	v.add_child(_subtitle_label)

	_art_region = ColorRect.new()
	_art_region.custom_minimum_size = Vector2(0, 96)
	_art_region.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_region.color = Color(0.05, 0.06, 0.09)
	v.add_child(_art_region)

	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 10)
	v.add_child(stats)

	var atk_panel := _stat_badge(true)
	stats.add_child(atk_panel)
	_atk_label = atk_panel.get_node("Label")

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_child(spacer)

	var hp_panel := _stat_badge(false)
	stats.add_child(hp_panel)
	_hp_label = hp_panel.get_node("Label")

	var ability_wrap := PanelContainer.new()
	var a_sb := StyleBoxFlat.new()
	a_sb.bg_color = Color(0.06, 0.07, 0.1)
	a_sb.border_color = Color(0.2, 0.22, 0.28)
	a_sb.set_border_width_all(1)
	ability_wrap.add_theme_stylebox_override("panel", a_sb)
	ability_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(ability_wrap)

	_ability_label = Label.new()
	_ability_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ability_label.add_theme_font_size_override("font_size", 10)
	_ability_label.add_theme_color_override("font_color", Color(0.88, 0.9, 0.94))
	ability_wrap.add_child(_ability_label)

	_faction_bottom = Label.new()
	_faction_bottom.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_faction_bottom.add_theme_font_size_override("font_size", 10)
	_faction_bottom.add_theme_color_override("font_color", Color(0.65, 0.68, 0.75))
	v.add_child(_faction_bottom)

	_back_layer = TextureRect.new()
	_back_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_back_layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_back_layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_back_layer.texture = load("res://assets/card_back.png") as Texture2D
	_back_layer.visible = false
	add_child(_back_layer)
	_back_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_back_layer.gui_input.connect(_on_back_gui_input)

	_make_subtree_ignore_mouse(_root_panel)
	gui_input.connect(_on_front_gui_input)
	call_deferred("_deferred_apply_viewport_scale")


func _deferred_apply_viewport_scale() -> void:
	var vp := get_viewport()
	if vp:
		configure_responsive_scale(vp.get_visible_rect().size.x)

func _refresh_face() -> void:
	_back_layer.visible = not face_up
	_root_panel.visible = face_up
	if face_up:
		mouse_filter = Control.MOUSE_FILTER_STOP
	else:
		mouse_filter = Control.MOUSE_FILTER_STOP

func toggle_face() -> void:
	face_up = not face_up
	_refresh_face()


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not _armed_left_click:
		return
	if not face_up:
		_reset_left_armed()
		return
	# ลดโอกาสที่ ScrollContainer แย่ง drag ขณะลากสลับตำแหน่งบนสนาม
	if event is InputEventMouseMotion:
		if get_global_mouse_position().distance_to(_press_global) >= REORDER_DRAG_THRESHOLD:
			_long_press_flip_timer.stop()
			if board_reorder_enabled:
				_mark_input_handled()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_finish_left_pointer(event)


func _finish_left_pointer(_event: InputEvent) -> void:
	if not _armed_left_click:
		return
	_long_press_flip_timer.stop()
	_armed_left_click = false
	set_process_input(false)
	if _long_press_flip_consumed:
		_long_press_flip_consumed = false
		_mark_input_handled()
		return
	var release_global := get_global_mouse_position()
	var released_dist := release_global.distance_to(_press_global)
	if released_dist >= SELL_DRAG_THRESHOLD:
		var arena := get_tree().get_first_node_in_group("arena")
		if arena != null and arena.has_method("consume_sell_drop_if_on_shop"):
			if arena.consume_sell_drop_if_on_shop(self, release_global):
				_mark_input_handled()
				return
	if board_reorder_enabled and released_dist >= REORDER_DRAG_THRESHOLD:
		_reorder_within_parent_row()
		_mark_input_handled()
		return
	activated.emit(self)
	_mark_input_handled()


func _on_long_press_flip_timeout() -> void:
	if not _armed_left_click or not face_up:
		return
	if get_global_mouse_position().distance_to(_press_global) >= REORDER_DRAG_THRESHOLD:
		return
	toggle_face()
	_long_press_flip_consumed = true
	_mark_input_handled()


func _reset_left_armed() -> void:
	if _long_press_flip_timer:
		_long_press_flip_timer.stop()
	_armed_left_click = false
	_long_press_flip_consumed = false
	set_process_input(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_reset_left_armed()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_left_armed()


func _on_front_gui_input(event: InputEvent) -> void:
	if not face_up:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_press_global = get_global_mouse_position()
			_long_press_flip_consumed = false
			_armed_left_click = true
			_long_press_flip_timer.start()
			set_process_input(true)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			toggle_face()


func _reorder_within_parent_row() -> void:
	var row := get_parent()
	if row == null:
		return
	var mouse_x := get_global_mouse_position().x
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

func _on_back_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			toggle_face()
