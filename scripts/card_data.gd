class_name CardData
extends Resource

@export var id: String = ""
@export var display_name: String = ""
@export var subtitle: String = ""
@export var faction: String = ""
@export var card_type: String = ""
@export var cost: int = 0
@export var attack: int = 0
@export var hp: int = 0
@export var ability_text: String = ""
@export var is_defender: bool = false
## รหัสสกิลบนเซิร์ฟเวอร์ (ดู battle/skill_ids.go)
@export var skills: PackedStringArray = PackedStringArray()
