class_name Hd2dFrontRow
extends RefCounted
## 前排摆位子域（从 hd2d_street_placer 拆出）——布局 row0 / 手摆主街意图表 → 落卡 + 占用账。
##
## 意图表只声明 card + 语义锚点 x + 纵深；实际 x 由 placer._resolve_front_row 按
## 画面宽推挤并整格吸附（创始人 2026-09-15：建筑位置必须整格摆放）。本子域负责
## 逐栋落卡、接地影、门前径登记与前排占用区间账（w._front_occ），布局 JSON 的
## row0 与手摆 FRONT_ROW 两路同函数。


const Tables := preload("res://modules/hd2d/scripts/placer/hd2d_street_tables.gd")
const BackdropLayout := preload("res://modules/hd2d/scripts/placer/hd2d_backdrop_layout.gd")

var p: RefCounted = null  # street placer 宿主回引


func setup(host: RefCounted) -> void:
	p = host


## 前排落地：布局驱动（city_layout row0）或手摆主街 FRONT_ROW。
## 街长铺到村A全域 -67~+67；布局 JSON 的 z 是定稿契约（0.45~1.3 台面 /
## 2.4 落地面）直接采用。占用区间写回 w._front_occ 供道具/碰撞域消费。
func place() -> void:
	var w: Node3D = p.w
	var occ_front := []
	var front_list: Array = Tables.FRONT_ROW
	if not w._layout.is_empty():
		front_list = []
		for b: Variant in w._layout.get("buildings", []):
			if int(b["row"]) != 0:
				continue
			# 地块参数（city_gen 前排条目）：退线 z / 进深 / 门口路缘开口随卡带走
			front_list.append({"card": str(b["card"]), "x": float(b["x"]),
				"z": float(b.get("z", 0.6)), "door": bool(b.get("door", false)),
				"depth": float(b.get("depth", 0.0)),
				"curb_cut": bool(b.get("curb_cut", false)),
				"curb_w": float(b.get("curb_w", 0.0)), "spur": float(b.get("spur", 0.0))})
	else:
		# 手摆主街：意图表过摆位求解器（画面宽推挤 + 微抖动）
		front_list = p._resolve_front_row(front_list)
	for e in front_list:
		var card: String = str(e["card"])
		var cx: float = float(e["x"])
		var z_off: float = float(e.get("z", 0.6))
		# 台面站位：卡底落在台面标高；谷仓 z>2 = 落地面（不上台面，路面标高）
		var on_plat: bool = z_off < 2.0
		var mi: MeshInstance3D = w.cards._spawn_card(card, cx, z_off, false, w.PLAT_H if on_plat else 0.0)
		w.cards._spawn_building_shadow(card, cx, mi, z_off, float(e.get("depth", 0.0)))
		if bool(e.get("curb_cut", false)):
			# 门口路缘开口：台肩石坎在此断开 + 路面浅支路（最浅 0.3 米级）
			w._door_path_xs.append({"x": cx, "w": float(e["curb_w"]),
				"road_to": 1.96 + float(e["spur"]), "curb": true, "z": z_off})
		elif bool(e.get("door", false)) or not on_plat:
			# 宏伟建筑/落地建筑：门前短径（台面段从楼脚起始，退线楼不悬在半台面）
			w._door_path_xs.append({"x": cx, "w": 1.6, "road_to": 3.4,
				"curb": false, "z": z_off})
		var cw: float = w.cards._cw(card)
		# 墙前留白硬闸（debug 断言）：前排卡完整画面不得压墙；整体在城外的
		# 孤屋（cottage 等）允许，只禁跨墙/压墙（创始人 2026-12-02 穿模返工）。
		assert(BackdropLayout.card_misses_wall(w._wall_x(), w.WALL_T, cx, cw),
				"[hd2d] 前排卡压墙: %s x=%.2f w=%.2f wall_x=%.2f" % [
					card, cx, cw, w._wall_x()])
		occ_front.append([cx - cw * 0.5, cx + cw * 0.5, card, z_off])
	w._prop_slots = []
	w._front_occ = occ_front
