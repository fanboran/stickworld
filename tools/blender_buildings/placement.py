# -*- coding: utf-8 -*-
"""placement.py —— 摆放表项 → 实做坐标 `(dx, dy, dz)`（纯函数，不 import bpy，可系统 Python 单测）。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §三（Blender 侧施工第 4 步）。
组合器（`compose.py`）只给摆放表，Blender 侧照表施工、不自己算位置；本文件是这条「照表」的
唯一换算处：摆放表的格坐标与关系 → 块几何要平移的像素量。

坐标口径（相机在 -Y，临街面朝 -Y；块内坐标见 `block.py`：前墙外皮 -D/2、后墙外皮 +D/2）
    dx  X 平移：块体中心 = (x0 + w/2) × CELL；x0 / w 是摆放表的格坐标（已含组合器整体平移）。
    dy  Y 平移，按关系分四种：
        abut            沿街贴排，**前脸与宿主前脸齐平**：dy = 宿主前脸 + 本块 D/2；
        front           凸在宿主临街面之前，**背面贴宿主前脸**：dy = 宿主前脸 − 本块 D/2；
        attach          落宿主背后一排，**前脸贴宿主后脸**：dy = 宿主后脸 + 本块 D/2；
        crown / recess  叠宿主顶面，row 随宿主——宿主在临街排时前脸照齐平规则走（同上 abut）。
        主导块（host 为 None）dy = 0：它自己就是临街面齐平的基准。
    dz  Z 平移：crown / recess 抬到宿主墙顶（宿主底面 dz + 宿主各层高之和，`spec["eave_h"]`）；
        其余关系落地 dz = 0。宿主可以是另一个 crown（叠塔），所以逐级累加。
    进深 D 取 `depth_of`：普通块按 `tiers.tier_for(摆放表 w, 开间数)`（与 `composed.py` 实做时
    同一档）；role="porch" 的柱廊用 `porch.D_PORCH`（柱廊另做浅进深，见 `porch.py`）——块宽也
    一律取摆放表的 `w`（`front` 块的宽是宿主一个开间宽，配方块自己的 width 不参与）。
"""

import tiers
from ground_rules import CELL_PX as CELL

#: 柱廊门厅（role="porch"）的进深（px）：80 ≈ 2.5 米，一跨柱廊不做到整间房的 6 米深。
#: 与 `porch.py` 共用——那边照这个深度出踏步台 / 柱列 / 单坡屋面。
D_PORCH = 80.0


def front_face(row):
    """块的前墙外皮 y（组合坐标）；row = `built` 行（块内 -D/2 + 该块的 dy）。"""
    return row["dy"] - row["spec"]["D"] / 2.0


def back_face(row):
    """块的后墙外皮 y（组合坐标）；row = `built` 行（块内 +D/2 + 该块的 dy）。"""
    return row["dy"] + row["spec"]["D"] / 2.0


def depth_of(item):
    """摆放表项的实做进深（px）：柱廊用 `D_PORCH`，其余按摆放表的 w / 开间数查宽度档。"""
    blk = item["block"]
    if blk.get("role") == "porch":
        return D_PORCH
    return float(tiers.tier_for(item["w"], blk["bays"])["D"])


def _by_index(built):
    """`built` 允许是「逐块实做事实」的列表（`spec["built"]`）或 index→事实的 dict。"""
    if isinstance(built, dict):
        return built
    return dict((row["index"], row) for row in built)


def zero_seam_pairs(rows):
    """同排同层、x 方向零缝相接的相邻块对（"贴建侧"的判据，纯函数）。

    先按 `(row, z_base)` 分组、组内按 x0 排序，再取组内相邻两项——不能直接对摆放表的输出序
    取相邻两项：`crown` 块随宿主落在 row 0、x0 在宿主内部，会插在宿主与右侧 abut 翼楼之间，
    把真正的共墙对隔开（主楼右侧与翼楼左侧就收不到 `closed`，隅石 / 腰线 / 屋面檐口在缝上
    各画一份、叠成一条白带）。不同 row / z_base 的块纵使 x 相接也不是共墙。"""
    groups = {}
    for r in rows:
        groups.setdefault((r.get("row", 0), r.get("z_base", 0)), []).append(r)
    pairs = []
    for key in sorted(groups):
        group = sorted(groups[key], key=lambda r: r["x0"])
        for a, b in zip(group, group[1:]):
            if a["x0"] + a["w"] == b["x0"]:
                pairs.append((a, b))
    return pairs


def construction_order(rows):
    """施工次序：宿主先于依赖块，同层按摆放表原序（主导块天然最先）。

    摆放表的输出序是「临街排从左到右」——主导块左边的 abut 翼楼排在主导块**之前**，而它的
    宿主就是主导块；照表序直接建会先碰到「宿主还没落位」。这里只做一次宿主依赖的拓扑排：
    反复扫描，宿主已落位（或没有宿主）的块依次取出，取不出新块即报错（宿主成环 / 缺失）。
    """
    order, done, pending = [], set(), list(rows)
    while pending:
        progressed = False
        for r in list(pending):
            host = r.get("host")
            if host is not None and host not in done:
                continue
            order.append(r)
            done.add(r["block"]["index"])
            pending.remove(r)
            progressed = True
        if not progressed:
            raise ValueError("摆放表的宿主依赖有环或缺失：块 %s 的宿主都还没落位"
                             % [r["block"]["index"] for r in pending])
    return order


def placement_of(item, built):
    """摆放表一项 → 该块的平移量 `(dx, dy, dz)`（px）；`built` 需含它所有宿主（已落位的块）。

    不合法（宿主没落位 / 未知 rel）直接抛 ValueError——不静默落到原点，免得一栋楼整块跑偏。
    """
    rows = _by_index(built)
    D = depth_of(item)
    dx = (item["x0"] + item["w"] / 2.0) * CELL
    host_index = item.get("host")
    if host_index is None:
        return dx, 0.0, 0.0
    if host_index not in rows:
        raise ValueError("placement_of：块 index=%s 的宿主 index=%s 还没有落位"
                         % (item["block"]["index"], host_index))
    host = rows[host_index]
    rel = item.get("rel")
    if rel == "attach":
        dy = back_face(host) + D / 2.0
    elif rel == "front":
        dy = front_face(host) - D / 2.0
    elif rel in ("abut", "crown", "recess"):
        dy = front_face(host) + D / 2.0
    else:
        raise ValueError("placement_of：块 index=%s 的 rel=%r 不在五种关系里"
                         % (item["block"]["index"], rel))
    dz = 0.0
    if rel in ("crown", "recess"):
        dz = float(host.get("dz", 0.0)) + float(host["spec"]["eave_h"])
    return dx, dy, dz
