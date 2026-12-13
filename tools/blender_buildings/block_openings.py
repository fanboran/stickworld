# -*- coding: utf-8 -*-
"""block_openings.py —— 块的首层逐开间开口：排洞 + 各类开口件的几何。

`block.build_block` 的开口子域（`docs/技术/架构/建筑管线/块组合装配器.md` §2.1「块」的
`ground` 字段）。块体本身（勒脚 / 上层 / 屋顶 / 烟囱）在 `block.py`，这里只管「首层每一
开间开什么口、洞在哪、开口件怎么画」；布窗（`window_row`）也归这里——窗是开间里的开口。
后续批次的新开口种类（shopfront / arch）落在本文件，不动 `block.py`。

首层开口种类（`ground` 的元素；一间一个，长度必须是开间数）
    door    门洞落本开间中心，宽 `t["door_w"]`；门口踏步 + 门扇，勒脚在门宽两侧各让 6px
    win     一扇窗（材质表 `win_ground`，按开间宽收窄）；首层布窗不看 `upper`
    forge   炉口占本开间，该开间不布窗；炉体 + 石槛 / 过梁，烟囱落在炉体后方
    gate    大门：可落任意开间（居中 / 偏置都行），门宽取 `ground_rules.gate_width`
            （按整块宽取式，再夹进所在开间、两侧各留 24px 墙垛）
    stall   无前墙的敞口开间：一整开间洞（勒脚顶到墙顶）+ 前柱 / 柜台 / 檐枋。整面全开与
            其它开口混排都行；连续数间敞口共用一个段（`runs`），共用通长檐枋与一段柜台
    blank   实墙不开口

摆法合规性（长度 / 种类 / 大门座数与开间宽）不在这里判：规则单一出处在 `ground_rules`，
`check_ground` 只是把它的结论转成 `ValueError`。

绘制顺序（不能动，缘由见 `block.py` 头注）
    开口件分两段落笔，沿用抽出前 `assemble_shell` 的既有次序，不是按构件逻辑另排的：
    * `ground_pre`  立墙**前**：门口踏步、大门（门扇 / 中缝立柱 / 过梁 / 踏步）、炉体与
      石槛——即原 `_ground_front` 画的那一批；
    * `ground_post` 立墙**后**：门扇、首层窗（窗框画在洞口内侧，晚于墙才不被墙埋掉）
      ——即原地面层里 `room_shell` 之后的那一批。
    洞口表（前墙洞 / 木骨避让洞）固定「门 → 大门 → 炉口 → 窗」，同类内按开间升序；敞口
    开间的整开间洞另成一列（`holes` 里排在窗洞之前），木骨避让表（`frame`）收全部洞。

调用链：`check_ground` → `ground_layout`（只算位置）→ `ground_pre` → 立墙 → `stall_runs`
（敞口段）→ `ground_post`。
"""

import buildings as B
import ground_rules

DOOR_H = B.DOOR_H
DOOR_SILL = B.DOOR_SILL

#: 首层逐开间开口的种类（`ground` 列表的合法元素；单一出处 `ground_rules`）
GROUND_KINDS = ground_rules.GROUND_KINDS
#: 洞口表里非窗开口的固定次序（绘制顺序的一部分，见模块头注）
KIND_ORDER = ("door", "gate", "forge")
#: 敞口段的柜台两端各让出的宽度（px）：柜台不穿进相邻的墙开间
STALL_COUNTER_INSET = 26.0
#: 敞口段两端贴建筑端头时，前柱从端面内缩的距离（px）
STALL_POST_INSET = 10.0
#: 敞口段柜台的柜身高与台板厚（px）：台面 = 勒脚顶 + 两段之和（部件侧的橱窗架在台面上）
STALL_COUNTER_H = 82.0
STALL_COUNTER_TOP_H = 9.0


def check_ground(ground, bays, bay_px):
    """首层开口列表的规矩（单一出处 `ground_rules.violation`）：不合规直接报错，不静默降级。"""
    why = ground_rules.violation(ground, bays, bay_px)
    if why:
        raise ValueError(why)


#: 窗组：一开间并排几扇（1 单窗 / 2 双连窗 / 3 三连窗）——组内窗宽缩放与窗缝（px）。
#: 组内收窗而不是压窗位：一开间的窗组按整组居中，相邻开间的窗位不动
GROUP_SCALE = {1: 1.0, 2: 0.78, 3: 0.58}
GROUP_GAP = {1: 0.0, 2: 18.0, 3: 14.0}
GROUP_MAX = 3
#: 窗组放不进开间时每次收窗的比例与最多收几次（不静默压成一条缝）
GROUP_SHRINK = 0.9
GROUP_TRIES = 4


def window_row(m, W, bays, floor_z, ground=False, skip=(), alternate=False, group=1):
    """按材质构造语言布窗（19 §5.4「材质不共享窗位」）。

    * thatch：乡舍小方窗（2×2），一开间一扇；
    * wood：城镇住宅十字窗（2×3，瘦高），一开间一扇、逐层齐；
    * stone：石砌圆拱窗，上层隔一间开窗（窗位疏、与木/砖不同）——`alternate`；
    * brick：砖砌弧拱 + 横楣，一开间一扇；
    * rubble：同石砌的圆拱窗、隔间开窗（19 §5.4「石砌用弧拱或圆拱、条石窗楣」）。

    `skip` = 不布窗的开间号（首层里不是 `win` 的开间）；`alternate` = 隔间开窗，
    只在上层传（首层布窗只看 `ground` 列表）。

    `group` = 一开间并排几扇（1~3）：组内每扇按 `GROUP_SCALE` 收窄、按 `GROUP_GAP` 留缝，
    整组在开间中心排开。放不进开间（n × 窗宽 + 缝 > 开间宽 - 24）就逐次收窗（`GROUP_SHRINK`），
    最多 `GROUP_TRIES` 次——窗组是立面节奏，不靠溢出去咬邻开间的窗。

    窗的石料件（楣石 / 洞外压边 / 窗台 / 窗台薄唇）缺省取窗规格表里的写法；材质行用
    `win_lintel` / `win_trim` / `win_sill` / `win_lip` 改写（`_stone_of`）——乱石琢石族要窗框窗拱石
    与主墙同料：几何不动，只换料。"""
    cs = B.bay_centers(W, bays)
    bw = W / float(bays)
    n = max(1, min(GROUP_MAX, int(group)))
    wins = []
    for i, cx in enumerate(cs):
        if i in skip:
            continue
        if alternate and i % 2 == 1:
            continue
        kind = m["win_ground"] if ground else m["win_upper"]
        scale = (m["win_scale"] if ground else m["upper_win_scale"]) * GROUP_SCALE[n]
        w = B.win_rect(kind, bay_w=bw, floor_z=floor_z, w_scale=scale)
        if n > 1:
            gap = GROUP_GAP[n]
            for _ in range(GROUP_TRIES):
                if n * w["ow"] + (n - 1) * gap <= bw - 24.0:
                    break
                scale *= GROUP_SHRINK
                w = B.win_rect(kind, bay_w=bw, floor_z=floor_z, w_scale=scale)
        _stone_of(w, m)
        if n == 1:
            w["cx"] = cx
            wins.append(w)
            continue
        for j in range(n):
            wj = dict(w)
            wj["cx"] = cx + (j - (n - 1) / 2.0) * (w["ow"] + gap)
            wins.append(wj)
    return wins


#: 材质行里改写窗石料件的键 → 窗 dict 的键
_WIN_STONE_KEYS = (("win_lintel", "lintel"), ("win_trim", "trim_mat"),
                   ("win_sill", "sill_mat"), ("win_lip", "lip_mat"))


def _stone_of(w, m):
    """按材质行改写一扇窗的石料件（行里没写的键不动窗规格表的缺省）。"""
    for row_key, win_key in _WIN_STONE_KEYS:
        if m.get(row_key):
            w[win_key] = m[row_key]


def ground_layout(m, W, bays, plinth_h, door_w, ground, storey_h, win_group=1):
    """首层逐开间开口排洞（只算位置，不画）。

    返回 dict：
      items      非窗开口 `[(kind, x, w, z0, z1)]`，按「门 → 大门 → 炉口」排；
      wins       首层窗（窗 dict，开间升序；`win` 开间各一扇，`win_group` > 1 时一开间一组）；
      holes      前墙洞口表 = items 的 `(x, w, z0, z1)` + 敞口开间整开间洞 + 窗洞（`win_holes`）；
      frame      首层木骨的避让洞 `[(x, w)]` = items 的 `(x, w)` + 窗的 `(cx, ow)` + 敞口开间
                 ——全部首层洞的清单；木骨按非敞口段分调用（`wall_segs`），段内取用；
      gaps       勒脚让位段 `[(x0, x1)]`：门口让 6px、大门口让 8px（敞口开间的勒脚不断，
                 与整面敞口的既有做法一致）；
      stall      是否有敞口开间（整面或混排）；
      runs       连续敞口段 `[dict(i0, i1, bays, x, w)]`（开间升序）：每段一根通长檐枋、
                 一段柜台、两端各一根前柱；
      wall_segs  非敞口段 `[dict(i0, i1, bays, x, w, frame, wins)]`（升序）——木骨与窗顶横楣
                 按段调用，横带在敞口开间处自然断开；没有敞口开间时就是整块一段
                 （x=0、w=W、bays=bays，与按整块调用逐点相同）。
    """
    cs = B.bay_centers(W, bays)
    bw = W / float(bays)
    wins = window_row(m, W, bays, plinth_h, ground=True,
                      skip=set(i for i, g in enumerate(ground) if g != "win"),
                      group=win_group)
    by_kind = dict((k, []) for k in KIND_ORDER)
    gaps = []
    stall_holes = []
    for i, g in enumerate(ground):
        x = cs[i]
        if g == "door":
            by_kind["door"].append(("door", x, door_w, DOOR_SILL, DOOR_SILL + DOOR_H))
            gaps.append((x - door_w / 2.0 - 6.0, x + door_w / 2.0 + 6.0))
        elif g == "gate":
            # 门宽按整块宽取式，再夹进所在开间（见 ground_rules.gate_width）
            gw = ground_rules.gate_width(W, bw)
            by_kind["gate"].append(("gate", x, gw, DOOR_SILL, DOOR_SILL + DOOR_H + 20.0))
            gaps.append((x - gw / 2.0 - 8.0, x + gw / 2.0 + 8.0))
        elif g == "forge":
            fw = min(104.0, bw * 0.82)
            fz0 = plinth_h
            by_kind["forge"].append(("forge", x, fw, fz0, fz0 + DOOR_H + 14.0))
            gaps.append((x - fw / 2.0 - 6.0, x + fw / 2.0 + 6.0))
        elif g == "stall":
            # 一整开间洞：勒脚顶到墙顶（檐枋盖住最上 18px）——该开间的前墙整片不落笔
            stall_holes.append((x, bw, plinth_h, plinth_h + storey_h))
    items = by_kind["door"] + by_kind["gate"] + by_kind["forge"]
    holes = [(x, w, z0, z1) for (_k, x, w, z0, z1) in items] + stall_holes + \
        B.win_holes(wins)
    frame = [(x, w) for (_k, x, w, _z0, _z1) in items] + \
        [(w["cx"], w["ow"]) for w in wins] + \
        [(x, w) for (x, w, _z0, _z1) in stall_holes]
    runs, wall_segs = _segments(ground, W, bays, frame, wins)
    for run in runs:
        # 台面高 = 勒脚顶 + 柜身 + 台板：部件侧（橱窗）据此架在柜台上，不再各算一遍这两段
        run["counter_top"] = plinth_h + STALL_COUNTER_H + STALL_COUNTER_TOP_H
    return {"items": items, "wins": wins, "holes": holes, "frame": frame,
            "gaps": gaps, "stall": bool(runs), "runs": runs, "wall_segs": wall_segs}


def _segments(ground, W, bays, frame, wins):
    """按敞口 / 非敞口把开间切成连续段，返回 (runs, wall_segs)（含义见 `ground_layout`）。"""
    bw = W / float(bays)
    runs, walls = [], []
    i = 0
    while i < bays:
        open_bay = ground[i] == "stall"
        j = i
        while j + 1 < bays and (ground[j + 1] == "stall") == open_bay:
            j += 1
        (runs if open_bay else walls).append({"i0": i, "i1": j})
        i = j + 1
    for seg in runs + walls:
        x0 = -W / 2.0 + bw * seg["i0"]
        x1 = -W / 2.0 + bw * (seg["i1"] + 1)
        seg["bays"] = seg["i1"] - seg["i0"] + 1
        seg["x"] = (x0 + x1) / 2.0
        seg["w"] = x1 - x0
    for seg in walls:
        x0, x1 = seg["x"] - seg["w"] / 2.0, seg["x"] + seg["w"] / 2.0
        # 段内洞表与窗：木骨 / 窗顶横楣只认本段（横带在敞口开间处断开），坐标改回段心系
        seg["frame"] = [(u - seg["x"], ow) for (u, ow) in frame if x0 <= u < x1]
        seg["wins"] = [w for w in wins if x0 <= w["cx"] < x1]
    return runs, walls


def ground_pre(b, W, plinth_h, door_w, items, yf0):
    """立墙**前**画的开口件（按洞口表次序）：门口踏步 / 大门 / 炉体与石槛。"""
    for (kind, x, w, z0, z1) in items:
        if kind == "door":
            B.step_stone(b, w=door_w + 32.0, depth=26.0, h=10.0, x=x, y=yf0 - 18.0)
        elif kind == "gate":
            # 每扇门 ≥45、≤60（§8.3）：宽门拆 2~3 扇，中缝加立柱
            n_leaf = 2 if w <= 128.0 else 3
            leaf = (w - 4.0 * (n_leaf - 1)) / float(n_leaf)
            for k in range(n_leaf):
                lx = x - w / 2.0 + leaf / 2.0 + (leaf + 4.0) * k
                B.door(b, h=DOOR_H + 20.0, w=leaf, mat="wood_door",
                       x=lx, y=yf0 - 6.0, z=DOOR_SILL, frame_mat="iron",
                       frame=9.0, planks=4, iron=True)
                if k < n_leaf - 1:
                    b.box_bottom((4.0, 10.0, DOOR_H + 20.0),
                                 (lx + leaf / 2.0 + 2.0, yf0 - 6.0), DOOR_SILL,
                                 "timber")
            b.box_bottom((w + 26.0, 14.0, 18.0), (x, yf0 - 4.0), z1,
                         "stone_dark", bevel=B.BEV_BIG)
            B.step_stone(b, w=w + 40.0, depth=30.0, h=10.0, x=x, y=yf0 - 22.0)
        elif kind == "forge":
            # 落地敞口锻造间：深腔暗石背墙/地坪/侧壁（防透空）+ 炉体 + 蓝灰/深石粗过梁
            alc_d = 76.0
            alc_h = z1 - z0
            b.box_bottom((w + 16.0, alc_d + 16.0, max(10.0, z0 + 4.0)),
                         (x, yf0 + alc_d * 0.5 - 8.0), 0.0, "stone_dark",
                         bevel=B.BEV_SMALL)
            b.box_bottom((w + 16.0, 14.0, alc_h + 12.0), (x, yf0 + alc_d),
                         max(0.0, z0 - 6.0), "stone_dark", bevel=B.BEV_SMALL)
            for sx in (-1.0, 1.0):
                b.box_bottom((12.0, alc_d, alc_h + 6.0),
                             (x + sx * (w * 0.5 + 4.0), yf0 + alc_d * 0.5),
                             max(0.0, z0 - 6.0), "stone_dark", bevel=B.BEV_SMALL)
            B.forge(b, x=x, y=yf0 + 50.0, z=z0, w=min(64.0, w * 0.68),
                    d=44.0, body_h=68.0, flue_h=max(40.0, alc_h - 68.0))
            b.box_bottom((w + 24.0, 16.0, 16.0), (x, yf0 - 4.0), z1,
                         "stone_dark", bevel=B.BEV_MID)
            B.step_stone(b, w=w + 28.0, depth=24.0, h=10.0, x=x, y=yf0 - 16.0)


#: 石造立面（门框取窗框料、门扇带铁件）：石砖 / 砖 / 乱石琢石
_STONE_FRONTS = ("stone", "brick", "rubble")


def ground_post(b, m, material, door_w, items, wins, yf0):
    """立墙**后**落的开口件：门扇、首层窗（窗框画在洞口内侧，晚于墙才不被墙埋掉）。

    石造立面的门框取材质行的 `win_frame`、门扇带铁件；门槛石料取 `door_sill`（没写 = `stone`）。"""
    stone = material in _STONE_FRONTS
    for (kind, x, _ow, _z0, _z1) in items:
        if kind == "door":
            B.door(b, h=DOOR_H, w=door_w, mat="wood_door", x=x, y=yf0,
                   z=DOOR_SILL, frame_mat=m["win_frame"] if stone else m["frame"],
                   frame=8.0, planks=4, iron=stone, sill_mat=m.get("door_sill"))
    for w in wins:
        B.put_window(b, w, w["cx"], yf0, frame_mat=m["win_frame"])


def stall_runs(b, runs, W, bays, h, plinth_h, yf0):
    """敞口段的前柱 / 檐枋 / 柜台：后墙与侧墙由立墙那一步照常砌，这里只落临街面。

    一段连续敞口开间 = 一根通长檐枋 + 一段柜台 + 两端各一根前柱（段够 3 开间再在正中加
    一根）；整面全敞口时整块就是一段，几何与拆成逐开间件之前逐顶点相同
    （`tools/dev/block_fingerprint.py` 的 `shell_thatch_f1_w18_open_stall`）。
    柱位：贴建筑端头的一端从端面内缩 10px，接墙开间的一端落在开间界线上——界线柱同时是
    隔开敞口与墙开间的竖框，柜台两端各让 26px，不穿进相邻的墙开间。
    """
    for run in runs:
        x, w = run["x"], run["w"]
        left = -W / 2.0 + STALL_POST_INSET if run["i0"] == 0 else x - w / 2.0
        right = W / 2.0 - STALL_POST_INSET if run["i1"] == bays - 1 else x + w / 2.0
        # 段够 3 开间才在正中加一根（整面敞口的老口径；段心 = 各开间中心的中点）
        posts = [left, right] if run["bays"] < 3 else [left, right, x]
        for px in posts:
            B.post(b, 18.0, h, "timber", px, yf0 + 8.0, plinth_h)
        B.beam(b, w + 8.0, 18.0, 18.0, "timber", x, yf0 + 8.0, plinth_h + h - 18.0)
        cw = w - 2.0 * STALL_COUNTER_INSET
        b.box_bottom((cw, 30.0, STALL_COUNTER_H), (x, yf0 + 24.0), plinth_h,
                     "timber", bevel=B.BEV_MID)
        b.box_bottom((cw + 10.0, 34.0, STALL_COUNTER_TOP_H), (x, yf0 + 24.0),
                     plinth_h + STALL_COUNTER_H, "wood_light", bevel=B.BEV_BIG)
        B.awning_rail(b, cw * 0.9, yf0 + 2.0, plinth_h + h - 34.0, x=x, hooks=4)
