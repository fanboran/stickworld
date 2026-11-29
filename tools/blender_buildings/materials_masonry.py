# -*- coding: utf-8 -*-
"""materials_masonry.py —— 石砖砌体（方石料）的砌块场与石形（纯逻辑 + 节点片段）。

`materials._b_masonry` 的旧格（`_cells`）出的是**直边矩形料石**：缝位抖动按「格」取值，相邻两格
各抖各的，缝会时宽时窄、时而整条消失；也没有圆角、崩角与逐块凹凸。本文件给
`_b_masonry(cfg['round'] > 0)` 的调用方（`stone` 石砖墙，勒脚经 tint 派生）另一套砌法——出的是
圆角长条料石、错缝的**石砖**，是与乱石琢石混排的点缀类型；城镇主流的乱石琢石是贴图材质
`limestone` / `bluestone`（`materials.MASONRY_TEX`），不在本文件：

* **缝位一致的砌块场**（`stone_field`）：竖缝位置只由「缝的整数序号 × 层号」决定——缝两侧的石块
  读到同一个位置，缝宽处处等于规格；块长 = 名义块长 × (1 ± jitter/2)。层间错缝 = 奇数层错半块 +
  每层微扰：相邻层的缝天然隔开 ≥ stagger − ROW_PHASE_JITTER − jitter/2 倍块长，不必逐缝查邻层。
* **圆角矩形 SDF**（`rounded_sdf`）：到石块轮廓的内向距离（< 0 = 在缝里）——矩形四边各让开半缝宽后
  四角倒 r；崩角 = 该角半径再加 3~6 cm（`chip_mask` 每块每角独立掷）。
* **逐块三档**（`tier_of`）：约 22% 凸 / 56% 平 / 22% 凹。

**同一份算式出两种后端**：`stone_field` / `rounded_sdf` 只通过「算术后端」（`Kit`）做四则、取整与
哈希，输入包成可做运算符重载的 `E`。Blender 里用 `NodeKit`（每个运算 = 一枚节点），单测里用
`NumKit`（numpy 直接算数值）——单测验证的砌法与渲出来的是同一份逻辑，不是另抄的模型。本文件
**不 import bpy**，Blender 之外可直接 import 做单测；只有 `masonry_rounded`（拼整套材质节点）在
函数内才取 `materials` 的调色与做旧收尾。哈希：节点端是整数格点上的 White Noise，数值端是整数
混合函数 splitmix64——两者只需「同格同值、异格异值」的确定性，数值不必逐位相同。
"""
import math

import numpy as np

#: 层间错缝的每层相位微扰幅度（块长单位）。相邻层竖缝的最小间隔 =
#: stagger − 本值 − jitter/2（stagger 0.5 / 本值 0.10 / jitter 0.6 → 0.10 倍块长 ≈ 8.5 cm），
#: 要它是正的：stagger > 本值 + jitter/2。单测 `test_joint_gap_bound` 钉着这条。
ROW_PHASE_JITTER = 0.10

SEAM_COL = (0.012, 0.009, 0.007)        #: 干砌深缝的缝底色（线性 RGB，深褐黑）


# ---------------------------------------------------------------- 表达式与算术后端
class E:
    """算术表达式：持有后端 `k` 与值 `v`（节点端 = 输出插口，数值端 = 数 / ndarray）。"""

    __slots__ = ("k", "v")

    def __init__(self, k, v):
        self.k = k
        self.v = v

    def _raw(self, o):
        return o.v if isinstance(o, E) else o

    def __add__(self, o):
        return E(self.k, self.k.add(self.v, self._raw(o)))

    def __radd__(self, o):
        return E(self.k, self.k.add(self._raw(o), self.v))

    def __sub__(self, o):
        return E(self.k, self.k.sub(self.v, self._raw(o)))

    def __rsub__(self, o):
        return E(self.k, self.k.sub(self._raw(o), self.v))

    def __mul__(self, o):
        return E(self.k, self.k.mul(self.v, self._raw(o)))

    def __rmul__(self, o):
        return E(self.k, self.k.mul(self._raw(o), self.v))

    def __truediv__(self, o):
        return E(self.k, self.k.div(self.v, self._raw(o)))

    def __rtruediv__(self, o):
        return E(self.k, self.k.div(self._raw(o), self.v))

    def __neg__(self):
        return E(self.k, self.k.sub(0.0, self.v))

    def __abs__(self):
        return E(self.k, self.k.abs_(self.v))


def _raw(a):
    return a.v if isinstance(a, E) else a


def _kit(*args):
    for a in args:
        if isinstance(a, E):
            return a.k
    return NUM


def _out(k, val):
    """按后端包装：节点端包回 E，数值端裸值。"""
    return E(k, val) if isinstance(k, NodeKit) else val


M64 = np.uint64(0xFFFFFFFFFFFFFFFF)      # 2^64 − 1：回绕掩码


def _splitmix(key):
    """splitmix64（numpy uint64 向量化；溢出按 2^64 回绕）。"""
    with np.errstate(over='ignore'):          # 标量 uint64 相乘回绕时会报 overflow 警告，正是要的回绕
        z = (key + np.uint64(0x9E3779B97F4A7C15)) & M64
        z = ((z ^ (z >> np.uint64(30))) * np.uint64(0xBF58476D1CE4E5B9)) & M64
        z = ((z ^ (z >> np.uint64(27))) * np.uint64(0x94D049BB133111EB)) & M64
        return z ^ (z >> np.uint64(31))


def _hash2(x, y, seed):
    """整数格点哈希 → [0,1)：三分量各取 20 位打包后过 splitmix64（seed 先按千分位取整）。"""
    i = np.rint(np.asarray(x, dtype=np.float64)).astype(np.int64).astype(np.uint64)
    j = np.rint(np.asarray(y, dtype=np.float64)).astype(np.int64).astype(np.uint64)
    s = np.uint64(int(round(seed * 1000.0)))
    key = (i & np.uint64(0xFFFFF)) | ((j & np.uint64(0xFFFFF)) << np.uint64(20)) \
        | ((s & np.uint64(0xFFFFF)) << np.uint64(40))
    z = _splitmix(key)
    return (z & np.uint64(0xFFFFFFFF)).astype(np.float64) / 4294967296.0


class NumKit:
    """数值后端（单测 / 离线核对）：numpy 逐元素运算。"""

    @staticmethod
    def add(a, b):
        return a + b

    @staticmethod
    def sub(a, b):
        return a - b

    @staticmethod
    def mul(a, b):
        return a * b

    @staticmethod
    def div(a, b):
        return a / b

    @staticmethod
    def abs_(a):
        return np.abs(a)

    @staticmethod
    def mn(a, b):
        return np.minimum(a, b)

    @staticmethod
    def mx(a, b):
        return np.maximum(a, b)

    @staticmethod
    def flr(a):
        return np.floor(a)

    @staticmethod
    def frc(a):
        return a - np.floor(a)

    @staticmethod
    def sgn(a):
        return np.sign(a)

    @staticmethod
    def pyth(a, b):
        return np.hypot(a, b)

    @staticmethod
    def step(a, e):
        return np.asarray(a > e, dtype=np.float64)

    @staticmethod
    def lt(a, e):
        return np.asarray(a < e, dtype=np.float64)

    @staticmethod
    def h2(x, y, seed):
        return _hash2(x, y, seed)

    @staticmethod
    def h1(x, seed):
        return _hash2(x, 0.0, seed)


class NodeKit:
    """节点后端：每个运算 = 一枚 Blender Math 节点（`materials.B`），哈希 = 3D White Noise。"""

    def __init__(self, b):
        self.b = b

    def add(self, a, c):
        return self.b.op('ADD', a, c)

    def sub(self, a, c):
        return self.b.op('SUBTRACT', a, c)

    def mul(self, a, c):
        return self.b.op('MULTIPLY', a, c)

    def div(self, a, c):
        return self.b.op('DIVIDE', a, c)

    def abs_(self, a):
        return self.b.op('ABSOLUTE', a)

    def mn(self, a, c):
        return self.b.mn(a, c)

    def mx(self, a, c):
        return self.b.mx(a, c)

    def flr(self, a):
        return self.b.flr(a)

    def frc(self, a):
        return self.b.frc(a)

    def sgn(self, a):
        return self.b.op('SIGN', a)

    def pyth(self, a, c):
        # sqrt(a² + b²)：Math 节点没有勾股运算（写 'PYTHAGORAS' 会被 B.nd 的 try/except 吞掉、节点停在
        # ADD → 四角成了 45° 倒角），走 Vector Math 的 LENGTH；它的 Value 输出口在这版 Blender 排在
        # 第 1 位（第 0 位是停用的 Vector），`B.vop` 取 outputs[0] 会拿到空向量 → 整面黑，所以按名字取
        n = self.b.nd('ShaderNodeVectorMath', operation='LENGTH')
        self.b._in(n.inputs[0], self.b.vec(a, c, 0.0))
        return n.outputs['Value']

    def step(self, a, e):
        return self.b.step(a, e)        # a > e → 1

    def lt(self, a, e):
        return self.b.lt(a, e)          # a < e → 1

    def h2(self, x, y, seed):
        return self.b.h2(x, y, seed)

    def h1(self, x, seed):
        return self.b.h1(x, seed)


NUM = NumKit()


def _f1(name):
    def g(a):
        k = _kit(a)
        return _out(k, getattr(k, name)(_raw(a)))
    return g


def _f2(name):
    def g(a, b):
        k = _kit(a, b)
        return _out(k, getattr(k, name)(_raw(a), _raw(b)))
    return g


flr = _f1('flr')
frc = _f1('frc')
sgn = _f1('sgn')
mn = _f2('mn')
mx = _f2('mx')
pyth = _f2('pyth')
step = _f2('step')
lt = _f2('lt')


def h1(x, seed):
    k = _kit(x)
    return _out(k, k.h1(_raw(x), seed))


def h2(x, y, seed):
    k = _kit(x, y)
    return _out(k, k.h2(_raw(x), _raw(y), seed))


# ---------------------------------------------------------------- 砌块场
def stone_field(u, v, cw, ch, stagger, jitter, seed):
    """缝位一致的错缝砌块场。u / v 是 E（UV），cw / ch / stagger / jitter / seed 是数值。

    * 层：`sv = v/ch`，层号 row = floor(sv)，层内高 fv ∈ [0,1)；
    * 层相位：偶数层 0、奇数层错 `stagger` 块，每层再 ±ROW_PHASE_JITTER/2 微扰；
    * 竖缝 k 的位置 = k + (哈希(k,row) − 0.5)·jitter/2（块长单位）——**只由缝序号与层号定**，
      所以块长 ∈ [1 − jitter/2, 1 + jitter/2] × 名义块长；
    * x 落在哪块：名义格 n0 = floor(x)，n0 号缝是它的左缝、n0+1 号缝是右缝；x 越过左缝归
      上一块、不小于右缝归下一块。fu = 在**本块实际跨度**里的归一化位置，W = 块长（块长单位）。

    返回 dict（值都是 E）：row / fv / col / fu / W / rand / rand2 / rand3 / rand4。
    """
    sv = v / ch
    row = flr(sv)
    fv = sv - row
    phase = frc(row * 0.5) * 2.0
    o_row = phase * stagger + (h1(row, 5.0 + seed) - 0.5) * ROW_PHASE_JITTER
    x = u / cw - o_row
    n0 = flr(x)
    jh = jitter * 0.5
    p = [(n0 + m) + (h2(n0 + m, row, 7.0 + seed) - 0.5) * jh for m in (-1, 0, 1, 2)]
    left = lt(x, p[1])                  # x < 左缝 → 归上一块
    right = 1.0 - lt(x, p[2])           # x ≥ 右缝 → 归下一块
    col = n0 - left + right
    # 本块的实际左右缝：不越界 = n0 / n0+1 号；越左缝 = 上一块（n0−1 / n0 号）；越右缝 = 下一块（n0+1 / n0+2 号）
    L = p[1] + left * (p[0] - p[1]) + right * (p[2] - p[1])
    R = p[2] + left * (p[1] - p[2]) + right * (p[3] - p[2])
    W = R - L
    fu = (x - L) / W
    return dict(row=row, fv=fv, col=col, fu=fu, W=W, x=x,
                rand=h2(col, row, 1.0 + seed), rand2=h2(col, row, 2.0 + seed),
                rand3=h2(col, row, 3.0 + seed), rand4=h2(col, row, 4.0 + seed))


def rounded_sdf(fu, fv, W, cw, ch, r, sh, chip_here=0.0, chip_amt=None):
    """圆角矩形的有向距离（内向为正，UV 单位；< 0 = 在缝里）。

    石块矩形 = 本块跨度 [0,W]×[0,1]（块长单位；W·cw = 实际宽，ch = 层高），四周各让开半缝宽
    `sh` 后四角倒 `r`。`chip_here`（本点所在角是否崩，0/1）为 1 时半径再加 `chip_amt`。
    """
    r_c = r + chip_here * (chip_amt if chip_amt is not None else 0.0)     # 本角半径（崩角后更大）
    r_eff = r_c + sh                                   # 矩形四边各让开半缝宽后再倒角
    qx = (abs(fu - 0.5) - 0.5) * (W * cw) + r_eff
    qy = (abs(fv - 0.5) - 0.5) * ch + r_eff
    m_x, m_y = mx(qx, 0.0), mx(qy, 0.0)
    return (r_c - pyth(m_x, m_y)) - mn(mx(qx, qy), 0.0)      # 圆角框 SDF 取负（内向为正）


def tier_of(rand4, p_proud=0.22, p_recessed=0.22):
    """逐块三档：返回 (proud, recessed) 两个 0/1——约 22% 凸 / 56% 平 / 22% 凹。"""
    return lt(rand4, p_proud), step(rand4, 1.0 - p_recessed)


def chip_mask(col, row, X, Y, seed, prob):
    """崩角：每块每角独立掷（哈希(块×4+角号, 层) < prob），返回 (本角崩 0/1, 加成比例 0~1)。"""
    cid = step(X, 0.0) + step(Y, 0.0) * 2.0
    hc = h2(col * 4.0 + cid, row, 8.0 + seed)
    return lt(hc, prob), frc(hc * 7.31)


# ---------------------------------------------------------------- Blender 侧：整套材质节点
def masonry_rounded(b, gi, cfg, wear, u, v):
    """石砖砌体（圆角方石料、错缝）的整套节点（`materials._b_masonry` 在 `cfg['round'] > 0` 时转来这里）。

    cfg 长度项与 cw / ch / jw 同为 UV：`round` 圆角半径 / `jw` 缝宽 / `bevel` 倒角带宽（缺省
    2.6×jw）；`chip` 崩角概率（加成半径 3~6 cm）/ `relief` 凹凸幅度 / `dirt` 风化脏斑倍率；
    `seam` 缝底色（缺省 SEAM_COL）。调色项（lo / hi / warm / warm_hi）与做旧收尾同旧路。
    """
    import materials as M          # 延迟导入：本文件在 Blender 之外要能 import 做单测
    k = NodeKit(b)
    cw, ch, jw, seed = cfg['cw'], cfg['ch'], cfg['jw'], cfg['seed']
    c = stone_field(E(k, u), E(k, v), cw, ch, cfg.get('stagger', 0.5), cfg['jitter'], seed)
    fu, fv, row, col, W = c['fu'], c['fv'], c['row'], c['col'], c['W']
    r1, r2, r3, r4 = c['rand'], c['rand2'], c['rand3'], c['rand4']
    r5 = h2(col, row, 9.0 + seed)                       # 平面块的小起伏
    X, Y = fu - 0.5, fv - 0.5
    if cfg.get('chip', 0.0) > 0.0:
        here, unit = chip_mask(col, row, X, Y, seed, cfg['chip'])
        d_in = rounded_sdf(fu, fv, W, cw, ch, cfg['round'], jw * 0.5,
                           here, (1.0 + unit) * M.uv_cm(3.0))
    else:
        d_in = rounded_sdf(fu, fv, W, cw, ch, cfg['round'], jw * 0.5)
    proud, rec = tier_of(r4)

    # 调色：逐块明暗（lo~hi）/ 深石 / 暖石 / 石面斑驳——同旧路的次序与权度
    mott = b.noise(b.vec(b.mul(u, 5.0), b.mul(v, 5.0), 7.0), 1.0, 6.0, 0.6)
    col_c = b.mixc(r1.v, cfg['lo'], cfg['hi'])
    col_c = b.mixc(b.lin(r2.v, 0.78, 0.98, 0.0, 0.58), col_c, b.mul_c(col_c, 0.66))
    col_c = b.mixc(b.lin(r3.v, 0.0, 0.38, 0.0, cfg.get('warm_hi', 0.60)), col_c, cfg['warm'])
    col_c = b.mixc(b.lin(mott, 0.28, 0.78, 0.0, 0.45), col_c, b.mul_c(col_c, 0.78))
    # 三档凹凸的色读法：凸块受光面略暖白、凹块略暗冷
    col_c = b.mixc(b.mul(proud.v, 0.30), col_c, (0.940, 0.890, 0.790))
    col_c = b.mixc(rec.v, col_c, b.mul_c(col_c, (0.820, 0.850, 0.910)))
    # 倒角带：上缘受光 / 下缘暗（圆润的肩部；真实受光由 Bump 出，这里是低分辨率下的补读）。
    # 凹块的上缘在上一块石头的阴影里 → 不但不亮，反而压暗；凸块的上缘受光更足
    bev = cfg.get('bevel', jw * 2.6)
    t_h = b.lin(d_in.v, 0.0, bev, 0.0, 1.0)
    t_inv = b.sub(1.0, t_h)
    prof = b.sub(1.0, b.mul(t_inv, t_inv))               # 1 − (1 − t)²：缝底陡、石面处收平
    bevel = b.mul(t_inv, b.step(d_in.v, 0.0))
    top = b.step(Y.v, 0.0)
    bot = b.lt(Y.v, 0.0)
    lit = b.mul(b.mul(bevel, top), b.add(1.0, b.sub(b.mul(proud.v, 0.6), b.mul(rec.v, 1.3))))
    dark = b.mul(bevel, b.add(bot, b.mul(top, b.mul(rec.v, 0.7))))
    col_c = b.mul_c(col_c, b.add(1.0, b.sub(b.mul(lit, 0.12), b.mul(dark, 0.17))))
    # 干砌深缝：缝底深褐黑，缝沿 0.75×缝宽内过渡到石色（没有砂浆带）
    col_c = b.mixc(b.ss(d_in.v, 0.0, jw * 0.75), cfg.get('seam', SEAM_COL), col_c)
    # 风化脏斑（压明度；dirt 是相对旧路的倍率）
    dirt = cfg.get('dirt', 1.0)
    wea = b.noise(b.vec(b.mul(u, 1.8), b.mul(v, 2.2), 29.0), 1.0, 5.0, 0.5)
    col_c = b.mixc(b.mul(b.ss(wea, 0.50, 0.80),
                         b.lin(wear, 0.0, 1.0, 0.12 * dirt, 0.55 * dirt)),
                   col_c, b.mul_c(col_c, 0.66))
    grn = b.noise(b.vec(b.mul(u, 16.0), b.mul(v, 16.0), 3.0), 1.0, 4.0)     # 2px 石面颗粒
    col_c = b.mul_c(col_c, b.lin(grn, 0.25, 0.75, 0.95, 1.05))

    # 高度：石面 = 三档凹凸 + 小起伏 + 斑驳；缝底只剩颗粒
    relief = cfg.get('relief', 0.0)
    lvl = b.add(1.0, b.add(b.mul(relief, b.sub(proud.v, rec.v)), b.mul(b.sub(r5.v, 0.5), 0.16)))
    h = b.mul(prof, b.add(lvl, b.mul(b.sub(mott, 0.5), 0.16)))
    h = b.add(h, b.mul(b.sub(grn, 0.5), 0.08))
    rough = b.sub(b.lin(mott, 0.0, 1.0, 0.78, 0.93), b.mul(proud.v, 0.04))
    col_c = M._aged(b, u, v, col_c, cfg.get('age', 'stone'))
    return dict(color=col_c, rough=rough, normal=b.bump(h, 0.90, bev), spec=0.24)
