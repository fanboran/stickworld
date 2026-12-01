# -*- coding: utf-8 -*-
"""attach.py —— 部件挂载：按挂点表把标志件画到组合楼上（`composed.build_composition` 调）。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §2.3（部件）。组合器只给「哪个部件挂在哪一块的
第几个开间」（`compose(...)["parts"]`，每项 `{part, block, bay, opening, x[, style]}`，`x` 以格为单位、
原点 = 临街排最左端）；本文件把它换算成像素（`x × cell`），再按宿主块的**实做事实**（`built` 行的
`spec`）定高度 / 进深 / 尺寸，逐件调 `buildings.py` 里现成的部件函数。标志件（拱门 arch 与钟楼四件
lantern / dome / clock / bell）的定位与几何分别在 `portal.py`、`belfry.py`，本文件只接挂点、分派落笔。

坐标口径
    部件一律画在**组合坐标**里（块内坐标 + 该块的 `dx / dy / dz`，`built` 行给）。各块是各自
    `Builder` 出对象后 join 的，块内坐标不一样；组合坐标只有一套，挂在不同块上的部件才对得齐
    各自的前墙外皮与屋顶。部件对象自己不另做平移。挂在 crown（塔 / 穹顶）上的部件：x / y 由
    各 `_*()` 加 dx / dy，z 在 `plan()` 末尾统一补宿主块的 dz（`_Z_KEYS` 里的键；钟楼四件的 z 键
    不在其中，由 `belfry` 自己加好 dz）。

挂法（逐件；改口径要同批改本节与对应 `_*()`）
    porch        `door_pentice` 对正开间中心，贴墙侧檐口在门 / 大门楣之上 30（装不下就压到檐下 12，
                 仍高于开口顶 14）。坡角要比相机俯角陡，否则只看得到一块边板。`gate` 开间是谷仓 /
                 仓库的大门披檐：宽 = 开间宽 − 16，前伸更深。
    sign         `hang_sign_iron` 挂在门开间与相邻开间的界线上：门在左半边用右界线、在右半边用左界线、
                 正中（含双开间偏右的那间）用右界线。牌顶压在一层腰线之下（腰线 14 厚，再让出
                 铁座的 16），不越进上层。
    awning       `awning_rail` 横贯该开间，宽 = 开间宽 × 0.86。挂在 `stall` 开间的压在檐枋（18 厚、
                 顶在墙顶）之下 16——正是敞口段自带横杆那条线，本件比它宽到开间界线前，钩子只补两端
                 两个（中段自带横杆已有 4 个）；挂在门 / 窗开间的压在层间腰线之下 24，并让开一层窗楣。
    awning_canvas 条纹布棚（PB-12d）：挂在敞口开间顶（檐枋下的横杆线之上 8）或窗开间的窗楣之上 12，
                 宽 = 开间宽 × 0.94，前伸 58、外缘低 22，前缘垂三幅不等长布幔。`style="blue"`
                 用靛蓝条纹布（`canvas_stripe_blue`），不写用茜红条纹布（`canvas_stripe`）。
                 与 `awning` 分工：那个是道具层挂的**铁横杆**（布篷的挂点），本件是建筑自带的**布棚**。
    shop_window  `shop_window` 立在敞口开间里：台面架在敞口段柜台（柜身 82 + 台板 9）之上，窗头封檐
                 顶到自带横杆下皮（−2），两侧留 32 给前柱与墙垛。**不重复出柜台**——柜台沿用敞口段
                 那一段，本件只做框 / 玻璃 / 分格 / 台面外挑板，上檐封板关掉（檐枋就是顶带）。
    dormer       `roof_dormer` 挂在该开间中心的前坡上，中心在「屋脊 → 檐口」的 0.58 处（前脸略探出墙皮、
                 埋深 30 保证下缘不悬空）。宿主屋顶是 `gable`（山墙朝街）/ `stepped`（阶梯山墙）或
                 `shed`（单坡）时没有前坡，不挂并在实做表里记原因。
    chimney      炉口（`forge`）开间的落在炉体后肩（`buildings` 的炉口烟囱口径）；其余落在屋面里侧、
                 挂点开间的窗间墙正上方（x 取开间的左界线，夹进墙内不让柱身悬出墙皮），柱顶压到屋脊
                 之下 4（阶梯山墙再抬过 `roof_lift`——砖阶顶高过屋脊，不抬就整根藏在砖阶后）。单坡宿主
                 没有屋脊、高压边又压在邻块墙顶之下，柱顶压到高压边就整根埋掉——改挂低檐那一端的
                 界线（同样夹进墙内）。材质：茅草宿主 `stone_dark`，其余 `brick`；材质行写了
                 `chimney_mat` / `chimney_cap` 的族（乱石琢石）柱身 / 压顶按行。
    flag         `flag_pole` 立在屋脊线上、挂点开间中心处（山墙朝街的屋脊沿 Y、在块心）；杆脚埋进屋面 24。
                 单坡宿主没有屋脊（最高一条高压边正贴着邻块），不挂并记原因。宿主塔块上挂着灯亭 /
                 顶帽时（`belfry.stack_top`）改立到顶帽的顶尖上——留在屋脊上会和灯亭穿在一起。
    pilasters    `pilaster_strip` 每条挂点界线一根，从勒脚顶到檐口；砖石宿主 `white_stone`、木宿主
                 `timber`（材质行写了 `pilaster` 的族按行，如乱石琢石的石灰岩）。宿主贴建侧的最外一条界线不挂（会插进邻块）。有外挑（jetty）的宿主按层
                 分段贴各自的墙皮，不整根按一层墙皮走。
    arch        拱门 + 大台阶，挂在 `at` 点名的 door / gate 开口上、贴在墙前盖掉旧的平楣门套；尺寸 / 拱形
                 / 台阶见 `portal.py` 头注。门开间前立着柱廊门厅时不画（拱头会被它的檐枋挡掉）。
    lantern     塔顶灯亭，骑 role=tower 塔块的屋脊、以块心为心；`dome` 扣在灯亭檐口板上、`bell` 吊在
                 灯亭里、`clock` 落在塔身顶层的窗位上。四件的见天线 / 样式 / 比例见 `belfry.py` 头注。

标志件之间互相看
    `plan` 把整张挂点表与各块事实装进 `ctx` 传给各 `_*()`——顶帽找同塔的灯亭、旗让顶帽、拱门躲
    门廊，都不靠挂点表的书写顺序。

档表的两个用途
    `plan(comp, built, cell)` 是纯函数（不碰 Blender）：挂点表 → 实做表，每项 `{part, block, bay,
    opening, x, shown, note, …实做坐标}`。`attach_parts` 照实做表落笔并把它交给 `composed` 写进
    spec / cards.json。单测只跑 `plan`（系统 Python 没有 bpy）。
"""

import belfry
import portal
from shell_materials import SHELL_MATERIALS

#: 部件尺寸口径（px）。沿用 `buildings` 里同名部件的缺省值，集中在这里好一眼看全一栋楼的部件表。
PORCH_W = 104.0            # 门斗宽（`door_pentice` 缺省）
SIGN_W, SIGN_H = 52.0, 40.0
AWNING_FRAC = 0.86         # 雨篷横杆宽 / 开间宽
SHOP_MARGIN = 64.0         # 橱窗宽 = 开间宽 − 64（两侧各留 32 给前柱 / 墙垛）
DORMER_F = 0.58            # 老虎窗中心在「屋脊 → 檐口」上的位置（0 = 屋脊，1 = 檐口）
DORMER_H, DORMER_D, DORMER_RISE, DORMER_EMBED = 60.0, 46.0, 22.0, 30.0
CHIMNEY_W, CHIMNEY_D = 30.0, 28.0     # 与 `block.build_block` 的自动烟囱同宽
PILASTER_W = 16.0
FLAG_H = 250.0

#: 部件名 → 定坐标的函数（`recipes.PART_NAMES` 里接了的十四件；`lamp` 还没接）
_SITE = {}

#: 条纹布棚（PB-12d）的尺寸口径（px）
CANVAS_W_FRAC = 0.94        # 布棚宽 / 开间宽
CANVAS_DEPTH, CANVAS_DROP = 58.0, 22.0


def _r(v):
    """实做表里的浮点收到 0.1（cards.json 与指纹都按这个精度读）。"""
    return round(float(v), 1) if isinstance(v, float) else v


def _f1(spec):
    """一层墙顶（= 一层的上层地面；单层块就是檐口高）。腰线 / 敞口檐枋都挂在这一条上。"""
    zs = spec["floor_z"]
    return zs[1] if len(zs) > 1 else spec["eave_h"]


def _y_face(h, k=0):
    """第 k 层前墙外皮 y（组合坐标）。k = -1 取顶层。"""
    return h["spec"]["y_face"][k] + h["dy"]


def _ridge_y(h):
    """双坡顶的屋脊 y（顶层体块中心的 y）——屋脊沿 X，就在这一条上。"""
    return -h["spec"]["jetty"] / 2.0 + h["dy"]


def _roof_z(h, x, y):
    """双坡顶在 (x, y) 处的屋面高：檐口朝街按 y 取（屋脊沿 X）、山墙朝街 / 阶梯山墙按 x 取
    （屋脊沿 Y，阶梯只是前山墙的轮廓、屋面仍同 gable）。

    与 `buildings.gable_roof_z` / `block_roofs.gable.gable_front` 的屋面线同一式子——这里不 import
    bpy，纯函数版给部件定泛水裙 / 老虎窗的屋面高。"""
    sp = h["spec"]
    if sp["roof"] in ("gable", "stepped"):
        # 阶梯山墙的屋面两侧只留小坡缘（block_roofs.stepped.STEP_EDGE = 16；本文件是纯 Python，
        # 不 import 要 bpy 的 block_roofs，常数在这里照抄一份并在这条注释里对齐出处）
        half = sp["W"] / 2.0 + (16.0 if sp["roof"] == "stepped" else sp["overhang"])
        t = 1.0 - min(1.0, abs(x - h["dx"]) / max(1e-6, half))
    else:
        half = sp["depth"] / 2.0 + sp["overhang"]
        t = 1.0 - min(1.0, abs(y - _ridge_y(h)) / max(1e-6, half))
    return sp["eave_h"] + h["m"]["rise"] * max(0.0, t)


def _shed_z(h, x):
    """单坡顶在 x 处的屋面高（`block_roofs.shed_line` 的 z_out / z_in 线性插值）。"""
    sp = h["spec"]
    z_out, z_in = sp["shed_line"]
    s = 1.0 if h["row"].get("shed_side") == "right" else -1.0
    return z_out + (z_in - z_out) * (sp["W"] / 2.0 - s * (x - h["dx"])) / sp["W"]


def hosts(comp, built):
    """块 index → 部件施工用的事实（配方块 + 实做块事实 + 材质行 + 组合坐标平移量）。"""
    by_idx = dict((r["block"]["index"], r["block"]) for r in comp["blocks"])
    out = {}
    for row in built:
        blk = by_idx[row["index"]]
        sp = row["spec"]
        m = SHELL_MATERIALS[blk["material"]]
        if blk.get("roof_mat"):
            # 部件的屋面料跟宿主屋顶（老虎窗前坡 / 灯亭顶帽）：块 spec 的 roof_mat 覆盖也要跟，
            # 否则铜绿顶的公建顶着灰石板的顶帽。只换料，行里其余取数不动（同 block 侧）。
            m = dict(m, roof=blk["roof_mat"])
        out[row["index"]] = {
            "row": row, "spec": sp, "blk": blk, "material": blk["material"],
            "m": m,
            "bays": int(sp["bays"]), "bay_px": sp["W"] / float(sp["bays"]),
            "dx": row["dx"], "dy": row["dy"], "dz": row.get("dz", 0.0),
        }
    return out


def _opening(h, x_px):
    """挂点开间里的非窗开口 `(kind, x, w, z0, z1)`（最近的那个）；没有返回 None。

    `spec["openings"]` 是块内坐标，按像素距离挑最近的一个——同一块里同种开口至多一种（门一座、
    大门一座、炉口一个），挑最近即挂点自己那一间。"""
    best, best_d = None, None
    lx = x_px - h["dx"]
    for it in h["spec"]["openings"]:
        d = abs(it[1] - lx)
        if best_d is None or d < best_d:
            best, best_d = it, d
    return best if best_d is not None and best_d <= h["bay_px"] / 2.0 else None


def _porch(h, a, px, ctx=None):
    op = _opening(h, px)
    if op is None:
        return None, "挂点开间没有门 / 大门开口"
    kind, _lx, _ow, _z0, z1 = op
    sp = h["spec"]
    gate = kind == "gate"
    w = _r(h["bay_px"] - 16.0) if gate else min(PORCH_W, h["bay_px"] - 40.0)
    # 门斗的坡要比相机的俯角（20°）陡：坡角贴着俯角时只看得到一块边板，读不出"挑檐"
    depth, drop = (54.0, 28.0) if gate else (46.0, 28.0)
    z = max(min(z1 + 30.0, sp["eave_h"] - 12.0), z1 + 14.0)
    return dict(px=px, y=_y_face(h), z=z, w=w, depth=depth, drop=drop), ""


def _sign(h, a, px, ctx=None):
    sp = h["spec"]
    b, bays, bw = int(a["bay"]), h["bays"], h["bay_px"]
    # 门在左半边 → 右界线；在右半边 → 左界线；正中（含双开间偏右的那间）→ 右界线
    boundary = b + 1 if b <= (bays - 1) / 2.0 else b
    z_top = _f1(sp) - 34.0                  # 腰线下皮 −20 让给铁座（座顶 = 牌顶 + 16）
    if z_top - SIGN_H < sp["plinth_h"]:
        return None, "一层净高装不下招牌"
    return dict(px=-sp["W"] / 2.0 + boundary * bw + h["dx"], y=_y_face(h),
                z_top=z_top, w=SIGN_W, h=SIGN_H), ""


def _awning(h, a, px, ctx=None):
    sp = h["spec"]
    top1 = _f1(sp)
    w = _r(h["bay_px"] * AWNING_FRAC)
    if a.get("opening") == "stall":
        # 敞口段檐枋（18 厚、顶在墙顶）下皮 −16 正是敞口段自带横杆的那条线：挂在这条线上、
        # 比它宽到开间界线前（自带横杆两端各让 26），钩子只补两端两个（中段自带横杆已有 4 个）
        z, hooks = top1 - 34.0, 2
    else:
        z = top1 - 24.0                     # 层间腰线（14 厚）下皮 −10
        heads = [it[4] for it in sp["openings"]] + [w_["z1"] for w_ in sp["windows"]]
        if heads:
            z = max(z, max(heads) + 6.0)    # 不切一层窗楣
        hooks = max(4, int(round(w / 42.0)))
    if not sp["plinth_h"] + 60.0 < z < sp["eave_h"] - 4.0:
        return None, "一层腰线以下没有横杆的位置"
    return dict(px=px, y=_y_face(h), z=z, w=w, hooks=hooks), ""


def _awning_canvas(h, a, px, ctx=None):
    """条纹布棚的挂点（PB-12d）：敞口开间挂檐枋下、窗开间挂窗楣之上。

    宽度取开间宽 × 0.94（不压到邻间窗），前伸 / 下垂取 `CANVAS_DEPTH` / `CANVAS_DROP`。
    敞口开间：墙侧上沿压在敞口檐枋下 26——布棚前缘（再低 22）仍在一层橱窗上沿之上；
    窗开间：上沿取 `max(层高线−16, 最高洞口顶 + 12)`，布棚前缘不切窗楣。
    颜色按挂点的 `style`：`blue` = 靛蓝条纹布（酒馆），其余 = 茜红条纹布（店面）。
    """
    sp = h["spec"]
    w = _r(min(h["bay_px"] * CANVAS_W_FRAC, 246.0))
    if w < 96.0:
        return None, "开间太窄，装不下布棚"
    top1 = _f1(sp)
    if a.get("opening") == "stall":
        z = top1 - 26.0
    else:
        heads = [it[4] for it in sp["openings"]] + [w_["z1"] for w_ in sp["windows"]]
        z = max(top1 - 16.0, (max(heads) + 12.0) if heads else top1 - 16.0)
    if not sp["plinth_h"] + 70.0 < z - CANVAS_DROP < sp["eave_h"] - 4.0:
        return None, "一层没有装布棚的位置"
    cloth = "canvas_stripe_blue" if a.get("style") == "blue" else "canvas_stripe"
    return dict(px=px, y=_y_face(h), z=z, w=w, depth=CANVAS_DEPTH, drop=CANVAS_DROP,
                cloth=cloth, valance=max(3, int(round(w / 56.0)))), ""


def _shop_window(h, a, px, ctx=None):
    sp = h["spec"]
    if a.get("opening") != "stall":
        return None, "橱窗只挂敞口开间"
    top = sp.get("stall_counter_top")
    if top is None:
        return None, "宿主块没有敞口柜台"
    frame_top = _f1(sp) - 36.0              # 敞口段自带横杆下皮 −2
    z_sill = top + 3.0
    hh = frame_top - 15.0 - z_sill          # 窗头封檐 15 厚
    if hh < 26.0:
        return None, "敞口段净高装不下橱窗"
    w = h["bay_px"] - SHOP_MARGIN
    return dict(px=px, y=_y_face(h), z_sill=z_sill, h=_r(hh), w=_r(w),
                lights=max(3, int(round(w / 48.0)))), ""


def _dormer(h, a, px, ctx=None):
    sp = h["spec"]
    if sp["roof"] == "gable":
        return None, "山墙朝街的屋顶没有前坡"
    if sp["roof"] == "stepped":
        return None, "阶梯山墙的屋顶没有前坡"
    if sp["roof"] == "shed":
        return None, "单坡屋顶没有前坡"
    half = sp["depth"] / 2.0 + sp["overhang"]
    y = _ridge_y(h) - half * DORMER_F
    m = h["m"]
    return dict(px=px, y=y, roof_z=_roof_z(h, px, y),
                w=max(62.0, min(104.0, h["bay_px"] * 0.34)), h=DORMER_H,
                depth=DORMER_D, rise=DORMER_RISE, embed=DORMER_EMBED,
                mat=m["roof"], wall_mat=m.get("walls_upper") or m["walls"],
                frame_mat=m["frame"] or "timber"), ""


def _chimney(h, a, px, ctx=None):
    sp, m = h["spec"], h["m"]
    # 柱身料：材质行给了 chimney_mat 的族按行（乱石琢石族 = 主墙同料的石灰岩），其余茅草宿主 stone_dark、砖
    mat = m.get("chimney_mat") or ("stone_dark" if h["material"] == "thatch" else "brick")
    y = _y_face(h, -1) + sp["depth"] * 0.24    # 屋面里侧（block.py 自动烟囱同口径）
    op = _opening(h, px)
    if op is not None and op[0] == "forge":
        x = px                             # 炉口开间中心 = 炉体中心
        y = _y_face(h) + sp["D"] * 0.26    # 炉体后肩（见模块头注：老模具的 92 px 是给小进深定的）
        top = sp["eave_h"] + m["rise"] - 4.0
        roof = _roof_z(h, x, y)
    elif sp["roof"] == "shed":
        s = 1.0 if h["row"].get("shed_side") == "right" else -1.0
        bnd = int(a["bay"]) + 1 if s > 0 else int(a["bay"])
        x = -sp["W"] / 2.0 + bnd * h["bay_px"] - s * (CHIMNEY_W / 2.0 + 2.0) + h["dx"]
        top = sp["shed_line"][1] - 4.0     # 单坡：柱顶压到高压边（= 邻块墙顶）之下
        roof = _shed_z(h, x)
    else:
        x = -sp["W"] / 2.0 + int(a["bay"]) * h["bay_px"] + h["dx"]  # 开间的左界线 = 窗间墙
        x = max(min(x, sp["W"] / 2.0 + h["dx"] - CHIMNEY_W / 2.0 - 4.0),
                -sp["W"] / 2.0 + h["dx"] + CHIMNEY_W / 2.0 + 4.0)
        # 阶梯山墙的阶梯顶抬过了屋脊（block spec 的 roof_lift）：柱顶跟着抬，否则整根藏在砖阶后
        top = sp["eave_h"] + m["rise"] - 4.0 + (sp.get("roof_lift") or 0.0)
        roof = _roof_z(h, x, y)
    if top - roof < 8.0:
        return None, "柱顶压到屋脊 / 高压边后露不出可见段"
    return dict(px=x, y=y, top=top, roof=roof, mat=mat), ""


def _flag(h, a, px, ctx=None):
    sp = h["spec"]
    if sp["roof"] == "shed":
        # 单坡没有屋脊：最高的一条是高压边，而高压边正贴着邻块、柱脚会插进邻块屋面
        return None, "单坡屋顶没有屋脊，立不住旗"
    x = h["dx"] if sp["roof"] in ("gable", "stepped") else px   # 山墙朝街 / 阶梯山墙的屋脊沿 Y、在块心
    # 塔顶有灯亭 / 顶帽（`belfry.stack_top`）：旗杆立到顶帽的顶尖上，不和灯亭穿在一起。
    # stack_top 含 dz，而 plan 会给 z 键统一补 dz，这里先减回去。
    top = belfry.stack_top(h, ctx["anchors"]) if ctx else None
    if top is not None:
        return dict(px=x, y=_ridge_y(h), z=top - 6.0 - h["dz"], h=FLAG_H), ""
    return dict(px=x, y=_ridge_y(h), z=sp["eave_h"] + h["m"]["rise"] - 24.0, h=FLAG_H), ""


def _arch(h, a, px, ctx=None):
    op = _opening(h, px)
    if op is None or op[0] not in ("door", "gate"):
        return None, "挂点开间没有门 / 大门开口"
    x = op[1] + h["dx"]
    return portal.arch_site(h, op, a.get("style"),
                            porch=portal.porch_in_front(ctx["hosts"].values(), h, x))


def _lantern(h, a, px, ctx=None):
    return belfry.lantern_site(h, a.get("style"), ctx["anchors"])


def _dome(h, a, px, ctx=None):
    return belfry.dome_site(h, a.get("style"), ctx["anchors"])


def _clock(h, a, px, ctx=None):
    site, note = belfry.clock_site(h)
    if site is not None:                          # 钟面以挂点开间的窗位为心（不是块心）
        site["px"] = px
    return site, note


def _bell(h, a, px, ctx=None):
    return belfry.bell_site(h, ctx["anchors"])


def _pilaster(h, a, px, ctx=None):
    sp, b = h["spec"], int(a["bay"])
    closed = h["row"].get("closed", ())
    if (b == 0 and "left" in closed) or (b == h["bays"] and "right" in closed):
        return None, "贴建侧最外一条界线不挂（会插进邻块）"
    # 壁柱料：材质行给了 pilaster 的族按行（乱石琢石族 = 窗框同料的石灰岩），其余砖石宿主白石、木宿主木料
    return dict(px=px, y0=_y_face(h), y1=_y_face(h, -1), z0=sp["plinth_h"],
                z1=sp["eave_h"], z_split=_f1(sp),
                mat=h["m"].get("pilaster")
                or ("white_stone" if h["material"] in ("stone", "brick") else "timber")), ""


_SITE.update(porch=_porch, sign=_sign, awning=_awning, awning_canvas=_awning_canvas,
             shop_window=_shop_window, dormer=_dormer, chimney=_chimney, flag=_flag,
             pilasters=_pilaster, arch=_arch, lantern=_lantern, dome=_dome,
             clock=_clock, bell=_bell)

#: 实做表里的 z 坐标键：crown 上的宿主（塔 / 穹顶）整块被抬到宿主墙顶，挂在上面的部件
#: 全都要跟着加 `hosts()` 的 dz（x / y 已由各 `_*()` 各自加 dx / dy，z 统一在这里补）。
_Z_KEYS = ("z", "z_top", "z0", "z1", "z_split", "z_sill", "roof_z", "top")


def plan(comp, built, cell):
    """挂点表 → 实做表（纯函数，不碰 Blender）。

    每项 = 挂点原样（part / block / bay / opening / x）+ `shown`（这个变体真的画了没）+ `note`
    （没画的原因）+ 实做坐标（`px / y / z …`，见各 `_*()` 的返回值）。输出序 = 挂点表序；
    挂在被抬高块（crown）上的部件，各 z 坐标统一加该块的 dz。"""
    hs = hosts(comp, built)
    # ctx：整张挂点表与各块事实——标志件之间互相看（顶帽找同塔的灯亭、旗让顶帽、拱门躲门廊）
    ctx = {"anchors": comp.get("parts", ()), "hosts": hs}
    out = []
    for a in comp.get("parts", ()):
        item = {"part": a["part"], "block": a["block"], "bay": a["bay"],
                "opening": a.get("opening"), "x": a["x"], "shown": False, "note": ""}
        h = hs.get(a["block"])
        fn = _SITE.get(a["part"])
        if h is None:
            item["note"] = "宿主块不在组合里（未施工）"
        elif fn is None:
            item["note"] = "本批不接这个部件"
        else:
            site, note = fn(h, a, a["x"] * cell, ctx)
            item["note"] = note
            if site is not None:
                item["shown"] = True
                site = dict(site)
                if h["dz"]:
                    for k in _Z_KEYS:
                        if k in site and isinstance(site[k], (int, float)):
                            site[k] += h["dz"]
                item.update(dict((k, _r(v)) for k, v in site.items()))
        out.append(item)
    return out


def attach_parts(b, comp, built, cell):
    """按实做表把部件画进 `b`（部件专用 `Builder`，坐标一律组合坐标）。返回实做表。

    `b` = `buildings.Builder`；本文件顶注只 import 纯数据（单测能跑），bpy 侧的部件函数在这里
    才拿到——`buildings` 的导入放在函数里。"""
    import buildings as B
    items = plan(comp, built, cell)
    hs = hosts(comp, built)
    for it in items:
        if not it["shown"]:
            continue
        k = it["part"]
        if k == "porch":
            B.door_pentice(b, it["px"], it["y"], it["z"], w=it["w"],
                           depth=it["depth"], drop=it["drop"])
        elif k == "sign":
            B.hang_sign_iron(b, it["px"], it["y"], it["z_top"], w=it["w"], h=it["h"])
        elif k == "awning":
            B.awning_rail(b, it["w"], it["y"], it["z"], x=it["px"], hooks=it["hooks"])
        elif k == "awning_canvas":
            B.canvas_awning(b, it["px"], it["y"], it["z"], w=it["w"], depth=it["depth"],
                            drop=it["drop"], cloth=it["cloth"], valance=it["valance"])
        elif k == "shop_window":
            # 上檐封板关掉：敞口段的檐枋就是顶带（不叠第二道）
            B.shop_window(b, it["px"], it["w"], it["y"], it["z_sill"], it["h"],
                          lights=it["lights"], fascia=False)
        elif k == "dormer":
            B.roof_dormer(b, it["px"], it["y"], it["roof_z"], w=it["w"], h=it["h"],
                          depth=it["depth"], rise=it["rise"], embed=it["embed"],
                          mat=it["mat"], wall_mat=it["wall_mat"],
                          frame_mat=it["frame_mat"])
        elif k == "chimney":
            # 压顶料同柱身一样跟材质行（chimney_cap；没写 = 白石，同块生成器的自动烟囱）
            B.chimney(b, CHIMNEY_W, CHIMNEY_D, it["top"], it["mat"], it["px"], it["y"],
                      foot=0.0, cap_mat=hs[it["block"]]["m"].get("chimney_cap") or "white_stone",
                      cap=12.0, roof=it["roof"])
        elif k == "flag":
            B.flag_pole(b, it["px"], it["y"], it["z"], h=it["h"])
        elif k == "pilasters":
            # 有外挑的宿主：一层贴一层墙皮、上层贴外挑后的墙皮，不整根按一层墙皮走
            if it["z1"] > it["z_split"]:
                B.pilaster_strip(b, it["px"], it["y0"], it["z0"], it["z_split"],
                                 w=PILASTER_W, mat=it["mat"])
                B.pilaster_strip(b, it["px"], it["y1"], it["z_split"], it["z1"],
                                 w=PILASTER_W, mat=it["mat"])
            else:
                B.pilaster_strip(b, it["px"], it["y0"], it["z0"], it["z1"],
                                 w=PILASTER_W, mat=it["mat"])
        elif k in portal.PARTS:                   # 标志件：几何在 portal.py / belfry.py
            portal.draw(k, b, it)
        elif k in belfry.PARTS:
            belfry.draw(k, b, it, hs.get(it["block"]))
    return items
