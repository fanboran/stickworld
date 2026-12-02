# -*- coding: utf-8 -*-
"""block.py —— 块生成器：带首层逐开间开口的参数化长方体，`build_block(spec, m, t)`。

由 `shells.py` 的 `assemble_shell` 主体抽出（`docs/技术/架构/建筑管线/块组合装配器.md`
§2.1「块」、§三、§六「代码落点」）。单块壳体卡 = 只有一个块的组合；组合器后续在本函数
之上接「多块摆放」（逐块出几何、按摆放表平移，见 `composed.py`），所以这里只认「块」——卡名规则、
宽度档表、烘焙矩阵都不进来，留在 `shells.py`。

本文件不 import `shells`（`shells` 要 import 本文件，反向再 import 就成环）：材质行 `m`
（`SHELL_MATERIALS` 的一行）与宽度档行 `t`（`SHELL_TIERS` 的一行）由调用方传入。
层高、进深、起坡、层数上限、窗形、墙与屋顶做法全从 `m` 取——材质表仍是唯一真相源，
这里不另存第二份。

本文件是落笔次序的编排（地面层 → 木骨 / 隅石 / 勒脚 → 上层 → 屋顶 → 烟囱）。块体收边件（勒脚 /
腰线 / 隅石 / 窗顶横楣 / 挑台托架）在 `block_trim.py`；首层逐开间开口的排洞与开口件几何在
`block_openings.py`；三种屋顶（檐口朝街 / 山墙朝街 / 单坡）与顺坡收口的墙在 `block_roofs/`。

块 spec 的字段
    name         str   对象名（`Builder` 名 = Blender 对象名 / 网格名）
    material     str   thatch / wood / stone / brick；只用来判别门框料、铁件、烟囱砖与
                       「给不给烟囱」，数值一律走 `m`。带 `materials` 时它是**底料**，
                       地面层 / 勒脚 / 墙厚按它取数
    materials    list  **可选**：逐层材质名（自下而上，长度 = `storeys`），一层一种料。
                       不写就是现状（整块一种材质）；全层同料归一成 `material`、不走这条路。
                       逐层 / 整块取法全在 `layer_materials.py`（层高按同料连续段、墙 / 木骨 /
                       窗形按本层、屋顶与山墙按顶层、腰线按下层、外挑取最大、隅石砌到连续
                       重料段顶）。不带 `materials` 时本文件传给 `_upper_storey` /
                       `window_row` / `T.belt` / 屋顶件的仍是同一个 `m`、同样的值、同样的
                       调用次序——材质槽序与面序靠首次出现序，既有卡逐字节不变
    plaster      str   **可选**：上层灰泥的色名（`plaster_colors.PLASTER_NAMES` 七色之一）。只换
                       「抹灰填充的露明木骨」那面灰泥墙的材质名——上层的墙与山墙三角、混材块的木层；
                       木骨 / 斜撑 / 横带仍是 timber，几何一笔不动。不写 = 缺省色 cream = 现行
                       `plaster`，传给 `_upper_storey` / `window_row` / 屋顶件的仍是同一个 `m`、
                       同一份逐层行（`plaster_colors.upper_row` 原样返回）。上层不是灰泥填充的
                       材质族（石 / 砖 / 茅草的 `plaster_old`）不受它影响
    peeled      bool  **可选**：上层灰泥剥落——灰泥墙换剥落灰泥材质（`plaster_colors.material_for`：
                       该色 + 砖底的 `stucco` key，3 米见方 2~3 处缺口露砖），几何不动。同 `plaster`，只管
                       灰泥面；缺省不写 = 整幅灰泥
    width_cells  int   块宽（格）；像素宽 W = width_cells × CELL
    bays         int   开间数
    storeys      int   层数（1 ~ 各层材质 `storeys` 段数的最大值）
    ground       list  首层逐开间开口，长度 = `bays`；元素 door / win / forge / gate /
                       stall / blank，各自的几何见 `block_openings.py` 头注。摆法合规性
                       （种类、大门座数与开间宽）由 `ground_rules` 一处判，组合器读同一份
    upper        str   `per_bay`（每开间一窗）/ `alternate`（隔间开窗，石砌）
    roof         str   屋顶词表 `recipes.ROOF_NAMES`，缺省 eave：
                       eave  檐口朝街——双坡、屋脊沿街，临街看到整面前坡，山墙在两侧
                             （单块壳体卡全是这种，几何走 `buildings.roof_gable`）；
                       gable 山墙朝街——屋脊垂直于街，临街看到山墙三角 + 阁楼小窗；
                       stepped 阶梯山墙——同 gable 的屋脊朝向，但前山墙砌成一列自下而上收窄的
                             砖阶、每级压白石（`block_roofs.stepped`；红砖 + 白隅石的做法）；
                       shed  单坡——高压边贴主导块一侧、低侧朝外（附属块用；只支持单层、非敞口）
    roof_mat     str   **可选**：屋面料的覆盖（材质 key，如 `patina` 铜绿 / `slate_scale` 鱼鳞瓦）。
                       只换屋面材质，起坡 / 厚度 / 压顶 / 封檐板仍取顶层材质行（`layer_materials.roof_row`）；
                       不写＝现状（材质行的 `roof`），材质槽与面序逐一不变
    roof_shape   str   **可选**：屋顶形制。`round` = 圆润厚重茅草（胖拱截面 + 垂坠草须，
                       `block_roofs.round_eave`，PB-12g）——只许用在檐口朝街的茅草顶；
                       不写＝现行三角截面，既有卡逐像素不变
    win_group    int   **可选**（1~3）：一开间并排几扇窗（单窗 / 双连窗 / 三连窗）——
                       首层只在 `win` 开间成组（门 / 大门开间不受影响），上层逐开间成组。
                       不写＝1（现行逐开间一扇）。见 `block_openings.window_row`
    step_count   int   **可选**（3~6）：阶梯山墙的阶数（只听 roof="stepped"）
    step_top     float **可选**（0.20~0.52）：阶梯山墙顶阶半宽 / 整幅半宽
    step_lift    float **可选**（0.35~0.95）：阶梯顶抬过屋脊的比例（砖阶后的瓦带宽度）
    step_taper   float **可选**（-0.45~0.65）：阶高渐变（>0 下高上矮、<0 下矮上高、0 均分）
    quoin_rhythm str   **可选**：阶梯山墙白隅石节奏 `every` 每阶 / `alternate` 隔阶 /
                       `corner` 只在最下一阶的外角（见 `block_roofs.stepped`）
    cap_t        float **可选**（4~13）：阶梯山墙压顶白石厚（px）
    role         str   main / wing / annex / porch / tower…；role 只进组合器的合法性校验，
                       不影响单块几何，这里原样接受

    以下三项是**摆放事实**，单块壳体卡不带，组合施工（`composed.build_composition`）按摆放表填：

    closed       tuple  贴建侧，"left" / "right" 的组合：那一侧与邻块共用墙——屋面的山墙端不出檐
                       （`block_roofs.eave_joined`），勒脚 / 腰线 / 隅石在那一侧不外扩
    shed_side    str   单坡块的低侧朝向："left" / "right"
    shed_cap     float 单坡块高压边（屋面中面）的上限——邻块的墙顶；缺省不限

四种整面开口 → 逐开间列表（`shells.assemble_shell` 按此拼好传进来，几何逐一对应）
    door_win    ["door"] + ["win"] * (bays - 1)               门固定 0 号开间，其余各一窗
    door_forge  ["door"] + ["win"] * (bays - 2) + ["forge"]    炉口占最后一开间，该间不布窗
    gate        ["blank"] + ["gate"] + ["blank"]               大门居中（组合配方也可偏置）
    open_stall  ["stall"] * bays                                整面敞口（混排由组合配方用）

开间宽为什么用浮点
    开间宽（像素）= W / bays，不取整。w20 档是 3 开间除不尽（640 / 3），一取整开间中心与
    窗宽就挪——窗宽按开间宽的比例收窄（`win_rect(bay_w=…)`），整面窗都跟着变。

绘制顺序为什么不能动
    `Builder` 的材质槽按材质**首次出现**的先后排（`_slot`），网格面也按调用先后进 bmesh。
    挪动任何一次绘制的先后，轻则材质槽换序、面序变，重则共面重叠面的遮挡关系变——卡就
    不逐像素一致了。所以下面每一段都照抽出前 `assemble_shell` 的次序落笔；首层开口件
    分「立墙前 / 立墙后」两段，洞口表固定「门 → 大门 → 炉口 → 敞口开间 → 窗」（详见
    `block_openings.py` 头注）。贴建块与单坡块另走的分支（`block_roofs`）只在带了
    `closed` / 屋顶是 shed 时才进，敞开的檐口朝街块一笔未动——
    `tools/dev/block_fingerprint.py` 的前后两份指纹逐行相同即证。敞口开间走的是立墙
    这一步的「整开间洞」：整面全敞口时前墙整片落空，后墙 / 侧墙 / 前柱 / 柜台 / 檐枋的
    落笔次序与拆成逐开间件之前相同，指纹同样逐行相同。
"""

import buildings as B
import course_fit as CF
import plaster_colors as PC
import block_roofs as R
import block_trim as T
import layer_materials as LM
from block_openings import (check_ground, ground_layout, ground_post, ground_pre,
                            stall_runs, window_row)
from block_roofs.kit import CAM_TILT_TAN
from recipes import ROOF_NAMES, ROOF_SHAPES

CELL = B.CELL

#: 石砌贴图按块宽分档（米；与 materials.MASONRY_WIDTH_CLASSES / hand_stone.py 同表）。
#: 块端用最近档的贴图，UV 正好铺满块宽——两端都是石缝，块内没有周期性的通高竖缝。
_MASONRY_WIDTH_CLASSES = (3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 21)


def _fit_masonry(b, W):
    """石砌材质按块宽换档 + U 铺满块宽（创始人 2026-12-01：截断落在石缝上）。

    ① 槽名换成 `limestone_w<档>` / `bluestone_w<档>`（档 = 距块宽最近的 WIDTH_CLASSES，块宽 2.5~21 m
    都有一档）——每档贴图由 `hand_stone.py` 按该宽度排石，左右边界就是石缝；
    ② 前/后墙 U 重写成 0→1（盒式投影下法线朝 Y 的面 U = 世界 X），一张贴图正好铺满块宽。
    V 不在这里动：乱石主墙的 V 由 `_fit_courses` 先按 49 cm 整数层拟合（墙顶 / 墙底 / 腰线底沿
    落在层缝上），且 `_fit_courses` 必须排在本函数之前（本函数会把 limestone 槽改名）；侧墙
    （法线朝 X）的 U 不重写——端墙在街景里被邻块/边缘遮住，V 拟合已按层带覆盖正 / 侧墙。
    """
    if W <= 0.0 or not b.mat_names:
        return
    w_m = W / float(CELL) * 0.42
    cls = min(_MASONRY_WIDTH_CLASSES, key=lambda c: abs(c - w_m))
    ren = {}
    for i, name in enumerate(b.mat_names):
        base = "limestone" if name in ("limestone", "limestone_trim") else (
            "bluestone" if name == "bluestone" else None)
        if base:
            b.mat_names[i] = "%s_w%d" % (base, cls)
            ren[i] = True
    if not ren:
        return
    k = cls / 0.42                      # UV 单位/块宽（1 UV = 0.42 m）
    b.bm.normal_update()
    for f in b.bm.faces:
        if f.material_index not in ren:
            continue
        nrm = f.normal
        if max(range(3), key=lambda i: abs(nrm[i])) != 1:
            continue
        for lp in f.loops:
            u_old = lp[b.uv].uv
            lp[b.uv].uv = (((lp.vert.co.x / W) + 0.5) * k, u_old.y)


def _visible_top(roof, roof_row, eave, over):
    """顶层墙面在街景里**露到哪一条线为止**（砌体 V 拟合的带顶）。

    腰线 / 檐口压条盖住的部分不进可见带：压条底沿就是墙面的视觉截断线。
    檐口朝街的屋顶还会被出檐遮掉 `(出檐 − 压条外扩) × tan26°` 一条——压条挂在遮挡线
    之下（同 `block_trim.cornice`），所以带顶取「压条底沿」而不是墙顶。
    """
    cornice = roof_row.get("cornice")
    if not cornice or roof not in ("eave", "gable", "stepped"):
        return float(eave)
    h = float(roof_row.get("cornice_h", 10.0))
    if roof == "eave":
        out = float(roof_row.get("belt_out", 5.0))
        z_top = float(eave) - (max(0.0, float(over) - out) * CAM_TILT_TAN + 10.0)
    else:
        z_top = float(eave)
    return z_top - h


def _course_bands(m, layers, floors, zs, eave, over, roof, roof_row, roof_extra):
    """按层 / 阶梯级切出砌体 V 拟合的可见墙带（`course_fit.fit_face` 的输入）。

    一层一条：底 = 该层地面，顶 = 下一层地面 − 腰线厚（腰线盖住的那条带不可见）；
    顶层顶 = 檐口压条底沿（没有压条就是墙顶）。阶梯山墙每一级单独一条（级顶压白石，
    级间相位重置被压顶盖住）。只收 `course_fit.COURSE_M` 里的材质（砖 / 乱石主墙），
    其余材质不进表。

    烟囱**不进表**：它和山墙三角同料、z 范围又跨整栋，按材质分不开——给烟囱单开一条
    会让山墙面误选到它（斜率不同，层线在檐口断开）。烟囱柱身跟着墙带斜率外推，
    柱顶被白石压顶盖住，不单独立带。
    """
    out = {}

    def add(mat, z0, z1):
        if mat in CF.COURSE_M and float(z1) - float(z0) > 1.0:
            out.setdefault(mat, []).append((float(z0), float(z1)))

    rows = [layers["layer_rows"][i] if layers is not None else m for i in range(floors)]
    for i in range(floors):
        if i < floors - 1:
            belt = layers["belt_row"](i + 1) if layers is not None else m
            bh = float(belt.get("belt_h", 14.0)) if belt.get("belt") else 0.0
            z1 = zs[i + 1] - bh
        else:
            z1 = _visible_top(roof, roof_row, eave, over)
        add(rows[i]["walls"], zs[i], z1)
    # 阶梯山墙：每一级砖阶自下而上单独拟合（级顶白石压顶盖住相位重置）
    for (z0, z1) in roof_extra.get("step_bands", ()):
        add(roof_row.get("walls_upper") or roof_row["walls"], z0, z1)
    return out


def _fit_courses(b, bands_by_mat):
    """砌体墙面的 V 向整数层拟合（`course_fit`；只改 V，不改 U / 几何）。

    目标材质由 `bands_by_mat` 点名（砖 / 乱石主墙），面按面心 z 选带；带外按同一斜率
    外推（山墙三角、烟囱上段与墙带层线连续）。水平面（窗台顶、压顶顶）不动。
    """
    target = dict((mat, bd) for mat, bd in bands_by_mat.items()
                  if mat in CF.COURSE_M and bd)
    if not target:
        return 0
    b.bm.normal_update()
    n = 0
    for f in b.bm.faces:
        if f.material_index >= len(b.mat_names):
            continue
        mat = b.mat_names[f.material_index]
        if mat not in target:
            continue
        zs = [lp.vert.co.z for lp in f.loops]
        vs = CF.fit_face(mat, f.normal.z, zs, target, CF.ALIGN)
        if vs is None:
            continue
        for lp, v in zip(f.loops, vs):
            uv = lp[b.uv].uv
            lp[b.uv].uv = (uv.x, v)
        n += 1
    return n

#: 上层布窗方式
UPPER_MODES = ("per_bay", "alternate")

#: 块的两端
SIDES = ("left", "right")


def eave_height(blk, m):
    """块 dict（组合器实例化后的那一行）的墙顶高 = 勒脚高 + 逐层净高之和——与 `build_block` 里
    同一个式子。给组合施工在出几何之前先算邻块的墙顶（单坡高压边的上限 `shed_cap`）用。

    混材块（带 `materials`）的逐层净高走 `layer_materials.storey_heights` 的同一份取法。"""
    if blk.get("materials"):
        heights = LM.storey_heights(blk["materials"], m, blk.get("material"))
    else:
        heights = m["storeys"][:int(blk["storeys"])]
    return m["footing_h"] + sum(heights)


def _upper_storey(b, m, W, D, z, h, wins, y_face, y_center, depth, bays):
    """上层：整层墙体（真洞）+ 木骨（木/茅草族）；石/砖不做木骨。

    墙面材质取 `walls_upper`（没给就沿用 `walls`）：木族底层横木板、上层抹灰木骨。"""
    B.wall_panel(b, W, h, depth, m.get("walls_upper") or m["walls"], 0.0, y_center, z,
                 openings=B.win_holes(wins))
    if m["frame"]:
        B.timber_frame(b, W, h, m["frame"], (0.0, y_face), z, depth=7.0,
                       post=16.0, top_band=16.0, bays=bays, braces=True, side_braces=True,
                       openings=[(w["cx"], w["ow"]) for w in wins])
        T.bay_rails(b, W, bays, wins, y_face, post=16.0)
    for w in wins:
        B.put_window(b, w, w["cx"], y_face, frame_mat=m["win_frame"])


def _check(spec, m, bays, ground, bay_px, layers=None):
    """块的入参自检：不支持的取值直接报错，不静默降级成别的块。

    首层开口列表的规矩（长度 / 种类 / 大门座数与开间宽）在 `check_ground`，规则单一出处在
    `ground_rules`（组合器读同一份）。`layers` = 逐层混材的取数视图（`layer_materials.plan`），
    单料块为 None；层数上限按各层材质层高段数的最大值算（逐层取法超出取末段）。"""
    check_ground(ground, bays, bay_px)
    if spec.get("roof", "eave") not in ROOF_NAMES:
        raise ValueError("未知屋顶 %r（词表：%s）" % (spec.get("roof"), " / ".join(ROOF_NAMES)))
    if spec.get("roof_shape") is not None and spec.get("roof_shape") not in ROOF_SHAPES:
        raise ValueError("未知屋顶形制 %r（词表：%s）"
                         % (spec.get("roof_shape"), " / ".join(ROOF_SHAPES)))
    for side in spec.get("closed", ()):
        if side not in SIDES:
            raise ValueError("块的贴建侧只认 'left' / 'right'，收到 %r" % (side,))
    if spec.get("roof", "eave") == "shed":
        if int(spec["storeys"]) != 1:
            raise ValueError("单坡屋顶目前只支持单层块，收到 %d 层" % int(spec["storeys"]))
        if "stall" in ground:
            raise ValueError("单坡屋顶目前不支持敞口开间")
        if spec.get("shed_side") not in SIDES:
            raise ValueError("单坡块要指明低侧 shed_side（'left' / 'right'），收到 %r"
                             % (spec.get("shed_side"),))
    if spec.get("upper") not in UPPER_MODES:
        raise ValueError("未知上层布窗方式: %s" % spec.get("upper"))
    if spec.get("win_group", 1) not in (1, 2, 3):
        raise ValueError("win_group 只认 1 / 2 / 3（一开间并排几扇窗），收到 %r"
                         % (spec.get("win_group"),))
    if spec.get("roof", "eave") == "stepped":
        # 阶梯山墙的族内多样性轴：取值域与 `block_roofs.stepped` 的夹取口径一致，超出直接报
        # （配方写错不静默降级成缺省阶梯）
        if spec.get("step_count") is not None and \
                not (R.STEPS_MIN <= int(spec["step_count"]) <= R.STEPS_MAX):
            raise ValueError("step_count 只认 %d~%d，收到 %r"
                             % (R.STEPS_MIN, R.STEPS_MAX, spec["step_count"]))
        if spec.get("step_top") is not None and \
                not (R.TOP_FRAC_MIN <= float(spec["step_top"]) <= R.TOP_FRAC_MAX):
            raise ValueError("step_top 只认 %.2f~%.2f，收到 %r"
                             % (R.TOP_FRAC_MIN, R.TOP_FRAC_MAX, spec["step_top"]))
        if spec.get("step_lift") is not None and \
                not (R.LIFT_MIN <= float(spec["step_lift"]) <= R.LIFT_MAX):
            raise ValueError("step_lift 只认 %.2f~%.2f，收到 %r"
                             % (R.LIFT_MIN, R.LIFT_MAX, spec["step_lift"]))
        if spec.get("step_taper") is not None and \
                not (R.TAPER_MIN <= float(spec["step_taper"]) <= R.TAPER_MAX):
            raise ValueError("step_taper 只认 %.2f~%.2f，收到 %r"
                             % (R.TAPER_MIN, R.TAPER_MAX, spec["step_taper"]))
        if spec.get("quoin_rhythm") is not None and \
                spec["quoin_rhythm"] not in R.QUOIN_RHYTHMS:
            raise ValueError("quoin_rhythm 只认 %s，收到 %r"
                             % (" / ".join(R.QUOIN_RHYTHMS), spec["quoin_rhythm"]))
        if spec.get("cap_t") is not None and \
                not (R.CAP_H_MIN <= float(spec["cap_t"]) <= R.CAP_H_MAX):
            raise ValueError("cap_t 只认 %.0f~%.0f，收到 %r"
                             % (R.CAP_H_MIN, R.CAP_H_MAX, spec["cap_t"]))
    floors = int(spec["storeys"])
    seg = (max(len(row["storeys"]) for row in layers["layer_rows"])
           if layers is not None else len(m["storeys"]))
    if floors < 1 or floors > seg:
        raise ValueError("层数超出材质表给的层高段数（1~%d），收到 %d" % (seg, floors))


def build_block(spec, m, t, chimney=True):
    """块生成器：块 spec + 材质行 + 宽度档行 → (object, block_spec)。字段见模块头注。

    `chimney=False`：不自动给烟囱，有炉口的那座也不给——组合里的烟囱由配方的挂点表决定
    （`compose.compose(...)["parts"]`），块自己不知道自己是不是组合里的一块。

    返回的 `block_spec` 是**实做出来的块事实**（像素）——卡规格、部件挂点、组合器写
    cards.json 都读它，不各自再算一遍：
        W / D / depth / jetty / bays  像素宽 / 首层进深 / 顶层进深 / 外挑 / 开间数
        plinth_h / storey_h / eave_h    勒脚高 / 逐层净高 / 檐口高（矩形墙顶）
        overhang                        出檐
        floor_z / y_face                逐层地面高 / 逐层前墙外皮 y（竖向拼接裁段用）
        door_w                          门宽（宽度档给）
        openings / windows              首层非窗开口 `[(kind, x, w, z0, z1)]` / 首层窗 dict
        chimney_x / chimney_y / chimney_w  烟囱位置（无烟囱则 x、y 为 None）
        roof                            屋顶名（eave / gable / stepped / shed）
        roof_lift                       阶梯山墙的阶梯顶抬过屋脊的高度（px；其余屋顶不带这个键）
        shed_line                       单坡块的 (低侧屋面高, 高压边屋面高)（屋面中面，墙皮处）；
                                        其余屋顶为 None
        stall_counter_top               敞口段柜台台面的高（橱窗架在它上面）；无敞口开间为 None
    """
    material = spec["material"]
    bays = int(spec["bays"])
    ground = list(spec["ground"])
    W = int(spec["width_cells"]) * CELL
    floors = int(spec["storeys"])
    # 逐层混材（spec["materials"]，自下而上）：没写 / 全层同料时返回 None，走原来的单料路径
    # ——下面传进 `_upper_storey` / `window_row` / `T.belt` / 屋顶件的仍是同一个 `m`。
    layers = LM.plan(spec.get("materials"), floors, m, material, spec.get("roof_mat"))
    _check(spec, m, bays, ground, W / float(bays), layers)
    # 灰泥色（spec["plaster"]，可选）：色名不合规直接报错（规则与组合器同一份 `plaster_colors.violation`）。
    # 它只经 `PC.upper_row` 换掉取数行里的 `walls_upper`——缺省（不写 / cream）时 upper_row 原样
    # 返回传入的那个行对象，下面各件拿到的仍是同一个 m / 同一份逐层行。
    plaster = spec.get("plaster")
    why = PC.violation(plaster)
    if why:
        raise ValueError(why)
    peeled = spec.get("peeled")
    why = PC.peel_violation(peeled)
    if why:
        raise ValueError(why)
    roof = spec.get("roof", "eave")
    closed = tuple(spec.get("closed", ()))
    shed = roof == "shed"
    s = (1.0 if spec.get("shed_side") == "right" else -1.0) if shed else 0.0

    D = t["D"]
    wt = layers["wt"] if layers is not None else m["wt"]
    plinth_h = layers["footing_h"] if layers is not None else m["footing_h"]
    storeys = list(layers["storeys"] if layers is not None else m["storeys"][:floors])
    eave = plinth_h + sum(storeys)
    over = B.eave_over(W)
    door_w = t["door_w"]
    jt = layers["jetty"] if layers is not None else m["jetty"]

    # 逐层高度（zs[i] = 第 i 层地面；y_face/y_center/depth 为外挑后的外皮/体块中心/进深）
    # **外挑是常数**：地面层 flush，所有上层统一前挑 jetty（不是逐层递进）——
    # §八"标准层段重复"要求每个上层段的面完全相同；逐层递进会让每层投影高差
    # ~3px，标准层段就拼不齐。
    zs = [plinth_h]
    for h in storeys:
        zs.append(zs[-1] + h)
    yf0 = -D / 2.0
    y_face = [yf0] + [yf0 - jt] * (floors - 1)
    depth = [D] + [D + jt] * (floors - 1)
    y_center = [(y_face[i] + D / 2.0) / 2.0 for i in range(floors)]

    b = B.Builder(spec["name"])
    # 接地阴影踏板（烘卡前 `_strip_shadow_faces` 一律删掉，只影响装配期几何指纹）：进深盖住最深
    # 投影 = 有外挑时的 D + jt；单层块没有外挑，用 D——与 `buildings` 里同类块的用法同一口径，
    # 单层木楼的指纹不跟着 wood 族的外挑常数走
    B.contact_shadow(b, W, D + (jt if floors > 1 else 0.0), spread=30.0)
    g = ground_layout(m, W, bays, plinth_h, door_w, ground, storeys[0],
                      win_group=spec.get("win_group", 1))
    ground_pre(b, W, plinth_h, door_w, g["items"], yf0)

    # ---- 地面层
    line = None
    if shed:
        # 单坡块（单层）：先定屋面线，墙带 / 两侧墙 / 木骨 / 隅石都顺着它收（做法见 block_roofs.shed 头注）
        line = R.shed_line(m, W, eave, g["items"], g["wins"], s, spec.get("shed_cap"))
        R.shed_shell(b, m, W, D, plinth_h, wt, g["holes"], s, line)
        ground_post(b, m, material, door_w, g["items"], g["wins"], yf0)
    else:
        # 敞口开间在 front 洞表里是一整开间洞——那片前墙自然落空，墙只剩墙开间的墙垛；
        # 敞口段的前柱 / 檐枋 / 柜台另落（整面全敞口 = 一段，几何与拆前逐点相同）
        B.room_shell(b, W, D, plinth_h, storeys[0], wt, m["walls"],
                     front_openings=g["holes"])
        if g["runs"]:
            stall_runs(b, g["runs"], W, bays, storeys[0], plinth_h, yf0)
        ground_post(b, m, material, door_w, g["items"], g["wins"], yf0)

    # ---- 地面层木骨（木/茅草）；石/砖只做石活
    if m["frame"]:
        if shed:
            R.shed_frame(b, m, W, plinth_h, s, line, yf0, bays, g["frame"])
            T.bay_rails(b, W, bays, g["wins"], yf0, post=15.0)
        else:
            # 按非敞口段分调用：木骨的上下横带跨不过敞口开间（那一段本该没有墙）
            for seg in g["wall_segs"]:
                B.timber_frame(b, seg["w"], storeys[0], m["frame"], (seg["x"], yf0),
                               plinth_h, depth=7.0, post=15.0, top_band=18.0,
                               bays=seg["bays"], braces=True, side_braces=True,
                               openings=seg["frame"])
                T.bay_rails(b, seg["w"], seg["bays"], seg["wins"], yf0, post=15.0,
                            x=seg["x"])
    # 隅石：混材块只砌到从地面数起连续的重料段顶（石上木＝隅石止于石层顶），料取该重料层；
    # 单料块 `quoins_h` 为 None，砌到墙顶（与改前同一式）。
    quoins_mat = layers["quoins"] if layers is not None else m["quoins"]
    quoins_h = layers["quoins_h"] if layers is not None else None
    if quoins_mat:
        if shed or closed:
            zq = line["zb"] if shed else (plinth_h + quoins_h
                                          if quoins_h is not None else eave)
            hq = max(0.0, zq - plinth_h - 6.0)
            T.quoins(b, W, D, hq, quoins_mat, yf0, plinth_h + 4.0, wt, closed)
        else:
            zq = plinth_h + quoins_h if quoins_h is not None else eave
            B.quoins(b, W - 2.0 * wt, D, max(0.0, zq - plinth_h - 6.0),
                     quoins_mat, 0.0, yf0 + wt / 2.0, plinth_h + 4.0,
                     size=22.0, step=46.0, front=True, sides=True)
    if m["footing"]:
        T.footing(b, W, D, plinth_h, m["footing"], gaps=g["gaps"], closed=closed,
                  side=m.get("footing_side_out"))

    # ---- 上层（逐层外挑只给 wood；石/砖 flush）；布窗方式跟 spec["upper"]
    # 混材块逐层换行：墙 / 木骨 / 窗形与布窗疏密跟该层材质，腰线跟下一层（换材处压重料腰线）。
    alternate = spec["upper"] == "alternate"
    for i in range(1, floors):
        z = zs[i]
        h = storeys[i]
        row_i = layers["layer_rows"][i] if layers is not None else m
        row_i = PC.upper_row(row_i, plaster, peeled)   # 带色 / 剥落灰泥：换灰泥墙的材质名，其余取数不动
        alt_i = row_i["win_layout"] == "stone" if layers is not None else alternate
        wins = window_row(row_i, W, bays, z, ground=False, alternate=alt_i,
                          group=spec.get("win_group", 1))
        _upper_storey(b, row_i, W, D, z, h, wins, y_face[i], y_center[i],
                      depth[i], bays)
        T.belt(b, layers["belt_row"](i) if layers is not None else m,
               W, depth[i], z, y_center[i], closed)
        if jt > 0.0:
            nbr = 5
            for k in range(nbr):
                px = -W / 2.0 + 14.0 + (W - 28.0) * k / float(nbr - 1)
                T.jetty_corbel(b, px, yf0, y_face[i], z)

    # ---- 屋顶（按词表分派；eave 的敞开块沿用抽出的 roof_gable 做法）
    # 屋顶四项 / 山墙填材 / 山墙木骨取最顶层材质（混材块记在 `roof_row`；单料块就是 `m`）。
    # 屋顶行：混材块取顶层行（`plan` 已按 roof_mat 换过料）；单料块就是材质行，roof_mat
    # 在这里换（`LM.roof_row` 写了才浅拷贝，不写原样返回同一行——单料老路径不变）。
    roof_row = (layers["roof_row"] if layers is not None
                else LM.roof_row(m, spec.get("roof_mat")))
    roof_row = PC.upper_row(roof_row, plaster, peeled)   # 山墙三角的灰泥与顶层同色（gable_mat 取 walls_upper）
    # 圆润厚重茅草（PB-12g）：只接檐口朝街的茅草顶——胖拱截面的坡度 / 草束是按草顶取的
    roof_shape = spec.get("roof_shape")
    if roof_shape == "round" and (roof != "eave" or roof_row["roof"] != "thatch"):
        raise ValueError("roof_shape='round' 只支持檐口朝街的茅草顶（收到 roof=%r、屋面料 %r）"
                         % (roof, roof_row["roof"]))
    top_i = floors - 1
    roof_depth = depth[top_i]
    yc = y_center[top_i]
    yf_top = y_face[top_i]
    gable_mat = roof_row.get("walls_upper") or roof_row["walls"]
    roof_extra = {}                            # 屋顶子域回给烟囱等后续件的实做事实（阶梯顶抬高等）
    # ---- 檐口压条（材质行给了 cornice 的族才有）：墙顶与屋顶之间的薄带，出屋顶前落笔。檐口朝街的
    # 屋顶把出檐给它（压条按出檐遮挡线挂在墙顶之下，否则整条被屋面吃掉）；山墙朝街 / 阶梯山墙的
    # 正面没有出檐，贴墙顶放；单坡的墙顶顺坡、不出这条压条。混材块取顶层那行（同屋顶四项）。
    if roof in ("eave", "gable", "stepped"):
        T.cornice(b, roof_row, W, roof_depth, eave, yc, over if roof == "eave" else None, closed)
    if roof == "eave":
        if roof_shape == "round":
            # 圆润厚重茅草（PB-12g）：整片胖拱截面一体出，端面是厚草体量——不画山墙三角
            # 与阁楼小窗（那两件是三角截面草顶的读法，与胖拱不是同一种形制）
            R.round_eave(b, roof_row, W, roof_depth, over, eave, yc, closed,
                         ao_faces=(yf_top, D / 2.0),
                         ao=(not g["stall"] or floors > 1))
        elif closed:
            R.eave_joined(b, roof_row, W, roof_depth, over, eave, yc, (yf_top, D / 2.0),
                          not g["stall"] or floors > 1, closed)
        else:
            B.roof_gable(b, W, roof_depth, roof_row["rise"], over, roof_row["roof"], z=eave,
                         thickness=roof_row["roof_thickness"],
                         mat_under=roof_row.get("roof_under") or "wood_dark",
                         cap_size=roof_row["roof_cap"],
                         cap_mat=roof_row.get("roof_cap_mat"),
                         board_h=roof_row["roof_board"],
                         eave_ao=(not g["stall"] or floors > 1),
                         ao_faces=(yf_top, D / 2.0), y=yc)
        if roof_shape != "round":
            gable_w = B.win_rect(B.WIN_GABLE, bay_w=roof_depth * 0.5, floor_z=eave)
            gable_w["u"] = -roof_depth * 0.14
            hole = (gable_w["u"], gable_w["ow"], gable_w["z0"], gable_w["z1"])
            if closed:
                # 贴建侧的山墙：有墙、不开阁楼窗洞、不加山墙木骨（缘由见 block_roofs.eave 头注）
                for sx in (-1.0, 1.0):
                    shut = (sx < 0.0 and "left" in closed) or (sx > 0.0 and "right" in closed)
                    R.gable_end(b, sx, W, roof_depth, roof_row["rise"], eave, yc,
                                gable_mat, None if shut else hole)
                    if shut:
                        continue
                    if roof_row["frame"]:
                        B.gable_timber(b, roof_depth, roof_row["rise"], roof_row["frame"],
                                       (sx * (W / 2.0), yc), eave, axis="Y", face_dir=sx,
                                       thick=11.0)
                    B.put_window(b, gable_w, gable_w["u"], sx * (W / 2.0), axis="Y",
                                 face_dir=sx, frame_mat=roof_row["win_frame"])
            else:
                # 山墙与顶层同一面墙（木族的山墙是抹灰木骨，不是底层的木板）
                B.gable_infill(b, W, roof_depth, roof_row["rise"], gable_mat, z=eave,
                               thickness=14.0, y=yc, hole=hole)
                if roof_row["frame"]:
                    for sx in (-1.0, 1.0):
                        B.gable_timber(b, roof_depth, roof_row["rise"], roof_row["frame"],
                                       (sx * (W / 2.0), yc), eave, axis="Y", face_dir=sx,
                                       thick=11.0)
                for sx in (-1.0, 1.0):
                    B.put_window(b, gable_w, gable_w["u"], sx * (W / 2.0), axis="Y",
                                 face_dir=sx, frame_mat=roof_row["win_frame"])
    elif roof == "gable":
        R.gable_front(b, roof_row, W, roof_depth, eave, yc, yf_top, D / 2.0,
                      roof_row["win_frame"], closed)
    elif roof == "stepped":
        roof_extra = R.stepped_front(
            b, roof_row, W, roof_depth, eave, yc, yf_top, D / 2.0,
            roof_row["win_frame"], closed,
            steps=spec.get("step_count"), top_frac=spec.get("step_top"),
            lift_frac=spec.get("step_lift"), quoin_rhythm=spec.get("quoin_rhythm"),
            cap_t=spec.get("cap_t"), step_taper=spec.get("step_taper"))
    else:
        R.shed_roof(b, roof_row, W, roof_depth, s, line, yc, yf_top, D / 2.0,
                    ao=not g["stall"] or floors > 1)

    # ---- 烟囱（有炉口必有，落在炉体后方；木/石/砖的其余开口给一座；茅草无炉口不设）
    ch_x = ch_y = None
    ch_w = 30.0
    forge = next((it for it in g["items"] if it[0] == "forge"), None)
    if not chimney:
        pass                                   # 组合块：烟囱由配方的挂点表给
    elif forge is not None:
        ch_x = forge[1]
        # 烟囱落在炉体**后方**（yf0+92）：不挡炉口视线，只在屋面以上露出
        ch_y = yf0 + 92.0
        ch_foot = 0.0
    # 给烟囱的材质（茅草不设）；乱石琢石族同列——柱身 / 压顶的料由材质行的 chimney_mat / chimney_cap 给
    elif material in ("wood", "stone", "brick", "rubble"):
        # 烟囱立在屋面**里侧**（顶层前墙之后、前坡靠前的位置），柱身从地面砌起、藏在楼体里，
        # 只从屋面上露出来。不许贴前脸：贴前脸会读成立面上的一根壁柱，还会挡窗。
        # 取前坡约 1/4 进深处——再靠屋脊，露在屋面以上的高度就不够了。
        ch_x = -W * 0.22
        ch_w = 30.0
        ch_y = yf_top + roof_depth * 0.24
        ch_foot = 0.0
    if ch_x is not None:
        # 柱顶压到屋脊之下（不抬剪影），但要比所在处的屋面高出足够的可见段
        if shed:                               # 单坡：屋面沿 X 斜，没有屋脊，柱顶压到高压边之下
            z_o, z_i = line["z_out"], line["z_in"]
            ch_top = z_i - 4.0
            ch_roof = z_o + (z_i - z_o) * (W / 2.0 - s * ch_x) / W
        elif roof in ("gable", "stepped"):
            # 山墙朝街 / 阶梯山墙：屋脊沿 Y、在块心，屋面高只随 x（同 attach._roof_z 的式子）。
            # 阶梯山墙的屋面两侧只留小坡缘（`block_roofs.STEP_EDGE`），不是 `eave_over` 的大出檐；
            # 柱顶再抬过阶梯顶的抬高量（`roof_extra["lift"]`），不然柱身整根藏在砖阶后面
            ch_half = W / 2.0 + (R.STEP_EDGE if roof == "stepped" else over)
            ch_top = eave + roof_row["rise"] - 4.0 + roof_extra.get("lift", 0.0)
            ch_roof = eave + roof_row["rise"] * max(0.0, 1.0 - abs(ch_x) / ch_half)
        else:
            ch_top = eave + roof_row["rise"] - 4.0
            ch_roof = B.gable_roof_z(eave, roof_row["rise"], roof_depth / 2.0 + over,
                                     ch_y, y_ridge=yc)
        ch_mat = roof_row.get("chimney_mat") or (
            "brick" if material in ("wood", "stone", "brick") else "stone_dark")
        B.chimney(b, ch_w, 28.0, ch_top, ch_mat, ch_x, ch_y, foot=ch_foot,
                  cap_mat=roof_row.get("chimney_cap") or "white_stone",
                  cap=12.0, roof=ch_roof)

    block_spec = {
        "W": W, "D": D, "depth": depth[top_i], "jetty": jt, "bays": bays,
        "plinth_h": plinth_h, "storey_h": storeys, "eave_h": eave, "overhang": over,
        "floor_z": zs, "y_face": y_face, "door_w": door_w,
        "openings": g["items"], "windows": g["wins"],
        "chimney_x": ch_x, "chimney_y": ch_y, "chimney_w": ch_w,
        "roof": roof,
        "shed_line": ((line["z_out"], line["z_in"]) if shed else None),
        # 敞口段柜台的台面高（部件侧架橱窗用；没有敞口开间为 None）
        "stall_counter_top": (g["runs"][0]["counter_top"] if g["runs"] else None),
    }
    if layers is not None:
        # 实做事实带上逐层材质（cards.json 的 blocks 与调试读它）；单料块不加这个键，
        # 卡规格（`shells.shell_spec`）与指纹保持原样。
        block_spec["materials"] = list(layers["materials"])
    if roof_extra.get("lift"):
        # 阶梯山墙的阶梯顶抬过屋脊的高度（px）：部件（烟囱）抬过它才露得出来；其余屋顶不加这个键
        block_spec["roof_lift"] = roof_extra["lift"]
    if roof == "stepped":
        # 实做出来的阶梯参数（缺省阶梯也记：调试 / 指纹 / 卡元数据读同一份事实）
        block_spec["stepped"] = dict(
            (key, roof_extra[key]) for key in
            ("steps", "step_top", "step_lift", "step_taper", "quoin_rhythm", "cap_t"))
    if spec.get("win_group", 1) != 1:
        # 窗组的实做（缺省单窗不记这个键，既有卡规格逐字段不变）
        block_spec["win_group"] = int(spec["win_group"])
    if plaster:
        # 同理：写了灰泥色才带这个键（缺省卡的实做事实与加这个字段之前逐一相同）
        block_spec["plaster"] = plaster
    if peeled:
        block_spec["peeled"] = True
    if roof_shape:
        block_spec["roof_shape"] = roof_shape
    # 砌体 V 向拟合（砖 / 乱石主墙）：墙顶、墙底、腰线底沿落在整数层缝上。只改 V，
    # 且必须排在 `_fit_masonry` 之前——后者会把 limestone 槽换成 limestone_w<档>，
    # 拟合表按装配名（brick / limestone）认材质。
    _fit_courses(b, _course_bands(m, layers, floors, zs, eave, over, roof, roof_row,
                                 roof_extra))
    _fit_masonry(b, W)
    return b.to_object(), block_spec
