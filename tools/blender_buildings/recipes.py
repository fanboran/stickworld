# -*- coding: utf-8 -*-
"""建筑配方数据：等级与体量级表、屋顶与部件词表、配方表。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §2.4（配方）、
docs/设计/系统/19-建筑规制与模块化拼接.md §六（等级规则表）。
本文件是纯数据，不含逻辑；RECIPES 现填有十个功能配方（parts 由 compose.anchor_parts
读成部件挂点表）。

等级（`level`）与开间数（`bays`、`ground`）
    每个配方点名一个等级 R0~R5，主导块的开间数必须落进 `LEVEL_BAYS[level]`；R2 起主导块
    面宽必须是奇数开间（19 §六「偶数与奇数」：正门落在中间开间，双开间只用于附属体与
    R0~R1）。所以 `ground` 按开间数分别给摆法——同一个配方在 3 开间与 5 开间下摆法不同
    （奇数开间正门居中、两侧对称布窗），`compose.instantiate` 按本变体取到的 `bays` 查表。
    附属块（wing / annex）可以双开间，不受等级开间数与奇偶约束。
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
#: gable＝山墙朝街（屋脊垂直于街，与 eave 沿街交替）；shed＝单坡（附属块用）
ROOF_NAMES = ("eave", "gable", "shed")

#: 部件词表（装配器设计 §2.3）：配方 parts 里 part 的合法取值。挂法与几何对照见 attach.py
PART_NAMES = ("porch", "awning", "sign", "dormer", "chimney", "shop_window", "arch",
              "pilasters", "lantern", "dome", "clock", "bell", "flag", "lamp")


class OneOf(tuple):
    """候选集：即使只有两个 int 也按「二选一」取（普通 2 元 int 元组是闭区间）。

    开间数要跨过偶数档时用它：R2 起的配方主块写 `bays=OneOf(3, 5)`（3 或 5 开间，
    不含 4——4 开间过不了组合器的奇偶规制）。
    """

    def __new__(cls, *values):
        return super().__new__(cls, values)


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
                 ground={2: ["door", "win"],
                         3: ["win", "door", "win"]}),
            dict(material="thatch", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground={1: ["win"]}, chance=0.4),
        ],
        parts=[dict(part="chimney", on="main")],
    ),
    # 民宅（R2·S2）：木或砖，两三层，三五开间；一半变体带一间单层低侧翼
    "house": dict(
        name="house",
        level="R2",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick"), bays=OneOf(3, 5), storeys=(2, 3),
                 roof=("eave", "gable"),
                 ground={3: ["win", "door", "win"],
                         5: ["win", "win", "door", "win", "win"]}),
            dict(material="wood", role="wing", rel="abut", side="right", bays=1,
                 storeys=1, roof="eave", ground={1: ["win"]}, chance=0.5),
        ],
        parts=[dict(part="chimney", on="main"),
               dict(part="dormer", on="main", count=(1, 2))],
    ),
    # 店面（R2·S2）：木或砖，两三层，三五开间；门紧邻的一间是敞口店面（门在正中，敞口在门左）
    "shop": dict(
        name="shop",
        level="R2",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick"), bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
                 ground={3: ["stall", "door", "win"],
                         5: ["win", "stall", "door", "win", "win"]}),
        ],
        parts=[dict(part="awning", on="main", at="stall"),
               dict(part="sign", on="main", at="door"),
               dict(part="shop_window", on="main", at="stall")],
    ),
    # 酒馆（R2·S3）：砖造两三层；六成变体带木造单层侧翼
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
               dict(part="sign", on="main", at="door"),
               dict(part="dormer", on="main", count=(1, 2)),
               dict(part="chimney", on="wing")],
    ),
    # 面包房（R2·S3）：木或砖，两层；必带一间木造单层烤炉附属
    "bakery": dict(
        name="bakery",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick"), bays=OneOf(3, 5), storeys=2, roof="eave",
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
    # 谷仓 / 马厩（R2·S3）：茅草或木造单层，三五开间；正中一间车马门；一半变体带附属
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
        ],
        parts=[dict(part="porch", on="main", at="gate")],
    ),
    # 客栈（R2·S3）：砖造两三层；必带左侧木造单层双开间翼
    "inn": dict(
        name="inn",
        level="R2",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="brick", bays=OneOf(3, 5), storeys=(2, 3), roof="eave",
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
}
