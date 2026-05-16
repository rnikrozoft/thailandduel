class_name CardDetailPopup
extends PanelContainer

const CardViewScene := preload("res://scenes/card_view.tscn")

@onready var _preview_slot: Control = %PreviewSlot
@onready var _name_label: Label = %DetailName
@onready var _meta_label: Label = %DetailMeta
@onready var _ability_label: Label = %DetailAbility

var _preview_card: CardView


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.11, 0.97)
	sb.border_color = Color(0.28, 0.32, 0.4)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	add_theme_stylebox_override("panel", sb)


func show_for_card(source: CardView) -> void:
	if source == null or source.data == null:
		return
	if _preview_card == null:
		_preview_card = CardViewScene.instantiate() as CardView
		_preview_card.set_detail_preview(true)
		_preview_card.set_interaction_enabled(false)
		_preview_slot.add_child(_preview_card)
	var vw := get_viewport().get_visible_rect().size.x
	_preview_card.setup(source.data)
	_preview_card.apply_detail_preview_scale()
	_name_label.text = source.data.display_name
	var meta := "%s · %s · ราคา %d · ATK %d HP %d" % [
		source.data.faction,
		source.data.card_type,
		source.data.cost,
		source.data.attack,
		source.data.hp,
	]
	if not source.data.subtitle.is_empty():
		meta = "%s\n%s" % [source.data.subtitle, meta]
	_meta_label.text = meta
	_ability_label.text = source.data.ability_text
	visible = true
	call_deferred("_deferred_refresh_preview_scale")


func _deferred_refresh_preview_scale() -> void:
	if _preview_card != null and _preview_card.is_inside_tree():
		_preview_card.apply_detail_preview_scale()


func hide_popup() -> void:
	visible = false
