# -*- coding: utf-8 -*-
"""block_openings.py —— 块的首层逐开间开口：排洞 + 各类开口件的几何。

`block.build_block` 的开口子域（`docs/技术/架构/建筑管线/块组合装配器.md` §2.1「块」的
`ground` 字段）。块体本身（勒脚 / 上层 / 屋顶 / 烟囱）在 `block.py`，这里只管「首层每一
开间开什么口、洞在哪、开口件怎么画」；布窗（`window_row`）也归这里——窗是开间里的开口。
后续批次的新开口种类（shopfront / arch / 混排 stall）落在本文件，不动 `block.py`。

首层开口种类（`ground` 的元素；一间一个，长度必须是开间数）
    door    门洞落本开间中心，宽 `t["door_w"]`；门口踏步 + 门扇，勒脚在门宽两侧各让 6px
    win     一扇窗（材质表 `win_ground`，按开间宽收窄）；首层布窗不看 `upper`
    forge   炉口占本开间，该开间不布窗；炉体 + 石槛 / 过梁，烟囱落在炉体后方
    gate    大门：落在正中那一间，门宽按整块宽取（不按开间宽）；偶数开间没有正中那间，报错
    stall   无前墙的敞口（前柱 + 柜台 + 檐枋）；目前只支持整面全 stall
    blank   实墙不开口

绘制顺序（不能动，缘由见 `block.py` 头注）
    开口件分两段落笔，沿用抽出前 `assemble_shell` 的既有次序，不是按构件逻辑另排的：
    * `ground_pre`  立墙**前**：门口踏步、大门（门扇 / 中缝立柱 / 过梁 / 踏步）、炉体与
      石槛——即原 `_ground_front` 画的那一批；
    * `ground_post` 立墙**后**：门扇、首层窗（窗框画在洞口内侧，晚于墙才不被墙埋掉）
      ——即原地面层里 `room_shell` 之后的那一批。
    洞口表（前墙洞 / 木骨避让洞）固定「门 → 大门 → 炉口 → 窗」，同类内按开间升序。

调用链：`check_ground` → `ground_layout`（只算位置）→ `ground_pre` → 立墙 → `ground_post`。
"""

import buildings as B

DOOR_H = B.DOOR_H
DOOR_SILL = B.DOOR_SILL

#: 首层逐开间开口的种类（`ground` 列表的合法元素）
GROUND_KINDS = ("door", "win", "forge", "gate", "stall", "blank")
#: 洞口表里非窗开口的固定次序（绘制顺序的一部分，见模块头注）
KIND_ORDER = ("door", "gate", "forge")


def check_ground(ground, bays):
    """首层开口列表的规矩：不支持的摆法直接报错，不静默降级成别的开口。"""
    if bays < 1:
        raise ValueError("块的开间数必须 ≥ 1，收到 %d" % bays)
    if len(ground) != bays:
        raise ValueError("ground 长度 %d 必须等于开间数 %d" % (len(ground), bays))
    bad = [g for g in ground if g not in GROUND_KINDS]
    if bad:
        raise ValueError("未知首层开口: %s" % bad)
    n_stall = ground.count("stall")
    if n_stall not in (0, bays):
        raise ValueError("敞口目前只支持整面全 stall，收到 %d/%d 间" % (n_stall, bays))
    if "gate" in ground:
        gi = ground.index("gate")
        # 大门是居中的整面宽门：只有奇数开间才有正中那一间
        if ground.count("gate") > 1 or bays % 2 == 0 or gi != bays // 2:
            raise ValueError("大门一座、且要落在正中那一间（奇数开间），收到 %d 开间、"
                             "gate 在第 %d 间" % (bays, gi))


def window_row(m, W, bays, floor_z, ground=False, skip=(), alternate=False):
    """按材质构造语言布窗（19 §5.4「材质不共享窗位」）。

    * thatch：乡舍小方窗（2×2），一开间一扇；
    * wood：城镇住宅十字窗（2×3，瘦高），一开间一扇、逐层齐；
    * stone：石砌圆拱窗，上层隔一间开窗（窗位疏、与木/砖不同）——`alternate`；
    * brick：砖砌弧拱 + 横楣，一开间一扇。

    `skip` = 不布窗的开间号（首层里不是 `win` 的开间）；`alternate` = 隔间开窗，
    只在上层传（首层布窗只看 `ground` 列表）。
    """
    cs = B.bay_centers(W, bays)
    bw = W / float(bays)
    wins = []
    for i, cx in enumerate(cs):
        if i in skip:
            continue
        if alternate and i % 2 == 1:
            continue
        kind = m["win_ground"] if ground else m["win_upper"]
        scale = m["win_scale"] if ground else m["upper_win_scale"]
        w = B.win_rect(kind, bay_w=bw, floor_z=floor_z, w_scale=scale)
        w["cx"] = cx
        wins.append(w)
    return wins


def ground_layout(m, W, bays, plinth_h, door_w, ground):
    """首层逐开间开口排洞（只算位置，不画）。

    返回 dict：
      items  非窗开口 `[(kind, x, w, z0, z1)]`，按「门 → 大门 → 炉口」排；
      wins   首层窗（窗 dict，开间升序；`win` 开间各一扇）；
      holes  前墙洞口表 = items 的 `(x, w, z0, z1)` + 窗洞（`win_holes`）；
      frame  首层木骨的避让洞 `[(x, w)]` = items 的 `(x, w)` + 窗的 `(cx, ow)`；
      gaps   勒脚让位段 `[(x0, x1)]`：门口让 6px、大门口让 8px；
      stall  是否整面敞口。
    """
    cs = B.bay_centers(W, bays)
    wins = window_row(m, W, bays, plinth_h, ground=True,
                      skip=set(i for i, g in enumerate(ground) if g != "win"))
    by_kind = dict((k, []) for k in KIND_ORDER)
    gaps = []
    for i, g in enumerate(ground):
        x = cs[i]
        if g == "door":
            by_kind["door"].append(("door", x, door_w, DOOR_SILL, DOOR_SILL + DOOR_H))
            gaps.append((x - door_w / 2.0 - 6.0, x + door_w / 2.0 + 6.0))
        elif g == "gate":
            # 门宽按整块宽取（不按开间宽）：沿用整面宽门的口径，大门才压得住立面
            gw = max(110.0, min(W * 0.58, 168.0))
            by_kind["gate"].append(("gate", x, gw, DOOR_SILL, DOOR_SILL + DOOR_H + 20.0))
            gaps.append((x - gw / 2.0 - 8.0, x + gw / 2.0 + 8.0))
        elif g == "forge":
            fw = min(86.0, W * 0.36)
            fz0 = plinth_h + 26.0
            by_kind["forge"].append(("forge", x, fw, fz0, fz0 + 104.0))
    items = by_kind["door"] + by_kind["gate"] + by_kind["forge"]
    holes = [(x, w, z0, z1) for (_k, x, w, z0, z1) in items] + B.win_holes(wins)
    frame = [(x, w) for (_k, x, w, _z0, _z1) in items] + \
        [(w["cx"], w["ow"]) for w in wins]
    return {"items": items, "wins": wins, "holes": holes, "frame": frame,
            "gaps": gaps, "stall": "stall" in ground}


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
            # 炉体（火光从炉口可见；不再叠实心暗腔块，避免挡火）
            B.forge(b, x=x, y=yf0 + 58.0, z=plinth_h, w=min(64.0, w * 0.82),
                    d=44.0, body_h=62.0, flue_h=40.0)
            # 炉口石槛/过梁
            b.box_bottom((w + 18.0, 12.0, 10.0), (x, yf0 - 3.0), z0 - 10.0,
                         "stone_dark", bevel=B.BEV_MID)
            b.box_bottom((w + 22.0, 14.0, 14.0), (x, yf0 - 3.0), z1,
                         "stone_dark", bevel=B.BEV_MID)


def ground_post(b, m, material, door_w, items, wins, yf0):
    """立墙**后**落的开口件：门扇、首层窗（窗框画在洞口内侧，晚于墙才不被墙埋掉）。"""
    for (kind, x, _ow, _z0, _z1) in items:
        if kind == "door":
            B.door(b, h=DOOR_H, w=door_w, mat="wood_door", x=x, y=yf0,
                   z=DOOR_SILL, frame_mat=m["win_frame"] if material in
                   ("stone", "brick") else m["frame"],
                   frame=8.0, planks=4, iron=(material in ("stone", "brick")))
    for w in wins:
        B.put_window(b, w, w["cx"], yf0, frame_mat=m["win_frame"])


def stall_front(b, m, W, D, wt, bays, h, plinth_h, yf0):
    """整面敞口：无前墙；后墙 + 侧墙 + 前柱 + 柜台/檐枋。"""
    B.wall_panel(b, W - 2.0 * wt, h, wt, m["walls"], 0.0,
                 D / 2.0 - wt / 2.0, plinth_h)
    for sx in (-1.0, 1.0):
        B.wall_panel(b, D, h, wt, m["walls"],
                     sx * (W / 2.0 - wt / 2.0), 0.0, plinth_h, axis="Y")
    posts = [-W / 2.0 + 10.0, W / 2.0 - 10.0]
    if bays >= 3:
        posts.append(0.0)
    for px in posts:
        B.post(b, 18.0, h, "timber", px, yf0 + 8.0, plinth_h)
    B.beam(b, W + 8.0, 18.0, 18.0, "timber", 0.0, yf0 + 8.0,
           plinth_h + h - 18.0)
    cw = W - 2.0 * 26.0
    b.box_bottom((cw, 30.0, 82.0), (0.0, yf0 + 24.0), plinth_h,
                 "timber", bevel=B.BEV_MID)
    b.box_bottom((cw + 10.0, 34.0, 9.0), (0.0, yf0 + 24.0),
                 plinth_h + 82.0, "wood_light", bevel=B.BEV_BIG)
    B.awning_rail(b, cw * 0.9, yf0 + 2.0, plinth_h + h - 34.0, hooks=4)
