# -*- coding: utf-8 -*-
"""trees.py —— 程序化 3D 树建模（建筑管线·城郊原野 / 远林）。

树 = **真 3D 枝干骨架 + 叶簇卡**，在 Blender 里建模、走功能卡烘焙线出卡：
枝干由通用参数化树插件 Sapling Tree Gen（Weber–Penn；v1.2.0，GPL-3.0-or-later，Blender ≥ 5.2；
external/ 不入库，缺了先跑 `python tools/blender_buildings/fetch_sapling.py` 按钉死的 sha256 拉到
`external/sapling-tree-gen/`。它只是建模期工具——进游戏的是烘出来的卡图）
生成；叶子是插件沿枝梢摆的一张张叶簇卡，换成本管线的树冠叶卡材质
（`materials.py` 的 `leaf_card`，按树种调色）；枝干换管线的树皮材质（`bark`）。
所以树和城里的楼出自同一套材质、同一台相机、同一组日光，烘出来是一家的东西。

坐标与尺度：同管线口径 1 单位 = 1px、1 格 = 32。树高按格给；Sapling 的 `scale`
直接取树高的 px 数。**它的叶尺寸是绝对单位、不随 scale**——所以叶簇卡尺寸另给。

压平：Sapling 的一棵树是根对象（枝干扫掠走几何节点）+ 叶对象 + 枝条曲线源等多个对象；
`build_tree` 把它们压成**世界坐标下的单个网格对象**，交给烘焙线当一件普通道具处理。

跑法（样图：全部树种 × 两个种子排成两排）::

    "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
        -P tools/blender_buildings/trees.py

    TREES_H=560            出图每棵树的目标 px 高（默认 520 = 1x 下 16 格再放大看细节）
输出：stick-world/temp/bake/trees/probe.png
"""

import ast
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
TEMP = os.path.join(REPO, "stick-world", "temp")
#: 插件包的上一级目录（`import sapling_tree_gen`）
SAPLING_DIR = os.path.join(REPO, "external", "sapling-tree-gen")
if SAPLING_DIR not in sys.path:
    sys.path.insert(0, SAPLING_DIR)

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import buildings as B  # noqa: E402  （Builder / measure / cam_axes）
import materials as MATS  # noqa: E402  （bark / leaf_card）

OUT_ROOT = os.path.join(TEMP, "bake", "trees")
CELL = 32.0                      # 1 格 = 32px

# ---------------------------------------------------------------- 树种表
#: 树种 = Sapling 内置预设（定枝干习性）+ 树高（格）+ 叶簇卡调色 + 覆盖参数。
#: tint 乘在 leaf_card 的绿系叶色上（线性值）——叶卡的明暗层次照搬，只换色相：
#:   红（红枫） / 蓝紫（参考视频里的紫叶树）/ 金（金叶） / 绿（原色不乘）
#: `over` 里与叶有关的键：
#:   leafShape=rect    每片叶 = 一张四边形叶簇卡（UV 铺满一张叶卡贴图）
#:   leafScale         叶簇卡高（px）——leaf_card 的 1 UV = 1 格，给 32 即 1:1 贴图尺度
#:   leafScaleX        叶簇卡宽高比（贴图按同比裁窄，叶子不变形）
#:   leaves            每根枝梢的叶簇卡数；leafDist 见 Sapling 说明（nearest/biclost/random）
SPECIES = {
    # 红枫：独干 + 大冠（参考视频里的红枫：干高、冠宽、层叠）
    "maple": dict(preset="japanese_maple", h=13.0, tint=(5.0, 0.28, 0.45),
                  over=dict(baseSplits=0, baseSize=0.5, leaves=5, leafScale=46.0,
                            leafScaleX=0.85)),
    "oak": dict(preset="black_oak", h=14.0, tint=(1.0, 1.0, 1.0),
                over=dict(leaves=6, leafScale=44.0, leafScaleX=0.9)),
    # 蓝紫叶：垂枝（参考视频里的紫叶树：枝条下垂、叶幕成帘）
    "violet": dict(preset="weeping_willow", h=12.5, tint=(1.2, 0.63, 9.4),
                   over=dict(leaves=6, leafScale=44.0, leafScaleX=0.8)),
    "gold": dict(preset="quaking_aspen", h=13.5, tint=(6.1, 1.9, 0.73),
                 over=dict(leaves=6, leafScale=44.0, leafScaleX=0.8)),
    "pine": dict(preset="monterey_pine", h=16.0, tint=(0.55, 0.9, 0.7),
                 over=dict(leaves=8, leafScale=34.0, leafScaleX=0.7)),
}


def _log(*a):
    print("[trees]", *a)
    sys.stdout.flush()


def preset_values(name):
    """内置预设的设置字典（预设文件 = 一段 Python 字典字面量，注释行跳过）。"""
    path = os.path.join(SAPLING_DIR, "sapling_tree_gen", "presets", name + ".py")
    body = "\n".join(l for l in open(path, encoding="utf-8").read().splitlines()
                     if not l.lstrip().startswith("#"))
    return ast.literal_eval(body.strip())


# ---------------------------------------------------------------- 材质
_LEAF_MATS = {}


def leaf_material(spec, key):
    """树种的叶簇卡材质：leaf_card 调色实例。逐像素随机透明（DITHERED）——
    上千张小卡互相压叠，混合模式的逐面排序会出错，随机透明按深度走、投影也成立。"""
    hit = _LEAF_MATS.get(key)
    if hit is not None and _alive(hit):
        return hit
    m = MATS.mat_leaf_card(tint=tuple(spec["tint"]), name="leaf_card_" + key)
    for attr, val in (("surface_render_method", "DITHERED"),
                      ("use_transparent_shadow", True), ("use_backface_culling", False)):
        try:
            setattr(m, attr, val)
        except Exception:
            pass
    _LEAF_MATS[key] = m
    return m


def _alive(m):
    try:
        return m.name is not None
    except ReferenceError:
        return False


def reset_materials():
    """换场景（read_factory_settings）后调：管线材质缓存与这里的叶材质引用一并作废。"""
    MATS.reset_cache()
    _LEAF_MATS.clear()


def resolve_materials():
    """让 buildings 装配层的材质名解析走本库（ siege_assets / bake_export 同款）。"""
    B.set_material_resolver(MATS.get)


# ---------------------------------------------------------------- 生成
def tree_settings(species, seed=0):
    """某个树种某个种子的完整 Sapling 设置。"""
    spec = SPECIES[species]
    values = preset_values(spec["preset"])
    values["seed"] = int(seed)
    values["scale"] = spec["h"] * CELL
    values["scaleV"] = 0.0
    values["scaleV0"] = 0.0
    values["useRig"] = False                 # 不要骨架 / 风动：出卡是静态图
    values["windAnim"] = False
    values["makeMesh"] = False
    values["leafMaterial"] = False           # 叶材质由本模块给（调色叶卡）
    values.setdefault("leafDupliObj", "")    # 场景绑定项，预设里不带
    values["leafShape"] = "rect"
    over = dict(spec.get("over", {}))
    if "leafScale" not in over:
        # 叶尺寸不随 scale：没有显式给叶簇卡尺寸时，按预设叶型等比放大
        k = values["scale"] / float(preset_values(spec["preset"])["scale"])
        over["leafScale"] = float(values["leafScale"]) * k
    values.update(over)
    return values


def _grow(values):
    """让 Sapling 长一棵树（原位、落在场景根集合）。返回它建的全部对象。"""
    try:
        import sapling_tree_gen  # noqa: F401  只为在缺插件时给出可操作的报错
    except ImportError:
        raise SystemExit(
            "[trees] 缺树生成插件：先跑 python tools/blender_buildings/fetch_sapling.py "
            "（拉 Sapling Tree Gen 到 external/sapling-tree-gen/）")
    from sapling_tree_gen.service.trees import MakeRequest, TreeService
    from sapling_tree_gen.settings import TreeSettings
    before = set(bpy.data.objects)
    svc = TreeService(bpy.context, [], [])
    svc.make(MakeRequest(TreeSettings(values), ""))
    bpy.context.view_layer.update()
    return [o for o in bpy.data.objects if o not in before]


def _flatten(objs, name):
    """多个部件对象（含几何节点/修改器的结果）→ 世界坐标下的单个网格对象。"""
    dg = bpy.context.evaluated_depsgraph_get()
    bm = bmesh.new()
    mats = []
    nverts = 0
    for ob in objs:
        if ob.type not in ("MESH", "CURVE", "CURVES", "SURFACE", "FONT"):
            continue
        ev = ob.evaluated_get(dg)
        try:
            me = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
        except Exception:
            me = None
        if me is None or len(me.polygons) == 0:
            if me is not None:
                bpy.data.meshes.remove(me)
            continue
        me.transform(ob.matrix_world)
        remap = {}
        for i, m in enumerate(me.materials):
            key = m.name if m is not None else ""
            if key not in [x.name if x is not None else "" for x in mats]:
                mats.append(m)
            remap[i] = [x.name if x is not None else "" for x in mats].index(key)
        for p in me.polygons:
            p.material_index = remap.get(p.material_index, 0)
        nverts += len(me.vertices)
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    out_mesh = bpy.data.meshes.new(name)
    bm.to_mesh(out_mesh)
    bm.free()
    for m in mats:
        out_mesh.materials.append(m)
    out = bpy.data.objects.new(name, out_mesh)
    bpy.context.scene.collection.objects.link(out)
    _log("%s 压平：%d 顶点，材质 %s" % (name, nverts, [m.name for m in mats if m]))
    return out


def _remove(objs):
    for ob in objs:
        try:
            data = ob.data
            bpy.data.objects.remove(ob, do_unlink=True)
            if data is not None and data.users == 0:
                if isinstance(data, bpy.types.Mesh):
                    bpy.data.meshes.remove(data)
                elif isinstance(data, bpy.types.Curves):
                    bpy.data.curves.remove(data)
                elif isinstance(data, bpy.types.Curve):
                    bpy.data.curves.remove(data)
        except Exception:
            pass


def build_tree(species, seed=0, name=None):
    """建一棵树 → 单个网格对象（原点在树根落地处，z 向上）。槽位：[树皮, 叶簇卡]。"""
    spec = SPECIES[species]
    values = tree_settings(species, seed)
    objs = _grow(values)
    leaf = leaf_material(spec, species)
    bark = MATS.get("bark")
    for ob in objs:
        if ob.parent is not None and ob.type == "MESH":      # 叶对象挂在根对象下
            ob.data.materials.clear()
            ob.data.materials.append(leaf)
    root = next((o for o in objs if o.parent is None), None)
    if root is not None:
        # 枝干扫掠的材质是根对象几何节点修改器的输入
        from sapling_tree_gen.build.node_groups import SharedNodeGroup
        for mod in root.modifiers:
            if mod.type == "NODES":
                try:
                    SharedNodeGroup.set_input(mod, "Material", bark)
                except Exception as exc:
                    _log("树皮材质挂载跳过:", exc)
    name = name or ("tree_%s_s%d" % (species, seed))
    out = _flatten(objs, name)
    _remove(objs)
    return out


# ================================================================ 样图
YAW, TILT = 0.0, 26.0


def _setup_engine():
    import bake_export as BE
    sc = bpy.context.scene
    BE._setup_engine(sc)
    sc.render.film_transparent = False
    for attr, val in (("taa_render_samples", 48), ("use_gtao", True)):
        try:
            setattr(sc.eevee, attr, val)
        except Exception:
            pass
    return BE


def _setup_world():
    """与功能卡烘焙线 bake_props.setup_world 同口径（不自创）。"""
    sc = bpy.context.scene
    w = bpy.data.worlds.new("W")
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
        return ob

    sun("key", 3.3, (40, 0, -38))
    sun("fill", 0.15, (55, 0, 128), 20.0, (0.85, 0.90, 1.0))


def _probe():
    import bake_export as BE
    BE.TILT = TILT
    bpy.ops.wm.read_factory_settings(use_empty=True)
    resolve_materials()
    reset_materials()
    _setup_world()
    _setup_engine()
    over_json = os.environ.get("TREES_OVER", "")
    if over_json:
        import json
        for k, v in json.loads(over_json).items():
            SPECIES[k].update(v)
    seeds = [int(s) for s in os.environ.get("TREES_SEEDS", "0,1").split(",") if s.strip()]
    names = [s for s in os.environ.get("TREES_ONLY", "").split(",") if s.strip()] or list(SPECIES)
    objs = []
    x = 0.0
    for seed in seeds:
        row = []
        for sp in names:
            ob = build_tree(sp, seed, name="probe_%s_s%d" % (sp, seed))
            lo, hi = _bbox([ob])
            wpx = hi.x - lo.x
            ob.location = (x - (lo.x + hi.x) * 0.5, 0.0, -lo.z)
            _log("%-7s seed=%d 宽 %.1f 格 × 高 %.1f 格" % (sp, seed, wpx / CELL, (hi.z - lo.z) / CELL))
            row.append(ob)
            x += wpx + 200.0
        objs += row
    # 第二排往纵深退，免得前后排的落影叠在一起
    half = len(objs) // max(1, len(seeds))
    for i, ob in enumerate(objs):
        if i >= half:
            ob.location.y -= 900.0
    gm = bpy.data.materials.new("probe_ground")
    gm.use_nodes = True
    for node in gm.node_tree.nodes:
        if node.type == "BSDF_PRINCIPLED":
            node.inputs["Base Color"].default_value = (0.16, 0.26, 0.09, 1.0)
            node.inputs["Roughness"].default_value = 1.0
    bpy.ops.mesh.primitive_plane_add(size=12000.0, location=(x * 0.5 - 100.0, -450.0, -1.0))
    bpy.context.active_object.data.materials.append(gm)

    cam = BE._camera()
    right, up = B.cam_axes(YAW, TILT)
    bpy.context.view_layer.update()
    pts = []
    for p in _points(objs):
        pts.append(p)
    us = [p.dot(right) for p in pts]
    vs = [p.dot(up) for p in pts]
    fr = (math.floor(min(us) - 40.0), math.ceil(max(us) + 40.0),
          math.floor(min(vs) - 70.0), math.ceil(max(vs) + 30.0))
    target_h = float(os.environ.get("TREES_H", "560"))
    ppu = min(2.0, max(0.25, target_h / float(fr[3] - fr[2])))
    os.makedirs(OUT_ROOT, exist_ok=True)
    BE._place(cam, fr, ppu)
    out = os.path.join(OUT_ROOT, "probe.png")
    BE._shoot(out)
    _log("样图 → %s" % out)
    print("TREES_OK")


def _bbox(objs):
    lo = [1e9, 1e9, 1e9]
    hi = [-1e9, -1e9, -1e9]
    for p in _points(objs):
        for i in range(3):
            lo[i] = min(lo[i], p[i])
            hi[i] = max(hi[i], p[i])
    return Vector(lo), Vector(hi)


def _points(objs):
    out = []
    for ob in objs:
        mw = ob.matrix_world
        for c in ob.bound_box:
            out.append(mw @ Vector(c))
    return out


if __name__ == "__main__":
    _probe()
