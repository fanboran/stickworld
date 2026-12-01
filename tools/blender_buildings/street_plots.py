# -*- coding: utf-8 -*-
"""street_plots.py —— 街道地块序列生成（M0 种子，纯 Python 可单测）。

一条街 = plot 序列：每块地有前宽（开间数）、进深（按功能族范围）、退线、侧院、门口路缘开口；
同位置的相邻地块可随机共享进深；门口支路最浅 0.3 米。输出是 GridSpec 列表（gridspec.build），
供后续合成/运行时消费。

跑法：``python tools/blender_buildings/street_plots.py 10 7`` → 打印 10 块地的摘要。
"""

from __future__ import annotations

import json
import random
import sys

import gridspec as G

SETBACKS = (0.0, 0.0, 0.0, 0.6, 1.2, 2.4)     # 退线（格）
SIDE_GAPS = (0.0, 0.0, 0.5, 1.0)             # 侧院（格）
PATHS = (0.3, 0.6, 1.0)                       # 门口支路（米）


def plan(count: int = 10, seed: int = 0, functions=None, crafts=None,
         data: dict | None = None) -> list[dict]:
    """生成一条街的地块序列；确定性 seed。相邻地块 35% 概率共享进深。"""
    data = data or G.load()
    fns = list(functions or data["functions"].keys())
    cfs = list(crafts or data["crafts"].keys())
    rng = random.Random(seed)
    plots: list[dict] = []
    share_depth: float | None = None
    for i in range(count):
        fn = fns[i % len(fns)]
        craft = cfs[rng.randrange(len(cfs))]
        fdef = data["functions"][fn]
        lo, hi = fdef["depth_m"]
        depth = share_depth if (share_depth is not None and rng.random() < 0.35) \
            else rng.uniform(lo, hi)
        spec = G.build(fn, craft, bays=rng.choice((2, 3, 4)),
                       floors=rng.randint(1, 3), depth_m=depth, data=data)
        spec["plot"] = {
            "index": i,
            "setback_cells": rng.choice(SETBACKS),
            "side_gap_cells": rng.choice(SIDE_GAPS),
            "curb_cut": rng.random() < 0.7,
            "path_m": rng.choice(PATHS),
        }
        plots.append(spec)
        share_depth = spec["depth_m"] if rng.random() < 0.5 else None
    return plots


def main(argv) -> int:
    count = int(argv[1]) if len(argv) > 1 else 10
    seed = int(argv[2]) if len(argv) > 2 else 0
    for p in plan(count, seed):
        q = p["plot"]
        print("%2d %-12s %-6s bays=%d floors=%d depth=%.1fm setback=%.1fgap side=%.1f path=%.1fm curb=%s  %s"
              % (q["index"], p["function"], p["craft"], p["bays"], p["floors"], p["depth_m"],
                 q["setback_cells"], q["side_gap_cells"], q["path_m"], q["curb_cut"],
                 p["signature"]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
