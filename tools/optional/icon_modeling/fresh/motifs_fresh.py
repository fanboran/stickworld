# -*- coding: utf-8 -*-
"""母题库注册表（11-构筑谱系 §4.2：游戏内元素 + 可爱元素，可爱优先于庄重）。

每个母题 = 一个 build 函数（用 helpers 摆基本体）+ 元数据。三份消费者：
  - gen_fresh.py（Blender 内）：调 build() 渲染双 pass 到 <仓库根>/temp/fresh/
  - compose_fresh.py（系统 Python）：读元数据（tag/label/fake/name）进 TAGS
  - 入库：把 temp/fresh/icons/<name>_<size>.png 拷到 stick-world/assets/icons/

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
注：亮度以 compose_fresh.py 的 RAMPS 为准（0 最亮、1 次之、2 最暗、7 近黑）。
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


# ── 本轮从零设计（36 枚）局部建模工具 ─────────────────────────────────────
# 只在本段往下新增，不改上面的主 helper。helper 只做「新形体」，不碰渲染语义。


def _revolve(prof, seg=48, pid=3, smooth=True, cap_bottom=True, cap_top=True):
    """轮廓 [(r, z), ...]（下→上，r=0 允许作极点）绕 Z 轴旋转成封闭实体。
    桶身/盔体/瓶这类回转体走它；平滑着色由 smooth 决定（True=连续曲面 toon，
    False=逐面 cel 棱面）。"""
    vs, fs = [], []
    rings = []
    for (r, z) in prof:
        if r <= 1e-6:
            rings.append([len(vs)])
            vs.append((0.0, 0.0, z))
        else:
            idx = []
            for i in range(seg):
                a = 2 * math.pi * i / seg
                idx.append(len(vs))
                vs.append((r * math.cos(a), r * math.sin(a), z))
            rings.append(idx)
    for a, b in zip(rings, rings[1:]):
        if len(a) == 1 and len(b) == 1:
            continue
        if len(a) == 1:
            for i in range(seg):
                fs.append((a[0], b[i], b[(i + 1) % seg]))
        elif len(b) == 1:
            for i in range(seg):
                fs.append((a[i], a[(i + 1) % seg], b[0]))
        else:
            for i in range(seg):
                j = (i + 1) % seg
                fs.append((a[i], a[j], b[j], b[i]))
    if cap_bottom and len(rings[0]) > 1:
        fs.append(tuple(reversed(rings[0])))
    if cap_top and len(rings[-1]) > 1:
        fs.append(tuple(rings[-1]))
    return polymesh(vs, fs, pid=pid, smooth=smooth)


def _arc_band(r_in, r_out, z0, z1, a0, a1, seg=18, pid=2, smooth=True):
    """圆柱面弧带（左右径 × 上下高 × 弧度区间）：盔面甲/视缝/鼻梁这类
    「贴在回转体表面的弧形板」。两端封口，厚度 r_out-r_in 真实可见。"""
    vs, fs = [], []

    def idx(iz, ir, i):
        return (iz * 2 + ir) * (seg + 1) + i

    for iz, z in enumerate((z0, z1)):
        for ir, r in enumerate((r_in, r_out)):
            for i in range(seg + 1):
                a = a0 + (a1 - a0) * i / seg
                vs.append((r * math.cos(a), r * math.sin(a), z))
    for i in range(seg):
        fs.append((idx(0, 1, i), idx(0, 1, i + 1), idx(1, 1, i + 1), idx(1, 1, i)))  # 外表面
        fs.append((idx(0, 0, i + 1), idx(0, 0, i), idx(1, 0, i), idx(1, 0, i + 1)))  # 内表面
        fs.append((idx(1, 0, i), idx(1, 0, i + 1), idx(1, 1, i + 1), idx(1, 1, i)))  # 顶
        fs.append((idx(0, 1, i), idx(0, 1, i + 1), idx(0, 0, i + 1), idx(0, 0, i)))  # 底
    fs.append((idx(0, 0, 0), idx(1, 0, 0), idx(1, 1, 0), idx(0, 1, 0)))
    fs.append((idx(0, 1, seg), idx(1, 1, seg), idx(1, 0, seg), idx(0, 0, seg)))
    return polymesh(vs, fs, pid=pid, smooth=smooth)


def _star_prism(R, r_in, thick, pid=8, points=5):
    """五角星棱柱（面朝 ±Z）：奖章星徽/星形点缀。尖角用 0.02 倒角收圆。"""
    vs, fs = [], []
    n = points * 2
    for zz in (-thick / 2, thick / 2):
        for i in range(n):
            a = math.pi / 2 + 2 * math.pi * i / n
            rad = R if i % 2 == 0 else r_in
            vs.append((rad * math.cos(a), rad * math.sin(a), zz))
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))
    fs.append(tuple(range(n - 1, -1, -1)))
    fs.append(tuple(range(n, 2 * n)))
    return polymesh(vs, fs, pid=pid, smooth=False, bev=0.015)


def _place(objs, loc=(0, 0, 0), R=None):
    """整组平移/旋转（R 为 3x3 旋转矩阵）：组内先按局部坐标建模，再一次性摆位。
    只改写 location/rotation，不动 scale——非均匀缩放对象也不会被矩阵分解吃掉。"""
    from mathutils import Euler, Vector
    for o in objs:
        if R is not None:
            o.location = Vector(loc) + R @ Vector(o.location)
            o.rotation_euler = (R @ o.rotation_euler.to_matrix()).to_euler('XYZ')
        else:
            o.location = Vector(loc) + Vector(o.location)
    return objs


def _rot_to_cam(az_deg, el_deg):
    """把局部 +Z 转到「正对相机」、局部 +Y 转到屏幕上方用的旋转矩阵。
    平面件（奖章/罗盘/信封）先按正视图建模，再整组转到镜头前。"""
    from mathutils import Euler
    return (Euler((0, 0, math.radians(az_deg)), 'XYZ').to_matrix()
            @ Euler((math.radians(90 - el_deg), 0, 0), 'XYZ').to_matrix())


def _flip_normals(ob):
    """翻法线（_finish 之后用）：内衬面翻成朝外 → 面烘色吃到暗档，
    木船内膛呈深木色阴影，不再是亮的「另一个外表面」。"""
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()
    return ob


# ══ 样片 4 枚：木桶 / 头盔 / 小木船 / 奖章 ════════════════════════════════════


def _prof_r(prof, z):
    """回转轮廓在高度 z 处的半径（线性插值）；band 类件贴着曲面走用它。"""
    pts = [(zz, rr) for (rr, zz) in prof]
    if z <= pts[0][0]:
        return pts[0][1]
    for (z0, r0), (z1, r1) in zip(pts, pts[1:]):
        if z0 <= z <= z1:
            k = 0.0 if z1 - z0 < 1e-9 else (z - z0) / (z1 - z0)
            return r0 + (r1 - r0) * k
    return pts[-1][1]


def _surface_band(prof, z0, z1, a0, a1, off_in, off_out, pid=7, seg=14, nz=4):
    """贴着回转体表面的弧带（视缝/鼻梁/嵌条）：半径逐层取轮廓半径 ±offset，
    所以带子在全高都贴合曲面，不会一头埋进一头悬空。"""
    vs, fs = [], []
    ncol = 2 * (seg + 1)

    def idx(i, ir, j):
        return i * ncol + ir * (seg + 1) + j

    for i in range(nz + 1):
        z = z0 + (z1 - z0) * i / nz
        r = _prof_r(prof, z)
        for off in (-off_in, off_out):
            for j in range(seg + 1):
                a = a0 + (a1 - a0) * j / seg
                vs.append(((r + off) * math.cos(a), (r + off) * math.sin(a), z))
    for i in range(nz):
        for j in range(seg):
            fs.append((idx(i, 1, j), idx(i, 1, j + 1), idx(i + 1, 1, j + 1), idx(i + 1, 1, j)))
            fs.append((idx(i, 0, j + 1), idx(i, 0, j), idx(i + 1, 0, j), idx(i + 1, 0, j + 1)))
        fs.append((idx(i, 0, 0), idx(i, 1, 0), idx(i + 1, 1, 0), idx(i + 1, 0, 0)))
        fs.append((idx(i, 1, seg), idx(i, 0, seg), idx(i + 1, 0, seg), idx(i + 1, 1, seg)))
    for j in range(seg):
        fs.append((idx(0, 0, j), idx(0, 0, j + 1), idx(0, 1, j + 1), idx(0, 1, j)))
        fs.append((idx(nz, 1, j), idx(nz, 1, j + 1), idx(nz, 0, j + 1), idx(nz, 0, j)))
    return polymesh(vs, fs, pid=pid, smooth=True)


@motif("barrel", "木桶", az=32, el=20)
def mot_barrel():
    # 侧躺的木桶（酒桶）：鼓形桶身 + 三道黑铁箍 + 朝镜头一端的桶盖与塞孔
    import mathutils
    prof = [(0.00, -0.78), (0.40, -0.78), (0.52, -0.74), (0.62, -0.62),
            (0.68, -0.40), (0.705, -0.10), (0.705, 0.20), (0.685, 0.45),
            (0.63, 0.62), (0.55, 0.71), (0.50, 0.745), (0.42, 0.73),
            (0.00, 0.73)]
    _revolve(prof, 40, pid=3, smooth=True)
    # 铁箍：内缘嵌进木身，外凸 0.06；两端箍 + 腰箍
    for z, rr in ((-0.615, 0.617), (0.045, 0.708), (0.655, 0.552)):
        tor(rr, 0.062, (0, 0, z), pid=7)
    # 端面塞孔：盖心一颗深色木塞，凸出盖面 0.03（桶塞的读法）
    cyl(0.105, 0.06, (0, 0, 0.735), bev=0.02, pid=7)
    # 桶轴放平指向 +X，再朝镜头一侧转 25°
    R = (mathutils.Matrix.Rotation(math.radians(-25), 3, 'Z')
         @ mathutils.Matrix.Rotation(math.radians(90), 3, 'Y'))
    grp = [o for o in list(__import__('bpy').context.scene.objects) if o.type == 'MESH']
    _place(grp, (0, 0, 0), R)


@motif("helmet", "头盔", az=24, el=16)
def mot_helmet():
    # 面盔（barbute）：蛋形盔体（颈口收窄）+ T 形面窗 + 眉脊 + 颈口铁圈 + 红盔冠
    prof = [(0.00, 0.03), (0.50, 0.03), (0.56, 0.10), (0.615, 0.28),
            (0.655, 0.52), (0.652, 0.74), (0.635, 0.90), (0.605, 1.03),
            (0.57, 1.14), (0.50, 1.26), (0.38, 1.36), (0.22, 1.42), (0.00, 1.44)]
    _revolve(prof, 48, pid=1, smooth=True)
    fr = -math.pi / 2

    def slot(z0, z1, ha, out, seg, nz):
        # 面窗嵌条：平面化 + 翻法线 → 面烘色吃到最暗档，读成「挖穿的暗缝」
        ob = _surface_band(prof, z0, z1, fr - ha, fr + ha, 0.012, out,
                           pid=7, seg=seg, nz=nz)
        for pg in ob.data.polygons:
            pg.use_smooth = False
        return _flip_normals(ob)

    # T 形面窗：横眼缝绕面部 ±0.60 rad，竖鼻缝从颌到眼缝
    slot(0.855, 0.99, 0.60, 0.024, 16, 3)
    slot(0.335, 0.87, 0.088, 0.032, 6, 8)
    # 下颌护板：面窗下方一道亮钢包边，收住脸面下沿
    _surface_band(prof, 0.225, 0.315, fr - 0.70, fr + 0.70, 0.010, 0.028,
                  pid=2, seg=18, nz=2)
    # 颈口铁圈：底缘一圈深钢（内缘埋进盔体）
    ob = tor(0.545, 0.072, (0, 0, 0.115), pid=7)
    for pg in ob.data.polygons:
        pg.use_smooth = False
    _flip_normals(ob)
    # 红盔冠：厚鳍沿前后方向立在盔顶，根部埋进圆顶
    fin = [(-0.34, 0.99), (-0.32, 1.36), (-0.05, 1.58), (0.19, 1.59),
           (0.37, 1.41), (0.44, 1.13), (0.44, 0.97), (-0.34, 0.97)]
    vs = [(x, y, z) for x in (-0.10, 0.10) for (y, z) in fin]
    n = len(fin)
    fs = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))
    polymesh(vs, fs, pid=4, smooth=False, bev=0.028)


@motif("boat", "小木船", az=24, el=38)
def mot_boat():
    # 小木船：尖头方尾划艇（外板+内板+舷口压条）、暗木船膛、两道横座、跨舷木桨
    import mathutils
    XB, XS, XM = -0.92, 0.72, -0.10   # 船头 / 方尾 / 最宽处
    ST, KU = 19, 14
    th = 0.06

    def hw(x):
        if x <= XM:
            u = max((x - XB) / (XM - XB), 0.0)
            return max(0.03, 0.44 * math.sin(0.5 * math.pi * u) ** 0.75)
        u = min((x - XM) / (XS - XM), 1.0)
        return 0.44 - 0.245 * u ** 1.1

    def sheer(x):
        # 舷弧：船中最抵、船头最高、方尾略抬（在 XM 处连续）
        if x <= XM:
            u = max((x - XB) / (XM - XB), 0.0)
            return 0.10 + 0.26 * (1.0 - u) ** 2
        v = min((x - XM) / (XS - XM), 1.0)
        return 0.10 + 0.07 * v ** 1.5

    def keel(x):
        if x <= XM:
            u = max((x - XB) / (XM - XB), 0.0)
            return -0.26 + 0.18 * (1.0 - u) ** 2
        v = min((x - XM) / (XS - XM), 1.0)
        return -0.26 + 0.10 * v ** 1.5

    rings, rail, liner = [], [], []
    for k in range(ST):
        t = k / (ST - 1)
        x = XB + (XS - XB) * t
        w = hw(x)
        sz, kz = sheer(x), keel(x)
        wi = max(w - th, 0.022)
        szi, kzi = sz - th * 0.5, kz + th * 1.15
        ring = []
        for j in range(KU + 1):
            a = math.pi * j / KU
            ring.append((x, -w * math.cos(a), sz - (sz - kz) * math.sin(a)))
        for j in range(KU + 1):
            a = math.pi * (KU - j) / KU
            ring.append((x, -wi * math.cos(a), szi - (szi - kzi) * math.sin(a)))
        rings.append(ring)
        rail.append((x, -(w + wi) / 2, (sz + szi) / 2))
        lrow = []
        for j in range(KU + 1):
            a = math.pi * j / KU
            lrow.append((x, -(wi - 0.012) * math.cos(a),
                         (szi - 0.012) - (szi - 0.012 - (kzi + 0.012)) * math.sin(a)))
        liner.append(lrow)
    vs, fs = [], []
    n = len(rings[0])
    for ring in rings:
        vs.extend(ring)
    for k in range(ST - 1):
        for i in range(n):
            j = (i + 1) % n
            fs.append((k * n + i, k * n + j, (k + 1) * n + j, (k + 1) * n + i))
    fs.append(tuple(range(n - 1, -1, -1)))          # 船头端盖（近乎一点）
    fs.append(tuple(range((ST - 1) * n, ST * n)))    # 方尾端板
    polymesh(vs, fs, pid=3, smooth=True)
    # 内衬面（暗色），只铺内底 + 内壁
    lv, lf = [], []
    m = len(liner[0])
    for row in liner:
        lv.extend(row)
    for k in range(ST - 1):
        for i in range(m - 1):
            lf.append((k * m + i, k * m + i + 1, (k + 1) * m + i + 1, (k + 1) * m + i))
    _flip_normals(polymesh(lv, lf, pid=3, smooth=False))   # 深木色船膛
    # 舷口压条：左右舷各一条（深色）从方尾贯通到船头，端头在船头相叠；
    # 不走「一整圈闭合曲线」——船头转弯半径小于管半径时扫掠会自交、炸面
    for side in (-1, 1):
        pts = [(x, side * -y, z) for (x, y, z) in rail]
        tube(pts, radius=0.038, pid=7, chaikin=1, closed=False)
    # 两道横座：座端埋进船板厚度里（不戳穿外板），座面略低于舷口
    for sx in (-0.45, 0.18):
        w, sz, kz = hw(sx), sheer(sx), keel(sx)
        zc = 0.055
        ca = math.sqrt(max(1 - ((sz - zc) / (sz - kz)) ** 2, 0.0))
        half = w * ca - 0.022
        box((0.24, 2 * half, 0.14), (sx, 0, zc), bev=0.03, pid=3)
    # 木桨：横搭在两侧舷口压条上（杆心高=压条顶+杆半径-微嵌），桨叶探出远舷
    d = mathutils.Vector((0.34, 1.0, 0.0)).normalized()
    zc = 0.158
    p0 = (-0.05 - d.x * 0.56, -d.y * 0.56, zc)
    p1 = (-0.05 + d.x * 0.62, d.y * 0.62, zc)
    rod(p0, p1, 0.042, pid=3)
    # 桨叶：薄板沿桨杆方向探出，杆端插进叶根
    ob = box((0.23, 0.36, 0.055), (0, 0, 0), bev=0.022, pid=3)
    ob.rotation_euler = (0, 0, -math.atan2(d.x, d.y))
    ob.location = (p1[0] + d.x * 0.15, p1[1] + d.y * 0.15, zc)


@motif("medal", "奖章", az=30, el=20)
def mot_medal():
    # 奖章：红绶带 V 结 + 金圆牌 + 金凸圈 + 红五角星，整组转到镜头前
    import mathutils
    R = (_rot_to_cam(30, 20)
         @ mathutils.Euler((math.radians(6), 0, math.radians(-8)), 'XYZ').to_matrix())
    objs = []
    # 牌面厚度沿局部 Z，正面朝 +Z；绶带在牌后（局部 -Z）
    objs.append(cyl(0.55, 0.13, (0, 0, 0), bev=0.025, pid=8))
    objs.append(tor(0.495, 0.058, (0, 0, 0.055), pid=8))
    objs.append(cyl(0.44, 0.05, (0, 0, 0.065), bev=0.018, pid=8))
    objs.append(_star_prism(0.255, 0.107, 0.075, pid=4))
    objs[-1].location = (0, 0, 0.085)
    # 绶带两条：下端藏在牌后（局部 z=-0.09，与牌背微嵌），斜向上外、末端方切
    for sx in (-1, 1):
        st = box((0.235, 0.68, 0.075), (sx * 0.18, 0.685, -0.09), bev=0.02, pid=4)
        st.rotation_euler = (0, 0, -sx * math.radians(26.2))
        objs.append(st)
    # 金提梁：压在牌顶与绶带交汇处（与牌沿、绶带都相接）
    objs.append(box((0.26, 0.20, 0.17), (0, 0.50, 0.0), bev=0.04, pid=8))
    _place(objs, (0, 0, 0.9), R)


# ══ 批次 2：药瓶 / 木梁 / 布 / 帐篷 / 手推车 / 矿石 / 科技树 / 窗扇 ══════════


def _extrude_xz(pts, y0, y1, pid=3, bev=0.0, smooth=False):
    """XZ 平面多边形沿 Y 挤出成板（方木/木板/帐篷端板通用）。"""
    vs = [(x, y, z) for y in (y0, y1) for (x, z) in pts]
    n = len(pts)
    fs = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))
    return polymesh(vs, fs, pid=pid, smooth=smooth, bev=bev)


def _ring_extrude(outer, inner, y0, y1, pid=3, bev=0.0):
    """两条等点数闭合轮廓（外/内）沿 Y 挤出成环形板：窗框/拱框用。"""
    n = len(outer)
    vs = ([(x, y0, z) for (x, z) in outer] + [(x, y0, z) for (x, z) in inner]
          + [(x, y1, z) for (x, z) in outer] + [(x, y1, z) for (x, z) in inner])
    fs = []
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))                        # 前盘面
        fs.append((2 * n + i, 3 * n + i, 3 * n + j, 2 * n + j))  # 后盘面
        fs.append((i, 2 * n + i, 2 * n + j, j))                # 外壁
        fs.append((n + i, n + j, 3 * n + j, 3 * n + i))        # 内壁
    return polymesh(vs, fs, pid=pid, smooth=False, bev=bev)


def _arch_loop(W, z_bot, hs, rise, n_side=3, n_arc=10, n_bot=3):
    """拱窗轮廓：底边 → 右竖边 → 浅拱（弓形，弦宽 W、拱高 rise）→ 左竖边。
    内外缩只改 W/rise/z_bot，点数不变，可直接对位做拱框。"""
    r = W / 2.0
    pts = [(r, z_bot)]
    for i in range(1, n_side + 1):
        pts.append((r, z_bot + (hs - z_bot) * i / n_side))
    for i in range(1, n_arc):
        u = i / n_arc
        pts.append((r - W * u, hs + rise * math.sin(math.pi * u)))
    pts.append((-r, hs))
    for i in range(1, n_side + 1):
        pts.append((-r, hs - (hs - z_bot) * i / n_side))
    for i in range(1, n_bot + 1):
        pts.append((-r + W * i / n_bot, z_bot))
    return pts


@motif("potion", "药瓶", az=28, el=16)
def mot_potion():
    # 圆肚药瓶：红药水圆肚 + 奶油标签 + 蓝玻璃瓶颈 + 木塞
    prof = [(0.00, 0.10), (0.20, 0.105), (0.36, 0.16), (0.47, 0.28),
            (0.535, 0.46), (0.545, 0.66), (0.515, 0.84), (0.44, 0.98),
            (0.32, 1.08), (0.20, 1.12), (0.17, 1.14)]
    _revolve(prof, 40, pid=4, smooth=True)
    # 标签：贴在瓶肚正面的奶油色环带
    _surface_band(prof, 0.36, 0.80, -math.pi / 2 - 0.62, -math.pi / 2 + 0.62,
                  0.004, 0.020, pid=6, seg=18, nz=4)
    # 瓶颈（蓝玻璃）+ 瓶口唇圈
    cyl(0.155, 0.34, (0, 0, 1.15), pid=9)
    tor(0.17, 0.032, (0, 0, 1.31), pid=9)
    # 木塞：略细于瓶口、沉进颈口 0.04
    cyl(0.125, 0.21, (0, 0, 1.40), bev=0.02, pid=3)


@motif("beam", "木梁", az=30, el=20)
def mot_beam():
    # 建筑方木梁：方截面 + 端面年轮 + 顶面榫眼，整根斜放
    import mathutils
    box((1.14, 0.30, 0.30), (0, 0, 0.0), bev=0.02, pid=3)
    # 端面年轮：两道同色凸环（靠面烘色读出一圈圈）
    for rr in (0.105, 0.062):
        tor(rr, 0.016, (0.571, 0, 0.0), rot=(0, math.radians(90), 0), pid=3)
    # 榫眼：顶面一块下陷的暗方孔
    box((0.15, 0.15, 0.10), (-0.28, 0, 0.124), bev=0.012, pid=7)
    # 整根绕 Z 转 -10°、抬到画幅中
    R = mathutils.Matrix.Rotation(math.radians(-10), 3, 'Z')
    grp = [o for o in list(__import__('bpy').context.scene.objects) if o.type == 'MESH']
    _place(grp, (0, 0, 0.42), R)


@motif("cloth", "布", az=24, el=18)
def mot_cloth():
    # 一块软布：波浪垂坠、下摆三瓣、竖褶起伏（自定义曲面，不用基本体摆）
    NU, NV = 12, 10
    W, H = 1.02, 1.12
    vs = []
    for iv in range(NV + 1):
        v = iv / NV
        for iu in range(NU + 1):
            u = iu / NU
            x = ((u - 0.5) * W * (0.88 + 0.12 * v)
                 + 0.035 * math.sin(v * 4.2 + 0.7))
            z = 0.58 - v * H
            y = (-0.17 * math.sin(u * math.pi * 2.4 + 0.5 * v)
                 * (0.30 + 0.70 * v)
                 - 0.07 * math.sin(u * math.pi * 5.0) * (1.0 - 0.5 * v))
            if iv == 0:
                z -= 0.045 * math.sin(u * math.pi * 2.0)   # 顶边轻垂
            if iv == NV:
                z += 0.15 * math.sin(u * math.pi * 3.0 + 0.4)
                y += 0.05 * math.cos(u * math.pi * 2.0)
            vs.append((x, y, z))
    fs = []
    for iv in range(NV):
        for iu in range(NU):
            a = iv * (NU + 1) + iu
            fs.append((a, a + 1, a + NU + 2, a + NU + 1))
    polymesh(vs, fs, pid=6, smooth=True, solid=0.055, bev=0.028)


@motif("tent", "帐篷", az=26, el=20)
def mot_tent():
    # 露营帐篷：A 字帐篷（奶油布面）+ 三角门帘洞 + 屋脊木杆
    W, Z0, ZR = 0.86, 0.05, 1.24
    yf, yb = -0.72, 0.74
    apex = (0.0, ZR)
    tri = [(-W, Z0), (W, Z0), apex]
    # 门框：外三角减内三角，挤出 0.12 厚
    inner = [(-W * 0.52, Z0 + 0.10), (W * 0.52, Z0 + 0.10),
             (0.0, ZR - (ZR - Z0) * 0.42)]
    _ring_extrude(tri, inner, yf, yf + 0.12, pid=6)
    # 门内暗面（退到门框后 0.06）
    _extrude_xz(inner, yf + 0.16, yf + 0.20, pid=7)
    # 后山墙 + 两坡屋面 + 底
    _extrude_xz(tri, yb - 0.10, yb, pid=6)
    for sx in (-1, 1):
        v0 = (sx * W, Z0)
        vs4 = [(v0[0], yf + 0.02, v0[1]), (0.0, yf + 0.02, ZR),
               (0.0, yb - 0.02, ZR), (v0[0], yb - 0.02, v0[1])]
        polymesh(vs4, [(0, 1, 2, 3)], pid=6, smooth=False, solid=0.07, bev=0.02)
    box((2 * W - 0.10, yb - yf - 0.04, 0.10), (0, (yf + yb) / 2, Z0 + 0.04),
        bev=0.02, pid=3)
    # 屋脊木杆：压在脊线上，前后各探出一截
    rod((0, yf - 0.16, ZR + 0.055), (0, yb + 0.12, ZR + 0.055), 0.05, pid=3)


@motif("barrow", "手推车", az=26, el=28)
def mot_barrow():
    # 独轮手推车：木板斗 + 单轮 + 前叉 + 双把手 + 支脚
    import mathutils
    # 三层：斗底外沿 / 斗底板口 / 斗口沿；内壁从底板口起，斗口处一圏平环收口
    def rect(ox, oy, z):
        return [(ox, oy, z), (-ox, oy, z), (-ox, -oy, z), (ox, -oy, z)]
    vs = []
    O0 = rect(0.36, 0.44, 0.26); vs += O0
    O1 = rect(0.38, 0.46, 0.32); vs += O1
    O2 = rect(0.44, 0.54, 0.64); vs += O2
    I1 = rect(0.32, 0.40, 0.32); vs += I1
    I2 = rect(0.37, 0.47, 0.64); vs += I2
    fs = [(3, 2, 1, 0), (12, 13, 14, 15)]
    for i in range(4):
        j = (i + 1) % 4
        fs.append((i, j, 4 + j, 4 + i))                  # 斗底外裙
        fs.append((4 + i, 4 + j, 8 + j, 8 + i))          # 外壁
        fs.append((12 + i, 12 + j, 16 + j, 16 + i))      # 内壁
        fs.append((8 + i, 8 + j, 16 + j, 16 + i))        # 斗口环带
    polymesh(vs, fs, pid=3, smooth=False, bev=0.0)
    # 单轮：木轮 + 暗色轮箍 + 轮毂
    cyl(0.265, 0.11, (0, -0.70, 0.275), rot=(0, math.radians(90), 0), pid=3)
    tor(0.245, 0.036, (0, -0.70, 0.275), rot=(0, math.radians(90), 0), pid=7)
    cyl(0.075, 0.16, (0, -0.70, 0.275), rot=(0, math.radians(90), 0), pid=2)
    # 前叉：两根木臂从斗底前角伸到轮轴
    for sx in (-1, 1):
        rod((sx * 0.20, -0.44, 0.30), (sx * 0.085, -0.70, 0.275), 0.045, pid=3)
    # 双把手：从斗后上角向后上方
    for sx in (-1, 1):
        rod((sx * 0.30, 0.46, 0.60), (sx * 0.40, 1.02, 0.70), 0.048, pid=3)
    # 支脚：斗后下角两根短腿
    for sx in (-1, 1):
        box((0.07, 0.09, 0.30), (sx * 0.26, 0.40, 0.13), bev=0.02, pid=3)
    # 绕视线轴侧倾 16°：长条车身在画幅里斜放
    az, el = math.radians(26), math.radians(28)
    view = mathutils.Vector((math.cos(el) * math.sin(az),
                             -math.cos(el) * math.cos(az), math.sin(el)))
    R = mathutils.Matrix.Rotation(math.radians(-16), 3, view)
    grp = [o for o in list(__import__('bpy').context.scene.objects) if o.type == 'MESH']
    _place(grp, (0, 0, 0), R)


@motif("ore", "矿石", az=30, el=22)
def mot_ore():
    # 矿石：三块棱面岩块堆成石胎 + 三簇蓝水晶（根埋进岩缝）
    box((0.80, 0.66, 0.46), (0.0, 0.0, 0.30),
        rot=(math.radians(6), math.radians(-4), math.radians(16)), bev=0.09, pid=2)
    box((0.54, 0.48, 0.36), (-0.30, 0.14, 0.34),
        rot=(math.radians(-8), math.radians(18), math.radians(-30)), bev=0.07, pid=2)
    box((0.50, 0.44, 0.34), (0.25, -0.10, 0.30),
        rot=(math.radians(10), math.radians(-16), math.radians(34)), bev=0.06, pid=2)
    # 晶簇：五根四棱水晶成簇从岩顶斜插出来（根部埋在岩体里）
    crystal(0.105, 0.40, 0.26, (0.02, -0.02, 0.52),
            rot=(math.radians(8), math.radians(4), 0), pid=9)
    crystal(0.082, 0.30, 0.18, (0.20, 0.06, 0.50),
            rot=(math.radians(-14), math.radians(10), 0), pid=9)
    crystal(0.070, 0.24, 0.15, (-0.16, 0.04, 0.50),
            rot=(math.radians(16), math.radians(-12), 0), pid=9)
    crystal(0.052, 0.16, 0.10, (0.10, 0.12, 0.48),
            rot=(math.radians(-6), math.radians(20), 0), pid=9)
    crystal(0.048, 0.13, 0.09, (-0.10, 0.14, 0.46),
            rot=(math.radians(4), math.radians(-18), 0), pid=8)


@motif("techtree", "科技树", az=26, el=16)
def mot_techtree():
    # 科技树：木本树干分枝 + 枝端蓝色六角节点（节点面朝镜头）
    prof = [(0.00, 0.04), (0.20, 0.04), (0.16, 0.18), (0.115, 0.45),
            (0.095, 0.75), (0.085, 0.92), (0.00, 0.98)]
    _revolve(prof, 24, pid=3, smooth=True)
    for sx in (-1, 1):
        rod((sx * 0.09, 0.02, 0.10), (sx * 0.30, 0.10, 0.02), 0.05, pid=3)
    tips = [(-0.46, 0.02, 1.04), (0.48, -0.04, 1.00), (-0.27, 0.10, 1.38),
            (0.29, 0.06, 1.44), (0.02, -0.12, 1.22)]
    for (tx, ty, tz) in tips:
        rod((0.0, 0.0, 0.80), (tx, ty, tz), 0.045, pid=3)
    import mathutils
    view = mathutils.Vector((math.cos(math.radians(16)) * math.sin(math.radians(26)),
                             -math.cos(math.radians(16)) * math.cos(math.radians(26)),
                             math.sin(math.radians(16))))
    for (tx, ty, tz) in tips:
        n = (view + mathutils.Vector((tx, ty, tz - 0.9)).normalized() * 0.30).normalized()
        R = n.to_track_quat('Z', 'Y').to_matrix()
        plate = cyl(0.15, 0.055, (0, 0, 0), verts=6, pid=9)
        dot = cyl(0.060, 0.03, (0, 0, 0.045), verts=6, pid=6)
        _place([plate, dot], (tx, ty, tz), R)


@motif("window", "窗扇", az=30, el=14)
def mot_window():
    # 西幻拱窗：木拱框 + 十字窗棂 + 暗蓝玻璃 + 木窗台
    W, z0, hs, rise = 0.92, 0.10, 0.86, 0.26
    b = 0.125
    outer = _arch_loop(W, z0, hs, rise)
    inner = _arch_loop(W - 2 * b, z0 + b, hs, rise - b * 0.9)
    _ring_extrude(outer, inner, -0.09, 0.09, pid=3)
    # 玻璃：整块暗蓝板退到框后，被窗棂分成四格
    _extrude_xz(_arch_loop(W - 2 * b + 0.02, z0 + b - 0.02, hs,
                           rise - b * 0.9), 0.02, 0.09, pid=9)
    # 十字窗棂：竖梃 + 横梃（压在玻璃前面、两端埋进框）
    box((0.07, 0.13, 0.94), (0, -0.035, z0 + 0.47), bev=0.014, pid=3)
    box((W - 2 * b + 0.02, 0.13, 0.07), (0, -0.035, 0.72), bev=0.014, pid=3)
    # 窗台：比框宽一圈的厚木板，托在框底
    box((W + 0.30, 0.32, 0.12), (0, 0.02, z0 - 0.02), bev=0.024, pid=3)


# ══ 批次 3：面包 / 金币 / 麻袋 / 钱袋 / 钻石 / 板条箱 / 皮盔 / 王冠 ══════════


def _cone(r, h, loc=(0, 0, 0), rot=None, verts=8, pid=8, flat=True):
    """直立圆锥（棱面）：王冠尖/钻石亭部/尖顶用；flat=True 逐面 cel。"""
    import bpy
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=0.0,
                                    depth=h, location=loc, rotation=rot or (0, 0, 0))
    ob = bpy.context.object
    for p in ob.data.polygons:
        p.use_smooth = not flat
    _base_mat(ob)
    ob["pid"] = pid
    return ob


def _ngon_frustum(r0, r1, z0, z1, verts=8, pid=9, smooth=False):
    """n 棱台（钻石冠部/束口）：下半径 r0、上半径 r1，轴沿 Z，上下封口。"""
    vs, fs = [], []
    for z, r in ((z0, r0), (z1, r1)):
        for i in range(verts):
            a = 2 * math.pi * i / verts + math.pi / verts
            vs.append((r * math.cos(a), r * math.sin(a), z))
    for i in range(verts):
        j = (i + 1) % verts
        fs.append((i, j, verts + j, verts + i))
    fs.append(tuple(range(verts - 1, -1, -1)))
    fs.append(tuple(range(verts, 2 * verts)))
    return polymesh(vs, fs, pid=pid, smooth=smooth)


def _fold_revolve(prof, pid, seg=40, fold_n=7, fold_amp=None, smooth=True):
    """带竖褶的回转体（麻袋/钱袋的布褶）：半径按 cos(fold_n·θ) 微调制。"""
    if fold_amp is None:
        fold_amp = [0.0] * len(prof)
    vs, fs = [], []
    for k, (r, z) in enumerate(prof):
        amp = fold_amp[k]
        for i in range(seg):
            a = 2 * math.pi * i / seg
            rr = r * (1.0 + amp * math.cos(fold_n * a))
            vs.append((rr * math.cos(a), rr * math.sin(a), z))
    for k in range(len(prof) - 1):
        for i in range(seg):
            j = (i + 1) % seg
            fs.append((k * seg + i, k * seg + j, (k + 1) * seg + j, (k + 1) * seg + i))
    fs.append(tuple(range(seg - 1, -1, -1)))
    fs.append(tuple(range((len(prof) - 1) * seg, len(prof) * seg)))
    return polymesh(vs, fs, pid=pid, smooth=smooth)


def _dark(ob):
    """同色件压成暗档（平涂 + 翻法线）：面包割口/麻袋补丁/皮盔折边这类
    「同材质但该暗」的细节走它，不引新色带。"""
    for p in ob.data.polygons:
        p.use_smooth = False
    return _flip_normals(ob)


@motif("bread", "面包", az=26, el=22)
def mot_bread():
    # 面包：椭圆长面包 + 三道斜割口（露出浅色内瓤）
    blob(0.50, (0.0, 0.0, 0.295), 3, sx=1.26, sy=0.74, sz=0.58)
    for x, rz in ((-0.30, 38), (0.0, 32), (0.30, 38)):
        zt = 0.30 + 0.29 * math.sqrt(max(1 - (x / 0.63) ** 2, 0.0))
        blob(0.175, (x, 0.0, zt - 0.025), 6, sx=1.05, sy=0.42, sz=0.26,
             rot=(0, 0, math.radians(rz)))


@motif("coins", "金币", az=34, el=24)
def mot_coins():
    # 落地的一摞金币 + 散落两枚：一摞四枚错开叠起，前面两枚平放、一枚斜靠
    import mathutils
    for i, (dx, dy, rz) in enumerate(((-0.02, 0.01, 10), (0.02, -0.01, -8),
                                      (-0.01, 0.02, 16), (0.01, 0.0, -4))):
        cyl(0.30, 0.085, (dx, dy, 0.045 + i * 0.088), bev=0.014, pid=8)
    # 顶面压一圈凸缘，读得出是圆币
    tor(0.235, 0.022, (0.01, 0.0, 0.045 + 3 * 0.088 + 0.043), pid=8)
    # 散落：平放两枚
    cyl(0.30, 0.085, (0.56, -0.36, 0.045), bev=0.014, pid=8)
    tor(0.235, 0.022, (0.56, -0.36, 0.088), pid=8)
    cyl(0.30, 0.085, (-0.52, -0.30, 0.045), bev=0.014, pid=8)
    # 后排再落一枚，堆成小钱堆
    cyl(0.28, 0.085, (0.10, 0.42, 0.045), bev=0.014, pid=8)


@motif("sack", "麻袋", az=28, el=16)
def mot_sack():
    # 麻袋：竖褶布身 + 束口 + 系绳 + 侧面补丁（软布、不硬壳）
    prof = [(0.30, 0.02), (0.46, 0.10), (0.55, 0.24), (0.565, 0.42),
            (0.52, 0.60), (0.42, 0.76), (0.28, 0.88), (0.19, 0.96)]
    amps = [0.030, 0.050, 0.060, 0.060, 0.050, 0.035, 0.020, 0.008]
    _fold_revolve(prof, 6, seg=44, fold_n=7, fold_amp=amps)
    # 束口：颈口收束 + 翻边
    cyl(0.185, 0.20, (0, 0, 1.02), bev=0.02, pid=6)
    tor(0.205, 0.045, (0, 0, 1.115), pid=6)
    # 系绳：颈上一圈麻绳
    tor(0.196, 0.030, (0, 0, 0.960), pid=3)
    # 补丁：正面一块粗布补丁（翻暗的同色，不抢主色）
    _dark(box((0.24, 0.05, 0.22), (0.02, -0.535, 0.34), bev=0.02, pid=6))


@motif("moneybag", "钱袋", az=30, el=20)
def mot_moneybag():
    # 钱袋：圆鼓布囊 + 抽绳（绳结与两截绳头）+ 袋口露两枚金币
    prof = [(0.26, 0.02), (0.45, 0.08), (0.54, 0.22), (0.545, 0.38),
            (0.48, 0.54), (0.36, 0.66), (0.24, 0.76), (0.17, 0.84)]
    amps = [0.025, 0.045, 0.055, 0.050, 0.040, 0.028, 0.018, 0.010]
    _fold_revolve(prof, 3, seg=40, fold_n=6, fold_amp=amps)
    # 抽绳：束口一圈 + 两截绳头垂下
    tor(0.185, 0.036, (0, 0, 0.855), pid=6)
    tube([(0.06, -0.175, 0.855), (0.16, -0.24, 0.74), (0.20, -0.28, 0.63)],
         0.030, pid=6, chaikin=2, closed=False)
    tube([(-0.10, -0.155, 0.855), (-0.20, -0.20, 0.76), (-0.24, -0.24, 0.70)],
         0.030, pid=6, chaikin=2, closed=False)
    # 袋口：两枚金币斜插在口沿（下半截埋进袋里）
    for sx, rz in ((-0.10, -26), (0.10, 22)):
        ob = cyl(0.15, 0.05, (0, 0, 0), bev=0.012, pid=8)
        ob.rotation_euler = (math.radians(52), math.radians(10), math.radians(rz))
        ob.location = (sx, -0.02, 0.96)


@motif("diamond", "钻石", az=30, el=20)
def mot_diamond():
    # 钻石：经典冠部 + 腰棱 + 亭部尖底；8 面瓣用「交替半径」做出冠部刻面明暗
    N = 8
    zt, zg, za = 1.02, 0.58, 0.02
    rt, rg = 0.255, 0.55
    vs, fs = [], []
    # 0..7 腰棱（交替半径 → 刻面折出明暗），8..15 台面（错半格）
    for i in range(N):
        a = 2 * math.pi * i / N
        rr = rg if i % 2 == 0 else rg * 0.80
        vs.append((rr * math.cos(a), rr * math.sin(a), zg))
    for i in range(N):
        a = 2 * math.pi * (i + 0.5) / N
        vs.append((rt * math.cos(a), rt * math.sin(a), zt))
    for i in range(N):
        j = (i + 1) % N
        fs.append((i, j, N + i))
        fs.append((N + i, j, N + ((i + 1) % N)))
    fs.append(tuple(range(N, 2 * N)))          # 台面
    # 亭部：腰棱各点收到下尖
    apex = len(vs)
    vs.append((0.0, 0.0, za))
    for i in range(N):
        fs.append((i, (i + 1) % N, apex))
    polymesh(vs, fs, pid=9, smooth=False)
    # 台面：整块浅色台面片（钻石「冰面」的读法）+ 靠镜头一侧的高光斜片
    tv = [(0.245 * math.cos(2 * math.pi * (i + 0.5) / N),
           0.245 * math.sin(2 * math.pi * (i + 0.5) / N), 1.020) for i in range(N)]
    polymesh(tv, [tuple(range(N))], pid=6, smooth=False, solid=0.014)
    tri = [(0.10, 0.20), (-0.12, 0.05), (0.12, 0.02)]
    hvs = [(x, -y, 1.035) for (x, y) in tri]
    polymesh(hvs, [(0, 1, 2)], pid=6, smooth=False, solid=0.010)


@motif("crate", "板条箱", az=30, el=26)
def mot_crate():
    # 板条箱：暗色内箱 + 四根角柱 + 三面板条（留缝）+ 正面斜撑
    box((0.80, 0.80, 0.86), (0, 0, 0.55), bev=0.02, pid=7)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box((0.13, 0.13, 1.00), (sx * 0.40, sy * 0.40, 0.55), bev=0.025, pid=3)
    # 正面/右侧/顶面：各三条板条（0.09 缝）
    for z in (0.19, 0.50, 0.81):
        box((0.80, 0.065, 0.22), (0, -0.43, z), bev=0.018, pid=3)
        box((0.065, 0.80, 0.22), (0.43, 0, z), bev=0.018, pid=3)
    for y in (-0.27, 0.0, 0.27):
        box((0.80, 0.22, 0.065), (0, y, 1.02), bev=0.018, pid=3)
    # 正面斜撑：一根斜板压在板条外，两端落在角柱上
    ob = box((0.86, 0.06, 0.15), (0, -0.475, 0.55), bev=0.015, pid=3)
    ob.rotation_euler = (0, math.radians(45), 0)


@motif("cap", "皮盔", az=26, el=20)
def mot_cap():
    # 皮盔：圆顶皮帽 + 卷边帽檐 + 两侧护耳 + 额前皮带铜扣
    blob(0.55, (0, 0, 0.64), 3, sx=1.0, sy=1.0, sz=0.76)
    # 帽檐：宽平檐 + 檐口一圈卷边，压住帽顶下沿
    cyl(0.655, 0.065, (0, 0, 0.40), bev=0.025, pid=3)
    tor(0.645, 0.055, (0, 0, 0.40), pid=3)
    # 护耳：两侧下垂的软皮片（上端压在帽檐下）
    for sx in (-1, 1):
        blob(0.24, (sx * 0.50, 0.02, 0.235), 3, sx=0.50, sy=0.95, sz=1.12,
             rot=(0, math.radians(sx * 8), 0))
    # 顶纽
    cyl(0.085, 0.06, (0, 0, 1.04), bev=0.02, pid=3)
    # 皮带 + 铜扣：横过帽前，皮带两端压在帽檐上
    box((0.62, 0.05, 0.085), (0, -0.50, 0.55), bev=0.015, pid=7)
    box((0.13, 0.055, 0.13), (0, -0.535, 0.55), bev=0.02, pid=8)


@motif("crown", "王冠", az=32, el=26)
def mot_crown():
    # 王冠：金环 + 五枚尖齿 + 齿尖红珠 + 环内暗红绒帽 + 底沿卷边
    ring(0.60, 0.48, 0.32, (0, 0, 0.44), verts=40, pid=8)
    tor(0.60, 0.045, (0, 0, 0.29), pid=8)
    # 绒帽：环内一顶矮圆顶，从环口露出来
    blob(0.47, (0, 0, 0.48), 4, sx=1.0, sy=1.0, sz=0.55)
    # 五枚尖齿：底埋进环口，向外微倾，齿尖缀红珠
    for k in range(5):
        a = 2 * math.pi * k / 5 + math.pi / 2
        px, py = 0.54 * math.cos(a), 0.54 * math.sin(a)
        ob = _cone(0.20, 0.46, (px, py, 0.78), verts=4, pid=8)
        ob.rotation_euler = (math.radians(9) * math.sin(a),
                             -math.radians(9) * math.cos(a),
                             a + math.pi / 4)
        blob(0.062, (px * 1.06, py * 1.06, 1.00), 4)
    # 环面正中的红宝石 + 两侧小的
    blob(0.10, (0, -0.585, 0.46), 4, sx=1.0, sy=0.55, sz=1.0)
    for sx in (-1, 1):
        blob(0.062, (sx * 0.26, -0.535, 0.46), 4, sx=1.0, sy=0.55, sz=1.0)


# ══ 批次 4：布衣 / 弓箭 / 箭矢 / 茅草 / 罗盘 / 铁箭头 / 铁钉 / 水壶 ══════════


def _facet_tube(pts, r, verts=6, pid=3, smooth=False):
    """折面细杆：沿折线放若干等边环再蒙面（替代曲线 bevel——曲线在近直折线
    上偶发法线退化，转成网格时会炸出巨大乱面）。"""
    import mathutils
    P = [mathutils.Vector(p) for p in pts]
    n = len(P)
    vs, rings = [], []
    for i in range(n):
        if i == 0:
            t = P[1] - P[0]
        elif i == n - 1:
            t = P[-1] - P[-2]
        else:
            t = P[i + 1] - P[i - 1]
        t.normalize()
        up = mathutils.Vector((0, 0, 1))
        if abs(t.dot(up)) > 0.95:
            up = mathutils.Vector((1, 0, 0))
        u = t.cross(up).normalized()
        v = t.cross(u).normalized()
        ring = []
        for k in range(verts):
            a = 2 * math.pi * k / verts
            p = P[i] + (u * math.cos(a) + v * math.sin(a)) * r
            ring.append(len(vs))
            vs.append(tuple(p))
        rings.append(ring)
    fs = []
    for i in range(n - 1):
        for k in range(verts):
            j = (k + 1) % verts
            fs.append((rings[i][k], rings[i][j], rings[i + 1][j], rings[i + 1][k]))
    fs.append(tuple(reversed(rings[0])))
    fs.append(tuple(rings[-1]))
    return polymesh(vs, fs, pid=pid, smooth=smooth)


def _arrow(group_pid=(3, 2, 4), shaft_len=0.92, shaft_r=0.030):
    """标准箭矢（箭杆 + 铁箭头 + 尾部三片羽）：从 x=0（尾）沿 +X 指向。
    返回对象列表；弓上的箭直接复用同一造型。"""
    objs = []
    objs.append(_facet_tube([(0.0, 0, 0), (shaft_len * 0.84, 0, 0)], shaft_r,
                            verts=6, pid=group_pid[0]))
    # 箭头：四棱扁叶，后缘插进箭杆
    objs.append(blade(0.115, 0.30, (shaft_len * 0.84 + 0.10, 0, 0),
                      rot=(0, math.radians(90), 0), flat=0.30, pid=group_pid[1]))
    # 尾羽：三片薄板绕杆尾 120° 立起，内缘贴住杆身
    for k in range(3):
        a = math.radians(90 + 120 * k)
        ob = box((0.30, 0.014, 0.14), (0, 0, 0), bev=0.006, pid=group_pid[2])
        ob.rotation_euler = (a, 0, 0)
        ob.location = (0.21, -math.sin(a) * 0.098, math.cos(a) * 0.098)
        objs.append(ob)
    # 尾端箭括：一小段深色箍，收住三片羽根
    objs.append(cyl(0.042, 0.07, (0.045, 0, 0), rot=(0, math.radians(90), 0),
                    pid=group_pid[1]))
    return objs


@motif("tunic", "布衣", az=26, el=16)
def mot_tunic():
    # 粗布上衣：正面剪影（长袖、V 领、下摆）挤出厚布 + 领口皮滚边 + 腰带铜扣
    outline = [
        (0.14, 0.94), (0.35, 0.95), (0.57, 0.88), (0.65, 0.70),
        (0.54, 0.58), (0.41, 0.62), (0.39, 0.05), (-0.39, 0.05),
        (-0.41, 0.62), (-0.54, 0.58), (-0.65, 0.70), (-0.57, 0.88),
        (-0.35, 0.95), (-0.14, 0.94), (0.0, 0.78),
    ]
    body = _extrude_xz(outline, -0.095, 0.095, pid=6, bev=0.04)
    # 布料竖向折痕：两道浅脊压出布的垂坠
    for x in (-0.20, 0.16):
        _facet_tube([(x, -0.125, 0.12), (x * 1.06, -0.135, 0.44),
                     (x * 1.06, -0.125, 0.86)], 0.028, verts=5, pid=6)
    # 领口：皮滚边沿 V 领一圈
    tube([(-0.19, -0.10, 0.955), (-0.09, -0.12, 0.86), (0.0, -0.13, 0.78),
          (0.09, -0.12, 0.86), (0.19, -0.10, 0.955)],
         radius=0.042, pid=3, chaikin=2, closed=False)
    # 腰带：横过衣身一圈 + 铜扣
    box((0.85, 0.235, 0.135), (0, 0, 0.33), bev=0.03, pid=3)
    box((0.15, 0.06, 0.15), (0, -0.135, 0.33), bev=0.022, pid=8)
    # 袖子中段的折痕（袖弯）
    for sx in (-1, 1):
        _facet_tube([(sx * 0.52, -0.115, 0.72), (sx * 0.60, -0.105, 0.58)],
                    0.022, verts=5, pid=6)


@motif("bowarrow", "弓箭", az=24, el=18)
def mot_bowarrow():
    # 弓与箭：竖握的木质长弓 + 弓弦 + 搭在弦上的箭（复用标准箭矢造型）
    import mathutils
    limb = [(-0.14, 0, 0.72), (-0.44, 0, 0.46), (-0.52, 0, 0.0),
            (-0.44, 0, -0.46), (-0.14, 0, -0.72)]
    tube(limb, radius=0.055, pid=3, chaikin=2, closed=False)
    # 弓弦：两端接弓梢；弦在弓的内侧
    tube([(-0.14, 0, 0.72), (-0.115, 0, 0.30), (-0.115, 0, 0.0),
          (-0.115, 0, -0.30), (-0.14, 0, -0.72)],
         radius=0.012, pid=6, chaikin=1, closed=False)
    # 箭：尾部在弦上 (x=-0.115)，箭头朝右外
    objs = _arrow()
    _place(objs, (-0.115, 0.02, 0.0), mathutils.Matrix.Rotation(
        math.radians(-8), 3, 'X'))
    # 握把：弓身的皮质缠握（在弓背中点）
    cyl(0.075, 0.20, (-0.505, 0, 0), rot=(0, 0, 0), pid=3)


@motif("arrow", "箭矢", az=26, el=18)
def mot_arrow():
    # 箭矢：箭杆 + 四棱铁箭头 + 尾部三片红羽 + 尾括
    import mathutils
    objs = _arrow()
    # 斜放：尾在左下、箭头在右上
    R = mathutils.Matrix.Rotation(math.radians(26), 3, 'Z')
    _place(objs, (-0.52, 0, 0.30), R)


@motif("straw", "茅草", az=28, el=20)
def mot_straw():
    # 茅草束：十几根稻草在中腰被麻绳捆住，上下两头散开
    import mathutils
    N = 14
    for i in range(N):
        a = 2 * math.pi * i / N
        r0 = 0.20 + 0.05 * math.sin(i * 2.1)
        r1 = 0.075 + 0.02 * math.sin(i * 1.7)
        r2 = 0.26 + 0.06 * math.cos(i * 1.3)
        top = 0.60 + 0.16 * math.sin(i * 1.9 + 0.5)
        bot = -0.55 - 0.12 * math.cos(i * 1.1)
        pts = [(r0 * math.cos(a), r0 * math.sin(a), bot),
               ((r0 + r1) * 0.5 * math.cos(a), (r0 + r1) * 0.5 * math.sin(a),
                (bot + 0.02) * 0.5),
               (r1 * math.cos(a), r1 * math.sin(a), 0.02),
               (r1 * math.cos(a), r1 * math.sin(a), (0.02 + top) * 0.5),
               (r2 * math.cos(a), r2 * math.sin(a), top)]
        _facet_tube(pts, 0.030, verts=5, pid=8)
    # 捆绳：内径等于草束外缘，绳正好勒在外圈（不穿进草杆里）+ 一个绳结
    tor(0.128, 0.032, (0, 0, 0.02), pid=3)
    blob(0.045, (0.11, -0.09, 0.02), 3, sx=1.4, sy=1.0, sz=1.0)


@motif("compass", "罗盘", az=28, el=22)
def mot_compass():
    # 罗盘：黄铜表壳 + 奶油表盘 + 红蓝指针 + 中心轴 + 顶环
    import mathutils
    R = _rot_to_cam(28, 22) @ mathutils.Euler(
        (math.radians(4), 0, math.radians(-6)), 'XYZ').to_matrix()
    objs = []
    objs.append(cyl(0.60, 0.20, (0, 0, 0), bev=0.03, pid=8))
    objs.append(tor(0.52, 0.05, (0, 0, 0.105), pid=8))
    objs.append(cyl(0.475, 0.05, (0, 0, 0.10), bev=0.015, pid=6))
    # 刻度：四向短刻线（表盘上压暗的小条）
    for k in range(8):
        a = math.pi / 2 * (k / 2.0)
        ln = 0.10 if k % 2 == 0 else 0.06
        ob = box((0.03, ln, 0.012), (0, 0, 0), bev=0.004, pid=7)
        ob.rotation_euler = (0, 0, a)
        ob.location = (0.40 * math.sin(a), 0.40 * math.cos(a), 0.132)
        objs.append(ob)
    # 指针：北红南暗两颗细长三角
    for sgn, pid in ((1, 4), (-1, 9)):
        vs = [(0, sgn * 0.36, 0), (-0.075, 0, 0), (0, 0, 0), (0.075, 0, 0)]
        ob = polymesh([(x, y, 0) for (x, y, _z) in vs], [(0, 1, 3), (2, 3, 1)],
                      pid=pid, smooth=False, solid=0.035)
        ob.location = (0, 0, 0.145)
        objs.append(ob)
    objs.append(cyl(0.055, 0.07, (0, 0, 0.16), pid=8))
    # 顶环：表壳上沿一颗提环
    objs.append(tor(0.10, 0.028, (0, 0.60, 0), rot=(math.radians(90), 0, 0), pid=8))
    _place(objs, (0, 0, 0.62), R)


@motif("arrowhead", "铁箭头", az=30, el=18)
def mot_arrowhead():
    # 铁箭头：四棱扁叶宽刃 + 铤座 + 一道亮钢箍（干净无毛刺）
    import mathutils
    blade(0.28, 0.72, (0, 0, 0.70), flat=0.30, pid=2)
    cyl(0.085, 0.30, (0, 0, 0.19), pid=2)
    tor(0.088, 0.028, (0, 0, 0.34), pid=0)
    tor(0.088, 0.026, (0, 0, 0.05), pid=0)
    # 斜放，箭尖朝右上
    grp = [o for o in list(__import__('bpy').context.scene.objects) if o.type == 'MESH']
    R = mathutils.Matrix.Rotation(math.radians(-16), 3, 'Y')
    _place(grp, (0, 0, 0), R)


@motif("nail", "铁钉", az=30, el=20)
def mot_nail():
    # 铁钉：一体成型的钉头-钉身-钉尖（单个回转体），斜插在画幅里
    import mathutils
    prof = [(0.00, 1.10), (0.155, 1.10), (0.165, 1.06), (0.15, 1.01),
            (0.085, 0.965), (0.072, 0.86), (0.062, 0.55), (0.048, 0.24),
            (0.026, 0.08), (0.00, 0.00)]
    _revolve(prof, 32, pid=1, smooth=True)
    # 斜放：钉头朝左上、钉尖朝右下
    R = mathutils.Matrix.Rotation(math.radians(-28), 3, 'Y')
    grp = [o for o in list(__import__('bpy').context.scene.objects) if o.type == 'MESH']
    _place(grp, (0, 0, 0), R)


@motif("canteen", "水壶", az=26, el=18)
def mot_canteen():
    # 军用水壶：扁鼓壶身 + 螺纹壶盖 + 颈箍 + 环形皮背带 + 正面竖带 + 提环
    objs = []
    # 壶身：扁鼓（X/Z 大、Y 薄），面朝镜头成鼓面
    objs.append(blob(0.53, (0, 0, 0.60), 2, sx=1.0, sy=0.34, sz=1.0))
    # 壶缘皮背带：绕壶身一圈 + 一圈颈箍
    objs.append(tor(0.52, 0.05, (0, 0, 0.60), rot=(math.radians(90), 0, 0), pid=3))
    objs.append(tor(0.155, 0.038, (0, 0, 1.10), pid=3))
    # 正面竖直皮带：从壶底绕到壶颈（两段，跨在鼓面上）
    objs.append(box((0.17, 0.09, 0.96), (0, -0.155, 0.60), bev=0.03, pid=3))
    # 壶颈 + 壶盖 + 盖顶压片
    objs.append(cyl(0.15, 0.22, (0, 0, 1.14), pid=2))
    objs.append(cyl(0.175, 0.15, (0, 0, 1.27), bev=0.03, pid=3))
    objs.append(cyl(0.115, 0.04, (0, 0, 1.36), bev=0.014, pid=2))
    # 提环：盖侧一颗金属小环
    objs.append(tor(0.09, 0.024, (0.175, 0, 1.30), rot=(0, math.radians(90), 0), pid=2))
    _place(objs, (0, 0, 0), None)


# ══ 批次 5：木杆 / 木瓦 / 锁子头罩 / 哨子 / 弩 / 战鼓 / 信封 / 狗尾巴草 ══════


@motif("poles", "木杆", az=30, el=24)
def mot_poles():
    # 木杆：一摞散落的长木杆（三层交错堆叠，杆端切口朝外）
    import mathutils
    layers = [
        (0.065, [(-0.05, 0.02, 18), (0.10, -0.10, -12), (-0.14, 0.14, 4)]),
        (0.195, [(0.06, 0.10, 10), (-0.08, -0.12, -16)]),
        (0.325, [(-0.02, 0.0, 6)]),
    ]
    for z, rows in layers:
        for (dx, dy, deg) in rows:
            a = math.radians(deg)
            d = mathutils.Vector((math.cos(a), math.sin(a), 0))
            c = mathutils.Vector((dx, dy, z))
            p0 = c - d * 0.82
            p1 = c + d * 0.82
            _facet_tube([tuple(p0), tuple(p1)], 0.065, verts=6, pid=3)
            # 端面年轮：切口上一小片深一点的圆片
            cyl(0.052, 0.012, (p1.x + d.x * 0.004, p1.y + d.y * 0.004, z),
                rot=(0, math.radians(90), -a), pid=8)


@motif("shingle", "木瓦", az=30, el=28)
def mot_shingle():
    # 木瓦：三排瓦片交叠铺开（下一排压住上一排下沿），边上一片翻起露厚
    rows = ((0.06, -0.34, 0), (0.155, -0.04, 1), (0.25, 0.26, 2))
    for z, y, r in rows:
        for k in range(3):
            x = (k - 1) * 0.435 + (0.02 if r % 2 else 0.0)
            ob = box((0.42, 0.56, 0.075), (x, y, z), bev=0.018, pid=3)
            ob.rotation_euler = (math.radians(-16), 0,
                                 math.radians(-2 + 2 * ((k + r) % 3)))
    # 侧边一片立起：露出瓦片厚度与切口
    ob = box((0.44, 0.07, 0.50), (-0.70, -0.02, 0.27), bev=0.018, pid=3)
    ob.rotation_euler = (math.radians(6), math.radians(-10), math.radians(4))
    # 顶上再压一片，尖端朝镜头（读成「一片瓦」）
    ob = box((0.44, 0.50, 0.07), (0.08, 0.44, 0.34), bev=0.018, pid=3)
    ob.rotation_euler = (math.radians(-20), 0, math.radians(4))


@motif("coif", "锁子头罩", az=26, el=18)
def mot_coif():
    # 锁子头罩：尖顶兜帽形（下摆披到肩上）+ 正面椭圆开口（压暗嵌面）+ 缘口铁边
    prof = [(0.60, 0.02), (0.66, 0.10), (0.62, 0.26), (0.56, 0.46),
            (0.52, 0.66), (0.47, 0.86), (0.38, 1.04), (0.26, 1.18),
            (0.12, 1.28), (0.00, 1.32)]
    _revolve(prof, 40, pid=1, smooth=True)
    fr = -math.pi / 2
    # 面部开口：扁椭圆暗面，贴在兜帽正面（平涂 + 翻法线 → 读成挖空的暗口）
    ob = blob(0.20, (0, -0.455, 0.86), 7, sx=1.35, sy=0.22, sz=1.15)
    _dark(ob)
    # 垂肩下摆的缘口：一圈深色边
    ob = tor(0.615, 0.055, (0, 0, 0.055), pid=2)
    ob2 = tor(0.515, 0.04, (0, 0, 0.68), pid=1)
    # 兜帽中缝：一道浅脊从顶到开口
    _facet_tube([(0, -0.02, 1.30), (0, -0.34, 1.10), (0, -0.46, 0.98)],
                0.03, verts=5, pid=1)


@motif("whistle", "哨子", az=30, el=22)
def mot_whistle():
    # 哨子：黄铜哨身（顶上开哨口）+ 扁吹嘴 + 尾环
    box((0.46, 0.34, 0.40), (0.14, 0, 0.50), bev=0.075, pid=8)
    # 吹嘴：扁管从哨身左侧伸出
    box((0.40, 0.24, 0.17), (-0.30, 0, 0.56), bev=0.045, pid=8)
    box((0.10, 0.26, 0.19), (-0.47, 0, 0.56), bev=0.03, pid=8)
    # 哨口：吹嘴一侧顶面上的窄暗缝（哨子发声口的位置）
    box((0.16, 0.22, 0.09), (-0.02, 0, 0.705), rot=(0, math.radians(-6), 0),
        bev=0.015, pid=7)
    # 尾环：哨身右后端一颗提环
    tor(0.105, 0.028, (0.40, 0, 0.50), rot=(0, math.radians(90), 0), pid=8)


@motif("crossbow", "弩", az=28, el=26)
def mot_crossbow():
    # 弩：木弩臂 + 横向弯弓 + 弓弦 + 居中的上膛弩箭 + 弦枕 + 扳机
    # 弩臂（沿 X）+ 尾托
    box((1.20, 0.17, 0.19), (0.0, 0, 0.36), bev=0.03, pid=3)
    box((0.22, 0.25, 0.27), (-0.60, 0, 0.34), bev=0.04, pid=3)
    # 弯弓：横跨 Y 的弧形，两端略翘
    tube([(0.34, -0.58, 0.52), (0.46, -0.30, 0.55), (0.50, 0, 0.56),
          (0.46, 0.30, 0.55), (0.34, 0.58, 0.52)], radius=0.062, pid=3, chaikin=2)
    # 弓弦：两端连弓梢，横过弩臂上方
    tube([(0.34, -0.58, 0.52), (0.34, 0, 0.515), (0.34, 0.58, 0.52)],
         radius=0.014, pid=6, chaikin=1)
    # 弩箭：居中搭在弩臂上方，箭尖朝前
    ar = _arrow(shaft_len=0.94, shaft_r=0.028)
    _place(ar, (-0.20, 0, 0.525), None)
    # 弦枕：弩臂前端一块小木档（顶面托住弦）
    box((0.11, 0.19, 0.13), (0.34, 0, 0.46), bev=0.02, pid=3)
    # 扳机：弩臂下方的短杆
    rod((-0.10, 0, 0.28), (-0.16, 0, 0.09), 0.038, pid=2)


@motif("drum", "战鼓", az=28, el=24)
def mot_drum():
    # 战鼓：红鼓身 + 奶油鼓面 + 缘箍 + 之字形张绳 + 两支鼓槌
    prof = [(0.00, 0.06), (0.30, 0.06), (0.46, 0.10), (0.55, 0.26),
            (0.575, 0.50), (0.55, 0.74), (0.46, 0.90), (0.30, 0.94),
            (0.00, 0.94)]
    _revolve(prof, 40, pid=4, smooth=True)
    # 鼓面：上下两片奶油皮，直径略小于鼓沿
    cyl(0.44, 0.05, (0, 0, 0.955), bev=0.015, pid=6)
    cyl(0.44, 0.05, (0, 0, 0.045), bev=0.015, pid=6)
    # 缘箍：上下各一道木圈
    tor(0.475, 0.045, (0, 0, 0.925), pid=3)
    tor(0.475, 0.045, (0, 0, 0.075), pid=3)
    # 之字张绳：上下缘之间来回穿，绳贴鼓身外
    N = 10
    pts = []
    for i in range(N + 1):
        a = 2 * math.pi * i / N * 1.0
        z = 0.90 if i % 2 == 0 else 0.10
        rr = 0.575 + 0.035
        pts.append((rr * math.cos(a), rr * math.sin(a), z))
    _facet_tube(pts, 0.022, verts=4, pid=6)
    # 两支鼓槌：横搭在鼓面上
    for dy, deg in ((-0.10, 14), (0.10, -10)):
        a = math.radians(deg)
        d = (math.cos(a), math.sin(a), 0)
        rod((-0.44 * d[0], dy - 0.30, 0.985), (0.44 * d[0], dy + 0.30, 0.985),
            0.032, pid=3)
        blob(0.065, (0.44 * d[0], dy + 0.30, 0.985), 6)


@motif("envelope", "信封", az=28, el=22)
def mot_envelope():
    # 信封：厚纸信身 + 翻折封舌（压暗）+ 红蜡封
    import mathutils
    R = _rot_to_cam(28, 22) @ mathutils.Euler(
        (math.radians(3), 0, math.radians(-7)), 'XYZ').to_matrix()
    objs = []
    objs.append(box((0.96, 0.66, 0.075), (0, 0, 0), bev=0.022, pid=6))
    # 封舌：三角折片压在正面（+Z 面），整体压暗一档读成折过来的纸
    tri = [(-0.48, 0.33), (0.48, 0.33), (0.0, -0.11)]
    vs = [(x, y, 0.050) for (x, y) in tri]
    objs.append(_dark(polymesh(vs, [(0, 1, 2)], pid=6, smooth=False, solid=0.026)))
    # 红蜡封：封舌尖上一团压扁的蜡
    objs.append(blob(0.125, (0, -0.075, 0.085), 4, sx=1.0, sy=1.0, sz=0.50))
    _place(objs, (0, 0, 0.56), R)


@motif("foxtail", "狗尾巴草", az=26, el=16)
def mot_foxtail():
    # 狗尾巴草（旧版构图）：绿茎 + 两片贴茎叶 + 斜顶的胖毛穗（成排毛刺）
    import mathutils
    stalk = [(-0.12, 0.0, -0.92), (-0.08, 0.0, -0.45), (0.0, 0.0, 0.04),
             (0.06, 0.0, 0.26)]
    tube(stalk, radius=0.046, pid=5, chaikin=2, closed=False)
    # 叶片：两片扁平长叶，根贴茎、梢朝外上翘
    for sx, deg, zc, ln in ((-1, 34, -0.34, 0.34), (1, -26, -0.60, 0.30)):
        blob(ln, (sx * 0.22, 0.0, zc), 5, sx=1.9, sy=0.11, sz=0.30,
             rot=(0, math.radians(deg * sx), math.radians(sx * 8)))
    # 穗轴：从茎顶斜向上，穗身是胖鼓包
    base = mathutils.Vector((0.06, 0.0, 0.26))
    tip = mathutils.Vector((0.34, 0.0, 1.02))
    axis = (tip - base).normalized()
    center = base + (tip - base) * 0.5
    head_len = (tip - base).length
    rot = axis.to_track_quat('Z', 'Y').to_euler()
    head_r = 0.20
    blob(head_r, tuple(center), 3, sx=1.0, sy=1.0, sz=head_len / head_r * 0.58,
         rot=(rot.x, rot.y, rot.z))
    # 毛刺：沿穗轴 6 圈 × 9 根，朝外斜上翘（根部埋进穗身）
    up = mathutils.Vector((0, 0, 1))
    side = axis.cross(up).normalized()
    side2 = axis.cross(side).normalized()
    for k in range(6):
        t = 0.12 + 0.16 * k
        r_at = head_r * math.sqrt(max(1 - (2 * t - 1) ** 2 * 0.62, 0.10))
        for j in range(9):
            a = 2 * math.pi * j / 9 + (0.35 if k % 2 else 0.0)
            radial = (side * math.cos(a) + side2 * math.sin(a)).normalized()
            p = base + axis * (head_len * t) + radial * (r_at * 0.62)
            d = (radial * 0.86 + axis * 0.50).normalized()
            ob = _cone(0.048, 0.19, tuple(p + d * 0.06), verts=4, pid=8)
            ob.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()


# ══ 批次 6：弹弓 / 星章 / 木锯 / 试管架 / 路牌 / 锚 / 锥形瓶 ═════════════════
# 平板件先按正视图画轮廓（XY 平面、+Z 朝镜头），再整组 _rot_to_cam 转到镜头
# 前；立件直接按世界 Z 向上摆。相接件一律互相嵌入：不留缝、不留悬空件。


def _extrude_xy(pts, z0, z1, pid=3, bev=0.0, smooth=False):
    """XY 平面多边形沿 Z 挤出成板（正面朝 +Z）：锯条锯齿/箭头路牌/锚爪这类
    「先画正视图轮廓、再转到镜头前」的平板件用它。"""
    vs = [(x, y, z) for z in (z0, z1) for (x, y) in pts]
    n = len(pts)
    fs = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))
    return polymesh(vs, fs, pid=pid, smooth=smooth, bev=bev)


def _ring_extrude_xy(outer, inner, z0, z1, pid=3, bev=0.0):
    """两条等点数闭合轮廓（外/内）沿 Z 挤出成环形板：锯柄的握孔用（孔是真
    几何通孔，不是深色贴片）。"""
    n = len(outer)
    vs = ([(x, y, z0) for (x, y) in outer] + [(x, y, z0) for (x, y) in inner]
          + [(x, y, z1) for (x, y) in outer] + [(x, y, z1) for (x, y) in inner])
    fs = []
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))                          # 底面环带
        fs.append((2 * n + i, 3 * n + i, 3 * n + j, 2 * n + j))  # 前面环带
        fs.append((i, 2 * n + i, 2 * n + j, j))                  # 外壁
        fs.append((n + i, n + j, 3 * n + j, 3 * n + i))          # 内壁
    return polymesh(vs, fs, pid=pid, smooth=False, bev=bev)


@motif("slingshot", "弹弓", az=28, el=20)
def mot_slingshot():
    # 手用弹弓：Y 形木叉（粗握柄 + 两根外张弯叉）+ 叉间绷着的两条红皮筋和皮兜
    import mathutils
    objs = []
    # 握柄：下端收细的圆木柄，顶上与叉根相接
    prof = [(0.00, -0.96), (0.08, -0.94), (0.115, -0.80), (0.135, -0.55),
            (0.135, -0.30), (0.14, -0.10), (0.00, -0.08)]
    objs.append(_revolve(prof, 32, pid=3, smooth=True))
    # 叉根：握柄顶上的一团，把柄与两根弯叉连成一体
    objs.append(blob(0.168, (0, 0, -0.06), 3, sx=1.06, sy=0.86, sz=0.95))
    # 两根弯叉：根部埋进柄内，向外上方弯到叉尖
    for sx in (-1, 1):
        pts = [(-sx * 0.02, 0, -0.22), (sx * 0.11, 0, 0.04),
               (sx * 0.27, 0, 0.28), (sx * 0.41, 0, 0.50),
               (sx * 0.47, 0, 0.70)]
        objs.append(tube(pts, radius=0.098, pid=3, chaikin=2, closed=False))
        # 叉尖圆头：皮筋挂在它前面
        objs.append(blob(0.105, (sx * 0.47, 0, 0.71), 3))
    # 握把皮缠：下段一道深色皮箍（内缘勒进木柄）
    objs.append(cyl(0.152, 0.24, (0, 0, -0.58), bev=0.03, pid=7))
    # 皮筋：叉尖前侧 → 皮兜两角，红线绷紧、中段略垂
    for sx in (-1, 1):
        objs.append(tube([(sx * 0.46, -0.04, 0.64), (sx * 0.35, -0.20, 0.44),
                          (sx * 0.165, -0.28, 0.24)], radius=0.040, pid=4,
                         chaikin=2))
    # 皮兜：叉间下部的横长皮片（正对镜头，两端圆圆收边），中间一道深色夹缝
    objs.append(box((0.44, 0.10, 0.26), (0, -0.35, 0.15),
                    rot=(0, 0, math.radians(28)), bev=0.082, bev_seg=4, pid=4))
    objs.append(box((0.32, 0.045, 0.05), (0.02, -0.404, 0.15),
                    rot=(0, 0, math.radians(28)), bev=0.012, pid=7))
    # 整组轻倾：叉口朝镜头、柄略斜
    R = (mathutils.Matrix.Rotation(math.radians(-9), 3, 'Y')
         @ mathutils.Matrix.Rotation(math.radians(4), 3, 'Z'))
    _place(objs, (0, 0, 0.02), R)


@motif("star_badge", "星章", az=26, el=18)
def mot_star_badge():
    # 五角星胸章：厚金五角星章体 + 红珐琅内星 + 顶部短绶带条与金挂片
    import mathutils
    R = _rot_to_cam(26, 18) @ mathutils.Euler(
        (math.radians(5), 0, math.radians(-9)), 'XYZ').to_matrix()
    objs = []
    # 金章体：厚五角星（面朝镜头），内星四周留出宽金边
    objs.append(_star_prism(0.66, 0.285, 0.22, pid=8))
    inner = _star_prism(0.38, 0.17, 0.12, pid=4)
    inner.location = (0, 0, 0.09)
    objs.append(inner)
    # 绶带条：横条压在星顶尖后，红底 + 两道米白竖纹
    objs.append(box((0.74, 0.26, 0.10), (0, 0.90, -0.05), bev=0.024, pid=4))
    for sx in (-1, 1):
        objs.append(box((0.078, 0.255, 0.022), (sx * 0.16, 0.90, 0.006),
                        bev=0.006, pid=6))
    # 金挂片：星顶尖后方的一道窄颈（星尖在前、只从缺口里露出），上下都埋进件里
    objs.append(_extrude_xy([(-0.115, 0.50), (0.115, 0.50),
                             (0.085, 0.87), (-0.085, 0.87)],
                            -0.125, -0.015, pid=8, bev=0.02))
    _place(objs, (0, 0, 0.9), R)


@motif("handsaw", "木锯", az=30, el=20)
def mot_handsaw():
    # 手锯：D 形木柄（大真握孔）+ 宽长锯条（下缘 6 颗大锯齿）+ 折边钢脊，斜执
    import mathutils
    objs = []
    # 锯条轮廓：背缘从柄端向右下斜、下缘近水平，下缘挂 6 颗大三角齿
    x0, x1 = -0.02, 1.70
    xa, xb = 0.44, 1.62
    NT = 6
    pitch = (xb - xa) / NT

    def y_spine(x):
        return 0.48 - 0.22 * (x - x0) / (x1 - x0)

    def y_root(x):
        return 0.14 + 0.08 * (x - xa) / (xb - xa)

    pts = [(x0, y_spine(x0)), (x1, y_spine(x1)), (x1, 0.10)]
    for k in range(NT - 1, -1, -1):
        xl = xa + pitch * k
        xr = xl + pitch
        pts.append((xr, y_root(xr)))
        pts.append(((xl + xr) / 2, y_root((xl + xr) / 2) - 0.19))
        pts.append((xl, y_root(xl)))
    pts.append((x0, y_root(x0) - 0.005))
    objs.append(_extrude_xy(pts, -0.032, 0.032, pid=1))
    # 折边钢脊：沿背缘压在锯条上的一道深钢条（两端埋进锯条/柄里）
    objs.append(_extrude_xy([(x0, y_spine(x0) - 0.075), (1.68, y_spine(1.68) - 0.075),
                             (1.68, y_spine(1.68)), (x0, y_spine(x0))],
                            -0.050, 0.050, pid=2, bev=0.012))
    # D 形木柄：锯条根从柄前上缘插入，大握孔在中段（手画轮廓 + 真孔）
    outer = [(0.04, 0.50), (-0.06, 0.58), (-0.21, 0.62), (-0.35, 0.59),
             (-0.47, 0.51), (-0.55, 0.39), (-0.58, 0.24), (-0.58, 0.08),
             (-0.55, -0.08), (-0.48, -0.23), (-0.37, -0.34), (-0.24, -0.38),
             (-0.10, -0.36), (0.00, -0.28), (0.04, -0.16), (0.05, 0.22)]
    hcx, hcy, hrx, hry = -0.27, 0.09, 0.185, 0.16
    # 内孔按「外缘各点相对孔心的方位角」取样：桥面沿径向对齐，孔才是正椭圆
    inner = []
    for (x, y) in outer:
        a = math.atan2(y - hcy, x - hcx)
        inner.append((hcx + hrx * math.cos(a), hcy + hry * math.sin(a)))
    objs.append(_ring_extrude_xy(outer, inner, -0.11, 0.11, pid=3, bev=0.032))
    # 斜执：平板面正对镜头，锯条朝右上、齿朝右下
    R = (_rot_to_cam(30, 20)
         @ mathutils.Matrix.Rotation(math.radians(17), 3, 'Z'))
    _place(objs, (0, 0, 0.9), R)


@motif("testtube_rack", "试管架", az=26, el=20)
def mot_testtube_rack():
    # 木制试管架：厚底座 + 两根立柱 + 横档夹圈，三支试管（红/绿/琥珀液体 + 蓝玻璃）
    import mathutils
    objs = []
    # 底座 / 立柱 / 横档（端头互相嵌入，成一体木框）
    objs.append(box((2.02, 0.64, 0.20), (0, 0.02, 0.10), bev=0.045, pid=3))
    for sx in (-1, 1):
        objs.append(box((0.17, 0.30, 0.94), (sx * 0.82, 0.04, 0.60), bev=0.03, pid=3))
    objs.append(box((1.72, 0.28, 0.16), (0, 0.04, 0.88), bev=0.035, pid=3))
    # 三支试管：下部液体色（圆底），上部蓝玻璃，白玻璃口唇，深色管口
    tubes = [(-0.44, 4, 0.92), (0.0, 5, 0.82), (0.44, 8, 1.00)]
    ty = -0.14
    r = 0.152
    for tx, liq, lvl in tubes:
        prof = [(0.00, 0.13), (0.06, 0.136), (0.115, 0.162),
                (0.148, 0.214), (r, 0.30), (r, lvl), (0.00, lvl)]
        lat = _revolve(prof, 40, pid=liq, smooth=True)
        lat.location = (tx, ty, 0)
        objs.append(lat)
        # 玻璃段略细 0.004：套进液面以下，避开共面 z-fight
        gr = r - 0.004
        depth = 1.32 - (lvl - 0.05)
        objs.append(cyl(gr, depth, (tx, ty, (lvl - 0.05 + 1.32) / 2), pid=9))
        # 口唇白玻璃圈 + 深色管口（坐在玻璃顶面上，不外露缝隙）
        objs.append(tor(r - 0.002, 0.032, (tx, ty, 1.312), pid=6))
        objs.append(cyl(0.106, 0.03, (tx, ty, 1.325), pid=7))
        # 横档木夹圈：内缘勒进试管、后缘埋进横档
        objs.append(tor(r + 0.035, 0.045, (tx, ty, 0.88), pid=3))
    # 整组轻倾
    R = (mathutils.Matrix.Rotation(math.radians(-6), 3, 'Y')
         @ mathutils.Matrix.Rotation(math.radians(3), 3, 'Z'))
    _place(objs, (0, 0, 0.06), R)


@motif("signpost", "路牌", az=27, el=18)
def mot_signpost():
    # 木路标：方木立柱 + 上下两块反向箭头木牌，牌面压深色箭头（无字，用形状指路）
    import mathutils
    objs = []
    objs.append(box((0.27, 0.27, 1.92), (0, 0.10, 0.02), bev=0.028, pid=3))
    objs.append(frustum(0.30, 0.30, 0.17, 0.17, 0.15, (0, 0.10, 1.05), pid=3))
    # 上牌指右、下牌指左；箭头牌 = 主板 + 外扩三角头，牌背埋进立柱
    for zc, sgn in ((0.62, 1), (0.0, -1)):
        pts = [(-0.30 * sgn, 0.13), (0.46 * sgn, 0.13), (0.46 * sgn, 0.22),
               (0.86 * sgn, 0.0), (0.46 * sgn, -0.22), (0.46 * sgn, -0.13),
               (-0.30 * sgn, -0.13)]
        objs.append(_extrude_xz([(x, z + zc) for (x, z) in pts],
                                -0.19, 0.02, pid=3, bev=0.022))
        ap = [(-0.16 * sgn, 0.045), (0.18 * sgn, 0.045), (0.18 * sgn, 0.105),
              (0.40 * sgn, 0.0), (0.18 * sgn, -0.105), (0.18 * sgn, -0.045),
              (-0.16 * sgn, -0.045)]
        objs.append(_extrude_xz([(x, z + zc) for (x, z) in ap],
                                -0.205, -0.185, pid=7))
    # 轻倾：立柱略歪，牌面朝向镜头
    R = (mathutils.Matrix.Rotation(math.radians(-5), 3, 'Y')
         @ mathutils.Matrix.Rotation(math.radians(5), 3, 'Z'))
    _place(objs, (0, 0, 0.05), R)


@motif("anchor", "锚", az=28, el=16)
def mot_anchor():
    # 船锚：顶环 + 立柄 + 横杆 + 自锚冠向上外挑的弯臂 + 两片三角锚爪（深铁灰双色）
    import mathutils
    R = _rot_to_cam(28, 16) @ mathutils.Euler(
        (0, 0, math.radians(-8)), 'XYZ').to_matrix()
    objs = []
    # 立柄（顶端埋进顶环下缘，下端接锚冠）
    objs.append(box((0.18, 1.10, 0.18), (0, 0.25, 0), bev=0.035, pid=2))
    # 顶环：真孔
    objs.append(tor(0.15, 0.055, (0, 0.92, 0), pid=1))
    # 横杆 + 两端圆头
    objs.append(box((1.12, 0.15, 0.17), (0, 0.52, 0), bev=0.032, pid=1))
    for sx in (-1, 1):
        objs.append(blob(0.086, (sx * 0.56, 0.52, 0), 1, sx=1.15, sz=1.0))
    # 锚冠：柄底的圆头（全锚最低点，在正中）
    objs.append(blob(0.145, (0, -0.33, 0), 2, sx=1.22, sy=0.92, sz=1.05))
    # 两弯臂：从锚冠内向外上挑（中点不低于锚冠，不成 W 形）
    for sx in (-1, 1):
        objs.append(tube([(0, -0.31, 0), (sx * 0.26, -0.30, 0),
                          (sx * 0.44, -0.17, 0), (sx * 0.52, 0.02, 0)],
                         radius=0.082, pid=2, chaikin=2))
    # 两片三角锚爪：底边压在弯臂端头上（半边嵌入臂身），尖端朝外上
    for sx in (-1, 1):
        tri = [(sx * 0.365, 0.09), (sx * 0.675, -0.05), (sx * 0.66, 0.34)]
        objs.append(_extrude_xy(tri, -0.075, 0.075, pid=1, bev=0.014))
    _place(objs, (0, 0, 0.66), R)


@motif("flask", "锥形瓶", az=27, el=17)
def mot_flask():
    # 锥形瓶：直锥瓶身（下段绿液 + 上段蓝玻璃）+ 细长颈 + 白玻璃口唇 + 深色瓶口
    objs = []
    L = 0.56
    rl = 0.52 - (0.52 - 0.175) * (L - 0.14) / (0.86 - 0.14)
    # 液体段：平底 + 直锥到液面（液面是平盘，读成液位线）
    lprof = [(0.00, 0.00), (0.42, 0.00), (0.48, 0.03), (0.515, 0.09),
             (0.52, 0.14), (rl, L), (0.00, L)]
    objs.append(_revolve(lprof, 48, pid=5, smooth=True))
    # 玻璃段：液面以下 0.004 内收套进液体（无共面），锥肩 → 细长颈 → 口唇
    gprof = [(rl - 0.004, L - 0.025), (0.175, 0.86), (0.145, 0.92),
             (0.140, 1.24), (0.163, 1.28), (0.170, 1.31), (0.0, 1.31)]
    objs.append(_revolve(gprof, 48, pid=9, smooth=True))
    # 白玻璃口唇圈 + 深色瓶口（坐在玻璃顶面上）
    objs.append(tor(0.150, 0.032, (0, 0, 1.298), pid=6))
    objs.append(cyl(0.112, 0.030, (0, 0, 1.302), pid=7))
    _place(objs, (0, 0, 0), None)
