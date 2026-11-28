# -*- coding: utf-8 -*-
"""belfry.py —— 钟楼四件（部件 lantern / dome / clock / bell）：定位（纯函数）+ 几何
（函数内才导入 buildings）。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §2.3（部件）、
docs/设计/系统/19-建筑规制与模块化拼接.md §十四（钟楼、圆顶、尖塔是纪念性建筑的标志件）。
`attach.plan` 调各 `*_site` 算实做坐标（不 import bpy——单测在系统 Python 里跑），
`attach.attach_parts` 调 `draw` 落笔。坐标口径同 `attach.py`：一律组合坐标；四件的 z 都由
`*_site` 自己加好 dz（实做表的键不与 `attach._Z_KEYS` 重名，`plan` 不会再加一遍）。

四件都挂在 role=tower 的塔块上。塔块是带檐口朝街双坡顶的小块，屋脊沿 X 在块心，四件都骑在
屋脊上、以塔块中心为心（边长取塔块短边，不超出塔身）：
  lantern  塔顶灯亭：四角白石柱 + 前后脸各一根细中柱（侧面也补一根，结构对称），顶上一圈
           檐枋 + 檐口板。柱脚埋进屋面；柱廊顶 = 「见天线」+ `LANTERN_OPEN`。见天线 = 屋脊 +
           半边长 × tan(相机俯角)：视线穿过灯亭开口向下走，只有越过屋脊的那一段背后才是天
           ——线以下的开口看见的是自家屋面，所以灯亭要立到线以上才通透。
           style（配方透传）：`colonnade` 柱廊（缺省，上面只有檐枋）/ `arcade` 圆拱 /
           `pointed` 尖拱（后两种在柱间落拱头板，拱顶压在檐枋下）。同一座塔上挂了钟时前脸
           不立中柱、改成一个宽拱（钟吊在正中，中柱会把它劈成两瓣）。
  dome     灯亭上的顶帽：`dome` 圆顶（`buildings.dome_cap`，学院的天文圆顶）/ `cap` 尖顶帽
           （`cone_roof` 八棱，市政厅、交叉塔）/ `spire` 尖塔（瘦高，大教堂西塔）。底半径 =
           檐枋半宽：扣得住柱廊、不出檐口板。材质跟宿主屋顶（石 → 石板瓦、砖 → 陶瓦）。
           同一座塔上没挂灯亭时自己坐在屋脊上（顶到见天线）。塔上还挂了旗（flag）时不出
           顶尖 / 十字，改出一圈领口——旗杆从顶帽顶尖上立起来（`attach._flag` 读
           `stack_top`）。
  clock    钟面圆盘：塔身**顶层**正面正中。顶层那扇窗的窗位就是钟面的位置——窗连同券石、
           窗台唇整扇盖在一面钟面牌后：牌 = 四根白石框条 + 墙料芯（芯探出墙皮 12 盖住窗、
           凹进框面 4；牌比窗大 `PANEL_MARGIN`），`buildings.clock_face` 落在芯上。
  bell     灯亭里挂一口钟（`buildings.bell`）：从檐枋底下挂，挂在灯亭里偏前四分之一处、
           钟身在见天线以上——隔着前脸的柱间看得到。
"""

import math

from portal import POINT_RISE, QUOIN_ZONE, r1, style_error

#: 烘焙相机俯角（`blender_proto.TILT`）：灯亭「见天线」按它算
VIEW_TILT = math.radians(26.0)

#: 灯亭边长 / 塔块短边；见天线以上的柱廊净高；柱脚埋进屋面的深度
LANTERN_FRAC, LANTERN_OPEN, FOOT_EMBED = 0.56, 60.0, 8.0
SKY_MARGIN = 4.0                   # 见天线再让出的余量
ENTABLATURE = 22.0                 # 檐枋 14 + 檐口板 8
CORNICE_OVER = 14.0                # 檐口板每侧出挑
PIER, COL = 14.0, 8.0              # 角柱 / 中柱截面
LANTERN_STYLES = ("colonnade", "arcade", "pointed")
#: 顶帽：高 / 底半径（圆顶半球偏扁、尖顶帽 1.4、尖塔瘦高到 3），顶尖高
DOME_RATIO = {"dome": 0.9, "cap": 1.4, "spire": 3.0}
FINIAL_H = {"dome": 31.0, "cap": 25.0, "spire": 25.0}
DOME_STYLES = ("dome", "cap", "spire")
#: 钟面半径与石圈余量（`clock_face` 的石圈半径 = r × 1.14）
CLOCK_R = 38.0
PANEL_MARGIN = 6.0
BELL_R_MAX = 16.0

#: 本文件接的部件名（`attach._SITE` 里对应的 `_*` 只做定位，几何从这里走）
PARTS = ("lantern", "dome", "clock", "bell")


def _same_tower(anchors, h, part):
    """挂点表里挂在同一块塔上的某一种部件（含透传的 style）。"""
    return [a for a in anchors if a["block"] == h["blk"]["index"] and a["part"] == part]


def _tower_roof(h):
    """塔块屋脊：返回 (檐口高, 屋脊高)——都含 dz。"""
    eave = h["spec"]["eave_h"] + h["dz"]
    return eave, eave + h["m"]["rise"]


def lantern_site(h, style, anchors=()):
    """塔顶灯亭的实做坐标（骑屋脊、以塔块中心为心）。"""
    if h["blk"].get("role") != "tower":
        return None, "灯亭只挂塔块（role=tower）"
    sp = h["spec"]
    if sp["roof"] != "eave":
        return None, "塔顶不是檐口朝街的双坡顶，灯亭没有屋脊可落"
    if style is not None and style not in LANTERN_STYLES:
        return None, style_error(style, LANTERN_STYLES, "灯亭样式")
    size = min(sp["W"], sp["D"]) * LANTERN_FRAC
    _eave, ridge = _tower_roof(h)
    half = sp["D"] / 2.0 + sp["overhang"]
    z_face = ridge - h["m"]["rise"] * (size / 2.0) / half       # 前脸处的屋面高
    z_sky = r1(ridge + (size / 2.0) * math.tan(VIEW_TILT) + SKY_MARGIN)
    z_deck = r1(z_sky + LANTERN_OPEN)
    return dict(px=h["dx"], y=h["dy"], size=r1(size), style=style or "colonnade",
                wide=bool(_same_tower(anchors, h, "bell")),
                z_foot=r1(z_face - FOOT_EMBED), z_sky=z_sky, z_deck=z_deck,
                z_cap=r1(z_deck + ENTABLATURE), mat="white_stone"), ""


def _lantern_of(h, anchors):
    """同一座塔上的灯亭实做坐标（挂点表里有灯亭才算；取不到返回 None）。"""
    lan = None
    for a in _same_tower(anchors, h, "lantern"):
        lan, _note = lantern_site(h, a.get("style"), anchors)
    return lan


def dome_site(h, style, anchors):
    """塔顶帽的实做坐标：有灯亭扣在灯亭檐口板上，没灯亭自己坐在屋脊上。"""
    if h["blk"].get("role") != "tower":
        return None, "顶帽只挂塔块（role=tower）"
    if style is not None and style not in DOME_STYLES:
        return None, style_error(style, DOME_STYLES, "顶帽样式")
    style = style or "dome"
    lan = _lantern_of(h, anchors)
    if lan is not None:
        r, z_base = (lan["size"] + 12.0) / 2.0, lan["z_cap"]
    else:
        r = min(h["spec"]["W"], h["spec"]["D"]) * 0.30
        z_base = _tower_roof(h)[1] + 2.0 * r * math.tan(VIEW_TILT) + SKY_MARGIN
    flagged = bool(_same_tower(anchors, h, "flag"))
    finial = 6.0 if (flagged and style != "dome") else FINIAL_H[style]
    height = r * DOME_RATIO[style]
    return dict(px=h["dx"], y=h["dy"], r=r1(r), style=style, z_base=r1(z_base),
                h=r1(height), z_apex=r1(z_base + height + finial), flagged=flagged,
                mat=h["m"]["roof"]), ""


def stack_top(h, anchors):
    """塔顶件的顶（含 dz）：有顶帽取顶帽顶尖，没有取灯亭檐口顶，都没有返回 None。"""
    for a in _same_tower(anchors, h, "dome"):
        site, _note = dome_site(h, a.get("style"), anchors)
        if site is not None:
            return site["z_apex"]
    lan = _lantern_of(h, anchors)
    return None if lan is None else lan["z_cap"]


def clock_site(h):
    """钟面的实做坐标：塔身顶层正面、以挂点开间的窗位为心。"""
    if h["blk"].get("role") != "tower":
        return None, "钟面只挂塔块（role=tower）"
    sp = h["spec"]
    y = sp["y_face"][-1] + h["dy"]
    z_lo = sp["floor_z"][-2] + h["dz"]                # 顶层地面（floor_z 末项是檐口）
    z_hi = sp["eave_h"] + h["dz"] - 2.0
    r = min(CLOCK_R, (sp["W"] / 2.0 - QUOIN_ZONE - 14.0) / 1.14)
    return dict(px=r1(h["dx"]), y=r1(y), z_disc=r1((z_lo + z_hi) / 2.0), r=r1(r),
                z_lo=r1(z_lo), z_hi=r1(z_hi), mat=h["m"]["walls"], trim="white_stone"), ""


def clock_panel(win, z_disc, r, z_hi, margin=PANEL_MARGIN):
    """钟面牌的矩形（x 相对窗心、z 绝对）：以钟心 (0, z_disc) 居中，整面盖住这扇窗连同
    券石（拱脚外 9.5）与窗台唇（10）。`win` = `buildings.win_rect` 给的窗（z0 含所在层地面）。"""
    ext = max(win.get("trim", 0.0), 9.5) + 1.0
    half = max(r * 1.14 + 14.0, win["ow"] / 2.0 + ext + margin)
    hh = max(r * 1.14 + 14.0, z_disc - (win["z0"] - 10.0 - margin),
             win["z0"] + win["oh"] + win.get("head", 0.0) + 10.5 + margin - z_disc)
    return {"x0": -half, "x1": half, "z0": z_disc - hh, "z1": min(z_disc + hh, z_hi)}


def bell_site(h, anchors):
    """钟的实做坐标：挂在同一座塔的灯亭里。"""
    if h["blk"].get("role") != "tower":
        return None, "钟只挂塔块（role=tower）"
    lan = _lantern_of(h, anchors)
    if lan is None:
        return None, "钟挂在灯亭里，这块塔没有灯亭"
    r = min(BELL_R_MAX, lan["size"] * 0.15)
    return dict(px=h["dx"], y=r1(h["dy"] - lan["size"] / 4.0), z_hang=r1(lan["z_deck"] + 4.0),
                r=r1(r), lip=r1(lan["z_deck"] + 4.0 - 15.0 - 2.6 * r - 8.0), mat="bronze"), ""


# ---------------------------------------------------------------------------
# 几何（要 bpy：`buildings` 在函数里导入；坐标一律照实做表）
# ---------------------------------------------------------------------------


def draw_lantern(b, s):
    """塔顶灯亭（`s` = `lantern_site` 的返回值经实做表）。"""
    import buildings as B
    x, y, size, style, mat = s["px"], s["y"], s["size"], s["style"], s["mat"]
    zf, zd = s["z_foot"], s["z_deck"]
    hgt = zd - zf
    # 四角柱
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((PIER, PIER, hgt), (x + sx * (size / 2.0 - PIER / 2.0),
                                             y + sy * (size / 2.0 - PIER / 2.0)),
                         zf, mat, bevel=B.BEV_MID)
    # 前后脸 + 两侧的中柱（挂钟的灯亭前脸不立中柱，见 lantern_site）
    wide = bool(s.get("wide"))
    for sy in (-1.0, 1.0):
        if not wide:
            b.box_bottom((COL, COL, hgt), (x, y + sy * (size / 2.0 - COL / 2.0)), zf, mat)
        b.box_bottom((COL, COL, hgt), (x + sy * (size / 2.0 - COL / 2.0), y), zf, mat)
    if style != "colonnade":
        # 拱头板：每块板各带一个真拱洞（arch_wall1 单洞才出平滑拱腹），拱顶压在檐枋下；
        # 宽拱 = 角柱之间一整块，否则每个半边一块（中间是中柱）
        profile = "round" if style == "arcade" else "point"
        hw = size - 2.0 * PIER if wide else size / 2.0 - PIER - COL / 2.0
        ow = hw - 8.0                            # 两侧各留 4 的券脚
        head = ow / 2.0 if profile == "round" else ow * POINT_RISE
        z_sp = zd - 14.0 - head - 2.0            # 拱脚线
        plates = [(x, hw)] if wide else [
            (x + sx * (COL / 2.0 + hw / 2.0), hw) for sx in (-1.0, 1.0)]
        for sy in (-1.0, 1.0):
            yf = y + sy * size / 2.0
            for xc, w in plates:
                B.arch_wall1(b, w, zd - (z_sp - 6.0), 8.0, mat, xc, yf - sy * 4.0, z_sp - 6.0,
                             ow=ow, z0=z_sp - 6.0, z1=z_sp, head=head, profile=profile,
                             steps=12)
            # 拱脚托带：压住拱头板下端的券脚条
            b.box_bottom((size - 2.0 * PIER + 4.0, 7.0, 8.0), (x, yf - sy * 3.0),
                         z_sp - 4.0, mat, bevel=B.BEV_MID)
    # 檐部：檐枋 + 檐口板
    b.box_bottom((size + 12.0, size + 12.0, 14.0), (x, y), zd, mat, bevel=B.BEV_BIG)
    b.box_bottom((size + 2.0 * CORNICE_OVER, size + 2.0 * CORNICE_OVER, 8.0), (x, y),
                 zd + 14.0, mat, bevel=B.BEV_BIG)


def draw_dome(b, s):
    """塔顶帽（`s` = `dome_site` 的返回值经实做表）。"""
    import buildings as B
    x, y, r, z, style = s["px"], s["y"], s["r"], s["z_base"], s["style"]
    if style == "dome":
        # 圆顶自带铜顶针；旗杆从顶针上立起（领口由顶针的球给）
        B.dome_cap(b, x, y, z, r, s["h"], s["mat"], segments=20, drum=0.0,
                   drum_mat="white_stone", finial_h=24.0)
        return
    B.cone_roof(b, x, y, z, r, s["h"], s["mat"], segments=8)
    if s["flagged"]:
        b.cylinder((x, y, z + s["h"] + 2.0), 7.0, 8.0, "bronze", segments=8)   # 旗杆领口
    else:
        # 十字顶尖（教堂）：立杆 + 横臂
        b.cylinder((x, y, z + s["h"] + 6.0), 2.6, 18.0, "iron", segments=8)
        b.box_bottom((22.0, 3.0, 3.0), (x, y), z + s["h"] + 22.0, "iron")


def top_window(h, s):
    """塔身顶层那扇窗的窗矩形（`buildings.win_rect`，给钟面牌定量）。窗台的所在层地面取
    实做表的 `z_lo`（顶层地面 + dz，组合坐标）——跟钟心同一坐标系，牌才罩得住这扇窗。"""
    import buildings as B
    sp, m = h["spec"], h["m"]
    return B.win_rect(m["win_upper"], bay_w=sp["W"] / sp["bays"], floor_z=s["z_lo"],
                      w_scale=m["upper_win_scale"])


def draw_clock(b, s, h):
    """钟面牌 + 钟面（`s` = `clock_site` 的返回值经实做表；`h` = 宿主塔块，读顶层窗位）。"""
    import buildings as B
    x, yw = s["px"], s["y"]
    p = clock_panel(top_window(h, s), s["z_disc"], s["r"], s["z_hi"])
    x0, x1, z0, z1 = x + p["x0"], x + p["x1"], p["z0"], p["z1"]
    w, hh = x1 - x0, z1 - z0
    # 墙料芯：前皮探出墙皮 12——整面盖住这层的窗（窗框 / 窗台唇 / 券石都只探出墙皮 4~5），后埋 2
    b.box_bottom((w - 16.0, 14.0, hh - 16.0), ((x0 + x1) / 2.0, yw - 5.0), z0 + 8.0, s["mat"])
    # 白石框条（上 / 下 / 左 / 右，宽 8）：前探 16，芯凹进框面 4——框是一圈条不是整块板，
    # 整块板会把芯整个封在后面
    for bx, bz, bw, bh in ((x0, z1 - 8.0, w, 8.0), (x0, z0, w, 8.0),
                           (x0, z0 + 8.0, 8.0, hh - 16.0), (x1 - 8.0, z0 + 8.0, 8.0, hh - 16.0)):
        b.box_bottom((bw, 18.0, bh), (bx + bw / 2.0, yw - 7.0), bz, s["trim"], bevel=B.BEV_SMALL)
    B.clock_face(b, x, yw - 8.0, s["z_disc"], s["r"], ring="white_stone", face="plaster",
                 trim="bronze")


def draw_bell(b, s):
    """灯亭里的钟（`s` = `bell_site` 的返回值经实做表）。"""
    import buildings as B
    B.bell(b, s["px"], s["y"], s["z_hang"], r=s["r"], mat=s["mat"])


def draw(part, b, s, h=None):
    """按部件名落笔（`attach.attach_parts` 调）：`s` = 实做表那一项，`h` = 宿主块事实。"""
    if part == "clock":
        return draw_clock(b, s, h)
    {"lantern": draw_lantern, "dome": draw_dome, "bell": draw_bell}[part](b, s)
