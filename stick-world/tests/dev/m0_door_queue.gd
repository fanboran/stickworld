extends RefCounted
## 单扇窄门只放行一个方向。首批先出后进，已排队的反向访客先于下一批。
var _outgoing: Array[CharacterBody3D] = []
var _incoming: Array[CharacterBody3D] = []
var _batch: Array[CharacterBody3D] = []
var _leaving := false
var _prefer_exit := true


func join(body: CharacterBody3D, leaving: bool) -> void:
	if body in _outgoing or body in _incoming or body in _batch:
		return
	if leaving:
		_outgoing.append(body)
	else:
		_incoming.append(body)


func dispatch() -> void:
	if not _batch.is_empty():
		return
	_leaving = not _outgoing.is_empty() and (_prefer_exit or _incoming.is_empty())
	var waiting := _outgoing if _leaving else _incoming
	if waiting.is_empty():
		return
	_batch.assign(waiting)
	waiting.clear()
	_prefer_exit = not _leaving


func cleared(body: CharacterBody3D) -> void:
	# 尚未进门就折返时，同时撤销等待位。
	_batch.erase(body)
	_outgoing.erase(body)
	_incoming.erase(body)


func hold_open() -> bool:
	return not _batch.is_empty() or waiting()


func waiting() -> bool:
	return not _outgoing.is_empty() or not _incoming.is_empty()


func admitted(body: CharacterBody3D) -> bool:
	return body in _batch


func can_follow(body: CharacterBody3D) -> bool:
	var slot := _batch.find(body)
	if slot < 0:
		return false
	if slot == 0:
		return true
	# 沿通行方向保留两人之间的步距，前人停在门内时后人也等待。
	var gap := _batch[slot - 1].position.z - body.position.z
	return (gap if _leaving else -gap) > 0.86


static func check(first: CharacterBody3D, second: CharacterBody3D, visitor: CharacterBody3D) -> bool:
	var line := new()
	line.join(visitor, false)
	line.join(first, true)
	line.dispatch()
	line.join(second, true)
	if not line.admitted(first) or line.admitted(visitor) or line.admitted(second):
		return false
	# 后来的同向请求不能插队，排到的访客折返也不能锁住这扇门。
	line.cleared(first)
	line.dispatch()
	if not line.admitted(visitor) or line.admitted(second):
		return false
	line.cleared(visitor)
	line.join(visitor, false)
	line.cleared(visitor)
	line.dispatch()
	return line.admitted(second) and not line.waiting()
