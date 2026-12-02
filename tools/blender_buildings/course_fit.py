# -*- coding: utf-8 -*-
"""course_fit.py —— 砌体墙面的 V 向「整数层」拟合（纯 Python，不 import bpy，可单测）。

问题：材质用世界坐标做盒式投影（`Builder.poly` 写 U=世界 X、V=世界 Z/32），砖层/石层的
横缝相位跟着块高走。墙顶、墙底、腰线底部这些**水平截断线**因此落在砌块中间——砖墙顶上
露半截砖、腰线下露一条碎砖，是「截断落不到砖缝」的直接原因。

做法：只改 V，不改 U、不改几何。把每段可见墙带 `[z0, z1]` 映射到**整数层**：
    n = round((z1 - z0) / 层高)          # 取最近整数层，最多压缩/拉伸半层
    v = (z - z0) / 32 * n * 层高_uv / (z1 - z0)
于是 z0 与 z1 都落在层缝上，层高只被调整到「恰好整数层」，单块砌块本身的宽高比不变
（n 层均分整段，逐层缩放 ≤ 半层 / n，常见 1~2%）。层高与砌块尺寸的换算见
`materials.uv_cm` / `hand_stone.MATS`。

墙带（bands）由 `block.build_block` 按层高、腰线厚、檐口压条位置给出：一层墙带 = 该层
墙面的可见上下沿；腰线盖住的那条带不进可见范围（墙带顶 = 下一层地面 − 腰线厚）。
阶梯山墙每一级单独一条带（级顶压白石，级与级之间的相位重置被压顶盖住）。

容差：`BAND_TOL` —— 一段高度与最近整数层的相对误差超过 12% 就不拟合（保持世界坐标）。
小构件（窄窗券石、薄线脚）本来就不到一层，拟合会把砌块压扁，宁可让它按世界坐标切。

纯函数约定（单测直接调）：
    course_px(mat) / course_uv(mat)   一层砌块在 1x 像素 / UV 单位里的高
    band_scale(z0, z1, mat)           → n 或 None（容差外）
    fit_v(z, z0, z1, mat)             → 拟合后的 V（z0 → 0，z1 → n·course_uv）
    pick_band(z, bands)               → 包含 z 的带；不在任何带里时取最近的一条
    fit_face(mat, nz, zs, bands_by_mat, enabled=True)
                                      → 逐点 V 列表（None = 不改）；`enabled=False`
                                      是变异用开关（关掉对齐，断言必须报红）
"""

from __future__ import annotations

#: 1 UV 单位 = 1 格 = 32 世界单位（px），与 `materials.M_PER_UV` 同一锚
UV_PER_PX = 1.0 / 32.0

#: 参与 V 拟合的材质名（装配名，alias 之前的名字）→ 一层砌块高（米）。
#: 砖 = 8 cm（`materials._b_brick` 的 uv_cm(8.0) 周期，含灰缝）；
#: 乱石主墙 = 2.45 m / 5 层 = 49 cm（`hand_stone.MATS` rows=5、TILE_V_M=2.45）。
COURSE_M = {
    "brick": 0.08,
    "limestone": 2.45 / 5.0,
}
#: `materials.M_PER_UV` 的镜像（材质的 1 UV = 0.42 m）；这里不 import materials（它要 bpy）
M_PER_UV = 0.42
#: 最近整数层与可见墙带高度的相对误差上限：超过就放弃拟合（小构件不被压扁）
BAND_TOL = 0.12
#: 变异开关（单测把对齐关掉，断言必须失败）；生产路径恒 True
ALIGN = True


def course_uv(mat):
    """一层砌块在 UV 单位里的高（砖 0.08 m → 0.190476 UV）。"""
    return COURSE_M[mat] / M_PER_UV


def course_px(mat):
    """一层砌块在 1x 像素里的高（1 UV = 32 px）。"""
    return course_uv(mat) * 32.0


def band_scale(z0, z1, mat):
    """可见墙带 `[z0, z1]` 拟合到最近整数层的层数 n；误差超过 `BAND_TOL` 返回 None。

    返回值 n ≥ 1；n=0 只有 z1 ≤ z0 的退化带才会出现，这里同样返回 None。
    """
    span = float(z1) - float(z0)
    if span <= 1e-6 or mat not in COURSE_M:
        return None
    px = course_px(mat)
    n = max(1, int(round(span / px)))
    if abs(n * px / span - 1.0) > BAND_TOL:
        return None
    return n


def fit_v(z, z0, z1, mat):
    """世界高度 z → 拟合后的 V（只用于已经通过 `band_scale` 的带）。

    z0 落在层缝上（V=0），z1 落在层缝上（V=n·course_uv）；带外按同一斜率外推，
    供山墙三角 / 烟囱等从墙带顶继续向上的面共用同一套层线。
    """
    n = band_scale(z0, z1, mat)
    if n is None:
        raise ValueError("墙带 %.3f~%.3f 与 %s 的整数层拟合误差超过容差" % (z0, z1, mat))
    return (float(z) - float(z0)) * n * course_uv(mat) / (float(z1) - float(z0))


def pick_band(z, bands):
    """包含 z 的带；不在任何带里时取距离最近的一条（山墙 / 烟囱按墙带斜率外推）。"""
    if not bands:
        return None
    for b in bands:
        if float(b[0]) - 1e-6 <= z <= float(b[1]) + 1e-6:
            # 多条带重叠（阶梯级压顶交界）取最窄的一条：级带优先于整层墙带
            best = b
            for c in bands:
                if float(c[0]) - 1e-6 <= z <= float(c[1]) + 1e-6 and \
                        (float(c[1]) - float(c[0])) < (float(best[1]) - float(best[0])):
                    best = c
            return best
    def dist(b):
        return min(abs(z - float(b[0])), abs(z - float(b[1])))
    return min(bands, key=dist)


def fit_face(mat, nz, zs, bands_by_mat, enabled=True):
    """一张面的逐点 V（None = 不改）。

    * 非 `COURSE_M` 材质 / 水平面（|nz| ≥ 0.5，墙顶、地面、压顶的顶面）不动；
    * 取面心的 z 选带；带外取最近带、按同一斜率外推（山墙三角、烟囱上段）；
    * 带的拟合误差超过容差时不动（小券石、薄线脚不被压扁）。
    """
    if not enabled or mat not in COURSE_M:
        return None
    if abs(float(nz)) >= 0.5:
        return None
    bands = bands_by_mat.get(mat) if bands_by_mat else None
    if not bands:
        return None
    zc = sum(float(z) for z in zs) / float(len(zs))
    band = pick_band(zc, bands)
    if band is None:
        return None
    z0, z1 = float(band[0]), float(band[1])
    n = band_scale(z0, z1, mat)
    if n is None:
        return None
    k = n * course_uv(mat) / (z1 - z0)
    return [(float(z) - z0) * k for z in zs]
