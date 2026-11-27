# -*- coding: utf-8 -*-
"""建筑配方数据：体量级表与配方表。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §2.4（配方）。
本文件是纯数据，不含逻辑；RECIPES 现填有十个功能配方（parts 字段供部件挂载批次读取）。
"""

#: 体量级 → 总面宽的格数区间（闭区间）：组合出的建筑总面宽必须落进配方的体量级
SIZE_CLASS_CELLS = {"S1": (17, 24), "S2": (19, 31), "S3": (31, 52), "S4": (60, 143), "S5": (143, 360)}

#: 配方表：功能名 → dict(size, opening, blocks=[...], parts=[...])
RECIPES = {
    # 小宅（S1）：茅草单层，两三开间；四成变体带一间单层附属
    "cottage": dict(
        name="cottage",
        size="S1",
        opening="door_win",
        blocks=[
            dict(material="thatch", bays=(2, 3), storeys=1, roof="gable",
                 ground=["door", "win", "win"]),
            dict(material="thatch", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground=["win"], chance=0.4),
        ],
        parts=[dict(part="chimney", on="main")],
    ),
    # 民宅（S2）：木或砖，两三层；一半变体带低侧翼（木造 1~2 层）
    "house": dict(
        name="house",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick"), bays=(2, 3), storeys=(2, 3), roof=("gable", "eave"),
                 ground=["door", "win", "win"]),
            dict(material="wood", role="wing", rel="abut", side="right", bays=(1, 2),
                 storeys=(1, 2), roof="gable", ground=["door", "win"], chance=0.5),
        ],
        parts=[dict(part="chimney", on="main"),
               dict(part="dormer", on="main", count=(1, 2))],
    ),
    # 店面（S2）：木或砖，两三层；首层一间敞口店面 + 门 + 窗
    "shop": dict(
        name="shop",
        size="S2",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick"), bays=(3, 4), storeys=(2, 3), roof="gable",
                 ground=["stall", "door", "win", "win"]),
        ],
        parts=[dict(part="awning", on="main", at="stall"),
               dict(part="sign", on="main"),
               dict(part="shop_window", on="main", at="stall")],
    ),
    # 酒馆（S3）：砖造两三层；六成变体带木造单层侧翼
    "tavern": dict(
        name="tavern",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="brick", bays=(3, 4), storeys=(2, 3), roof="gable",
                 ground=["door", "win", "win", "win"]),
            dict(material="wood", role="wing", rel="abut", side="right", bays=(1, 2),
                 storeys=1, roof="gable", ground=["win", "win"], chance=0.6),
        ],
        parts=[dict(part="porch", on="main", at="door"),
               dict(part="sign", on="main"),
               dict(part="dormer", on="main", count=(1, 2)),
               dict(part="chimney", on="wing")],
    ),
    # 面包房（S3）：木或砖，两层；必带一间木造单层烤炉附属
    "bakery": dict(
        name="bakery",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material=("wood", "brick"), bays=(3, 4), storeys=2, roof="gable",
                 ground=["door", "win", "win", "win"]),
            dict(material="wood", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground=["win"]),
        ],
        parts=[dict(part="chimney", on="annex"),
               dict(part="awning", on="main")],
    ),
    # 铁匠铺（S3）：茅草或木造单层，四五开间；末开间是炉口；一半变体带附属
    "smithy": dict(
        name="smithy",
        size="S3",
        opening="door_forge",
        blocks=[
            dict(material=("thatch", "wood"), bays=(4, 5), storeys=1, roof="gable",
                 ground=["door", "win", "win", "forge"]),
            dict(material="wood", role="annex", rel="abut", bays=1, storeys=1, roof="shed",
                 ground=["win"], chance=0.5),
        ],
        parts=[dict(part="chimney", on="main", at="forge")],
    ),
    # 仓库（S3）：木造一到三层，五六开间；正中一间是车马门
    "warehouse": dict(
        name="warehouse",
        size="S3",
        opening="gate",
        blocks=[
            dict(material="wood", bays=(5, 6), storeys=(1, 3), roof="gable",
                 ground=["win", "win", "gate", "win", "win", "win"]),
        ],
        parts=[dict(part="flag", on="main")],
    ),
    # 谷仓 / 马厩（S3）：茅草或木造单层，四五开间；一半变体带附属
    "barn": dict(
        name="barn",
        size="S3",
        opening="gate",
        blocks=[
            dict(material=("thatch", "wood"), bays=(4, 5), storeys=1, roof="gable",
                 ground=["gate", "win", "win", "win", "win"]),
            dict(material="wood", role="annex", rel="abut", bays=(1, 2), storeys=1,
                 roof="shed", ground=["win", "win"], chance=0.5),
        ],
        parts=[dict(part="porch", on="main", at="gate")],
    ),
    # 客栈（S3）：砖造两三层；必带左侧木造单层双开间翼
    "inn": dict(
        name="inn",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="brick", bays=(3, 4), storeys=(2, 3), roof="gable",
                 ground=["door", "win", "win", "win"]),
            dict(material="wood", role="wing", rel="abut", side="left", bays=2, storeys=1,
                 roof="gable", ground=["win", "win"]),
        ],
        parts=[dict(part="porch", on="main", at="door"),
               dict(part="sign", on="main"),
               dict(part="chimney", on="main")],
    ),
    # 行会堂（S3）：砖造三层，四五开间
    "guildhall": dict(
        name="guildhall",
        size="S3",
        opening="door_win",
        blocks=[
            dict(material="brick", bays=(4, 5), storeys=3, roof="gable",
                 ground=["door", "win", "win", "win", "win"]),
        ],
        parts=[dict(part="pilasters", on="main"),
               dict(part="flag", on="main")],
    ),
}
