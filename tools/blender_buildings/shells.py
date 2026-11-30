# -*- coding: utf-8 -*-
"""shells.py —— 材质族壳体装配器（正交模型：壳体 = 材质 × 宽度 × 层数 × 开口）。

只新增，不改 `buildings.py` 的既有装配器/参数表。壳体卡是外观层的唯一新口径：
功能 def（house/smithy/warehouse…）不再各自画外观，而是由 L2 数据层映射到
"某材质 × 某宽度 × 某层数 × 某开口"的壳体卡（见
`docs/技术/架构/建筑管线/建筑外观与建材正交设计.md` §一/§五）。

本文件是单块壳体的入口：烘焙矩阵、卡名规则。两张数据表都在纯数据模块里（可在 Blender 之外
单测）：材质表 `SHELL_MATERIALS` 在 `shell_materials.py`（四族材质的外观识别写在那里），宽度档
`SHELL_TIERS` 在 `tiers.py`；这里把前者转出，`shells.SHELL_MATERIALS` 的用法不变。
几何不在这里——`assemble_shell` 把入参拼成「块 spec」交给 `block.build_block`（块生成器，
首层逐开间开口；单块壳体卡 = 只有一个块的组合），自己只做校验与卡规格（`shell_spec`）。
多块的组合卡（配方 × 变体）在 `composed.py`，烘卡入口 `blender_proto.py` 的 `BAKE_COMPOSED=1`。

开口变体（模块需求驱动，见设计 §四）：
* door_win   门 + 窗（住所/行政/科研/酒馆/宗教）
* door_forge 门 + 炉口 + 烟囱（锻造）
* open_stall 敞口店面 + 柜台（市集）
* gate       宽大门（仓储/军事）

跑法（只装配打印规格，不渲染；本文件 `import buildings`，要先把本目录加进 sys.path）::

    blender -b --factory-startup --python-expr "import sys; sys.path.insert(0, 'tools/blender_buildings'); import shells; shells._print_shells()"

烘卡入口在 `stick-world/tests/dev/proto_25d/blender_proto.py`（BAKE_SHELLS=1）。
"""

import buildings as B
import block
import layer_materials
# 宽度档表 SHELL_TIERS 与任意块宽的档位行 tier_for 在 tiers.py（纯数据）
from tiers import SHELL_TIERS
# 材质表在 shell_materials.py（纯数据）：组合器的合法性校验也要读它，所以不能和要 Blender 的几何
# 锁在一个文件里；这里转出，`shells.SHELL_MATERIALS` 的用法不变。
from shell_materials import SHELL_MATERIALS

DOOR_H = B.DOOR_H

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
    * gate       大门落在正中那一间，其余实墙（单块壳体卡是三开间的档取正中；两开间的
                 w12 / w16 落到偏右那一间）。首层摆法规则允许大门落任意开间（`ground_rules`），
                 偏置大门由组合配方用；
    * open_stall 整面敞口（首层摆法规则里整面与混排都合规，壳体卡这一档取整面）。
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
                   opening=DEFAULT_OPENING, plaster=None, peeled=False):
    """壳体装配器：材质 × 宽度 × 层数 × 开口 → (object, spec)。

    `floors` 取 `SHELL_MATERIALS[material]["storeys"]` 前 n 段；层数上限由材质决定
    （thatch 1 / wood 3 / stone 4 / brick 5，stone/brick 至少 2 层）。开口只改地面层
    前墙，上层统一按材质窗型逐层布窗。

    `plaster`（可选）= 上层灰泥的色名（`plaster_colors.PLASTER_NAMES`）：只对上层是灰泥填充的
    材质族（wood）有效，换的是灰泥墙的材质名，几何不动；不写 = 缺省色 cream = 现行 `plaster`，
    块 spec 与卡规格与加这个参数之前逐一相同。卡名不带色：带色的单块壳体卡不在烘卡矩阵里
    （`SHELL_STREET` / `SHELL_SAMPLES` 全走缺省），要入库得另定命名——组合卡不受影响
    （同一个变体号恒定取同一种色，卡名本就按变体号区分）。

    几何全在 `block.build_block`：这里校验入参 → 拼块 spec（整面开口改写成首层逐开间
    列表；石砌上层隔间开窗走 `alternate`）→ 调块生成器 → 按块的实做事实出卡规格
    （`shell_spec`）。多块的组合卡走 `composed.build_composition`。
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
        # 檐口朝街：屋脊沿街、临街看到整面前坡（词表 `recipes.ROOF_NAMES` 的 eave）
        "roof": "eave",
        "role": "main",
    }
    if plaster is not None:
        # 灰泥色：写了才进块 spec（缺省时块 spec 与加这个参数之前逐键相同）
        bspec["plaster"] = plaster
    if peeled:
        bspec["peeled"] = True
    ob, blk = block.build_block(bspec, m, t)
    return ob, shell_spec(material, width_cells, opening, blk)


def shell_spec(material, width_cells, opening, blk, card=None, segment=True):
    """壳体卡规格（烘卡元数据 + 调试）：数值取块的实做事实 `blk`（`block.build_block` 的第二个
    返回值），不另算一遍。单块壳体卡与组合卡（`composed.build_composition` 取主导块的事实、
    宽度取总面宽）共用这一份。

    `material` 是材质段：单料块就是材质名；混材块是 `<底料>-<顶料>`（如 stone-wood），材质表
    里没有这一行——整块取数（墙厚 / 屋顶 / 外挑 / 建造消耗 / 层数范围）走
    `layer_materials.plan` 的逐层合成。

    `card` 缺省按单块卡名规则；`segment=False` 的卡不参与竖向拼接，`joint.segment_source`
    （标准层段的裁段来源）写 None。"""
    if blk.get("materials"):
        m = layer_materials.plan(blk["materials"], len(blk["materials"]),
                                 SHELL_MATERIALS[blk["materials"][0]],
                                 blk["materials"][0])
    else:
        m = SHELL_MATERIALS[material]
    floors, bays = len(blk["storey_h"]), blk["bays"]
    D, plinth_h, storeys = blk["D"], blk["plinth_h"], blk["storey_h"]
    eave, over, door_w = blk["eave_h"], blk["overhang"], blk["door_w"]
    jt, ch_x = m["jetty"], blk["chimney_x"]
    zs, y_face = blk["floor_z"], blk["y_face"]
    spec = B._mk("shell_%s" % material, int(width_cells), {
        "shell": True,
        "card": card or shell_name(material, floors, width_cells, opening),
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
                               if m["max_floors"] > 1 and segment
                               and not blk.get("materials") else None),
        },
    })
    if blk.get("plaster"):
        # 灰泥色进卡规格（cards.json 的元数据 / 调试读它）；缺省色的块不带这个键
        spec["plaster"] = blk["plaster"]
    if blk.get("peeled"):
        spec["peeled"] = True
    return spec


# ------------------------------------------------------------------ 烘焙矩阵

#: L1 推荐矩阵（内容驱动，覆盖设计 §五 的功能映射；其余组合用 assemble_shell 现生成）。
#: 默认门+窗卡覆盖材质 × 代表性宽度 × 层数；开口变体只补 L2 映射真正用到的组合。
SHELL_STREET = []
for _mat, _widths in (("thatch", (12, 16, 18, 20, 24)), ("wood", (12, 16, 18, 20, 24)),
                      ("stone", (12, 16, 18, 20, 24)), ("brick", (12, 16, 18, 20, 24)),
                      ("rubble", (12, 16, 18, 20, 24))):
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
    ("rubble", 24, 1, "door_forge"),   # 石造锻炉（乱石铁匠铺是单层，同 rubble_smithy 配方）
    ("rubble", 24, 2, "gate"),         # 乱石仓库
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
                    # 矩阵取法：大门只做三开间（w18 / w20 / w24）的居中卡；两开间的
                    # w12 / w16 不做（偏置大门由组合配方用，规则本身允许任意开间）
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
