extends Control

const CardViewScene := preload("res://scenes/card_view.tscn")

const MAX_HAND_FOR_SHOP := 10
const MAX_BOARD_CARDS := 6
const SHOP_OFFER_COUNT := 6
const PREPARE_DURATION_SEC := 60.0
const SELL_GOLD_REFUND := 1

enum Phase { PREPARE, COMBAT }

@onready var hand_row: HBoxContainer = %HandRow
@onready var board_row: HBoxContainer = %BoardRow
@onready var shop_row: HBoxContainer = %ShopRow
@onready var shop_panel: PanelContainer = %ShopPanel
@onready var reroll_shop_btn: Button = %RerollShopBtn
@onready var opponent_area: PanelContainer = %OpponentArea
@onready var deck_label: Label = %DeckCount
@onready var hand_count_label: Label = %HandCount
@onready var prepare_label: Label = %PrepareCountdown
@onready var hint: Label = %Hint
@onready var gold_label: Label = %GoldCount
@onready var _content_width_clamp: Control = %ContentWidthClamp
@onready var _shop_scroll: ScrollContainer = %ShopScroll
@onready var _board_scroll: ScrollContainer = %BoardScroll
@onready var _hand_scroll: ScrollContainer = %HandScroll
@onready var _shop_row_center: CenterContainer = %ShopRowCenter
@onready var _board_row_center: CenterContainer = %BoardRowCenter
@onready var _hand_row_center: CenterContainer = %HandRowCenter

var _deck: Array[CardData] = []
var _phase: Phase = Phase.PREPARE
var _prepare_remaining: float = PREPARE_DURATION_SEC
## กดจบเทิร์นแล้วห้ามลากสลับตำแหน่งบนสนาม (จนกว่าจะรีเซ็ต / รอบถัดไป)
var _board_reorder_locked: bool = false
var _layout_column_width: float = 1000.0
var _gold: int = 0

func _ready() -> void:
	add_to_group("arena")
	_build_prototype_deck()
	_shuffle_deck()
	_start_prepare_phase()
	_update_deck_ui()
	_update_hand_ui()
	_update_gold_ui()
	_update_phase_ui()
	hint.text = (
		"ไม่มีการจั่วทุกเทิร์น — ซื้อจากร้านในเฟสเตรียมเท่านั้น (มือสูงสุด 10 สำหรับซื้อจากร้าน, เอฟเฟกต์ล้นได้) · "
		+ "ลากการ์ดจากมือหรือสนามไปปล่อยบนโซนร้านเพื่อขาย (+1 เงิน, การ์ดเข้าสำรับ) · "
		+ "ลงสนามแล้วกลับมือไม่ได้ · "
		+ "สุ่มร้านใหม่เพื่อเปลี่ยนชุด 6 ใบ · สนามสูงสุด 6"
	)
	get_viewport().size_changed.connect(_on_viewport_resized)
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	_apply_responsive_layout()
	call_deferred("_apply_responsive_layout")


func _on_viewport_resized() -> void:
	_apply_responsive_layout()


func _apply_responsive_layout() -> void:
	var vw := get_viewport().get_visible_rect().size.x
	var pad := 48.0
	var col_w := clampf(vw - pad, 280.0, 1080.0)
	_layout_column_width = col_w
	_content_width_clamp.set_target_width(col_w)
	call_deferred("_layout_refine_start")


func _layout_refine_start() -> void:
	_apply_card_scale_to_all()
	_refresh_row_center_min_sizes()
	call_deferred("_layout_refine_pass2")


func _layout_refine_pass2() -> void:
	_apply_card_scale_to_all()
	_refresh_row_center_min_sizes()


func _refresh_row_center_min_sizes() -> void:
	_stretch_center_in_scroll(_shop_scroll, _shop_row_center, shop_row)
	_stretch_center_in_scroll(_board_scroll, _board_row_center, board_row)
	_stretch_center_in_scroll(_hand_scroll, _hand_row_center, hand_row)


func _stretch_center_in_scroll(scroll: ScrollContainer, center: CenterContainer, _row: HBoxContainer) -> void:
	if scroll == null or center == null or _row == null:
		return
	var sw := scroll.size.x
	if sw < 2.0:
		return
	## อย่าขยาย center ให้กว้างกว่า scroll — ไม่งั้นการ์ดล้นและโดนตัดกรอบ
	center.custom_minimum_size.x = sw


func _inner_row_budget_width(scroll: ScrollContainer) -> float:
	var inner := maxf(80.0, _layout_column_width - 72.0)
	var sw := scroll.size.x
	if sw < 12.0:
		return inner
	return minf(sw, inner)


func _row_scale_cap(row: HBoxContainer, scroll: ScrollContainer) -> float:
	var n := row.get_child_count()
	if n <= 0:
		return 1.0
	var sw := _inner_row_budget_width(scroll)
	var sep := row.get_theme_constant("separation", "HBoxContainer")
	var gaps: float = float(sep * maxi(0, n - 1))
	var avail := maxf(48.0, sw - gaps)
	var per := avail / float(n)
	return clampf(per / CardView.CARD_SIZE.x, 0.35, 1.0)


## ร้านค้า: จำกัดสเกลจากความสูง Scroll ด้วย ไม่งั้นการ์ดยาวเกินกล่องและโดนตัด
func _shop_row_scale_cap() -> float:
	var w_cap := _row_scale_cap(shop_row, _shop_scroll)
	var sh := _shop_scroll.size.y
	if sh < 32.0:
		sh = 220.0
	var inner_h := maxf(40.0, sh - 8.0)
	var h_cap := inner_h / CardView.CARD_SIZE.y
	return clampf(minf(w_cap, h_cap), 0.26, 1.0)


func _apply_card_scale_to_all() -> void:
	var vw := get_viewport().get_visible_rect().size.x
	var shop_cap := _shop_row_scale_cap()
	var board_cap := _row_scale_cap(board_row, _board_scroll)
	var hand_cap := _row_scale_cap(hand_row, _hand_scroll)
	for ch in shop_row.get_children():
		if ch is CardView:
			(ch as CardView).configure_responsive_scale(vw, shop_cap)
	for ch in board_row.get_children():
		if ch is CardView:
			(ch as CardView).configure_responsive_scale(vw, board_cap)
	for ch in hand_row.get_children():
		if ch is CardView:
			(ch as CardView).configure_responsive_scale(vw, hand_cap)


func _apply_scale_to_card(card: CardView) -> void:
	var vw := get_viewport().get_visible_rect().size.x
	var p := card.get_parent()
	var cap := 1.0
	if p == shop_row:
		cap = _shop_row_scale_cap()
	elif p == board_row:
		cap = _row_scale_cap(board_row, _board_scroll)
	elif p == hand_row:
		cap = _row_scale_cap(hand_row, _hand_scroll)
	card.configure_responsive_scale(vw, cap)


func _process(delta: float) -> void:
	if _phase != Phase.PREPARE:
		return
	_prepare_remaining -= delta
	if _prepare_remaining <= 0.0:
		_prepare_remaining = 0.0
		_enter_combat_phase()
	_update_phase_ui()


func _start_prepare_phase() -> void:
	_phase = Phase.PREPARE
	_prepare_remaining = PREPARE_DURATION_SEC
	_board_reorder_locked = false
	shop_panel.visible = true
	reroll_shop_btn.disabled = false
	_sync_board_reorder_flags()
	_sync_opponent_zone_visibility()
	_roll_shop()


func _enter_combat_phase() -> void:
	if _phase == Phase.COMBAT:
		return
	_clear_shop_offerings(true)
	_phase = Phase.COMBAT
	_board_reorder_locked = true
	shop_panel.visible = false
	reroll_shop_btn.disabled = true
	_sync_board_reorder_flags()
	_sync_opponent_zone_visibility()
	_update_deck_ui()
	_update_phase_ui()
	call_deferred("_refresh_row_center_min_sizes")


func _sync_opponent_zone_visibility() -> void:
	if opponent_area == null:
		return
	opponent_area.visible = _phase == Phase.COMBAT


func _can_reorder_board() -> bool:
	return _phase == Phase.PREPARE and not _board_reorder_locked


func _sync_board_reorder_flags() -> void:
	var allow := _can_reorder_board()
	for c in board_row.get_children():
		if c is CardView:
			(c as CardView).board_reorder_enabled = allow


func _lock_board_reorder() -> void:
	_board_reorder_locked = true
	_sync_board_reorder_flags()


func _update_phase_ui() -> void:
	if _phase == Phase.PREPARE:
		var s := maxi(0, int(_prepare_remaining))
		var minutes := int(floor(float(s) / 60.0))
		var secs := s % 60
		prepare_label.text = "เตรียมการ์ด: %d:%02d" % [minutes, secs]
		prepare_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.45))
	else:
		prepare_label.text = "เฟส: ต่อสู้"
		prepare_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.95))


func _update_hand_ui() -> void:
	var n := hand_row.get_child_count()
	hand_count_label.text = "มือ: %d" % n
	if n > MAX_HAND_FOR_SHOP:
		hand_count_label.add_theme_color_override("font_color", Color(1.0, 0.65, 0.45))
	else:
		hand_count_label.add_theme_color_override("font_color", Color(0.65, 0.85, 0.75))


func is_point_on_board_global(p: Vector2) -> bool:
	return %BoardRow.get_global_rect().has_point(p)


func is_point_in_shop_global(p: Vector2) -> bool:
	if shop_panel == null:
		return false
	return shop_panel.get_global_rect().has_point(p)


## เรียกจาก CardView เมื่อลากแล้วปล่อย — ถ้าปล่อยบนโซนร้านและเป็นมือ/สนาม จะขายและคืน SELL_GOLD_REFUND
func consume_sell_drop_if_on_shop(view: CardView, release_global: Vector2) -> bool:
	if _phase != Phase.PREPARE:
		return false
	if not is_point_in_shop_global(release_global):
		return false
	var p := view.get_parent()
	if p != hand_row and p != board_row:
		return false
	_sell_card(view)
	return true


func _sell_card(view: CardView) -> void:
	if view == null:
		return
	if view.activated.is_connected(_on_card_activated):
		view.activated.disconnect(_on_card_activated)
	if view.activated.is_connected(_on_board_card_activated):
		view.activated.disconnect(_on_board_card_activated)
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
	call_deferred("_refresh_row_center_min_sizes")
	hint.text = "ขายการ์ด — ได้เงิน +%d (การ์ดเข้าสำรับ)" % SELL_GOLD_REFUND


func _update_gold_ui() -> void:
	if gold_label != null:
		gold_label.text = "เงิน: %d" % _gold


## คืนการ์ดที่ยังโชว์ในร้านเข้าสำรับ แล้วล้างช่อง (return_to_deck = false เวลารีเซ็ตฆ่าสำรับเก่า)
func _clear_shop_offerings(return_to_deck: bool) -> void:
	var kids := shop_row.get_children().duplicate()
	for c in kids:
		if c is CardView:
			var v := c as CardView
			if v.activated.is_connected(_on_shop_card_activated):
				v.activated.disconnect(_on_shop_card_activated)
			if return_to_deck and v.data != null:
				_deck.append(v.data)
		shop_row.remove_child(c)
		c.queue_free()


func _roll_shop() -> void:
	_clear_shop_offerings(true)
	_shuffle_deck()
	var n_offers := mini(SHOP_OFFER_COUNT, _deck.size())
	for i in n_offers:
		var idx := randi_range(0, _deck.size() - 1)
		var d: CardData = _deck[idx]
		_deck.remove_at(idx)
		var card: CardView = CardViewScene.instantiate() as CardView
		shop_row.add_child(card)
		card.setup(d)
		card.board_reorder_enabled = false
		card.activated.connect(_on_shop_card_activated)
	_update_deck_ui()
	call_deferred("_apply_card_scale_to_all")


func _on_shop_card_activated(view: CardView) -> void:
	if _phase != Phase.PREPARE:
		return
	if view.get_parent() != shop_row:
		return
	if hand_row.get_child_count() >= MAX_HAND_FOR_SHOP:
		hint.text = (
			"มือเต็ม %d ใบ — ซื้อจากร้านไม่ได้ (เอฟเฟกต์จากการ์ดอื่นยังเพิ่มมือล้นได้)"
			% MAX_HAND_FOR_SHOP
		)
		return
	if view.activated.is_connected(_on_shop_card_activated):
		view.activated.disconnect(_on_shop_card_activated)
	shop_row.remove_child(view)
	hand_row.add_child(view)
	view.activated.connect(_on_card_activated)
	_update_hand_ui()
	_update_deck_ui()
	call_deferred("_refresh_row_center_min_sizes")


func _on_reroll_shop_pressed() -> void:
	if _phase != Phase.PREPARE:
		return
	if _deck.is_empty() and shop_row.get_child_count() == 0:
		hint.text = "สำรับไม่มีการ์ด — สุ่มร้านไม่ได้"
		return
	_roll_shop()
	hint.text = "สุ่มร้านใหม่แล้ว"


func _build_prototype_deck() -> void:
	_deck.clear()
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
			"ability_text": "เสนอข้อเท็จจริง: พลาดช็อตไวรัลฟรี (โปรโตไทป์)"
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
		_deck.append(c)
	var more := _deck.duplicate()
	_deck.append_array(more)


func _shuffle_deck() -> void:
	_deck.shuffle()


## เอฟเฟกต์การ์ด / จั่วพิเศษ — ล้นมือเกิน 10 ได้ (ดึงจากสำรับโดยตรง ไม่ผ่านร้าน)
func draw_card_allow_overflow() -> bool:
	if _deck.is_empty():
		return false
	var d: CardData = _deck.pop_back()
	var card: CardView = CardViewScene.instantiate() as CardView
	hand_row.add_child(card)
	card.setup(d)
	card.board_reorder_enabled = false
	card.activated.connect(_on_card_activated)
	_apply_scale_to_card(card)
	_update_deck_ui()
	_update_hand_ui()
	call_deferred("_refresh_row_center_min_sizes")
	return true


func add_card_to_hand_from_effect(card_data: CardData) -> void:
	if card_data == null:
		return
	var card: CardView = CardViewScene.instantiate() as CardView
	hand_row.add_child(card)
	card.setup(card_data)
	card.board_reorder_enabled = false
	card.activated.connect(_on_card_activated)
	_apply_scale_to_card(card)
	_update_hand_ui()
	call_deferred("_refresh_row_center_min_sizes")


func _on_card_activated(view: CardView) -> void:
	if view.get_parent() != hand_row:
		return
	if board_row.get_child_count() >= MAX_BOARD_CARDS:
		hint.text = "สนามเต็มแล้ว (สูงสุด %d ใบ)" % MAX_BOARD_CARDS
		return
	if view.activated.is_connected(_on_card_activated):
		view.activated.disconnect(_on_card_activated)
	hand_row.remove_child(view)
	board_row.add_child(view)
	view.activated.connect(_on_board_card_activated)
	view.board_reorder_enabled = _can_reorder_board()
	_update_hand_ui()
	call_deferred("_refresh_row_center_min_sizes")


func _on_board_card_activated(view: CardView) -> void:
	if view.get_parent() != board_row:
		return
	hint.text = "ลงสนามแล้ว — ดึงกลับมือไม่ได้ (ลากไปร้านเพื่อขาย)"


func _on_end_turn_pressed() -> void:
	_lock_board_reorder()
	hint.text = "จบเทิร์นแล้ว — ลากจัดลำดับบนสนามไม่ได้อีก (จนกว่าจะรีเซ็ตโปรโตไทป์)"


func _on_reset_pressed() -> void:
	for c in board_row.get_children():
		board_row.remove_child(c)
		c.queue_free()
	for c in hand_row.get_children():
		hand_row.remove_child(c)
		c.queue_free()
	_clear_shop_offerings(false)
	_build_prototype_deck()
	_shuffle_deck()
	_gold = 0
	_start_prepare_phase()
	_update_deck_ui()
	_update_hand_ui()
	_update_gold_ui()
	_update_phase_ui()
	hint.text = "รีเซ็ตแล้ว — ร้านสุ่มใหม่, นับเตรียมการ์ด 60 วินาที"
	_apply_responsive_layout()


func _update_deck_ui() -> void:
	deck_label.text = "สำรับ: %d ใบ" % _deck.size()
