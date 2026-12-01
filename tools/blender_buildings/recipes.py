# -*- coding: utf-8 -*-
"""建筑配方数据：等级与体量级表、屋顶与部件词表、配方表。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §2.4（配方）、
docs/设计/系统/19-建筑规制与模块化拼接.md §六（等级规则表）。
本文件是纯数据，不含逻辑；RECIPES 按功能配方、公建配方、乱石配方与阶梯山墙配方分段书写
（parts 由 compose.anchor_parts 读成部件挂点表）。

等级（`level`）与开间数（`bays`、`ground`）
    每个配方点名一个等级 R0~R5，主导块的开间数必须落进 `LEVEL_BAYS[level]`；R2 起主导块
    面宽必须是奇数开间（19 §六「偶数与奇数」：正门落在中间开间，双开间只用于附属体与
    R0~R1）。所以 `ground` 按开间数分别给摆法——同一个配方在 3 开间与 5 开间下摆法不同
    （奇数开间正门居中、两侧对称布窗），`compose.instantiate` 按本变体取到的 `bays` 查表。
    附属块（wing / annex）可以双开间，不受等级开间数与奇偶约束。

逐层混材（`material` 候选里直接写 list）
    字段值仍是「候选集」：tuple 是二选一 / 多选一，候选取到 **list** 时它表示该块的逐层
    材质（自下而上，长度按 `storeys` 展开、末层重复到顶）——如 `["stone", "wood"]` 在
    3 层块上＝石 / 木 / 木。合法性（上轻下重、木上只压木、层数范围）由
    `layer_materials.violation` / `compose.validate` 判；卡名材质段写 `<底料>-<顶料>`。

屋顶料变体（`roof_mat` 写 `Rotate`）
    块 spec 的可选字段 `roof_mat` 覆盖屋面**料**（材质 key，如 `patina` 铜绿），屋面的起坡 /
    厚度 / 压顶 / 封檐板仍取顶层材质行。配方里用 `Rotate(None, "<料名>")` 按变体号轮转：
    None 的变体不写这个字段（走现行屋顶），其余变体换料。公建（R4 / R5 的五个配方）按
    `PATINA_ROOF` 在现行屋顶与铜绿之间轮转；屋面**排布**变体也走这条路——`pantile` 筒瓦
    （砖族阶梯配方）与 `stone_slab` 石片顶（乱石民居）与母料同结构族（`buildings._roof_family`），
    只换贴图排布；不写这个字段的配方与块逐字段不变。
灰泥色（块的可选字段 `plaster`）
    写法同别的候选字段：`plaster=("butter", "ochre")` 按变体号取定一个色名（七色见
    `plaster_colors.PLASTER_NAMES`）。只对上层是灰泥填充的块有效（wood 与木层的混材）；
    写在主导块上，没自己写的块都跟它——一栋楼一种灰泥色。同一配方的变体轮转着取色，
    街上一排木楼才不会是一色的奶白。
灰泥剥落（块的可选字段 `peeled`，布尔）
    `peeled=Rotate(None, True)` 按变体号轮转：轮到 True 的变体上层灰泥换剥落灰泥（同色，3 米见方 2~3 处
    缺口露砖），轮到 None 的变体不带这个键——街上新房旧房夹杂。只对上层是灰泥填充的块有效。
屋顶形制（块的可选字段 `roof_shape`）
    `roof_shape=Rotate(None, "round")` 按变体号轮转：轮到 "round" 的变体把檐口朝街的**茅草**顶
    换成圆润厚重的胖拱截面 + 垂坠草须（PB-12g），轮到 None 的变体不带这个键——同一排茅舍里
    两种草顶夹杂。只接 `roof="eave"` 的茅草顶（见 `block.build_block` 的校验）。
入口变体（块的可选字段 `entrance`）
    块条目的可选字段 `entrance=OneOf("center", "left", "right")`：按字段随机源取定入口位置，
    `compose.instantiate` 在这一步把首层唯一的门移到目标开间（与那一间的窗对调）。写了它的
    主导块在等级规制里改判「正门恰一处、可偏置」（`level_rules`），不再要求正中。
阶梯山墙的族内多样性（块的可选字段 `step_count` / `step_top` / `step_lift` / `step_taper` /
`quoin_rhythm` / `cap_t` 与窗组 `win_group`）
    只在 `roof="stepped"` 的块上生效（`win_group` 不限屋顶）：阶数、顶阶收分、抬升（瓦带宽度）、
    阶高渐变、白隅石节奏、压顶厚、一开间并排几窗——同一配方的变体靠这几条轴区分，不靠宽度 /
    层数。字段口径见 `block.py` 头注与 `block_roofs.stepped`。
变体号跨度（配方根的可选字段 `variants`）
    配方允许的变体号总数（缺省 20，即 0~19）。族内轴多的配方扩到 32 / 40，让每配方凑得出
    12 张以上明显可辨的合法变体；单测按这个跨度跑合法变体统计（`test_recipes._measure`）。
"""

#: 体量级 → 总面宽的格数区间（闭区间）：组合出的建筑总面宽必须落进配方的体量级
SIZE_CLASS_CELLS = {"S1": (17, 24), "S2": (19, 31), "S3": (31, 52), "S4": (60, 143), "S5": (143, 360)}

#: 等级 → 主导块的开间数区间（闭区间；19 §六 等级表）。R5 的「主体 14+」以 99 收口
LEVEL_BAYS = {"R0": (1, 2), "R1": (2, 3), "R2": (3, 5), "R3": (5, 7), "R4": (7, 14), "R5": (14, 99)}

#: 等级自低到高的次序：判「≥ 某等级」与「不高于主导块等级」用
LEVEL_ORDER = ("R0", "R1", "R2", "R3", "R4", "R5")

#: 这个等级起主导块面宽必须是奇数开间（19 §六「偶数与奇数」：双开间只给附属体与 R0~R1）
LEVEL_ODD_MIN = "R2"

#: 块的屋顶词表（装配器设计 §2.1）。eave＝檐口朝街（屋脊平行于街，单块壳体卡全是这种）；
#: gable＝山墙朝街（屋脊垂直于街，与 eave 沿街交替）；stepped＝阶梯山墙（同 gable 的屋脊朝向，
#: 前山墙砌成一列自下而上收窄的砖阶、每级压白石——红砖 + 白隅石的做法）；shed＝单坡（附属块用）
ROOF_NAMES = ("eave", "gable", "stepped", "shed")

#: 屋顶形制词表（`roof_shape` 块字段）：round = 圆润厚重茅草（胖拱截面 + 垂坠草须，PB-12g）。
#: 形制是「同一个屋顶词条下的截面变体」——只接檐口朝街的茅草顶（见 `block.build_block`）。
ROOF_SHAPES = ("round",)

#: 部件词表（装配器设计 §2.3）：配方 parts 里 part 的合法取值。挂法与几何对照见 attach.py
PART_NAMES = ("porch", "awning", "awning_canvas", "sign", "dormer", "chimney",
              "shop_window", "arch", "pilasters", "lantern", "dome", "clock", "bell",
              "flag", "lamp")


class OneOf(tuple):
    """候选集：即使只有两个 int 也按「二选一」取（普通 2 元 int 元组是闭区间）。

    开间数要跨过偶数档时用它：R2 起的配方主块写 `bays=OneOf(3, 5)`（3 或 5 开间，
    不含 4——4 开间过不了组合器的奇偶规制）。
    """

    def __new__(cls, *values):
        return super().__new__(cls, values)


class Rotate(tuple):
    """按变体号轮转取值：第 n 个变体号取 `values[n % len(values)]`（确定性，不走随机流）。

    与 `OneOf` 的区别：OneOf 是候选集——每个变体按各自的字段随机流抽一个；Rotate 是按变体号
    依次轮转，结构上保证每个取值都覆盖到成排的变体（公建屋顶隔一变体在现行屋顶与铜绿之间
    轮转，20 个变体里必然两半都有，不靠随机抽样凑）。轮转表里的 `None` 表示该变体**不写**
    这个字段（走缺省 / 现状取法）。
    """

    def __new__(cls, *values):
        return super().__new__(cls, values)


#: 公建配方的屋顶料轮转（PB-12c）：偶数变体不写 `roof_mat`（走材质行的现行屋顶——石 = 石板瓦、
#: 砖 = 陶瓦），奇数变体换成铜绿（`materials.py` 的 `patina`）。现行屋顶随块的材质而定，配方里
#: 写不出具体料名，所以用轮转表「None = 现行 / 'patina' = 铜绿」表达；屋面的起坡 / 厚度 / 压顶
#: 等结构取数仍跟顶层材质行（`layer_materials.roof_row` 只换料）。
PATINA_ROOF = Rotate(None, "patina")


#: 鱼鳞石板瓦轮转（PB-12e）：偶数变体走材质行的现行屋顶（乱石 = 大石板瓦），奇数变体换深蓝
#: 鱼鳞瓦（`materials.slate_scale`）。写法与铜绿同：None 的变体不写 roof_mat。
SLATE_SCALE_ROOF = Rotate(None, "slate_scale")

#: 乱石民居屋面轮转（PB-12e + 石片顶）：奇数变体换深蓝鱼鳞瓦；偶数变体在现行石板瓦与
#: `stone_slab` 石片顶之间轮转（4 相位保住「奇数 = 鱼鳞瓦」的轮转承诺）。
RUBBLE_ROOF_MAT = Rotate(None, "slate_scale", "stone_slab", "slate_scale")

#: 圆润厚重茅草轮转（PB-12g）：奇数变体把主楼的草顶换成胖拱截面 + 垂坠草须
#: （块 spec 的 `roof_shape="round"`）；偶数变体不带这个键，走现行三角草顶。
ROUND_THATCH = Rotate(None, "round")


#: 配方表：功能名 → dict(level, size, opening, blocks=[...], parts=[...])
RECIPES = {
    # 小宅（R1·S1）：茅草单层，两三开间；四成变体带一间单层附属。R1 允许双开间，门在左间
    "cottage": dict(
        name="cottage",
        level="R1",
        size="S1",
        opening="door_win",
        blocks=[
            dict(material="thatch", bays=(2, 3), storeys=1, roof="eave",
                 roof_shape=ROUND_THATCH,
                 ground={2: ["door", "win"],
                         3: ["win", "door", "win"]}),
            dict(material="thatch", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground={1: ["win"]}, chance=0.4),
        ],
        parts=[dict(part="chimney", on="main")],
    ),
    # 民宅（R2·S2）：木或砖，两三层，三五开间；一半变体带一间单层低侧翼
    # 材质候选带两种混造（首层石 / 砖 + 其上木骨层，19 §5.6「上轻下重」）。两种混材写在
    # 「木 / 砖」之后：变体号按候选序号取料，排在后面的两种让本配方 0-19 的合法变体里
    # 出得来石上木民居（合法变体由开间 / 面宽定，与材质无关）
    # 灰泥色按变体轮转（19 §5.7 半木粉墙的暖色灰泥：奶白 / 鹅黄 / 淡赭 / 奶油杏 / 暖米白五色）；
    # 写在主导块上，木翼楼没自己写就跟主楼同色。取到砖 / 石作主块时上层没有灰泥，这个色不显
    "house": dict(
        name="house",
        level="R2",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick", ["brick", "wood"], ["stone", "wood"]),
                 bays=OneOf(3, 5), storeys=(2, 3),
                 roof=("eave", "gable"),
                 plaster=("cream", "butter", "ochre", "apricot", "sand"),
                 peeled=Rotate(None, True),
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="right", bays=1,
                 storeys=1, roof="eave", ground={1: ["win"]}, chance=0.5),
        ],
        parts=[dict(part="chimney", on="main"),
               dict(part="dormer", on="main", count=(1, 2))],
    ),
    # 店面（R2·S2）：木或砖，两三层，三五开间；门紧邻的一间是敞口店面（门在正中，敞口在门左）
    # 材质候选同民宅带两种混造（候选序同 house：砖上木 / 石上木排在后两位）；四成变体带一间
    # 木造柱棚「摊棚」——柱列 + 双坡顶、无墙（19 §5.5 的柱棚 / 敞廊，本轮唯一的木柱棚）
    "shop": dict(
        name="shop",
        level="R2",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick", ["brick", "wood"], ["stone", "wood"]),
                 bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
                 ground={3: ["stall", "door", "win"],
                         5: ["win", "stall", "door", "win", "win"]}),
            dict(material="wood", role="canopy", rel="abut", side="right", bays=(1, 2),
                 storeys=1, roof="eave",
                 ground={1: ["blank"], 2: ["blank", "blank"]}, chance=0.4),
        ],
        parts=[dict(part="awning", on="main", at="stall"),
               dict(part="awning_canvas", on="main", at="stall", chance=0.65),
               dict(part="sign", on="main", at="door"),
               dict(part="shop_window", on="main", at="stall")],
    ),
    # 酒馆（R2·S3）：砖造两三层；六成变体带木造单层侧翼；一层窗上挂靛蓝条纹布棚
    "tavern": dict(
        name="tavern",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="brick", bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="right", bays=(1, 2),
                 storeys=1, roof="eave",
                 ground={1: ["win"], 2: ["win", "win"]}, chance=0.6),
        ],
        parts=[dict(part="porch", on="main", at="door"),
               dict(part="awning_canvas", on="main", at="win", count=1, chance=0.6,
                    style="blue"),
               dict(part="sign", on="main", at="door"),
               dict(part="dormer", on="main", count=(1, 2)),
               dict(part="chimney", on="wing")],
    ),
    # 面包房（R2·S3）：木或砖，两层；必带一间木造单层烤炉附属
    # 灰泥色取偏暖的四色（鹅黄 / 淡赭 / 奶油杏 / 陶土红），与民居的浅色拉开；烤炉附属跟主块同色
    "bakery": dict(
        name="bakery",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick"), bays=OneOf(3, 5), storeys=2, roof="eave",
                 plaster=("butter", "ochre", "apricot", "terracotta"),
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground={1: ["win"]}),
        ],
        parts=[dict(part="chimney", on="annex"),
               dict(part="awning", on="main", at="door")],
    ),
    # 铁匠铺（R2·S3）：茅草或木造单层，三五开间；门一侧是炉口；一半变体带附属
    "smithy": dict(
        name="smithy",
        level="R2",
        size="S3",
        opening="door_forge",
        blocks=[
            dict(material=("thatch", "wood"), bays=OneOf(3, 5), storeys=1, roof="eave",
                 ground={3: ["forge", "door", "win"],
                         5: ["win", "forge", "door", "win", "win"]}),
            dict(material="wood", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground={1: ["win"]}, chance=0.5),
        ],
        parts=[dict(part="chimney", on="main", at="forge")],
    ),
    # 仓库（R2·S3）：木造一到三层，五开间；正中一间是车马门
    "warehouse": dict(
        name="warehouse",
        level="R2",
        size="S3",
        opening="gate",
        blocks=[
            dict(material="wood", bays=5, storeys=(1, 3), roof="eave",
                 ground={5: ["win", "win", "gate", "win", "win"]}),
        ],
        parts=[dict(part="flag", on="main")],
    ),
    # 谷仓 / 马厩（R2·S3）：茅草或木造单层，三五开间；正中一间车马门；一半变体带附属：
    # 一侧木造后厢，另一侧另有五成变体带茅草「露天草棚 / 柴棚」——单坡顶、柱列落地、无墙
    # （19 §5.5 的露天草棚；单坡低侧朝街，棚顶明显压在主楼屋面之下）
    "barn": dict(
        name="barn",
        level="R2",
        size="S3",
        opening="gate",
        blocks=[
            dict(material=("thatch", "wood"), bays=OneOf(3, 5), storeys=1, roof="eave",
                 ground={3: ["win", "gate", "win"],
                         5: ["win", "win", "gate", "win", "win"]}),
            dict(material="wood", role="annex", rel="abut", bays=(1, 2), storeys=1,
                 roof="shed", ground={1: ["win"], 2: ["win", "win"]}, chance=0.5),
            dict(material="thatch", role="canopy", rel="abut", side="left", bays=(1, 2),
                 storeys=1, roof="shed",
                 ground={1: ["blank"], 2: ["blank", "blank"]}, chance=0.5),
        ],
        parts=[dict(part="porch", on="main", at="gate")],
    ),
    # 客栈（R2·S3）：砖造两三层；必带左侧木造单层双开间翼
    # 灰泥色落在左侧木翼楼的山墙三角（主块是砖，没有灰泥面；色写在主块上，翼楼跟它）——
    # 奶白 / 奶油杏 / 褪色粉橘 / 暖米白
    "inn": dict(
        name="inn",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="brick", bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
                 plaster=("cream", "apricot", "rose", "sand"),
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="left", bays=2, storeys=1,
                 roof="eave", ground={2: ["win", "win"]}),
        ],
        parts=[dict(part="porch", on="main", at="door"),
               dict(part="sign", on="main", at="door"),
               dict(part="chimney", on="main")],
    ),
    # 行会堂（R3·S3）：砖造三层，五到七开间，正面一排壁柱
    "guildhall": dict(
        name="guildhall",
        level="R3",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="brick", bays=OneOf(5, 7), storeys=3, roof="eave",
                 ground={5: ["win", "win", "door", "win", "win"],
                         7: ["win", "win", "win", "door", "win", "win", "win"]}),
        ],
        parts=[dict(part="pilasters", on="main"),
               dict(part="flag", on="main")],
    ),
    # ── 公建（R4·S4；19 §六「公共」：7~14 开间、柱廊门厅、可用钟楼 / 穹顶；取形见 19 §十四）──
    # 主块一律 7 开间、正门在第 3 间；翼楼写定值（左右对称），材质跟主块（"main"）。
    # 市政厅：主体 + 两翼 + crown 钟楼（灯亭 + 尖顶帽上立旗、塔身钟面）+ 大门拱与台阶。
    # 门开间前不立柱廊门厅——它的檐枋在 26° 俯角下会把门上方的拱头整段挡掉（`portal.arch_site`）。
    "town_hall": dict(
        name="town_hall",
        level="R4",
        size="S4",
        opening="door_win",
        blocks=[
            dict(material=("stone", "brick"), bays=7, bay_cells=7, storeys=(3, 4), roof=("eave", "gable"),
                 roof_mat=PATINA_ROOF,
                 ground={7: ["win", "win", "win", "door", "win", "win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="left", bays=3, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={3: ["win", "win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="right", bays=3, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={3: ["win", "win", "win"]}),
            dict(material="main", role="tower", rel="crown", bays=1, storeys=(2, 3), roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={1: ["win"]}),
        ],
        parts=[dict(part="pilasters", on="main", count=6),
               dict(part="flag", on="tower"),
               dict(part="clock", on="tower"),
               dict(part="lantern", on="tower", style="arcade"),
               dict(part="dome", on="tower", style="cap"),
               dict(part="arch", on="main", at="door")],
    ),
    # 学院：主体 + 两翼 + front 柱廊门厅 + crown 塔（柱廊灯亭 + 圆顶）
    "academy": dict(
        name="academy",
        level="R4",
        size="S4",
        opening="door_win",
        blocks=[
            dict(material=("stone", "brick"), bays=7, bay_cells=7, storeys=3, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={7: ["win", "win", "win", "door", "win", "win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="left", bays=2, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={2: ["win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="right", bays=2, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={2: ["win", "win"]}),
            # 柱廊门厅走 porch.py（屋面取材质行的 roof），不参与铜绿轮转——小屋面留木色
            dict(material="wood", role="porch", rel="front", bays=1, storeys=1, roof="shed",
                 ground={1: ["door"]}, bay=3),
            dict(material="main", role="tower", rel="crown", bays=1, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={1: ["win"]}),
        ],
        parts=[dict(part="pilasters", on="main", count=6),
               dict(part="lantern", on="tower"),
               dict(part="dome", on="tower")],
    ),
    # 兵营：主体 + 两翼，正中一间车马门（门洞拱 + 台阶），屋脊一面旗
    "barracks": dict(
        name="barracks",
        level="R4",
        size="S4",
        opening="gate",
        blocks=[
            dict(material=("stone", "brick"), bays=7, bay_cells=7, storeys=3, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={7: ["win", "win", "win", "gate", "win", "win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="left", bays=2, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={2: ["win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="right", bays=2, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF,
                 ground={2: ["win", "win"]}),
        ],
        parts=[dict(part="flag", on="main"),
               dict(part="arch", on="main", at="gate")],
    ),
    # 小教堂（罗曼式，R4 才许用钟楼）：7 开间石造 + 贴在右侧的 4 层钟楼（底层是门）；
    # 钟楼顶 = 圆拱钟亭（灯亭里挂钟；前脸不立中柱、开一个宽拱——中柱会把钟劈成两瓣）+ 低矮尖顶
    "chapel": dict(
        name="chapel",
        level="R4",
        size="S4",
        opening="door_win",
        blocks=[
            dict(material="stone", bays=7, bay_cells=8, storeys=3, roof="gable",
                 roof_mat=PATINA_ROOF,
                 ground={7: ["win", "win", "win", "door", "win", "win", "win"]}),
            dict(material="main", role="tower", rel="abut", side="right", bays=1, bay_cells=8, storeys=4,
                 roof="eave", roof_mat=PATINA_ROOF, ground={1: ["door"]}),
        ],
        parts=[dict(part="arch", on="main", at="door"),
               dict(part="lantern", on="tower", style="arcade"),
               dict(part="bell", on="tower"),
               dict(part="dome", on="tower", style="cap"),
               dict(part="pilasters", on="main")],
    ),
    # 大教堂（R5·S5；「主体 14+」，哥特式）：17 开间石造中殿 + 西端塔（仪典大门）+ attach 横厅 +
    # crown 交叉塔；两处尖拱门，西塔顶尖拱灯亭 + 尖塔、交叉塔顶尖拱灯亭 + 顶帽（同 role 的两座塔
    # 按 rel 各挂各的）
    "cathedral": dict(
        name="cathedral",
        level="R5",
        size="S5",
        opening="door_win",
        blocks=[
            dict(material="stone", bays=17, bay_cells=8, storeys=4, roof="gable",
                 roof_mat=PATINA_ROOF,
                 ground={17: ["win"] * 8 + ["door"] + ["win"] * 8}),
            dict(material="main", role="tower", rel="abut", side="left", bays=1, bay_cells=8, storeys=4,
                 roof="eave", roof_mat=PATINA_ROOF, ground={1: ["gate"]}),
            dict(material="main", role="transept", rel="attach", align="center", bays=3, bay_cells=8,
                 storeys=3, roof="gable", roof_mat=PATINA_ROOF, ground={3: ["win", "win", "win"]}),
            dict(material="main", role="tower", rel="crown", bays=1, bay_cells=8, storeys=2, roof="eave",
                 roof_mat=PATINA_ROOF, ground={1: ["win"]}),
        ],
        parts=[dict(part="arch", on="main", at="door", style="point"),
               dict(part="arch", on="tower", at="gate", style="point"),
               dict(part="lantern", on="tower", rel="abut", style="pointed"),
               dict(part="lantern", on="tower", rel="crown", style="pointed"),
               dict(part="dome", on="tower", rel="abut", style="spire"),
               dict(part="dome", on="tower", rel="crown", style="cap"),
               dict(part="pilasters", on="main", count=8)],
    ),
    # ── 乱石琢石（城镇主流，19 §5.7；PB-11m）：民居 / 铁匠铺 / 仓库 / 市政各一个。做法照各自的功能原型
    # （house / smithy / warehouse / town_hall），只把主导块换成 rubble 材质——墙、腰线、窗形、层高全由
    # 材质行给（shell_materials 的 rubble 行：层高 267 / 257，蓝灰腰线 66 高）。附属块仍是木造。
    # 乱石民居（R2·S2）：一到三层、三五开间；一半变体带一间木造单层侧翼（同 house）；
    # 奇数变体主楼换深蓝鱼鳞石板顶（PB-12e），偶数变体在现行石板瓦与石片顶
    # （`stone_slab_roof`：大块暖灰石片，山地石片顶的构造语言）之间轮转
    "rubble_house": dict(
        name="rubble_house",
        level="R2",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material="rubble", bays=OneOf(3, 5), storeys=(1, 3),
                 roof=("eave", "gable"),
                 roof_mat=RUBBLE_ROOF_MAT,
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="right", bays=1,
                 storeys=1, roof="eave", ground={1: ["win"]}, chance=0.5),
        ],
        parts=[dict(part="chimney", on="main"),
               dict(part="dormer", on="main", count=(1, 2))],
    ),
    # 乱石铁匠铺（R2·S3）：单层、三五开间，门一侧是炉口——样例实景就是这种石造铁匠铺；一半变体带附属
    "rubble_smithy": dict(
        name="rubble_smithy",
        level="R2",
        size="S3",
        opening="door_forge",
        blocks=[
            dict(material="rubble", bays=OneOf(3, 5), storeys=1, roof="eave",
                 ground={3: ["forge", "door", "win"],
                         5: ["win", "forge", "door", "win", "win"]}),
            dict(material="wood", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground={1: ["win"]}, chance=0.5),
        ],
        parts=[dict(part="chimney", on="main", at="forge")],
    ),
    # 乱石仓库（R2·S3）：一到三层、五开间，正中一间车马门
    "rubble_warehouse": dict(
        name="rubble_warehouse",
        level="R2",
        size="S3",
        opening="gate",
        blocks=[
            dict(material="rubble", bays=5, storeys=(1, 3), roof="eave",
                 ground={5: ["win", "win", "gate", "win", "win"]}),
        ],
        parts=[dict(part="flag", on="main")],
    ),
    # 乱石市政厅（R4·S4）：主体 + 两翼 + crown 钟楼，做法同 town_hall，通体乱石琢石
    "rubble_town_hall": dict(
        name="rubble_town_hall",
        level="R4",
        size="S4",
        opening="door_win",
        blocks=[
            dict(material="rubble", bays=7, bay_cells=7, storeys=(3, 4), roof=("eave", "gable"),
                 ground={7: ["win", "win", "win", "door", "win", "win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="left", bays=3, storeys=2, roof="eave",
                 ground={3: ["win", "win", "win"]}),
            dict(material="main", role="wing", rel="abut", side="right", bays=3, storeys=2, roof="eave",
                 ground={3: ["win", "win", "win"]}),
            dict(material="main", role="tower", rel="crown", bays=1, storeys=(2, 3), roof="eave",
                 ground={1: ["win"]}),
        ],
        parts=[dict(part="pilasters", on="main", count=6),
               dict(part="flag", on="tower"),
               dict(part="clock", on="tower"),
               dict(part="lantern", on="tower", style="arcade"),
               dict(part="dome", on="tower", style="cap"),
               dict(part="arch", on="main", at="door")],
    ),
    # ── 乱石商业（PB-11o）：城镇主流是乱石琢石，商业街不能整条是砖 / 木。店面 / 酒馆 / 面包房 / 客栈各照自己的
    # 功能原型（shop / tavern / bakery / inn）做一遍，只把主导块换成 rubble；柱棚 / 侧翼 / 烤炉间照旧是木造。
    # 乱石店面（R2·S2）：两三层、三五开间，门紧邻的一间是敞口店面；四成变体带木造柱棚
    "rubble_shop": dict(
        name="rubble_shop",
        level="R2",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material="rubble", bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
                 ground={3: ["stall", "door", "win"],
                         5: ["win", "stall", "door", "win", "win"]}),
            dict(material="wood", role="canopy", rel="abut", side="right", bays=(1, 2),
                 storeys=1, roof="eave",
                 ground={1: ["blank"], 2: ["blank", "blank"]}, chance=0.4),
        ],
        parts=[dict(part="awning", on="main", at="stall"),
               dict(part="sign", on="main", at="door"),
               dict(part="shop_window", on="main", at="stall")],
    ),
    # 乱石酒馆（R2·S3）：两三层；六成变体带木造单层侧翼
    "rubble_tavern": dict(
        name="rubble_tavern",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="rubble", bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="right", bays=(1, 2),
                 storeys=1, roof="eave",
                 ground={1: ["win"], 2: ["win", "win"]}, chance=0.6),
        ],
        parts=[dict(part="porch", on="main", at="door"),
               dict(part="sign", on="main", at="door"),
               dict(part="dormer", on="main", count=(1, 2)),
               dict(part="chimney", on="wing")],
    ),
    # 乱石面包房（R2·S3）：两层；必带一间木造单层烤炉附属
    "rubble_bakery": dict(
        name="rubble_bakery",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="rubble", bays=OneOf(3, 5), storeys=2, roof="eave",
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground={1: ["win"]}),
        ],
        parts=[dict(part="chimney", on="annex"),
               dict(part="awning", on="main", at="door")],
    ),
    # 乱石客栈（R2·S3）：两三层；必带左侧木造单层双开间翼，灰泥色落在木翼楼上（同 inn）
    "rubble_inn": dict(
        name="rubble_inn",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="rubble", bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
                 plaster=("cream", "apricot", "rose", "sand"),
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="left", bays=2, storeys=1,
                 roof="eave", ground={2: ["win", "win"]}),
        ],
        parts=[dict(part="porch", on="main", at="door"),
               dict(part="sign", on="main", at="door"),
               dict(part="chimney", on="main")],
    ),
    # ── 玻璃花房 / 炼金温室（PB-12f）：锻铁骨架 + 铅条玻璃。主导块的材质族 `greenhouse`
    # （墙与顶都是 leaded 玻璃、木骨换 iron 骨架），一层各开间是铁框大铅条玻璃窗；单层或两层、
    # 五开间宽面（R3 的玻棚 / 温室），坡顶（山墙朝街 / 檐口朝街各半）。不设烟囱，只在门上挂店招。
    "greenhouse": dict(
        name="greenhouse",
        level="R3",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="greenhouse", bays=5, bay_cells=OneOf(7, 8), storeys=(1, 2),
                 roof=("gable", "eave"),
                 ground={5: ["win", "win", "door", "win", "win"]}),
        ],
        parts=[dict(part="sign", on="main", at="door")],
    ),
    # ── 阶梯山墙（PB-12b；19 §五「红砖 + 白隅石 + 阶梯山墙」）：主导块 roof="stepped"——前山墙砌成
    # 一列自下而上收窄的砖阶、每级压白石（材质行 quoins = white_stone），屋面按变体号轮转
    # 筒瓦 / 陶瓦 / 石板瓦。阶梯山墙是砖族的工艺签名，只给 brick 主导块；附属块仍是木造。
    # 族内多样性（PB-12g）：阶数 3~6、顶阶收分、抬升（瓦带）、阶高渐变、白隅石节奏、压顶厚、
    # 窗组 1~3、入口居中 / 偏置——同一配方 40 / 32 个变体号里凑出 12 张以上不靠宽度 / 层数区分。
    # 阶梯民居（R2·S2）：两三层、三五开间；四成变体带一间木造单层侧翼；四成变体带门廊
    "brick_house_stepped": dict(
        name="brick_house_stepped",
        level="R2",
        size="S2",
        opening="door_win",
        variants=40,
        blocks=[
            dict(material="brick", bays=OneOf(3, 5), storeys=(2, 3), roof="stepped",
                 roof_mat=Rotate("pantile", "clay_tile", "slate"),
                 win_group=OneOf(1, 2, 3),
                 entrance=OneOf("center", "left", "right"),
                 step_count=OneOf(3, 4, 5, 6),
                 step_top=OneOf(0.24, 0.34, 0.44, 0.52),
                 step_lift=OneOf(0.40, 0.60, 0.82),
                 step_taper=OneOf(-0.30, 0.0, 0.45),
                 quoin_rhythm=OneOf("every", "alternate", "corner"),
                 cap_t=OneOf(5.0, 8.0, 12.0),
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="right", bays=1,
                 storeys=1, roof="eave", ground={1: ["win"]}, chance=0.4),
        ],
        parts=[dict(part="chimney", on="main"),
               dict(part="porch", on="main", at="door", chance=0.4)],
    ),
    # 阶梯行会堂（R3·S3）：砖造三层、五到七开间，阶梯山墙 + 壁柱 + 屋脊旗；
    # 族内轴同民居（阶数 / 顶阶 / 抬升 / 阶高 / 隅石节奏 / 压顶厚 / 窗组 / 入口），半变体带门廊
    "brick_guildhall_stepped": dict(
        name="brick_guildhall_stepped",
        level="R3",
        size="S3",
        opening="door_win",
        variants=32,
        blocks=[
            dict(material="brick", bays=OneOf(5, 7), storeys=3, roof="stepped",
                 roof_mat=Rotate("clay_tile", "pantile", "slate"),
                 win_group=OneOf(1, 2, 3),
                 entrance=OneOf("center", "left", "right"),
                 step_count=OneOf(3, 4, 5, 6),
                 step_top=OneOf(0.24, 0.34, 0.44, 0.52),
                 step_lift=OneOf(0.40, 0.60, 0.82),
                 step_taper=OneOf(-0.30, 0.0, 0.45),
                 quoin_rhythm=OneOf("every", "alternate", "corner"),
                 cap_t=OneOf(5.0, 8.0, 12.0),
                 ground={5: ["win", "win", "door", "win", "win"],
                         7: ["win", "win", "win", "door", "win", "win", "win"]}),
        ],
        parts=[dict(part="pilasters", on="main"),
               dict(part="flag", on="main"),
               dict(part="porch", on="main", at="door", chance=0.5)],
    ),
}
