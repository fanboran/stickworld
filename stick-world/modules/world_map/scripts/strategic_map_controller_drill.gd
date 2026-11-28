extends RefCounted
## StrategicMapController 的「下钻会话」子域（L2 点地块 → 打开该省老 L1；ESC 返回 L2 /
## 关图结束会话）。全 static，第一参传宿主 c = StrategicMapController，经宿主回引读写其
## 状态（map_renderer_layers.gd 同款先例；不写 class_name 防全局类循环引用）。
##
## 会话内（宿主 _drill_from_l2 为真）：open() 不切回玩家所在省——看的就是点中的那块地；
## ESC 发 back_requested 回 L2。会话结束（ESC 返回 / close 关图）即清标记并把 api 的当前
## 数据切回玩家所在省——下钻只是临时查看，L1 缩略窗 / HUD「地区 L2」反查这些读 api 当前
## 数据的地方不认下钻标记，数据停在下钻看过的那块地就会显示错。


## 打开指定老 L1 地图（L2 点击 L1 地块下钻）：加载数据 + 置下钻标记 + 重置视角适配新 context。
## 返回是否成功打开（api 缺位 / 数据打不开 → false，视图不动）
static func open(c, l1_label: int) -> bool:
	if c.api == null or not c.api.has_method("open_l1"):
		return false
	if not c.api.open_l1(l1_label):
		return false
	c._drill_from_l2 = true
	c._view_initialized = false
	c.open()
	return true


## 结束下钻会话（ESC 返回 L2 / close 关图两条路径共用；非下钻态不动）：清标记，并把 api 的
## 当前数据切回玩家所在省。close() 里须先于 strategic_map_closed 调用——装配方的关图回调
## 会拿 api 当前数据喂缩略窗
static func end_session(c) -> void:
	if not c._drill_from_l2:
		return
	c._drill_from_l2 = false
	if c.api != null and c.api.has_method("ensure_player_l1"):
		if c.api.ensure_player_l1(c._player_l1_label):
			c._view_initialized = false


## ESC 的下钻分支：结束会话 → 收起 L1（HUD / 浮层同批隐藏）→ 发 back_requested（接线方
## 恢复 L2 显示）。返回是否已消费；非下钻态返回 false，由调用方走 close
static func handle_escape(c) -> bool:
	if not c._drill_from_l2:
		return false
	end_session(c)
	c.visible = false
	if c._hud != null:
		c._hud.visible = false
	c._set_overlay_visible(false)
	c.back_requested.emit()
	return true
