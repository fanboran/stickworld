extends RefCounted
## hd2d_street_tables.gd —— 手摆主街/战场的卡表与摆位意图表（数据域）。
##
## 从 hd2d_street_placer.gd 拆出（行数棘轮：摆街组件只留求解/摆放逻辑，
## 纯数据表随本文件；引用面经 placer 的 const 别名保持不变）：
##   PROPS / NATURE_SPOTS     —— 手摆主街的街具与纯景自然物
##   BF_PROPS / BF_NATURE_SPOTS —— 战场战痕表（当前为空：战场=开阔可列阵）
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

## 自然物（bake_nature.py 从 nature.py 16 类库烘的卡）——手摆**纯景**散布。
## 资源点不在此表：野外资源分布走 resource_gen 程序化算法（群落散布+林区
## 梯度，创始人：算法就在那），宿主生成 ResourceNode 后经 spawn_nature_card_at
## 让 PBR 卡随点落。`z` ≥ 5 前景带。
const NATURE_SPOTS: Array = [
	# 西墙外开阔带纯景（创始人 2026-09-15：就一两棵树和木头，别摆密）
	{"card": "dead_tree", "x": -118.0, "z": 9.0},
	{"card": "grass_clump", "x": -108.0, "z": 5.0},
	# 东墙外东路开阔带纯景
	{"card": "bush", "x": 101.0, "z": 5.5},
	{"card": "dead_tree", "x": 116.0, "z": 9.5},
]

## 战场遗物（battlefield 模式手摆）：旧 12V12 战场旧址的残营读法——残旗/破车/
## 桶箱散在开阔地，全落地面（无台面）。活树/矿不在此表：野地资源走 resource_gen
## 算法全域撒布（宿主 Hd2dBattlefieldMap 消费），战场只做战痕。
## 战场摆件表：创始人 2026-09-15 反馈"还有一堆杂物"——清空，战场=开阔可列阵
## （资源点走 resource_gen 算法的树，玩法保留）
const BF_PROPS: Array = []

## 战场野地纯景（battlefield 模式手摆）：枯木/断桩/碎石堆 = 战痕，草丛灌木 =
## 荒野回生。`z` ≥ 5 前景带，x 铺满 ±94 格战场全域（中心留稀疏便于列阵读法）。
## 战痕自然物散布：同上清空（杂物反馈）
const BF_NATURE_SPOTS: Array = []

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
