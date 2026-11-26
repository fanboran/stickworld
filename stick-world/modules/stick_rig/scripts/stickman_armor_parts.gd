extends RefCounted
## stickman_armor_parts.gd —— 火柴人装备皮肤的部件表与调色板（纯数据，无逻辑）。
##
## 为什么独立成档：stickman_armor.gd 承担建件/应用/图集规格的逻辑，部件表随
## 9 槽 × 4 档增长后体量超过行数棘轮口径——数据表与逻辑分家，各自可读。
## 消费方一律经 stickman_armor.gd 的同名常量转发（Armor.PARTS / Armor.PALETTE /
## Armor.BONE_IDS），不直接 preload 本文件。
##
## 建模口径（形状级复用）：**一条 = 一个形状**，档位只改显隐/缩放/取色。
## 同一形状可服务多个档位（胸甲一件同时是皮甲/锁子甲/板甲，靠 scales 与
## 调色板区分），所以图集格位按形状计、不按 槽×档 计——档位再翻倍格位也不涨。
## 真正需要独立形状的只有轮廓不同的件（兜帽/披风/罩袍/靴/背包/箭袋）。

## 材质调色板（sRGB）：base=主体 / accent=带扣暗部 / hi=受光面。
## 档位 1 布（亚麻暖灰）、2 皮（深褐皮革）、3 锁子（冷钢蓝灰）、
## 4 板（亮钢——比锁子更亮，同屏并排一眼分得开；但不与白色剪影描边同色，
## 否则件与件之间丢轮廓）。四档材质词只有 布/皮/锁子/板（跨线契约
## docs/技术/架构/数据与契约/装备材质与生产链契约.md §一），本层只认档位
## 数字，不另造材质名。
const PALETTE := {
	1: {"base": Color(0.560, 0.490, 0.360), "accent": Color(0.430, 0.360, 0.250),
		"hi": Color(0.650, 0.580, 0.440)},
	2: {"base": Color(0.355, 0.228, 0.128), "accent": Color(0.240, 0.145, 0.078),
		"hi": Color(0.460, 0.310, 0.185)},
	3: {"base": Color(0.520, 0.560, 0.620), "accent": Color(0.365, 0.405, 0.470),
		"hi": Color(0.660, 0.700, 0.760)},
	4: {"base": Color(0.660, 0.690, 0.740), "accent": Color(0.400, 0.430, 0.490),
		"hi": Color(0.860, 0.885, 0.920)},
}

## 品质点缀色（精良=信息蓝 / 上乘=警告金）：与 UI 的品质色同一语义
## （StickTokens.QUALITY_COLORS = 正文白/信息蓝/警告金）。视觉层是 L1、不依赖
## ui_global，故在此持同值副本，由单测钉死两处相等防漂移。
## 生效方式：该槽品质 ≥ 精良时，此槽取 hi 调的部件（盔脊/胸甲高光/护膝等）
## 向品质色靠拢——穿在身上的护甲也读得出品质，不必开面板。
const QUALITY_ACCENT := {
	2: Color(0.55, 0.78, 1.0),
	3: Color(0.98, 0.82, 0.3),
}

## 档位上限（0 无 / 1 布 / 2 皮 / 3 锁子 / 4 板）
const TIER_MAX := 4

## 有外观件的槽（spec 档位键 <槽>；顺序 = 头到脚，UI 纸娃娃同序）。
## 主手/副手不在此列：它们是武器/盾贴图行，不经部件表。
## 与 ItemsAPI.ARMOR_SLOTS 同词同序（items 是 L1 零出向不能反向引用，
## 相等由 tests/unit/test_equip_skin.gd 钉死）。
const SLOTS := ["head", "shoulder", "chest", "hands", "legs", "feet", "back"]

## spec 里带「形态变体」的槽（<槽>_kind：0 默认 / 1 备选）
const KIND_SLOTS := ["head", "shoulder", "chest", "back"]

## 部件表。字段：
##   shape: "line" = 圆头胶囊（len 沿容器 x，w 为宽）/ "circle" = 40 边圆 r
##   pos/rot: 骨骼局部（rest 下与 rig 空间同向、y 向下；Bone2D 动画旋转整件跟随）。
##            rest 下所有骨的局部轴都与 rig 轴同向，故「沿肢体的件」rot = 该肢体
##            rest 方向角、pos = 肢体方向单位向量 × 到关节的距离
##   slot:   读 spec 哪个槽的档位
##   tiers:  出场档位集合；scales: 档位→缩放（缺省 1.0，沿容器原点等比）
##   kinds:  出场形态集合（缺省 [0]；仅 KIND_SLOTS 槽的件有意义）
##   tone:   base/accent/hi 取色；tones: 按档位覆盖取色（缺省回落 tone）
##   behind: true = 垫在身体填充之下（只露身体轮廓外的一圈/一段）
## 同一骨骼上的件按表序叠放（后写的压前写的）：胸甲在护肩之前（护肩压胸甲）、
## 罩袍在腰带之前（腰带束在袍外）、背带排在护甲件最后（压在胸甲/罩袍上）。
## 头部口径：头盔件盖住头圆（锁子档 = 露脸的开面盔、板甲档 = 只留眼缝的封闭盔），
## 不在深色头圆上贴条——条贴在脸上读成五官（兜帽线同理：罩住后上、露前脸）。
const PARTS := [
	# ── 头：头盔线（布头带 → 皮帽 → 开面盔 → 封闭板盔）/ 兜帽线 ──
	{"name": "sprite_armor_band_head", "bone": "head", "shape": "line",
		"len": 50.0, "w": 8.0, "pos": Vector2(0, -19), "rot": 0.0,
		"slot": "head", "tiers": [1], "kinds": [0], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_cap_head", "bone": "head", "shape": "line",
		"len": 44.0, "w": 19.0, "pos": Vector2(0, -33), "rot": 0.0,
		"slot": "head", "tiers": [2], "kinds": [0], "scales": {2: 0.95}, "tone": "base"},
	# 开面盔：圆心后上偏，盖住头顶与后脑，前脸下段露头圆；盔沿条沿前下边缘
	{"name": "sprite_armor_helm_dome", "bone": "head", "shape": "circle",
		"r": 24.0, "pos": Vector2(-2, -31), "rot": 0.0,
		"slot": "head", "tiers": [3], "kinds": [0], "scales": {}, "tone": "base"},
	{"name": "sprite_armor_helm_brow", "bone": "head", "shape": "line",
		"len": 14.0, "w": 4.0, "pos": Vector2(16.5, -17), "rot": -0.881,
		"slot": "head", "tiers": [3], "kinds": [0], "scales": {}, "tone": "accent"},
	# 封闭板盔：整圆盖头 + 眼缝 + 盔脊
	{"name": "sprite_armor_helm_shell", "bone": "head", "shape": "circle",
		"r": 23.5, "pos": Vector2(0, -23), "rot": 0.0,
		"slot": "head", "tiers": [4], "kinds": [0], "scales": {}, "tone": "base"},
	{"name": "sprite_armor_helm_slit", "bone": "head", "shape": "line",
		"len": 14.0, "w": 4.0, "pos": Vector2(8, -21), "rot": 0.0,
		"slot": "head", "tiers": [4], "kinds": [0], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_helm_crest", "bone": "head", "shape": "line",
		"len": 24.0, "w": 4.5, "pos": Vector2(-2, -47), "rot": 0.0,
		"slot": "head", "tiers": [4], "kinds": [0], "scales": {}, "tone": "accent"},
	# 兜帽：罩住头的后上，前脸露一道月牙；帽沿条沿开口边缘
	{"name": "sprite_armor_hood_cowl", "bone": "head", "shape": "circle",
		"r": 23.5, "pos": Vector2(-9, -28), "rot": 0.0,
		"slot": "head", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "base"},
	{"name": "sprite_armor_hood_rim", "bone": "head", "shape": "line",
		"len": 20.0, "w": 5.0, "pos": Vector2(10.7, -17.1), "rot": -1.065,
		"slot": "head", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "accent"},

	# ── 胸：胸甲线（布衣 → 皮/锁子/板胸甲 + 高光）/ 罩袍线 ──
	{"name": "sprite_armor_vest", "bone": "upper_torso", "shape": "line",
		"len": 38.0, "w": 25.0, "pos": Vector2(3, 16), "rot": 1.5707963,
		"slot": "chest", "tiers": [1], "kinds": [0], "scales": {}, "tone": "base"},
	{"name": "sprite_armor_chest_plate", "bone": "upper_torso", "shape": "line",
		"len": 42.0, "w": 27.0, "pos": Vector2(3, 16), "rot": 1.5707963,
		"slot": "chest", "tiers": [2, 3, 4], "kinds": [0], "scales": {2: 0.90, 4: 1.06}, "tone": "base"},
	{"name": "sprite_armor_chest_hi", "bone": "upper_torso", "shape": "line",
		"len": 26.0, "w": 7.0, "pos": Vector2(8, 16), "rot": 1.5707963,
		"slot": "chest", "tiers": [3, 4], "kinds": [0], "scales": {}, "tone": "hi"},
	# 罩袍：从胸兜到膝上的整片（压在腿前）+ 束带（腰带归腿甲，罩袍自带来带）
	{"name": "sprite_armor_robe", "bone": "spine_root", "shape": "line",
		"len": 78.0, "w": 30.0, "pos": Vector2(4, -18), "rot": 1.5707963,
		"slot": "chest", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "base"},
	{"name": "sprite_armor_robe_sash", "bone": "spine_root", "shape": "line",
		"len": 32.0, "w": 7.0, "pos": Vector2(4, -4), "rot": 0.0,
		"slot": "chest", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "accent"},

	# ── 肩：护肩（挂上躯干，垫在近侧肩头、压住胸甲上角）/ 披风（背后垂布）──
	# 护肩不挂大臂骨：肩关节落在头圆之内（rest 下距头心 12px），挂上去就是下巴上
	# 一颗圆点；挂躯干顶前角既在头圆之下（板甲档最上沿离头圆底 ≥3px），又对着手臂根。
	{"name": "sprite_armor_pauldron", "bone": "upper_torso", "shape": "circle",
		"r": 10.0, "pos": Vector2(14.5, -0.6), "rot": 0.0,
		"slot": "shoulder", "tiers": [1, 2, 3, 4], "kinds": [0],
		"scales": {1: 0.55, 2: 0.75, 3: 1.0, 4: 1.25}, "tone": "accent", "tones": {4: "base"}},
	{"name": "sprite_armor_cape", "bone": "upper_torso", "shape": "line",
		"len": 150.0, "w": 34.0, "pos": Vector2(-18, 56), "rot": 1.5707963,
		"slot": "shoulder", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "base",
		"behind": true},
	{"name": "sprite_armor_cape_clasp", "bone": "upper_torso", "shape": "circle",
		"r": 4.0, "pos": Vector2(12, 4), "rot": 0.0,
		"slot": "shoulder", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "hi"},

	# ── 手：护腕（挂小臂骨、沿前臂中段；四档靠缩放+取色区分）+ 护手（腕关节的圆）──
	# 前臂外 rest 方向角 1.6346（肘→腕 (-3.1, 48.7)）；前臂内 0.8057（(33.8, 35.2)）
	{"name": "sprite_armor_bracer_o", "bone": "forearm_outer", "shape": "line",
		"len": 20.0, "w": 11.0, "pos": Vector2(-1.5, 23.9), "rot": 1.6346,
		"slot": "hands", "tiers": [1, 2, 3, 4], "scales": {1: 0.7, 4: 1.15},
		"tone": "base", "tones": {1: "accent"}},
	{"name": "sprite_armor_bracer_i", "bone": "forearm_inner", "shape": "line",
		"len": 20.0, "w": 11.0, "pos": Vector2(16.7, 17.4), "rot": 0.8057,
		"slot": "hands", "tiers": [1, 2, 3, 4], "scales": {1: 0.7, 4: 1.15},
		"tone": "base", "tones": {1: "accent"}},
	{"name": "sprite_armor_gauntlet_o", "bone": "hand_outer", "shape": "circle",
		"r": 6.5, "pos": Vector2(-0.2, 3.0), "rot": 0.0,
		"slot": "hands", "tiers": [3, 4], "scales": {3: 0.9, 4: 1.05}, "tone": "base", "tones": {4: "hi"}},
	{"name": "sprite_armor_gauntlet_i", "bone": "hand_inner", "shape": "circle",
		"r": 6.5, "pos": Vector2(2.1, 2.2), "rot": 0.0,
		"slot": "hands", "tiers": [3, 4], "scales": {3: 0.9, 4: 1.05}, "tone": "base", "tones": {4: "hi"}},

	# ── 背：背包（躯干背后的一团 + 前胸背带）/ 箭袋（背后斜挂 + 露出的箭羽）──
	{"name": "sprite_armor_pack", "bone": "chest_mid", "shape": "line",
		"len": 30.0, "w": 26.0, "pos": Vector2(-20, 0), "rot": 1.5707963,
		"slot": "back", "tiers": [1, 2, 3, 4], "kinds": [0], "scales": {1: 0.85, 4: 1.12},
		"tone": "base", "behind": true},
	{"name": "sprite_armor_pack_strap", "bone": "upper_torso", "shape": "line",
		"len": 40.0, "w": 3.5, "pos": Vector2(4, 10), "rot": 0.9,
		"slot": "back", "tiers": [1, 2, 3, 4], "kinds": [0], "scales": {}, "tone": "hi"},
	{"name": "sprite_armor_quiver", "bone": "chest_mid", "shape": "line",
		"len": 36.0, "w": 12.0, "pos": Vector2(-17, 4), "rot": 1.22,
		"slot": "back", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "base",
		"behind": true},
	{"name": "sprite_armor_quiver_arrows", "bone": "chest_mid", "shape": "line",
		"len": 12.0, "w": 7.0, "pos": Vector2(-25, -17), "rot": 1.22,
		"slot": "back", "tiers": [1, 2, 3, 4], "kinds": [1], "scales": {}, "tone": "hi",
		"behind": true},

	# ── 腰腿：腰带恒有 → 皮裙 → 锁子裙甲/侧摆；布/皮/锁子护胫 ──
	# 小腿外 rest 方向角 1.5289（膝→踝 (2.9, 68.9)）；小腿内 1.8186（(-16.9, 66.9)）
	{"name": "sprite_armor_belt", "bone": "spine_root", "shape": "line",
		"len": 30.0, "w": 8.0, "pos": Vector2(3, 4), "rot": 0.0,
		"slot": "legs", "tiers": [1, 2, 3, 4], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_skirt", "bone": "spine_root", "shape": "line",
		"len": 32.0, "w": 9.0, "pos": Vector2(3, 12), "rot": 0.0,
		"slot": "legs", "tiers": [2, 3, 4], "scales": {2: 0.84, 4: 1.05}, "tone": "base"},
	{"name": "sprite_armor_tasset_l", "bone": "spine_root", "shape": "line",
		"len": 14.0, "w": 7.0, "pos": Vector2(-10, 20), "rot": 1.5707963,
		"slot": "legs", "tiers": [3, 4], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_tasset_r", "bone": "spine_root", "shape": "line",
		"len": 14.0, "w": 7.0, "pos": Vector2(16, 20), "rot": 1.5707963,
		"slot": "legs", "tiers": [3, 4], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_wrap_o", "bone": "shin_outer", "shape": "line",
		"len": 15.0, "w": 5.0, "pos": Vector2(1.9, 44), "rot": 1.5289,
		"slot": "legs", "tiers": [1], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_wrap_i", "bone": "shin_inner", "shape": "line",
		"len": 15.0, "w": 5.0, "pos": Vector2(-10.8, 42.7), "rot": 1.8186,
		"slot": "legs", "tiers": [1], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_greave_o", "bone": "shin_outer", "shape": "line",
		"len": 36.0, "w": 10.0, "pos": Vector2(1.4, 34), "rot": 1.5289,
		"slot": "legs", "tiers": [2, 3, 4], "scales": {2: 0.82, 4: 1.1}, "tone": "base"},
	{"name": "sprite_armor_greave_i", "bone": "shin_inner", "shape": "line",
		"len": 36.0, "w": 10.0, "pos": Vector2(-8.3, 33.0), "rot": 1.8186,
		"slot": "legs", "tiers": [2, 3, 4], "scales": {2: 0.82, 4: 1.1}, "tone": "base"},
	{"name": "sprite_armor_knee_o", "bone": "shin_outer", "shape": "circle",
		"r": 6.0, "pos": Vector2(0, 3), "rot": 0.0,
		"slot": "legs", "tiers": [2, 3, 4], "scales": {2: 0.78, 4: 1.15}, "tone": "hi"},
	{"name": "sprite_armor_knee_i", "bone": "shin_inner", "shape": "circle",
		"r": 6.0, "pos": Vector2(0, 3), "rot": 0.0,
		"slot": "legs", "tiers": [2, 3, 4], "scales": {2: 0.78, 4: 1.15}, "tone": "hi"},

	# ── 脚：靴筒（挂小腿骨下段、沿小腿、包住脚踝；随小腿）+ 靴面（挂脚踝骨；随脚掌）──
	{"name": "sprite_armor_boot_shaft_o", "bone": "shin_outer", "shape": "line",
		"len": 20.0, "w": 15.0, "pos": Vector2(2.3, 54.9), "rot": 1.5289,
		"slot": "feet", "tiers": [1, 2, 3, 4], "scales": {1: 0.78, 2: 0.9, 4: 1.1},
		"tone": "base", "tones": {1: "accent"}},
	{"name": "sprite_armor_boot_shaft_i", "bone": "shin_inner", "shape": "line",
		"len": 20.0, "w": 15.0, "pos": Vector2(-13.5, 53.2), "rot": 1.8186,
		"slot": "feet", "tiers": [1, 2, 3, 4], "scales": {1: 0.78, 2: 0.9, 4: 1.1},
		"tone": "base", "tones": {1: "accent"}},
	{"name": "sprite_armor_boot_foot_o", "bone": "foot_outer", "shape": "line",
		"len": 19.0, "w": 14.0, "pos": Vector2(4, 2), "rot": 0.0,
		"slot": "feet", "tiers": [1, 2, 3, 4], "scales": {1: 0.78, 2: 0.92, 4: 1.0},
		"tone": "base", "tones": {1: "accent"}},
	{"name": "sprite_armor_boot_foot_i", "bone": "foot_inner", "shape": "line",
		"len": 19.0, "w": 14.0, "pos": Vector2(4, 2), "rot": 0.0,
		"slot": "feet", "tiers": [1, 2, 3, 4], "scales": {1: 0.78, 2: 0.92, 4: 1.0},
		"tone": "base", "tones": {1: "accent"}},
]

## 骨骼名 → SKELETON_DATA id（本表只挂这些骨；未知骨安全跳过）
const BONE_IDS := {
	"head": 10, "upper_torso": 7, "spine_root": 21, "chest_mid": 22,
	"shin_outer": 3, "shin_inner": 11, "foot_outer": 4, "foot_inner": 12,
	"forearm_outer": 1, "forearm_inner": 14, "hand_outer": 2, "hand_inner": 15,
}
