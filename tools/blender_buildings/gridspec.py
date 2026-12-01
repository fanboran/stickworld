# -*- coding: utf-8 -*-
"""gridspec.py —— 形制族目录 → GridSpec 编译器（M0 种子，纯 Python 可单测）。

读 `stick-world/config/buildings/archetypes.json`：功能形制族（做什么用）× 工艺形制族（怎么造），
按 fusion 改写出一栋楼的规格（体量/开间/进深/屋顶/屋面/窗形/檐口/附属物/签名）。校验目录本身：
每个功能族在每种工艺下必须有 fusion 改写，否则拒绝加载——防止「功能模板套材质皮肤」。

命令行：``python tools/blender_buildings/gridspec.py mill rubble 3 2`` 打印一份 GridSpec JSON。
"""

from __future__ import annotations

import json
import os
import sys

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                    "..", "..", "stick-world", "config", "buildings", "archetypes.json")


def load(path: str = PATH) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    validate(data)
    return data


def validate(data: dict) -> None:
    """目录完整性：功能族 × 工艺族必须有 fusion；缺一个就报错（不静默换皮）。"""
    funcs, crafts = data.get("functions") or {}, data.get("crafts") or {}
    if not funcs or not crafts:
        raise ValueError("archetypes.json 缺 functions / crafts")
    for fname, fdef in funcs.items():
        for key in ("massing", "entrance", "openings", "attachments", "depth_m", "rhythm"):
            if key not in fdef:
                raise ValueError("功能族 %s 缺 %s" % (fname, key))
        lo, hi = fdef["depth_m"]
        if not (0.0 < lo <= hi):
            raise ValueError("功能族 %s 的 depth_m 非法：%r" % (fname, fdef["depth_m"]))
        for cname, cdef in crafts.items():
            fus = (cdef.get("fusion") or {}).get(fname)
            if fus is None:
                raise ValueError("工艺族 %s 缺功能族 %s 的 fusion 改写" % (cname, fname))


def build(function: str, craft: str, bays: int = 3, floors: int = 2,
          depth_m: float | None = None, data: dict | None = None) -> dict:
    """功能族 × 工艺族 → 一栋楼的 GridSpec（耦合结果，不是叠加）。

    bays/floors 由地块与档位决定；depth_m 缺省取功能族范围中点（调用方可传地块值，支持同位置共享）。
    """
    data = data or load()
    fdef = data["functions"][function]
    cdef = data["crafts"][craft]
    fus = cdef["fusion"][function]
    lo, hi = fdef["depth_m"]
    depth = float(depth_m) if depth_m is not None else (lo + hi) * 0.5
    if not (lo <= depth <= hi):
        depth = min(max(depth, lo), hi)   # 地块给的进深落在类型范围内，超出就钳住
    spec = {
        "function": function,
        "craft": craft,
        "bays": max(1, int(bays)),
        "floors": max(1, int(floors)),
        "depth_m": round(depth, 2),
        "construction": cdef["construction"],
        "massing": fus.get("massing", fdef["massing"][0]),
        "entrance": fus.get("entrance", fdef["entrance"][0]),
        "openings": fus.get("windows", fdef["openings"][0]),
        "roof": fus["roof"],
        "roof_surface": fus.get("roof_surface", cdef["roof_surface"][0]),
        "eaves": fus.get("eaves", cdef["eaves"][0]),
        "corners": fus.get("corners", cdef["corners"][0]),
        "attachments": list(fus.get("attachments", fdef["attachments"])),
        "rhythm": fus.get("rhythm", fdef["rhythm"][0]),
    }
    spec["signature"] = "|".join(str(spec[k]) for k in
                                 ("function", "craft", "massing", "roof", "roof_surface",
                                  "entrance", "rhythm"))
    return spec


def main(argv) -> int:
    if len(argv) < 3:
        print(__doc__)
        return 2
    function, craft = argv[1], argv[2]
    bays = int(argv[3]) if len(argv) > 3 else 3
    floors = int(argv[4]) if len(argv) > 4 else 2
    print(json.dumps(build(function, craft, bays, floors), ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
