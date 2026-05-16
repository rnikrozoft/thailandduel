extends Control
## จำกัดความกว้างคอลัมน์โดยไม่ใช้ custom_maximum_size (บางเวอร์ชัน/บิลด์ไม่มี property นี้)
## รายงานขนาดขั้นต่ำ = ความกว้างที่ต้องการ + ความสูงจาก VBox ลูก

var _target_width: float = 480.0
var _target_height: float = -1.0


func set_target_width(w: float) -> void:
	_target_width = maxf(w, 1.0)
	update_minimum_size()


func set_target_height(h: float) -> void:
	_target_height = maxf(h, 0.0)
	update_minimum_size()


func get_target_width() -> float:
	return _target_width


func _get_minimum_size() -> Vector2:
	if get_child_count() == 0:
		var h0 := 0.0 if _target_height < 0.0 else _target_height
		return Vector2(_target_width, h0)
	var inner := (get_child(0) as Control).get_combined_minimum_size()
	var h := inner.y
	if _target_height >= 0.0:
		h = maxf(h, _target_height)
	return Vector2(_target_width, h)
