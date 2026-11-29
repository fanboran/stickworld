# -*- coding: utf-8 -*-
"""probe_masonry.py —— 砌体墙切片正视样板（石砌 / 勒脚 / 白石 / 砖 / 瓦…），材质返工的出图工位。

给 `materials.py` 的材质返工（PB-11a 石材质重做起）出「墙面正视切片」：一面前视墙板、
文档 §8.4 的日光定标（与烘卡 `blender_proto.setup_world` 同灯位同天光，样板里量到的墙面色
就是卡上的色），按 2 像素 / 建模像素出图（= 卡片烘焙分辨率）。

与 `probe_materials.py`（出厂样片总表）的分工：那边一张大表看全库，这边单面墙、可指定
缩放 / 取景偏移 / 标签，改前改后各出一份再拼对照图。

跑法（仓库根下；产物目录缺省 `stick-world/temp/shots_masonry/`，`PROBE_OUT_DIR` 覆盖）::

    blender -b --factory-startup -P tools/blender_buildings/probe_masonry.py -- stone white_stone brick tile_roof --tag after
    blender -b --factory-startup -P tools/blender_buildings/probe_masonry.py -- stone --tag after_z4 --zoom 4 --size 120 120

参数（`--` 之后）：
    <材质名>…      装配层材质名（走 `buildings._external_material`：别名、tint、wear 与烘卡同路，
                   所以 `stone_dark` 出来就是勒脚的样子）
    --tag <t>      文件名标签（改前 `before` / 改后 `after`）
    --zoom <z>     每建模像素的渲染像素（缺省 2）
    --size <w> <h> 墙板尺寸（建模像素 @游戏 1:1，缺省 240 240 ≈ 3.15 m 见方）
    --origin <x> <z> 取景窗中心在世界坐标里的位置（建模像素，缺省 0 0）——纹理是世界空间程序纹理，
                   换个偏移就是换一段墙
    --samples <n>  TAA 采样数（缺省 48，同烘卡）

产物：`<out>/<材质名>_<tag>.png`。每张打一行 `[swatch] <材质名> <路径> <宽>x<高>`。
"""
import math
import os
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() \
    else r"F:/VSCode/stickworld/.temp/pipe-open/tools/blender_buildings"
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import materials as M      # noqa: E402
import buildings as BLD    # noqa: E402（装配层材质解析：别名 + tint，与烘卡同路）
import probe_materials as P  # noqa: E402（复用清场 / 墙板网格 / 贴材质）

REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.environ.get("PROBE_OUT_DIR") or os.path.join(REPO, "stick-world", "temp", "shots_masonry")


def setup_daylight():
    """日光定标 = 烘卡 `blender_proto.setup_world` 的灯位与天光（不自创），只把底改成不透明。"""
    sc = bpy.context.scene
    try:
        sc.render.engine = "BLENDER_EEVEE_NEXT"
    except Exception:
        sc.render.engine = "BLENDER_EEVEE"
    sc.render.film_transparent = False
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGB"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    w = bpy.data.worlds.new("sky")
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.62, 0.70, 0.82, 1.0)
    bg.inputs[1].default_value = 0.60

    def sun(name, energy, rot, angle=3.0, color=(1.0, 0.95, 0.85)):
        d = bpy.data.lights.new(name, "SUN")
        d.energy = energy
        d.angle = math.radians(angle)
        d.color = color
        ob = bpy.data.objects.new(name, d)
        ob.rotation_euler = tuple(math.radians(a) for a in rot)
        sc.collection.objects.link(ob)

    sun("key", 3.3, (40, 0, -38))
    sun("fill", 0.15, (55, 0, 128), 20.0, (0.85, 0.90, 1.0))


def shoot(name, tag, zoom, size, origin, samples):
    """一面正视墙板 → `<out>/<name>_<tag>.png`。"""
    P.clear()                      # 清场会换掉 Scene：之后的 Scene 引用一律在清场后取
    M.reset_cache()
    BLD._CACHE.clear()
    setup_daylight()
    sc = bpy.context.scene
    w_px, h_px = size
    pl = P.mesh_plane("wall_" + name, w_px / M.PX_PER_UNIT, h_px / M.PX_PER_UNIT)
    pl.location = (origin[0] / M.PX_PER_UNIT, 0.0, origin[1] / M.PX_PER_UNIT)
    M._get_group(name if name in M._BUILDERS else BLD.MATERIAL_ALIAS[name][0])   # 节点图构建失败要当场抛
    mat = BLD._external_material(name)
    if mat is None:
        print("[swatch] %s SKIP 未知材质" % name)
        return
    if not any(n.type == "GROUP" for n in mat.node_tree.nodes):
        # buildings._external_material 会把构建异常吞掉回退纯色——样板出成一块死色就白跑了
        raise RuntimeError("[swatch] %s 材质回退成了纯色（节点图没建起来）" % name)
    P.assign(pl, mat)
    bpy.context.view_layer.update()
    M.box_project_uv(pl)
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = w_px / M.PX_PER_UNIT
    cam = bpy.data.objects.new("cam", cam_data)
    bpy.context.collection.objects.link(cam)
    cam.location = (pl.location.x, -40.0, pl.location.z)
    cam.rotation_euler = (math.radians(90), 0, 0)
    sc.camera = cam
    sc.render.resolution_x = int(round(w_px * zoom))
    sc.render.resolution_y = int(round(h_px * zoom))
    sc.render.resolution_percentage = 100
    try:
        sc.eevee.taa_render_samples = samples
        sc.eevee.use_gtao = True
    except Exception as exc:
        print("eevee setup warn:", exc)
    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, "%s_%s.png" % (name, tag))
    sc.render.filepath = out
    bpy.ops.render.render(write_still=True)
    print("[swatch] %s %s %dx%d" % (name, out.replace("\\", "/"),
                                    sc.render.resolution_x, sc.render.resolution_y))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    names, tag, zoom, size, origin, samples = [], "swatch", 2.0, (240.0, 240.0), (0.0, 0.0), 48
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--tag":
            tag = argv[i + 1]
            i += 2
        elif a == "--zoom":
            zoom = float(argv[i + 1])
            i += 2
        elif a == "--size":
            size = (float(argv[i + 1]), float(argv[i + 2]))
            i += 3
        elif a == "--origin":
            origin = (float(argv[i + 1]), float(argv[i + 2]))
            i += 3
        elif a == "--samples":
            samples = int(argv[i + 1])
            i += 2
        elif not a.startswith("-"):
            names.append(a)
            i += 1
        else:
            i += 1
    if not names:
        names = ["stone"]
    for nm in names:
        shoot(nm, tag, zoom, size, origin, samples)
    print("PROBE_MASONRY_OK %d" % len(names))


if __name__ == "__main__":
    main()
