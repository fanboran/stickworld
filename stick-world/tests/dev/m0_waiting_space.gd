extends RefCounted
## 直线可达时直接靠边，遇到货堆先沿街横移再靠近。按实际路程选更近的空位。
static func choose(body: CharacterBody3D, slots: Array[Vector2], axis_x: float) -> Array[Vector2]:
	var start := Vector2(body.position.x, body.position.z)
	var best: Array[Vector2] = []
	var shortest := INF
	for slot in slots:
		var entry := Vector2(axis_x, slot.y)
		if not _clear(body, slot, entry):
			continue
		var path: Array[Vector2] = [slot]
		var distance := start.distance_to(slot)
		if not _clear(body, start, slot):
			var bend := Vector2(slot.x, start.y)
			if not _clear(body, start, bend) or not _clear(body, bend, slot):
				continue
			path.push_front(bend)
			distance = start.distance_to(bend) + bend.distance_to(slot)
		if distance < shortest:
			shortest = distance
			best = path
	# 两侧都被占用时留在来路，放行后再从街面转向门洞。
	if best.is_empty():
		best.append(start)
	return best


static func _clear(body: CharacterBody3D, a: Vector2, b: Vector2) -> bool:
	# 复用角色胶囊和碰撞过滤。起点重叠也视为阻塞，防止从障碍内部向外扫掠漏报。
	var from := Transform3D(Basis.IDENTITY, Vector3(a.x, 0.035, a.y))
	var motion := Vector3(b.x - a.x, 0, b.y - a.y)
	return not body.test_move(from, motion, null, 0.025, true)
