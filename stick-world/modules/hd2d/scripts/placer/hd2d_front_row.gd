class_name Hd2dFrontRow
extends RefCounted
## 前排摆位子域（从 hd2d_street_placer 拆出）——布局 row0 / 手摆主街意图表 → 落卡 + 占用账。
##
## 意图表只声明 card + 语义锚点 x + 纵深；实际 x 由 placer._resolve_front_row 按
## 画面宽推挤并整格吸附（创始人 2026-09-15：建筑位置必须整格摆放）。本子域负责
## 逐栋落卡、接地影、门前径登记与前排占用区间账（w._front_occ），布局 JSON 的
## row0 与手摆 FRONT_ROW 两路同函数。

## 前排**摆位意图表**：人只声明 card + 语义锚点 x + 纵深（"大概在哪"），
## 实际 x 由 _resolve_front_row 按**画面宽**（cards.json units 数据包围盒）
## 推挤分配——重叠在求解阶段就不可能发生；中心吸附整格（创始人 2026-09-15：
## 建筑位置必须整格摆放）。顺序 = 村A 语义翻译：
## 西段居住/仓储（tower/hayloft/house_w16/warehouse）→ 中段市集/行政（smithy1/
## guildhall/shop/house_w8）→ 东段作坊/田园（barn/windmill/stable/gatehouse）；
## cottage 落墙外开阔带。未进前排的卡种全量参与背景层分带轮转。
## `z` = 纵深错落（0.4~1.3 台面为主，谷仓/孤屋落地面）；`door` = 门前短径。
const FRONT_ROW: Array = [
	{"card": "cottage_w6", "x": -102.0, "z": 2.4, "door": false},
	{"card": "tower_w6", "x": -90.0, "z": 0.9, "door": false},
	{"card": "hayloft_w8", "x": -69.0, "z": 0.7, "door": false},
	{"card": "house_w16", "x": -50.0, "z": 0.7, "door": true},
	{"card": "warehouse_w16", "x": -26.0, "z": 1.25, "door": false},
	{"card": "smithy1_w8", "x": -7.5, "z": 0.45, "door": true},
	{"card": "guildhall_w12", "x": 8.0, "z": 0.85, "door": true},
	{"card": "shop_w8", "x": 23.5, "z": 0.6, "door": false},
	{"card": "house_w8", "x": 36.0, "z": 0.6, "door": true},
	{"card": "barn_w12", "x": 51.5, "z": 2.4, "door": false},
	{"card": "windmill_w6", "x": 67.0, "z": 0.7, "door": false},
	{"card": "stable_w12", "x": 76.0, "z": 0.7, "door": false},
	{"card": "gatehouse_w8", "x": 88.5, "z": 0.4, "door": true},
]

var p: RefCounted = null  # street placer 宿主回引


func setup(host: RefCounted) -> void:
	p = host


## 前排落地：布局驱动（city_layout row0）或手摆主街 FRONT_ROW。
## 街长铺到村A全域 -67~+67；布局 JSON 的 z 是定稿契约（0.45~1.3 台面 /
## 2.4 落地面）直接采用。占用区间写回 w._front_occ 供道具/碰撞域消费。
func place() -> void:
	var w: Node3D = p.w
	var occ_front := []
	var front_list: Array = FRONT_ROW
	if not w._layout.is_empty():
		front_list = []
		for b: Variant in w._layout.get("buildings", []):
			if int(b["row"]) != 0:
				continue
			front_list.append({"card": str(b["card"]), "x": float(b["x"]),
				"z": float(b.get("z", 0.6)), "door": bool(b.get("door", false))})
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
		w.cards._spawn_building_shadow(card, cx, mi)
		if bool(e.get("door", false)) or not on_plat:
			w._door_path_xs.append(cx)   # 宏伟建筑/落地建筑：门前短径
		var cw: float = w.cards._cw(card)
		occ_front.append([cx - cw * 0.5, cx + cw * 0.5, card, z_off])
	w._prop_slots = []
	w._front_occ = occ_front
