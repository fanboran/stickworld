extends RefCounted
## hd2d_street_tables.gd —— 手摆主街/战场的卡表与摆位意图表（数据域）。
##
## 从 hd2d_street_placer.gd 拆出（行数棘轮：摆街组件只留求解/摆放逻辑，
## 纯数据表随本文件；引用面经 placer 的 const 别名保持不变）：
##   PROPS / BF_PROPS         —— 手摆主街街具 / 战场战痕表（战场为空=开阔可列阵）
##   FRONT_ROW                —— 手摆前排摆位意图表（card/x/z/door）
##
## 摆位口径（x=街格、z=纵深格、plat=台面）见 hd2d_street_placer 类头。

## 道具（bake_props.py 从 props.py 库烘的卡，26° 与建筑卡同视角）。
## 摆位（2026-09-14 手工摆=村A主场景语义翻译，随建筑落位走绝对坐标）：
## `x` = 街格坐标；`z` = 纵深（台面带 ≈1.2~1.8 / 路面 ≈4.5~7.0）；
## `plat=true` → 台面（y+PLAT_H）；false → 路面（y=0）。
## 路肩台面带=建筑脚下细带（BAND_SIDEWALK z 0.42~1.95；楼后地面已抬至
## 同标高连片到地平线）——z≥2 是路面，带 plat 即悬空 0.65 格。
const PROPS: Array = [
	# 铁匠铺（smithy@-7.5）门前工位
	{"card": "anvil", "x": -9.5, "z": 4.5, "plat": true},
	{"card": "grindstone", "x": -5.0, "z": 4.3, "plat": true},
	# 宅邸（guildhall@+8）前市集面（路面上，井居中）
	{"card": "market_stall", "x": 14.5, "z": 4.6, "plat": false},
	{"card": "market_table", "x": 18.0, "z": 5.6, "plat": false},
	{"card": "produce_baskets", "x": 21.0, "z": 4.6, "plat": false},
	{"card": "well", "x": 3.0, "z": 5.2, "plat": false},
	{"card": "banner", "x": 12.5, "z": 4.5, "plat": true},
	{"card": "lantern", "x": 28.0, "z": 4.6, "plat": true},
	{"card": "bench", "x": 7.0, "z": 5.4, "plat": false},
	# 西村口民居（house_w16@-50）与石造仓库（warehouse@-26）前
	{"card": "basket", "x": -50.0, "z": 4.4, "plat": true},
	{"card": "cart", "x": -32.0, "z": 6.0, "plat": false},
	{"card": "crate", "x": -20.5, "z": 4.4, "plat": true},
	{"card": "barrel", "x": -17.0, "z": 4.2, "plat": true},
	{"card": "sack_stack", "x": -24.0, "z": 5.8, "plat": false},
	# 西城门塔（tower@-90）前
	{"card": "lantern", "x": -87.0, "z": 4.6, "plat": true},
	# 东民居（house_w8@+36）前
	{"card": "barrel_stand", "x": 30.5, "z": 4.3, "plat": true},
	{"card": "pot", "x": 33.5, "z": 4.4, "plat": true},
	# 谷仓（barn@+51.5 落地面）、风车（windmill@+67）与马厩（stable@+76）前
	{"card": "haystack", "x": 47.0, "z": 5.6, "plat": false},
	{"card": "log_pile", "x": 44.0, "z": 6.0, "plat": false},
	{"card": "trough", "x": 70.0, "z": 5.0, "plat": false},
	{"card": "bench", "x": 62.0, "z": 5.0, "plat": false},
	# 东城门塔（gatehouse@+88.5）前
	{"card": "flower_box", "x": 84.0, "z": 4.4, "plat": true},
	{"card": "wheelbarrow", "x": 90.5, "z": 5.4, "plat": false},
]

## 战场遗物（battlefield 模式手摆）：旧 12V12 战场旧址的残营读法——残旗/破车/
## 桶箱散在开阔地，全落地面（无台面）。战场摆件表：创始人 2026-09-15 反馈
## "还有一堆杂物"——清空，战场=开阔可列阵。
const BF_PROPS: Array = []

## 前排**摆位意图表**：人只声明 card + 语义锚点 x + 纵深（"大概在哪"），
## 实际 x 由 _resolve_front_row 按**画面宽**（cards.json units 数据包围盒）推挤
## 分配——重叠在求解阶段就不可能发生；中心吸附整格（创始人 2026-09-15：
## 建筑位置必须整格摆放）。顺序 = 村A 语义翻译：
## 西段居住/仓储（tower/hayloft/house_w16/warehouse）→ 中段市集/行政（smithy1/
## guildhall/shop/house_w8）→ 东段作坊/田园（barn/windmill/gatehouse）；
## cottage 落墙外开阔带。未进前排的卡种全量参与背景层分带轮转。
## `z` = 纵深错落（0.4~1.3 台面为主，谷仓/孤屋落地面）；`door` = 门前短径。
## 东段不再塞 stable_w12：四栋大卡（barn/windmill/stable/gatehouse）连排在
## ±95 墙线内放不下，求解器会把门楼卡顶进墙里（2026-12-02 穿模根因）。
## stable 仍在背景池/生成城里出现，手摆主街保留 barn + windmill 两种田园卡。
const FRONT_ROW: Array = [
	{"card": "cottage_w6", "x": -104.5, "z": 2.4, "door": false},
	{"card": "tower_w6", "x": -87.0, "z": 0.9, "door": false},
	{"card": "hayloft_w8", "x": -69.0, "z": 0.7, "door": false},
	{"card": "house_w16", "x": -50.0, "z": 0.7, "door": true},
	{"card": "warehouse_w16", "x": -26.0, "z": 1.25, "door": false},
	{"card": "smithy1_w8", "x": -7.5, "z": 0.45, "door": true},
	{"card": "guildhall_w12", "x": 8.0, "z": 0.85, "door": true},
	{"card": "shop_w8", "x": 23.5, "z": 0.6, "door": false},
	{"card": "house_w8", "x": 36.0, "z": 0.6, "door": true},
	{"card": "barn_w12", "x": 51.5, "z": 2.4, "door": false},
	{"card": "windmill_w6", "x": 67.0, "z": 0.7, "door": false},
	{"card": "gatehouse_w8", "x": 86.0, "z": 0.4, "door": true},
]
