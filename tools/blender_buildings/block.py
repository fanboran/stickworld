# -*- coding: utf-8 -*-
"""block.py —— 块生成器：带首层逐开间开口的参数化长方体，`build_block(spec, m, t)`。

由 `shells.py` 的 `assemble_shell` 主体抽出（`docs/技术/架构/建筑管线/块组合装配器.md`
§2.1「块」、§三、§六「代码落点」）。单块壳体卡 = 只有一个块的组合；组合器后续在本函数
之上接「多块摆放」（逐块出几何、按摆放表平移），所以这里只认「块」——卡名规则、宽度档表、
烘焙矩阵都不进来，留在 `shells.py`。

本文件不 import `shells`（`shells` 要 import 本文件，反向再 import 就成环）：材质行 `m`
（`SHELL_MATERIALS` 的一行）与宽度档行 `t`（`SHELL_TIERS` 的一行）由调用方传入。
层高、进深、起坡、层数上限、窗形、墙与屋顶做法全从 `m` 取——材质表仍是唯一真相源，
这里不另存第二份。

块体（勒脚 / 木骨 / 隅石 / 上层 / 屋顶 / 烟囱）在本文件；首层逐开间开口的排洞与开口件
几何在 `block_openings.py`（开口子域，新开口种类往后都加在那边）。

块 spec 的字段
    name         str   对象名（`Builder` 名 = Blender 对象名 / 网格名）
    material     str   thatch / wood / stone / brick；只用来判别门框料、铁件、烟囱砖与
                       「给不给烟囱」，数值一律走 `m`
    width_cells  int   块宽（格）；像素宽 W = width_cells × CELL
    bays         int   开间数
    storeys      int   层数（1 ~ `len(m["storeys"])`）
    ground       list  首层逐开间开口，长度 = `bays`；元素 door / win / forge / gate /
                       stall / blank，各自的几何见 `block_openings.py` 头注
    upper        str   `per_bay`（每开间一窗）/ `alternate`（隔间开窗，石砌）
    roof         str   目前只做出一种，写作 `gable`：双坡、屋脊沿街（临街看到整面前坡，
                       山墙在两侧）。按装配器设计 §2.1 的词表这种叫 eave；改名与
                       gable（山墙朝街）/ shed（单坡）由组合施工批次接
    role         str   目前只有 `main`（主导块）；`wing / annex / porch / tower` 由后续批次接

四种整面开口 → 逐开间列表（`shells.assemble_shell` 按此拼好传进来，几何逐一对应）
    door_win    ["door"] + ["win"] * (bays - 1)               门固定 0 号开间，其余各一窗
    door_forge  ["door"] + ["win"] * (bays - 2) + ["forge"]    炉口占最后一开间，该间不布窗
    gate        ["blank"] + ["gate"] + ["blank"]               大门居中
    open_stall  ["stall"] * bays                                整面敞口

开间宽为什么用浮点
    开间宽（像素）= W / bays，不取整。w20 档是 3 开间除不尽（640 / 3），一取整开间中心与
    窗宽就挪——窗宽按开间宽的比例收窄（`win_rect(bay_w=…)`），整面窗都跟着变。

绘制顺序为什么不能动
    `Builder` 的材质槽按材质**首次出现**的先后排（`_slot`），网格面也按调用先后进 bmesh。
    挪动任何一次绘制的先后，轻则材质槽换序、面序变，重则共面重叠面的遮挡关系变——卡就
    不逐像素一致了。所以下面每一段都照抽出前 `assemble_shell` 的次序落笔；首层开口件
    分「立墙前 / 立墙后」两段，洞口表固定「门 → 大门 → 炉口 → 窗」（详见
    `block_openings.py` 头注）。
"""

import buildings as B
from block_openings import (check_ground, ground_layout, ground_post, ground_pre,
                            stall_front, window_row)

CELL = B.CELL

#: 上层布窗方式
UPPER_MODES = ("per_bay", "alternate")


def _footing(b, W, D, h, mat, gaps=()):
    """石勒脚：贴地深色石带（不是灰白台基平台）。

    HD-2D 烘卡端关了 `buildings.plinth()`（创始人：地面灰白台基别烘进卡），
    但木/石/砖族的外观识别需要"石勒脚"——这里用**深色石带 + 小外扩**直接砌，
    不依赖 PLINTH_ENABLED，也不会读成悬浮台基。

    `gaps` = 门口 / 大门口的 (x0, x1) 让位段（给踏步留口）；空 = 整圈不断。
    """
    if h <= 0.0:
        return
    lip = 5.0
    if not gaps:
        b.box_bottom((W + 2.0 * lip, D + 2.0 * lip, h), (0.0, 0.0), 0.0, mat,
                     bevel=B.BEV_BIG)
        return
    for (x0, x1) in B._solid_segments((-W / 2.0 - lip, W / 2.0 + lip), list(gaps)):
        b.box_bottom((x1 - x0, D + 2.0 * lip, h), ((x0 + x1) / 2.0, 0.0), 0.0,
                     mat, bevel=B.BEV_BIG)


def _belt(b, W, D, z, mat):
    """层间腰线：一整套外扩压条（正面/背面/两侧都能读到）。"""
    b.box_bottom((W + 10.0, D + 10.0, 14.0), (0.0, 0.0), z - 14.0, mat,
                 bevel=B.BEV_BIG)


def _bay_rails(b, W, bays, wins, y_face, post=16.0):
    """窗顶横楣贯通到所在开间两侧柱子的内皮（只画有窗的开间）。

    单扇窗自带的木楣只比洞口宽一点，两头悬在灰泥上像一片帽檐；接到柱子上才读得出
    木骨架的「梁」。柱位公式与 `timber_frame` 的竖柱同一条，别各算各的。"""
    n = bays + 1
    xs = [-W / 2.0 + post / 2.0 + (W - post) * i / float(n - 1) for i in range(n)]
    for w in wins:
        for i in range(n - 1):
            if xs[i] - 1.0 <= w["cx"] <= xs[i + 1] + 1.0:
                B._seg(b, "X", (0.0, y_face), -1.0, xs[i] + post / 2.0,
                       xs[i + 1] - post / 2.0, -3.0, 5.0, w["z1"] - 2.0, w["z1"] + 8.0,
                       "timber", bevel=B.BEV_MID)
                break


def _upper_storey(b, m, W, D, z, h, wins, y_face, y_center, depth, bays):
    """上层：整层墙体（真洞）+ 木骨（木/茅草族）；石/砖不做木骨。

    墙面材质取 `walls_upper`（没给就沿用 `walls`）：木族底层横木板、上层抹灰木骨。"""
    B.wall_panel(b, W, h, depth, m.get("walls_upper") or m["walls"], 0.0, y_center, z,
                 openings=B.win_holes(wins))
    if m["frame"]:
        B.timber_frame(b, W, h, m["frame"], (0.0, y_face), z, depth=7.0,
                       post=16.0, top_band=16.0, bays=bays, braces=True, side_braces=True,
                       openings=[(w["cx"], w["ow"]) for w in wins])
        _bay_rails(b, W, bays, wins, y_face, post=16.0)
    for w in wins:
        B.put_window(b, w, w["cx"], y_face, frame_mat=m["win_frame"])


def _check(spec, m, bays, ground):
    """块的入参自检：不支持的取值直接报错，不静默降级成别的块。

    首层开口列表的规矩（长度 / 种类 / 敞口全有全无 / 大门居中）在 `check_ground`。"""
    check_ground(ground, bays)
    if spec.get("roof") != "gable":
        raise ValueError("块生成器目前只支持 gable 屋顶，收到 %s" % spec.get("roof"))
    if spec.get("role") != "main":
        raise ValueError("块生成器目前只支持 main 块，收到 %s" % spec.get("role"))
    if spec.get("upper") not in UPPER_MODES:
        raise ValueError("未知上层布窗方式: %s" % spec.get("upper"))
    floors = int(spec["storeys"])
    if floors < 1 or floors > len(m["storeys"]):
        raise ValueError("层数超出材质表给的层高段数（1~%d），收到 %d"
                         % (len(m["storeys"]), floors))


def build_block(spec, m, t):
    """块生成器：块 spec + 材质行 + 宽度档行 → (object, block_spec)。字段见模块头注。

    返回的 `block_spec` 是**实做出来的块事实**（像素）——卡规格、部件挂点、组合器写
    cards.json 都读它，不各自再算一遍：
        W / D / depth / jetty           像素宽 / 首层进深 / 顶层进深 / 外挑
        plinth_h / storey_h / eave_h    勒脚高 / 逐层净高 / 檐口高
        overhang                        出檐
        floor_z / y_face                逐层地面高 / 逐层前墙外皮 y（竖向拼接裁段用）
        door_w                          门宽（宽度档给）
        openings / windows              首层非窗开口 `[(kind, x, w, z0, z1)]` / 首层窗 dict
        chimney_x / chimney_y / chimney_w  烟囱位置（无烟囱则 x、y 为 None）
    """
    material = spec["material"]
    bays = int(spec["bays"])
    ground = list(spec["ground"])
    _check(spec, m, bays, ground)
    floors = int(spec["storeys"])

    W = int(spec["width_cells"]) * CELL
    D = t["D"]
    wt = m["wt"]
    plinth_h = m["footing_h"]
    storeys = list(m["storeys"][:floors])
    eave = plinth_h + sum(storeys)
    over = B.eave_over(W)
    door_w = t["door_w"]
    jt = m["jetty"]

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
    B.contact_shadow(b, W, D + jt, spread=30.0)
    g = ground_layout(m, W, bays, plinth_h, door_w, ground)
    ground_pre(b, W, plinth_h, door_w, g["items"], yf0)

    # ---- 地面层
    if g["stall"]:
        stall_front(b, m, W, D, wt, bays, storeys[0], plinth_h, yf0)
    else:
        B.room_shell(b, W, D, plinth_h, storeys[0], wt, m["walls"],
                     front_openings=g["holes"])
        ground_post(b, m, material, door_w, g["items"], g["wins"], yf0)

    # ---- 地面层木骨（木/茅草）；石/砖只做石活
    if m["frame"] and not g["stall"]:
        B.timber_frame(b, W, storeys[0], m["frame"], (0.0, yf0), plinth_h,
                       depth=7.0, post=15.0, top_band=18.0, bays=bays,
                       braces=True, side_braces=True, openings=g["frame"])
        _bay_rails(b, W, bays, g["wins"], yf0, post=15.0)
    if m["quoins"]:
        B.quoins(b, W - 2.0 * wt, D, max(0.0, eave - plinth_h - 6.0),
                 m["quoins"], 0.0, yf0 + wt / 2.0, plinth_h + 4.0,
                 size=22.0, step=46.0, front=True, sides=True)
    if m["footing"]:
        _footing(b, W, D, plinth_h, m["footing"], gaps=g["gaps"])

    # ---- 上层（逐层外挑只给 wood；石/砖 flush）；布窗方式跟 spec["upper"]
    alternate = spec["upper"] == "alternate"
    for i in range(1, floors):
        z = zs[i]
        h = storeys[i]
        wins = window_row(m, W, bays, z, ground=False, alternate=alternate)
        _upper_storey(b, m, W, D, z, h, wins, y_face[i], y_center[i],
                      depth[i], bays)
        if m["belt"] == "timber":
            b.box_bottom((W + 8.0, depth[i] + 8.0, 14.0), (0.0, y_center[i]),
                         z - 14.0, "timber", bevel=B.BEV_BIG)
        elif m["belt"]:
            _belt(b, W, depth[i], z, m["belt"])
        if jt > 0.0:
            nbr = 5
            for k in range(nbr):
                px = -W / 2.0 + 14.0 + (W - 28.0) * k / float(nbr - 1)
                b.box_bottom((14.0, 18.0, 14.0), (px, y_face[i] + 9.0),
                             z - 14.0, "timber")

    # ---- 屋顶（spec["roof"] 目前只认 gable，其余在 _check 已拦）
    top_i = floors - 1
    roof_depth = depth[top_i]
    yc = y_center[top_i]
    yf_top = y_face[top_i]
    B.roof_gable(b, W, roof_depth, m["rise"], over, m["roof"], z=eave,
                 thickness=m["roof_thickness"], mat_under="wood_dark",
                 cap_size=m["roof_cap"], board_h=m["roof_board"],
                 eave_ao=(not g["stall"] or floors > 1),
                 ao_faces=(yf_top, D / 2.0), y=yc)
    gable_w = B.win_rect(B.WIN_GABLE, bay_w=roof_depth * 0.5, floor_z=eave)
    gable_w["u"] = -roof_depth * 0.14
    # 山墙与顶层同一面墙（木族的山墙是抹灰木骨，不是底层的木板）
    B.gable_infill(b, W, roof_depth, m["rise"], m.get("walls_upper") or m["walls"], z=eave,
                   thickness=14.0, y=yc,
                   hole=(gable_w["u"], gable_w["ow"], gable_w["z0"],
                         gable_w["z1"]))
    if m["frame"]:
        for sx in (-1.0, 1.0):
            B.gable_timber(b, roof_depth, m["rise"], m["frame"],
                           (sx * (W / 2.0), yc), eave, axis="Y", face_dir=sx,
                           thick=11.0)
    for sx in (-1.0, 1.0):
        B.put_window(b, gable_w, gable_w["u"], sx * (W / 2.0), axis="Y",
                     face_dir=sx, frame_mat=m["win_frame"])

    # ---- 烟囱（有炉口必有，落在炉体后方；木/石/砖的其余开口给一座；茅草无炉口不设）
    ch_x = ch_y = None
    ch_w = 30.0
    forge = next((it for it in g["items"] if it[0] == "forge"), None)
    if forge is not None:
        ch_x = forge[1]
        # 烟囱落在炉体**后方**（yf0+92）：不挡炉口视线，只在屋面以上露出
        ch_y = yf0 + 92.0
        ch_foot = 0.0
    elif material in ("wood", "stone", "brick"):
        # 烟囱立在屋面**里侧**（顶层前墙之后、前坡靠前的位置），柱身从地面砌起、藏在楼体里，
        # 只从屋面上露出来。不许贴前脸：贴前脸会读成立面上的一根壁柱，还会挡窗。
        # 取前坡约 1/4 进深处——再靠屋脊，露在屋面以上的高度就不够了。
        ch_x = -W * 0.22
        ch_w = 30.0
        ch_y = yf_top + roof_depth * 0.24
        ch_foot = 0.0
    if ch_x is not None:
        # 柱顶压到屋脊之下（不抬剪影），但要比所在处的屋面高出足够的可见段
        ch_top = eave + m["rise"] - 4.0
        ch_roof = B.gable_roof_z(eave, m["rise"], roof_depth / 2.0 + over,
                                 ch_y, y_ridge=yc)
        B.chimney(b, ch_w, 28.0, ch_top,
                  "brick" if material in ("wood", "stone", "brick")
                  else "stone_dark",
                  ch_x, ch_y, foot=ch_foot, cap_mat="white_stone", cap=12.0,
                  roof=ch_roof)

    block_spec = {
        "W": W, "D": D, "depth": depth[top_i], "jetty": jt,
        "plinth_h": plinth_h, "storey_h": storeys, "eave_h": eave, "overhang": over,
        "floor_z": zs, "y_face": y_face, "door_w": door_w,
        "openings": g["items"], "windows": g["wins"],
        "chimney_x": ch_x, "chimney_y": ch_y, "chimney_w": ch_w,
    }
    return b.to_object(), block_spec
