# -*- coding: utf-8 -*-
"""母题库注册表（11-构筑谱系 §4.2：游戏内元素 + 可爱元素，可爱优先于庄重）。

每个母题 = 一个 build 函数（用 helpers 摆基本体）+ 元数据。三份消费者：
  - gen_motifs.py（Blender 内）：调 build() 渲染双 pass 到 <仓库根>/temp/
  - compose_icon_small_ui.py（系统 Python）：读元数据（tag/label/fake/name）进 TAGS
  - 未来 Godot 接入：按 name 取 temp/icons/<name>_<size>.png

建模纪律（v9 教训，必须遵守）：
  - 锥体禁用（极点棱纹）——仅允许 4 棱「刻意棱面」用法（帐篷/塔顶，不平滑着色）
  - 圆柱禁整体细分（桶形），只 BEVEL 边缘；球体要细分
  - 每对象恰好 1 个材质槽（shade pass 原位替换，避开 materials.clear() 钳零坑）
  - pid 存在对象自定义属性 ["pid"]，ID pass 按它取 ID_COLORS
  - 部件间重叠无妨（渲染近者胜），局部细节宁大勿小（64px 可读性优先）

色带家族（pid → cel 家族，与 compose RAMPS 对齐）：
  0红→深灰金属 1绿→中灰金属 2蓝→亮灰金属 3黄→木棕 4品红→红
  5青→叶绿 6白→米白 7黑→墨炭 8橙→金 9藏青→蓝
注：pid 0/1/2 在 ≥128px 被旧「三面锁档」逻辑压成单档（锤/基本体既有语言），
新母题默认不受影响（FACE_LOCK 只圈旧 7 tag），需要灰色金属仍可用 0/1/2。
"""
import math

# ── 元数据 ──────────────────────────────────────────────────────────────────
MOTIFS = []


def motif(tag, label, fake=None, az=32, el=22, key_e=4.5, margin=1.06, classic=False):
    def deco(fn):
        MOTIFS.append({"tag": "mot_" + tag, "name": tag, "label": label,
                       "fake": fake, "az": az, "el": el, "key_e": key_e,
                       "margin": margin, "classic": classic, "build": fn})
        return fn
    return deco


# ── ID 色表（与 compose 的 IDS 列表顺序严格一致，索引即 pid）────────────────
ID_COLORS = [
    (1, 0, 0),        # 0 红 → 深灰金属
    (0, 1, 0),        # 1 绿 → 中灰金属
    (0, 0, 1),        # 2 蓝 → 亮灰金属
    (1, 1, 0),        # 3 黄 → 木棕
    (1, 0, 1),        # 4 品红 → 红
    (0, 1, 1),        # 5 青 → 叶绿
    (1, 1, 1),        # 6 白 → 米白
    (0, 0, 0),        # 7 黑 → 墨炭
    (1, 0.5, 0),      # 8 橙 → 金
    (0, 0.3, 1),      # 9 藏青 → 蓝
]


# ── 建模 helpers（全部 import bpy 延迟到 Blender 内调用）────────────────────
def _chaikin(pts, it=2, closed=True):
    for _ in range(it):
        out = []
        n = len(pts)
        for i in range(n if closed else n - 1):
            a, b = pts[i], pts[(i + 1) % n]
            out.append(tuple(0.75 * a[k] + 0.25 * b[k] for k in range(3)))
            out.append(tuple(0.25 * a[k] + 0.75 * b[k] for k in range(3)))
        if not closed:
            out = [pts[0]] + out + [pts[-1]]
        pts = out
    return pts


def _finish(ob, pid):
    import bpy
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.convert(target='MESH')
    ob = bpy.context.object
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    for p in ob.data.polygons:
        p.use_smooth = True
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def _base_mat(ob):
    import bpy
    if not ob.data.materials:
        ob.data.materials.append(bpy.data.materials.get('_mot_base')
                                 or bpy.data.materials.new('_mot_base'))


def box(size, loc=(0, 0, 0), rot=None, bev=0.05, bev_seg=3, pid=3, smooth=False):
    import bpy
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot or (0, 0, 0))
    ob = bpy.context.object
    ob.scale = size
    if bev:
        bv = ob.modifiers.new('bev', 'BEVEL')
        bv.width = bev
        bv.segments = bev_seg
    for p in ob.data.polygons:
        p.use_smooth = smooth
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def cyl(r, depth, loc=(0, 0, 0), rot=None, verts=48, bev=None, pid=3):
    import bpy
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, vertices=verts,
                                        location=loc, rotation=rot or (0, 0, 0))
    ob = bpy.context.object
    if bev:
        bv = ob.modifiers.new('bev', 'BEVEL')
        bv.width = bev
        bv.segments = 3
        bv.limit_method = 'ANGLE'
        bv.angle_limit = math.radians(40)
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def ring(R, r, depth, loc=(0, 0, 0), rot=None, verts=48, pid=2):
    """环形平板（中心物理镂空）：外半径 R、内半径 r、厚 depth。孔是真几何
    孔洞——穿透，非深色贴片伪装。recalc_face_normals 保证法线朝外（烘色
    依赖面法线点乘光向）。"""
    import bpy, bmesh
    from mathutils import Euler
    me = bpy.data.meshes.new('ring')
    vs, fs = [], []
    for i in range(verts):        # 底圈：外/内
        a = 2 * math.pi * i / verts
        vs.append((R * math.cos(a), R * math.sin(a), -depth / 2))
    for i in range(verts):        # 底圈：内
        a = 2 * math.pi * i / verts
        vs.append((r * math.cos(a), r * math.sin(a), -depth / 2))
    for i in range(verts):        # 顶圈：外/内
        a = 2 * math.pi * i / verts
        vs.append((R * math.cos(a), R * math.sin(a), depth / 2))
    for i in range(verts):        # 顶圈：内
        a = 2 * math.pi * i / verts
        vs.append((r * math.cos(a), r * math.sin(a), depth / 2))
    v2 = verts * 2
    for i in range(verts):
        j = (i + 1) % verts
        fs.append((i, j, verts + j, verts + i))                          # 底环带
        fs.append((2 * verts + i, 2 * verts + j, 3 * verts + j, 3 * verts + i))  # 顶环带
        fs.append((i, 2 * verts + i, 2 * verts + j, j))                  # 外壁
        fs.append((verts + i, 3 * verts + i, 3 * verts + j, verts + j))  # 内壁
    me.from_pydata(vs, [], fs)
    me.validate()
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.update()
    ob = bpy.data.objects.new('ring', me)
    # data.objects.new 产生的是游离对象，必须手动 link 进场景（bpy.ops 系列
    # 原语会自动 link，此处没有 op，漏 link 则 mesh 存在但永不进渲染/ID pass）
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    if rot:
        ob.rotation_euler = Euler(rot, 'XYZ')
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def sph(r, loc=(0, 0, 0), segs=(64, 40), pid=3, scale=None, rot=None):
    import bpy
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, segments=segs[0], ring_count=segs[1],
                                         location=loc, rotation=rot or (0, 0, 0))
    ob = bpy.context.object
    if scale:
        ob.scale = scale
    for p in ob.data.polygons:
        p.use_smooth = True
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def cap(r, depth, loc=(0, 0, 0), rot=None, pid=3):
    """胶囊体；5.2 无 capsule 原语（属性存在但未注册，调用才报错）→ 圆柱+双球退化，
    端球沿旋转后的局部 Z 轴偏移"""
    import bpy
    from mathutils import Euler, Vector
    ob = None
    if hasattr(bpy.ops.mesh, 'primitive_capsule_add'):
        try:
            bpy.ops.mesh.primitive_capsule_add(radius=r, depth=depth, location=loc,
                                               rotation=rot or (0, 0, 0))
            ob = bpy.context.object
        except Exception:
            ob = None
    if ob is None:
        d = Euler(rot or (0, 0, 0), 'XYZ').to_matrix() @ Vector((0, 0, 1))
        cyl(r, depth, loc, rot, pid=pid)
        ob = bpy.context.object
        for s in (1, -1):
            off = d * (depth / 2 + r * 0.55) * s
            sph(r, (loc[0] + off.x, loc[1] + off.y, loc[2] + off.z), pid=pid)
    for p in ob.data.polygons:
        p.use_smooth = True
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def tor(R, r, loc=(0, 0, 0), rot=None, pid=3):
    import bpy
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r,
                                     major_segments=64, minor_segments=32,
                                     location=loc, rotation=rot or (0, 0, 0))
    ob = bpy.context.object
    for p in ob.data.polygons:
        p.use_smooth = True
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def tube(pts, radius=0.07, pid=3, chaikin=2, closed=False, loc=(0, 0, 0), rot=None):
    """折线→Chaikin 光顺→圆管（连续曲线，C¹）；pts 为 (x,y,z) 三元组"""
    import bpy
    if chaikin:
        pts = _chaikin(pts, chaikin, closed)
    cu = bpy.data.curves.new('tube', 'CURVE')
    spl = cu.splines.new('POLY')
    spl.points.add(len(pts) - 1)
    for i, p in enumerate(pts):
        spl.points[i].co = (p[0], p[1], p[2], 1.0)
    spl.use_cyclic_u = closed
    cu.bevel_depth = radius
    if hasattr(cu, 'use_fill_caps'):        # 5.2 改名
        cu.use_fill_caps = True
    else:
        cu.fill_caps = True
    ob = bpy.data.objects.new('tube', cu)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = rot or (0, 0, 0)
    return _finish(ob, pid)


def heart_mesh(scale=1.0, loc=(0, 0, 0), pid=4, extrude=0.28, bevel=0.085, lift=0.15):
    """心形（连续曲线处处 C¹，鞍部可折角）——v9 验证过的轮廓，此处缩放复用。
    默认厚枕形（创始人 2026-09-08 二轮反馈：爱心/气球立体感不足要更鼓）"""
    import bpy
    base = [
        (0.00, 0.42), (-0.20, 0.70), (-0.52, 0.86), (-0.84, 0.72),
        (-1.00, 0.36), (-0.94, 0.00), (-0.70, -0.42), (-0.36, -0.72),
        (0.00, -0.98),
        (0.36, -0.72), (0.70, -0.42), (0.94, 0.00), (1.00, 0.36),
        (0.84, 0.72), (0.52, 0.86), (0.20, 0.70),
    ]
    for _ in range(3):
        out = []
        n = len(base)
        for i in range(n):
            a, b = base[i], base[(i + 1) % n]
            out.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
            out.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
        base = out
    cu = bpy.data.curves.new('heart', 'CURVE')
    spl = cu.splines.new('POLY')
    spl.points.add(len(base) - 1)
    for i, (x, y) in enumerate(base):
        spl.points[i].co = (x * scale, (y * scale + lift), 0.0, 1.0)
    spl.use_cyclic_u = True
    cu.extrude = extrude
    cu.bevel_depth = bevel
    cu.fill_mode = 'BOTH'
    ob = bpy.data.objects.new('Heart', cu)
    bpy.context.scene.collection.objects.link(ob)
    ob = _finish(ob, pid)
    ob.rotation_euler = (math.radians(90), 0, 0)
    ob.location = loc
    return ob


def pyramid(size, depth, loc=(0, 0, 0), pid=6):
    """刻意棱面四棱锥（帐篷/塔顶）——禁锥体纪律的许可例外：4 棱不平滑无极点棱纹"""
    import bpy
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=size, radius2=0.0,
                                    depth=depth, location=loc)
    ob = bpy.context.object
    ob.rotation_euler = (0, 0, math.radians(45))
    for p in ob.data.polygons:
        p.use_smooth = False
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def crystal(r, h_body, h_tip, loc=(0, 0, 0), rot=None, pid=9):
    """四棱水晶 = 四棱柱 + 四棱尖（flat 刻面，柱轴沿局部 Z）。矿石专用：
    创始人 2026-09-08 定向不做石头嵌晶、直接做水晶形；4 棱面大，64px 棱面可读
    （6 棱太密糊成圆柱观感）"""
    import bpy
    from mathutils import Euler, Vector
    ax = Euler(rot or (0, 0, 0), 'XYZ').to_matrix() @ Vector((0, 0, 1))
    cyl(r, h_body, loc, rot, verts=4, pid=pid)
    c = loc[0] + ax.x * (h_body + h_tip) / 2, loc[1] + ax.y * (h_body + h_tip) / 2, \
        loc[2] + ax.z * (h_body + h_tip) / 2
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=r, radius2=0.0,
                                    depth=h_tip, location=c, rotation=rot or (0, 0, 0))
    ob = bpy.context.object
    for p in ob.data.polygons:
        p.use_smooth = False
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def frustum(bw, bd, tw, td, h, loc=(0, 0, 0), rot=None, pid=3, bev=0.0):
    """四棱台：下底面 bw×bd、上底面 tw×td（各自居中，可错宽错厚）、高 h 沿局部 Z。
    铁锭的斜壁、木瓦的梯形片、手推车斗这类"上宽下窄"件用它——锥体纪律的许可用法
    （4 棱平面刻意棱面，不平滑）。bev>0 时加一道倒角修改器（_finish 的 convert 会应用）。"""
    import bpy
    from mathutils import Euler
    hz = h * 0.5
    vs = [(-bw / 2, -bd / 2, -hz), (bw / 2, -bd / 2, -hz),
          (bw / 2, bd / 2, -hz), (-bw / 2, bd / 2, -hz),
          (-tw / 2, -td / 2, hz), (tw / 2, -td / 2, hz),
          (tw / 2, td / 2, hz), (-tw / 2, td / 2, hz)]
    fs = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    me = bpy.data.meshes.new('frustum')
    me.from_pydata(vs, [], fs)
    me.validate()
    ob = bpy.data.objects.new('frustum', me)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    if rot:
        ob.rotation_euler = Euler(rot, 'XYZ')
    if bev:
        bv = ob.modifiers.new('bev', 'BEVEL')
        bv.width = bev
        bv.segments = 2
    ob = _finish(ob, pid)
    for p in ob.data.polygons:
        p.use_smooth = False
    return ob


def blade(a, h, loc=(0, 0, 0), rot=(0, 0, 0), flat=0.32, pid=2):
    """四棱扁叶（矛头/箭头/枪尖）：底宽 2a、高 h 沿局部 Z、Y 向压薄到 flat 倍。
    锥体纪律的 4 棱刻意棱面用法；不旋 45°——底面四顶点落在 ±X/±Y，正是菱形剑身截面"""
    import bpy
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=a, radius2=0.0, depth=h,
                                    location=loc, rotation=rot)
    ob = bpy.context.object
    ob.scale = (1.0, flat, 1.0)
    for p in ob.data.polygons:
        p.use_smooth = False
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def drop_mesh(scale=1.0, loc=(0, 0, 0), pid=4, extrude=0.22, bevel=0.065):
    """水滴/火舌形实心挤出（圆底 + 收尖，连续曲线同 heart_mesh 范式）。
    篝火专用：椭球火焰被创始人判"像鸡蛋"，水滴轮廓才是火的语言"""
    import bpy
    base = [
        (0.06, 0.98), (0.10, 0.86), (0.17, 0.71), (0.27, 0.52), (0.34, 0.26),
        (0.30, 0.02), (0.16, -0.12), (0.0, -0.16), (-0.16, -0.12), (-0.30, 0.02),
        (-0.34, 0.26), (-0.27, 0.52), (-0.17, 0.71), (-0.10, 0.86),
    ]
    for _ in range(2):
        out = []
        n = len(base)
        for i in range(n):
            a, b = base[i], base[(i + 1) % n]
            out.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
            out.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
        base = out
    cu = bpy.data.curves.new('drop', 'CURVE')
    spl = cu.splines.new('POLY')
    spl.points.add(len(base) - 1)
    for i, (x, y) in enumerate(base):
        spl.points[i].co = (x * scale, y * scale, 0.0, 1.0)
    spl.use_cyclic_u = True
    cu.extrude = extrude * scale
    cu.bevel_depth = bevel * scale
    cu.fill_mode = 'BOTH'
    ob = bpy.data.objects.new('Drop', cu)
    bpy.context.scene.collection.objects.link(ob)
    ob = _finish(ob, pid)
    ob.rotation_euler = (math.radians(90), 0, 0)
    ob.location = loc
    return ob


def _lathe(prof, pid=6):
    """轮廓半边绕 Z 旋转成型=瓶身内芯（直出 pid 色带）"""
    import bpy
    me = bpy.data.meshes.new('lathe_body')
    me.from_pydata([(x, 0, z) for x, z in prof],
                   [(i, i + 1) for i in range(len(prof) - 1)], [])
    ob = bpy.data.objects.new('lathe_body', me)
    bpy.context.scene.collection.objects.link(ob)
    spin = ob.modifiers.new('spin', 'SCREW')
    spin.angle = math.radians(360)
    spin.steps = 48
    try:
        spin.use_smooth_shading = True
    except AttributeError:
        pass
    ob['pid'] = pid
    _base_mat(ob)
    return ob


# ── 元老迁移（原 gen_icon_v9 首批图标；锤子仍留 gen_icon_v9 回归套件）───────
def _heart_outline():
    """心形轮廓：16 点基形 + 三轮 2D Chaikin（与 gen_icon_v9 heart_outline 逐字一致）"""
    base = [
        (0.00, 0.42), (-0.20, 0.70), (-0.52, 0.86), (-0.84, 0.72),
        (-1.00, 0.36), (-0.94, 0.00), (-0.70, -0.42), (-0.36, -0.72),
        (0.00, -0.98),
        (0.36, -0.72), (0.70, -0.42), (0.94, 0.00), (1.00, 0.36),
        (0.84, 0.72), (0.52, 0.86), (0.20, 0.70),
    ]
    for _ in range(3):
        out = []
        n = len(base)
        for i in range(n):
            a, b = base[i], base[(i + 1) % n]
            out.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
            out.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
        base = out
    return base


@motif("heart", "爱心", az=38, el=22, key_e=5.0)
def _m_heart():
    # 曲线挤出枕形 + REMESH/SUBSURF/CAST 0.22 浅穹顶（气球感，剪影不动；
    # 强球化会把双叶/底尖磨圆成歪嘴桃子——见 v2 交接档 §九）
    import bpy
    pts = _heart_outline()
    cu = bpy.data.curves.new('heart', 'CURVE')
    spl = cu.splines.new('POLY')
    spl.points.add(len(pts) - 1)
    for i, (x, y) in enumerate(pts):
        spl.points[i].co = (x, y + 0.15, 0.0, 1.0)
    spl.use_cyclic_u = True
    cu.extrude = 0.34
    cu.bevel_depth = 0.10
    cu.fill_mode = 'BOTH'
    ob = bpy.data.objects.new('Heart', cu)
    bpy.context.scene.collection.objects.link(ob)
    ob = _finish(ob, 4)
    ob.rotation_euler = (math.radians(90), 0, 0)
    rm = ob.modifiers.new('remesh', 'REMESH')
    rm.mode = 'VOXEL'
    rm.voxel_size = 0.05
    ss = ob.modifiers.new('subdiv', 'SUBSURF')
    ss.levels = 1
    ss.render_levels = 3
    puff = ob.modifiers.new('puff', 'CAST')
    try:
        if puff.type != 'SPHERE':
            puff.type = 'SPHERE'   # 5.2 只读（默认即 SPHERE），旧版本可写
    except AttributeError:
        pass
    puff.factor = 0.22
    return ob


# ── 生产工具 ────────────────────────────────────────────────────────────────
@motif("pick", "十字镐")
def _m_pick():
    cyl(0.07, 1.15, (0, 0, 0), rot=(0, 0, math.radians(20)), pid=3)
    # 镐头=单根弯管贯穿柄顶（旧三块 box 左翼与中块不重叠=分离观感）
    tube([(-0.60, 0, 0.26), (-0.32, 0, 0.45), (0.02, 0, 0.53),
          (0.36, 0, 0.45), (0.62, 0, 0.22)], 0.075, pid=2, chaikin=2)


@motif("axe", "斧头")
def _m_axe():
    cyl(0.065, 1.15, (0, 0, 0.28), pid=3)
    # 斧刃=立三角棱柱。⚠️ 转正对镜头要 X90 后绕全局 Y 转（绕 Z 会把刃盘转侧立）
    cyl(0.33, 0.095, (0.30, 0, 0.60), rot=(math.radians(90), math.radians(-120), 0),
        verts=3, pid=2)
    box((0.16, 0.15, 0.26), (0.10, 0, 0.60), bev=0.03, pid=2)


@motif("saw", "木锯")
def _m_saw():
    # 木锯：粗亮锯身＋五枚大锯齿（四棱尖朝下）＋木 D 形握把——旧版锯身太窄、齿太小，
    # 20px 读成一条木条
    t = math.radians(-16)
    A = (math.cos(t), 0.0, -math.sin(t))          # 锯身长轴（水平向右略上扬）
    B = (math.sin(t), 0.0, math.cos(t))           # 屏面内垂直（向上）

    def P(u, v=0.0):
        return (A[0] * u + B[0] * v, 0.0, 0.54 + A[2] * u + B[2] * v)

    box((1.06, 0.075, 0.34), P(0.0), rot=(0, t, 0), bev=0.012, pid=2)          # 锯身
    for i in range(5):
        blade(0.095, 0.24, P(-0.40 + i * 0.20, -0.20), rot=(math.pi, t, 0),
              flat=0.55, pid=2)                                                # 锯齿（尖朝下）
    tor(0.165, 0.075, P(-0.68), rot=(math.radians(90), 0, 0), pid=3)           # D 形握把
    box((0.20, 0.11, 0.24), P(-0.56), rot=(0, t, 0), bev=0.02, pid=3)          # 握把颈


@motif("shovel", "铁锹")
def _m_shovel():
    cyl(0.06, 1.10, (0, 0, 0.40), pid=3)
    tor(0.13, 0.045, (0, 0, 1.00), rot=(math.radians(90), 0, 0), pid=3)   # D 形握把
    box((0.30, 0.10, 0.13), (0, 0, -0.02), pid=2)                          # 肩部
    box((0.46, 0.09, 0.52), (0, 0, -0.33), bev=0.05, pid=2)                # 方铲头（椭球=勺子观感）


@motif("handcart", "手推车")
def _m_handcart():
    # 手推车：上宽下窄的木斗＋两只大轮＋斜伸的推把＋斗里一袋货——"车"全靠两只大轮认，
    # 旧四只小轮＋扁箱读成一团棕色
    frustum(0.62, 0.50, 0.96, 0.68, 0.46, (0.10, 0, 0.62), pid=3, bev=0.03)    # 木斗
    for y in (-0.36, 0.36):
        cyl(0.31, 0.13, (-0.12, y, 0.34), rot=(math.radians(90), 0, 0), pid=7)  # 大轮
        cyl(0.10, 0.16, (-0.12, y, 0.34), rot=(math.radians(90), 0, 0), pid=2)  # 轮毂
    box((0.10, 0.86, 0.10), (-0.12, 0, 0.34), pid=7)                            # 轮轴
    tube([(0.34, 0, 0.54), (0.66, 0, 0.66), (0.88, 0, 0.54)], 0.055, pid=3)      # 推把
    sph(0.19, (0.06, 0, 0.92), scale=(1.3, 0.9, 0.72), pid=6)                   # 斗里的麻袋


@motif("anvil", "铁砧")
def _m_anvil():
    # 锻造/建造 UI：底座+台肩+砧身+角喙
    box((0.30, 0.30, 0.22), (0, 0, 0.11), pid=2)
    box((0.44, 0.36, 0.16), (0, 0, 0.30), pid=2)
    box((0.80, 0.30, 0.20), (0.02, 0, 0.52), bev=0.05, pid=2)
    sph(0.17, (0.52, 0, 0.52), scale=(1.25, 0.55, 0.6), pid=2)                  # 角喙


# ── 物流运输 ────────────────────────────────────────────────────────────────
@motif("boat", "小木船")
def _m_boat():
    # 帆船读法：椭圆船体+甲板+桅杆+三角帆（旧三盒拼接读不出"船"）
    sph(0.42, (0, 0, 0.26), scale=(1.6, 0.55, 0.5), pid=3)                      # 船体
    box((1.05, 0.42, 0.06), (0, 0, 0.47), pid=3)                                # 甲板
    cyl(0.035, 1.10, (0.02, 0, 0.98), pid=3)                                    # 桅杆
    cyl(0.52, 0.02, (0.35, -0.03, 1.10), rot=(math.radians(90), 0, math.radians(20)),
        verts=3, pid=6)                                                          # 三角帆
    sph(0.05, (0.02, 0, 1.56), pid=4)                                           # 桅顶旗


@motif("wagon", "货运板车")
def _m_wagon():
    box((1.15, 0.62, 0.24), (0, 0, 0.44), bev=0.06, pid=3)
    for x in (-0.38, 0.38):
        for y in (-0.34, 0.34):
            cyl(0.20, 0.07, (x, y, 0.20), rot=(math.radians(90), 0, 0), pid=7)  # 实心轮
    sph(0.20, (-0.16, 0, 0.70), scale=(1.15, 0.8, 0.85), pid=6)                 # 麻袋
    sph(0.19, (0.20, 0, 0.68), scale=(1.05, 0.75, 0.78), pid=8)                 # 货袋
    tube([(0.62, 0, 0.40), (1.00, 0, 0.26), (1.20, 0, 0.08)], 0.05, pid=3)


@motif("sack", "麻袋")
def _m_sack():
    # 布袋=球囊+程序化布褶（云噪声沿法线位移）。布料模拟在 64px 图标尺度
    # 三轮参数均不稳（压力/重力/碰撞平衡脆弱，曾塌饼/气球化），弃 sim 取
    # 等效观感；真布料留待专门美术 pass
    import bpy
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.46, segments=48, ring_count=32,
                                         location=(0, 0, 0.44))
    ob = bpy.context.object
    ob.scale = (1.0, 0.85, 1.0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    ss = ob.modifiers.new('subdiv', 'SUBSURF')
    ss.levels = 2
    ss.render_levels = 3
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    for v in bm.verts:
        ang = math.atan2(v.co.y, v.co.x)
        fold = abs(math.sin(ang * 3)) ** 0.6                    # 6 道竖褶
        decay = max(0.0, min(1.0, (v.co.z + 0.02) / 0.88))      # 自底向颈增强
        n = v.normal.copy()
        v.co += n * (fold * 0.05 * decay + 0.010 * math.sin(v.co.z * 38.0))
    bm.to_mesh(ob.data)
    bm.free()
    for p in ob.data.polygons:
        p.use_smooth = True
    _finish(ob, 6)
    cyl(0.14, 0.20, (0, 0, 0.93), pid=6)                                        # 扎口颈
    tor(0.145, 0.05, (0, 0, 1.01), rot=(math.radians(90), 0, 0), pid=5)         # 麻绳
    sph(0.11, (0, 0, 1.11), scale=(1, 0.85, 0.8), pid=6)                        # 顶结


@motif("barrel", "木桶")
def _m_barrel():
    # 矮胖桶+深色铁箍（旧细高+箍同色读成罐子）
    cyl(0.46, 0.72, (0, 0, 0.40), pid=3)
    tor(0.47, 0.05, (0, 0, 0.60), rot=(math.radians(90), 0, 0), pid=7)
    tor(0.47, 0.05, (0, 0, 0.20), rot=(math.radians(90), 0, 0), pid=7)
    cyl(0.36, 0.05, (0, 0, 0.78), pid=3)                                        # 顶盖


@motif("crate", "板条箱")
def _m_crate():
    # 竖板条+上下横框（旧单根斜条读成礼盒丝带）
    box((0.85, 0.85, 0.75), (0, 0, 0.40), bev=0.04, pid=3)
    for x in (-0.26, 0, 0.26):
        box((0.16, 0.06, 0.60), (x, -0.44, 0.40), pid=8)                        # 前脸竖板条
    box((0.92, 0.06, 0.10), (0, -0.44, 0.72), pid=8)
    box((0.92, 0.06, 0.10), (0, -0.44, 0.08), pid=8)


@motif("lantern", "提灯")
def _m_lantern():
    # 四柱笼式（旧实心灯室挡火）：内部火苗可见
    box((0.50, 0.50, 0.09), (0, 0, 0.10), bev=0.03, pid=2)
    for x in (-0.20, 0.20):
        for y in (-0.20, 0.20):
            box((0.06, 0.06, 0.55), (x, y, 0.42), pid=2)                        # 四角柱
    drop_mesh(0.42, (0, 0, 0.24), pid=4, extrude=0.09, bevel=0.03)              # 内焰
    box((0.54, 0.54, 0.09), (0, 0, 0.74), bev=0.03, pid=2)
    box((0.14, 0.14, 0.12), (0, 0, 0.83), bev=0.03, pid=2)
    tor(0.13, 0.04, (0, 0, 0.98), rot=(math.radians(90), 0, 0), pid=2)          # 提环


@motif("signpost", "路牌", fake=(0.10, 0.02, 0.18), classic=True)
def _m_signpost():
    cyl(0.06, 1.30, (0, 0, 0.65), pid=3)
    box((0.85, 0.07, 0.30), (0.05, 0, 0.98), rot=(0, math.radians(6), math.radians(4)), bev=0.04, pid=6)
    box((0.62, 0.07, 0.24), (-0.08, 0, 0.62), rot=(0, math.radians(-5), math.radians(-3)), bev=0.04, pid=6)
    sph(0.045, (0.30, -0.05, 0.98), pid=2)
    sph(0.045, (0.10, -0.05, 0.62), pid=2)


# ── 经济资源 ────────────────────────────────────────────────────────────────
@motif("bread", "面包")
def _m_bread():
    # 圆枕吐司（金皮）+顶弧三道斜割痕（深色）——面包图式直给
    cap(0.30, 0.78, (0, 0, 0.36), rot=(0, math.radians(90), math.radians(-12)), pid=8)
    sph(0.30, (-0.02, 0, 0.34), scale=(0.72, 1.35, 0.62), pid=8)                # 中段隆起
    for t in (-0.16, 0.0, 0.16):
        px = t * math.cos(math.radians(78))
        py = -t * math.sin(math.radians(78))
        box((0.06, 0.06, 0.20), (px, py, 0.63), rot=(0, math.radians(12), math.radians(78)), pid=3)


@motif("gold_coin", "金币")
def _m_gold_coin():
    # 单枚大金币微倾（读法最清晰）+内缘环+五角星浮雕；背后两枚薄边暗示钱堆
    cyl(0.44, 0.12, (0, 0, 0.44), rot=(math.radians(90), 0, math.radians(-10)), pid=8)
    tor(0.355, 0.028, (0, 0, 0.44), rot=(math.radians(90), 0, math.radians(-10)), pid=7)
    for z, ry, dx in ((0.30, math.radians(18), 0.10), (0.60, math.radians(6), -0.08)):
        cyl(0.42, 0.09, (dx, 0, z), rot=(math.radians(90), 0, ry), pid=8)
    pts = []
    for k in range(10):
        a = math.radians(90 + k * 36)
        r = 0.21 if k % 2 == 0 else 0.092
        pts.append((math.cos(a) * r, math.sin(a) * r, 0.065))
    tube(pts, 0.030, pid=6, chaikin=0, closed=True,
         loc=(0, 0, 0.44), rot=(math.radians(90), 0, math.radians(-10)))


@motif("ore", "矿石")
def _m_ore():
    # 水晶簇：4 棱刻面尖刺（旧晶柱太钝读成圆水滴）
    sph(0.32, (0, 0, 0.14), scale=(1.3, 0.9, 0.5), pid=1)                 # 低矮岩基
    crystal(0.145, 0.30, 0.58, (-0.05, 0.02, 0.42),
            rot=(math.radians(-5), math.radians(7), math.radians(8)), pid=9)
    crystal(0.115, 0.22, 0.46, (0.28, -0.05, 0.34),
            rot=(math.radians(24), math.radians(10), math.radians(-18)), pid=9)
    crystal(0.10, 0.18, 0.36, (-0.33, -0.06, 0.30),
            rot=(math.radians(-14), math.radians(-12), math.radians(26)), pid=5)


@motif("fish", "小鱼干")
def _m_fish():
    # 尾鳍小型化贴身（旧两片大斜板离体读成炸弹翼）
    sph(0.26, (0.0, 0, 0.42), scale=(1.45, 0.5, 0.7), rot=(0, 0, math.radians(-6)), pid=8)
    box((0.20, 0.035, 0.13), (-0.42, 0, 0.52), rot=(0, math.radians(30), math.radians(30)), pid=8)
    box((0.20, 0.035, 0.13), (-0.42, 0, 0.32), rot=(0, math.radians(-30), math.radians(-30)), pid=8)
    box((0.13, 0.035, 0.12), (0.04, 0, 0.62), rot=(0, math.radians(12), 0), pid=8)
    sph(0.035, (0.38, -0.10, 0.46), pid=7)


@motif("apple", "苹果")
def _m_apple():
    # 食物/农业 UI：红果+柄+叶+高光
    sph(0.44, (0, 0, 0.42), scale=(1.0, 0.92, 0.9), pid=4)
    cyl(0.04, 0.18, (0, 0, 0.86), rot=(0, math.radians(10), 0), pid=3)
    sph(0.11, (0.13, 0.03, 0.90), scale=(1.4, 0.35, 0.55), rot=(0, 0, math.radians(24)), pid=5)
    sph(0.05, (-0.15, -0.28, 0.62), pid=6)


@motif("wheat", "麦穗")
def _m_wheat():
    # 麦穗：穗粒加粗放大占满画幅、麦秆加粗、双层交错（旧的穗粒太细小，20px 只剩一个黄点）
    tube([(0, 0, 0), (0.01, 0, 0.50), (0.0, 0, 0.70)], 0.080, pid=5, chaikin=2)
    for i in range(4):
        z = 0.74 + i * 0.20
        s = 1 - i * 0.10
        cap(0.125 * s, 0.42, (0.140 * s, 0, z), rot=(0, math.radians(-40), 0), pid=8)
        cap(0.125 * s, 0.42, (-0.140 * s, 0, z + 0.09), rot=(0, math.radians(40), 0), pid=8)
    cap(0.090, 0.32, (0, 0, 1.62), rot=(0, math.radians(90), 0), pid=8)         # 顶粒
    sph(0.30, (0.36, 0, 0.24), scale=(0.80, 0.10, 0.34), rot=(0, 0, math.radians(50)), pid=5)
    sph(0.30, (-0.36, 0, 0.32), scale=(0.80, 0.10, 0.34), rot=(0, 0, math.radians(-50)), pid=5)


# ── 组织权力 ────────────────────────────────────────────────────────────────
@motif("seal", "印章", az=18, el=12, key_e=6.5)
def _m_seal():
    # 创始人 2026-09-08 定向：现代公章（红圆盘+柄），不要中式玉玺
    from mathutils import Euler, Vector
    tilt = math.radians(26)
    ax = Euler((tilt, 0, 0), 'XYZ').to_matrix() @ Vector((0, 0, 1))   # 章面法线
    cyl(0.46, 0.14, (0, 0, 0.10), rot=(tilt, 0, 0), pid=4)           # 红章盘（斜置露章面）
    off = ax * 0.30
    cyl(0.115, 0.42, (off.x, off.y, 0.10 + off.z), rot=(tilt, 0, 0), pid=3)  # 木柄沿法线
    off2 = ax * 0.56
    sph(0.16, (off2.x, off2.y, 0.10 + off2.z), scale=(1, 1, 0.8), pid=3)     # 顶帽


@motif("flag", "旗帜", az=24, el=14, key_e=6.0)
def _m_flag():
    # 旗面全部挂在杆右侧渐进旋转（旧对称分布飘到杆两侧像耳朵）
    cyl(0.045, 1.65, (0, 0, 0.82), pid=3)
    sph(0.07, (0, 0, 1.68), pid=8)
    for i, x in enumerate((0.16, 0.43, 0.70)):
        box((0.30, 0.05, 0.40), (x, 0.04 * i, 1.40 - abs(i - 1) * 0.03),
            rot=(0, math.radians(-4 + 12 * i), 0), pid=4)


@motif("scroll", "卷轴", az=24, el=12, key_e=6.0)
def _m_scroll():
    # 上下双卷轴（旧单杆像挂纸巾）+ 火漆印
    cyl(0.07, 1.02, (0, 0, 1.00), rot=(0, math.radians(90), 0), pid=8)
    cyl(0.16, 0.94, (0, 0, 1.00), rot=(0, math.radians(90), 0), pid=6)
    box((0.80, 0.05, 0.70), (0, 0, 0.58), pid=6)
    cyl(0.10, 0.90, (0, 0, 0.17), rot=(0, math.radians(90), 0), pid=6)          # 底卷
    cyl(0.045, 1.08, (0, 0, 1.00), rot=(0, math.radians(90), 0), pid=8)         # 轴芯出头
    cyl(0.045, 1.04, (0, 0, 0.17), rot=(0, math.radians(90), 0), pid=8)
    cyl(0.085, 0.05, (0.12, -0.05, 0.56), rot=(math.radians(90), 0, 0), pid=4)  # 火漆印


@motif("chair", "高背椅")
def _m_chair():
    # 板条背（旧整块背板+双金球读成墓碑眼睛）+ 金坐垫；
    # 背柱真落地（旧柱长只到座面，256px 复审发现后半悬空缺腿）
    box((0.66, 0.58, 0.10), (0, 0, 0.46), bev=0.03, pid=3)                      # 座面
    for x in (-0.28, 0.28):
        cyl(0.045, 1.48, (x, 0.24, 0.74), pid=3)                                # 背柱兼后腿（z 0..1.48 落地）
        cyl(0.05, 0.44, (x, -0.22, 0.22), pid=3)                                # 前腿
    for z in (0.80, 1.04, 1.28):
        box((0.58, 0.07, 0.10), (0, 0.24, z), pid=3)                            # 背板条×3
    box((0.54, 0.48, 0.09), (0, -0.02, 0.55), bev=0.04, pid=8)                  # 金坐垫
    sph(0.06, (0, 0.24, 1.52), pid=8)


@motif("whistle", "哨子")
def _m_whistle():
    # 裁判哨 45° 斜持：大圆腔（球缺口）+斜上吹嘴+珠芯+尾部指环，标志剪影
    sph(0.26, (0.02, 0, 0.40), pid=8)                                           # 圆腔主体
    box((0.30, 0.30, 0.15), (0.24, 0, 0.56), rot=(0, math.radians(-32), 0), bev=0.03, pid=8)  # 吹嘴（短）
    cyl(0.17, 0.06, (0.02, -0.26, 0.40), rot=(math.radians(90), 0, 0), pid=6)   # 前口面（白）
    sph(0.105, (0.02, -0.22, 0.40), pid=6)                                      # 珠芯（白）
    tor(0.10, 0.045, (-0.28, 0, 0.32), rot=(0, math.radians(90), 0), pid=3)     # 尾指环（棕）
    sph(0.05, (0.10, 0, 0.60), pid=7)                                           # 哨孔


@motif("crown", "王冠")
def _m_crown():
    # 直立冠环（旧环面朝镜头读成笑脸）：金环+上下箍沿+一圈尖+正面宝石
    cyl(0.44, 0.24, (0, 0, 0.32), pid=8)
    tor(0.44, 0.04, (0, 0, 0.44), rot=(math.radians(90), 0, 0), pid=8)
    tor(0.44, 0.04, (0, 0, 0.20), rot=(math.radians(90), 0, 0), pid=8)
    for a in (0, 60, 120, 180, 240, 300):
        r_ = math.radians(a)
        pyramid(0.085, 0.30, (math.cos(r_) * 0.36, math.sin(r_) * 0.36, 0.58), pid=8)
    sph(0.055, (0, -0.44, 0.32), pid=4)
    sph(0.05, (0.32, -0.31, 0.32), pid=9)


@motif("moneybag", "钱袋")
def _m_moneybag():
    # 经济/金库 UI：梨形袋身（双球叠）+宽口金币外露（圆球细颈读成手雷）
    sph(0.42, (0, 0, 0.30), scale=(1.1, 0.95, 0.9), pid=3)
    sph(0.33, (0, 0, 0.66), scale=(0.85, 0.75, 0.7), pid=3)                     # 袋肩收窄
    cyl(0.22, 0.14, (0, 0, 0.92), pid=3)                                        # 宽口
    cyl(0.13, 0.05, (0.06, -0.10, 0.96), rot=(math.radians(22), 0, 0), pid=8)   # 口沿金币
    sph(0.08, (-0.14, -0.06, 0.98), pid=8)


@motif("scale", "天平")
def _m_scale():
    # 交易/司法 UI：立柱天平+双盘砝码
    box((0.62, 0.30, 0.10), (0, 0, 0.06), bev=0.03, pid=3)
    cyl(0.05, 1.00, (0, 0, 0.58), pid=3)
    box((1.30, 0.06, 0.07), (0, 0, 1.10), pid=3)
    sph(0.06, (0, 0, 1.10), pid=8)
    for x in (-0.55, 0.55):
        tube([(x - 0.15, 0, 1.02), (x, 0, 0.84), (x + 0.15, 0, 1.02)], 0.02, pid=6, chaikin=1)
        cyl(0.20, 0.045, (x, 0, 0.76), rot=(math.radians(90), 0, 0), pid=8)
    sph(0.085, (-0.55, 0, 0.82), pid=4)                                         # 红砝码
    sph(0.07, (0.55, 0, 0.80), pid=9)


@motif("envelope", "信封")
def _m_envelope():
    # 情报/外交/信件 UI：立放信封+三角盖+火漆
    box((0.95, 0.06, 0.62), (0, 0, 0.30), pid=6)
    cyl(0.33, 0.03, (0, -0.045, 0.61), rot=(math.radians(90), 0, math.radians(-90)),
        verts=3, pid=6)                                                          # 封盖三角
    sph(0.06, (0, -0.07, 0.46), pid=4)                                          # 火漆


@motif("olive", "橄榄枝")
def _m_olive():
    # 和平/休战 UI：弯枝+对生叶（叶角更陡防"梯子"感）+果
    tube([(-0.55, 0, 0.10), (-0.10, 0, 0.42), (0.35, 0, 0.85), (0.62, 0, 1.25)], 0.04,
         pid=5, chaikin=2)
    for x, z in ((-0.28, 0.26), (0.0, 0.46), (0.24, 0.70), (0.44, 0.96)):
        sph(0.13, (x - 0.10, 0.03, z + 0.10), scale=(1.5, 0.26, 0.45),
            rot=(0, 0, math.radians(56)), pid=5)
        sph(0.12, (x + 0.10, -0.03, z - 0.04), scale=(1.4, 0.26, 0.45),
            rot=(0, 0, math.radians(56)), pid=6)
    sph(0.07, (0.60, 0, 1.16), pid=7)                                           # 橄榄果


@motif("keys", "钥匙串", fake=(0.10, 0.02, 0.18), classic=True)
def _m_keys():
    tor(0.28, 0.065, (0, 0, 0.85), rot=(math.radians(90), 0, 0), pid=8)
    tor(0.13, 0.05, (0.14, -0.04, 0.42), rot=(0, math.radians(90), 0), pid=2)
    box((0.11, 0.06, 0.44), (0.14, -0.04, 0.16), pid=2)
    box((0.15, 0.06, 0.08), (0.22, -0.04, 0.07), pid=2)
    box((0.12, 0.06, 0.08), (0.20, -0.04, 0.18), pid=2)
    tor(0.11, 0.045, (-0.20, 0.04, 0.52), rot=(math.radians(20), math.radians(90), math.radians(15)), pid=4)
    box((0.10, 0.06, 0.38), (-0.25, 0.05, 0.28), rot=(math.radians(20), 0, 0), pid=4)
    box((0.14, 0.06, 0.07), (-0.18, 0.03, 0.20), rot=(math.radians(20), 0, 0), pid=4)


@motif("ledger", "账本", az=20, el=10, key_e=6.0, fake=(0.10, 0.05, 0.38), classic=True)
def _m_ledger():
    box((0.82, 0.20, 1.02), (0, 0, 0.55), bev=0.05, pid=4)
    box((0.74, 0.14, 0.94), (0.03, -0.05, 0.55), pid=6)
    box((0.10, 0.24, 1.04), (-0.22, 0, 0.55), pid=8)



@motif("flask", "药瓶")
def _m_flask():
    # 透明瓶=轮廓曲线勾瓶壁（空心可见空气/药水；旧实心瓶读不出玻璃）
    prof = [(-0.10, 1.30), (-0.13, 1.10), (-0.17, 0.94), (-0.36, 0.80), (-0.45, 0.58),
            (-0.40, 0.30), (-0.22, 0.13), (0, 0.10), (0.22, 0.13), (0.40, 0.30),
            (0.45, 0.58), (0.36, 0.80), (0.17, 0.94), (0.13, 1.10), (0.10, 1.30)]
    _lathe([(x * 0.90, z) for x, z in prof if x <= 0 and z <= 0.88], pid=5)     # 药水内芯（液面 0.88 露颈）
    tube([(x, 0, z) for x, z in prof], 0.042, pid=6, chaikin=2)                 # 瓶壁描边
    cyl(0.075, 0.12, (0, 0, 1.33), pid=3)                                       # 软木塞
    sph(0.040, (-0.17, -0.26, 0.78), scale=(0.55, 0.45, 1.7), pid=6)            # 玻璃高光斜纹
    sph(0.030, (0.24, -0.26, 0.60), scale=(0.5, 0.4, 1.3), pid=6)               # 短纹
    sph(0.030, (0.10, 0.02, 0.50), pid=6)                                       # 气泡


@motif("erlenmeyer", "锥形瓶")
def _m_erlenmeyer():
    # 化工/科技 UI：三角烧瓶，同透明瓶语言
    prof = [(-0.09, 1.22), (-0.11, 1.02), (-0.18, 0.78), (-0.30, 0.50), (-0.40, 0.24),
            (-0.42, 0.14), (0, 0.11), (0.42, 0.14), (0.40, 0.24), (0.30, 0.50),
            (0.18, 0.78), (0.11, 1.02), (0.09, 1.22)]
    _lathe([(x * 0.90, z) for x, z in prof if x <= 0 and z <= 0.62], pid=9)     # 蓝试剂内芯（液面 0.62）
    tube([(x, 0, z) for x, z in prof], 0.040, pid=6, chaikin=2)                 # 瓶壁描边
    cyl(0.085, 0.10, (0, 0, 1.26), pid=6)                                       # 瓶口沿
    sph(0.038, (-0.13, -0.24, 0.62), scale=(0.55, 0.45, 1.5), pid=6)            # 玻璃高光斜纹
    sph(0.028, (0.20, -0.24, 0.48), scale=(0.5, 0.4, 1.2), pid=6)               # 短纹


@motif("testrack", "试管架")
def _m_testrack():
    # 三支试管（U 形轮廓管=透明）+ 木架，三色液体
    box((1.05, 0.30, 0.08), (0, 0, 0.06), bev=0.02, pid=3)                      # 底座
    box((1.05, 0.14, 0.10), (0, 0, 0.72), pid=3)                                # 上横梁
    for x in (-0.46, 0.46):
        box((0.08, 0.24, 0.70), (x, 0, 0.40), pid=3)                            # 立柱
    for x, c in ((-0.30, 4), (0.0, 5), (0.30, 8)):
        prof = [(x - 0.075, 0, 0.74), (x - 0.075, 0, 0.26), (x, 0, 0.16),
                (x + 0.075, 0, 0.26), (x + 0.075, 0, 0.74)]   # 顶端收进横梁（盖帽不外露）
        tube(prof, 0.026, pid=6, chaikin=2)
        cyl(0.058, 0.26, (x, 0, 0.32), pid=c)                                   # 液体柱


@motif("hourglass", "沙漏")
def _m_hourglass():
    # 时间/回合 UI：木框+玻璃轮廓+沙（下堆+流柱）
    cyl(0.36, 0.06, (0, 0, 0.92), pid=3)
    cyl(0.40, 0.07, (0, 0, 0.06), pid=3)
    for x in (-0.28, 0.28):
        cyl(0.035, 0.92, (x, 0, 0.48), pid=3)
    prof = [(-0.26, 0.88), (-0.19, 0.64), (-0.055, 0.50), (-0.24, 0.24), (-0.30, 0.12),
            (0, 0.10), (0.30, 0.12), (0.24, 0.24), (0.055, 0.50), (0.19, 0.64), (0.26, 0.88)]
    tube([(x, 0, z) for x, z in prof], 0.032, pid=6, chaikin=2)
    cyl(0.23, 0.11, (0, 0, 0.18), pid=8)                                        # 底沙
    pyramid(0.15, 0.11, (0, 0, 0.29), pid=8)                                    # 沙堆
    cyl(0.018, 0.30, (0, 0, 0.42), pid=8)                                       # 流沙柱


@motif("quill", "羽毛笔")
def _m_quill():
    # 羽=羽轴管+两侧斜羽枝（实心水滴读成勺/棒棒糖）
    tube([(-0.20, 0, 0.28), (-0.02, 0, 0.58), (0.18, 0, 0.92), (0.30, 0, 1.12)],
         0.028, pid=6, chaikin=2)                                               # 羽轴
    for i in range(6):
        t = i / 5
        px = -0.14 + t * 0.42
        pz = 0.42 + t * 0.62
        ln = 0.26 - t * 0.10
        sph(ln * 0.5, (px - ln * 0.30, 0, pz + 0.07), scale=(1.7, 0.10, 0.42),
            rot=(0, 0, math.radians(32)), pid=6)                                # 左羽枝
        sph(ln * 0.46, (px + ln * 0.28, 0, pz - 0.05), scale=(1.6, 0.10, 0.40),
            rot=(0, 0, math.radians(32)), pid=6)                                # 右羽枝
    cyl(0.02, 0.10, (-0.24, 0, 0.20), rot=(0, math.radians(-40), 0), pid=7)     # 笔尖
    cyl(0.11, 0.035, (-0.30, 0, 0.06), pid=9)                                   # 墨池


@motif("medkit", "医疗箱")
def _m_medkit():
    # 治疗/医疗 UI：白箱+绿十字（红十字为红十字保护标志，游戏内用绿十字）+提手
    box((0.85, 0.45, 0.62), (0, 0, 0.33), bev=0.06, pid=6)
    box((0.40, 0.06, 0.12), (0, -0.24, 0.38), pid=5)                            # 十字横
    box((0.12, 0.06, 0.38), (0, -0.24, 0.38), pid=5)                            # 十字竖
    tor(0.10, 0.03, (0, 0, 0.70), rot=(0, 0, 0), pid=3)                         # 提手


@motif("gear", "齿轮")
def _m_gear():
    # 盘面=环形平板（中心物理镂空，孔径=原轴毂区域）：轴毂/轴孔圆柱整体退役，
    # 只剩灰色轮盘+齿，中心真孔穿透（见背景，非深色贴片伪装）
    ring(0.52, 0.17, 0.22, (0, 0, 0.45), rot=(math.radians(90), 0, 0), pid=2)
    for i in range(8):
        a = math.radians(i * 45)
        box((0.20, 0.18, 0.16), (math.cos(a) * 0.60, 0, 0.45 + math.sin(a) * 0.60),
            rot=(0, -a, 0), pid=2)


@motif("books", "两本书", az=20, el=12, key_e=6.0)
def _m_books():
    # 书口白页右侧外露（旧白页顶面外露读成夹心蛋糕层）
    box((0.92, 0.66, 0.18), (0, 0, 0.10), bev=0.03, pid=4)                      # 红封面壳
    box((0.78, 0.52, 0.12), (0.08, 0, 0.11), pid=6)                             # 书口白页外露
    box((0.80, 0.56, 0.16), (0.02, 0.02, 0.30), rot=(0, 0, math.radians(12)),
        bev=0.03, pid=9)                                                        # 蓝封面斜叠
    box((0.68, 0.44, 0.10), (0.09, 0.02, 0.31), rot=(0, 0, math.radians(12)), pid=6)
    box((0.14, 0.34, 0.05), (-0.04, -0.06, 0.42), rot=(0, 0, math.radians(12)), pid=8)  # 书签带


@motif("magnifier", "放大镜")
def _m_magnifier():
    # 细环+淡蓝镜片+细长柄（旧粗环奶白镜片+粗柄读成平底锅）
    tor(0.40, 0.06, (0, 0, 0.72), rot=(math.radians(90), 0, 0), pid=2)
    cyl(0.37, 0.035, (0, 0, 0.72), rot=(math.radians(90), 0, 0), pid=9)         # 淡蓝镜片
    tube([(0.16, 0, 0.44), (0.32, 0, 0.22), (0.54, 0, -0.12)], 0.045, pid=3, chaikin=2)
    sph(0.05, (-0.13, -0.02, 0.86), pid=6)                                      # 镜面高光




@motif("telescope", "望远镜")
def _m_telescope():
    d = (math.cos(math.radians(28)), 0, math.sin(math.radians(28)))
    cyl(0.19, 0.52, (d[0] * -0.50, 0, 0.62 + d[2] * -0.50), rot=(0, math.radians(62), 0), pid=2)
    cyl(0.15, 0.50, (d[0] * 0.02, 0, 0.62 + d[2] * 0.02), rot=(0, math.radians(62), 0), pid=8)
    cyl(0.115, 0.46, (d[0] * 0.52, 0, 0.62 + d[2] * 0.52), rot=(0, math.radians(62), 0), pid=2)
    sph(0.10, (d[0] * -0.82, 0, 0.62 + d[2] * -0.82), pid=7)


# ── 战斗 ────────────────────────────────────────────────────────────────────
@motif("sword", "短剑")
def _m_sword():
    # 单剑斜放占满对角线：粗亮剑身＋大护手（深色）＋暖木柄＋金柄尾——旧双剑交叉在
    # 20px 上两条亮线拼成 V，读成倒过来的角尺；单剑＋深色护手才一眼是"剑"
    a = math.radians(-40)
    A = (math.sin(a), 0.0, math.cos(a))          # 剑轴（向右下→向左上）
    B = (math.cos(a), 0.0, -math.sin(a))         # 屏面内垂直剑轴

    def P(u, v=0.0):
        return (A[0] * u + B[0] * v, 0.0, A[2] * u + B[2] * v)

    box((0.32, 0.11, 0.92), P(0.52), rot=(0, a, 0), bev=0.015, pid=2)          # 剑身
    blade(0.16, 0.38, P(1.17), rot=(0, a, 0), flat=0.34, pid=2)                # 剑锋
    box((0.78, 0.17, 0.16), P(0.0), rot=(0, a, 0), bev=0.02, pid=7)            # 护手
    box((0.18, 0.15, 0.44), P(-0.32), rot=(0, a, 0), bev=0.03, pid=3)          # 剑柄（木）
    sph(0.135, P(-0.60), pid=8)                                                # 柄尾（金）


@motif("arrow", "箭矢")
def _m_arrow():
    # 三支箭捆在一起斜放：粗箭杆＋大箭头＋红尾羽（单支细箭在 20px 只是一根线）
    a = math.radians(28)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))
    for off, dl, y in ((-0.21, -0.10, 0.06), (0.21, -0.06, 0.06), (0.0, 0.08, -0.07)):
        L = 1.06 + dl
        cx = A[0] * dl * 0.5 + B[0] * off
        cz = 0.66 + A[2] * dl * 0.5 + B[2] * off
        cap(0.052, L, (cx, y, cz), rot=(0, a, 0), pid=3)                       # 箭杆

        def Q(u, v=0.0):
            return (A[0] * u + B[0] * (off + v), y, 0.66 + A[2] * u + B[2] * (off + v))

        blade(0.135, 0.36, Q(dl * 0.5 + L * 0.5 + 0.15), rot=(0, a, 0), flat=0.42, pid=2)
        fu = dl * 0.5 - L * 0.5 + 0.16
        sph(0.105, Q(fu), scale=(0.55, 0.45, 1.55), rot=(0, a, 0), pid=4)       # 尾羽 A
        sph(0.105, Q(fu, 0.055), scale=(0.55, 0.45, 1.55), rot=(0, a, 0), pid=4)  # 尾羽 B


@motif("spear", "长矛")
def _m_spear():
    # 薄叶刃+单道缠绳（旧双红环读成蛇缠）
    cyl(0.07, 1.55, (0, 0, 0.35), pid=3)
    sph(0.14, (0, 0, 1.30), scale=(0.55, 0.28, 1.9), pid=2)
    tor(0.08, 0.035, (0, 0, 1.04), rot=(math.radians(90), 0, 0), pid=3)


@motif("shield", "圆盾", az=20, el=10)
def _m_shield():
    # 正圆木盾：粗木纹竖条＋深色包边＋中央亮钢盔突＋铆钉（准圆＋盔突＋包边＝盾；
    # 旧鸢盾轮廓+红色片读成一颗红水滴）
    cyl(0.54, 0.18, (0, 0.02, 0), rot=(math.radians(90), 0, 0), pid=3)         # 盾面
    for i in range(4):                                                        # 木纹竖条
        box((0.22, 0.11, 0.96), (-0.33 + i * 0.22, -0.06, 0), bev=0.025, pid=3)
    tor(0.545, 0.065, (0, 0.0, 0), rot=(math.radians(90), 0, 0), pid=7)        # 包边
    sph(0.20, (0, -0.14, 0), scale=(1.0, 0.62, 1.0), pid=2)                    # 中央盔突
    for k in range(4):                                                        # 包边铆钉
        ang = math.radians(45 + k * 90)
        sph(0.052, (math.cos(ang) * 0.485, -0.10, math.sin(ang) * 0.485), pid=2)


@motif("bow", "弓箭")
def _m_bow():
    # 弓竖立（开口朝右）＋一支粗箭搭在弦上斜穿画面：弓臂加粗一倍、箭头尾羽放大
    # （旧细弓臂/细箭杆在 20px 只剩一个红色小点，靠颜色认）
    pts = []
    for i in range(13):
        a = math.radians(-84 + i * (168 / 12))
        pts.append((0.20 - math.cos(a) * 0.62, 0, 0.62 + math.sin(a) * 0.62))
    tube(pts, 0.125, pid=3, chaikin=2)                                         # 弓臂
    cyl(0.032, 1.18, (0.150, 0, 0.62), pid=6)                                  # 弦
    x0, z0, x1, z1, yA = -0.56, 0.14, 0.54, 1.06, 0.15
    dx, dz = x1 - x0, z1 - z0
    L = (dx * dx + dz * dz) ** 0.5
    ux, uz = dx / L, dz / L
    ang = math.atan2(dz, dx)

    def at(t):
        return (x0 + ux * t, yA, z0 + uz * t)

    p0, p1 = at(0.10), at(0.82)
    box((0.085, 0.085, 0.86), ((p0[0] + p1[0]) / 2, yA, (p0[2] + p1[2]) / 2),
        rot=(0, 0, ang), pid=3)                                                # 箭杆（木）
    blade(0.135, 0.34, at(1.00), rot=(0, math.pi / 2 - ang, 0),
          flat=0.42, pid=2)                                                   # 箭头
    b0 = at(0.02)
    for s in (1, -1):
        sph(0.10, (b0[0] - uz * 0.11 * s, yA, b0[2] + ux * 0.11 * s),
            scale=(0.55, 0.45, 1.6), rot=(0, 0, ang), pid=4)                   # 尾羽

@motif("drum", "战鼓")
def _m_drum():
    # 战鼓标志=侧面交叉拉绳（旧金环绕鼓读成蛋糕箍）
    cyl(0.50, 0.55, (0, 0, 0.42), pid=4)
    cyl(0.44, 0.06, (0, 0, 0.72), pid=6)
    cyl(0.44, 0.06, (0, 0, 0.12), pid=6)
    for i in range(4):
        a0 = math.radians(i * 90 + 25)
        a1 = math.radians(i * 90 + 85)
        tube([(math.cos(a0) * 0.505, math.sin(a0) * 0.505, 0.68),
              (math.cos((a0 + a1) / 2) * 0.52, math.sin((a0 + a1) / 2) * 0.52, 0.42),
              (math.cos(a1) * 0.505, math.sin(a1) * 0.505, 0.16)], 0.028, pid=3, chaikin=1)
    cap(0.035, 0.52, (0.18, 0.12, 0.80), rot=(0, math.radians(58), math.radians(30)), pid=3)
    cap(0.035, 0.52, (-0.14, -0.16, 0.80), rot=(0, math.radians(58), math.radians(-35)), pid=3)

@motif("helmet", "头盔")
def _m_helmet():
    # 扁盔顶+宽檐+护鼻+盔缨拱（旧正球+细环读成气球）
    sph(0.48, (0, 0, 0.44), scale=(1.0, 0.95, 0.75), pid=2)
    cyl(0.50, 0.09, (0, 0, 0.26), rot=(math.radians(90), 0, 0), pid=2)          # 檐
    box((0.09, 0.10, 0.26), (0, -0.44, 0.40), pid=2)                            # 护鼻
    tube([(0, -0.08, 0.84), (0.05, 0, 1.02), (0, 0.08, 0.84)], 0.055, pid=4, chaikin=2)  # 盔缨

@motif("sling", "弹弓")
def _m_sling():
    # 粗壮丫杈弹弓：柄+双臂管径加倍+皮筋 V 兜宽皮兜包石弹（发力图式直给）
    cyl(0.12, 0.62, (0, 0, 0.30), pid=3)
    tube([(0, 0, 0.55), (-0.16, 0, 0.95), (-0.22, 0, 1.22)], 0.105, pid=3, chaikin=2)
    tube([(0, 0, 0.55), (0.16, 0, 0.95), (0.22, 0, 1.22)], 0.105, pid=3, chaikin=2)
    tube([(-0.22, 0, 1.16), (0, 0, 0.82), (0.22, 0, 1.16)], 0.055, pid=4, chaikin=2)
    sph(0.15, (0, 0, 0.86), pid=7)                                              # 石弹（兜中）

@motif("cannon", "小炮")
def _m_cannon():
    # 三件分层：短粗炮管 35° 仰角+大轮居中（辐条清晰）+尾撑
    ax = math.radians(35)
    cyl(0.19, 0.72, (-0.16, 0, 0.60), rot=(0, ax, 0), pid=2)
    cyl(0.235, 0.12, (-0.16 + math.sin(ax) * 0.36, 0, 0.60 + math.cos(ax) * 0.36),
        rot=(0, ax, 0), pid=7)                                                  # 炮口箍
    sph(0.16, (-0.16 - math.sin(ax) * 0.36, 0, 0.60 - math.cos(ax) * 0.36), pid=2)  # 尾球
    cyl(0.30, 0.14, (0.02, 0, 0.30), rot=(math.radians(90), 0, 0), pid=3)       # 大轮
    for k in range(4):                                                          # 轮辐
        aa = math.radians(k * 45)
        box((0.05, 0.16, 0.50), (0.02, 0, 0.30), rot=(aa, 0, 0), pid=3)
    box((0.10, 0.22, 0.62), (0.02, 0, 0.31), pid=3)                             # 轮轴芯
    box((0.62, 0.20, 0.08), (0.05, 0, 0.10), rot=(0, math.radians(-14), 0), pid=3)  # 尾撑
    for y in (-0.26, 0.26):
        cyl(0.19, 0.06, (-0.10, y, 0.19), rot=(math.radians(90), 0, 0), pid=7)  # 轮（居中）
        tor(0.19, 0.04, (-0.10, y, 0.19), rot=(math.radians(90), 0, 0), pid=3)  # 轮辋

# ── 扩张探索 ────────────────────────────────────────────────────────────────
@motif("maproll", "卷地图", az=20, el=10, key_e=6.0)
def _m_maproll():
    # 双卷杆+图面路线标记（旧单杆白纸读成挂纸巾）
    cyl(0.13, 1.00, (0, 0, 1.00), rot=(0, math.radians(90), 0), pid=6)
    cyl(0.10, 0.90, (0, 0, 0.18), rot=(0, math.radians(90), 0), pid=6)          # 底卷
    box((0.84, 0.05, 0.68), (0.02, 0, 0.56), pid=6)
    for i in range(4):                                                          # 红色虚线路线
        sph(0.032, (-0.26 + i * 0.17, -0.045, 0.70 - i * 0.13), pid=4)
    pyramid(0.075, 0.13, (0.28, -0.045, 0.68), pid=2)                           # 小山
    sph(0.055, (0.28, -0.045, 0.34), pid=9)                                     # 湖

@motif("compass_nav", "罗盘", az=14, el=10, key_e=7.0)
def _m_compass_nav():
    import bpy
    tor(0.50, 0.055, (0, 0, 0.10), rot=(math.radians(90), 0, 0), pid=8)   # 金环
    cyl(0.46, 0.11, (0, 0, 0.10), rot=(math.radians(90), 0, 0), pid=6)    # 米白表盘
    # ⚠️ 相机在 -y 侧（v9 教训），指针/刻点必须放盘面之前（-y）。
    # 指针斜指东北-西南；4 灰刻点会读成时钟 → 换顶部单个红色北标
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=0.16, depth=0.32,
                                    location=(0.085, -0.05, 0.19),
                                    rotation=(0, math.radians(35), 0))
    north = bpy.context.object                  # 欧拉只绕 Y：+z 轴向 (sin35,0,cos35)=东北
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=0.16, depth=0.36,
                                    location=(-0.097, -0.05, -0.06),
                                    rotation=(0, math.radians(215), 0))
    south = bpy.context.object                  # 215° → 轴向西南下
    for ob in (north, south):
        ob.scale = (1, 0.4, 1)
        for p in ob.data.polygons:
            p.use_smooth = False
        _base_mat(ob)
    north["pid"] = 4
    south["pid"] = 7   # 南针深墨：原米白 pid6 与盘面同色不可辨
    box((0.09, 0.08, 0.09), (0, -0.04, 0.385), rot=(0, 0, math.radians(45)), pid=4)  # 北标
    sph(0.055, (0, -0.07, 0.05), pid=2)  # 中心轴帽

@motif("horseshoe", "马蹄铁")
def _m_horseshoe():
    pts = []
    for i in range(21):
        a = math.radians(120 + i * (300 / 20))
        pts.append((math.cos(a) * 0.52, 0, 0.50 + math.sin(a) * 0.52))
    tube(pts, 0.10, pid=2, chaikin=2, closed=True)


@motif("tent", "帐篷")
def _m_tent():
    # 脊沿纵深（三角山墙朝镜头）=经典帐篷正面读法（脊沿横放读成折叠布单）
    cyl(0.85, 1.20, (0, 0, 0.22), rot=(math.radians(-90), 0, 0), verts=3, pid=6)
    cyl(0.42, 0.06, (0, -0.60, 0.15), rot=(math.radians(-90), 0, 0), verts=3, pid=7)  # 门
    sph(0.055, (0, 0.62, 1.10), pid=8)                                          # 脊顶饰
    box((0.05, 0.20, 0.14), (0.12, 0.62, 1.12), rot=(math.radians(10), 0, 0), pid=4)  # 小旗


@motif("campfire", "篝火")
def _m_campfire():
    # 火舌缩小让位（0.78→0.60，宽 34px→26px：火是配角柴是主角）+柴火加大外露
    for a in (0, 60, 120):
        cyl(0.10, 1.00, (0, 0, 0.06), rot=(math.radians(90), 0, math.radians(a)), pid=3)
    flame = drop_mesh(0.60, (0, 0, 0.08), pid=4, extrude=0.16, bevel=0.05)
    flame.scale = (1.0, 1.25, 1.0)   # 局部 Y=世界 Z（rotX90 后），收窄拉高
    flame['fire'] = 1                # 独立 fire pass：平滑渐变发光（核心亮黄→橙→焰尖暗红）
    inner = drop_mesh(0.34, (0, -0.05, 0.22), pid=8, extrude=0.13, bevel=0.04)  # 内焰金（前置）
    inner['fire'] = 1


@motif("watchtower", "瞭望塔")
def _m_watchtower():
    # 四腿架高+平台+塔室+红顶（旧实心方箱读成鸟屋）
    for x in (-0.30, 0.30):
        for y in (-0.24, 0.24):
            cyl(0.06, 0.62, (x, y, 0.30), pid=3)                                # 四腿
    box((1.00, 0.80, 0.10), (0, 0, 0.66), pid=3)                                # 平台
    box((0.78, 0.62, 0.52), (0, 0, 0.97), pid=3)                                # 塔室
    box((0.14, 0.05, 0.16), (0, -0.32, 0.96), pid=7)                            # 窗
    box((0.98, 0.80, 0.07), (0, 0, 1.28), pid=3)                                # 檐板
    pyramid(0.62, 0.50, (0, 0, 1.56), pid=4)                                    # 红顶尖


@motif("house", "房屋")
def _m_house():
    # 定居点/建筑 UI：墙体+三棱柱屋顶+门窗+烟囱
    box((0.90, 0.80, 0.55), (0, 0, 0.28), pid=3)
    cyl(0.50, 0.95, (0, 0, 0.82), rot=(0, math.radians(90), math.radians(180)),
        verts=3, pid=4)                                                          # 屋顶（脊沿X）
    box((0.16, 0.05, 0.26), (0, -0.41, 0.23), pid=7)                            # 门
    box((0.14, 0.05, 0.14), (0.26, -0.41, 0.40), pid=9)                         # 窗
    box((0.12, 0.12, 0.24), (0.28, 0.10, 1.05), pid=2)                          # 烟囱


@motif("anchor", "锚")
def _m_anchor():
    # 海军/港口 UI：顶环+横杆+锚干+弧臂双爪（臂展加宽防瘦长）
    tor(0.10, 0.035, (0, 0, 1.30), pid=2)
    box((0.09, 0.07, 0.24), (0, 0, 1.14), pid=2)
    box((0.62, 0.07, 0.09), (0, 0, 1.00), pid=3)                                # 横杆
    cyl(0.055, 0.88, (0, 0, 0.58), pid=2)
    tube([(-0.42, 0, 0.20), (-0.34, 0, 0.36), (-0.12, 0, 0.40), (0, 0, 0.24),
          (0.12, 0, 0.40), (0.34, 0, 0.36), (0.42, 0, 0.20)], 0.055, pid=2, chaikin=2)
    sph(0.07, (-0.44, 0, 0.18), scale=(0.8, 0.8, 1.3), pid=2)                   # 爪尖
    sph(0.07, (0.44, 0, 0.18), scale=(0.8, 0.8, 1.3), pid=2)


# ── 可爱生活 ────────────────────────────────────────────────────────────────
@motif("heart_balloon", "心形气球")
def _m_heart_balloon():
    heart_mesh(scale=0.72, loc=(0, 0, 0.55), pid=4, extrude=0.24, bevel=0.075)
    box((0.11, 0.11, 0.10), (0, 0, -0.03), rot=(0, math.radians(45), 0), pid=4)
    tube([(0, 0, -0.06), (0.06, 0, -0.34), (-0.05, 0, -0.60), (0.04, 0, -0.82)], 0.024, pid=6, chaikin=2)


@motif("button_hand", "按按钮小手", az=24, el=14, key_e=6.0)
def _m_button_hand():
    # 极简两部件：圆拳+食指伸向按钮（拇指/蜷指凸出物都会读成鸟头/散架）
    box((0.95, 0.70, 0.16), (0, 0, 0.08), bev=0.04, pid=2)
    cyl(0.24, 0.12, (0, 0, 0.22), rot=(math.radians(90), 0, 0), pid=4)
    box((0.42, 0.38, 0.22), (0.06, 0.20, 0.52), rot=(math.radians(-14), 0, 0),
        bev=0.10, pid=6)                                                        # 拳
    cap(0.08, 0.28, (0.05, -0.10, 0.33), rot=(math.radians(-16), 0, 0), pid=6)  # 食指


@motif("foxtail", "狗尾巴草")
def _m_foxtail():
    # 弯秆垂穗（狗尾草图式：秆弯+穗大垂头）+两片对生叶；穗=胶囊+短芒圈
    tube([(0, 0, 0), (0.05, 0, 0.50), (0.14, 0, 0.95), (0.16, 0, 1.16)], 0.055, pid=5, chaikin=2)
    cap(0.115, 0.58, (0.24, 0, 1.32), rot=(0, math.radians(-42), 0), pid=3)     # 大穗（微垂）
    for dx, dz in ((0.09, 0.28), (-0.02, 0.32), (0.06, 0.38)):
        cap(0.035, 0.22, (0.40 - dx, 0, 1.28 + dz), rot=(0, math.radians(-48), 0), pid=3)
    sph(0.34, (-0.20, 0, 0.42), scale=(0.85, 0.08, 0.40), rot=(0, 0, math.radians(-46)), pid=5)
    sph(0.30, (0.30, 0, 0.60), scale=(0.80, 0.08, 0.36), rot=(0, 0, math.radians(38)), pid=5)
    sph(0.17, (0.16, 0, 0.62), scale=(0.85, 0.08, 0.32), rot=(0, 0, math.radians(70)), pid=5)


@motif("bone", "狗骨头", fake=(0.10, 0.02, 0.18))
def _m_bone():
    cap(0.11, 0.62, (0, 0, 0.35), rot=(0, math.radians(90), math.radians(-10)), pid=6)
    for sx in (-1, 1):
        x = 0.44 * sx
        sph(0.14, (x, 0, 0.46), scale=(0.8, 1, 0.9), pid=6)
        sph(0.14, (x, 0, 0.24), scale=(0.8, 1, 0.9), pid=6)


@motif("teacup", "茶杯")
def _m_teacup():
    # 宽杯+茶汤+碟+热气（旧深筒+大把手读成罐子）
    cyl(0.30, 0.05, (0, 0, 0.05), pid=8)                                        # 碟
    cyl(0.34, 0.30, (0, 0, 0.25), pid=6)
    cyl(0.29, 0.04, (0, 0, 0.38), pid=9)                                        # 茶汤
    tor(0.16, 0.035, (0.40, 0, 0.28), rot=(0, math.radians(90), 0), pid=6)      # 把手
    tube([(0.0, 0, 0.52), (0.05, 0, 0.66), (0.0, 0, 0.78)], 0.024, pid=6, chaikin=2)
    tube([(-0.11, 0, 0.50), (-0.06, 0, 0.62), (-0.13, 0, 0.72)], 0.019, pid=6, chaikin=2)


@motif("dango", "团子串")
def _m_dango():
    cyl(0.045, 1.15, (0, 0, 0.52), rot=(0, math.radians(22), 0), pid=3)
    for i, (pid, z) in enumerate(((6, 0.30), (5, 0.62), (4, 0.94))):
        sph(0.21, (math.sin(math.radians(22)) * (z - 0.52), 0, z), segs=(48, 32), pid=pid)


@motif("medal", "奖章", az=14, el=8, key_e=7.0)
def _m_medal():
    # V 绶带压章后+星浮雕章面（旧素金球+绶带被遮死）
    box((0.20, 0.05, 0.44), (-0.15, 0, 0.86), rot=(0, 0, math.radians(16)), pid=4)
    box((0.20, 0.05, 0.44), (0.15, 0, 0.86), rot=(0, 0, math.radians(-16)), pid=4)
    cyl(0.34, 0.10, (0, 0, 0.52), rot=(math.radians(90), 0, 0), pid=8)
    tor(0.31, 0.032, (0, 0, 0.52), rot=(math.radians(90), 0, 0), pid=8)
    pts = []
    for k in range(10):
        a = math.radians(90 + k * 36)
        r = 0.16 if k % 2 == 0 else 0.07
        pts.append((math.cos(a) * r, -0.062, 0.52 + math.sin(a) * r))
    tube(pts, 0.024, pid=6, chaikin=1, closed=True)                             # 星浮雕


@motif("star_badge", "星章", az=14, el=8, key_e=7.0)
def _m_star_badge():
    pts = []
    for i in range(10):
        a = math.radians(90 + i * 36)
        r = 0.55 if i % 2 == 0 else 0.23
        pts.append((math.cos(a) * r, 0, 0.50 + math.sin(a) * r))
    tube(pts, 0.05, pid=8, chaikin=1, closed=True)
    sph(0.10, (0, 0, 0.50), pid=4)


@motif("canteen", "水壶", key_e=5.0)
def _m_canteen():
    # 军绿水壶（替换饭团）：扁圆壶体+背带拱+壶嘴盖，生存物资位
    sph(0.42, (0, 0, 0.52), scale=(0.95, 0.52, 1.0), pid=5)                     # 扁圆壶体（军绿）
    tube([(0.30, 0.10, 0.98), (0.17, 0.10, 1.22), (0.0, 0.10, 1.28),
          (-0.17, 0.10, 1.22), (-0.30, 0.10, 0.98)], 0.040, pid=5, chaikin=2)   # 背带拱
    cyl(0.09, 0.14, (0, 0, 0.99), pid=3)                                        # 壶嘴
    cyl(0.11, 0.06, (0, 0, 1.09), pid=3)                                        # 盖


# ── 热栏装备（hotbar 十格接线批：武器/护甲/材料/动作，语义=ItemDef 与动作名）──
@motif("staff", "法杖")
def _m_staff():
    # 学徒法杖：木杆+金箍+顶珠蓝宝（施法媒介）
    cyl(0.055, 1.46, (0, 0, 0.32), pid=3)
    tor(0.085, 0.032, (0, 0, 0.92), pid=8)
    sph(0.16, (0, 0, 1.08), pid=9)


@motif("backpack", "背包")
def _m_backpack():
    # 冒险背包：棕皮主袋+顶卷+前袋+双肩带（开背包动作格）
    box((0.62, 0.40, 0.74), (0, 0, 0.44), bev=0.10, pid=3)
    cyl(0.17, 0.64, (0, 0, 0.88), rot=(0, math.radians(90), 0), pid=3)          # 顶卷
    box((0.44, 0.12, 0.34), (0, -0.22, 0.30), bev=0.05, pid=6)                  # 前袋
    box((0.10, 0.46, 0.14), (-0.26, 0, 0.46), pid=7)                            # 肩带
    box((0.10, 0.46, 0.14), (0.26, 0, 0.46), pid=7)


@motif("stickman", "火柴人")
def _m_stickman():
    # 火柴人本尊（角色/属性面板/人口）：米白躯干四肢（旧墨炭在近黑界面上沉底）＋
    # 四肢加粗到 20px 仍见两道笔画
    sph(0.225, (0, 0, 1.04), pid=6)
    cyl(0.090, 0.54, (0, 0, 0.60), pid=6)                                       # 躯干
    cyl(0.078, 0.52, (-0.27, 0, 0.58), rot=(0, math.radians(38), 0), pid=6)     # 左臂
    cyl(0.078, 0.52, (0.27, 0, 0.58), rot=(0, math.radians(-38), 0), pid=6)     # 右臂
    cyl(0.088, 0.54, (-0.16, 0, 0.15), rot=(0, math.radians(16), 0), pid=6)     # 左腿
    cyl(0.088, 0.54, (0.16, 0, 0.15), rot=(0, math.radians(-16), 0), pid=6)     # 右腿


@motif("portal", "传送门")
def _m_portal():
    # 脱离卡死：站立传送门（墨环+门内蓝涡星点）
    tor(0.50, 0.15, (0, 0, 0.62), rot=(math.radians(90), 0, 0), pid=7)
    cyl(0.36, 0.09, (0, 0, 0.62), rot=(math.radians(90), 0, 0), pid=9)
    sph(0.07, (-0.14, -0.07, 0.76), pid=6)
    sph(0.05, (0.16, -0.07, 0.50), pid=6)
    sph(0.04, (0.05, -0.07, 0.66), pid=6)
    sph(0.035, (-0.10, -0.07, 0.48), pid=6)


@motif("bandage", "绷带")
def _m_bandage():
    # 绷带卷：白卷横躺+垂尾+绿十字贴卷身正面（与医疗箱同治疗语言）
    cyl(0.30, 0.34, (0, 0, 0.32), rot=(0, math.radians(90), 0), pid=6)
    box((0.26, 0.06, 0.34), (0.0, -0.25, 0.10), rot=(math.radians(-18), 0, 0), bev=0.03, pid=6)
    box((0.26, 0.06, 0.10), (0, -0.31, 0.34), pid=5)
    box((0.10, 0.06, 0.26), (0, -0.31, 0.34), pid=5)


@motif("stone_block", "石料")
def _m_stone_block():
    # 切方石材：大方块+顶上小方错叠
    box((0.80, 0.55, 0.42), (-0.04, 0, 0.23), bev=0.07, pid=1)
    box((0.42, 0.38, 0.28), (0.20, 0.06, 0.60), rot=(0, 0, math.radians(16)), bev=0.06, pid=1)


@motif("gold_nugget", "金砂")
def _m_gold_nugget():
    # 砂金堆：三块天然金（与锻制金币区分）
    sph(0.30, (-0.12, 0, 0.22), scale=(1.25, 0.9, 0.62), pid=8)
    sph(0.20, (0.26, 0.06, 0.28), scale=(1.1, 0.85, 0.7), rot=(0, 0, math.radians(22)), pid=8)
    sph(0.16, (0.02, 0.12, 0.54), scale=(1.0, 0.9, 0.75), pid=8)


@motif("diamond", "钻石")
def _m_diamond():
    # 宝石：4 棱刻面（下尖+上冠台），锥体纪律许可的 4 棱刻意棱面用法
    import bpy
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=0.0, radius2=0.40, depth=0.46,
                                    location=(0, 0, 0.26), rotation=(0, 0, math.radians(45)))
    lo = bpy.context.object
    for p in lo.data.polygons:
        p.use_smooth = False
    _base_mat(lo)
    lo["pid"] = 9
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=0.40, radius2=0.10, depth=0.30,
                                    location=(0, 0, 0.64), rotation=(0, 0, math.radians(45)))
    hi = bpy.context.object
    for p in hi.data.polygons:
        p.use_smooth = False
    _base_mat(hi)
    hi["pid"] = 9


# 护甲三阶三槽：布（米白 6）/皮（木棕 3）/锁子（中灰金属 1），形随阶变
def _armor_head(tier):
    if tier == 0:      # 布头巾：缠头布圈+顶结
        tor(0.40, 0.16, (0, 0, 0.34), pid=6)
        sph(0.34, (0, 0, 0.52), scale=(1.0, 0.95, 0.58), pid=6)
        sph(0.11, (0.20, -0.08, 0.72), pid=6)
    elif tier == 1:    # 皮盔：圆顶皮帽+檐
        sph(0.38, (0, 0, 0.50), scale=(1.0, 0.95, 0.72), pid=3)
        cyl(0.42, 0.08, (0, 0, 0.28), rot=(math.radians(90), 0, 0), pid=3)
    else:              # 锁子头罩：金属圆盔+护颈
        sph(0.36, (0, 0, 0.54), scale=(1.0, 0.95, 0.78), pid=1)
        cyl(0.30, 0.26, (0, 0, 0.18), pid=1)


def _armor_chest(tier):
    if tier == 0:      # 布衣：有领有袖的长袍剪影＋腰带＋外扩下摆（叠起来的布是"布"，不是"布衣"）
        box((0.56, 0.30, 0.62), (0, 0, 0.50), bev=0.06, pid=6)                  # 袍身
        for s in (1, -1):                                                       # 双袖（垂向外下）
            box((0.24, 0.28, 0.44), (0.36 * s, 0, 0.56), rot=(0, math.radians(130 * s), 0),
                bev=0.05, pid=6)
        box((0.66, 0.34, 0.26), (0, 0, 0.16), bev=0.05, pid=6)                  # 下摆
        tor(0.145, 0.052, (0, 0, 0.82), rot=(math.radians(90), 0, 0), pid=3)    # 领口
        box((0.60, 0.33, 0.10), (0, 0, 0.34), pid=3)                            # 腰带
    elif tier == 1:    # 皮甲：胸甲+双肩甲+斜挎带
        box((0.58, 0.32, 0.66), (0, 0, 0.44), bev=0.07, pid=3)
        sph(0.15, (-0.33, 0, 0.68), scale=(0.8, 0.9, 0.6), pid=3)
        sph(0.15, (0.33, 0, 0.68), scale=(0.8, 0.9, 0.6), pid=3)
        box((0.12, 0.34, 0.70), (0, 0, 0.44), rot=(0, math.radians(26), 0), pid=7)
    else:              # 锁子甲：有领有袖的甲衣＋环点阵＋深色领口与下摆
        box((0.58, 0.32, 0.62), (0, 0, 0.52), bev=0.06, pid=1)                  # 甲身
        for s in (1, -1):                                                       # 双袖
            box((0.26, 0.30, 0.42), (0.36 * s, 0, 0.56), rot=(0, math.radians(130 * s), 0),
                bev=0.05, pid=1)
        box((0.66, 0.34, 0.28), (0, 0, 0.18), bev=0.05, pid=1)                  # 下摆
        tor(0.145, 0.055, (0, 0, 0.84), rot=(math.radians(90), 0, 0), pid=7)    # 领口（深）
        box((0.62, 0.35, 0.09), (0, 0, 0.30), pid=7)                            # 腰线（深）
        for i in range(3):                                                      # 环点阵
            for j in range(2):
                sph(0.048, (-0.18 + i * 0.18, -0.17, 0.44 + j * 0.17), pid=2)


def _armor_legs(tier):
    if tier == 0:      # 布腿带：双腿+绑带环
        cyl(0.13, 0.70, (-0.16, 0, 0.36), pid=6)
        cyl(0.13, 0.70, (0.16, 0, 0.36), pid=6)
        tor(0.14, 0.032, (-0.16, 0, 0.30), pid=3)
        tor(0.14, 0.032, (-0.16, 0, 0.46), pid=3)
        tor(0.14, 0.032, (0.16, 0, 0.38), pid=3)
        tor(0.14, 0.032, (0.16, 0, 0.54), pid=3)
    elif tier == 1:    # 皮护胫：胫甲板+靴头
        box((0.22, 0.18, 0.56), (-0.16, 0.02, 0.40), bev=0.05, pid=3)
        box((0.22, 0.18, 0.56), (0.16, 0.02, 0.40), bev=0.05, pid=3)
        box((0.22, 0.30, 0.14), (-0.16, -0.04, 0.08), bev=0.04, pid=7)
        box((0.22, 0.30, 0.14), (0.16, -0.04, 0.08), bev=0.04, pid=7)
    else:              # 锁子护腿：甲腿+护膝
        cyl(0.14, 0.66, (-0.16, 0, 0.34), pid=1)
        cyl(0.14, 0.66, (0.16, 0, 0.34), pid=1)
        sph(0.13, (-0.16, 0, 0.60), pid=1)
        sph(0.13, (0.16, 0, 0.60), pid=1)


@motif("headwrap", "布头巾")
def _m_headwrap():
    _armor_head(0)


@motif("leather_helm", "皮盔")
def _m_leather_helm():
    _armor_head(1)


@motif("mail_coif", "锁子头罩")
def _m_mail_coif():
    _armor_head(2)


@motif("cloth_tunic", "布衣")
def _m_cloth_tunic():
    _armor_chest(0)


@motif("leather_armor", "皮甲")
def _m_leather_armor():
    _armor_chest(1)


@motif("mail_shirt", "锁子甲")
def _m_mail_shirt():
    _armor_chest(2)


@motif("legwraps", "布腿带")
def _m_legwraps():
    _armor_legs(0)


@motif("greaves", "皮护胫")
def _m_greaves():
    _armor_legs(1)


@motif("mail_leggings", "锁子护腿")
def _m_mail_leggings():
    _armor_legs(2)


# ── 导航与科技（缺口清单收尾批：退出/关闭类 + 科技树）──
@motif("door", "木门")
def _m_door():
    # 木门：墨框+棕门板（带拼缝）+金门把（退出/关闭类；兼建造菜单城门）
    box((0.14, 0.16, 1.34), (-0.44, 0, 0.64), pid=7)
    box((0.14, 0.16, 1.34), (0.44, 0, 0.64), pid=7)
    box((1.02, 0.16, 0.14), (0, 0, 1.30), pid=7)
    box((0.74, 0.10, 1.20), (0, 0, 0.60), bev=0.05, pid=3)
    box((0.06, 0.12, 1.10), (-0.18, 0, 0.58), pid=7)
    box((0.06, 0.12, 1.10), (0.18, 0, 0.58), pid=7)
    sph(0.055, (0.30, -0.09, 0.60), pid=8)


@motif("tech_tree", "科技树")
def _m_tech_tree():
    # 分叉树苗：粗主干＋双分枝＋三团叶（科技/成长）——主干、分枝、叶团一起加粗放大，
    # 否则 20px 只剩一根细枝
    tube([(0, 0, 0), (0, 0, 0.42), (0.04, 0, 0.80)], 0.115, pid=3, chaikin=2)
    tube([(0.01, 0, 0.50), (0.30, 0, 0.78), (0.52, 0, 0.94)], 0.080, pid=3, chaikin=2)
    tube([(0.01, 0, 0.66), (-0.26, 0, 0.92), (-0.44, 0, 1.08)], 0.080, pid=3, chaikin=2)
    sph(0.29, (0.05, 0, 0.98), scale=(1.20, 1.0, 0.92), pid=5)
    sph(0.23, (0.58, 0, 1.02), scale=(1.05, 0.95, 0.88), pid=5)
    sph(0.21, (-0.49, 0, 1.18), scale=(1.05, 0.95, 0.88), pid=5)


# ── 小游戏·原料（木料六枚）────────────────────────────────────────────────
# 小游戏仓库页按 28 逻辑像素摆图标、用料行 18 像素，界面是近黑玻璃——这批母题
# 一律按「20 像素剪影」设计：形体撑满方格、关键特征放大，同族靠轮廓分开（六枚
# 木料会同时出现在同一张列表里，圆/方/扁/粗/碎/细各占一种外形）。
@motif("log", "原木")
def _m_log():
    # 原木：三根带皮圆木齐端叠成段木垛，端面盖米白年轮盘——三枚齐平的圆端面
    # 是它在剪影上唯一的记号（端面不齐会被看成三条卷起来的席子）
    for y, z, r in ((-0.215, 0.215, 0.215), (0.215, 0.215, 0.215), (0.00, 0.625, 0.205)):
        cyl(r, 1.00, (0.0, y, z), rot=(0, math.radians(90), 0), pid=3)
        cyl(r * 0.86, 0.13, (0.47, y, z), rot=(0, math.radians(90), 0), pid=6)
        tor(r * 0.50, 0.045, (0.545, y, z), rot=(0, math.radians(90), 0), pid=3)


@motif("lumber", "木材")
def _m_lumber():
    # 木材：三根锯解方木叠成堆（方截面与直角棱 = 与圆木的圆身/年轮端面分开；
    # 底两根之间留缝，墨线才分得出是两根）
    box((0.94, 0.30, 0.30), (0.00, -0.20, 0.15), rot=(0, 0, math.radians(1.5)), bev=0.020, pid=3)
    box((0.92, 0.30, 0.30), (0.03, 0.20, 0.15), rot=(0, 0, math.radians(-1.5)), bev=0.020, pid=3)
    box((0.88, 0.32, 0.30), (0.01, 0.00, 0.46), rot=(0, 0, math.radians(-3.0)), bev=0.020, pid=3)


@motif("plank", "木板")
def _m_plank():
    # 木板：四块宽薄板错开叠放（宽而扁的叠层 = 与方木的方堆、木梁的单根分开）
    for dx, dz, ry in ((-0.03, 0.000, 3.0), (0.04, 0.100, -2.5),
                       (-0.02, 0.200, 2.0), (0.05, 0.300, -1.5)):
        box((1.00, 0.70, 0.080), (dx, 0, 0.07 + dz), rot=(0, math.radians(ry), 0),
            bev=0.018, pid=3)


@motif("beam", "木梁")
def _m_beam():
    # 木梁：一根又长又粗的方梁斜放，顶端端面盖米白切口、梁面一个墨色榫孔（大梁＝一道
    # 干净的粗条＋切口；开半搭接缺口或加凸榫头会让 20px 的剪影变成歪弯的香肠）
    a = math.radians(-24)
    A = (math.sin(a), 0.0, math.cos(a))          # 梁轴
    B = (math.cos(a), 0.0, -math.sin(a))         # 屏面内垂直梁轴

    def P(u, v=0.0, y=0.0):
        return (A[0] * u + B[0] * v, y, A[2] * u + B[2] * v)

    box((0.46, 0.34, 1.36), P(0.0), rot=(0, a, 0), bev=0.020, pid=3)          # 梁身
    box((0.36, 0.045, 0.26), P(0.70), rot=(0, a, 0), bev=0.010, pid=6)        # 顶端端面（切口）
    box((0.17, 0.05, 0.17), P(-0.26, 0.0, -0.175), rot=(0, a, 0), pid=7)      # 榫孔（梁面墨点）


@motif("shingle", "木瓦")
def _m_shingle():
    # 木瓦：五片梯形薄瓦以下缘为轴扇形错开（上宽下窄的瓦片＝与平铺成垛的木板、
    # 方木分开；薄板平铺压叠会被墨线抹成一整块板）
    # 备选版"两列三行错缝叠瓦"试过方瓦与梯形瓦两种：20px 都读成与木材/木板相近的阶梯块，
    # 与同族撞形；扇形虽会被读成扇子，但剪影在木料六枚里独一，故保留扇形
    for i in range(5):
        t = math.radians(-30 + i * 15)
        A = (math.sin(t), 0.0, math.cos(t))
        loc = (-0.26 + A[0] * 0.34, (i - 2) * 0.048, 0.02 + A[2] * 0.34)
        frustum(0.15, 0.055, 0.34, 0.055, 0.70, loc, rot=(0, t, 0), pid=3)


@motif("pole", "木杆")
def _m_pole():
    # 木杆：三根细长圆杆并排斜放、端头参差（三道圆头平行杆 = 与单根木梁、带羽箭矢分开）
    a = math.radians(-28)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))
    for off, dl in ((-0.24, -0.12), (0.0, 0.06), (0.24, -0.06)):
        loc = (A[0] * dl * 0.5 + B[0] * off, 0.0, 0.58 + A[2] * dl * 0.5 + B[2] * off)
        cap(0.090, 1.10 + dl, loc, rot=(0, a, 0), pid=3)


@motif("thatch", "茅草")
def _m_thatch():
    # 茅草：一捆扎腰的干草——上下散开的草梢＋腰上一道深色扎绳（草梢参差是它唯一的记号）
    frustum(0.34, 0.30, 0.52, 0.40, 0.96, (0, 0, 0.50), pid=6)                # 草捆主体
    for i in range(7):                                                        # 上散草梢
        x = -0.20 + i * 0.067
        cap(0.038, 0.34, (x * 1.35, (i % 2 - 0.5) * 0.06, 1.05),
            rot=(0, math.radians(-16 + i * 5), math.radians(-12 + i * 4)), pid=6)
    for i in range(4):                                                        # 下散草根
        cap(0.034, 0.22, (-0.13 + i * 0.09, (i % 2 - 0.5) * 0.05, 0.06),
            rot=(0, math.radians(-14 + i * 9), 0), pid=6)
    cyl(0.235, 0.20, (0, 0, 0.42), pid=3)                                     # 扎腰（草绳）
    cyl(0.245, 0.06, (0, 0, 0.52), pid=3)


@motif("charcoal", "木炭")
def _m_charcoal():
    # 木炭：三四块有棱角的炭块堆——炭身墨黑，块面另贴亮灰反光面，否则在黑玻璃上沉底
    frustum(0.44, 0.40, 0.30, 0.28, 0.34, (-0.14, 0.02, 0.17),
            rot=(math.radians(-8), math.radians(12), math.radians(6)), pid=7)
    frustum(0.38, 0.36, 0.26, 0.24, 0.32, (0.22, -0.04, 0.16),
            rot=(math.radians(6), math.radians(-14), math.radians(-10)), pid=7)
    frustum(0.36, 0.32, 0.22, 0.20, 0.34, (0.02, 0.06, 0.46),
            rot=(math.radians(-4), math.radians(18), math.radians(14)), pid=7)
    # 反光块面（最亮一档灰的薄片骑在炭块棱上＝炭的亮棱；在近黑底上靠这几道光立住）
    box((0.26, 0.12, 0.055), (-0.19, -0.12, 0.31),
        rot=(math.radians(-8), math.radians(12), math.radians(6)), pid=0)
    box((0.21, 0.11, 0.050), (0.25, -0.15, 0.25),
        rot=(math.radians(6), math.radians(-14), math.radians(-10)), pid=0)
    box((0.20, 0.11, 0.050), (0.06, -0.05, 0.62),
        rot=(math.radians(-4), math.radians(18), math.radians(14)), pid=0)
    box((0.13, 0.09, 0.045), (-0.02, -0.16, 0.10),
        rot=(0, math.radians(-6), math.radians(22)), pid=0)


@motif("ingot", "铁锭")
def _m_ingot():
    # 铁锭：两根扁长钢条一前一后叠放（低而宽的两道水平棱＝锭；四方短粗的斜壁会读成石头，
    # 用最亮一档灰把它从石料的石灰色里拉开）
    frustum(1.06, 0.46, 0.94, 0.32, 0.26, (0, -0.08, 0.14),
            rot=(0, 0, math.radians(2)), pid=0, bev=0.012)
    frustum(0.84, 0.40, 0.74, 0.28, 0.24, (0.05, 0.16, 0.39),
            rot=(0, 0, math.radians(-6)), pid=0, bev=0.012)


@motif("nail", "铁钉")
def _m_nail():
    # 铁钉：一枚大钉斜放占满画面——大平头在上、杆粗、下收尖。三枚并排会读成叉子、
    # 一捆会糊成一团，一枚放大反而 20px 就认得出
    t = 20
    A = (math.sin(math.radians(t)), 0.0, math.cos(math.radians(t)))
    ln = 1.08
    cz = 0.62
    cap(0.105, ln, (0.0, 0, cz), rot=(0, math.radians(t), 0), pid=1)            # 杆
    cyl(0.285, 0.10, (A[0] * ln * 0.5, 0, cz + A[2] * ln * 0.5),
        rot=(0, math.radians(t), 0), pid=1)                                     # 大平头
    tor(0.285, 0.05, (A[0] * ln * 0.5, 0, cz + A[2] * ln * 0.5),
        rot=(0, math.radians(t), 0), pid=1)                                     # 头沿一圈加厚
    blade(0.13, 0.34, (-A[0] * ln * 0.5, 0, cz - A[2] * ln * 0.5),
          rot=(math.radians(180), math.radians(t), 0), flat=1.0, pid=1)         # 钉尖


@motif("iron_plate", "铁板")
def _m_iron_plate():
    # 铁板：三块薄板像扑克牌一样错开叠放——"薄"与"多块"全靠叠出来的薄边说，主体亮灰
    # （一块正对镜头的板在 20px 只是一格空占位；要跟石料的灰方块堆、铁锭的梯形条垛分开）
    from mathutils import Euler, Matrix, Vector
    base = Euler((math.radians(60), 0, math.radians(30)), 'XYZ')
    M = base.to_matrix()

    def W(u, v, w=0.0):
        p = M @ Vector((u, v, w))
        return (p.x, p.y, p.z)

    for du, dv, dw, spin in ((0.00, 0.00, 0.00, 0.0),
                             (0.16, -0.10, 0.075, 6.0),
                             (-0.14, 0.12, 0.150, -8.0)):
        R = M @ Matrix.Rotation(math.radians(spin), 3, 'Z') @ Matrix.Rotation(math.radians(spin * 0.8), 3, 'X')
        box((1.04, 0.82, 0.055), W(du, dv, dw), rot=tuple(R.to_euler('XYZ')), bev=0.010, pid=2)


@motif("spearhead", "铁矛头")
def _m_spearhead():
    # 铁矛头：一枚宽叶矛头＋短銎（叶要宽、銎要短——整枚拉太高就成了细针）
    blade(0.50, 0.92, (0, 0, 0.94), flat=0.30, pid=2)                          # 上半（尖朝上）
    blade(0.50, 0.50, (0, 0, 0.27), rot=(math.radians(180), 0, 0), flat=0.30, pid=2)  # 叶根
    cyl(0.135, 0.30, (0, 0, 0.12), pid=1)                                      # 銎（套杆的筒）
    tor(0.150, 0.05, (0, 0, 0.28), rot=(math.radians(90), 0, 0), pid=2)


@motif("arrowhead", "铁箭头")
def _m_arrowhead():
    # 铁箭头：三枚箭头聚成一小堆、尖朝上、只剩极短的杆根（三片宽三角＝与铁钉的细杆圆头分开）
    for x, z, t, s in ((-0.32, 0.14, math.radians(-14), 0.90),
                       (0.32, 0.12, math.radians(13), 0.90),
                       (0.0, 0.44, math.radians(0), 1.10)):
        blade(0.24 * s, 0.62 * s, (x, 0, z), rot=(0, t, 0), flat=0.40, pid=1)


@motif("rope", "绳索")
def _m_rope():
    # 绳索：盘两圈的一卷绳＋垂下的绳头（绳圈＝与线轴的实心筒分开）
    tor(0.40, 0.115, (0, -0.06, 0.62), rot=(math.radians(90), 0, 0), pid=6)
    tor(0.40, 0.115, (0.02, 0.08, 0.60), rot=(math.radians(90), 0, 0), pid=6)
    tube([(0.40, -0.06, 0.36), (0.52, -0.04, 0.14), (0.42, -0.02, -0.02),
          (0.24, 0.0, 0.02)], 0.105, pid=6, chaikin=2)                         # 垂下的绳头


@motif("thread", "线")
def _m_thread():
    # 线：木芯线轴——绕满线的筒身＋上下木盘＋拖出的一截线头（轴＝与绳圈分开）
    cyl(0.245, 0.62, (0, 0, 0.55), pid=6)                                     # 绕线的筒身
    cyl(0.36, 0.10, (0, 0, 0.24), pid=3)                                      # 下木盘
    cyl(0.36, 0.10, (0, 0, 0.86), pid=3)                                      # 上木盘
    cyl(0.09, 0.90, (0, 0, 0.55), pid=3)                                      # 木芯
    tube([(0.24, -0.16, 0.52), (0.44, -0.24, 0.40), (0.50, -0.26, 0.20),
          (0.38, -0.24, 0.10)], 0.040, pid=6, chaikin=2)                      # 拖出的线头


@motif("cloth", "布")
def _m_cloth():
    # 布：一匹折成三折的布，最上一折翻出一个布头（三层折痕＝与布衣的衣服剪影分开）
    box((0.92, 0.56, 0.22), (0.00, 0.00, 0.12), bev=0.08, pid=6)
    box((0.88, 0.54, 0.22), (0.03, 0.00, 0.33), bev=0.08, pid=6)
    box((0.84, 0.52, 0.22), (-0.02, 0.00, 0.54), bev=0.08, pid=6)
    box((0.40, 0.20, 0.30), (-0.34, -0.22, 0.70), rot=(math.radians(24), 0, math.radians(-16)),
        bev=0.06, pid=6)                                                      # 翻出的布头


@motif("window", "窗扇")
def _m_window():
    # 窗扇：木框方窗＋格棂＋背后一片亮窗纸（亮格窗＝与板条箱、木门分开）
    yaw = math.radians(-18)
    c, s = math.cos(yaw), math.sin(yaw)

    def R(x, z, y=0.0):
        return (x * c - y * s, x * s + y * c, z)

    box((0.72, 0.05, 0.72), R(0, 0, 0.055), rot=(0, 0, yaw), pid=6)            # 窗纸（亮面）
    for sx, sz, w, h in ((0, 0.45, 1.00, 0.14), (0, -0.45, 1.00, 0.14),
                         (-0.43, 0, 0.14, 1.00), (0.43, 0, 0.14, 1.00)):
        box((w, 0.16, h), R(sx, sz), rot=(0, 0, yaw), bev=0.012, pid=3)
    box((0.10, 0.13, 0.76), R(0, 0, -0.02), rot=(0, 0, yaw), pid=3)            # 竖棂
    box((0.76, 0.13, 0.10), R(0, 0, -0.02), rot=(0, 0, yaw), pid=3)            # 横棂


@motif("scale_armor", "甲片")
def _m_scale_armor():
    # 甲片：四片大甲片上排压住下排、下缘露一道扇贝边＋两枚铆钉（片少了才在 20px 站得住，
    # 六片一排会糊成一片方格）
    for row in range(2):
        for col in range(2):
            x = -0.22 + col * 0.44 + (0.22 if row % 2 else 0.0)
            z = 0.30 + row * 0.34
            frustum(0.34, 0.07, 0.50, 0.07, 0.50, (x, row * 0.12 - 0.06, z), pid=1, bev=0.025)
    for row in range(2):
        for col in range(2):
            x = -0.22 + col * 0.44 + (0.22 if row % 2 else 0.0)
            sph(0.050, (x, -0.15 + row * 0.12, 0.38 + row * 0.34), pid=7)       # 铆钉


@motif("people", "人口")
def _m_people():
    # 人口：三个并排的小人半身（圆头＋溜肩），中间略高——人口读的是"一群人"的剪影，
    # 头要分开、肩要连成一片
    for i, (x, z, s, y) in enumerate(((-0.40, 0.0, 0.92, 0.05),
                                      (0.0, 0.13, 1.06, -0.08),
                                      (0.40, 0.0, 0.92, 0.05))):
        sph(0.245 * s, (x, y, 0.28 + z), scale=(1.0, 0.75, 0.95), pid=6)       # 肩
        sph(0.150 * s, (x, y, 0.60 + z * 1.15), pid=6)                         # 头
        sph(0.085 * s, (x, y - 0.03, 0.43 + z * 1.15), scale=(1.5, 0.6, 0.55), pid=4)  # 领口红点
