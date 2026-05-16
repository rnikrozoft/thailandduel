extends Control
## จำกัดความกว้างคอลัมน์โดยไม่ใช้ custom_maximum_size (บางเวอร์ชัน/บิลด์ไม่มี property นี้)
## รายงานขนาดขั้นต่ำ = ความกว้างที่ต้องการ + ความสูงจาก VBox ลูก

var _target_width: float = 480.0


func set_target_width(w: float) -> void:
	_target_width = maxf(w, 1.0)
	update_minimum_size()


func get_target_width() -> float:
	return _target_width


func _get_minimum_size() -> Vector2:
	if get_child_count() == 0:
		return Vector2(_target_width, 0.0)
	var inner := (get_child(0) as Control).get_combined_minimum_size()
	return Vector2(_target_width, inner.y)
