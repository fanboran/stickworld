# -*- coding: utf-8 -*-
"""shells.py —— 材质族壳体装配器（正交模型：壳体 = 材质 × 宽度 × 层数 × 开口）。

只新增，不改 `buildings.py` 的既有装配器/参数表。壳体卡是外观层的唯一新口径：
功能 def（house/smithy/warehouse…）不再各自画外观，而是由 L2 数据层映射到
"某材质 × 某宽度 × 某层数 × 某开口"的壳体卡（见
`docs/技术/架构/建筑管线/建筑外观与建材正交设计.md` §一/§五）。

四族材质的外观识别（同宽并排必须一眼可辨）：
* thatch 茅草：无石勒脚、做旧抹灰编壁 + 木柱木骨、低平茅草顶；只允许 1 层。
* wood 木板：深色石勒脚 + 底层横向木板；上层抹灰填充的露明木骨、前挑（jetty）、木瓦顶。
* stone 石：厚墙（wt 28）+ 白石隅石/腰线、窄窗、石板顶；层数 2~4。
* brick 砖：红砖墙 + 白石腰线/隅石、陶瓦顶；层数 2~5。

开口变体（模块需求驱动，见设计 §四）：
* door_win   门 + 窗（住所/行政/科研/酒馆/宗教）
* door_forge 门 + 炉口 + 烟囱（锻造）
* open_stall 敞口店面 + 柜台（市集）
* gate       宽大门（仓储/军事）

跑法（只装配打印规格，不渲染）::

    blender -b --factory-startup -P tools/blender_buildings/shells.py

烘卡入口在 `stick-world/tests/dev/proto_25d/blender_proto.py`（BAKE_SHELLS=1）。
"""

import buildings as B

CELL = B.CELL
DOOR_H = B.DOOR_H
DOOR_SILL = B.DOOR_SILL

#: 墙体/屋顶/木骨按材质族取值。`storeys` 是逐层净高（从地面层起），层数变体取前 n 段。
#: `build_materials` 是建造消耗（设计 §二 的提案基准，静态按材质；L2/经济侧按层数校准）。
SHELL_MATERIALS = {
    "thatch": dict(
        max_floors=1, min_floors=1,
        walls="plaster_old", roof="thatch", frame="timber",
        win_frame="timber", win_layout="single",
        footing=None, footing_h=0.0, wt=16.0,
        storeys=(205.0,), rise=96.0,
        win_ground="cottage_square", win_upper="cottage_square",
        win_scale=1.0, upper_win_scale=1.0,
        quoins=None, belt=None, jetty=0.0,
        # 墙 = 做旧抹灰的编壁（木骨间填灰泥）：与草顶拉开明度，整栋不再读成一只草筐
        walls_upper="plaster_old",
        roof_thickness=18.0, roof_cap=(34.0, 14.0), roof_board=10.0,
        build_materials={"timber": 8, "thatch": 6},
        desc="木柱+编笆 / 茅草顶",
    ),
    "wood": dict(
        max_floors=3, min_floors=1,
        walls="plank_wall", roof="shingle", frame="timber",
        win_frame="timber", win_layout="single",
        footing="stone_dark", footing_h=16.0, wt=20.0,
        storeys=(205.0, 200.0, 200.0), rise=112.0,
        win_ground="town_cross", win_upper="town_cross",
        win_scale=1.0, upper_win_scale=1.0,
        quoins=None, belt="timber", jetty=8.0,
        # 上层 = 抹灰填充的露明木骨（挑台）：底层横木板留住「木纹」，上层靠明暗骨架出木构味
        walls_upper="plaster",
        roof_thickness=14.0, roof_cap=(30.0, 14.0), roof_board=9.0,
        build_materials={"plank": 8, "stone": 2, "nail": 1},
        desc="木板墙+石勒脚 / 木瓦顶",
    ),
    "stone": dict(
        max_floors=4, min_floors=2,
        walls="stone", roof="slate", frame=None,
        # 窗框用细白石：与灰石墙同料的框在成图里和墙分不开，读不出窗洞的边
        win_frame="white_stone", win_layout="stone",
        footing="stone_dark", footing_h=22.0, wt=28.0,
        storeys=(215.0, 205.0, 205.0, 205.0), rise=110.0,
        win_ground="stone_arch", win_upper="stone_arch",
        win_scale=0.95, upper_win_scale=0.9,
        quoins="white_stone", belt="white_stone", jetty=0.0,
        roof_thickness=14.0, roof_cap=(28.0, 12.0), roof_board=8.0,
        build_materials={"stone": 10, "lime": 2},
        desc="石墙+灰浆 / 石板顶",
    ),
    "brick": dict(
        max_floors=5, min_floors=2,
        walls="brick", roof="tile", frame=None,
        win_frame="timber", win_layout="single",
        footing="stone_dark", footing_h=20.0, wt=24.0,
        storeys=(220.0, 205.0, 205.0, 205.0, 205.0), rise=118.0,
        win_ground="brick_arch", win_upper="brick_arch",
        win_scale=1.0, upper_win_scale=0.95,
        quoins="white_stone", belt="white_stone", jetty=0.0,
        roof_thickness=15.0, roof_cap=(30.0, 15.0), roof_board=9.0,
        build_materials={"brick": 10, "tile": 4, "lime": 2},
        desc="红砖墙+白石腰线 / 陶瓦顶",
    ),
}

#: 壳体宽度档：D = 进深、door_w = 门宽、bays = 开间数（与 buildings.py 的尺度口径一致）。
SHELL_TIERS = {
    12: dict(D=192.0, door_w=52.0, bays=2),   # 5.0 米：2 开间 × 6 格
    16: dict(D=208.0, door_w=52.0, bays=2),   # 6.7 米：2 开间 × 8 格
    18: dict(D=224.0, door_w=56.0, bays=3),   # 7.6 米：3 开间 × 6 格
    20: dict(D=224.0, door_w=56.0, bays=3),   # 8.4 米：3 开间
    24: dict(D=240.0, door_w=56.0, bays=3),   # 10.1 米：3 开间 × 8 格
}

OPENINGS = ("door_win", "door_forge", "open_stall", "gate")
DEFAULT_OPENING = "door_win"


def shell_name(material, floors, width_cells, opening=DEFAULT_OPENING):
    """壳体卡名：`shell_<material>_f<floors>_w<width>[_<opening>]`。"""
    base = "shell_%s_f%d_w%d" % (material, int(floors), int(width_cells))
    return base if opening == DEFAULT_OPENING else base + "_" + opening


def _footing(b, W, D, h, mat, gap=None):
    """石勒脚：贴地深色石带（不是灰白台基平台）。

    HD-2D 烘卡端关了 `buildings.plinth()`（创始人：地面灰白台基别烘进卡），
    但木/石/砖族的外观识别需要"石勒脚"——这里用**深色石带 + 小外扩**直接砌，
    不依赖 PLINTH_ENABLED，也不会读成悬浮台基。
    """
    if h <= 0.0:
        return
    lip = 5.0
    if gap is None:
        b.box_bottom((W + 2.0 * lip, D + 2.0 * lip, h), (0.0, 0.0), 0.0, mat,
                     bevel=B.BEV_BIG)
        return
    for (x0, x1) in B._solid_segments((-W / 2.0 - lip, W / 2.0 + lip), [gap]):
        b.box_bottom((x1 - x0, D + 2.0 * lip, h), ((x0 + x1) / 2.0, 0.0), 0.0,
                     mat, bevel=B.BEV_BIG)


def _belt(b, W, D, z, mat):
    """层间腰线：一整套外扩压条（正面/背面/两侧都能读到）。"""
    b.box_bottom((W + 10.0, D + 10.0, 14.0), (0.0, 0.0), z - 14.0, mat,
                 bevel=B.BEV_BIG)


def _window_row(m, W, bays, floor_z, ground=False, door_w=None, door_bay=0):
    """按材质构造语言布窗（19 §5.4「材质不共享窗位」）。

    * thatch：乡舍小方窗（2×2），一开间一扇；
    * wood：城镇住宅十字窗（2×3，瘦高），一开间一扇、逐层齐；
    * stone：石砌圆拱窗，上层隔一间开窗（窗位疏、与木/砖不同）；
    * brick：砖砌弧拱 + 横楣，一开间一扇。
    """
    cs = B.bay_centers(W, bays)
    bw = W / float(bays)
    wins = []
    for i, cx in enumerate(cs):
        if ground and door_w is not None and i == door_bay:
            continue
        if m["win_layout"] == "stone" and not ground and i % 2 == 1:
            continue
        kind = m["win_ground"] if ground else m["win_upper"]
        scale = m["win_scale"] if ground else m["upper_win_scale"]
        w = B.win_rect(kind, bay_w=bw, floor_z=floor_z, w_scale=scale)
        w["cx"] = cx
        wins.append(w)
    return wins


def _ground_front(b, m, W, D, plinth_h, door_w, bays, opening, yf):
    """地面前墙开口与门/窗/炉口/大门几何；返回 (front_openings, extra, wins)。"""
    extra = {}
    if opening == "open_stall":
        return [], extra, []
    if opening == "gate":
        gw = max(110.0, min(W * 0.58, 168.0))
        z1 = DOOR_SILL + DOOR_H + 20.0
        front = [(0.0, gw, DOOR_SILL, z1)]
        # 每扇门 ≥45、≤60（§8.3）：宽门拆 2~3 扇，中缝加立柱
        n_leaf = 2 if gw <= 128.0 else 3
        leaf = (gw - 4.0 * (n_leaf - 1)) / float(n_leaf)
        for k in range(n_leaf):
            lx = -gw / 2.0 + leaf / 2.0 + (leaf + 4.0) * k
            B.door(b, h=DOOR_H + 20.0, w=leaf, mat="wood_door",
                   x=lx, y=yf - 6.0, z=DOOR_SILL, frame_mat="iron",
                   frame=9.0, planks=4, iron=True)
            if k < n_leaf - 1:
                b.box_bottom((4.0, 10.0, DOOR_H + 20.0),
                             (lx + leaf / 2.0 + 2.0, yf - 6.0), DOOR_SILL,
                             "timber")
        b.box_bottom((gw + 26.0, 14.0, 18.0), (0.0, yf - 4.0), z1,
                     "stone_dark", bevel=B.BEV_BIG)
        B.step_stone(b, w=gw + 40.0, depth=30.0, h=10.0, x=0.0, y=yf - 22.0)
        extra["gate_w"] = gw
        return front, extra, []
    # door_win / door_forge：门固定落 0 号开间；炉口占最后一开间（该开间不布窗）
    cs = B.bay_centers(W, bays)
    dx = cs[0]
    wins = _window_row(m, W, bays, plinth_h, ground=True, door_w=door_w,
                       door_bay=0)
    front = [(dx, door_w, DOOR_SILL, DOOR_SILL + DOOR_H)] + B.win_holes(wins)
    B.step_stone(b, w=door_w + 32.0, depth=26.0, h=10.0, x=dx, y=yf - 18.0)
    if opening == "door_forge":
        wins = wins[:-1] if len(wins) > 1 else []
        front = [(dx, door_w, DOOR_SILL, DOOR_SILL + DOOR_H)]
        fx = cs[-1]
        fw = min(86.0, W * 0.36)
        fz0 = plinth_h + 26.0
        fz1 = fz0 + 104.0
        front.append((fx, fw, fz0, fz1))
        front += B.win_holes(wins)
        extra.update(forge_x=fx, forge_w=fw, forge_z0=fz0, forge_z1=fz1)
        # 炉体（火光从炉口可见；不再叠实心暗腔块，避免挡火）
        B.forge(b, x=fx, y=yf + 58.0, z=plinth_h, w=min(64.0, fw * 0.82),
                d=44.0, body_h=62.0, flue_h=40.0)
        # 炉口石槛/过梁
        b.box_bottom((fw + 18.0, 12.0, 10.0), (fx, yf - 3.0), fz0 - 10.0,
                     "stone_dark", bevel=B.BEV_MID)
        b.box_bottom((fw + 22.0, 14.0, 14.0), (fx, yf - 3.0), fz1,
                     "stone_dark", bevel=B.BEV_MID)
    return front, extra, wins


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


def assemble_shell(material="thatch", width_cells=8, floors=1,
                   opening=DEFAULT_OPENING):
    """壳体装配器：材质 × 宽度 × 层数 × 开口 → (object, spec)。

    `floors` 取 `SHELL_MATERIALS[material]["storeys"]` 前 n 段；层数上限由材质决定
    （thatch 1 / wood 3 / stone 4 / brick 5，stone/brick 至少 2 层）。开口只改地面层
    前墙，上层统一按材质窗型逐层布窗。
    """
    if material not in SHELL_MATERIALS:
        raise ValueError("未知壳体材质: %s" % material)
    if int(width_cells) not in SHELL_TIERS:
        raise ValueError("未知壳体宽度档: %s" % width_cells)
    if opening not in OPENINGS:
        raise ValueError("未知开口变体: %s" % opening)
    m = SHELL_MATERIALS[material]
    t = SHELL_TIERS[int(width_cells)]
    floors = int(floors)
    if floors < m["min_floors"] or floors > m["max_floors"]:
        raise ValueError("材质 %s 层数范围 %d~%d，收到 %d"
                         % (material, m["min_floors"], m["max_floors"], floors))

    W = int(width_cells) * CELL
    D = t["D"]
    wt = m["wt"]
    plinth_h = m["footing_h"]
    storeys = list(m["storeys"][:floors])
    eave = plinth_h + sum(storeys)
    over = B.eave_over(W)
    bays = t["bays"]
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

    b = B.Builder(shell_name(material, floors, width_cells, opening))
    B.contact_shadow(b, W, D + jt, spread=30.0)
    front, extra, ground_wins = _ground_front(b, m, W, D, plinth_h, door_w, bays,
                                              opening, yf0)

    # ---- 地面层
    if opening == "open_stall":
        # 敞口：无前墙；后墙 + 侧墙 + 前柱 + 柜台/檐枋
        B.wall_panel(b, W - 2.0 * wt, storeys[0], wt, m["walls"], 0.0,
                     D / 2.0 - wt / 2.0, plinth_h)
        for sx in (-1.0, 1.0):
            B.wall_panel(b, D, storeys[0], wt, m["walls"],
                         sx * (W / 2.0 - wt / 2.0), 0.0, plinth_h, axis="Y")
        posts = [-W / 2.0 + 10.0, W / 2.0 - 10.0]
        if bays >= 3:
            posts.append(0.0)
        for px in posts:
            B.post(b, 18.0, storeys[0], "timber", px, yf0 + 8.0, plinth_h)
        B.beam(b, W + 8.0, 18.0, 18.0, "timber", 0.0, yf0 + 8.0,
               plinth_h + storeys[0] - 18.0)
        cw = W - 2.0 * 26.0
        b.box_bottom((cw, 30.0, 82.0), (0.0, yf0 + 24.0), plinth_h,
                     "timber", bevel=B.BEV_MID)
        b.box_bottom((cw + 10.0, 34.0, 9.0), (0.0, yf0 + 24.0),
                     plinth_h + 82.0, "wood_light", bevel=B.BEV_BIG)
        B.awning_rail(b, cw * 0.9, yf0 + 2.0, plinth_h + storeys[0] - 34.0,
                      hooks=4)
    else:
        B.room_shell(b, W, D, plinth_h, storeys[0], wt, m["walls"],
                     front_openings=front)
        if opening != "gate":
            dx = B.bay_centers(W, bays)[0]
            B.door(b, h=DOOR_H, w=door_w, mat="wood_door", x=dx, y=yf0,
                   z=DOOR_SILL, frame_mat=m["win_frame"] if material in
                   ("stone", "brick") else m["frame"],
                   frame=8.0, planks=4, iron=(material in ("stone", "brick")))
            for w in ground_wins:
                B.put_window(b, w, w["cx"], yf0, frame_mat=m["win_frame"])

    # ---- 地面层木骨（木/茅草）；石/砖只做石活
    if m["frame"] and opening != "open_stall":
        dx = B.bay_centers(W, bays)[0]
        if opening == "gate":
            openings = [(0.0, extra["gate_w"])]
        elif opening == "door_forge":
            openings = [(dx, door_w), (extra["forge_x"], extra["forge_w"])]
        else:
            openings = [(dx, door_w)] + [(w["cx"], w["ow"])
                                         for w in ground_wins]
        B.timber_frame(b, W, storeys[0], m["frame"], (0.0, yf0), plinth_h,
                       depth=7.0, post=15.0, top_band=18.0, bays=bays,
                       braces=True, side_braces=True, openings=openings)
        _bay_rails(b, W, bays, ground_wins, yf0, post=15.0)
    if m["quoins"]:
        B.quoins(b, W - 2.0 * wt, D, max(0.0, eave - plinth_h - 6.0),
                 m["quoins"], 0.0, yf0 + wt / 2.0, plinth_h + 4.0,
                 size=22.0, step=46.0, front=True, sides=True)
    if m["footing"]:
        gap = None
        if opening in ("door_win", "door_forge"):
            dx = B.bay_centers(W, bays)[0]
            gap = (dx - door_w / 2.0 - 6.0, dx + door_w / 2.0 + 6.0)
        elif opening == "gate":
            gap = (-extra["gate_w"] / 2.0 - 8.0, extra["gate_w"] / 2.0 + 8.0)
        _footing(b, W, D, plinth_h, m["footing"], gap=gap)

    # ---- 上层（逐层外挑只给 wood；石/砖 flush）
    for i in range(1, floors):
        z = zs[i]
        h = storeys[i]
        wins = _window_row(m, W, bays, z, ground=False)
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

    # ---- 屋顶
    top_i = floors - 1
    roof_depth = depth[top_i]
    yc = y_center[top_i]
    yf_top = y_face[top_i]
    B.roof_gable(b, W, roof_depth, m["rise"], over, m["roof"], z=eave,
                 thickness=m["roof_thickness"], mat_under="wood_dark",
                 cap_size=m["roof_cap"], board_h=m["roof_board"],
                 eave_ao=(opening != "open_stall" or floors > 1),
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

    # ---- 烟囱（forge 必有；木/石/砖门+窗壳体给一座；茅草门+窗/敞口不设）
    ch_x = None
    ch_w = 30.0
    if opening == "door_forge" and "forge_x" in extra:
        ch_x = extra["forge_x"]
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

    # ---- 规格（烘卡元数据 + 调试）
    spec = B._mk("shell_%s" % material, int(width_cells), {
        "shell": True,
        "card": shell_name(material, floors, width_cells, opening),
        "material": material,
        "floors": floors,
        "width": int(width_cells),
        "openings": opening,
        "build_materials": dict(m["build_materials"]),
        "max_floors": m["max_floors"],
        "depth": D + jt * (floors - 1),
        "plinth_h": plinth_h,
        "wall_h": sum(storeys),
        "eave_h": eave,
        "rise": m["rise"],
        "total_h": eave + m["rise"],
        "storey_h": storeys,
        "overhang": over,
        "roof_t": m["roof_thickness"],
        "door": (door_w, DOOR_H) if opening != "open_stall" else None,
        "bays": bays,
        "window": (B.win_rect(m["win_ground"])["ow"],
                   B.WINDOW_SPEC[m["win_ground"]]["h"]),
        "chimney_x": ch_x,
        "material_desc": m["desc"],
        # §八 竖向拼接预留：标准层段重复 + 端头收口一次。base = 地面段（含勒脚/开口），
        # storey = 标准上层段（同高、同外挑，可重复），top = 檐口/屋面收口（不含整层）。
        # n 层 = base + (n-1)×storey + top；卡本身仍是整图，运行时按 split_units 裁段。
        "joint": {
            "base_h": plinth_h + storeys[0],
            "storey_h": (storeys[1] if len(storeys) > 1
                         else (m["storeys"][1] if len(m["storeys"]) > 1 else 0.0)),
            "roof_rise": m["rise"],
            "roof_t": m["roof_thickness"],
            "roof_h": m["rise"] + m["roof_thickness"],
            "floor_units": [round(z, 1) for z in zs[1:]],
            "split_units": [round(z, 1) for z in zs[1:]],
            # 分界处前墙外皮 y：中间层取上层腰线前脸（-4），檐口取顶层墙外皮。
            # 运行时按 cam_axes 投影算裁段像素行（wood 常数外挑也让上层段投影同高）。
            "split_y": ([round(y_face[k + 1] - 4.0, 1) for k in range(floors - 1)]
                        + [round(y_face[floors - 1], 1)]),
            "uniform_storey": all(
                abs(h - (storeys[1] if len(storeys) > 1 else h)) < 1e-6
                for h in storeys[1:]),
            "segments": ["base"] + ["storey"] * (floors - 1) + ["top"],
            "segment_source": (shell_name(material, min(3, m["max_floors"]),
                                          width_cells, DEFAULT_OPENING)
                               if m["max_floors"] > 1 else None),
        },
    })
    return b.to_object(), spec


# ------------------------------------------------------------------ 烘焙矩阵

#: L1 推荐矩阵（内容驱动，覆盖设计 §五 的功能映射；其余组合用 assemble_shell 现生成）。
#: 默认门+窗卡覆盖材质 × 代表性宽度 × 层数；开口变体只补 L2 映射真正用到的组合。
SHELL_STREET = []
for _mat, _widths in (("thatch", (12, 16, 18, 20, 24)), ("wood", (12, 16, 18, 20, 24)),
                      ("stone", (12, 16, 18, 20, 24)), ("brick", (12, 16, 18, 20, 24))):
    _m = SHELL_MATERIALS[_mat]
    for _fc in range(_m["min_floors"], _m["max_floors"] + 1):
        for _wc in _widths:
            SHELL_STREET.append((_mat, _wc, _fc, DEFAULT_OPENING))
# 开口变体：锻造 Lv1→Lv4 链 + 市集 + 仓储/军事大门（块宽 18 / 24 格，组合后落 S3）
SHELL_STREET += [
    ("thatch", 18, 1, "door_forge"),   # smithy Lv1
    ("wood", 18, 2, "door_forge"),     # smithy Lv2
    ("stone", 24, 2, "door_forge"),    # smithy Lv3
    ("brick", 24, 3, "door_forge"),    # smithy Lv4
    ("thatch", 18, 1, "open_stall"),   # market
    ("wood", 18, 2, "gate"),           # warehouse
    ("stone", 24, 2, "gate"),          # stone warehouse / barracks
    ("brick", 24, 3, "gate"),          # 砖族大门
]

#: 方案评审用样板（w8 逐层并排 + 四种开口各一；不全量烘）。
SHELL_SAMPLES = [
    ("thatch", 18, 1, "door_win"),
    ("wood", 18, 1, "door_win"), ("wood", 18, 2, "door_win"),
    ("wood", 18, 3, "door_win"),
    ("stone", 18, 2, "door_win"), ("stone", 18, 3, "door_win"),
    ("stone", 18, 4, "door_win"),
    ("brick", 18, 2, "door_win"), ("brick", 18, 3, "door_win"),
    ("brick", 18, 4, "door_win"), ("brick", 18, 5, "door_win"),
    ("thatch", 18, 1, "open_stall"),
    ("wood", 18, 2, "door_forge"),
    ("stone", 24, 2, "gate"),
]


# ------------------------------------------------------------------ 自检

def shell_matrix():
    """壳体卡矩阵：材质 × 允许层数 × 宽度 × 开口（用于打印/对账，不烘）。"""
    out = []
    for mat, m in SHELL_MATERIALS.items():
        for fc in range(m["min_floors"], m["max_floors"] + 1):
            for wc in SHELL_TIERS:
                for op in OPENINGS:
                    # 敞口只在单层市场成立；仓储/军事大门不做 4 层以上
                    if op == "open_stall" and fc > 1:
                        continue
                    if op == "gate" and fc > 3:
                        continue
                    out.append(shell_name(mat, fc, wc, op))
    return out


def _print_shells():
    for name in shell_matrix():
        parts = name.split("_")
        material = parts[1]
        fc = int(parts[2][1:])
        wc = int(parts[3][1:])
        op = "_".join(parts[4:]) if len(parts) > 4 else DEFAULT_OPENING
        ob, spec = assemble_shell(material, wc, fc, op)
        mm = B.measure(ob)
        print("%-42s w=%4.0f h=%4.0f d=%4.0f storeys=%s"
              % (name, mm["x"][1] - mm["x"][0], mm["z"][1] - mm["z"][0],
                 mm["y"][1] - mm["y"][0], spec["storey_h"]))


if __name__ == "__main__":
    _print_shells()
