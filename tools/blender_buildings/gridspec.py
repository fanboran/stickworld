# -*- coding: utf-8 -*-
"""gridspec.py —— 形制族目录 → GridSpec 编译器（M0 种子，纯 Python 可单测）。

读 `stick-world/config/buildings/archetypes.json`：功能形制族（做什么用）× 工艺形制族（怎么造），
按 fusion 改写出一栋楼的规格（体量/开间/进深/屋顶/屋面/窗形/檐口/附属物/签名）。校验目录本身：
每个功能族在每种工艺下必须有 fusion 改写，否则拒绝加载——防止「功能模板套材质皮肤」。

另含 `interior` 块（室内外契约）：`interior_defaults` 按模板 id 存外立面必须输出的字段
（楼层/层高/门窗开间/楼梯核/烟道/设施锚点），功能族用 `interior.template` 引用；`build()`
把引用解析成完整块写进 GridSpec。强校验只对**声明了室内**的数据生效（未声明的功能族按
mode=none 放行，旧配方不受影响）：
  * mode != none 且 floors >= 2 → 必须声明 stair_core（否则组合器拒绝生成）；
  * smithy / bakery 等明火生产族（mode != none）→ 必须有 flues 与 anchors。

命令行：``python tools/blender_buildings/gridspec.py mill rubble 3 2`` 打印一份 GridSpec JSON。
"""

from __future__ import annotations

import json
import os
import sys

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                    "..", "..", "stick-world", "config", "buildings", "archetypes.json")
TEMPLATE_DIR = os.path.join(os.path.dirname(PATH), "interiors")

#: 室内模式（none = 无室内；cutaway = A 类剖视；enterable = B 类可进入）
INTERIOR_MODES = ("cutaway", "enterable", "none")
#: 需要明火排烟的家族：声明了室内就必须给烟道与设施锚点
FLUE_FAMILIES = ("smithy", "bakery")
#: 室内块字段（build() 输出与 interior_defaults 共用）
INTERIOR_KEYS = ("template", "mode", "bays", "floors", "floor_heights_px", "depth_px",
                 "door_bays", "window_bays", "stair_core", "flues", "anchors")


def load(path: str = PATH) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    validate(data)
    return data


def _validate_interior(block: dict, where: str) -> None:
    """校验一个 interior 块（默认块或功能族解析后的成品块）。"""
    mode = block.get("mode", "none")
    if mode not in INTERIOR_MODES:
        raise ValueError("%s 的 interior.mode 非法：%r" % (where, mode))
    template = block.get("template", "")
    bays = int(block.get("bays", 0))
    floors = int(block.get("floors", 0))
    if mode != "none":
        if not template:
            raise ValueError("%s 的 interior 声明了 mode=%s 却没有 template" % (where, mode))
        path = os.path.join(TEMPLATE_DIR, template + ".json")
        if not os.path.isfile(path):
            raise ValueError("%s 的 interior.template=%r 在 %s 下没有模板文件"
                             % (where, template, TEMPLATE_DIR))
        if bays < 1:
            raise ValueError("%s 的 interior.bays 非法：%r" % (where, bays))
        if floors < 1:
            raise ValueError("%s 的 interior.floors 非法：%r" % (where, floors))
        heights = block.get("floor_heights_px") or []
        if len(heights) != floors:
            raise ValueError("%s 的 interior.floor_heights_px 有 %d 项，floors=%d"
                             % (where, len(heights), floors))
        for h in heights:
            if not (120.0 <= float(h) <= 620.0):
                raise ValueError("%s 的 interior.floor_heights_px=%r 不在 120~620 px"
                                 % (where, heights))
        if "depth_px" in block and not (80.0 <= float(block["depth_px"]) <= 600.0):
            raise ValueError("%s 的 interior.depth_px=%r 不在 80~600 px"
                             % (where, block["depth_px"]))
        for b in block.get("door_bays") or []:
            if not (0 <= int(b) < bays):
                raise ValueError("%s 的 interior.door_bays 越界：%r（bays=%d）"
                                 % (where, b, bays))
        wb = block.get("window_bays") or []
        if len(wb) != floors:
            raise ValueError("%s 的 interior.window_bays 有 %d 层，floors=%d"
                             % (where, len(wb), floors))
        for row in wb:
            for b in row:
                if not (0 <= int(b) < bays):
                    raise ValueError("%s 的 interior.window_bays 越界：%r（bays=%d）"
                                     % (where, row, bays))
        core = block.get("stair_core")
        if floors >= 2 and not core:
            raise ValueError("%s：floors=%d 且 interior_mode=%s，必须声明 stair_core"
                             % (where, floors, mode))
        if core:
            if not (0 <= int(core.get("bay", -1)) < bays):
                raise ValueError("%s 的 stair_core.bay 越界：%r" % (where, core.get("bay")))
            if core.get("kind", "straight") not in ("straight", "l_turn", "spiral"):
                raise ValueError("%s 的 stair_core.kind 非法：%r"
                                 % (where, core.get("kind")))
            if int(core.get("from", 0)) < 0 or int(core.get("to", 1)) >= floors:
                raise ValueError("%s 的 stair_core from/to 越界：%r" % (where, core))
        for fl in block.get("flues") or []:
            if not (0 <= int(fl.get("bay", -1)) < bays):
                raise ValueError("%s 的 flues.bay 越界：%r" % (where, fl))
            if "x_cells" in fl and float(fl["x_cells"]) < 0:
                raise ValueError("%s 的 flues.x_cells 为负：%r" % (where, fl))
        for key, a in (block.get("anchors") or {}).items():
            if not (0 <= int(a.get("floor", -1)) < floors):
                raise ValueError("%s 的锚点 %s floor 越界" % (where, key))
            if not (0 <= int(a.get("bay", -1)) < bays):
                raise ValueError("%s 的锚点 %s bay 越界" % (where, key))
            cells = a.get("cells") or []
            if len(cells) != 4 or min(int(v) for v in cells) < 0 \
                    or int(cells[2]) < 1 or int(cells[3]) < 1:
                raise ValueError("%s 的锚点 %s cells 非法：%r" % (where, key, cells))


def validate(data: dict) -> None:
    """目录完整性：功能族 × 工艺族必须有 fusion；缺一个就报错（不静默换皮）。

    室内部分只对**声明了室内**的数据强校验：模式/模板文件/层高层数/门窗开间/楼梯核/
    烟道/锚点；未声明 interior 的功能族按 mode=none 放行。
    """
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
    # ---- 室内模板默认块
    defaults = data.get("interior_defaults") or {}
    for tid, block in defaults.items():
        _validate_interior(dict(block, template=block.get("template", tid)),
                           "interior_defaults[%s]" % tid)
    # ---- 功能族 → 模板引用（只对声明了室内的强校验）
    for fname, fdef in funcs.items():
        ref = fdef.get("interior")
        if ref is None:
            continue
        mode = ref.get("mode", "cutaway")
        if mode not in INTERIOR_MODES:
            raise ValueError("功能族 %s 的 interior.mode 非法：%r" % (fname, mode))
        if mode == "none":
            continue
        tid = ref.get("template", "")
        if tid not in defaults:
            raise ValueError("功能族 %s 引用的 interior.template=%r 不在 interior_defaults"
                             % (fname, tid))
        merged = dict(defaults[tid], **ref)
        _validate_interior(merged, "功能族 %s" % fname)
        if fname in FLUE_FAMILIES:
            if not merged.get("flues"):
                raise ValueError("生产族 %s 声明了室内但没有 flues" % fname)
            if not merged.get("anchors"):
                raise ValueError("生产族 %s 声明了室内但没有 anchors" % fname)


def interior_block(function: str, bays: int, floors: int, data: dict) -> dict:
    """功能族 → 完整 interior 块（默认块 + 功能族覆盖；bays/floors 跟随本次调用）。"""
    block = {
        "template": "", "mode": "none", "bays": max(1, int(bays)),
        "floors": max(1, int(floors)), "floor_heights_px": [], "door_bays": [],
        "window_bays": [], "stair_core": None, "flues": [], "anchors": {},
    }
    ref = (data["functions"].get(function) or {}).get("interior")
    if not ref:
        return block
    tid = ref.get("template", "")
    if not tid:
        return block
    base = dict((data.get("interior_defaults") or {}).get(tid) or {})
    base.update(ref)
    for key in INTERIOR_KEYS:
        if key in base:
            block[key] = base[key]
    block["template"] = tid
    block["mode"] = base.get("mode", "cutaway")
    block["bays"] = max(1, int(bays))
    block["floors"] = max(1, int(floors))
    heights = list(block.get("floor_heights_px") or [])
    if len(heights) != block["floors"]:
        # 非默认层数：层高表不适用，留空由调用方补（不静默编造尺寸）
        block["floor_heights_px"] = []
        block["height_unresolved"] = True
    return block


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
    spec["interior"] = interior_block(function, spec["bays"], spec["floors"], data)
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
