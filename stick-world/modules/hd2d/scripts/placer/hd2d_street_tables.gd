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
##
## **只留功能件**（创始人 2026-12-03「马路边上放的东西是什么鬼」）：
## 铁匠铺门前工位（铁砧/磨石）与市集面（井/摊/桌/果篮）是有玩法锚点的；
## 长椅/木桶/木箱/推车/水槽/花箱/路灯道具等纯装饰沿街件全部撤除——
## 街面由建筑、路缘和角色自己说话，不拿小件填空白。
const PROPS: Array = [
	# 铁匠铺（smithy@-7.5）门前工位
	{"card": "anvil", "x": -9.5, "z": 4.5, "plat": true},
	{"card": "grindstone", "x": -5.0, "z": 4.3, "plat": true},
	# 宅邸（guildhall@+8）前市集面（路面上，井居中）
	{"card": "market_stall", "x": 14.5, "z": 4.6, "plat": false},
	{"card": "market_table", "x": 18.0, "z": 5.6, "plat": false},
	{"card": "produce_baskets", "x": 21.0, "z": 4.6, "plat": false},
	{"card": "well", "x": 3.0, "z": 5.2, "plat": false},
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
## stable 仍在背景池/生成城里出现，手摆主街保留 barn + cottage 两种田园卡。
## 风车与西端孤屋对调（2026-12-03）：风车的石塔在横墙灰石前会完全融进墙里，
## 只剩风叶/锥顶像路边杂物；挪到西墙外的开阔地（孤风车）后，石塔与草野
## 天空有对比，风叶也读得出来。东段墙前换木构茅顶的 cottage，与灰墙分层。
## 门楼卡撤出前排（同日）：城门改由侧墙行走带门洞 + 门塔承担，前排最后一张
## 换成普通 house_w8，不再用一张朝镜头的门楼卡冒充横跨街道的城门。
const FRONT_ROW: Array = [
	{"card": "windmill_w6", "x": -104.5, "z": 2.4, "door": false},
	{"card": "tower_w6", "x": -87.0, "z": 0.9, "door": false},
	{"card": "hayloft_w8", "x": -69.0, "z": 0.7, "door": false},
	{"card": "house_w16", "x": -50.0, "z": 0.7, "door": true},
	{"card": "warehouse_w16", "x": -26.0, "z": 1.25, "door": false},
	{"card": "smithy1_w8", "x": -7.5, "z": 0.45, "door": true},
	{"card": "guildhall_w12", "x": 8.0, "z": 0.85, "door": true},
	{"card": "shop_w8", "x": 23.5, "z": 0.6, "door": false},
	{"card": "house_w8", "x": 36.0, "z": 0.6, "door": true},
	{"card": "barn_w12", "x": 51.5, "z": 2.4, "door": false},
	{"card": "cottage_w6", "x": 67.0, "z": 0.8, "door": false},
	{"card": "house_w8", "x": 86.0, "z": 0.6, "door": true},
]
