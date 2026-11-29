# -*- coding: utf-8 -*-
"""probe_pb12c_patina.py —— 铜绿顶公建组合卡的出图样板（PB-12c，Blender 后台）。

只烘一张：`town_hall` 配方里第一个「全楼屋顶都轮转到铜绿」的合法变体，按组合卡管线
（`compose.compose` → `composed.build_composition`）装成一栋、沿卡管线同一视角
（yaw 0° / tilt 26° / 正交 / 2×）出一张原尺寸 PNG。不做视觉判断，只把变体的实做结果
落成图给创始人看；卡库 / cards.json 一概不碰。

跑法（仓库根下；Blender 一律后台，不开窗）::

    "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
        -P tools/dev/probe_pb12c_patina.py
    产物：stick-world/temp/shots_pb12c/<组合卡名>.png          （不满 3000 px 长边）
    PB12C_VARIANT=3 覆盖变体号；PB12C_ZOOM=1.0 改像素倍率。

与卡管线的同一套收尾：不生成台基（`B.PLINTH_ENABLED = False`）、删接地阴影踏板
（游戏里由 building_shadow 自绘）、整楼按最低点下沉贴地——三件事与
`stick-world/tests/dev/proto_25d/blender_proto.py` 的做法一致，这里抄成小函数，避免
把整个烘卡脚本当库导入。
"""

import math
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))     # tools/dev -> 仓库根
TOOLS = os.path.join(REPO, "tools", "blender_buildings")
if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

import buildings as B          # noqa: E402  只读导入
import compose as C            # noqa: E402  块组合器（纯 Python）
import composed as CP          # noqa: E402  Blender 侧组合施工
import recipes as RC           # noqa: E402  配方表

#: 组合卡烘焙视角（与 blender_proto 的 2.5D 卡一致：纯正面 + 26° 俯角）
YAW, TILT = 0.0, 26.0
ZOOM = float(os.environ.get("PB12C_ZOOM", "2.0"))   # 2× = 卡的原始像素倍率
PAD = 70.0            # 四周留白（世界单位）
RES_MAX = 3000        # 卡管线的单卡最长边上限（blender_proto.RES_MAX）

OUT_DIR = os.path.join(REPO, "stick-world", "temp", "shots_pb12c")

#: 出样板的配方与变体（变体号可被环境变量覆盖）
RECIPE = "town_hall"
WANT_VARIANT = os.environ.get("PB12C_VARIANT", "")

# 台基不生成（创始人 2026-09-15 口径）：墙脚原本砌在台基顶，摘掉后整楼下沉贴地
B.PLINTH_ENABLED = False


def _strip_shadow_faces(ob):
    """删接地阴影踏板面片（shadow_near / mid / far）：落地面片，游戏里另绘。"""
    me = ob.data
    kill = {i for i, m in enumerate(me.materials)
            if m is not None and "shadow" in m.name}
    if not kill:
        return
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(me)
    dead = [f for f in bm.faces if f.material_index in kill]
    if dead:
        bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(me)
    bm.free()
    me.update()


def _ground_shift(ob):
    """本体（非阴影面片）最低点落到 z=0（台基摘掉后墙脚悬着，整楼按实测最低点下沉）。"""
    me = ob.data
    kill = {i for i, m in enumerate(me.materials)
            if m is not None and "shadow" in m.name}
    vs = set()
    for p in me.polygons:
        if p.material_index in kill:
            continue
        vs.update(p.vertices)
    mw = ob.matrix_world
    zs = [(mw @ me.vertices[vi].co).z for vi in vs]
    if zs:
        ob.location.z -= min(zs)


def _patina_variant(recipe, want=""):
    """第一个「走块生成器的块全都轮转到铜绿」的合法变体号（want 点名就用它）。"""
    for v in (int(want),) if want else range(20):
        try:
            comp = C.compose(recipe, v)
        except C.CompositionError as exc:
            print("[pb12c] %s v%d 不合法：%s" % (recipe.get("name"), v, exc))
            continue
        roofs = [p["block"].get("roof_mat") for p in comp["blocks"]
                 if p["block"].get("role") not in ("porch", "canopy")]
        if roofs and all(r == "patina" for r in roofs):
            return v, comp
    raise SystemExit("[pb12c] %s 的 0-19 变体里没有整楼铜绿顶的合法变体" % recipe.get("name"))


def setup_world():
    """天空环境光 + 太阳（沿用 probe_buildings §8.4 定标；背景不透明，样板直接可看）。"""
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "CYCLES"):
        try:
            sc.render.engine = eng
            break
        except Exception:
            continue
    sc.render.film_transparent = False
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    for attr, val in (("taa_render_samples", 64), ("use_gtao", True)):
        try:
            setattr(sc.eevee, attr, val)
        except Exception:
            pass
    w = bpy.data.worlds.new("W")
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    if bg is None:
        bg = w.node_tree.nodes.new("ShaderNodeBackground")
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
        return ob

    sun("key", 3.3, (40, 0, -38))
    sun("fill", 0.15, (55, 0, 128), 20.0, (0.85, 0.90, 1.0))


def make_camera():
    d = bpy.data.cameras.new("cam")
    d.type = "ORTHO"
    d.clip_start = 1.0
    d.clip_end = 40000.0
    ob = bpy.data.objects.new("cam", d)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.scene.camera = ob
    return ob


def shoot_fit(cam, ob, path):
    """正交相机取景：按屏幕轴（yaw 0° / tilt 26°）投影顶点拟合，2× 原尺寸出图。"""
    pts = B.shape_points(ob, skip_ground=True)
    right, up = B.cam_axes(YAW, TILT)
    fwd = -(right.cross(up))
    us = [p.dot(right) for p in pts]
    vs = [p.dot(up) for p in pts]
    u0, u1 = min(us) - PAD, max(us) + PAD
    v0, v1 = min(vs) - PAD, max(vs) + PAD
    w, h = (u1 - u0), (v1 - v0)
    # 画面中心对应的世界点（先投影再沿屏幕轴平移回来，同 blender_proto.bake_cards）
    cu, cv = (u0 + u1) / 2.0, (v0 + v1) / 2.0
    ref = pts[0]
    anchor = ref + right * (cu - ref.dot(right)) + up * (cv - ref.dot(up))
    k = min(1.0, RES_MAX / float(max(w, h) * ZOOM))
    rx = max(64, int(round(w * ZOOM * k)))
    ry = max(64, int(round(h * ZOOM * k)))
    cam.location = tuple(anchor - fwd * 9000.0)
    cam.rotation_euler = (math.radians(90.0 - TILT), 0.0, math.radians(YAW))
    cam.data.ortho_scale = max(w, h)
    sc = bpy.context.scene
    sc.render.resolution_x = rx
    sc.render.resolution_y = ry
    sc.render.resolution_percentage = 100
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return rx, ry


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    B._CACHE.clear()
    recipe = RC.RECIPES[RECIPE]
    variant, comp = _patina_variant(recipe, WANT_VARIANT)
    ob, spec = CP.build_composition(comp, recipe=recipe, variant=variant)
    _strip_shadow_faces(ob)
    _ground_shift(ob)
    bpy.context.view_layer.update()

    slots = sorted({s.material.name for s in ob.material_slots if s.material is not None})
    print("[pb12c] 变体 v%d 卡名 %s" % (variant, spec["card"]))
    print("[pb12c] 逐块屋顶料 %s" % [
        (p["block"].get("role"), p["block"].get("material"), p["block"].get("roof_mat"))
        for p in comp["blocks"]])
    print("[pb12c] 材质槽 %s" % ", ".join(slots))
    if "patina" not in slots:
        raise SystemExit("[pb12c] 图里没有铜绿材质槽——roof_mat 没透传到屋面")

    setup_world()
    cam = make_camera()
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, spec["card"] + ".png")
    rx, ry = shoot_fit(cam, ob, path)
    print("[pb12c] 出图 %s  %dx%d" % (path, rx, ry))
    print("PB12C_OK")


if __name__ == "__main__":
    main()
