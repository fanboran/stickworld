# -*- coding: utf-8 -*-
"""city_wall.py —— 城墙族建模（建筑管线·HD-2D 城市背景墙）。

城墙和城里的楼是同一家的东西：在 Blender 里用同一套 Builder 零件 / 材质库 / 日光建出来，
再走功能卡烘焙线（tests/dev/proto_hd2d/bake_outdoor.py）烘成卡。参考
`docs/images/gallery/03_city_town_top.png`：大块砌石墙身 + 墙顶垛口，楼与墙之间一整片空地。

族成员（卡名）：
    wall_back_a / wall_back_b   后墙段，8 格宽一段，立面朝镜头，一段段沿 x 接起来。
                                a = 中央扶壁 + 两道箭窗；b = 一孔盲拱 + 两道箭窗，交替铺破单调节奏。
    wall_side_r / wall_side_l   侧墙段，4 格深一段，沿纵深走（r = 墙在城右侧，外缘朝 +x）。
                                同一个截面转 90°。正交无偏航的相机下，沿纵深走的墙只露顶面
                                （走道 + 两条护墙顶）和外缘垛口朝镜头的正面——这是相机几何决定的，
                                不是建模偷懒；内立面永远看不到。
    wall_ramp_r / wall_ramp_l   侧墙的**远场坡道**（16 格深一张）：后田以远的地面按远场剖面
                                下倾（运行时 depth/hd2d_far_field.gd——国画式远景：越远的景物
                                屏幕上抬得越少），墙顶要跟着地面走。坡道 = 同一个截面铺 16 格，
                                再按剖面整体剪切：同一深度上的点等量下沉，所以垛口仍然竖直，
                                走道面顺坡下倾。
墙上的塔 / 门楼不另建模：直接用卡库里现成的 tower_w6 / gatehouse_w8 / mage_tower_w8 等
（它们的建模水平就是"城里普通建筑"的水平）。

截面（px；1 格 = 32）：勒脚 20 → 砌石墙身 → 压顶石带 → 走道面（石板）；
临城一侧矮护墙，外侧垛口；垛口周期 64（2 格），每段整数个，接缝处不断齿。

坐标与尺度：同管线口径 1 单位 = 1px、1 格 = 32；底 z=0；立面宽沿 X；正面朝 -Y。
"""

import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))

import bpy  # noqa: E402

import buildings as B  # noqa: E402
import materials as MATS  # noqa: E402

CELL = B.CELL
SEG_W = 8 * CELL            # 后墙段宽（8 格）
SEG_D = 4 * CELL            # 侧墙段深（4 格）
WALL_T = 90.0               # 墙厚（2.8 格）
WALL_H = 12 * CELL          # 走道面高（12 格）
PLINTH_H = 20.0             # 勒脚高
CORNICE_H = 10.0            # 压顶石带高
PARAPET_H = 18.0            # 临城矮护墙高
MERLON_H = 40.0             # 垛口高
MERLON_PITCH = 2 * CELL     # 垛口周期（2 格）
MERLON_W = 36.0             # 垛口宽
MERLON_D = 20.0             # 垛口厚

# ---- 远场坡道（与运行时 depth/hd2d_far_field.gd 同源，改一处须同改）----
RAMP_CELLS = 16             # 坡道长（格）：远场起点 z=−24 → 后墙 z=−40
FAR_RISE = 0.12             # 远场屏幕抬升率（格/格）；真透视 = sin 俯角
FAR_EASE_CELLS = 6.0        # 起坡过渡长（格）
TILT_DEG = 26.0             # 游戏相机俯角（与 bake_props.TILT 同值）

_MATS = {}


def _log(*a):
    print("[wall]", *a)
    sys.stdout.flush()


def _alive(m):
    try:
        return m.name is not None
    except ReferenceError:
        return False


# ---------------------------------------------------------------- 材质
def resolve(name):
    """装配层材质名 → 材质。三个墙族专名走调色实例，其余走材质库本名。"""
    if name in _MATS:
        m = _MATS[name]
        if _alive(m):
            return m
    if name == "wall_stone":
        # 比楼身的米黄方石冷一档、暗半档：城墙要压在楼群后面当背景，不能比楼还跳
        m = MATS.mat_stone(tint=(0.46, 0.455, 0.45), name="wall_stone")
    elif name == "wall_walk":
        m = MATS.mat_stone_flag(name="wall_walk")
    elif name == "wall_base":
        m = MATS.mat_stone(tint=(0.52, 0.51, 0.50), name="wall_base")
    else:
        return MATS.get(name)
    _MATS[name] = m
    return m


def install():
    """把材质解析接到装配层；换场景后材质缓存作废，重调一次即可。"""
    B.set_material_resolver(resolve)


# ---------------------------------------------------------------- 截面
def _section(b, length, along, outer, cap_near=False):
    """墙截面沿 `along` 轴（"x" 或 "y"）铺 length 长，原点居中、底 z=0。

    outer = +1 / -1：外侧在 along 的垂直轴上的朝向（后墙的外侧朝 +y；右 侧墙的外侧朝 +x）。
    cap_near：两端是否封端头面（沿纵深接龙的后段不要——前一段的卡会盖住，白占贴图）。
    """
    def box(size_u, size_v, u, v, z_bottom, h, mat, bevel=B.BEV_BIG):
        """size_u 沿墙长、size_v 横向；u 沿墙长坐标、v 横向坐标（外正）。"""
        if along == "x":
            b.box((size_u, size_v, h), (u, outer * v, z_bottom + h * 0.5), mat, bevel=bevel)
        else:
            b.box((size_v, size_u, h), (outer * v, u, z_bottom + h * 0.5), mat, bevel=bevel)

    half_t = WALL_T * 0.5
    box(length, WALL_T + 8.0, 0.0, 0.0, 0.0, PLINTH_H, "wall_base")
    body_h = WALL_H - CORNICE_H - PLINTH_H
    box(length, WALL_T, 0.0, 0.0, PLINTH_H, body_h, "wall_stone")
    # 腰线：半高一道白石带，破整面墙的单色
    box(length, WALL_T + 6.0, 0.0, 0.0, PLINTH_H + body_h * 0.52, 8.0, "white_stone",
        bevel=B.BEV_SMALL)
    box(length, WALL_T + 14.0, 0.0, 0.0, WALL_H - CORNICE_H, CORNICE_H, "white_stone",
        bevel=B.BEV_MID)
    box(length, WALL_T - 4.0, 0.0, 0.0, WALL_H, 3.0, "wall_walk", bevel=None)
    # 临城矮护墙
    box(length, 14.0, 0.0, -(half_t - 7.0), WALL_H, PARAPET_H, "wall_stone", bevel=B.BEV_SMALL)
    # 外侧垛口：两端各留半格，周期 2 格，接缝处不断齿
    n = int(round(length / MERLON_PITCH))
    step = length / float(n)
    for i in range(n):
        u = -length * 0.5 + step * (i + 0.5)
        box(MERLON_W, MERLON_D, u, half_t - MERLON_D * 0.5, WALL_H, MERLON_H, "wall_stone",
            bevel=B.BEV_BIG)
        box(MERLON_W + 6.0, MERLON_D + 6.0, u, half_t - MERLON_D * 0.5, WALL_H + MERLON_H - 5.0,
            6.0, "white_stone", bevel=B.BEV_SMALL)
    if cap_near:
        box(4.0, WALL_T, -length * 0.5 + 2.0, 0.0, 0.0, WALL_H, "wall_stone", bevel=None)


def _reach(shadow, half_len):
    """卡底边的接地前伸（格）：[从墙体近端面起算, 从墙段中线起算]。
    烘进卡的接触影朝镜头铺出 cap，卡的可视底边落在影的外沿上而不是墙脚——
    运行时落卡要把它折算回来，墙脚才落在墙线上。"""
    cap = float(shadow["cap"]) if shadow else 0.0
    return [round(cap / CELL, 3), round((half_len + cap) / CELL, 3)]


def assemble_wall_back(variant="a"):
    """后墙段（8 格）：截面沿 x + 立面细节。返回 (object, spec)。"""
    b = B.Builder("city_wall_back_" + variant)
    shadow = B.contact_shadow(b, SEG_W, WALL_T, x=0.0, y=0.0, spread=30.0)
    _section(b, SEG_W, "x", +1.0)
    front = -WALL_T * 0.5
    if variant == "a":
        B.buttress(b, 0.0, front - 10.0, PLINTH_H, 36.0, WALL_H - CORNICE_H - PLINTH_H,
                   depth=26.0, mat="wall_stone", cap_h=10.0)
        for sx in (-1.0, 1.0):
            B.arrow_slit(b, sx * 72.0, front - 2.0, PLINTH_H + 150.0, mat="cavity",
                         frame="white_stone")
    else:
        B.blind_arch(b, 0.0, front, PLINTH_H + 26.0, 150.0, 250.0, head=60.0, mat="cavity",
                     ring="white_stone")
        for sx in (-1.0, 1.0):
            B.arrow_slit(b, sx * 100.0, front - 2.0, PLINTH_H + 190.0, mat="cavity",
                         frame="white_stone")
    ob = b.to_object()
    return ob, {"def": "wall_back", "variant": variant, "w": SEG_W, "d": WALL_T,
                "h": WALL_H, "reach": _reach(shadow, WALL_T * 0.5)}


def assemble_wall_side(hand="r"):
    """侧墙段（4 格深，沿 y）。hand="r" 墙在城右（外缘朝 +x）；"l" 镜像。返回 (object, spec)。"""
    b = B.Builder("city_wall_side_" + hand)
    shadow = B.contact_shadow(b, WALL_T, SEG_D, x=0.0, y=0.0, spread=30.0)
    _section(b, SEG_D, "y", +1.0 if hand == "r" else -1.0)
    ob = b.to_object()
    return ob, {"def": "wall_side", "hand": hand, "w": WALL_T, "d": SEG_D,
                "h": WALL_H, "reach": _reach(shadow, SEG_D * 0.5)}


def far_drop(cells_far):
    """离坡道近端 cells_far 格处的地面下倾（px）。与 hd2d_far_field.drop 同式：
    坡度在 FAR_EASE_CELLS 内 smoothstep 升到满坡，满坡 = (sin 俯角 − FAR_RISE) / cos 俯角。"""
    t = math.radians(TILT_DEG)
    full = (math.sin(t) - FAR_RISE) / math.cos(t)
    d, e = float(cells_far), FAR_EASE_CELLS
    if d <= 0.0:
        return 0.0
    s = d - e * 0.5 if d >= e else d ** 3 / e ** 2 - d ** 4 / (2.0 * e ** 3)
    return full * s * CELL


def _shear_far(ob, y_near):
    """按远场剖面剪切：离近端（y = y_near，Blender 的 +y 是远离镜头方向）越远、整体越低。
    同一深度上的点等量下沉——垛口、端面这类竖直件不倾斜，走道面顺坡下倾。"""
    me = ob.data
    for v in me.vertices:
        v.co.z -= far_drop((v.co.y - y_near) / CELL)
    me.update()


def assemble_wall_ramp(hand="r"):
    """侧墙远场坡道（16 格深一张）：截面沿 y 铺开后按远场剖面剪切。近端在平地标高，
    与平地段的侧墙卡同高相接；远端落到后墙墙脚。返回 (object, spec)。"""
    length = RAMP_CELLS * CELL
    b = B.Builder("city_wall_ramp_" + hand)
    # 接触影外扩与 4 格侧墙段同宽（外扩按长度 12% 封顶会随长度涨）：两段卡的卡底前伸一致
    shadow = B.contact_shadow(b, WALL_T, length, x=0.0, y=0.0, spread=11.0)
    _section(b, length, "y", +1.0 if hand == "r" else -1.0)
    ob = b.to_object()
    _shear_far(ob, -length * 0.5)
    return ob, {"def": "wall_ramp", "hand": hand, "w": WALL_T, "d": length,
                "h": WALL_H, "reach": _reach(shadow, length * 0.5)}


ASSEMBLERS = {
    "wall_back_a": lambda: assemble_wall_back("a"),
    "wall_back_b": lambda: assemble_wall_back("b"),
    "wall_side_r": lambda: assemble_wall_side("r"),
    "wall_side_l": lambda: assemble_wall_side("l"),
    "wall_ramp_r": lambda: assemble_wall_ramp("r"),
    "wall_ramp_l": lambda: assemble_wall_ramp("l"),
}
