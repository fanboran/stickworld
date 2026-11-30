#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""PB-12a 样板出图（灰泥七色 / 外挑 / 剥落灰泥）：烘卡同灯位同相机出单图，再拼带标注的并排图。

两种跑法（都在仓库根 / 工位根执行）：

1. Blender 后台——每张出一个透明底 PNG。相机与日光取烘卡入口 `blender_proto` 的口径
   （YAW 0° / TILT 26° / 每建模像素 2 渲染像素，`setup_world` 的日光），不自创，所以样板上
   量到的色就是卡上的色::

     "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \\
         -P tools/dev/plaster_sheets.py -- cards <输出目录> <条目>… [--jetty 8] [--zoom 2]

     条目（壳体卡）：<材质>:<层数>:<宽格>[:<开口>][:plaster=<色名>][:peeled]    例 wood:2:18  wood:2:18:door_win:plaster=butter  wood:2:18:door_win:plaster=rose:peeled
     条目（组合卡）：recipe/<配方名>:<变体号>                          例 recipe/house:3
     条目前可写「<文件名>@」指定输出文件名（缺省把条目里的 `:` 与 `/` 换成 `_`）。
     `--jetty <px>` 把 wood 族的外挑临时改成该值再出图——改后代码出「改前」那一半对照用
     （只改本次进程内存里的材质表，不落盘）。

     "F:/.../blender.exe" -b --factory-startup -P tools/dev/plaster_sheets.py -- \\
         walls <输出目录> <宽px> <高px> <缩放> <材质名>… [--origin <x> <z>]

     墙切片：一面前视墙板（建模像素 @游戏 1:1），材质名走装配层别名（`stucco` / `plaster_butter` …），
     纹理是世界空间程序纹理，`--origin` 换一段墙。

2. 系统 Python + Pillow——把一组单图拼成一张并排图（每图下方贴标注，底边对齐）::

     python tools/dev/plaster_sheets.py row <输出.png> --title "标题" [--cols 7] [--bg 40,44,52] \\
         <图1.png>=<标注1> <图2.png>=<标注2> …

产物：每张单图打一行 `[sheet] <路径> <宽>x<高>`；结束打 `PLASTER_SHEETS_OK`。

为什么是工装：七色 / 外挑 / 剥落这类验收要「同一灯位同一相机下的并排图」，每次返工手搓
渲染与拼图是重复劳动；改前改后各出一份、同一个脚本同一套参数，像素与指纹才可比。
"""
from __future__ import annotations

import argparse
import math
import os
import sys

BG = (40, 44, 52)


# ---------------------------------------------------------------- 系统 Python：拼图
def _font(size: int):
    from PIL import ImageFont
    for name in ("msyh.ttc", "simhei.ttf", "Segoe UI.ttf", "arial.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def row(out: str, pairs: list, title: str, cols: int, bg) -> int:
    """一组单图 → 一张并排图：每图压到不透明底上、底边对齐、下方贴标注；每 `cols` 张换一行。"""
    from PIL import Image, ImageDraw
    tiles = []
    for path, label in pairs:
        try:
            im = Image.open(path).convert("RGBA")
        except OSError as exc:
            print("[sheet] 读不了 %s: %s" % (path, exc), file=sys.stderr)
            return 2
        base = Image.new("RGBA", im.size, tuple(bg) + (255,))
        base.alpha_composite(im)
        tiles.append((base.convert("RGB"), label))
    if not tiles:
        print("[sheet] 没有可拼的图", file=sys.stderr)
        return 2
    pad, label_h, title_h = 14, 40, 56
    cell_w = max(t.width for t, _ in tiles) + pad
    cell_h = max(t.height for t, _ in tiles) + label_h + pad
    n_rows = (len(tiles) + cols - 1) // cols
    width = pad + cell_w * cols
    height = pad + (title_h if title else 0) + cell_h * n_rows
    sheet = Image.new("RGB", (width, height), tuple(bg))
    draw = ImageDraw.Draw(sheet)
    f_title, f_label = _font(26), _font(20)
    if title:
        draw.text((pad, pad), title, font=f_title, fill=(236, 232, 224))
    y0 = pad + (title_h if title else 0)
    for i, (tile, label) in enumerate(tiles):
        r, c = divmod(i, cols)
        x = pad + c * cell_w + (cell_w - pad - tile.width) // 2
        y = y0 + r * cell_h + (cell_h - label_h - pad - tile.height)
        sheet.paste(tile, (x, y))
        tw = draw.textlength(label, font=f_label)
        draw.text((pad + c * cell_w + (cell_w - pad - tw) // 2, y + tile.height + 8), label,
                  font=f_label, fill=(236, 232, 224))
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    sheet.save(out, optimize=True)
    print("[sheet] %s %dx%d（%d 张）" % (os.path.abspath(out).replace(os.sep, "/"), width, height,
                                       len(tiles)))
    return 0


# ---------------------------------------------------------------- Blender：出单图
def _blender_main(argv: list) -> int:
    import bpy
    from mathutils import Vector

    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    for p in (os.path.join(root, "tools", "blender_buildings"),
              os.path.join(root, "stick-world", "tests", "dev", "proto_25d")):
        if p not in sys.path:
            sys.path.insert(0, p)
    import blender_proto as BP      # noqa: E402  烘卡入口：灯位 / 相机口径 / 落地与去阴影面
    import buildings as B           # noqa: E402
    import shell_materials          # noqa: E402
    import materials as M           # noqa: E402
    import shells as S              # noqa: E402

    ap = argparse.ArgumentParser(description="PB-12a 样板出图（Blender 侧）")
    ap.add_argument("mode", choices=("cards", "walls"))
    ap.add_argument("out_dir")
    ap.add_argument("items", nargs="*")
    ap.add_argument("--jetty", type=float, default=None)
    ap.add_argument("--zoom", type=float, default=BP.ZOOM)
    ap.add_argument("--samples", type=int, default=48)
    ap.add_argument("--origin", nargs=2, type=float, default=(0.0, 0.0))
    a = ap.parse_args(argv)
    # 输出一律绝对路径：后台模式没有 .blend，Blender 把相对输出路径解析到**盘符根**
    # （实测 `stick-world/temp/x.png` 写到了 `C:\stick-world\temp\x.png`），Python 这边的
    # `os.makedirs` 却按进程 cwd 建——两边对不上，图就写飞了
    a.out_dir = os.path.abspath(a.out_dir)

    def frame(cam, objs, out, pad, ppu=None):
        """取景与烘焙同 `blender_proto.bake_cards`：剪影包围 + 留白，正交相机沿俯角 26° 正对。

        `ppu` = 每 Blender 单位的渲染像素：卡是 `zoom`（1 单位 = 1 建模像素）；墙切片是
        `zoom × 32`（样片场景里 1 单位 = 1 格 = 32 建模像素，与 `probe_masonry` 同口径）。"""
        right, up = B.cam_axes(BP.YAW, BP.TILT)
        fwd = -(right.cross(up))
        pts = []
        for o in objs:
            pts += B.shape_points(o, skip_ground=False)
        us = [p.dot(right) for p in pts]
        vs = [p.dot(up) for p in pts]
        u0, u1, v0, v1 = min(us) - pad, max(us) + pad, min(vs) - pad, max(vs) + pad
        w, h = u1 - u0, v1 - v0
        anchor = Vector((0.0, 0.0, 0.0)) + right * ((u0 + u1) / 2.0) + up * ((v0 + v1) / 2.0)
        cam.location = tuple(anchor - fwd * 9000.0)
        cam.rotation_euler = (math.radians(90.0 - BP.TILT), 0.0, math.radians(BP.YAW))
        cam.data.ortho_scale = max(w, h)
        sc = bpy.context.scene
        k = a.zoom if ppu is None else ppu
        sc.render.resolution_x = max(64, int(round(w * k)))
        sc.render.resolution_y = max(64, int(round(h * k)))
        sc.render.resolution_percentage = 100
        sc.render.filepath = out
        bpy.ops.render.render(write_still=True)
        return sc.render.resolution_x, sc.render.resolution_y

    def shoot(builder, tag):
        """清场 → 日光 → 装配 → 去阴影面 / 落地 → 取景出图；返回 (路径, 宽, 高)。

        装配必须排在清场之后：`read_factory_settings` 会把先前建的对象连同网格一起销毁，
        先建后清场再取 `ob.data` 就是 `StructRNA has been removed`。每张图单独一个场景、
        场景里只有这一栋——逐体色变（Object Info > Random）按对象名 / 创建序派生，这样
        同一条目两次出图拿到同一个随机值。"""
        BP.clear()                   # 清场会换掉 Scene：之后的场景引用一律在清场后取
        M.reset_cache()
        B._CACHE.clear()
        BP.setup_world()
        objs = builder()
        for ob in objs:
            BP._strip_shadow_faces(ob)
            BP._ground_shift(ob)
        bpy.context.view_layer.update()
        cam = BP.make_camera()
        os.makedirs(a.out_dir, exist_ok=True)
        out = os.path.join(a.out_dir, tag + ".png")
        rx, ry = frame(cam, objs, out, BP.PAD)
        return out, rx, ry

    def shell_builder(parts):
        """壳体卡条目 → 装配函数（闭包，清场后才调）。"""
        plaster, peeled = None, False
        extra = [p for p in parts[3:] if p.startswith("plaster=") or p == "peeled"]
        for tok in extra:                                   # plaster=<色名> / peeled 两个可选标记
            if tok.startswith("plaster="):
                plaster = tok[len("plaster="):]
            else:
                peeled = True
        parts = [p for p in parts if p not in extra]
        opening = parts[3] if len(parts) > 3 else S.DEFAULT_OPENING
        kw = {}                                            # 不写 = 缺省路径（与烘卡矩阵同）
        if plaster:
            kw["plaster"] = plaster
        if peeled:
            kw["peeled"] = True
        return lambda: [S.assemble_shell(parts[0], int(parts[2]), int(parts[1]), opening, **kw)[0]]

    def recipe_builder(parts):
        """组合卡条目 → 装配函数；不合法的变体在这里就抛（CompositionError 由调用方接住）。"""
        import compose as C
        import composed as CP
        import recipes as RC
        name, variant = parts[1], int(parts[2])
        C.compose(RC.RECIPES[name], variant)               # 先验合法性：不合法当场抛，别等清场后
        return lambda: [CP.build_composition(C.compose(RC.RECIPES[name], variant),
                                              recipe=RC.RECIPES[name], variant=variant)[0]]

    if a.mode == "cards":
        if a.jetty is not None:
            # 只改本次进程内存里的材质表（shells / layer_materials 读的是同一个 dict 对象）
            shell_materials.SHELL_MATERIALS["wood"]["jetty"] = a.jetty
            print("[sheet] wood 族 jetty 临时 = %s" % a.jetty)
        for item in a.items:
            # 「<文件名>@<条目>」指定输出文件名；条目里自带 `=`（plaster=…），所以分隔符用 @
            if "@" in item:
                tag, spec = item.split("@", 1)
            else:
                spec = item
                tag = spec.replace(":", "_").replace("/", "_")
            parts = spec.split(":")
            try:
                if parts[0].startswith("recipe/") and len(parts) == 2:
                    # 条目写法 recipe/<配方名>:<变体号>：配方名里带斜杠，统一成 recipe_builder 认的三段
                    parts = ["recipe", parts[0][len("recipe/"):], parts[1]]
                builder = recipe_builder(parts) if parts[0] == "recipe" else shell_builder(parts)
            except Exception as exc:
                print("[sheet] SKIP %s：%s: %s" % (spec, type(exc).__name__, exc))
                continue
            out, rx, ry = shoot(builder, tag)
            print("[sheet] %s %dx%d" % (out.replace("\\", "/"), rx, ry))
    else:
        w_px, h_px = float(a.items[0]), float(a.items[1])
        a.zoom = float(a.items[2])                  # 墙切片的缩放按位置给（每建模像素的渲染像素）
        names = a.items[3:]
        for name in names:
            import bmesh
            BP.clear()
            M.reset_cache()
            B._CACHE.clear()
            BP.setup_world()
            me = bpy.data.meshes.new("wall_" + name)
            bm = bmesh.new()
            bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=1.0)
            bm.to_mesh(me)
            bm.free()
            pl = bpy.data.objects.new("wall_" + name, me)
            bpy.context.collection.objects.link(pl)
            # 样片场景 1 单位 = 1 格 = 32 建模像素（同 probe_masonry）：墙板的「建模像素」先除 32
            pl.scale = (w_px / M.PX_PER_UNIT / 2.0, h_px / M.PX_PER_UNIT / 2.0, 1.0)   # create_grid 是 ±1
            pl.rotation_euler = (math.radians(90), 0, 0)     # 竖起、面朝 -Y
            bpy.context.view_layer.update()
            bpy.ops.object.select_all(action='DESELECT')
            pl.select_set(True)
            bpy.context.view_layer.objects.active = pl
            bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
            pl.location = (a.origin[0] / M.PX_PER_UNIT, 0.0, a.origin[1] / M.PX_PER_UNIT)
            bpy.context.view_layer.update()
            mat = B._external_material(name)
            if mat is None or not any(n.type == "GROUP" for n in mat.node_tree.nodes):
                # `_external_material` 会把节点图构建异常吞掉回退纯色——样板出成死色就白跑了
                raise RuntimeError("[sheet] %s 取不到节点图材质（回退成了纯色或未知）" % name)
            pl.data.materials.append(mat)
            M.box_project_uv(pl)
            cam = BP.make_camera()
            os.makedirs(a.out_dir, exist_ok=True)
            out = os.path.join(a.out_dir, name + ".png")
            rx, ry = frame(cam, [pl], out, 0.0, ppu=a.zoom * M.PX_PER_UNIT)
            print("[sheet] %s %dx%d" % (out.replace("\\", "/"), rx, ry))
    print("PLASTER_SHEETS_OK")
    sys.stdout.flush()
    return 0


def main() -> int:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    try:
        import bpy  # noqa: F401
    except ImportError:
        bpy = None
    if bpy is not None:
        # Blender 后台模式会吞掉 sys.exit 的码：结果码用 os._exit 交还调用方
        os._exit(_blender_main(argv))
    ap = argparse.ArgumentParser(description="PB-12a 样板出图（拼图侧）")
    ap.add_argument("mode", choices=("row",))
    ap.add_argument("out")
    ap.add_argument("pairs", nargs="+", help="<图.png>=<标注>")
    ap.add_argument("--title", default="")
    ap.add_argument("--cols", type=int, default=7)
    ap.add_argument("--bg", default="%d,%d,%d" % BG)
    a = ap.parse_args(argv)
    bg = tuple(int(v) for v in a.bg.split(","))
    pairs = []
    for p in a.pairs:
        path, _, label = p.partition("=")
        pairs.append((path, label))
    return row(a.out, pairs, a.title, max(1, a.cols), bg)


if __name__ == "__main__":
    raise SystemExit(main())
