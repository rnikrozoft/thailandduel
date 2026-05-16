class_name ShopWeightedRoll
extends RefCounted
## Weighted shop picks (offline fallback — mirrors backend shop.CostWeight).

static func cost_weight(cost: int, shop_level: int) -> int:
	if cost < 1:
		cost = 1
	if shop_level < 1:
		shop_level = 1
	var diff: int = absi(cost - shop_level)
	match diff:
		0:
			return 12
		1:
			return 8
		2:
			return 4
		3:
			return 2
		_:
			return 1


static func pick_indices(shop_level: int, entries: Array, count: int, rng: RandomNumberGenerator) -> Array[int]:
	var picks: Array[int] = []
	if count <= 0 or entries.is_empty():
		return picks
	var pool: Array = entries.duplicate()
	for _i in count:
		if pool.is_empty():
			break
		var total := 0
		var weights: PackedInt32Array = PackedInt32Array()
		weights.resize(pool.size())
		for j in pool.size():
			var e: Dictionary = pool[j]
			var w: int = cost_weight(int(e.get("cost", 1)), shop_level)
			weights[j] = w
			total += w
		var roll: int = rng.randi_range(0, total - 1)
		var acc := 0
		var pick_idx := 0
		for j in pool.size():
			acc += weights[j]
			if roll < acc:
				pick_idx = j
				break
		var chosen: Dictionary = pool[pick_idx]
		picks.append(int(chosen.get("index", 0)))
		pool.remove_at(pick_idx)
	return picks
