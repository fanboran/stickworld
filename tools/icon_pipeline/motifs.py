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

Q 版通则（本轮全库从零重写）：主要体块占画幅 40~60%，关键部位夸张放大、次要部位缩粗
缩短；大倒角、少尖角，一枚三五个饱满体块、没有碎面；整体斜 6~14° 制造动势；一枚一个
主色 + 一个点缀色；不摆铆钉/板缝/木纹这类 20px 看不见的小件；窄缝要么留到 0.11 以上
（64 档约 6px，小游戏垫边不会搭上）要么不留。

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

# ══ Q 版重置·全套母题从零重写 ══════════════════════════════════════════════
# 排序即验收页顺序：小游戏在用的 55 枚排在最前（主会话先并这一批），其余母题随后。
# 每枚一个 build 函数，函数头一行注释写画的是什么。

# ── 小游戏 1/6：工具与器物 ─────────────────────────────────────────────────
@motif("flag", "旗帜", az=22, el=14, key_e=6.0)
def _m_flag():
    # 旗帜：粗木杆＋两片厚布错开扬起＋金杆顶（布要鼓、要飘）
    rod((0.02, 0, -0.02), (-0.05, 0, 1.24), 0.080, pid=3)
    sph(0.125, (-0.05, 0, 1.34), pid=8)
    box((0.60, 0.13, 0.52), (0.30, 0.0, 1.02), rot=(0, math.radians(-10), math.radians(-6)),
        bev=0.14, pid=4, smooth=True)
    box((0.44, 0.13, 0.34), (0.50, 0.02, 0.70), rot=(0, math.radians(-20), math.radians(-14)),
        bev=0.12, pid=4, smooth=True)


@motif("barrel", "木桶")
def _m_barrel():
    # 木桶：矮胖大肚（球压扁）＋两道粗铁箍＋米白顶盖
    blob(0.54, (0, 0, 0.52), 3, 1.0, 1.0, 0.86)
    cyl(0.42, 0.10, (0, 0, 0.94), pid=6)
    tor(0.50, 0.062, (0, 0, 0.72), pid=7)
    tor(0.515, 0.062, (0, 0, 0.34), pid=7)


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
    # 斧头：粗短木柄＋超大圆斧刃（刃体占画幅近半）＋柄尾配重球
    rod((0.0, 0, -0.02), (0.06, 0, 1.00), 0.090, pid=3)
    sph(0.10, (0.0, 0, -0.04), pid=8)
    blade(0.32, 0.64, (0.16, 0, 0.84), rot=(0, math.radians(86), 0), flat=0.34, pid=2)
    box((0.26, 0.26, 0.30), (-0.10, 0, 0.84), bev=0.07, pid=1, smooth=True)       # 刃背


@motif("saw", "木锯")
def _m_saw():
    # 木锯：厚背锯身＋四枚大锯齿＋圆木握把（锯身斜挑，带点甩出去的劲）
    t = math.radians(-18)
    A = (math.cos(t), 0.0, -math.sin(t))
    B = (math.sin(t), 0.0, math.cos(t))

    def P(u, v=0.0):
        return (A[0] * u + B[0] * v, 0.0, 0.56 + A[2] * u + B[2] * v)

    box((0.94, 0.09, 0.34), P(0.06), rot=(0, t, 0), bev=0.05, pid=2, smooth=True)
    for i in range(4):
        blade(0.115, 0.30, P(-0.28 + i * 0.24, -0.20), rot=(math.pi, t, 0), flat=0.55, pid=2)
    tor(0.185, 0.085, P(-0.52), rot=(math.radians(90), 0, 0), pid=3)              # 圆握把
    box((0.20, 0.12, 0.24), P(-0.40), rot=(0, t, 0), bev=0.05, pid=3, smooth=True)


@motif("campfire", "篝火")
def _m_campfire():
    # 篝火：三根交叉粗柴＋三团跳起来的火苗（中团最大、两侧外倾）
    rod((-0.52, 0.10, 0.10), (0.46, 0.22, 0.10), 0.105, pid=3)
    rod((-0.44, -0.20, 0.10), (0.50, -0.02, 0.12), 0.100, pid=3)
    drop_mesh(0.62, (0, 0, 0.42), pid=8, extrude=0.26, bevel=0.075)
    drop_mesh(0.36, (-0.26, 0.02, 0.34), pid=4, extrude=0.16, bevel=0.055)
    drop_mesh(0.32, (0.26, -0.02, 0.30), pid=4, extrude=0.16, bevel=0.055)


@motif("anvil", "铁砧")
def _m_anvil():
    # 铁砧：矮胖底座＋外扩砧身＋超大台面＋粗角喙（台面占到画幅一半宽）
    box((0.50, 0.42, 0.22), (0, 0, 0.11), bev=0.07, pid=2, smooth=True)
    box((0.58, 0.44, 0.20), (0, 0, 0.30), bev=0.08, pid=2, smooth=True)
    box((1.00, 0.40, 0.26), (0, 0, 0.52), rot=(0, 0, math.radians(-2)), bev=0.10,
        pid=1, smooth=True)
    blob(0.24, (0.58, 0, 0.52), 1, 1.5, 0.6, 0.7)                                # 角喙


@motif("door", "木门")
def _m_door():
    # 木门：粗门框＋厚门板（微开）＋大金门把（门板斜一点，像刚被推开）
    box((0.18, 0.20, 1.30), (-0.44, 0, 0.65), bev=0.04, pid=7)
    box((0.18, 0.20, 1.30), (0.44, 0, 0.65), bev=0.04, pid=7)
    box((1.10, 0.20, 0.18), (0, 0, 1.32), bev=0.04, pid=7)
    box((0.72, 0.13, 1.16), (0.02, -0.02, 0.62), rot=(0, math.radians(-6), 0),
        bev=0.07, pid=3, smooth=True)
    sph(0.075, (0.28, -0.12, 0.62), pid=8)


@motif("cloth_tunic", "布衣")
def _m_cloth_tunic():
    # 布衣：胖衣身＋两只大袖子＋一圈粗领口（衣身圆鼓，袖子甩开）
    blob(0.40, (0, 0, 0.52), 6, 0.95, 0.72, 1.05)
    rod((0.26, 0, 0.72), (0.52, 0.02, 0.42), 0.155, pid=6)
    rod((-0.26, 0, 0.72), (-0.52, 0.02, 0.42), 0.155, pid=6)
    tor(0.18, 0.062, (0, 0, 0.92), pid=3)
    box((0.62, 0.42, 0.14), (0, 0, 0.24), bev=0.06, pid=3, smooth=True)          # 腰带


@motif("flask", "药瓶")
def _m_flask():
    # 药瓶：圆胖绿药身＋短颈＋米白软木塞（瓶身占满，塞子歪一点）
    blob(0.42, (0, 0, 0.46), 5, 1.0, 1.0, 1.05)
    cyl(0.15, 0.22, (0, 0, 0.90), pid=9)
    cyl(0.17, 0.16, (0.02, 0, 1.06), rot=(0, math.radians(8), 0), pid=6)
    blob(0.10, (-0.18, -0.14, 0.72), 6, 1.0, 0.45, 0.6)                          # 高光


@motif("whistle", "哨子")
def _m_whistle():
    # 哨子：胖身哨腔＋粗吹嘴＋大挂环（腔体圆鼓，吹嘴斜挑）
    blob(0.34, (0.06, 0, 0.44), 8, 1.15, 0.85, 0.9)
    rod((-0.10, 0, 0.40), (-0.52, 0, 0.62), 0.135, pid=8)
    tor(0.155, 0.055, (0.36, 0, 0.44), rot=(math.radians(90), 0, 0), pid=2)
    box((0.16, 0.18, 0.10), (0.08, 0, 0.72), bev=0.03, pid=7)


# ── 小游戏 2/6：武器与防具 ─────────────────────────────────────────────────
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
    # 箭矢：三支粗箭捆成一束斜放＋大箭头＋两片红尾羽（箭头与尾羽都要够大）
    a = math.radians(28)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))
    for off, dl, y in ((-0.22, -0.10, 0.06), (0.22, -0.06, 0.06), (0.0, 0.08, -0.07)):
        L = 1.00 + dl
        cx = A[0] * dl * 0.5 + B[0] * off
        cz = 0.66 + A[2] * dl * 0.5 + B[2] * off
        rod((cx - A[0] * L * 0.5, y, cz - A[2] * L * 0.5),
            (cx + A[0] * L * 0.5, y, cz + A[2] * L * 0.5), 0.055, pid=3)
        tu = dl * 0.5 + L * 0.5 + 0.16
        blade(0.155, 0.40, (A[0] * tu + B[0] * off, y, 0.66 + A[2] * tu + B[2] * off),
              rot=(0, a, 0), flat=0.45, pid=2)
        fu = dl * 0.5 - L * 0.5 + 0.20
        blob(0.115, (A[0] * fu + B[0] * off, y, 0.66 + A[2] * fu + B[2] * off), 4,
             0.55, 0.45, 1.5, rot=(0, a, 0))


@motif("spear", "长矛")
def _m_spear():
    # 长矛：粗矛杆斜放＋大叶矛头＋一圈缠绳（矛头占画幅三分之一才不显得像竖线）
    a = math.radians(-14)
    A = (math.sin(a), 0.0, math.cos(a))
    rod((-A[0] * 0.66, 0, 0.62 - A[2] * 0.66), (A[0] * 0.62, 0, 0.62 + A[2] * 0.62),
        0.075, pid=3)
    blade(0.26, 0.62, (A[0] * 0.92, 0, 0.62 + A[2] * 0.92), rot=(0, a, 0), flat=0.38, pid=2)
    tor(0.095, 0.045, (A[0] * 0.56, 0, 0.62 + A[2] * 0.56), rot=(0, a, 0), pid=4)


@motif("shield", "圆盾", az=20, el=10)
def _m_shield():
    # 圆盾：正圆厚木盾面＋深色包边＋超大中央盔突＋四枚包边铆钉（盔突放大一倍才读得出是盾）
    cyl(0.56, 0.22, (0, 0.02, 0), rot=(math.radians(90), 0, 0), pid=3)
    tor(0.575, 0.085, (0, 0.0, 0), rot=(math.radians(90), 0, 0), pid=7)
    blob(0.28, (0, -0.16, 0), 1, 1.0, 0.55, 1.0)
    for k in range(4):
        ang = math.radians(45 + k * 90)
        sph(0.070, (math.cos(ang) * 0.50, -0.12, math.sin(ang) * 0.50), pid=8)


@motif("bow", "弓箭")
def _m_bow():
    # 弓箭：粗弓臂（C 形）＋粗弦＋一支搭在弦上的大箭（弓臂与箭都比旧版粗一倍）
    pts = []
    for i in range(13):
        ang = math.radians(-84 + i * 14)
        pts.append((0.22 - math.cos(ang) * 0.62, 0, 0.64 + math.sin(ang) * 0.62))
    tube(pts, 0.135, pid=3, chaikin=2)
    cyl(0.040, 1.20, (0.165, 0, 0.64), pid=6)
    x0, z0, x1, z1, yA = -0.54, 0.16, 0.54, 1.06, 0.16
    dx, dz = x1 - x0, z1 - z0
    L = (dx * dx + dz * dz) ** 0.5
    ux, uz = dx / L, dz / L
    ang = math.atan2(dz, dx)

    def at(t):
        return (x0 + ux * t, yA, z0 + uz * t)

    p0, p1 = at(0.10), at(0.80)
    rod(p0, p1, 0.062, pid=3, round_ends=False)
    blade(0.16, 0.40, at(1.02), rot=(0, math.pi / 2 - ang, 0), flat=0.45, pid=2)
    b = at(0.04)
    for s in (1, -1):
        blob(0.11, (b[0] - uz * 0.10 * s, yA, b[2] + ux * 0.10 * s), 4,
             0.5, 0.45, 1.5, rot=(0, 0, ang))


@motif("helmet", "头盔")
def _m_helmet():
    # 头盔：胖圆盔壳＋宽檐＋护鼻＋一撮大盔缨（盔缨是漫画感的重点）
    blob(0.50, (0, 0, 0.46), 2, 1.0, 0.96, 0.85)
    cyl(0.55, 0.10, (0, 0, 0.24), rot=(0, 0, 0), pid=2)
    box((0.11, 0.12, 0.28), (0, -0.46, 0.38), bev=0.03, pid=1, smooth=True)
    for yy, zz, ss in ((-0.16, 1.00, 1.0), (0.0, 1.08, 1.15), (0.16, 1.00, 1.0)):
        blob(0.115, (0, yy, zz), 4, 0.55, 0.55, 1.45 * ss)                        # 盔缨（一排三根）


@motif("mail_shirt", "锁子甲")
def _m_mail_shirt():
    # 锁子甲：胖甲衣＋两只垂袖＋深色领口与腰线＋几粒金属环点（灰铁色＝与米白布衣分开）
    box((0.60, 0.42, 0.60), (0, 0, 0.56), bev=0.16, pid=1, smooth=True)
    rod((0.32, 0, 0.74), (0.60, 0.02, 0.36), 0.135, pid=1)
    rod((-0.32, 0, 0.74), (-0.60, 0.02, 0.36), 0.135, pid=1)
    tor(0.21, 0.075, (0, 0, 0.90), pid=7)
    box((0.62, 0.44, 0.13), (0, 0, 0.28), bev=0.05, pid=7, smooth=True)
    for i in range(2):
        for j in range(2):
            sph(0.055, (-0.14 + i * 0.28, -0.20, 0.50 + j * 0.20), pid=0)


# ── 小游戏 3/6：木料六枚（同族靠剪影分开：圆/方/扁/粗/碎/细）──────────────────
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
    # 木梁：一根胖方梁斜放，顶端端面盖米白切口（一根粗条＋一道亮切口＝大料）
    a = math.radians(-24)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))

    def P(u, v=0.0):
        return (A[0] * u + B[0] * v, 0.0, A[2] * u + B[2] * v)

    box((0.52, 0.42, 1.30), P(0.0), rot=(0, a, 0), bev=0.06, pid=3, smooth=True)
    box((0.42, 0.06, 0.30), P(0.66), rot=(0, a, 0), bev=0.03, pid=6)


@motif("shingle", "木瓦")
def _m_shingle():
    # 木瓦：五片胖梯形薄瓦以下缘为轴扇形错开（扇面在木料六枚里剪影独一）
    for i in range(5):
        t = math.radians(-30 + i * 15)
        A = (math.sin(t), 0.0, math.cos(t))
        loc = (-0.26 + A[0] * 0.34, (i - 2) * 0.062, 0.04 + A[2] * 0.34)
        frustum(0.16, 0.075, 0.38, 0.075, 0.70, loc, rot=(0, t, 0), pid=3)


@motif("pole", "木杆")
def _m_pole():
    # 木杆：三根胖圆杆并排斜放、端头参差（三道圆头平行杆＝与单根木梁分开）
    a = math.radians(-28)
    A = (math.sin(a), 0.0, math.cos(a))
    B = (math.cos(a), 0.0, -math.sin(a))
    for off, dl in ((-0.25, -0.12), (0.0, 0.06), (0.25, -0.06)):
        loc = (A[0] * dl * 0.5 + B[0] * off, 0.0, 0.60 + A[2] * dl * 0.5 + B[2] * off)
        cap(0.105, 1.02 + dl, loc, rot=(0, a, 0), pid=3)


@motif("thatch", "茅草")
def _m_thatch():
    # 茅草：一捆扎腰的胖干草＋腰间粗草绳（上下草梢散开，梢头要粗）
    frustum(0.36, 0.32, 0.58, 0.44, 0.94, (0, 0, 0.52), pid=6)
    for i in range(6):
        x = -0.20 + i * 0.08
        cap(0.055, 0.30, (x * 1.5, (i % 2 - 0.5) * 0.07, 1.08),
            rot=(0, math.radians(-18 + i * 7), math.radians(-14 + i * 6)), pid=6)
    for i in range(3):
        cap(0.050, 0.20, (-0.13 + i * 0.13, (i % 2 - 0.5) * 0.06, 0.04),
            rot=(0, math.radians(-12 + i * 12), 0), pid=6)
    cyl(0.265, 0.22, (0, 0, 0.44), pid=3)                                        # 扎腰草绳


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
    # 铁锭：两根胖长梯形钢条叠放（低而宽的两道水平棱＝锭；最亮灰与石料拉开）
    frustum(1.04, 0.50, 0.90, 0.34, 0.30, (0, -0.06, 0.16),
            rot=(0, 0, math.radians(2)), pid=0, bev=0.03)
    frustum(0.84, 0.44, 0.72, 0.30, 0.28, (0.06, 0.18, 0.44),
            rot=(0, 0, math.radians(-6)), pid=0, bev=0.03)


@motif("nail", "铁钉")
def _m_nail():
    # 铁钉：一枚大钉斜放占满画面——大平头正压在杆的一端、杆粗、下收尖
    t = 20
    A = (math.sin(math.radians(t)), 0.0, math.cos(math.radians(t)))
    ln = 1.20
    cz = 0.52
    rod((0.0, 0, cz), (A[0] * ln, 0, cz + A[2] * ln), 0.105, pid=1, round_ends=False)
    cyl(0.275, 0.12, (0.0, 0, cz), rot=(0, math.radians(t), 0), pid=1)            # 大平头
    tor(0.265, 0.052, (0.0, 0, cz), rot=(0, math.radians(t), 0), pid=1)
    blade(0.145, 0.34, (A[0] * ln, 0, cz + A[2] * ln),
          rot=(0, math.radians(t), 0), flat=1.0, pid=1)                           # 钉尖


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
    # 铁矛头：一枚胖叶矛头＋短銎（叶要宽厚，整枚拉高就成细针）
    blade(0.54, 0.94, (0, 0, 0.96), flat=0.36, pid=2)
    blade(0.54, 0.52, (0, 0, 0.28), rot=(math.radians(180), 0, 0), flat=0.36, pid=2)
    cyl(0.17, 0.30, (0, 0, 0.12), pid=1)
    tor(0.185, 0.06, (0, 0, 0.28), rot=(math.radians(90), 0, 0), pid=2)


@motif("arrowhead", "铁箭头")
def _m_arrowhead():
    # 铁箭头：三枚胖箭头聚成一小堆、尖朝上（三片宽三角＝与铁钉的一枚大钉分开）
    for x, z, t, s in ((-0.30, 0.10, math.radians(-14), 0.92),
                       (0.30, 0.08, math.radians(13), 0.92),
                       (0.0, 0.46, math.radians(0), 1.12)):
        blade(0.26 * s, 0.60 * s, (x, 0, z), rot=(0, t, 0), flat=0.46, pid=1)


@motif("rope", "绳索")
def _m_rope():
    # 绳索：盘两圈的胖绳卷＋垂一个绳头（绳圈＝与线轴的实心筒分开）
    tor(0.44, 0.140, (0, -0.07, 0.64), rot=(math.radians(90), 0, 0), pid=6)
    tor(0.44, 0.140, (0.02, 0.09, 0.62), rot=(math.radians(90), 0, 0), pid=6)
    tube([(0.44, -0.06, 0.34), (0.56, -0.04, 0.12), (0.44, -0.02, -0.04),
          (0.24, 0.0, 0.02)], 0.125, pid=6, chaikin=2)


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
    # 布：一匹折成三折的胖布＋翻出来的一角布头（三层折痕＝与布衣的衣服剪影分开）
    box((0.94, 0.62, 0.26), (0.00, 0.00, 0.14), bev=0.11, pid=6, smooth=True)
    box((0.90, 0.60, 0.26), (0.03, 0.00, 0.40), bev=0.11, pid=6, smooth=True)
    box((0.86, 0.58, 0.26), (-0.02, 0.00, 0.66), bev=0.11, pid=6, smooth=True)
    box((0.42, 0.22, 0.34), (-0.34, -0.24, 0.80), rot=(math.radians(24), 0, math.radians(-16)),
        bev=0.08, pid=6, smooth=True)


@motif("scale_armor", "甲片")
def _m_scale_armor():
    # 甲片：四片胖甲片上排压住下排、下缘露一道扇贝边（片少了才在 20px 站得住）
    for row in range(2):
        for col in range(2):
            x = -0.24 + col * 0.48 + (0.24 if row % 2 else 0.0)
            z = 0.34 + row * 0.38
            frustum(0.40, 0.10, 0.60, 0.10, 0.52, (x, row * 0.14 - 0.07, z), pid=1, bev=0.04)


# ── 小游戏 5/6：文书、组织与杂项 ───────────────────────────────────────────
@motif("ledger", "账本", az=20, el=12, key_e=6.0)
def _m_ledger():
    # 账本：胖账本（米白书页＋红封皮）＋金书签带（页面厚出来一块，一眼是账）
    box((0.66, 0.20, 0.86), (0.06, 0, 0.60), bev=0.06, pid=6, smooth=True)
    box((0.72, 0.24, 0.20), (-0.02, 0, 0.14), bev=0.05, pid=4, smooth=True)
    box((0.10, 0.26, 0.90), (-0.34, 0, 0.60), bev=0.04, pid=4, smooth=True)
    box((0.10, 0.26, 0.90), (0.40, 0, 0.60), bev=0.04, pid=4, smooth=True)
    box((0.13, 0.10, 0.52), (0.18, -0.14, 0.38), bev=0.02, pid=8)


@motif("books", "两本书", az=20, el=12, key_e=6.0)
def _m_books():
    # 两本书：三本胖书叠成歪歪扭扭的一摞（每本一个颜色，厚度夸张）
    box((0.86, 0.56, 0.22), (0.00, 0, 0.12), rot=(0, 0, math.radians(3)), bev=0.07,
        pid=4, smooth=True)
    box((0.78, 0.52, 0.24), (0.04, 0, 0.36), rot=(0, 0, math.radians(-5)), bev=0.07,
        pid=9, smooth=True)
    box((0.72, 0.48, 0.22), (-0.02, 0, 0.60), rot=(0, 0, math.radians(7)), bev=0.07,
        pid=8, smooth=True)


@motif("seal", "印章", az=18, el=12, key_e=6.5)
def _m_seal():
    # 印章：大红包章盘＋胖木柄＋金顶球（章盘占总宽近一半，柄短而粗）
    from mathutils import Euler, Vector
    tilt = math.radians(22)
    ax = Euler((tilt, 0, 0), 'XYZ').to_matrix() @ Vector((0, 0, 1))
    cyl(0.56, 0.20, (0, 0, 0.10), rot=(tilt, 0, 0), pid=4)
    off = ax * 0.32
    cyl(0.16, 0.40, (off.x, off.y, 0.10 + off.z), rot=(tilt, 0, 0), pid=3)
    off2 = ax * 0.60
    sph(0.205, (off2.x, off2.y, 0.10 + off2.z), pid=8)


@motif("magnifier", "放大镜")
def _m_magnifier():
    # 放大镜：粗环＋淡蓝镜片＋胖柄（环要粗、镜片要亮，柄短粗）
    tor(0.44, 0.10, (0, 0, 0.74), rot=(math.radians(90), 0, 0), pid=3)
    cyl(0.42, 0.055, (0, 0, 0.74), rot=(math.radians(90), 0, 0), pid=9)
    rod((0.20, 0, 0.48), (0.54, 0, 0.06), 0.105, pid=3)
    blob(0.13, (-0.16, -0.04, 0.92), 6, 1.0, 0.35, 0.8)                          # 镜面高光


@motif("tech_tree", "科技树")
def _m_tech_tree():
    # 科技树：粗树干＋三团大叶（树冠占画幅一半，枝干短粗）
    rod((0, 0, -0.02), (0.05, 0, 0.78), 0.135, pid=3)
    rod((0.03, 0, 0.50), (0.40, 0, 0.78), 0.085, pid=3)
    rod((0.03, 0, 0.60), (-0.34, 0, 0.86), 0.085, pid=3)
    blob(0.34, (0.06, 0, 1.02), 5, 1.15, 1.0, 0.95)
    blob(0.26, (0.58, 0, 1.02), 5, 1.0, 0.95, 0.9)
    blob(0.24, (-0.46, 0, 1.16), 5, 1.0, 0.95, 0.9)


@motif("window", "窗扇")
def _m_window():
    # 窗扇：胖木框方窗＋粗格棂＋背后一片亮窗纸（亮格窗＝与木门分开）
    yaw = math.radians(-18)
    c, s = math.cos(yaw), math.sin(yaw)

    def R(x, z, y=0.0):
        return (x * c - y * s, x * s + y * c, z)

    box((0.76, 0.07, 0.76), R(0, 0, 0.075), rot=(0, 0, yaw), pid=6)                # 窗纸
    for sx, sz, w, h in ((0, 0.50, 1.04, 0.18), (0, -0.50, 1.04, 0.18),
                         (-0.43, 0, 0.18, 1.00), (0.43, 0, 0.18, 1.00)):
        box((w, 0.20, h), R(sx, sz), rot=(0, 0, yaw), bev=0.03, pid=3, smooth=True)
    box((0.13, 0.16, 0.80), R(0, 0, -0.02), rot=(0, 0, yaw), bev=0.02, pid=3, smooth=True)
    box((0.80, 0.16, 0.13), R(0, 0, -0.02), rot=(0, 0, yaw), bev=0.02, pid=3, smooth=True)


@motif("envelope", "信封")
def _m_envelope():
    # 信封：胖信封＋大翻盖三角＋红色火漆点（翻盖要占一半高）
    box((1.00, 0.18, 0.68), (0, 0, 0.40), bev=0.06, pid=6, smooth=True)
    tube([(-0.40, -0.10, 0.66), (0.0, -0.10, 0.30), (0.40, -0.10, 0.66)],
         0.048, pid=7, chaikin=0)                                                 # V 折线
    cyl(0.13, 0.09, (0, -0.12, 0.34), rot=(math.radians(90), 0, 0), pid=4)        # 火漆


@motif("drum", "战鼓")
def _m_drum():
    # 战鼓：胖鼓身＋米白鼓面＋侧面交叉粗绳＋两支鼓槌（鼓身滚圆，绳要粗）
    _lathe([(0.0, 0.10), (0.40, 0.10), (0.52, 0.24), (0.52, 0.52),
            (0.40, 0.66), (0.0, 0.66)], pid=4)
    cyl(0.44, 0.09, (0, 0, 0.70), pid=6)
    cyl(0.44, 0.09, (0, 0, 0.07), pid=6)
    for i in range(4):
        a0 = math.radians(i * 90 + 30)
        a1 = math.radians(i * 90 + 150)
        tube([(math.cos(a0) * 0.525, math.sin(a0) * 0.525, 0.64),
              (math.cos((a0 + a1) / 2) * 0.545, math.sin((a0 + a1) / 2) * 0.545, 0.38),
              (math.cos(a1) * 0.525, math.sin(a1) * 0.525, 0.12)], 0.045, pid=3, chaikin=1)
    rod((0.16, 0.10, 0.66), (0.54, 0.26, 0.96), 0.055, pid=3)
    rod((-0.14, -0.12, 0.66), (-0.48, -0.30, 0.94), 0.055, pid=3)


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
@motif("hammer", "锻造锤")
def _m_hammer():
    # 锻造锤：超大锤头（占画幅一半宽）＋粗短柄＋金箍（锤头滚圆、柄短到像玩具）
    box((0.92, 0.40, 0.44), (-0.06, 0, 0.84), rot=(0, math.radians(-6), 0), bev=0.13,
        pid=1, smooth=True)
    rod((0.10, 0, 0.74), (0.20, 0, 0.06), 0.105, pid=3)
    tor(0.115, 0.045, (0.13, 0, 0.62), rot=(0, math.radians(-6), 0), pid=8)


@motif("pick", "十字镐")
def _m_pick():
    # 十字镐：粗木柄＋一把大弯镐头（镐头两端下垂、两头粗）
    rod((-0.10, 0, 0.02), (0.06, 0, 0.98), 0.100, pid=3)
    tube([(-0.62, 0, 0.66), (-0.34, 0, 0.92), (0.02, 0, 1.00),
          (0.38, 0, 0.92), (0.64, 0, 0.64)], 0.105, pid=2, chaikin=2)
    sph(0.10, (-0.62, 0, 0.66), pid=2)
    sph(0.10, (0.64, 0, 0.64), pid=2)


@motif("shovel", "铁锹")
def _m_shovel():
    # 铁锹：胖方铲头＋粗木柄＋大 D 形握把（铲头加宽、握把加粗才不显得是一根线）
    box((0.56, 0.11, 0.60), (0, 0, 0.22), bev=0.10, pid=2, smooth=True)           # 铲头
    box((0.34, 0.12, 0.16), (0, 0, 0.54), bev=0.05, pid=2, smooth=True)           # 铲肩
    rod((0, 0, 0.56), (0, 0, 1.06), 0.085, pid=3)                                 # 柄
    tor(0.185, 0.075, (0, 0, 1.16), rot=(math.radians(90), 0, 0), pid=3)          # D 握把


@motif("handcart", "手推车")
def _m_handcart():
    # 手推车：大木斗＋两只大轮＋推把＋斗里一袋货（"车"全靠两只大轮认）
    frustum(0.66, 0.54, 1.00, 0.72, 0.50, (0.12, 0, 0.66), pid=3, bev=0.05)
    for y in (-0.38, 0.38):
        cyl(0.34, 0.15, (-0.14, y, 0.34), rot=(math.radians(90), 0, 0), pid=7)
        cyl(0.12, 0.18, (-0.14, y, 0.34), rot=(math.radians(90), 0, 0), pid=8)
    box((0.12, 0.92, 0.12), (-0.14, 0, 0.34), pid=7)
    rod((0.40, 0, 0.58), (0.86, 0, 0.62), 0.062, pid=3)
    blob(0.22, (0.08, 0, 0.94), 6, 1.3, 0.9, 0.72)                                # 斗里的麻袋


@motif("stone_block", "石料")
def _m_stone_block():
    # 石料：两块胖方石堆着（大块在上、小块在下垫歪，棱角圆掉）
    box((0.92, 0.62, 0.50), (-0.02, 0, 0.28), rot=(0, 0, math.radians(4)), bev=0.10,
        pid=1, smooth=True)
    box((0.54, 0.48, 0.40), (0.24, 0.06, 0.70), rot=(0, 0, math.radians(-14)), bev=0.09,
        pid=1, smooth=True)


@motif("wheat", "麦穗")
def _m_wheat():
    # 麦穗：胖麦穗占满画幅（四对大麦粒＋粗秆＋两片大叶）
    rod((0, 0, 0.02), (0.02, 0, 0.62), 0.105, pid=5)
    for i in range(4):
        z = 0.72 + i * 0.22
        s = 1 - i * 0.09
        blob(0.155 * s, (0.17 * s, 0, z), 8, 0.85, 0.9, 1.5,
             rot=(0, math.radians(-38), 0))
        blob(0.155 * s, (-0.17 * s, 0, z + 0.10), 8, 0.85, 0.9, 1.5,
             rot=(0, math.radians(38), 0))
    blob(0.13, (0, 0, 1.62), 8, 0.9, 0.9, 1.5, rot=(0, math.radians(90), 0))
    blob(0.30, (0.40, 0, 0.30), 5, 0.75, 0.12, 0.42, rot=(0, 0, math.radians(46)))
    blob(0.30, (-0.40, 0, 0.40), 5, 0.75, 0.12, 0.42, rot=(0, 0, math.radians(-46)))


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
    # 矿石：胖岩基＋三根粗水晶柱（水晶要粗短，细长就成刺）
    blob(0.40, (0, 0, 0.18), 1, 1.35, 0.95, 0.55)
    crystal(0.20, 0.30, 0.52, (-0.06, 0.02, 0.40), rot=(math.radians(-4), math.radians(6), 0), pid=9)
    crystal(0.16, 0.22, 0.42, (0.30, -0.06, 0.32), rot=(math.radians(22), math.radians(10), math.radians(-16)), pid=9)
    crystal(0.13, 0.16, 0.34, (-0.34, -0.08, 0.28), rot=(math.radians(-12), math.radians(-12), math.radians(24)), pid=5)


@motif("hourglass", "沙漏")
def _m_hourglass():
    # 沙漏：上下木盖＋胖玻璃腰（腰线收得急）＋金砂堆
    cyl(0.40, 0.13, (0, 0, 0.09), pid=3)
    cyl(0.40, 0.13, (0, 0, 0.99), pid=3)
    frustum(0.56, 0.56, 0.14, 0.14, 0.36, (0, 0, 0.34), pid=6)
    frustum(0.14, 0.14, 0.56, 0.56, 0.36, (0, 0, 0.74), pid=6)
    blob(0.22, (0, 0, 0.26), 8, 1.0, 1.0, 0.7)
    blob(0.12, (0, 0, 0.55), 8, 0.7, 0.7, 1.4)


@motif("stickman", "火柴人")
def _m_stickman():
    # 火柴人：Q 版两头身小人——大圆头＋短粗四肢（米白，深色底上立得住）
    blob(0.32, (0, 0, 1.02), 6, 1.0, 1.0, 1.0)
    rod((0, 0, 0.44), (0, 0, 0.80), 0.115, pid=6)
    rod((-0.06, 0, 0.74), (-0.40, 0, 0.46), 0.095, pid=6)
    rod((0.06, 0, 0.74), (0.40, 0, 0.46), 0.095, pid=6)
    rod((-0.02, 0, 0.44), (-0.22, 0, 0.06), 0.105, pid=6)
    rod((0.02, 0, 0.44), (0.22, 0, 0.06), 0.105, pid=6)
