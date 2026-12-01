# -*- coding: utf-8 -*-
"""stepped.py —— 阶梯山墙（词表 `stepped`）的屋顶 `stepped_front`：红砖 + 白隅石 + 阶梯山墙。

屋脊仍沿 Y（同山墙朝街 `gable`，屋面走 `buildings.roof_gable_y`），但临街的前山墙不画成
三角：砌成一列自下而上收窄的**阶梯**——第 i 级是一整宽的矩形墙块，半宽按四级从整宽收到
四分之一宽（`half × (1 - i/n)`），级高按总高（屋脊 + 抬高量）均分。阶比屋面陡、整幅压在
屋面线之外，剪影是砖砌台阶。每级顶面压一条白石压顶（材质行的 `rake`，砖族没写 `rake` 就
回落 `quoins` = 白石），外角再贴一块竖白石，压顶与竖石上下连成 L 形白角——烘卡俯角（26°）
下看到的正是「一条条白石横带 + 砖阶轮廓」，即 19 §五 类型谱的「红砖 + 白隅石 + 阶梯山墙」。

为什么屋面不出前檐
    阶梯是探在屋面线**之外**的。屋面若像 `gable_front` 那样向前出 `VERGE`，坡缘会斜着穿过
    每一级台阶、把砖阶切成两半；所以屋面进深收 4、`over_y=0`，前檐完全藏进阶梯墙里（屋面
    前缘比前墙外皮退 3 px），后缘也收在后山墙三角里。两侧只留 `STEP_EDGE` 的小坡缘——用
    `B.eave_over` 的大出檐会把屋面放大成蒙在砖阶外面的大帐篷。正脊压顶也不画：阶梯顶级的
    白石压顶就是脊的收头，再画一条石脊会在砖阶正上方露出一根「石柱」。

阶梯为什么要高过屋脊
    26° 俯角把屋脊后方那一坡在画面上升「进深 × tan 26°」。阶梯顶若只到屋脊高，屋顶的
    画面剪影比砖阶高，锯齿顶就缩在屋脊下面读不出来。所以阶梯顶抬到遮挡线的约六成
    （`STEP_LIFT_FRAC`）：砖阶成为建筑的最高剪影，屋脊后的那坡仍露出一条瓦带（屋面料可读）。

后山墙与阁楼窗
    后山墙照 `gable_front` 封三角。阁楼小窗只在每级够高（`sh ≥ WINDOW_MIN_STEP`）时开在
    顶级正面（真洞，走 `_band` 的洞分解）；不够高就不开——阶梯本身已经给出剪影，不为开窗
    把窗压成一条缝。窗宽按顶级半宽收（不咬掉阶梯内角）。

贴建侧（`closed`）
    只影响屋面与压顶：那一侧檐口出檐取消、屋面收进邻块墙里 `GABLE_EMBED`；压顶/竖白石在
    那一侧不外探（探出去会落在邻块立面上），但也不收窄——阶梯宽度是墙的轮廓，不随贴建变。
"""

import buildings as B
from .kit import CAM_TILT_TAN, GABLE_T, GARRET_LIFT, profile_y

#: 贴建侧屋面收进邻块墙里的深度（px）：同 `gable.GABLE_EMBED`
GABLE_EMBED = 4.0

#: 阶梯山墙的屋面两侧出檐（px）：山墙是整块临街立面，屋面只在大阶后面露出一线，不用
#: `B.eave_over` 的大出檐（那个出檐把屋面放大成蒙在砖阶外面的一个大帐篷，砖阶读成屋脊上的
#: 小装饰）。16 = `kit.VERGE` 的坡缘口径；`block.py` 的自动烟囱与 `attach._roof_z` 用同一个数。
STEP_EDGE = 16.0

#: 阶梯级数：整幅立面分四级（每级约 30~45 px）——级数再多每级就低于 25 px，在 25% 门禁下
#: 读不出台阶；级数固定也让 3 / 5 / 7 开间的楼保持同一种阶梯语言
STEPS = 4

#: 阶梯顶高出屋面正脊的比例（× 进深 × tan 俯角）：烘卡俯角下，屋脊后方那一坡在画面上升
#: 约「进深 × tan 26°」——阶梯不抬起来，屋顶的剪影就比砖阶高，锯齿顶读成屋脊上的小饰。
#: 抬到遮挡线的约六成：屋顶在砖阶后仍露出一条瓦带（屋面可读），砖阶成为建筑的最高剪影。
STEP_LIFT_FRAC = 0.62

#: 白石压顶的厚（px）与外角探出（px）：26° 俯视下压顶顶面与正面各读到一条白石；压顶厚
#: 要压到级高的三分之一上下——太厚就把砖阶盖成一道白梯
CAP_H = 8.0
CAP_OUT = 5.0
#: 外角竖白石（压顶下沿贴墙的一块）：宽 / 厚（探出墙面）；高按级高收（见 `_step_cap`）
QUOIN_W, QUOIN_D = 16.0, 5.0

#: 阁楼小窗的最小级高（px）：小于这个高度就不开窗（窗高 = 级高 - 10）
WINDOW_MIN_STEP = 22.0


def _step_count(half_w):
    """阶梯级数（固定 `STEPS` 级；`half_w` 留给以后按宽度分档时用）。"""
    return STEPS


def _band(b, cy, half, z0, z1, mat, hole=None):
    """前山墙的一级：整宽矩形墙块（沿 Y 拉 `GABLE_T`）。

    `hole=(ow, h0, h1)` 给了就在这一级正中开一个矩形真洞（竖条切分：洞口下 / 洞口左右 /
    洞口上四块）。窗洞不跨级——跨级会把压顶与砖阶切开。"""
    if hole is None:
        profile_y(b, cy, GABLE_T, [(-half, z0), (half, z0), (half, z1), (-half, z1)], mat)
        return
    ow, h0, h1 = hole
    x0, x1 = -ow / 2.0, ow / 2.0
    profile_y(b, cy, GABLE_T, [(-half, z0), (half, z0), (half, h0), (-half, h0)], mat)
    profile_y(b, cy, GABLE_T, [(-half, h1), (half, h1), (half, z1), (-half, z1)], mat)
    if x0 > -half:
        profile_y(b, cy, GABLE_T, [(-half, h0), (x0, h0), (x0, h1), (-half, h1)], mat)
    if x1 < half:
        profile_y(b, cy, GABLE_T, [(x1, h0), (half, h0), (half, h1), (x1, h1)], mat)


def _step_cap(b, mat, half, z, cy, closed, step_h):
    """一级的白石压顶 + 外角竖白石：贴建侧不外探（脊/阶照宽，探出部分只给敞开侧）。

    压顶薄（`CAP_H` = 8），外角竖白石高按级高收（≤ 级高的 55%）——白石只勾台阶的边，
    砖阶自己仍占每级的大半，阶梯才读成砖砌的、不是一道白梯。"""
    lo = -half - (0.0 if "left" in closed else CAP_OUT)
    hi = half + (0.0 if "right" in closed else CAP_OUT)
    b.box_bottom((hi - lo, GABLE_T + 4.0, CAP_H), ((lo + hi) / 2.0, cy - 1.0), z, mat,
                 bevel=B.BEV_MID)
    qh = min(20.0, max(12.0, step_h * 0.55))
    for sx in (-1.0, 1.0):
        if (sx < 0.0 and "left" in closed) or (sx > 0.0 and "right" in closed):
            continue
        b.box_bottom((QUOIN_W, QUOIN_D, qh),
                     (sx * (half - QUOIN_W * 0.62), cy - GABLE_T / 2.0 - 2.0), z - qh,
                     mat, bevel=B.BEV_MID)


def stepped_front(b, m, W, roof_depth, eave, yc, yf, yb, win_frame, closed=()):
    """阶梯山墙朝街的屋顶：屋面两坡沿 Y 的脊、前脸砌砖阶压白石、后脸封三角。

    入参同 `gable.gable_front`：`W` = 块宽、`roof_depth` = 顶层进深、`eave` = 墙顶、
    `yc` = 顶层体块中心 y、`yf` / `yb` = 前 / 后墙外皮；`closed` = 贴建侧。"""
    rise, t, over = m["rise"], m["roof_thickness"], STEP_EDGE
    over_l = -GABLE_EMBED if "left" in closed else over
    over_r = -GABLE_EMBED if "right" in closed else over
    mat, fam = m["roof"], B._roof_family(m["roof"])
    gable_mat = m.get("walls_upper") or m["walls"]
    cap_mat = m.get("rake") or m["quoins"]       # 砖族没有 rake → 白石隅石料
    ridge = eave + rise
    half = W / 2.0
    n = _step_count(half)
    lift = roof_depth * CAM_TILT_TAN * STEP_LIFT_FRAC   # 阶梯顶抬过屋脊的高度（见头注）
    top_z = ridge + lift
    sh = (top_z - eave) / float(n)

    # ---- 屋面：前后不出檐（前藏进阶梯墙、后藏进后山墙），两侧只留小坡缘；正脊压顶不画——
    # 阶梯顶级的白石压顶就是屋脊的收头，再画一条石脊会在砖阶正上方露出一根「石柱」
    kw = dict(thickness=t, over_y=0.0, mat_under="wood_dark", cap_size=m["roof_cap"],
              ridge_cap=False, board_mat="wood_dark", board_h=m["roof_board"])
    if fam == "thatch":
        kw["eave_board"] = False                 # 草顶的檐口是草檐卷（同 gable_front）
    B.roof_gable_y(b, W, max(8.0, roof_depth - 4.0), rise, over, mat, x=0.0, y=yc + 1.0,
                   z=eave, over_x_left=over_l, over_x_right=over_r, **kw)
    # ---- 后山墙（封楼顶）
    profile_y(b, yb - GABLE_T / 2.0, GABLE_T,
              [(-half, eave), (half, eave), (0.0, ridge)], gable_mat)

    # ---- 前山墙：自下而上收窄的阶梯；顶级够高才开阁楼小窗
    cy = yf + GABLE_T / 2.0
    gw = None
    if sh >= WINDOW_MIN_STEP:
        gw = B.win_rect(B.WIN_GABLE, bay_w=roof_depth * 0.5, floor_z=eave)
        if m["frame"]:
            gw["z0"] += GARRET_LIFT              # 窗台抬到系梁之上（同 gable_front）
        top_half = half * (1.0 - (n - 1) / float(n))
        gw["ow"] = min(gw["ow"], max(16.0, 2.0 * top_half - 2.0 * QUOIN_W - 4.0))
        gw["oh"] = min(gw["oh"], sh - 10.0)
        z_top = eave + (n - 1) * sh
        gw["z0"] = z_top + (sh - gw["oh"]) / 2.0
        gw["z1"] = gw["z0"] + gw["oh"]
    for i in range(n):
        hw = half * (1.0 - i / float(n))
        z0 = eave + i * sh
        z1 = z0 + sh
        hole = None
        if gw is not None and i == n - 1:
            hole = (gw["ow"], gw["z0"], gw["z1"])
        _band(b, cy, hw, z0, z1, gable_mat, hole)
        if cap_mat:
            _step_cap(b, cap_mat, hw, z1, cy, closed, sh)
    if gw is not None:
        B.put_window(b, gw, 0.0, yf, frame_mat=win_frame)
    return {"ridge_z": top_z, "roof_ridge_z": ridge, "lift": lift, "gable_w": gw,
            "steps": n}
