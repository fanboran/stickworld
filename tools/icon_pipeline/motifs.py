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
  - 部件相接必须贴合：允许「有意嵌入」（箍箍住桶身、盖落在桶沿），但不许悬空或露出
    穿模破面；局部细节宁大勿小（64px 可读性优先）

Q 版通则（本轮全库从零重写）：主要体块占画幅 40~60%，关键部位夸张放大、次要部位缩粗
缩短；大倒角、少尖角，一枚三五个饱满体块、没有碎面；整体斜 6~14° 制造动势；一枚一个
主色 + 一个点缀色；不摆铆钉/板缝/木纹这类 20px 看不见的小件；窄缝要么留到 0.11 以上
（64 档约 6px，小游戏垫边不会搭上）要么不留。

可识别性优先（图标口径）：
  - 重做 ≠ 改材质色/基本形。经典轮廓、材质色、关键部件是语义，必须保住；旧锚点指
    旧版的构图/摆放/装饰。新意只放在结构细节、姿态、光影与第二色。
  - 穿模与位置不对是最大的简陋点：出图前先看 256 的接缝与 64 的读法，相接件必须贴合。

色带家族（pid → cel 家族，与 compose RAMPS 对齐）：
  0红→最亮灰金属 1绿→中灰金属 2蓝→暗灰金属 3黄→木棕 4品红→红
  5青→叶绿 6白→米白 7黑→墨炭 8橙→金 9藏青→蓝
注：亮度以 compose_icon_small_ui.py 的 RAMPS 为准（0 最亮、1 次之、2 最暗、7 近黑）。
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


def polymesh(vs, fs, pid=3, smooth=False, solid=0.0, bev=0.0):
    """任意多边形网格（布/帐篷/船体这类基本体拼不出的有机形状）。
    solid>0 加 Solidify 给薄片厚度，bev>0 加倒角；_finish 会应用修改器并重算法线。
    平面构件用 smooth=False 保留折面，曲面用 smooth=True。"""
    import bpy
    me = bpy.data.meshes.new('poly')
    me.from_pydata(vs, [], fs)
    me.validate()
    ob = bpy.data.objects.new('poly', me)
    bpy.context.scene.collection.objects.link(ob)
    if solid:
        m = ob.modifiers.new('sol', 'SOLIDIFY')
        m.thickness = solid
        m.offset = 0.0
    if bev:
        m = ob.modifiers.new('bev', 'BEVEL')
        m.width = bev
        m.segments = 2
    ob = _finish(ob, pid)
    for p in ob.data.polygons:
        p.use_smooth = smooth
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


def rod(p0, p1, r, pid=3, round_ends=True):
    """两点之间的粗杆（Q 版四肢/柄/把手的通用件）：p0→p1 世界坐标，r 半径。
    端点用胶囊（圆头），肢体与把手才不会在弯折处出现硬棱。"""
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    L = (dx * dx + dy * dy + dz * dz) ** 0.5
    mid = ((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, (p0[2] + p1[2]) / 2)
    ry = math.atan2(dx, dz)
    rx = math.atan2(-dy, math.hypot(dx, dz))
    if round_ends:
        return cap(r, max(L - 3.0 * r, 0.02), mid, rot=(rx, ry, 0), pid=pid)
    return cyl(r, max(L, 0.02), mid, rot=(rx, ry, 0), pid=pid)


def blob(r, loc, pid, sx=1.0, sy=1.0, sz=1.0, rot=None):
    """Q 版通用「大团」：椭球（头/身/果/云团），一律平滑细分"""
    return sph(r, loc, scale=(sx, sy, sz), pid=pid, rot=rot)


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


# ══ Q 版重置·全套母题从零重写 ══════════════════════════════════════════════
# 排序即验收页顺序：小游戏在用的 55 枚排在最前（主会话先并这一批），其余母题随后。
# 每枚一个 build 函数，函数头一行注释写画的是什么。

# ── 小游戏 1/6：工具与器物 ─────────────────────────────────────────────────
@motif("flag", "旗帜", az=24, el=14, key_e=6.0)
def _m_flag():
    # 旗面全部挂在杆右侧渐进旋转（旧对称分布飘到杆两侧像耳朵）
    cyl(0.045, 1.65, (0, 0, 0.82), pid=3)
    sph(0.07, (0, 0, 1.68), pid=8)
    for i, x in enumerate((0.16, 0.43, 0.70)):
        box((0.30, 0.05, 0.40), (x, 0.04 * i, 1.40 - abs(i - 1) * 0.03),
            rot=(0, math.radians(-4 + 12 * i), 0), pid=4)



@motif("barrel", "木桶")
def _m_barrel():
    # 木桶：竖板拼的矮胖桶——十道可见竖板、三道铁箍、桶口一道木沿、桶里是暗的
    n = 10
    for i in range(n):
        ang = math.radians(i * 360.0 / n)
        box((0.19, 0.29, 0.76), (math.cos(ang) * 0.45, math.sin(ang) * 0.45, 0.42),
            rot=(0, 0, ang), bev=0.03, pid=3)
    tor(0.50, 0.052, (0, 0, 0.66), pid=7)
    tor(0.525, 0.052, (0, 0, 0.42), pid=7)
    tor(0.50, 0.052, (0, 0, 0.18), pid=7)
    tor(0.46, 0.055, (0, 0, 0.80), pid=3)                                           # 木沿
    cyl(0.40, 0.06, (0, 0, 0.74), pid=7)                                            # 桶里的暗面


@motif("house", "房屋")
def _m_house():
    # 房屋：矮胖方身＋超大四坡顶＋烟囱＋门与小圆窗（屋顶占一半高才够 Q）
    box((0.84, 0.70, 0.60), (0, 0, 0.36), bev=0.10, pid=6, smooth=True)
    pyramid(0.76, 0.56, (0, 0, 0.94), pid=4)
    box((0.16, 0.16, 0.30), (0.26, 0.14, 1.12), bev=0.03, pid=7)
    box((0.24, 0.10, 0.34), (-0.14, -0.34, 0.28), bev=0.06, pid=3, smooth=True)   # 门
    cyl(0.095, 0.09, (0.22, -0.34, 0.50), rot=(math.radians(90), 0, 0), pid=9)   # 圆窗
    sph(0.035, (-0.14, -0.40, 0.30), pid=8)                                       # 门把


@motif("axe", "斧头")
def _m_axe():
    # 斧头：粗木柄＋斧头肩＋外张的楔形刃（从柄侧 0.34 张开到刃口 0.68 才不像锤）
    rod((0.0, 0, -0.02), (0.06, 0, 0.94), 0.088, pid=3)
    sph(0.10, (0.0, 0, -0.04), pid=8)
    box((0.26, 0.26, 0.36), (0.02, 0, 0.80), bev=0.05, pid=1)
    frustum(0.34, 0.28, 0.68, 0.09, 0.54, (0.30, 0, 0.80),
            rot=(0, math.radians(92), 0), pid=2, bev=0.02)


@motif("saw", "木锯")
def _m_saw():
    # 木锯：经典手锯——梯形锯身（靠柄高、向尖端收窄）＋一排细密齿＋卷曲木柄＋握把套
    a = math.radians(-14)
    A = (math.cos(a), 0.0, -math.sin(a))
    B = (math.sin(a), 0.0, math.cos(a))

    def P(u, v=0.0):
        return (A[0] * u + B[0] * v, 0.0, 0.58 + A[2] * u + B[2] * v)

    for i, (u, L, h) in enumerate(((-0.20, 0.34, 0.34), (0.10, 0.30, 0.26), (0.38, 0.26, 0.18))):
        box((L, 0.075, h), P(u, 0.02), rot=(0, a, 0), bev=0.02, pid=2)
    for i in range(9):
        blade(0.055, 0.13, P(-0.34 + i * 0.098, -0.10), rot=(math.pi, a, 0), flat=0.5, pid=2)
    tor(0.175, 0.070, P(-0.56, 0.02), rot=(math.radians(90), 0, 0), pid=3)
    box((0.26, 0.10, 0.30), P(-0.46, 0.02), rot=(0, a, 0), bev=0.04, pid=3)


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



@motif("anvil", "铁砧")
def _m_anvil():
    # 锻造/建造 UI：底座+台肩+砧身+角喙
    box((0.30, 0.30, 0.22), (0, 0, 0.11), pid=2)
    box((0.44, 0.36, 0.16), (0, 0, 0.30), pid=2)
    box((0.80, 0.30, 0.20), (0.02, 0, 0.52), bev=0.05, pid=2)
    sph(0.17, (0.52, 0, 0.52), scale=(1.25, 0.55, 0.6), pid=2)                  # 角喙


# ── 物流运输 ────────────────────────────────────────────────────────────────

@motif("door", "木门")
def _m_door():
    # 木门：粗门框＋厚门板＋上下两道长合页＋大金门把（合页是门的记号）
    box((0.18, 0.20, 1.32), (-0.46, 0, 0.66), bev=0.04, pid=7)
    box((0.18, 0.20, 1.32), (0.46, 0, 0.66), bev=0.04, pid=7)
    box((1.12, 0.20, 0.18), (0, 0, 1.34), bev=0.04, pid=7)
    box((0.76, 0.14, 1.18), (0.0, -0.02, 0.62), rot=(0, math.radians(-4), 0), bev=0.05, pid=3)
    for z in (0.96, 0.30):
        box((0.34, 0.06, 0.10), (-0.42, -0.10, z), rot=(0, math.radians(-4), 0), pid=2)
    sph(0.075, (0.30, -0.12, 0.62), pid=8)


@motif("cloth_tunic", "布衣")
def _m_cloth_tunic():
    # 布衣：短袖罩衫——圆身、两只外翻袖口、深色领圈与腰带、下摆外扩
    box((0.62, 0.42, 0.66), (0, 0, 0.56), bev=0.14, pid=6)
    for s in (1, -1):
        rod((0.28 * s, 0, 0.78), (0.62 * s, 0.02, 0.44), 0.135, pid=6)             # 袖子
        tor(0.145, 0.05, (0.62 * s, 0.02, 0.42), rot=(0, math.radians(118 * s), 0), pid=3)
    tor(0.20, 0.062, (0, 0, 0.92), pid=3)                                          # 领圈
    box((0.64, 0.44, 0.14), (0, 0, 0.26), bev=0.05, pid=3)                         # 腰带
    box((0.72, 0.46, 0.16), (0, 0, 0.10), bev=0.06, pid=6)                         # 下摆


@motif("flask", "药瓶")
def _m_flask():
    # 药瓶：圆肚药瓶——瓶身就是药水（绿）、玻璃瓶颈与瓶口、木塞、瓶身一道高光
    _lathe([(0.0, 0.10), (0.28, 0.10), (0.44, 0.26), (0.44, 0.58), (0.26, 0.72),
            (0.0, 0.74)], pid=5)
    cyl(0.13, 0.20, (0, 0, 0.82), pid=1)                                            # 玻璃颈
    tor(0.145, 0.038, (0, 0, 0.90), rot=(0, 0, 0), pid=1)                           # 瓶口
    cyl(0.15, 0.15, (0.02, 0, 0.98), rot=(0, math.radians(6), 0), pid=3)            # 木塞
    box((0.08, 0.06, 0.26), (-0.30, -0.22, 0.44), rot=(0, math.radians(10), 0), pid=6)


@motif("whistle", "哨子")
def _m_whistle():
    # 哨子：侧视的裁判哨——长扁吹嘴从腔体左侧伸出（明显比腔细）、腔顶起一块气室、
    # 腔尾一个大挂环；三段的粗细对比才是哨子的剪影
    box((0.50, 0.36, 0.40), (0.16, 0, 0.44), bev=0.06, pid=8)                      # 哨腔
    box((0.26, 0.30, 0.22), (0.12, 0, 0.70), bev=0.04, pid=8)                       # 气室
    box((0.60, 0.20, 0.13), (-0.32, 0, 0.30), rot=(0, math.radians(-4), 0), bev=0.02,
        pid=8)                                                                     # 长扁吹嘴
    box((0.14, 0.32, 0.26), (-0.10, 0, 0.50), bev=0.01, pid=7)                      # 气口
    tor(0.15, 0.045, (0.46, 0, 0.62), rot=(math.radians(90), 0, 0), pid=2)


@motif("sword", "短剑")
def _m_sword():
    # 短剑：粗亮剑身斜放占满对角线＋胖护手＋短柄＋大金柄尾（护手与柄尾都是放大件）
    a = math.radians(-42)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))

    def P(u, v=0.0):
        return (A[0] * u + B[0] * v, 0.0, A[2] * u + B[2] * v)

    box((0.36, 0.13, 0.84), P(0.52), rot=(0, a, 0), bev=0.07, pid=2, smooth=True)
    blade(0.20, 0.40, P(1.12), rot=(0, a, 0), flat=0.42, pid=0)
    box((0.86, 0.20, 0.18), P(0.0), rot=(0, a, 0), bev=0.06, pid=7, smooth=True)
    box((0.20, 0.17, 0.40), P(-0.30), rot=(0, a, 0), bev=0.06, pid=3, smooth=True)
    sph(0.155, P(-0.58), pid=8)


@motif("arrow", "箭矢")
def _m_arrow():
    # 箭矢：三支箭捆成一束——木杆、钢箭头、三片张开的红尾羽（尾羽是重点，弓上用同款）
    a = math.radians(24)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))
    for off, dl, y in ((-0.20, -0.10, 0.07), (0.20, -0.06, 0.07), (0.0, 0.08, -0.08)):
        L = 0.94 + dl
        cx = A[0] * dl * 0.5 + B[0] * off
        cz = 0.66 + A[2] * dl * 0.5 + B[2] * off
        tail = (cx - A[0] * L * 0.5, y, cz - A[2] * L * 0.5)
        tip = (cx + A[0] * L * 0.5, y, cz + A[2] * L * 0.5)
        rod(tail, tip, 0.042, pid=3, round_ends=False)
        blade(0.115, 0.30, (tip[0] + A[0] * 0.13, y, tip[2] + A[2] * 0.13),
              rot=(0, a, 0), flat=0.45, pid=2)
        for k in range(3):
            ang2 = math.radians(120 * k)
            fv = (B[0] * math.cos(ang2), math.sin(ang2), B[2] * math.cos(ang2))
            fl = (tail[0] + A[0] * 0.16 + fv[0] * 0.055, y + fv[1] * 0.055,
                  tail[2] + A[2] * 0.16 + fv[2] * 0.055)
            blob(0.075, fl, 4, 0.35, 0.9, 1.35, rot=(0, a, 0))                      # 三片尾羽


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
    # 弓箭：弓臂带筋绳缠把与反曲梢＋搭一支与「箭矢」同款的箭（羽毛、箭头同一套做法）
    pts = []
    for i in range(15):
        ang = math.radians(-92 + i * (184 / 14))
        r = 0.66 + 0.05 * math.cos(math.radians(i * 26))
        pts.append((0.24 - math.cos(ang) * r, 0, 0.64 + math.sin(ang) * r))
    tube(pts, 0.080, pid=3, chaikin=2)
    cyl(0.030, 1.26, (0.175, 0, 0.64), pid=6)                                      # 弦
    for zz in (0.50, 0.78):
        tor(0.095, 0.030, (0.02, 0, zz), rot=(math.radians(90), 0, 0), pid=4)       # 缠把
    ang = math.radians(34)
    A = (math.sin(ang), 0.0, math.cos(ang))
    tip = (-0.52 + A[0] * 1.14, 0.14, 0.20 + A[2] * 1.14)
    tail = (-0.52, 0.14, 0.20)
    rod(tail, tip, 0.042, pid=3, round_ends=False)
    blade(0.13, 0.30, (tip[0] + A[0] * 0.14, tip[1], tip[2] + A[2] * 0.14),
          rot=(0, ang, 0), flat=0.45, pid=2)
    for s in (1, -1):
        blob(0.085, (tail[0] + A[0] * 0.14 - s * 0.055, 0.14, tail[2] + A[2] * 0.14),
             4, 0.45, 0.42, 1.45, rot=(0, ang, 0))


@motif("helmet", "头盔")
def _m_helmet():
    # 头盔：桶盔——圆弧顶＋方桶身＋一条横的墨色视缝＋顶上一撮盔缨
    _lathe([(0.0, 0.30), (0.46, 0.30), (0.46, 0.62), (0.40, 0.76), (0.0, 0.78)], pid=2)
    box((0.86, 0.10, 0.30), (0, -0.36, 0.52), bev=0.03, pid=2)
    box((0.66, 0.10, 0.12), (0, -0.40, 0.54), rot=(0, 0, 0), pid=7)                # 视缝
    box((0.10, 0.10, 0.34), (0, -0.40, 0.36), pid=7)                               # 护鼻
    for yy, zz in ((-0.14, 0.86), (0.0, 0.94), (0.14, 0.86)):
        blob(0.11, (0, yy, zz), 4, 0.55, 0.55, 1.35)                               # 盔缨


@motif("mail_shirt", "锁子甲")
def _m_mail_shirt():
    # 锁子甲：短袖甲衣——圆身、两只短袖、深色领口与下摆、胸口一片环列颗粒
    box((0.62, 0.42, 0.64), (0, 0, 0.54), bev=0.12, pid=1)
    for s in (1, -1):
        rod((0.28 * s, 0, 0.74), (0.54 * s, 0.02, 0.52), 0.145, pid=1)
        tor(0.15, 0.045, (0.54 * s, 0.02, 0.50), rot=(0, math.radians(112 * s), 0), pid=7)
    tor(0.21, 0.06, (0, 0, 0.90), pid=7)
    box((0.66, 0.44, 0.12), (0, 0, 0.24), bev=0.04, pid=7)
    for i in range(3):
        for j in range(2):
            sph(0.048, (-0.16 + i * 0.16, -0.20, 0.46 + j * 0.16), pid=0)


@motif("log", "原木")
def _m_log():
    # 原木：三根胖圆木齐端叠成垛，端面盖米白年轮盘（圆端面是它与方木唯一的记号）
    for y, z, r in ((-0.24, 0.26, 0.26), (0.24, 0.26, 0.26), (0.0, 0.74, 0.25)):
        cyl(r, 1.00, (0.0, y, z), rot=(0, math.radians(90), 0), pid=3)
        cyl(r * 0.86, 0.16, (0.46, y, z), rot=(0, math.radians(90), 0), pid=6)
        tor(r * 0.48, 0.055, (0.535, y, z), rot=(0, math.radians(90), 0), pid=3)


@motif("lumber", "木材")
def _m_lumber():
    # 木材：三根胖方木叠成堆（方截面与直角棱＝与圆木的圆身分开）
    box((0.96, 0.34, 0.34), (0.00, -0.22, 0.17), rot=(0, 0, math.radians(2)), bev=0.05,
        pid=3, smooth=True)
    box((0.94, 0.34, 0.34), (0.03, 0.22, 0.17), rot=(0, 0, math.radians(-2)), bev=0.05,
        pid=3, smooth=True)
    box((0.90, 0.36, 0.34), (0.01, 0.00, 0.52), rot=(0, 0, math.radians(-4)), bev=0.05,
        pid=3, smooth=True)


@motif("plank", "木板")
def _m_plank():
    # 木板：三块宽厚板错开叠放（宽而扁的叠层＝与方木的方堆、木梁的单根分开）
    for dx, dz, ry in ((-0.04, 0.000, 4.0), (0.05, 0.145, -3.0), (-0.02, 0.290, 2.0)):
        box((1.02, 0.72, 0.130), (dx, 0, 0.09 + dz), rot=(0, math.radians(ry), 0),
            bev=0.05, pid=3, smooth=True)


@motif("beam", "木梁")
def _m_beam():
    # 木梁：一根方截面大梁斜架着，前端露出米白切口、梁身开一道墨色榫眼，下面垫一块矮墩
    a = math.radians(-18)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))

    def P(u, v=0.0, y=0.0):
        return (A[0] * u + B[0] * v, y, A[2] * u + B[2] * v)

    box((0.44, 0.40, 1.20), P(0.06), rot=(0, a, 0), bev=0.03, pid=3)
    box((0.36, 0.05, 0.34), P(0.66, 0.0, -0.21), rot=(0, a, 0), bev=0.02, pid=6)    # 切口
    box((0.18, 0.06, 0.18), P(-0.28, 0.0, -0.22), rot=(0, a, 0), pid=7)             # 榫眼
    box((0.40, 0.34, 0.22), P(-0.30, 0.0, 0.0), bev=0.04, pid=1)                    # 垫墩


@motif("shingle", "木瓦")
def _m_shingle():
    # 木瓦：一面小坡屋面——两排错缝的木瓦片压在坡上，瓦片下缘露出一道道瓦口
    a = math.radians(46)
    sy, sz = math.cos(a), math.sin(a)
    for row in range(2):
        d = row * 0.30
        off = 0.20 if row % 2 else 0.0
        for i in range(3):
            box((0.40, 0.34, 0.06), (-0.40 + i * 0.40 + off, -0.26 + sy * d, 0.14 + sz * d),
                rot=(a, 0, 0), bev=0.02, pid=3)
    rod((-0.56, -0.30, 0.02), (0.56, -0.30, 0.02), 0.045, pid=3)                   # 檐口
@motif("pole", "木杆")
def _m_pole():
    # 木杆：地上堆着一小堆木杆（五根交叉叠放、端头参差露出切口）
    for i, (x0, z0, x1, z1, y) in enumerate(((-0.62, 0.10, 0.60, 0.26, -0.16),
                                             (-0.58, 0.26, 0.64, 0.44, 0.02),
                                             (-0.60, 0.44, 0.58, 0.62, -0.10),
                                             (-0.54, 0.16, 0.66, 0.34, 0.14),
                                             (-0.62, 0.34, 0.54, 0.50, 0.20))):
        rod((x0, y, z0), (x1, y, z1), 0.085, pid=3)
        for (xx, zz) in ((x1, z1),):
            cyl(0.072, 0.04, (xx, y, zz), rot=(0, math.atan2(x1 - x0, z1 - z0), 0), pid=6)


@motif("thatch", "茅草")
def _m_thatch():
    # 茅草：一捆草黄干草，草梢向上散开成扇形，腰上粗草绳（绳径大过草捆，不穿模）
    frustum(0.30, 0.26, 0.62, 0.40, 0.62, (0, 0, 0.52), pid=8)
    for i in range(9):
        t = i / 8.0
        cap(0.042, 0.34, (-0.30 + t * 0.60, (0.5 - t) * 0.10, 0.98 + math.sin(t * 3.14) * 0.06),
            rot=(0, math.radians(-26 + t * 52), math.radians(-20 + t * 40)), pid=8)
    for i in range(5):
        cap(0.038, 0.20, (-0.16 + i * 0.08, (i % 2 - 0.5) * 0.06, 0.20),
            rot=(0, math.radians(-18 + i * 9), 0), pid=8)
    cyl(0.33, 0.17, (0, 0, 0.50), pid=3)                                            # 草绳
    tor(0.33, 0.045, (0, 0, 0.585), pid=3)


@motif("charcoal", "木炭")
def _m_charcoal():
    # 木炭：三块胖炭块堆＋四片最亮灰反光面（炭身墨黑，靠亮棱在深色底上立住）
    frustum(0.52, 0.46, 0.34, 0.32, 0.40, (-0.16, 0.02, 0.20),
            rot=(math.radians(-8), math.radians(12), math.radians(6)), pid=7, bev=0.04)
    frustum(0.44, 0.42, 0.30, 0.28, 0.38, (0.26, -0.04, 0.19),
            rot=(math.radians(6), math.radians(-14), math.radians(-10)), pid=7, bev=0.04)
    frustum(0.42, 0.38, 0.26, 0.24, 0.40, (0.02, 0.08, 0.56),
            rot=(math.radians(-4), math.radians(18), math.radians(14)), pid=7, bev=0.04)
    box((0.30, 0.14, 0.07), (-0.20, -0.14, 0.34), rot=(math.radians(-8), math.radians(12), math.radians(6)), pid=0)
    box((0.24, 0.13, 0.065), (0.28, -0.16, 0.28), rot=(math.radians(6), math.radians(-14), math.radians(-10)), pid=0)
    box((0.23, 0.13, 0.065), (0.06, -0.06, 0.74), rot=(math.radians(-4), math.radians(18), math.radians(14)), pid=0)
    box((0.14, 0.10, 0.055), (-0.02, -0.18, 0.12), rot=(0, math.radians(-6), math.radians(22)), pid=0)


# ── 小游戏 4/6：铁料与草布线 ───────────────────────────────────────────────
@motif("ingot", "铁锭")
def _m_ingot():
    # 铁锭：两根扁长梯形钢条叠放（下宽上窄的斜壁＋两道水平棱＝锭）
    frustum(1.02, 0.48, 0.88, 0.30, 0.28, (0, -0.06, 0.15),
            rot=(0, 0, math.radians(2)), pid=0, bev=0.02)
    frustum(0.84, 0.42, 0.72, 0.26, 0.26, (0.06, 0.18, 0.42),
            rot=(0, 0, math.radians(-6)), pid=0, bev=0.02)
@motif("nail", "铁钉")
def _m_nail():
    # 铁钉：一体化大钉——平头、粗杆、尖锥一气连成一段（不分件、无接缝）
    import bpy
    t = 22
    A = (math.sin(math.radians(t)), 0.0, math.cos(math.radians(t)))
    bpy.ops.mesh.primitive_cone_add(vertices=6, radius1=0.11, radius2=0.11, depth=0.86,
                                    location=(A[0] * 0.30, 0, 0.44 + A[2] * 0.30),
                                    rotation=(0, math.radians(t), 0))
    shaft = bpy.context.object
    bpy.ops.mesh.primitive_cone_add(vertices=6, radius1=0.11, radius2=0.02, depth=0.34,
                                    location=(A[0] * 0.88, 0, 0.44 + A[2] * 0.88),
                                    rotation=(0, math.radians(t), 0))
    tip = bpy.context.object
    bpy.ops.mesh.primitive_cylinder_add(vertices=6, radius=0.26, depth=0.10,
                                        location=(0, 0, 0.44), rotation=(0, math.radians(t), 0))
    head = bpy.context.object
    for ob in (shaft, tip, head):
        for p in ob.data.polygons:
            p.use_smooth = False
        _base_mat(ob)
        ob["pid"] = 1


@motif("iron_plate", "铁板")
def _m_iron_plate():
    # 铁板：三块厚薄板像扑克牌一样错开叠放（"薄"与"多块"靠叠出来的薄边说话）
    from mathutils import Euler, Matrix, Vector
    base = Euler((math.radians(60), 0, math.radians(30)), 'XYZ')
    M = base.to_matrix()

    def W(u, v, w=0.0):
        p = M @ Vector((u, v, w))
        return (p.x, p.y, p.z)

    for du, dv, dw, spin in ((0.00, 0.00, 0.00, 0.0),
                             (0.18, -0.11, 0.085, 7.0),
                             (-0.15, 0.13, 0.170, -9.0)):
        R = M @ Matrix.Rotation(math.radians(spin), 3, 'Z') @ Matrix.Rotation(math.radians(spin * 0.8), 3, 'X')
        box((1.02, 0.80, 0.075), W(du, dv, dw), rot=tuple(R.to_euler('XYZ')), bev=0.02, pid=1)


@motif("spearhead", "铁矛头")
def _m_spearhead():
    # 铁矛头：宽叶矛头（上尖下收）＋一圈粗銎口（叶要宽厚、銎要短）
    blade(0.42, 0.86, (0, 0, 0.86), flat=0.34, pid=2)
    blade(0.42, 0.46, (0, 0, 0.24), rot=(math.radians(180), 0, 0), flat=0.34, pid=2)
    cyl(0.15, 0.26, (0, 0, 0.10), pid=1)
    tor(0.17, 0.055, (0, 0, 0.22), rot=(math.radians(90), 0, 0), pid=2)


@motif("arrowhead", "铁箭头")
def _m_arrowhead():
    # 铁箭头：三枚宽三角箭头聚成一堆、尖朝上、边缘干净（没有倒钩毛刺）
    for x, z, t, s in ((-0.28, 0.08, math.radians(-12), 0.92),
                       (0.28, 0.06, math.radians(11), 0.92),
                       (0.0, 0.44, math.radians(0), 1.12)):
        blade(0.24 * s, 0.62 * s, (x, 0, z), rot=(0, t, 0), flat=0.40, pid=1)


@motif("rope", "绳索")
def _m_rope():
    # 绳索：盘成三圈的一卷绳＋垂下的绳头（三圈都露出来才是一卷绳）
    for i, (dx, dz, y) in enumerate(((0.00, 0.02, -0.09), (0.02, 0.00, 0.02),
                                     (0.04, -0.02, 0.13))):
        tor(0.42 - i * 0.02, 0.105, (dx, y, 0.62 + dz), rot=(math.radians(90), 0, 0), pid=6)
    tube([(0.42, -0.06, 0.38), (0.54, -0.04, 0.16), (0.42, -0.02, -0.02),
          (0.22, 0.0, 0.02)], 0.10, pid=6, chaikin=2)


@motif("thread", "线")
def _m_thread():
    # 线：胖线轴——绕满线的筒身＋上下木盘＋拖出的一截线头（轴＝与绳圈分开）
    cyl(0.30, 0.60, (0, 0, 0.56), pid=6)
    cyl(0.42, 0.13, (0, 0, 0.24), pid=3)
    cyl(0.42, 0.13, (0, 0, 0.90), pid=3)
    cyl(0.11, 0.94, (0, 0, 0.56), pid=3)
    tube([(0.28, -0.18, 0.52), (0.50, -0.26, 0.38), (0.56, -0.28, 0.18),
          (0.42, -0.26, 0.08)], 0.050, pid=6, chaikin=2)


@motif("cloth", "布")
def _m_cloth():
    # 布：一块垂搭下来的布——布面有起伏的褶、上沿翻卷、一角垂到地上
    blob(0.46, (0.06, 0, 0.50), 6, 1.10, 0.62, 0.95)
    blob(0.30, (-0.30, 0.04, 0.72), 6, 0.85, 0.55, 0.75)
    blob(0.26, (0.40, 0.02, 0.36), 6, 0.80, 0.55, 0.80)
    box((0.86, 0.40, 0.16), (-0.02, 0, 0.20), rot=(0, math.radians(-4), math.radians(3)),
        bev=0.06, pid=6)
    box((0.30, 0.36, 0.20), (0.42, 0.0, 0.10), rot=(0, math.radians(10), 0), bev=0.05, pid=6)


@motif("scale_armor", "甲片")
def _m_scale_armor():
    # 甲片：四片胖甲片上排压住下排、下缘露一道扇贝边（片少了才在 20px 站得住）
    for row in range(2):
        for col in range(2):
            x = -0.24 + col * 0.48 + (0.24 if row % 2 else 0.0)
            z = 0.34 + row * 0.38
            frustum(0.40, 0.10, 0.60, 0.10, 0.52, (x, row * 0.14 - 0.07, z), pid=1, bev=0.04)


# ── 小游戏 5/6：文书、组织与杂项 ───────────────────────────────────────────
@motif("ledger", "账本", az=20, el=10, key_e=6.0, fake=(0.10, 0.05, 0.38), classic=True)
def _m_ledger():
    box((0.82, 0.20, 1.02), (0, 0, 0.55), bev=0.05, pid=4)
    box((0.74, 0.14, 0.94), (0.03, -0.05, 0.55), pid=6)
    box((0.10, 0.24, 1.04), (-0.22, 0, 0.55), pid=8)




@motif("books", "两本书", az=20, el=12, key_e=6.0)
def _m_books():
    # 书口白页右侧外露（旧白页顶面外露读成夹心蛋糕层）
    box((0.92, 0.66, 0.18), (0, 0, 0.10), bev=0.03, pid=4)                      # 红封面壳
    box((0.78, 0.52, 0.12), (0.08, 0, 0.11), pid=6)                             # 书口白页外露
    box((0.80, 0.56, 0.16), (0.02, 0.02, 0.30), rot=(0, 0, math.radians(12)),
        bev=0.03, pid=9)                                                        # 蓝封面斜叠
    box((0.68, 0.44, 0.10), (0.09, 0.02, 0.31), rot=(0, 0, math.radians(12)), pid=6)
    box((0.14, 0.34, 0.05), (-0.04, -0.06, 0.42), rot=(0, 0, math.radians(12)), pid=8)  # 书签带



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



@motif("magnifier", "放大镜")
def _m_magnifier():
    # 细环+淡蓝镜片+细长柄（旧粗环奶白镜片+粗柄读成平底锅）
    tor(0.40, 0.06, (0, 0, 0.72), rot=(math.radians(90), 0, 0), pid=2)
    cyl(0.37, 0.035, (0, 0, 0.72), rot=(math.radians(90), 0, 0), pid=9)         # 淡蓝镜片
    tube([(0.16, 0, 0.44), (0.32, 0, 0.22), (0.54, 0, -0.12)], 0.045, pid=3, chaikin=2)
    sph(0.05, (-0.13, -0.02, 0.86), pid=6)                                      # 镜面高光





@motif("tech_tree", "科技树")
def _m_tech_tree():
    # 科技树：一根主干上分三层节点——底层一颗实心节点、中层两颗、顶层三颗，节点之间连枝
    rod((0, 0, -0.02), (0.02, 0, 0.44), 0.10, pid=3)
    nodes = [((0.02, 0.52), 0.15), ((-0.26, 0.74), 0.13), ((0.28, 0.78), 0.13),
             ((-0.42, 1.02), 0.115), ((0.02, 1.10), 0.135), ((0.44, 1.02), 0.115)]
    edges = [((0.02, 0.52), (-0.26, 0.74)), ((0.02, 0.52), (0.28, 0.78)),
             ((-0.26, 0.74), (-0.42, 1.02)), ((-0.26, 0.74), (0.02, 1.10)),
             ((0.28, 0.78), (0.02, 1.10)), ((0.28, 0.78), (0.44, 1.02))]
    for (x0, z0), (x1, z1) in edges:
        rod((x0, 0, z0), (x1, 0, z1), 0.042, pid=3)
    for (x, z), r in nodes:
        blob(r, (x, 0, z), 5, 1.0, 0.95, 1.0)


@motif("window", "窗扇")
def _m_window():
    # 窗扇：西幻拱窗——细棕木拱框（框比窗纸窄）、大片米白窗纸、细十字格棂、外挑窗台
    yaw = math.radians(-14)
    c, s2 = math.cos(yaw), math.sin(yaw)

    def R(x, z, y=0.0):
        return (x * c - y * s2, x * s2 + y * c, z)

    box((0.62, 0.05, 0.74), R(0, 0.38, 0.10), rot=(0, 0, yaw), pid=6)
    blob(0.31, R(0, 0.74, 0.10), 6, 1.0, 0.17, 1.0, rot=(0, 0, yaw))
    for sx in (-1, 1):
        box((0.15, 0.20, 1.04), R(0.40 * sx, 0.34), rot=(0, 0, yaw), bev=0.02, pid=3)
    box((0.96, 0.22, 0.16), R(0, -0.08), rot=(0, 0, yaw), bev=0.02, pid=3)
    tube([R(-0.40, 0.82), R(-0.28, 1.08), R(0, 1.16), R(0.28, 1.08), R(0.40, 0.82)],
         0.075, pid=3, chaikin=2)
    box((0.075, 0.16, 0.86), R(0, 0.34, -0.03), rot=(0, 0, yaw), pid=3)
    box((0.74, 0.16, 0.075), R(0, 0.34, -0.03), rot=(0, 0, yaw), pid=3)


@motif("envelope", "信封")
def _m_envelope():
    # 信封：厚纸信封＋向下翻开的三角盖（盖尖压着火漆）＋露出一角的信纸
    box((1.00, 0.20, 0.70), (0, 0, 0.38), bev=0.04, pid=6)
    blade(0.50, 0.42, (0, -0.13, 0.70), rot=(math.radians(180), 0, 0), flat=0.20, pid=6)
    box((0.58, 0.04, 0.40), (0, -0.06, 0.80), rot=(math.radians(-8), 0, 0), bev=0.01, pid=6)
    cyl(0.135, 0.09, (0, -0.15, 0.68), rot=(math.radians(90), 0, 0), pid=4)


@motif("drum", "战鼓")
def _m_drum():
    # 战鼓：车削鼓身＋两面米白鼓皮＋侧面一圈粗绳绕成的 Z 字＋两支鼓槌斜搭在鼓上
    _lathe([(0.0, 0.10), (0.40, 0.10), (0.52, 0.24), (0.52, 0.54),
            (0.40, 0.68), (0.0, 0.68)], pid=4)
    cyl(0.46, 0.10, (0, 0, 0.70), pid=6)
    cyl(0.46, 0.10, (0, 0, 0.07), pid=6)
    for i in range(6):
        a0 = math.radians(i * 60 + 10)
        a1 = math.radians(i * 60 + 50)
        tube([(math.cos(a0) * 0.535, math.sin(a0) * 0.535, 0.62),
              (math.cos((a0 + a1) / 2) * 0.555, math.sin((a0 + a1) / 2) * 0.555, 0.40),
              (math.cos(a1) * 0.535, math.sin(a1) * 0.535, 0.16)], 0.036, pid=3, chaikin=1)
    rod((0.26, 0.10, 0.74), (0.62, 0.34, 1.02), 0.045, pid=3)
    sph(0.075, (0.64, 0.36, 1.04), pid=6)


@motif("maproll", "卷地图", az=20, el=12, key_e=6.0)
def _m_maproll():
    # 卷地图：胖纸卷＋两道红封带＋露出的纸边（纸卷滚圆、封带粗）
    cyl(0.30, 1.06, (0, 0, 0.62), rot=(0, math.radians(90), 0), pid=6)
    cyl(0.315, 0.10, (0.30, 0, 0.62), rot=(0, math.radians(90), 0), pid=4)
    cyl(0.315, 0.10, (-0.30, 0, 0.62), rot=(0, math.radians(90), 0), pid=4)
    cyl(0.20, 0.10, (0.545, 0, 0.62), rot=(0, math.radians(90), 0), pid=3)


@motif("medal", "奖章", az=14, el=8, key_e=7.0)
def _m_medal():
    # 奖章：大金牌＋红绶带＋星形浮雕（牌面占画幅六成，绶带短而宽）
    box((0.36, 0.12, 0.46), (-0.19, 0.02, 0.90), rot=(0, math.radians(9), 0), bev=0.04, pid=4)
    box((0.36, 0.12, 0.46), (0.19, 0.02, 0.90), rot=(0, math.radians(-9), 0), bev=0.04, pid=4)
    cyl(0.50, 0.16, (0, 0, 0.48), rot=(math.radians(90), 0, 0), pid=8)
    tor(0.50, 0.05, (0, 0, 0.48), rot=(math.radians(90), 0, 0), pid=7)
    pts = []
    for k in range(10):
        ang = math.radians(90 + k * 36)
        r = 0.26 if k % 2 == 0 else 0.115
        pts.append((math.cos(ang) * r, math.sin(ang) * r, 0.095))
    tube(pts, 0.038, pid=6, chaikin=0, closed=True,
         loc=(0, 0, 0.48), rot=(math.radians(90), 0, 0))


# ── 小游戏 6/6：营建、物料与角色 ───────────────────────────────────────────
@motif("pick", "十字镐")
def _m_pick():
    cyl(0.07, 1.15, (0, 0, 0), rot=(0, 0, math.radians(20)), pid=3)
    # 镐头=单根弯管贯穿柄顶（旧三块 box 左翼与中块不重叠=分离观感）
    tube([(-0.60, 0, 0.26), (-0.32, 0, 0.45), (0.02, 0, 0.53),
          (0.36, 0, 0.45), (0.62, 0, 0.22)], 0.075, pid=2, chaikin=2)



@motif("shovel", "铁锹")
def _m_shovel():
    # 铁锹：介于新旧之间——圆角方铲头（带一道踏肩）＋木柄＋D 形握把
    blade(0.34, 0.34, (0, 0, 0.06), rot=(math.radians(180), 0, 0), flat=0.30, pid=2)
    box((0.50, 0.10, 0.34), (0, 0, 0.34), bev=0.06, pid=2)
    box((0.34, 0.11, 0.14), (0, 0, 0.56), bev=0.04, pid=1)
    rod((0, 0, 0.56), (0, 0, 1.00), 0.075, pid=3)
    tor(0.165, 0.062, (0, 0, 1.12), rot=(math.radians(90), 0, 0), pid=3)


@motif("handcart", "手推车")
def _m_handcart():
    # 手推车：独轮斗车——前一只大轮、后两只短脚、上宽下窄的木斗、两根推把、斗里一袋货
    frustum(0.60, 0.50, 0.92, 0.66, 0.44, (0.04, 0, 0.66), pid=3, bev=0.04)
    cyl(0.32, 0.14, (0.50, 0, 0.32), rot=(math.radians(90), 0, 0), pid=7)           # 大轮
    cyl(0.11, 0.17, (0.50, 0, 0.32), rot=(math.radians(90), 0, 0), pid=8)
    for s in (1, -1):
        rod((-0.36, 0.22 * s, 0.42), (-0.44, 0.22 * s, 0.02), 0.045, pid=3)         # 支脚
        rod((-0.30, 0.26 * s, 0.56), (-0.72, 0.30 * s, 0.66), 0.050, pid=3)         # 推把
    blob(0.22, (-0.02, 0, 0.92), 6, 1.25, 0.9, 0.75)                               # 斗里的麻袋


@motif("stone_block", "石料")
def _m_stone_block():
    # 切方石材：大方块+顶上小方错叠
    box((0.80, 0.55, 0.42), (-0.04, 0, 0.23), bev=0.07, pid=1)
    box((0.42, 0.38, 0.28), (0.20, 0.06, 0.60), rot=(0, 0, math.radians(16)), bev=0.06, pid=1)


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

@motif("people", "人口")
def _m_people():
    # 人口：三个并排的小人半身（大圆头＋溜肩），中间略高、领口红点
    for x, z, s, y in ((-0.42, 0.0, 0.92, 0.05), (0.0, 0.14, 1.08, -0.08),
                       (0.42, 0.0, 0.92, 0.05)):
        blob(0.27 * s, (x, y, 0.30 + z), 6, 1.05, 0.78, 0.95)
        blob(0.185 * s, (x, y, 0.66 + z * 1.1), 6, 1.0, 1.0, 1.0)
        blob(0.10 * s, (x, y - 0.04, 0.46 + z * 1.1), 4, 1.5, 0.6, 0.55)


@motif("ore", "矿石")
def _m_ore():
    # 矿石：一块裂开的岩块，从裂缝里炸出一簇大小不一的水晶（大中小三根＋两根碎晶）
    blob(0.34, (0, 0, 0.14), 1, 1.45, 1.0, 0.58)
    box((0.20, 0.16, 0.16), (-0.26, 0.02, 0.26), rot=(0, math.radians(-16), math.radians(12)),
        bev=0.03, pid=1)
    crystal(0.17, 0.30, 0.40, (0.02, 0.0, 0.30), rot=(math.radians(-6), math.radians(8), 0), pid=9)
    crystal(0.13, 0.20, 0.34, (0.30, -0.04, 0.24), rot=(math.radians(18), math.radians(14), math.radians(-20)), pid=9)
    crystal(0.10, 0.14, 0.26, (-0.24, -0.08, 0.22), rot=(math.radians(-16), math.radians(-14), math.radians(22)), pid=5)
    crystal(0.07, 0.10, 0.18, (0.14, 0.10, 0.16), rot=(math.radians(24), math.radians(6), math.radians(10)), pid=9)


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



@motif("boat", "小木船")
def _m_boat():
    # 小木船：胖月牙船身（两头翘）＋一块大三角帆＋粗桅杆＋船头小旗
    _lathe([(0.0, 0.02), (0.26, 0.02), (0.52, 0.20), (0.56, 0.34), (0.44, 0.46),
            (0.0, 0.46)], pid=3)
    box((1.06, 0.44, 0.10), (0, 0, 0.44), bev=0.04, pid=6)                         # 舷边
    rod((0.0, 0, 0.46), (0.02, 0, 1.18), 0.06, pid=3)
    blade(0.34, 0.66, (0.30, -0.04, 0.88), rot=(0, math.radians(84), 0), flat=0.12, pid=6)
    blade(0.22, 0.50, (-0.22, -0.04, 0.82), rot=(0, math.radians(-84), 0), flat=0.12, pid=4)
    blob(0.075, (0.02, 0, 1.24), 4, 1.3, 0.3, 1.0)


@motif("wagon", "货运板车")
def _m_wagon():
    # 货运板车：厚车厢＋四只大轮＋前挡板＋一根车辕＋车上两只木箱（部件少而大）
    box((1.00, 0.76, 0.26), (0, 0, 0.54), bev=0.05, pid=3)
    box((0.16, 0.76, 0.40), (0.42, 0, 0.82), bev=0.04, pid=3)
    for x in (-0.30, 0.30):
        for y in (-0.44, 0.44):
            cyl(0.32, 0.20, (x, y, 0.32), rot=(math.radians(90), 0, 0), pid=7)
            cyl(0.11, 0.23, (x, y, 0.32), rot=(math.radians(90), 0, 0), pid=8)
    rod((-0.48, 0, 0.56), (-0.96, 0, 0.40), 0.06, pid=3)
    box((0.40, 0.50, 0.34), (-0.18, -0.10, 0.86), bev=0.04, pid=6)
    box((0.34, 0.42, 0.30), (0.14, 0.14, 0.84), rot=(0, 0, math.radians(10)), bev=0.04, pid=8)


@motif("sack", "麻袋")
def _m_sack():
    # 麻袋：软麻布袋子——袋身鼓、袋身有竖向布褶、袋口束起、绳头垂下
    blob(0.46, (0, 0, 0.40), 6, 1.0, 0.95, 1.0)
    for k in range(6):
        ang = math.radians(k * 60 + 10)
        blob(0.15, (math.cos(ang) * 0.36, math.sin(ang) * 0.34, 0.34), 6, 0.65, 0.65, 1.5,
             rot=(math.radians(6), 0, ang))
    cyl(0.16, 0.22, (0, 0, 0.86), pid=6)
    tor(0.175, 0.050, (0, 0, 0.90), rot=(0, 0, 0), pid=3)
    blob(0.13, (0, 0, 1.02), 6, 0.95, 0.9, 0.8)
    tube([(0.16, 0, 0.94), (0.28, -0.04, 0.78), (0.24, -0.02, 0.62)], 0.032, pid=3, chaikin=2)
@motif("crate", "板条箱")
def _m_crate():
    # 板条箱：四角立柱＋正面与侧面各三道横板条（条间留缝）＋顶框
    for sx in (-1, 1):
        for sy in (-1, 1):
            box((0.14, 0.14, 0.92), (0.40 * sx, 0.40 * sy, 0.46), bev=0.03, pid=3)
    for z in (0.14, 0.44, 0.74):
        box((0.80, 0.09, 0.20), (0, -0.42, z), bev=0.02, pid=3)
        box((0.09, 0.80, 0.20), (-0.42, 0, z), bev=0.02, pid=3)
    for z in (0.16, 0.76):
        box((0.94, 0.09, 0.10), (0, 0.42, z), bev=0.02, pid=3)
        box((0.09, 0.94, 0.10), (0.42, 0, z), bev=0.02, pid=3)
    box((0.98, 0.98, 0.10), (0, 0, 0.90), bev=0.03, pid=3)                          # 顶框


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



@motif("signpost", "路牌")
def _m_signpost():
    # 路牌：粗木柱＋两块都朝右的箭头木牌（上下叠着、各差一点角度）＋柱顶木球
    rod((-0.30, 0, -0.02), (-0.28, 0, 1.02), 0.080, pid=3)
    sph(0.105, (-0.28, 0, 1.10), pid=3)
    for zz, sgn, wid in ((0.86, 1, 0.50), (0.54, 1, 0.42)):
        cx = -0.28 + wid * 0.5 + 0.10
        box((wid, 0.15, 0.28), (cx, 0, zz), rot=(0, 0, math.radians(-2 * sgn)), bev=0.03, pid=6)
        blade(0.21, 0.28, (cx + wid * 0.5 + 0.02, 0, zz), rot=(0, math.radians(90), 0),
              flat=0.66, pid=6)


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



@motif("canteen", "水壶")
def _m_canteen():
    # 水壶：陶/玻璃扁壶——壶身是看得见的水（蓝）、细瓶颈与壶口、木塞、一圈皮背带
    _lathe([(0.0, 0.12), (0.26, 0.12), (0.40, 0.28), (0.40, 0.62), (0.28, 0.74),
            (0.0, 0.76)], pid=9)
    cyl(0.13, 0.18, (0, 0, 0.80), pid=1)
    tor(0.145, 0.040, (0, 0, 0.89), rot=(0, 0, 0), pid=1)
    cyl(0.145, 0.13, (0.02, 0, 0.96), rot=(0, math.radians(6), 0), pid=3)
    tor(0.415, 0.052, (0, 0, 0.44), pid=3)
    box((0.07, 0.06, 0.16), (-0.32, -0.28, 0.52), rot=(0, math.radians(14), 0), pid=6)


@motif("bread", "面包")
def _m_bread():
    # 面包：一条圆鼓的辫子面包——中段最鼓、两头收细、表面三道深割口露出内瓤
    cap(0.24, 0.86, (0, 0, 0.40), rot=(0, math.radians(90), math.radians(-32)), pid=8)
    for t in (-0.26, 0.0, 0.26):
        blob(0.155, (t, -0.02, 0.50 + abs(t) * 0.10), 6, 1.0, 0.85, 1.0)
    for t in (-0.20, 0.02, 0.24):
        box((0.10, 0.10, 0.26), (t, -0.16, 0.52), rot=(0, math.radians(16), math.radians(74)),
            bev=0.02, pid=3)


@motif("gold_coin", "金币")
def _m_gold_coin():
    # 金币：一小堆金币——底下一层三枚平躺、上面两枚叠着、顶一枚斜靠，币面有内环
    for i, (x, z, y) in enumerate(((-0.34, 0.10, 0.0), (0.02, 0.10, 0.06), (0.36, 0.10, 0.0))):
        cyl(0.30, 0.13, (x, y, z), rot=(math.radians(86), 0, math.radians(-6 + i * 6)), pid=8)
        tor(0.21, 0.035, (x, y - 0.07, z), rot=(math.radians(86), 0, 0), pid=7)
    for x, z in ((-0.16, 0.34), (0.20, 0.32)):
        cyl(0.29, 0.12, (x, 0.02, z), rot=(math.radians(84), 0, math.radians(4)), pid=8)
        tor(0.20, 0.033, (x, -0.05, z), rot=(math.radians(84), 0, 0), pid=7)
    cyl(0.28, 0.14, (0.0, 0.0, 0.58), rot=(math.radians(62), 0, math.radians(-16)), pid=8)
    tor(0.19, 0.033, (0.0, -0.06, 0.62), rot=(math.radians(62), 0, math.radians(-16)), pid=7)


@motif("fish", "小鱼干")
def _m_fish():
    # 小鱼干：压扁的风干鱼——扁平褐色鱼身、背上一道剖口、大尾鳍张开、一颗凹眼
    blob(0.30, (0.12, 0, 0.50), 3, 1.75, 0.30, 0.85)
    for sz in (1, -1):
        blade(0.17, 0.36, (-0.46, 0, 0.50 + 0.17 * sz), rot=(0, math.radians(-96), 0),
              flat=0.28, pid=3)
    box((0.52, 0.06, 0.08), (0.10, -0.02, 0.72), rot=(0, math.radians(-4), 0), bev=0.02, pid=1)
    sph(0.065, (0.40, -0.10, 0.56), pid=7)


@motif("apple", "苹果")
def _m_apple():
    # 苹果：经典苹果形——上下两个凹窝、圆鼓的果身、粗短梗、一片大叶
    blob(0.44, (0, 0, 0.48), 4, 1.0, 0.96, 0.9)
    blob(0.20, (0, 0, 0.78), 4, 1.3, 1.2, 0.5)                                      # 顶部凹窝
    cyl(0.045, 0.22, (0.02, 0, 0.86), rot=(0, math.radians(8), 0), pid=3)           # 梗
    blob(0.20, (0.22, 0.0, 0.92), 5, 1.45, 0.35, 0.7, rot=(0, 0, math.radians(24)))
    blob(0.09, (-0.18, -0.30, 0.66), 6, 1.0, 0.4, 0.7)                              # 高光


@motif("teacup", "茶杯")
def _m_teacup():
    # 茶杯：胖茶杯（上宽下窄）＋茶面＋粗把手＋碟子（碟在下、茶面比杯口小）
    cyl(0.46, 0.10, (0, 0, 0.06), pid=6)                                          # 碟
    frustum(0.34, 0.34, 0.48, 0.48, 0.46, (0, 0, 0.34), pid=6)                    # 杯身
    cyl(0.40, 0.06, (0, 0, 0.56), pid=8)                                          # 茶面
    tor(0.17, 0.068, (0.44, 0, 0.36), rot=(math.radians(90), 0, 0), pid=6)        # 把手


@motif("dango", "团子串")
def _m_dango():
    cyl(0.045, 1.15, (0, 0, 0.52), rot=(0, math.radians(22), 0), pid=3)
    for i, (pid, z) in enumerate(((6, 0.30), (5, 0.62), (4, 0.94))):
        sph(0.21, (math.sin(math.radians(22)) * (z - 0.52), 0, z), segs=(48, 32), pid=pid)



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



@motif("crown", "王冠")
def _m_crown():
    # 王冠：金冠圈＋五个尖顶（每个尖上一颗小球）＋冠圈上一排宝石＋内衬红绒
    cyl(0.52, 0.30, (0, 0, 0.30), pid=8)
    for k in range(5):
        ang = math.radians(-60 + k * 40)
        blob(0.115, (math.cos(ang) * 0.42, math.sin(ang) * 0.42, 0.60), 8, 0.85, 0.85, 1.75)
        sph(0.065, (math.cos(ang) * 0.44, math.sin(ang) * 0.44, 0.80), pid=4)
    for k in range(4):
        ang = math.radians(-45 + k * 30)
        sph(0.055, (math.cos(ang) * 0.50, math.sin(ang) * 0.50, 0.30), pid=[4, 9, 5, 4][k])
    cyl(0.44, 0.24, (0, 0, 0.34), pid=4)




@motif("moneybag", "钱袋")
def _m_moneybag():
    # 钱袋：软布钱袋——袋身鼓、布褶从上往下散开、袋口拧成一把、绳头垂下来
    blob(0.46, (0, 0, 0.44), 3, 1.05, 0.9, 1.05)
    for k in range(5):
        ang = math.radians(k * 72 + 18)
        blob(0.16, (math.cos(ang) * 0.34, math.sin(ang) * 0.30 - 0.02, 0.34 + math.sin(ang) * 0.06),
             3, 0.7, 0.7, 1.4, rot=(math.radians(8), 0, ang))
    cyl(0.15, 0.20, (0, 0, 0.92), rot=(0, math.radians(4), 0), pid=3)
    tor(0.165, 0.045, (0, 0, 0.96), rot=(0, math.radians(4), 0), pid=7)
    tube([(0.16, 0, 1.02), (0.30, -0.04, 0.86), (0.26, -0.02, 0.70)], 0.035, pid=7, chaikin=2)
    blob(0.12, (0, 0, 1.06), 3, 0.9, 0.9, 0.7)


@motif("scale", "天平")
def _m_scale():
    # 天平：粗立柱＋一根横梁＋两只大秤盘（盘要大、横梁要粗）
    box((0.34, 0.34, 0.14), (0, 0, 0.07), bev=0.05, pid=2, smooth=True)
    rod((0, 0, 0.12), (0, 0, 0.92), 0.085, pid=2)
    box((1.10, 0.12, 0.13), (0, 0, 0.94), rot=(0, 0, math.radians(-3)), bev=0.04, pid=8,
        smooth=True)
    for sx in (-1, 1):
        rod((0.52 * sx, 0, 0.90), (0.52 * sx, 0, 0.54), 0.025, pid=7)
        frustum(0.30, 0.30, 0.42, 0.42, 0.12, (0.52 * sx, 0, 0.46), pid=8)


@motif("star_badge", "星章", az=14, el=8, key_e=7.0)
def _m_star_badge():
    # 星章：红绶带折成 V＋一枚厚五角星（星角圆钝、有厚度、带一圈内棱）
    for s in (1, -1):
        box((0.30, 0.14, 0.44), (0.14 * s, 0.02, 1.00), rot=(0, math.radians(-12 * s), 0),
            bev=0.03, pid=4)
    pts = []
    for k in range(10):
        ang = math.radians(90 + k * 36)
        r = 0.46 if k % 2 == 0 else 0.20
        pts.append((math.cos(ang) * r, math.sin(ang) * r))
    pts2 = [(x * 0.72, y * 0.72) for x, y in pts]
    for ring_pts, ext, bev in ((pts, 0.20, 0.055), (pts2, 0.24, 0.030)):
        import bpy
        cu = bpy.data.curves.new('star', 'CURVE')
        spl = cu.splines.new('POLY')
        spl.points.add(len(ring_pts) - 1)
        for i, (x, y) in enumerate(ring_pts):
            spl.points[i].co = (x, y, 0.0, 1.0)
        spl.use_cyclic_u = True
        cu.extrude = ext
        cu.bevel_depth = bev
        cu.fill_mode = 'BOTH'
        ob = bpy.data.objects.new('Star', cu)
        bpy.context.scene.collection.objects.link(ob)
        ob = _finish(ob, 8 if ring_pts is pts else 0)
        ob.rotation_euler = (math.radians(90), 0, 0)
        ob.location = (0, 0, 0.52)


@motif("erlenmeyer", "锥形瓶")
def _m_erlenmeyer():
    # 锥形瓶：与药瓶同一套玻璃语言——薄壁锥形瓶身、里面的绿药液、短颈与瓶口
    _lathe([(0.0, 0.08), (0.30, 0.08), (0.62, 0.62), (0.62, 0.70), (0.56, 0.70),
            (0.56, 0.64), (0.26, 0.14), (0.0, 0.14)], pid=1)
    _lathe([(0.0, 0.10), (0.28, 0.10), (0.50, 0.46), (0.50, 0.50), (0.0, 0.50)], pid=5)
    cyl(0.13, 0.26, (0, 0, 0.80), pid=1)
    tor(0.135, 0.035, (0, 0, 0.92), pid=6)


@motif("testrack", "试管架")
def _m_testrack():
    # 试管架：木架＋三支薄壁玻璃试管（玻璃是空心环、里面看得到药液）＋顶孔板
    box((0.96, 0.46, 0.12), (0, 0, 0.06), bev=0.03, pid=3)
    box((0.96, 0.12, 0.44), (0, 0.20, 0.30), bev=0.03, pid=3)
    box((0.96, 0.12, 0.10), (0, -0.22, 0.62), bev=0.02, pid=3)
    for i, x in enumerate((-0.30, 0.0, 0.30)):
        ring(0.115, 0.092, 0.52, (x, 0, 0.38), pid=1)                               # 玻璃管壁
        cyl(0.09, 0.02, (x, 0, 0.13), pid=1)                                        # 管底
        cyl(0.088, 0.24, (x, 0, 0.24), pid=[9, 5, 4][i])                            # 药液
        tor(0.113, 0.022, (x, 0, 0.64), rot=(0, 0, 0), pid=6)                       # 管口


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



@motif("bandage", "绷带")
def _m_bandage():
    # 绷带：胖白绷带卷＋卷心＋垂下一截＋正面大红十字（十字要凸出卷面）
    cyl(0.34, 0.40, (0, 0, 0.40), rot=(0, math.radians(90), 0), pid=6)
    cyl(0.15, 0.44, (0, 0, 0.40), rot=(0, math.radians(90), 0), pid=1)
    box((0.32, 0.07, 0.34), (0.02, -0.28, 0.14), rot=(math.radians(-14), 0, 0), bev=0.03, pid=6)
    box((0.34, 0.05, 0.11), (0, -0.375, 0.40), pid=4)
    box((0.11, 0.05, 0.34), (0, -0.375, 0.40), pid=4)


@motif("gear", "齿轮")
def _m_gear():
    # 盘面=环形平板（中心物理镂空，孔径=原轴毂区域）：轴毂/轴孔圆柱整体退役，
    # 只剩灰色轮盘+齿，中心真孔穿透（见背景，非深色贴片伪装）
    ring(0.52, 0.17, 0.22, (0, 0, 0.45), rot=(math.radians(90), 0, 0), pid=2)
    for i in range(8):
        a = math.radians(i * 45)
        box((0.20, 0.18, 0.16), (math.cos(a) * 0.60, 0, 0.45 + math.sin(a) * 0.60),
            rot=(0, -a, 0), pid=2)
@motif("telescope", "望远镜")
def _m_telescope():
    d = (math.cos(math.radians(28)), 0, math.sin(math.radians(28)))
    cyl(0.19, 0.52, (d[0] * -0.50, 0, 0.62 + d[2] * -0.50), rot=(0, math.radians(62), 0), pid=2)
    cyl(0.15, 0.50, (d[0] * 0.02, 0, 0.62 + d[2] * 0.02), rot=(0, math.radians(62), 0), pid=8)
    cyl(0.115, 0.46, (d[0] * 0.52, 0, 0.62 + d[2] * 0.52), rot=(0, math.radians(62), 0), pid=2)
    sph(0.10, (d[0] * -0.82, 0, 0.62 + d[2] * -0.82), pid=7)


# ── 战斗 ────────────────────────────────────────────────────────────────────

@motif("sling", "弹弓")
def _m_sling():
    # 弹弓：粗丫杈（两根上翘臂＋粗柄）＋两根皮筋连着一张皮兜＋兜里一颗石弹
    rod((0, 0, 0.04), (0, 0, 0.50), 0.125, pid=3)
    for s in (1, -1):
        rod((0, 0, 0.44), (0.30 * s, 0, 1.00), 0.095, pid=3)
        tor(0.055, 0.024, (0.30 * s, 0, 1.00), rot=(0, math.radians(-30 * s), 0), pid=7)
    tube([(-0.30, 0, 1.00), (-0.16, 0.02, 0.76), (0.0, 0.02, 0.66),
          (0.16, 0.02, 0.76), (0.30, 0, 1.00)], 0.030, pid=7, chaikin=2)           # 皮筋
    blob(0.16, (0, 0.04, 0.64), 4, 1.0, 0.55, 0.9)                                 # 皮兜
    blob(0.13, (0, -0.06, 0.66), 1, 1.0, 0.9, 0.95)                                # 石弹


@motif("cannon", "小炮")
def _m_cannon():
    # 小炮：长炮筒朝右上、黑炮口、两只大轮、木炮架、尾球（筒细长才不像木桶）
    ax = math.radians(62)
    A = (math.sin(ax), 0.0, math.cos(ax))
    rod((-A[0] * 0.52, 0, 0.54 - A[2] * 0.52), (A[0] * 0.46, 0, 0.54 + A[2] * 0.46),
        0.185, pid=1, round_ends=False)
    cyl(0.225, 0.13, (A[0] * 0.50, 0, 0.54 + A[2] * 0.50), rot=(0, ax, 0), pid=7)
    cyl(0.215, 0.08, (-A[0] * 0.30, 0, 0.54 - A[2] * 0.30), rot=(0, ax, 0), pid=2)
    sph(0.16, (-A[0] * 0.56, 0, 0.54 - A[2] * 0.56), pid=1)
    for y in (-0.30, 0.30):
        cyl(0.30, 0.14, (0.02, y, 0.30), rot=(math.radians(90), 0, 0), pid=3)
        cyl(0.10, 0.17, (0.02, y, 0.30), rot=(math.radians(90), 0, 0), pid=8)
    box((0.66, 0.68, 0.11), (0.02, 0, 0.26), bev=0.03, pid=3, smooth=True)
@motif("tent", "帐篷")
def _m_tent():
    # 帐篷：脊式帐篷——四坡帆布压成一条脊（正面是完整的三角剪影）、正面墨色门帘、
    # 脊杆顶端小旗
    import bpy
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=0.66, radius2=0.0, depth=0.92,
                                    location=(0, 0, 0.46), rotation=(0, 0, math.radians(45)))
    ob = bpy.context.object
    ob.scale = (1.0, 0.56, 1.0)
    for pgn in ob.data.polygons:
        pgn.use_smooth = False
    _base_mat(ob)
    ob["pid"] = 6
    blade(0.30, 0.60, (0, -0.34, 0.30), rot=(0, 0, 0), flat=0.10, pid=7)
    rod((0, 0, 0.86), (0, 0, 1.08), 0.038, pid=3)
    blob(0.095, (0.08, 0, 1.10), 4, 1.5, 0.3, 0.9)


@motif("watchtower", "瞭望塔")
def _m_watchtower():
    # 瞭望塔：实心木塔——下宽上窄的塔身、一圈外挑的平台、尖顶、门洞与一扇亮窗
    frustum(0.60, 0.56, 0.46, 0.42, 0.92, (0, 0, 0.48), pid=3)
    box((0.70, 0.66, 0.10), (0, 0, 0.98), bev=0.03, pid=3)                          # 平台
    for sx in (-1, 1):
        box((0.07, 0.07, 0.22), (0.28 * sx, -0.28, 1.14), pid=3)                    # 栏杆柱
    box((0.64, 0.07, 0.07), (0, -0.28, 1.24), pid=3)
    pyramid(0.58, 0.34, (0, 0, 1.34), pid=4)                                        # 尖顶
    box((0.20, 0.06, 0.30), (0, -0.28, 0.24), bev=0.02, pid=7)                      # 门洞
    box((0.14, 0.06, 0.14), (0, -0.24, 0.66), pid=8)                                # 亮窗


@motif("anchor", "锚")
def _m_anchor():
    # 锚：铁锚——粗锚杆＋顶环＋横杆＋两只弯钩爪（爪尖上翘），底端一颗圆球
    rod((0, 0, 0.26), (0, 0, 0.96), 0.075, pid=2)
    tor(0.145, 0.055, (0, 0, 1.04), rot=(math.radians(90), 0, 0), pid=2)
    box((0.80, 0.10, 0.11), (0, 0, 0.80), bev=0.03, pid=2)
    tube([(-0.42, 0, 0.74), (-0.50, 0, 0.46), (-0.40, 0, 0.24), (0, 0, 0.16),
          (0.40, 0, 0.24), (0.50, 0, 0.46), (0.42, 0, 0.74)], 0.075, pid=2, chaikin=2)
    for sx in (-1, 1):
        blade(0.09, 0.22, (0.50 * sx, 0, 0.20), rot=(math.radians(180), 0, math.radians(24 * sx)),
              flat=0.75, pid=2)
    sph(0.10, (0, 0, 0.18), pid=2)


@motif("heart_balloon", "心形气球")
def _m_heart_balloon():
    heart_mesh(scale=0.72, loc=(0, 0, 0.55), pid=4, extrude=0.24, bevel=0.075)
    box((0.11, 0.11, 0.10), (0, 0, -0.03), rot=(0, math.radians(45), 0), pid=4)
    tube([(0, 0, -0.06), (0.06, 0, -0.34), (-0.05, 0, -0.60), (0.04, 0, -0.82)], 0.024, pid=6, chaikin=2)



@motif("button_hand", "按按钮小手", az=24, el=14, key_e=6.0)
def _m_button_hand():
    # 按按钮小手：一只圆润的小臂从右上伸下来、手掌按在一个光滑的圆钮上
    cyl(0.56, 0.20, (0, 0, 0.10), rot=(0, 0, 0), pid=8)                            # 钮座
    cyl(0.40, 0.24, (0, 0, 0.26), pid=4)                                           # 钮面
    blob(0.30, (-0.40, 0.02, 0.44), 6, 1.0, 0.9, 1.0)                              # 手掌
    rod((-0.34, 0.02, 0.52), (0.34, 0.02, 0.94), 0.175, pid=6)                      # 手臂
    blob(0.19, (0.40, 0.02, 0.98), 6, 1.0, 1.0, 0.9)                               # 袖口


@motif("foxtail", "狗尾巴草")
def _m_foxtail():
    # 狗尾巴草：细茎＋一条粗胖的毛穗（占画面上半，粒球堆成一串）＋一根窄叶
    tube([(-0.14, 0, 0.02), (0.02, 0, 0.46), (0.12, 0, 0.78)], 0.042, pid=5, chaikin=2)
    for i in range(9):
        t = i / 8.0
        x = 0.12 + 0.14 * math.sin(t * 2.0)
        z = 0.78 + t * 0.44
        r = 0.155 * (1 - 0.55 * t * t)
        blob(r, (x, 0, z), 6, 1.25, 0.95, 0.85)
    blob(0.28, (-0.34, 0, 0.22), 5, 0.50, 0.22, 1.05, rot=(0, 0, math.radians(-30)))


@motif("bone", "狗骨头", fake=(0.10, 0.02, 0.18))
def _m_bone():
    cap(0.11, 0.62, (0, 0, 0.35), rot=(0, math.radians(90), math.radians(-10)), pid=6)
    for sx in (-1, 1):
        x = 0.44 * sx
        sph(0.14, (x, 0, 0.46), scale=(0.8, 1, 0.9), pid=6)
        sph(0.14, (x, 0, 0.24), scale=(0.8, 1, 0.9), pid=6)



@motif("staff", "法杖")
def _m_staff():
    # 学徒法杖：木杆+金箍+顶珠蓝宝（施法媒介）
    cyl(0.055, 1.46, (0, 0, 0.32), pid=3)
    tor(0.085, 0.032, (0, 0, 0.92), pid=8)
    sph(0.16, (0, 0, 1.08), pid=9)



@motif("backpack", "背包")
def _m_backpack():
    # 背包：圆角大包身＋上翻盖＋两条真正包在包身外面的窄肩带＋顶上一卷铺盖
    box((0.74, 0.50, 0.80), (0, 0, 0.46), bev=0.13, pid=3)
    box((0.78, 0.54, 0.20), (0, 0, 0.80), bev=0.06, pid=1)                          # 翻盖
    cyl(0.20, 0.76, (0, 0, 0.98), rot=(0, math.radians(90), 0), pid=6)              # 铺盖卷
    for s in (1, -1):
        box((0.10, 0.62, 0.66), (0.32 * s, 0.02, 0.44), bev=0.04, pid=7)            # 肩带（贴外壁）
    box((0.16, 0.08, 0.10), (0, -0.30, 0.72), bev=0.02, pid=8)                      # 扣
    box((0.52, 0.16, 0.26), (0, -0.30, 0.30), bev=0.05, pid=6)                      # 前袋


@motif("portal", "传送门")
def _m_portal():
    # 脱离卡死：站立传送门（墨环+门内蓝涡星点）
    tor(0.50, 0.15, (0, 0, 0.62), rot=(math.radians(90), 0, 0), pid=7)
    cyl(0.36, 0.09, (0, 0, 0.62), rot=(math.radians(90), 0, 0), pid=9)
    sph(0.07, (-0.14, -0.07, 0.76), pid=6)
    sph(0.05, (0.16, -0.07, 0.50), pid=6)
    sph(0.04, (0.05, -0.07, 0.66), pid=6)
    sph(0.035, (-0.10, -0.07, 0.48), pid=6)



@motif("diamond", "钻石")
def _m_diamond():
    # 钻石：整颗同色的蓝宝石——宽平台面（同色，只压一道亮棱）、浅冠、收成尖底
    import bpy
    bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.54, radius2=0.36, depth=0.20,
                                    location=(0, 0, 0.64), rotation=(0, 0, math.radians(22.5)))
    ob = bpy.context.object
    for p in ob.data.polygons:
        p.use_smooth = False
    _base_mat(ob)
    ob["pid"] = 9
    bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.54, radius2=0.0, depth=0.46,
                                    location=(0, 0, 0.32), rotation=(0, 0, math.radians(22.5)))
    ob2 = bpy.context.object
    for p in ob2.data.polygons:
        p.use_smooth = False
    _base_mat(ob2)
    ob2["pid"] = 9
    blade(0.16, 0.22, (0.16, -0.10, 0.72), rot=(0, math.radians(30), 0), flat=0.25, pid=0)


@motif("gold_nugget", "金砂")
def _m_gold_nugget():
    # 金砂：五块大小不一的天然金块堆在一起（每块都有棱面，不是一团饼）
    import bpy
    specs = ((0.34, 0.26, (-0.26, 0.02, 0.22), (0, math.radians(18), math.radians(12))),
             (0.28, 0.22, (0.28, 0.04, 0.20), (0, math.radians(-22), math.radians(-8))),
             (0.22, 0.20, (0.02, 0.02, 0.46), (math.radians(14), 0, math.radians(20))),
             (0.16, 0.16, (-0.34, -0.10, 0.48), (0, math.radians(30), 0)),
             (0.13, 0.13, (0.36, -0.06, 0.44), (math.radians(-20), 0, math.radians(-14))))
    for r, h, loc, rot in specs:
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=r, location=loc, rotation=rot)
        ob = bpy.context.object
        ob.scale = (1.0, 0.8, h / r)
        for p in ob.data.polygons:
            p.use_smooth = False
        _base_mat(ob)
        ob["pid"] = 8


@motif("headwrap", "布头巾")
def _m_headwrap():
    # 布头巾：厚缠布圈＋扁头顶＋侧边一个布结（圈要厚、结要鼓出来）
    tor(0.44, 0.20, (0, 0, 0.34), pid=6)
    blob(0.36, (0, 0, 0.54), 6, 1.0, 0.95, 0.55)
    blob(0.14, (0.36, -0.10, 0.54), 6, 1.2, 1.0, 0.85)
    blob(0.09, (0.50, -0.10, 0.44), 6, 1.0, 1.0, 0.8)


@motif("leather_helm", "皮盔")
def _m_leather_helm():
    # 皮盔：皮帽——圆顶＋前檐＋两片护耳垂下来＋顶上小结
    blob(0.38, (0, 0, 0.56), 3, 1.0, 0.95, 0.85)
    cyl(0.46, 0.10, (0, -0.04, 0.32), pid=3)                                      # 檐
    for s in (1, -1):
        box((0.16, 0.22, 0.30), (0.32 * s, 0.02, 0.24), rot=(0, 0, math.radians(-10 * s)),
            bev=0.05, pid=3)                                                       # 护耳
    blob(0.10, (0, 0, 0.86), 3, 1.0, 1.0, 0.8)


@motif("mail_coif", "锁子头罩")
def _m_mail_coif():
    # 锁子头罩：圆形铁盔罩住整颗头，正面开一个椭圆脸窗（脸窗里是暗的），环列用大颗粒表现
    blob(0.44, (0, 0, 0.54), 1, 1.0, 0.95, 0.98)
    cyl(0.40, 0.22, (0, 0, 0.18), pid=1)
    blob(0.19, (0, -0.34, 0.52), 7, 1.0, 0.5, 1.15)                                 # 脸窗
    for k in range(6):
        ang = math.radians(k * 60)
        blob(0.045, (math.cos(ang) * 0.40, -0.16, 0.54 + math.sin(ang) * 0.36), 0, 1.0, 0.6, 1.0)


@motif("leather_armor", "皮甲")
def _m_leather_armor():
    # 皮甲：胖皮胸甲＋两只肩甲＋一条斜挎粗带（褐皮、肩甲大）
    box((0.62, 0.44, 0.62), (0, 0, 0.54), bev=0.16, pid=3, smooth=True)
    blob(0.19, (-0.36, 0, 0.76), 3, 1.0, 1.0, 0.75)
    blob(0.19, (0.36, 0, 0.76), 3, 1.0, 1.0, 0.75)
    box((0.14, 0.46, 0.74), (0, 0, 0.54), rot=(0, math.radians(26), 0), bev=0.04, pid=7,
        smooth=True)


@motif("legwraps", "布腿带")
def _m_legwraps():
    _armor_legs(0)
@motif("greaves", "皮护胫")
def _m_greaves():
    # 皮护胫：两条胖皮胫甲＋深色靴头（靴要跟着皮色、只把鞋底压深）
    for x in (-0.22, 0.22):
        box((0.28, 0.26, 0.58), (x, 0.02, 0.54), bev=0.09, pid=3, smooth=True)
        box((0.30, 0.44, 0.20), (x, -0.06, 0.14), bev=0.06, pid=7, smooth=True)


@motif("mail_leggings", "锁子护腿")
def _m_mail_leggings():
    # 锁子护腿：两条上粗下细的护腿＋顶端一对大护膝＋踝口一圈深色
    for x in (-0.22, 0.22):
        frustum(0.30, 0.30, 0.22, 0.22, 0.62, (x, 0, 0.42), pid=1)
        blob(0.19, (x, 0, 0.76), 1, 1.0, 1.0, 0.95)
        cyl(0.235, 0.10, (x, 0, 0.12), pid=7)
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

@motif("chair", "高背椅")
def _m_chair():
    # 高背椅：高靠背板＋坐垫＋四只锥形腿＋两道横撑（旧版腿会穿透坐垫，这里腿接在坐垫下沿）
    box((0.64, 0.12, 0.88), (0, 0.24, 0.70), bev=0.05, pid=3)
    box((0.70, 0.62, 0.12), (0, 0, 0.36), bev=0.05, pid=4)
    box((0.74, 0.66, 0.10), (0, 0, 0.28), bev=0.04, pid=3)
    for x in (-0.27, 0.27):
        for y in (-0.22, 0.22):
            frustum(0.10, 0.10, 0.07, 0.07, 0.30, (x, y, 0.12), pid=3)
    for y in (-0.22, 0.22):
        rod((-0.27, y, 0.12), (0.27, y, 0.12), 0.030, pid=3)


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



@motif("compass_nav", "罗盘", az=14, el=10, key_e=7.0)
def _m_compass_nav():
    # 罗盘：铜壳＋一大片米白盘面（凸在壳前）＋八道刻度＋一根粗长红蓝指针＋铜轴
    cyl(0.58, 0.20, (0, 0, 0.30), rot=(math.radians(90), 0, 0), pid=8)
    tor(0.575, 0.065, (0, -0.02, 0.30), rot=(math.radians(90), 0, 0), pid=7)
    cyl(0.50, 0.09, (0, -0.13, 0.30), rot=(math.radians(90), 0, 0), pid=6)
    for k in range(8):
        ang = math.radians(k * 45)
        box((0.045, 0.04, 0.12), (math.cos(ang) * 0.40, -0.18, 0.30 + math.sin(ang) * 0.40),
            rot=(0, -ang, 0), pid=3)
    blade(0.115, 0.40, (0.075, -0.21, 0.44), rot=(0, math.radians(34), 0), flat=0.40, pid=4)
    blade(0.115, 0.36, (0.045, -0.21, 0.20), rot=(math.radians(180), math.radians(34), 0),
          flat=0.40, pid=9)
    sph(0.06, (0.03, -0.23, 0.32), pid=8)


@motif("horseshoe", "马蹄铁")
def _m_horseshoe():
    pts = []
    for i in range(21):
        a = math.radians(120 + i * (300 / 20))
        pts.append((math.cos(a) * 0.52, 0, 0.50 + math.sin(a) * 0.52))
    tube(pts, 0.10, pid=2, chaikin=2, closed=True)



@motif("onigiri", "饭团")
def _m_onigiri():
    # 饭团：三角饭团——圆角三角米白饭身＋底部一块墨色海苔＋顶上几粒芝麻
    blade(0.46, 0.80, (0, 0, 0.46), flat=0.62, pid=6)
    blob(0.34, (0, 0, 0.24), 6, 1.05, 0.68, 0.55)
    box((0.42, 0.16, 0.32), (0, -0.14, 0.16), bev=0.03, pid=7)
    for x, z in ((-0.10, 0.62), (0.06, 0.50), (0.14, 0.66)):
        sph(0.035, (x, -0.16, z), pid=7)


