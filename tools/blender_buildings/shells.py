# -*- coding: utf-8 -*-
"""shells.py —— 材质族壳体装配器（正交模型：壳体 = 材质 × 宽度 × 层数 × 开口）。

只新增，不改 `buildings.py` 的既有装配器/参数表。壳体卡是外观层的唯一新口径：
功能 def（house/smithy/warehouse…）不再各自画外观，而是由 L2 数据层映射到
"某材质 × 某宽度 × 某层数 × 某开口"的壳体卡（见
`docs/技术/架构/建筑管线/建筑外观与建材正交设计.md` §一/§五）。

本文件是单块壳体的入口与数据表：材质表 `SHELL_MATERIALS`（唯一真相源）、宽度档
`SHELL_TIERS`、烘焙矩阵、卡名规则。几何不在这里——`assemble_shell` 把入参拼成「块 spec」
交给 `block.build_block`（块生成器，首层逐开间开口；单块壳体卡 = 只有一个块的组合，
组合器后续在 `build_block` 之上接多块摆放），自己只做校验与卡规格。

四族材质的外观识别（同宽并排必须一眼可辨）：
* thatch 茅草：无石勒脚、做旧抹灰编壁 + 木柱木骨、低平茅草顶；只允许 1 层。
* wood 木板：深色石勒脚 + 底层横向木板；上层抹灰填充的露明木骨、前挑（jetty）、木瓦顶。
* stone 石：厚墙（wt 28）+ 白石隅石/腰线、窄窗、石板顶；层数 2~4。
* brick 砖：红砖墙 + 白石腰线/隅石、陶瓦顶；层数 2~5。

开口变体（模块需求驱动，见设计 §四）：
* door_win   门 + 窗（住所/行政/科研/酒馆/宗教）
* door_forge 门 + 炉口 + 烟囱（锻造）
* open_stall 敞口店面 + 柜台（市集）
* gate       宽大门（仓储/军事）

跑法（只装配打印规格，不渲染）::

    blender -b --factory-startup -P tools/blender_buildings/shells.py

烘卡入口在 `stick-world/tests/dev/proto_25d/blender_proto.py`（BAKE_SHELLS=1）。
"""

import buildings as B
import block

DOOR_H = B.DOOR_H

#: 墙体/屋顶/木骨按材质族取值。`storeys` 是逐层净高（从地面层起），层数变体取前 n 段。
#: `build_materials` 是建造消耗（设计 §二 的提案基准，静态按材质；L2/经济侧按层数校准）。
SHELL_MATERIALS = {
    "thatch": dict(
        max_floors=1, min_floors=1,
        walls="plaster_old", roof="thatch", frame="timber",
        win_frame="timber", win_layout="single",
        footing=None, footing_h=0.0, wt=16.0,
        storeys=(205.0,), rise=96.0,
        win_ground="cottage_square", win_upper="cottage_square",
        win_scale=1.0, upper_win_scale=1.0,
        quoins=None, belt=None, jetty=0.0,
        # 墙 = 做旧抹灰的编壁（木骨间填灰泥）：与草顶拉开明度，整栋不再读成一只草筐
        walls_upper="plaster_old",
        roof_thickness=18.0, roof_cap=(34.0, 14.0), roof_board=10.0,
        build_materials={"timber": 8, "thatch": 6},
        desc="木柱+编笆 / 茅草顶",
    ),
    "wood": dict(
        max_floors=3, min_floors=1,
        walls="plank_wall", roof="shingle", frame="timber",
        win_frame="timber", win_layout="single",
        footing="stone_dark", footing_h=16.0, wt=20.0,
        storeys=(205.0, 200.0, 200.0), rise=112.0,
        win_ground="town_cross", win_upper="town_cross",
        win_scale=1.0, upper_win_scale=1.0,
        quoins=None, belt="timber", jetty=8.0,
        # 上层 = 抹灰填充的露明木骨（挑台）：底层横木板留住「木纹」，上层靠明暗骨架出木构味
        walls_upper="plaster",
        roof_thickness=14.0, roof_cap=(30.0, 14.0), roof_board=9.0,
        build_materials={"plank": 8, "stone": 2, "nail": 1},
        desc="木板墙+石勒脚 / 木瓦顶",
    ),
    "stone": dict(
        max_floors=4, min_floors=2,
        walls="stone", roof="slate", frame=None,
        # 窗框用细白石：与灰石墙同料的框在成图里和墙分不开，读不出窗洞的边
        win_frame="white_stone", win_layout="stone",
        footing="stone_dark", footing_h=22.0, wt=28.0,
        storeys=(215.0, 205.0, 205.0, 205.0), rise=110.0,
        win_ground="stone_arch", win_upper="stone_arch",
        win_scale=0.95, upper_win_scale=0.9,
        quoins="white_stone", belt="white_stone", jetty=0.0,
        roof_thickness=14.0, roof_cap=(28.0, 12.0), roof_board=8.0,
        build_materials={"stone": 10, "lime": 2},
        desc="石墙+灰浆 / 石板顶",
    ),
    "brick": dict(
        max_floors=5, min_floors=2,
        walls="brick", roof="tile", frame=None,
        win_frame="timber", win_layout="single",
        footing="stone_dark", footing_h=20.0, wt=24.0,
        storeys=(220.0, 205.0, 205.0, 205.0, 205.0), rise=118.0,
        win_ground="brick_arch", win_upper="brick_arch",
        win_scale=1.0, upper_win_scale=0.95,
        quoins="white_stone", belt="white_stone", jetty=0.0,
        roof_thickness=15.0, roof_cap=(30.0, 15.0), roof_board=9.0,
        build_materials={"brick": 10, "tile": 4, "lime": 2},
        desc="红砖墙+白石腰线 / 陶瓦顶",
    ),
}

#: 壳体宽度档：D = 进深、door_w = 门宽、bays = 开间数（与 buildings.py 的尺度口径一致）。
SHELL_TIERS = {
    12: dict(D=192.0, door_w=52.0, bays=2),   # 5.0 米：2 开间 × 6 格
    16: dict(D=208.0, door_w=52.0, bays=2),   # 6.7 米：2 开间 × 8 格
    18: dict(D=224.0, door_w=56.0, bays=3),   # 7.6 米：3 开间 × 6 格
    20: dict(D=224.0, door_w=56.0, bays=3),   # 8.4 米：3 开间
    24: dict(D=240.0, door_w=56.0, bays=3),   # 10.1 米：3 开间 × 8 格
}

OPENINGS = ("door_win", "door_forge", "open_stall", "gate")
DEFAULT_OPENING = "door_win"


def shell_name(material, floors, width_cells, opening=DEFAULT_OPENING):
    """壳体卡名：`shell_<material>_f<floors>_w<width>[_<opening>]`。"""
    base = "shell_%s_f%d_w%d" % (material, int(floors), int(width_cells))
    return base if opening == DEFAULT_OPENING else base + "_" + opening


def _ground_for_opening(opening, bays):
    """整面开口 → 首层逐开间开口列表（与旧几何逐一对应；对照表见 `block.py` 头注）。

    * door_win   门固定 0 号开间，其余开间各一窗；
    * door_forge 门 + 窗，炉口占最后一开间（该间不布窗）；
    * gate       大门落在正中那一间，其余实墙。偶数开间（w12 / w16 是 2 开间）没有正中
                 那间——大门是居中的整面宽门，拼出来会被 `block.build_block` 拒；
    * open_stall 整面敞口。
    """
    if opening == "door_win":
        return ["door"] + ["win"] * (bays - 1)
    if opening == "door_forge":
        return ["door"] + ["win"] * (bays - 2) + ["forge"]
    if opening == "gate":
        ground = ["blank"] * bays
        ground[bays // 2] = "gate"
        return ground
    return ["stall"] * bays


def assemble_shell(material="thatch", width_cells=8, floors=1,
                   opening=DEFAULT_OPENING):
    """壳体装配器：材质 × 宽度 × 层数 × 开口 → (object, spec)。

    `floors` 取 `SHELL_MATERIALS[material]["storeys"]` 前 n 段；层数上限由材质决定
    （thatch 1 / wood 3 / stone 4 / brick 5，stone/brick 至少 2 层）。开口只改地面层
    前墙，上层统一按材质窗型逐层布窗。

    几何全在 `block.build_block`：这里校验入参 → 拼块 spec（整面开口改写成首层逐开间
    列表；石砌上层隔间开窗走 `alternate`）→ 调块生成器 → 按块的实做事实出卡规格。
    """
    if material not in SHELL_MATERIALS:
        raise ValueError("未知壳体材质: %s" % material)
    if int(width_cells) not in SHELL_TIERS:
        raise ValueError("未知壳体宽度档: %s" % width_cells)
    if opening not in OPENINGS:
        raise ValueError("未知开口变体: %s" % opening)
    m = SHELL_MATERIALS[material]
    t = SHELL_TIERS[int(width_cells)]
    floors = int(floors)
    if floors < m["min_floors"] or floors > m["max_floors"]:
        raise ValueError("材质 %s 层数范围 %d~%d，收到 %d"
                         % (material, m["min_floors"], m["max_floors"], floors))

    bspec = {
        "name": shell_name(material, floors, width_cells, opening),
        "material": material,
        "width_cells": int(width_cells),
        "bays": t["bays"],
        "storeys": floors,
        "ground": _ground_for_opening(opening, t["bays"]),
        # 石砌上层隔一间开窗（窗位疏、与木/砖不同），其余材质每开间一窗
        "upper": "alternate" if m["win_layout"] == "stone" else "per_bay",
        "roof": "gable",
        "role": "main",
    }
    ob, blk = block.build_block(bspec, m, t)

    # ---- 规格（烘卡元数据 + 调试）：数值取块的实做事实，不在这里另算一遍
    D, plinth_h, storeys = blk["D"], blk["plinth_h"], blk["storey_h"]
    eave, over, door_w = blk["eave_h"], blk["overhang"], blk["door_w"]
    jt, bays, ch_x = m["jetty"], t["bays"], blk["chimney_x"]
    zs, y_face = blk["floor_z"], blk["y_face"]
    spec = B._mk("shell_%s" % material, int(width_cells), {
        "shell": True,
        "card": shell_name(material, floors, width_cells, opening),
        "material": material,
        "floors": floors,
        "width": int(width_cells),
        "openings": opening,
        "build_materials": dict(m["build_materials"]),
        "max_floors": m["max_floors"],
        "depth": D + jt * (floors - 1),
        "plinth_h": plinth_h,
        "wall_h": sum(storeys),
        "eave_h": eave,
        "rise": m["rise"],
        "total_h": eave + m["rise"],
        "storey_h": storeys,
        "overhang": over,
        "roof_t": m["roof_thickness"],
        "door": (door_w, DOOR_H) if opening != "open_stall" else None,
        "bays": bays,
        "window": (B.win_rect(m["win_ground"])["ow"],
                   B.WINDOW_SPEC[m["win_ground"]]["h"]),
        "chimney_x": ch_x,
        "material_desc": m["desc"],
        # §八 竖向拼接预留：标准层段重复 + 端头收口一次。base = 地面段（含勒脚/开口），
        # storey = 标准上层段（同高、同外挑，可重复），top = 檐口/屋面收口（不含整层）。
        # n 层 = base + (n-1)×storey + top；卡本身仍是整图，运行时按 split_units 裁段。
        "joint": {
            "base_h": plinth_h + storeys[0],
            "storey_h": (storeys[1] if len(storeys) > 1
                         else (m["storeys"][1] if len(m["storeys"]) > 1 else 0.0)),
            "roof_rise": m["rise"],
            "roof_t": m["roof_thickness"],
            "roof_h": m["rise"] + m["roof_thickness"],
            "floor_units": [round(z, 1) for z in zs[1:]],
            "split_units": [round(z, 1) for z in zs[1:]],
            # 分界处前墙外皮 y：中间层取上层腰线前脸（-4），檐口取顶层墙外皮。
            # 运行时按 cam_axes 投影算裁段像素行（wood 常数外挑也让上层段投影同高）。
            "split_y": ([round(y_face[k + 1] - 4.0, 1) for k in range(floors - 1)]
                        + [round(y_face[floors - 1], 1)]),
            "uniform_storey": all(
                abs(h - (storeys[1] if len(storeys) > 1 else h)) < 1e-6
                for h in storeys[1:]),
            "segments": ["base"] + ["storey"] * (floors - 1) + ["top"],
            "segment_source": (shell_name(material, min(3, m["max_floors"]),
                                          width_cells, DEFAULT_OPENING)
                               if m["max_floors"] > 1 else None),
        },
    })
    return ob, spec


# ------------------------------------------------------------------ 烘焙矩阵

#: L1 推荐矩阵（内容驱动，覆盖设计 §五 的功能映射；其余组合用 assemble_shell 现生成）。
#: 默认门+窗卡覆盖材质 × 代表性宽度 × 层数；开口变体只补 L2 映射真正用到的组合。
SHELL_STREET = []
for _mat, _widths in (("thatch", (12, 16, 18, 20, 24)), ("wood", (12, 16, 18, 20, 24)),
                      ("stone", (12, 16, 18, 20, 24)), ("brick", (12, 16, 18, 20, 24))):
    _m = SHELL_MATERIALS[_mat]
    for _fc in range(_m["min_floors"], _m["max_floors"] + 1):
        for _wc in _widths:
            SHELL_STREET.append((_mat, _wc, _fc, DEFAULT_OPENING))
# 开口变体：锻造 Lv1→Lv4 链 + 市集 + 仓储/军事大门（块宽 18 / 24 格，组合后落 S3）
SHELL_STREET += [
    ("thatch", 18, 1, "door_forge"),   # smithy Lv1
    ("wood", 18, 2, "door_forge"),     # smithy Lv2
    ("stone", 24, 2, "door_forge"),    # smithy Lv3
    ("brick", 24, 3, "door_forge"),    # smithy Lv4
    ("thatch", 18, 1, "open_stall"),   # market
    ("wood", 18, 2, "gate"),           # warehouse
    ("stone", 24, 2, "gate"),          # stone warehouse / barracks
    ("brick", 24, 3, "gate"),          # 砖族大门
]

#: 方案评审用样板（w8 逐层并排 + 四种开口各一；不全量烘）。
SHELL_SAMPLES = [
    ("thatch", 18, 1, "door_win"),
    ("wood", 18, 1, "door_win"), ("wood", 18, 2, "door_win"),
    ("wood", 18, 3, "door_win"),
    ("stone", 18, 2, "door_win"), ("stone", 18, 3, "door_win"),
    ("stone", 18, 4, "door_win"),
    ("brick", 18, 2, "door_win"), ("brick", 18, 3, "door_win"),
    ("brick", 18, 4, "door_win"), ("brick", 18, 5, "door_win"),
    ("thatch", 18, 1, "open_stall"),
    ("wood", 18, 2, "door_forge"),
    ("stone", 24, 2, "gate"),
]


# ------------------------------------------------------------------ 自检

def shell_matrix():
    """壳体卡矩阵：材质 × 允许层数 × 宽度 × 开口（用于打印/对账，不烘）。"""
    out = []
    for mat, m in SHELL_MATERIALS.items():
        for fc in range(m["min_floors"], m["max_floors"] + 1):
            for wc in SHELL_TIERS:
                for op in OPENINGS:
                    # 敞口只在单层市场成立；仓储/军事大门不做 4 层以上
                    if op == "open_stall" and fc > 1:
                        continue
                    if op == "gate" and fc > 3:
                        continue
                    # 大门要落在正中那一间：偶数开间（w12 / w16）没有正中开间，拼不出
                    # 逐开间列表（见 `_ground_for_opening`）
                    if op == "gate" and SHELL_TIERS[wc]["bays"] % 2 == 0:
                        continue
                    out.append(shell_name(mat, fc, wc, op))
    return out


def _print_shells():
    for name in shell_matrix():
        parts = name.split("_")
        material = parts[1]
        fc = int(parts[2][1:])
        wc = int(parts[3][1:])
        op = "_".join(parts[4:]) if len(parts) > 4 else DEFAULT_OPENING
        ob, spec = assemble_shell(material, wc, fc, op)
        mm = B.measure(ob)
        print("%-42s w=%4.0f h=%4.0f d=%4.0f storeys=%s"
              % (name, mm["x"][1] - mm["x"][0], mm["z"][1] - mm["z"][0],
                 mm["y"][1] - mm["y"][0], spec["storey_h"]))


if __name__ == "__main__":
    _print_shells()
