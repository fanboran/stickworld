extends Node
## 连帧爆拍探针（--burstcapture）：战斗中段连拍 N 帧同屏 PNG（post_draw 同步，
## 供视觉逐帧对比「血条/身体闪烁消失、描边忽粗忽细」的第一手证据——像素统计
## 探针在低帧率下会失真，人眼看图不会）。产物 user://shots/burst_<tag>_<i>.png。
## headless 不可跑（要 viewport 像素），带窗运行。

const FRAMES := 12
## 开拍等待：战斗中段（开拔+接战已起）
const SETTLE_SECS := 5.0


func run(_tag: String, _preset: int, _secs: int, _every: int) -> void:
	# 低帧适配：96 档 2-7fps 下 boot + 12 帧回读按帧数等待不可达，按墙钟秒给足
	get_tree().create_timer(240.0).timeout.connect(func() -> void:
		print("[Burst] 看门狗超时强制退出")
		get_tree().quit())
	var arena: Node = null
	var ready := await _await_until(func() -> bool:
		var cur: Node = get_tree().current_scene
		if cur == null or not is_instance_valid(cur):
			return false
		var arr: Variant = cur.get("_attacker")
		return arr is Array and (arr as Array).size() > 0,
			120.0)
	# GDScript lambda 按值捕获局部变量：等待结束后从场景树重新取（勿依赖闭包赋值）
	arena = get_tree().current_scene if get_tree() != null else null
	if not ready or arena == null or not is_instance_valid(arena):
		print("[Burst] 观察场未就绪（120s 窗），退出")
		get_tree().quit()
		return
	await get_tree().create_timer(SETTLE_SECS).timeout
	print("[Burst] 连拍开始 f=%d fps=%.0f" % [Engine.get_process_frames(), Engine.get_frames_per_second()])
	var dir := "user://shots"
	DirAccess.make_dir_recursive_absolute(dir)
	for i in FRAMES:
		if get_tree() == null:
			break
		# post_draw 同步（渲染真帧后回读）；被遮挡信号饿死时退回 process 帧
		var drawn := false
		var cb := func() -> void: drawn = true
		RenderingServer.frame_post_draw.connect(cb, CONNECT_ONE_SHOT)
		var draw_deadline := Time.get_ticks_msec() + 500
		while not drawn and Time.get_ticks_msec() < draw_deadline:
			await get_tree().process_frame
		if not drawn:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		if img != null and not img.is_empty():
			img.save_png("%s/burst_%s_%02d.png" % [dir, _tag, i])
	print("[Burst] 连拍完成 fps=%.0f" % Engine.get_frames_per_second())
	get_tree().quit()


## 条件等待（墙钟秒上限；与 flickerprobe 同款低帧适配原语）
func _await_until(cond: Callable, timeout_secs: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_secs * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(cond.call()):
			return true
		await get_tree().process_frame
	return false
