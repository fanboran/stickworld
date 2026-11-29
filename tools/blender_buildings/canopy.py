# -*- coding: utf-8 -*-
"""canopy.py —— 开敞结构：role="canopy" 的块，画成柱列 + 屋顶、不现实墙。

设计依据：19 §5.5「开敞结构是正规形态」、块组合装配器 §2.1（role）/ §四（开敞结构条）、
任务书 PB-8a。三种形态——露天草棚（草顶 + 支柱 + 无墙）、柱棚 / 敞廊（柱列 + 顶 + 无墙）、
顶棚（只有顶与支柱）——几何上是同一件：柱子撑起屋顶，没有围合。组合器把它摆成沿街贴排的
`abut` 块（`compose.validate` 的开敞结构条只放行 1 层、茅草 / 木、非宿主），
`composed.build_composition` 见 `role == "canopy"` 就调 `build_canopy`，不走 `block.build_block`。

几何（块内坐标；相机在 -Y，临街面朝 -Y）
    柱列    沿块宽 4~6 根（`column_count` / `column_xs`，与门厅同一份口径），**前后两排**——
            单排柱托不住双坡的前后两道檐，后排同时给出进深读法（前排看得见、后排从前排柱间
            透过来）。
    柱高    同材质单层墙高（勒脚 + 一层净高）− 檐部（檐枋 18 + 檐口板 8）= 柱顶；檐口板顶
            正好落在该材质单层墙的墙顶线上。双坡的檐口线（单坡的高压边檐口）压在墙顶线上，
            屋脊照常起坡——主楼只要 ≥2 层就比它高；单层谷仓旁的草棚单坡整片不高过墙顶
            （见下「为什么柱高要减檐部」）。
    檐部    每排柱顶一道通长檐枋 + 一道外挑檐口板（做法与尺寸取门厅 `porch.py` 那一份）。
    屋顶    roof="eave" 走 `buildings.roof_gable`：双坡、屋脊沿街，檐口线压在柱顶檐口板上，
            山墙端照常开敞（露檩条端头，没有山墙填充——它就是开敞棚）。前坡正对相机，
            坡度取 `CANOPY_PITCH`（≈29°，比 26° 烘焙俯角陡，正面读得出整片屋面）。
            roof="shed" 照 `porch.py` 的单坡做法、高低对调：高压边在后、檐口板顶 = 同材质
            单层墙顶，低侧檐边按门厅的坡升（`porch.ROOF_RISE`）压下来——前排柱比后排矮一个
            坡升。柴棚 / 披屋的读法：从街上看到一整片顺坡向后升的屋面，棚顶不高过一层房的
            墙顶，比主楼的屋面明显低一截。
    踏步台  木柱棚照门厅压一块石踏步台（柱脚在台顶、前缘一级低踏步）——市集摊棚是「台子上
            的棚」；茅草棚柱脚直接落地（19 §5.5 的露天草棚就是落地草棚，不压台）。
    贴建侧  贴宿主一侧的檐枋 / 檐口板 / 屋面都往宿主墙里多伸 4~12 px（`closed` 给侧），
            接缝不露空心；远侧照常出檐。

为什么柱高要减掉檐部（不从几何上「看起来差不多」蒙）
    檐部在柱顶之上（檐枋 18 + 檐口板 8 = 26），柱子不减掉这 26 就会让棚顶比同材质一层房
    的墙顶高出 26：一栋单层谷仓旁边的草棚会顶到谷仓的屋脊线，「棚比主楼矮」只能靠出图碰
    运气。减掉之后檐口板顶 = 墙顶线，这条是可以从数字上核对的事实。单坡只有高压边那一排
    按这条取（那一排的檐口板顶 = 墙顶），低侧檐边再按坡降压下来——棚顶整体不高过墙顶。

柱列纯函数（`column_count` / `column_xs`）放在本文件顶层、不 import bpy：组合器单测要在系统
Python 里直接打「块宽 → 柱数 / 柱位」（门厅的几何模块 import bpy，系统 Python 进不来）。
门厅 `porch.py` 从本文件转出这两个函数（原名 `_column_count` / `_column_xs` 保留为别名），
两边只有一份柱列口径，几何一字不动。
"""

import math

#: 柱列口径：目标间距（px）与根数上下限。门厅 `porch.py` 与开敞结构共用。
COL_PITCH = 48.0
COL_MIN, COL_MAX = 4, 6

#: 柱心离块前后边（px）：门厅 `y_col = -D/2 + 11` 的同一做法。
COL_INSET = 11.0

#: 双坡屋顶的坡度（rise / 半跨）：≈29°。比烘焙相机俯角（26°）陡——坡角贴着俯角时正面只剩
#: 一块边板可看（`porch.py` 的同一条经验）。单坡沿用门厅的 `ROOF_RISE`（48）。
CANOPY_PITCH = 0.56

#: 双坡在块体前后各出檐（px）：棚檐不做到房子的深出檐，一小段就够遮柱脚接缝。
EAVE_OVER = 16.0

#: 贴建侧（`closed`）往宿主墙里伸进的量（px）：屋面 / 檐部在这一侧埋进墙里，接缝不露空心。
EMBED = 4.0


def column_count(W):
    """沿块宽等距布几根柱：按 48px 间距取整、夹进 4~6 根，再退到偶数。

    柱列必须对称且**正中不开柱**——5 根时正中一根正对棚心，把通行与视线挡住；4 / 6 根时
    正中留空。门厅（`porch.py`）与开敞结构共用这一份口径。
    """
    n = max(COL_MIN, min(COL_MAX, int(round(W / COL_PITCH))))
    return n if n % 2 == 0 else n - 1


def column_xs(W, n):
    """n 根柱的 x：两端各内缩 16px，其余等距（门厅同一份）。

    W 是块宽（px），返回块内坐标（块心 0）；柱心一律落在 ±(W/2 − 16) 之内，不悬出块边。
    """
    inset = 16.0
    if n == 1:
        return [0.0]
    lo, hi = -W / 2.0 + inset, W / 2.0 - inset
    return [lo + (hi - lo) * i / float(n - 1) for i in range(n)]


def build_canopy(spec, m, t):
    """开敞结构的块几何（柱列 + 屋顶、不现实墙）：返回 (object, block_spec)。

    block_spec 字段同 `block.build_block`（部件挂载与 cards.json 读它）。入参不合开敞结构
    的规矩直接报错，不静默降级成实墙块：层数只能 1、屋顶只能 eave / shed、首层开口只能 blank。
    """
    # 门厅与块生成器要 bpy / mathutils，放在函数里导入——本文件顶层的柱列纯函数要在系统
    # Python 里单测；同理 `porch` 顶层要 import 本文件的柱列函数，两边顶层互相 import 会成环。
    import porch
    import buildings as B
    from mathutils import Vector

    if int(spec["storeys"]) != 1:
        raise ValueError("开敞结构只支持 1 层，收到 %d 层" % int(spec["storeys"]))
    roof = spec.get("roof", "eave")
    if roof not in ("eave", "shed"):
        raise ValueError("开敞结构的屋顶只做 eave / shed，收到 roof=%r" % roof)
    if any(kind != "blank" for kind in spec["ground"]):
        raise ValueError("开敞结构首层不设开口，ground 只能是 blank，收到 %r"
                         % (list(spec["ground"]),))

    W = int(spec["width_cells"]) * B.CELL
    D = float(t["D"])
    rt = float(m["roof_thickness"])          # 屋面板厚（茅草 18 / 木瓦 14）
    frame = m["frame"] or "timber"
    # 木柱棚是「台子上的摊棚」，踏步台照门厅；茅草棚只落地（19 §5.5 的露天草棚）
    base = porch.STEP_TOP if spec.get("material") == "wood" else 0.0

    # 檐部 = 檐枋 + 檐口板；柱顶 = 同材质单层墙高 − 檐部，于是檐口板顶正好是墙顶线
    entab = porch.BEAM_H + porch.CORNICE_H
    wall_top = float(m["footing_h"]) + float(m["storeys"][0])
    post_top = wall_top - entab
    post_h = post_top - base
    if post_h <= 0.0:
        raise ValueError("开敞结构的柱高算成 %.1f px（墙高 %.1f − 檐部 %.1f − 台 %.1f）"
                         % (post_h, wall_top, entab, base))

    # 贴建侧（abut 零缝相接的那一边）的屋面 / 檐部往宿主墙里伸 EMBED，远侧照常出檐。
    # 两头都贴建时两侧都埋——棚夹在两栋楼中间也不在接缝处露空。
    closed = tuple(spec.get("closed", ()))
    over_far = B.eave_over(W) if roof == "eave" else porch.SIDE_OVER
    over_left = EMBED if "left" in closed else over_far
    over_right = EMBED if "right" in closed else over_far

    b = B.Builder(spec["name"])

    # ---- 踏步台（木柱棚）：与门厅同款——上层台顶 = 柱脚，前缘一级低踏步；台面向四个方向
    #      各多伸 8 px（朝宿主那一侧埋进墙里，接缝不露台边）
    if base > 0.0:
        b.box_bottom((W + 16.0, D + 16.0, porch.STEP_TOP), (0.0, 4.0), 0.0,
                     m["footing"] or "stone_dark", bevel=B.BEV_MID)
        B.step_stone(b, w=W + 32.0, depth=16.0, h=porch.STEP_LOW, x=0.0,
                     y=-D / 2.0 - 8.0, z=0.0, mat=m["footing"] or "stone_dark")

    xs = column_xs(W, column_count(W))       # 柱位沿块宽（与门厅同一份）
    y_front = -D / 2.0 + COL_INSET
    y_back = D / 2.0 - COL_INSET

    if roof == "eave":
        # ---- 双坡：两排柱等高，柱顶檐枋 + 檐口板，檐口板顶 = 墙顶线；屋面在它上面
        for y_row in (y_front, y_back):
            for px in xs:
                B.post(b, porch.COL_SIZE, post_h, frame, px, y_row, base)
            B.beam(b, W + 12.0, porch.BEAM_H, porch.BEAM_D, frame, 0.0, y_row,
                   post_top)
            B.beam(b, W + 2.0 * porch.SIDE_OVER, porch.CORNICE_H,
                   porch.CORNICE_D, frame, 0.0, y_row, post_top + porch.BEAM_H)
        # 檐口线在块体前后各出 EAVE_OVER；屋面板下皮压在**檐口板外沿顶**（檐口板比块面再
        # 外挑 CORNICE_D/2 − COL_INSET）。接触点离屋面檐边的水平距离 d 决定屋面抬多高：
        # 不压这个点，屋面板会横穿檐口板外沿；压低了，檐口板顶会在檐边外露出一条厚边。
        half = D / 2.0 + EAVE_OVER
        rise = int(round(half * CANOPY_PITCH))
        ang = math.atan2(rise, half)
        d = EAVE_OVER - (porch.CORNICE_D / 2.0 - COL_INSET)
        z_roof = (wall_top + (rt / 2.0) / math.cos(ang) - d * math.tan(ang))
        B.roof_gable(b, W, D, rise, EAVE_OVER, m["roof"],
                     x=(over_right - over_left) / 2.0, z=z_roof,
                     thickness=rt, mat_under="wood_dark",
                     gable_overhang=(over_left + over_right) / 2.0,
                     cap_size=m["roof_cap"], board_h=m["roof_board"],
                     eave_ao=False)          # 没有墙，檐下 AO 条带无处可贴
    else:
        # ---- 单坡（照门厅的做法，高低对调）：高压边在后、低侧朝街。高压边的檐口板顶
        #      = 同材质单层墙顶——棚顶不高过一层房的墙顶；低侧檐边按门厅的坡升
        #      （ROOF_RISE）压下来，前排柱随之收矮。为什么高侧在后：檐口朝街、雨水朝街排，
        #      而且从街上看到的是整片顺坡向后升的屋面（低檐压在柱列上，棚的体量读得矮）。
        y_low = y_front - porch.CORNICE_D / 2.0     # 低侧檐边 = 前排檐口板前脸
        y_high = y_back + porch.CORNICE_D / 2.0     # 高压边 = 后排檐口板后脸
        run = y_high - y_low
        ang = math.atan2(porch.ROOF_RISE, run)
        ca, sa = math.cos(ang), math.sin(ang)
        tan = math.tan(ang)
        half_t = (rt / 2.0) / ca                    # 屋面板半厚在竖直方向的投影
        # 后排檐口板顶 = 墙顶；屋面板下皮在**后柱位**贴住檐口板顶，于是理想屋面在高压边
        # （y_high）比墙顶再高 (y_high − 后柱位) × 坡度 + 半厚 —— 屋面「坐在」柱顶上
        rear_post_top = wall_top - (porch.BEAM_H + porch.CORNICE_H)
        z_high = wall_top + (y_high - y_back) * tan + half_t
        z_low = z_high - porch.ROOF_RISE
        front_cornice_top = z_low - half_t          # 下皮落在低侧檐边
        front_post_top = front_cornice_top - (porch.BEAM_H + porch.CORNICE_H)
        if front_post_top <= base:
            raise ValueError("开敞结构的单坡前柱算成 %.1f px（低侧檐口顶 %.1f − 檐部 %.1f − 台 %.1f）"
                             % (front_post_top - base, front_cornice_top,
                                porch.BEAM_H + porch.CORNICE_H, base))

        for px in xs:
            B.post(b, porch.COL_SIZE, rear_post_top - base, frame, px, y_back, base)
            B.post(b, porch.COL_SIZE, front_post_top - base, frame, px, y_front, base)
        for y_row, top in ((y_back, rear_post_top), (y_front, front_post_top)):
            B.beam(b, W + 12.0, porch.BEAM_H, porch.BEAM_D, frame, 0.0, y_row, top)
            B.beam(b, W + 2.0 * porch.SIDE_OVER, porch.CORNICE_H, porch.CORNICE_D,
                   frame, 0.0, y_row, top + porch.BEAM_H)

        # 屋面板：沿 Y 从街前低侧升到块背高压边（坡角同样要比俯角陡，正面看得到整片）
        slope = math.hypot(run, porch.ROOF_RISE)
        roof_w = W + over_left + over_right
        cx = (over_right - over_left) / 2.0
        center = Vector((cx, (y_low + y_high) / 2.0, (z_low + z_high) / 2.0))
        down = Vector((0.0, -ca, -sa))              # 顺坡向下（朝街）
        up = Vector((0.0, -sa, ca))                 # 屋面上法线
        axes = (Vector((1.0, 0.0, 0.0)), down, Vector((0.0, sa, -ca)))
        b.box_oriented(center, axes, (roof_w / 2.0, slope / 2.0, rt / 2.0),
                       m["roof"], uv_axes=(Vector((1.0, 0.0, 0.0)), down))
        # 茅草棚：低侧檐边卷一道草檐（与房子草顶的檐缘同一做法，见 `roof_gable` ①）——
        # 没有这卷草，草棚的檐口是一条平切的板边，与主楼的草檐读不成一家人
        if m["roof"] == "thatch":
            roll_r = min(9.0, max(6.0, rt * 0.35))
            b.ellipse_prism((cx, y_low - 1.0, z_low - roll_r * 0.70), roll_r,
                            roll_r * B.STRAW_ROLL_SQUASH, roof_w - 4.0, "straw",
                            segments=9, axis="X", jitter=0.10, seed=1)
        # 檐底望板（与门厅同款）：从柱间抬头看到深色板，不是屋顶底面
        b.box_oriented(center - up * (rt / 2.0 + 1.5), axes,
                       (roof_w / 2.0 - 2.0, slope / 2.0, 1.2), "wood_dark")

    block_spec = {
        "W": W, "D": D, "depth": D, "jetty": 0.0, "bays": int(spec["bays"]),
        "plinth_h": base, "storey_h": [post_h], "eave_h": wall_top,
        "overhang": porch.SIDE_OVER, "floor_z": [base, wall_top],
        "y_face": [-D / 2.0],
        "door_w": t["door_w"], "openings": [], "windows": [],
        "chimney_x": None, "chimney_y": None, "chimney_w": 30.0,
        # 开敞结构没有「单坡块」的沿 X 单坡线（shed 沿 Y 朝街，与门厅同一条口径），留 None
        "roof": roof, "shed_line": None, "stall_counter_top": None,
    }
    return b.to_object(), block_spec
