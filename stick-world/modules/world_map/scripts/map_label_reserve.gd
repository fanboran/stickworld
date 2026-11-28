extends RefCounted
## MapLabelLayer 的「上层标注让位」子域（全 static；第一参传宿主 h = MapLabelLayer，
## 经宿主回引读写其 _host / _stars——map_renderer_layers.gd 同款先例；不写 class_name
## 防全局类循环引用）。
##
## 地图标注是分层的：L3 的王国标注层（KingdomLayer，旗 + 名牌）压在本层（政权名 + 都城标记）
## 之上。它把自己的屏幕矩形经 screen_reserve_rects 交出来，本子域做两件事：
##   ① 这些矩形先进贪心避让的占位集——政权名只有一个居中候选，撞上即让位（丢弃）；
##   ② 落在其上的都城标记不画（牌面是实心墨底，标记压上去只余一圈噪点）。
## 宿主不变式「都城标记恒显」在本层有唯一例外：给更高一层的王国标注让位。
## L1/L2 宿主没有这一层，collect 空转（数组为空 = 老行为）。


## 宿主渲染器下各上层标注层交出的屏幕矩形（每层经自己的 screen_reserve_rects 换算）。
## 上层按「宿主子节点里带 screen_reserve_rects 方法」发现（不按节点名耦合）。
## 宿主可能已释放（标注层挂在渲染器父级、比渲染器活得久：换包 / 拆装配后 _host 是失效引用，
## 与 null 比较判不出来）——先 is_instance_valid，这时按「没有上层标注层」处理。
static func collect(h, z: float, off: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var host: Variant = h._host
	if not is_instance_valid(host):
		return out
	for c in host.get_children():
		if c.has_method("screen_reserve_rects"):
			for r in (c.screen_reserve_rects(z, off) as Array):
				out.append(r)
	return out


## 可见的都城标记（视口内的都进；压在上层标注矩形上的剔除）。留下的同时把占位盒写进
## occupied——政权名据此让开标记（与旧口径一致：标记总是先占位）。
## star_r 由调用方给（MapTokens.LABEL_CAPITAL_RADIUS），这里只管几何。
static func stars_visible(stars: Array, reserved: Array[Rect2], view: Rect2,
		z: float, off: Vector2, star_r: float, occupied: Array[Rect2]) -> Array:
	var drawn: Array = []
	var pad := float(MapTokens.LABEL_COLLIDE_PAD)
	for st in stars:
		var sp: Vector2 = st["pos"]
		if not view.has_point(sp):
			continue
		var ss := sp * z + off   # 地图 → 屏幕
		var sr := star_r + pad
		var box := Rect2(ss - Vector2(sr, sr), Vector2(sr, sr) * 2.0)
		if hits_any(box, reserved):
			continue
		occupied.append(box)
		drawn.append(st)
	return drawn


## 屏幕矩形是否压在任一并集矩形上
static func hits_any(box: Rect2, rects: Array[Rect2]) -> bool:
	for r in rects:
		if box.intersects(r):
			return true
	return false
