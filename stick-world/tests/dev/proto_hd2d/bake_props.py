# -*- coding: utf-8 -*-
"""bake_props.py —— HD-2D 原型：把现有道具库（94+ 件 3D 道具）烘成透明底卡。

只做一件事：**只读导入** `tools/blender_buildings/{buildings,props}.py`（不改它们），
按与 `tests/dev/proto_25d/blender_proto.py` 完全同一套相机口径（yaw=0° / tilt=20° /
正交 / 2x / 透明底）把道具逐件烘成卡，供 HD-2D 街景的空当填充用。

跑法（固定命令）::

    "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
        -P stick-world/tests/dev/proto_hd2d/bake_props.py

产物（stick-world/temp/proto_hd2d/props/）::

    <name>.png / <name>_glow.png      道具卡（albedo + 自发光层）
    <name>_night.png                  夜版卡（月夜灯位 + 灯火自发光，night_mix 切换用）
    props.json                         px / units / anchor / glow_mats

坐标与尺度口径与建筑卡一致：Godot 单位 = 1 格 = 32 Blender 单位；
Blender (x, y, z) -> Godot (x, z, -y) / 32。道具按 `props.GAME_SCALE`（×1.45）挂载，
与 `props.dress()` 同口径 —— 不这么缩放，道具会比火柴人还大。
"""

import json
import math
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
# stick-world/tests/dev/proto_hd2d -> 上溯 4 级到仓库根
REPO = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
TOOLS = os.path.join(REPO, "tools", "blender_buildings")
if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

import buildings as B  # noqa: E402  只读导入
import props as P  # noqa: E402  只读导入

OUT_DIR = os.path.join(REPO, "stick-world", "temp", "proto_hd2d")
CARD_DIR = os.path.join(OUT_DIR, "props")

YAW = 0.0
# 26°：与 proto_hd2d 场景 TILT_DEG / 建筑卡烘焙视角同步（2026-09-14）
TILT = 26.0
ZOOM = 2.0
PAD = 6.0
RES_MAX = 1024

GLOW_MATS = {"glass", "glass_win", "lamp", "fire", "ember", "candle", "torch",
             "clear_glass",
             # materials.py 实名（2026-09-14 实测）：六轮街具灯头走 props.clear_glass()
             # -> 罩子注册名 glazing_win；灯芯 "fire" 不在 materials 注册表、走
             # _flat_pbr 回退后对象名带前缀 = flat_fire。不含这两名则灯具 glow 全空。
             "glazing_win", "flat_fire"}

# ------------------------------------------------------------------ 夜档灯位
# 创始人 2026-09-15：月光在 Blender 里烘亮——每件道具多烘一张 <名>_night.png：
# 亮冷蓝月亮方向光 + 低强度夜环境，灯/火自发光直接烘进夜版 albedo
# （运行时 card.gdshader 的 night_mix 切换；街边小物件夜里不再全黑）。
DAY_BG_COLOR, DAY_BG_STRENGTH = (0.62, 0.70, 0.82), 0.60
# 夜环境给足深蓝底光（阴影面不死黑）；月亮从**正面高角度**斜打（同 blender_proto
# 首版 z=+142 背光导致立面全黑的教训）。
NIGHT_BG_COLOR, NIGHT_BG_STRENGTH = (0.09, 0.12, 0.22), 0.55
DAY_KEY = {"energy": 3.3, "color": (1.0, 0.95, 0.85), "rot": (40, 0, -38), "angle": 3.0}
NIGHT_KEY = {"energy": 2.2, "color": (0.62, 0.74, 1.0), "rot": (55, 0, -75), "angle": 8.0}
DAY_FILL_ENERGY, NIGHT_FILL_ENERGY = 0.15, 0.06
#: 夜版 albedo 里叠半透明发光的材质族。**不带裸 "glass"**——道具库里 "glass" 是
#: 水面/井口的占位材质（well 井口"井口暗"、trough 水面、带水桶盖水面），
#: 不是窗；叠发光会把井口烘成白圈（创始人实测指认）。街具灯头走
#: glazing_win/clear_glass（见 GLOW_MATS 注释），照常点亮。
#: FAC=发光占比（Mix Shader，原材质占 1-FAC 透出）。
NIGHT_WIN_MATS = {"glass_win", "glazing_win", "clear_glass"}
NIGHT_WIN_RGB, NIGHT_WIN_FAC = (1.0, 0.87, 0.68), 0.65
NIGHT_FIRE_MATS = {"fire", "ember", "flat_fire", "candle", "torch", "lamp"}
NIGHT_FIRE_RGB, NIGHT_FIRE_FAC = (1.0, 0.62, 0.30), 0.85
NIGHT_CRYSTAL_MATS = {"crystal_a", "crystal_b"}
NIGHT_CRYSTAL_RGB, NIGHT_CRYSTAL_FAC = (0.62, 0.88, 1.0), 0.7

# setup_world() 填充：昼/夜灯位切换要改的三个对象引用
_WORLD_BG = None
_SUN_KEY = None
_SUN_FILL = None

#: 街景空当要用的道具（点名烘，不做全库 —— 每件两次渲染）
PROPS = [
    "market_stall", "market_table", "barrel", "barrel_stand", "crate",
    "sack_stack", "basket", "produce_baskets", "bench", "signboard",
    "hanging_sign", "lantern", "well", "cart", "wheelbarrow", "log_pile",
    "haystack", "anvil", "pot", "planter", "ladder", "standing_board",
    "flower_box", "pottery_row", "tools_rack", "trough", "banner",
    "grindstone",
    # ---- 六轮：街道家具 20 件（props.py TABLE "六轮"段全量；石灯/铁艺灯/壁灯/
    #      花坛×4/长椅×2/露天桌/大小喷泉/公告板/旗杆/雕像基座/里程碑/路标/马槽/
    #      水龙头/桶栽/吊篮）----
    "lamp_post_stone", "lamp_post_iron", "wall_sconce",
    "flower_bed_round", "flower_bed_long", "hanging_basket", "planter_ring",
    "bench_wood", "bench_stone", "table_outdoor", "fountain_small",
    "fountain_grand", "notice_board", "flag_pole", "statue_base",
    "milestone", "signpost", "horse_trough", "water_tap", "barrel_planter",
]
#: 库里签名不是"点摆件"的（fence/clothesline 要 x0,x1），不进本批

#: 增量烘焙过滤：设 BAKE_ONLY=lamp_post_stone,fountain_grand（逗号分隔件名）时
#: 只烘点名件（PROPS 其余跳过）；未设/空 = 全量，默认行为不变。增量模式下
#: props.json 做**合并写回**（旧条目保留原序、同名覆盖、新卡追加尾部）。
BAKE_ONLY = [s.strip() for s in os.environ.get("BAKE_ONLY", "").split(",")
             if s.strip()]


# ------------------------------------------------------------------ 场景

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def setup_world():
    """与 proto_25d 的 blender_proto.setup_world 同口径（§8.4 定标，不自创）。"""
    sc = bpy.context.scene
    try:
        sc.render.engine = "BLENDER_EEVEE_NEXT"
    except Exception:
        sc.render.engine = "BLENDER_EEVEE"
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    for attr, val in (("taa_render_samples", 48), ("use_gtao", True)):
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

    global _WORLD_BG, _SUN_KEY, _SUN_FILL
    _WORLD_BG = bg
    _SUN_KEY = bpy.data.objects["key"]
    _SUN_FILL = bpy.data.objects["fill"]


def set_night(on):
    """昼/夜灯位切换：夜烘期间切入，烘完切回（日档产物逐位不变）。"""
    day = on is False
    k_bg = DAY_BG_COLOR if day else NIGHT_BG_COLOR
    _WORLD_BG.inputs[0].default_value = (k_bg[0], k_bg[1], k_bg[2], 1.0)
    _WORLD_BG.inputs[1].default_value = DAY_BG_STRENGTH if day else NIGHT_BG_STRENGTH
    key = DAY_KEY if day else NIGHT_KEY
    _SUN_KEY.data.energy = key["energy"]
    _SUN_KEY.data.color = key["color"]
    _SUN_KEY.data.angle = math.radians(key["angle"])
    _SUN_KEY.rotation_euler = tuple(math.radians(a) for a in key["rot"])
    _SUN_FILL.data.energy = DAY_FILL_ENERGY if day else NIGHT_FILL_ENERGY


def _night_glow_mat(orig, rgb, fac):
    """夜版发光材质（创始人 2026-09-15：**半透明发光**——原材质要透出来）。

    copy 原材质后在 Material Output 前插 Mix Shader：原表面占 (1-fac)、
    Emission 占 fac（字面半透明；Add 加法会把暗原材质淹没成平光块——实测）。
    copy() 不删原件，materials.py 的材质缓存引用不受影响（见 _flat_mat 的
    缓存失效坑）。
    """
    m = orig.copy()
    m.name = "__pnightglow_" + orig.name
    nt = m.node_tree
    out = None
    for n in nt.nodes:
        if n.type == "OUTPUT_MATERIAL":
            out = n
            break
    if out is None:
        return m
    emi = nt.nodes.new("ShaderNodeEmission")
    emi.inputs["Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
    emi.inputs["Strength"].default_value = 1.0
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs["Fac"].default_value = fac
    if out.inputs["Surface"].is_linked:
        nt.links.new(out.inputs["Surface"].links[0].from_socket, mix.inputs[1])
    nt.links.new(emi.outputs["Emission"], mix.inputs[2])
    nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])
    return m


def ground_footprint(ob, z_max=8.0):
    """贴地顶点的 x/y 范围（世界单位）——真实地面占地，排除出檐/顶棚等高处悬挑
    （创始人 2026-09-15：烘卡时把建筑地面占地范围一起输出）。
    阈值是**相对**的：z ≤ 对象自身最低点 + z_max——整楼按最低点贴地后，基座环
    若有台阶/坡度，绝对阈值会把大部分墙脚顶点排除在外、量出扁片占地
    （创始人 2026-09-15 指认"紫色扁片"后的修正）。"""
    mw = ob.matrix_world
    zs = []
    for v in ob.data.vertices:
        zs.append((mw @ v.co).z)
    if not zs:
        m = B.measure(ob)
        return m["x"], m["y"]
    z_floor = min(zs) + z_max
    xs, ys = [], []
    for v in ob.data.vertices:
        p = mw @ v.co
        if p.z <= z_floor:
            xs.append(p.x)
            ys.append(p.y)
    if not xs:
        m = B.measure(ob)
        return m["x"], m["y"]
    return (min(xs), max(xs)), (min(ys), max(ys))


def footprint_cells(ob):
    """占地 [宽格, 深格]（1 格 = 32 世界单位）。"""
    (x0, x1), (y0, y1) = ground_footprint(ob)
    return [round((x1 - x0) / 32.0, 2), round((y1 - y0) / 32.0, 2)]


def footprint_full(ob):
    """全模型包围盒 [宽格, 深格]（不过滤高度——含屋顶出檐的整楼地面占用）。
    引擎紫占地带/碰撞的深度口径（创始人 2026-09-15：紫色不能是扁片，
    墙脚贴地实测对大屋顶建筑只是窄条）。注意 B.measure 返回的是 (min,max)
    元组对而非跨度，直接自算最稳。"""
    mw = ob.matrix_world
    xs, ys = [], []
    for v in ob.data.vertices:
        pt = mw @ v.co
        xs.append(pt.x)
        ys.append(pt.y)
    if not xs:
        m = B.measure(ob)
        return [round((m["x"][1] - m["x"][0]) / 32.0, 2),
                round((m["y"][1] - m["y"][0]) / 32.0, 2)]
    return [round((max(xs) - min(xs)) / 32.0, 2),
            round((max(ys) - min(ys)) / 32.0, 2)]


def footprint_off(ob):
    """占地原点偏移 [dx格, dz格]（1 格 = 32 世界单位），footprint 的配套字段。

    dx = 占地包围盒x中心 − 剪影包围盒x中心：相对**卡面（剪影）中心**——引擎把
    图片中心钉在槽位 x。剪影与取景（bake_card 的 pts/us）同源：同一
    B.shape_points(ob, skip_ground=False) + B.cam_axes(YAW, TILT) 投影。
    dz = 墙脚基线y − 占地包围盒y中心：相对**墙脚基线**——引擎卡底贴地落位把该
    线钉在落位 z（_card_bottom_pad 扫到的卡可视底边内容行），正 dz 朝相机/前方。
    基线 y 取卡可视底边内容行的地面等效值：地面点 v = y·sin t，故基线 y =
    min(v)/sin(tilt)（与取景同源，贴地道具 = 卡底接地沿的 y）。
    兜底（ground_footprint 走 B.measure）同样出数；无剪影/异常回退 [0.0, 0.0]
    （引擎侧退化为居中 + 从基线向后，与旧 JSON 行为一致）。
    """
    try:
        (x0, x1), (y0, y1) = ground_footprint(ob)
        right, up = B.cam_axes(YAW, TILT)
        pts = B.shape_points(ob, skip_ground=False)
        if not pts:
            return [0.0, 0.0]
        us = [p.dot(right) for p in pts]
        vs = [p.dot(up) for p in pts]
        base_y = min(vs) / math.sin(math.radians(TILT))
        dx = (x0 + x1) * 0.5 - (min(us) + max(us)) * 0.5
        dz = base_y - (y0 + y1) * 0.5
        return [round(dx / 32.0, 2), round(dz / 32.0, 2)]
    except Exception:
        return [0.0, 0.0]


def make_camera():
    d = bpy.data.cameras.new("cam")
    d.type = "ORTHO"
    d.clip_start = 1.0
    d.clip_end = 40000.0
    ob = bpy.data.objects.new("cam", d)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.scene.camera = ob
    return ob


def _flat_mat(name, color, emissive=False, strength=0.0):
    """glow 层用的纯色材质。

    **必须 `new()` 而不是 `get()` + `remove()`**：`buildings.material()` 内部有
    材质缓存（Material 结构体引用），用同名新建再删掉会让缓存里的引用失效
    （实测报 `ReferenceError: StructRNA of type Material has been removed`
    并中断整轮烘焙）。这里一律新建、不删，Blender 自动加 .001 后缀。
    """
    m = bpy.data.materials.new("__pglow_" + name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf is None:
        return m
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (color[0], color[1],
                                                       color[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength if emissive else 0.0
    for key in ("Roughness", "Metallic", "Specular IOR Level"):
        if key in bsdf.inputs:
            bsdf.inputs[key].default_value = 1.0 if key == "Roughness" else 0.0
    return m


def build_prop(name):
    """按 dress() 的口径装配单件（×GAME_SCALE×MOUNT_SCALE，z 不缩放）。"""
    b = B.Builder("prop_" + name)
    fn = P.TABLE.get(name)
    if fn is None:
        return None
    eff = P.GAME_SCALE * P.mount_scale(name)
    kw = {}
    # 让主尺寸乘上挂载缩放（与 dress() 完全同一处理）
    for k in ("r", "h", "w", "d", "s"):
        pass
    try:
        fn(b, x=0.0, y=0.0, z=0.0, seed=7, **kw)
    except TypeError:
        try:
            fn(b, x=0.0, y=0.0, z=0.0)
        except TypeError as e:
            print("[prop] 跳过（签名不符）: %s (%s)" % (name, e))
            return None
    ob = b.to_object()
    # 挂载缩放：直接缩物体（dress 是缩参数，结果等价且更简单）
    ob.scale = (eff, eff, 1.0)
    bpy.context.view_layer.update()
    return ob


def bake_card(ob, cam, name):
    """与 blender_proto.bake_cards 同一套：屏幕包围盒 -> 正交相机 -> 透明底两层。"""
    right, up = B.cam_axes(YAW, TILT)
    fwd = -(right.cross(up))
    pts = B.shape_points(ob, skip_ground=False)
    us = [p.dot(right) for p in pts]
    vs = [p.dot(up) for p in pts]
    u0, u1 = min(us) - PAD, max(us) + PAD
    v0, v1 = min(vs) - PAD, max(vs) + PAD
    w, h = (u1 - u0), (v1 - v0)
    k = min(1.0, RES_MAX / float(max(w, h) * ZOOM))
    rx = max(32, int(round(w * ZOOM * k)))
    ry = max(32, int(round(h * ZOOM * k)))
    cu, cv = (u0 + u1) / 2.0, (v0 + v1) / 2.0
    ref = Vector((0.0, 0.0, 0.0))
    anchor = ref + right * (cu - ref.dot(right)) + up * (cv - ref.dot(up))

    cam.location = tuple(anchor - fwd * 9000.0)
    cam.rotation_euler = (math.radians(90.0 - TILT), 0.0, math.radians(YAW))
    cam.data.ortho_scale = max(w, h)

    sc = bpy.context.scene
    sc.render.resolution_x = rx
    sc.render.resolution_y = ry
    sc.render.resolution_percentage = 100

    saved_hide = {}
    for other in bpy.data.objects:
        if other.type == "MESH" and other is not ob:
            saved_hide[other] = other.hide_render
            other.hide_render = True

    albedo_png = os.path.join(CARD_DIR, name + ".png")
    glow_png = os.path.join(CARD_DIR, name + "_glow.png")
    sc.render.filepath = albedo_png
    bpy.ops.render.render(write_still=True)

    slots = [s.material for s in ob.material_slots]
    glow_repl = []
    hit = []
    for mat in slots:
        nm = mat.name if mat else ""
        if nm in GLOW_MATS:
            glow_repl.append(_flat_mat(nm + "_glow", (0.02, 0.02, 0.02), True, 6.0))
            hit.append(nm)
        else:
            glow_repl.append(_flat_mat(nm + "_dark", (0.0, 0.0, 0.0)))
    for i, s in enumerate(ob.material_slots):
        s.material = glow_repl[i]
    sc.render.filepath = glow_png
    bpy.ops.render.render(write_still=True)
    for i, s in enumerate(ob.material_slots):
        s.material = slots[i]

    # -- 夜档层：月夜灯位 + 窗/火自发光烘进 albedo（创始人：月光在 Blender 里烘亮）--
    night_png = os.path.join(CARD_DIR, name + "_night.png")
    set_night(True)
    night_repl = []
    for mat in slots:
        nm = mat.name if mat else ""
        if nm in NIGHT_WIN_MATS:
            night_repl.append(_night_glow_mat(mat, NIGHT_WIN_RGB, NIGHT_WIN_FAC))
        elif nm in NIGHT_FIRE_MATS:
            night_repl.append(_night_glow_mat(mat, NIGHT_FIRE_RGB, NIGHT_FIRE_FAC))
        elif nm in NIGHT_CRYSTAL_MATS:
            night_repl.append(_night_glow_mat(mat, NIGHT_CRYSTAL_RGB, NIGHT_CRYSTAL_FAC))
        else:
            night_repl.append(None)
    for i, s in enumerate(ob.material_slots):
        if night_repl[i] is not None:
            s.material = night_repl[i]
    sc.render.filepath = night_png
    bpy.ops.render.render(write_still=True)
    for i, s in enumerate(ob.material_slots):
        if night_repl[i] is not None:
            s.material = slots[i]
    set_night(False)

    for other, hv in saved_hide.items():
        other.hide_render = hv

    return {
        "card": name, "def": name,
        "px": [rx, ry], "zoom": rx / w if w > 0 else ZOOM,
        "units": [rx / (rx / w) if w > 0 else w, ry / (rx / w) if w > 0 else h],
        "anchor": [anchor.x, anchor.y, anchor.z],
        "footprint": footprint_cells(ob),   # 墙脚贴地占地 [宽格, 深格]（相对阈值贴地顶点）
        "footprint_full": footprint_full(ob),   # 全模型占地 [宽格, 深格]（含屋顶出檐——碰撞深度口径）
        # 占地原点 [dx格, dz格]：dx 相对卡面（剪影）中心（引擎把图片中心钉在槽位 x）；
        # dz 相对墙脚基线（引擎把该线钉在落位 z），正 dz 朝相机
        "footprint_off": footprint_off(ob),
        "glow_mats": sorted(set(hit)),
    }


def load_props_json():
    """读旧 props.json（缺失/损坏返回空列表，增量合并不因旧档异常而中断）。"""
    try:
        with open(os.path.join(OUT_DIR, "props.json"), encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, list) else []
    except Exception:
        return []


def merge_cards(new_cards):
    """增量合并：旧 props.json 条目保留原序（同名去重保首个，顺带修掉旧表里的
    重复件），本批同名覆盖、新卡追加尾部。全量模式不经过此函数，写盘行为不变。"""
    old = load_props_json()
    by_card = {c["card"]: c for c in new_cards}
    out, seen = [], set()
    for c in old:
        k = c.get("card")
        if k is None or k in seen:
            continue
        out.append(by_card.get(k, c))
        seen.add(k)
    for c in new_cards:
        if c["card"] not in seen:
            out.append(c)
            seen.add(c["card"])
    return out


def main():
    clear()
    setup_world()
    cam = make_camera()
    os.makedirs(CARD_DIR, exist_ok=True)

    cards = []
    for name in PROPS:
        if BAKE_ONLY and name not in BAKE_ONLY:
            continue
        # 每件单独进一个新场景太重；在同一个场景里逐件建、烘完即删
        try:
            ob = build_prop(name)
        except Exception as e:          # noqa: BLE001 单件失败不该中断整轮
            print("[prop] 跳过（装配/烘焙异常）: %s (%s)" % (name, e))
            ob = None
        if ob is None:
            print("[prop] 跳过（库中无此件或签名不符）: " + name)
            continue
        c = bake_card(ob, cam, name)
        cards.append(c)
        print("[prop] %-18s %4dx%-5d units=(%.0f,%.0f) anchor=(%.1f,%.1f,%.1f) glow=%s"
              % (name, c["px"][0], c["px"][1], c["units"][0], c["units"][1],
                 c["anchor"][0], c["anchor"][1], c["anchor"][2],
                 ",".join(c["glow_mats"]) or "-"))
        me = ob.data
        bpy.data.objects.remove(ob, do_unlink=True)
        bpy.data.meshes.remove(me)

    if BAKE_ONLY:
        # 增量模式：合并写回（旧条目保留、同名覆盖、新卡追加）
        cards = merge_cards(cards)
        print("[prop] BAKE_ONLY=(%s) 合并后共 %d 条" % (",".join(BAKE_ONLY), len(cards)))
    with open(os.path.join(OUT_DIR, "props.json"), "w", encoding="utf-8") as f:
        json.dump(cards, f, ensure_ascii=False, indent=1)
    print("[prop] 共 %d 件 -> %s" % (len(cards), os.path.join(OUT_DIR, "props.json")))
    print("PROPS_OK")



if __name__ == "__main__":
    # 入口守卫：bake_outdoor.py（城郊树 / 城墙段）只读复用本文件的 setup_world / bake_card /
    # merge_cards，不该在 import 时就跑一轮全量道具烘焙。
    main()
