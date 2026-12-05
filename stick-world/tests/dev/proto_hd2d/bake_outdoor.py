# -*- coding: utf-8 -*-
"""bake_outdoor.py —— 城郊原野卡烘焙：程序化 3D 树 + 城墙段 → 透明底卡（功能卡线同口径）。

只读复用 bake_props.py 的相机 / 取景 / 三层出图（albedo / glow / 夜版）与元数据口径；
建模在 tools/blender_buildings/trees.py（Sapling 枝干 + 叶簇卡）与 city_wall.py
（砌石墙段）。所以这几张卡和城里建筑是同一台相机、同一组日光、同一套材质烘出来的。

跑法（固定命令）::

    "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
        -P stick-world/tests/dev/proto_hd2d/bake_outdoor.py

    BAKE_ONLY=tree_maple_s0,wall_back_a     只出点名的卡（逗号分隔；缺省全量）
    BAKE_SYNC=1                             烘完把新卡三张图与条目并进随包镜像
                                            （modules/hd2d/assets/tex/proto_hd2d/props/ + props.json）

产物并入 stick-world/temp/proto_hd2d/props/ 与 props.json（增量合并，不动既有道具卡）。
进镜像后还要：`godot --headless --import` 生成 .import，再
`python tools/dev/apply_card_import.py --dir <镜像 props 目录> --contains <卡名前缀> --template stick-world/tools/dev/card_import_template.txt`
套卡的导入参数（显存压缩 + mip）。
"""

import json
import os
import shutil
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
TOOLS = os.path.join(REPO, "tools", "blender_buildings")
for _p in (HERE, TOOLS):
    if _p not in sys.path:
        sys.path.insert(0, _p)

import bake_props as BP  # noqa: E402  只读复用（相机/取景/三层出图/元数据）
import city_wall as CW  # noqa: E402
import trees as TR  # noqa: E402

MIRROR_DIR = os.path.join(REPO, "stick-world", "modules", "hd2d", "assets", "tex",
                          "proto_hd2d", "props")
TREE_SEEDS = (0, 1)


def _log(*a):
    print("[outdoor]", *a)
    sys.stdout.flush()


def card_list():
    """全部城郊卡：[(卡名, 建模函数)]。"""
    out = []
    for sp in TR.SPECIES:
        for seed in TREE_SEEDS:
            out.append(("tree_%s_s%d" % (sp, seed),
                        lambda sp=sp, seed=seed, n="tree_%s_s%d" % (sp, seed):
                        TR.build_tree(sp, seed, name=n), lambda: {}))
    for name, asm in sorted(CW.ASSEMBLERS.items()):
        out.append((name, lambda asm=asm: asm()[0], lambda asm=asm: asm()[1]))
    return out


def sync(cards):
    """新卡进随包镜像：三张图拷过去，条目并进镜像 props.json（同名覆盖、新卡追加）。"""
    os.makedirs(MIRROR_DIR, exist_ok=True)
    jpath = os.path.join(os.path.dirname(MIRROR_DIR), "props.json")
    try:
        with open(jpath, encoding="utf-8") as fh:
            old = json.load(fh)
    except Exception:
        old = []
    by = {c["card"]: c for c in cards}
    out, seen = [], set()
    for c in old:
        k = c.get("card")
        if k is None or k in seen:
            continue
        out.append(by.get(k, c))
        seen.add(k)
    for c in cards:
        if c["card"] not in seen:
            out.append(c)
            seen.add(c["card"])
    for c in cards:
        for suffix in ("", "_glow", "_night"):
            fn = c["card"] + suffix + ".png"
            shutil.copyfile(os.path.join(BP.CARD_DIR, fn), os.path.join(MIRROR_DIR, fn))
    with open(jpath, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)
    _log("镜像并入 %d 张 → %s（清单共 %d 条）" % (len(cards), MIRROR_DIR, len(out)))


def main():
    only = [s.strip() for s in os.environ.get("BAKE_ONLY", "").split(",") if s.strip()]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    TR.resolve_materials()
    TR.reset_materials()
    CW.install()
    BP.setup_world()
    cam = BP.make_camera()
    os.makedirs(BP.CARD_DIR, exist_ok=True)

    cards = []
    for entry in card_list():
        name, build = entry[0], entry[1]
        spec_fn = entry[2] if len(entry) > 2 else (lambda: {})
        if only and name not in only:
            continue
        ob = build()
        c = BP.bake_card(ob, cam, name)
        spec = spec_fn()
        if spec.get("reach"):
            c["reach"] = spec["reach"]     # 墙段卡：卡底接地前伸（见 city_wall._reach）
        cards.append(c)
        _log("%-16s %4dx%-5d units=(%.0f,%.0f) = %.1fx%.1f 格" % (
            name, c["px"][0], c["px"][1], c["units"][0], c["units"][1],
            c["units"][0] / 32.0, c["units"][1] / 32.0))
        me = ob.data
        bpy.data.objects.remove(ob, do_unlink=True)
        bpy.data.meshes.remove(me)

    merged = BP.merge_cards(cards)      # 增量合并：既有道具卡条目原序保留
    with open(os.path.join(BP.OUT_DIR, "props.json"), "w", encoding="utf-8") as fh:
        json.dump(merged, fh, ensure_ascii=False, indent=1)
    _log("共 %d 张新卡 → %s（清单共 %d 条）" % (len(cards), BP.CARD_DIR, len(merged)))
    if os.environ.get("BAKE_SYNC"):
        sync(cards)
    print("OUTDOOR_OK")


if __name__ == "__main__":
    main()
