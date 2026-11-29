#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""组合卡择优器（PB-7「先选后烘」）：从每个配方的合法变体里挑面宽铺开的 n 张入库。

pick(recipe, n=4) -> [变体号]：
  - 变体号 0~19 逐个 compose.compose(recipe, v)（纯 Python，不进 Blender），抛
    CompositionError 的跳过；
  - 合法变体按面宽（frontage，格）从窄到宽排序，同面宽并列取变体号小的；
  - 取最窄、最宽，中间按下标等距补到 n 个；合法变体不足 n 个时全留。

纯 Python（只依赖 tools/blender_buildings 的 compose / recipes，不 import bpy）。
blender_proto.py 的 SPREAD 模式也调本模块，烘焙只烘选中的变体——全矩阵三百张约
五小时且八成被丢掉，先选后烘只要约六十张。

命令行直接跑打印「配方 → 变体号（面宽）」全表：

    python tools/dev/pick_composed_cards.py
"""
import os
import sys

_HERE = os.path.dirname(os.path.abspath(__file__))
_BLENDER_BUILDINGS = os.path.join(os.path.dirname(_HERE), "blender_buildings")
if _BLENDER_BUILDINGS not in sys.path:
    sys.path.insert(0, _BLENDER_BUILDINGS)

import compose as C  # noqa: E402  块组合器（纯 Python）
import recipes as RC  # noqa: E402  配方表（纯数据）

#: 变体号扫描区间（配方随机种子的取值域是 0~19，同 PB-4 起各批的口径）
VARIANT_LO, VARIANT_HI = 0, 19


def legal_variants(recipe, lo=VARIANT_LO, hi=VARIANT_HI):
    """配方的合法变体表：[(变体号, 面宽格)]，按（面宽, 变体号）升序——同面宽取变体号小的。"""
    out = []
    for v in range(lo, hi + 1):
        try:
            comp = C.compose(recipe, v)
        except C.CompositionError:
            continue                      # 不合法的变体（违反某条合法性）不入选
        out.append((v, comp["frontage"]))
    out.sort(key=lambda t: (t[1], t[0]))
    return out


def pick(recipe, n=4):
    """择优：最窄、最宽，中间等距补到 n 个（合法变体不足 n 个全留）。返回变体号列表。

    「等距」按排序后的下标取：i*(k-1)//(n-1) 的四舍五入位（k = 合法变体数），
    两端必是最窄 / 最宽，中间铺开覆盖整个面宽域——城市线摆街时同一配方才有
    「窄巷小店到宽面大楼」的梯度而不雷同。
    """
    legal = legal_variants(recipe)
    if not legal:
        return []
    if len(legal) <= n:
        return [v for v, _ in legal]
    k = len(legal)
    idx = [int(round(i * (k - 1) / float(n - 1))) for i in range(n)]
    seen, picked = set(), []
    for i in idx:                         # k >= n 时下标不会重复，去重只防退化
        if i not in seen:
            seen.add(i)
            picked.append(legal[i][0])
    return picked


def main():
    print("[pick] 配方 -> 选中变体号（面宽格）；合法变体数 / 20")
    total = 0
    for key, recipe in RC.RECIPES.items():
        legal = legal_variants(recipe)
        vs = pick(recipe)
        widths = dict(legal)
        total += len(vs)
        detail = ", ".join("v%d(%d格)" % (v, widths[v]) for v in vs)
        print("[pick] %-10s %s   [合法 %d/20]" % (key, detail, len(legal)))
    print("[pick] 共 %d 个配方，选中 %d 张（每配方 ≤ 4，烘焙 SPREAD=4 只烘这些）"
          % (len(RC.RECIPES), total))
    return 0


if __name__ == "__main__":
    sys.exit(main())
