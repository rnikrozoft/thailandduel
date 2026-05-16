class_name BoardUnitStats
extends RefCounted
## ค่าสถิติบนสนาม: ค่าต้นจากการ์ด + บัฟถาวร (สกิลอนาคต) แยกจากค่าระหว่างต่อสู้ชั่วคราว

## สกิลที่เพิ่ม ATK/HP ถาวรข้ามรอบ (ยังไม่มีการ์ดใช้ — ลงทะเบียน id ที่นี่)
const PERMANENT_COMBAT_SKILL_IDS: Array[String] = [
	"permanent_combat_buff",
]


static func empty_permanent_bonus() -> Dictionary:
	return {"attack": 0, "hp": 0}


static func base_stats_from_data(data: CardData) -> Dictionary:
	if data == null:
		return {"attack": 0, "hp": 0}
	return {"attack": data.attack, "hp": data.hp}


static func effective_stats(data: CardData, permanent: Dictionary) -> Dictionary:
	var base := base_stats_from_data(data)
	return {
		"attack": int(base.attack) + int(permanent.get("attack", 0)),
		"hp": int(base.hp) + int(permanent.get("hp", 0)),
	}


## อ่านบัฟถาวรจากสกิลบนการ์ด (ขยายเมื่อมีสกิลจริง)
static func permanent_bonus_from_skills(data: CardData) -> Dictionary:
	var bonus := empty_permanent_bonus()
	if data == null:
		return bonus
	for sid in data.skills:
		var skill_id := str(sid)
		if skill_id in PERMANENT_COMBAT_SKILL_IDS:
			# TODO: map skill_id -> bonus amounts from card/skill defs
			pass
	return bonus


static func serialize_permanent(card: CardView) -> Dictionary:
	if card == null:
		return empty_permanent_bonus()
	return {
		"attack": card.permanent_attack_bonus,
		"hp": card.permanent_hp_bonus,
	}


static func apply_permanent(card: CardView, permanent: Dictionary) -> void:
	if card == null:
		return
	card.permanent_attack_bonus = int(permanent.get("attack", 0))
	card.permanent_hp_bonus = int(permanent.get("hp", 0))


## ค่าที่แสดงบนสนาม / ส่ง commit = ค่าซื้อต้นฉบับ + บัฟถาวร (ไม่ใช่ HP หลังโดนตี)
static func apply_shop_defaults(card: CardView) -> void:
	if card == null:
		return
	card.apply_shop_board_stats()
