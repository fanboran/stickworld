# -*- coding: utf-8 -*-
"""圆润乱石琢石的砌块场与石形单测（纯 Python + numpy，不进 Blender）。

跑法：python -m unittest discover -s tools/blender_buildings/tests

被测的是 `materials_masonry` 的算式本身（同一份算式在 Blender 里出节点图、这里出数值），
所以这里钉住的砌法就是渲出来的砌法。
"""

import unittest

import numpy as np

import materials_masonry as MM

CW = 0.85 / 0.42        # 名义块长 85 cm（UV）
CH = 0.34 / 0.42        # 层高 34 cm
JIT = 0.60
SEED = 1.0


def _wall(n=700, lo=-2.2, hi=2.2):
    """一段墙的采样网格（UV）：返回 (U, 砌块场 dict)。"""
    xs = np.linspace(lo, hi, n)
    U, V = np.meshgrid(xs, xs)
    c = MM.stone_field(MM.E(MM.NUM, U), MM.E(MM.NUM, V), CW, CH, 0.5, JIT, SEED)
    return U, c


def _v(e):
    return e.v if isinstance(e, MM.E) else e


def _stones(c):
    """按 (层, 块) 聚合像素下标。"""
    row, col = np.rint(_v(c['row'])).astype(np.int64), np.rint(_v(c['col'])).astype(np.int64)
    ids = row * 100003 + col
    return ids, np.unique(ids)


def _phase(row):
    """某一层的层相位（与 stone_field 同式）。"""
    par = row * 0.5 - np.floor(row * 0.5)                 # 奇数层 0.5、偶数层 0
    return par * 2.0 * 0.5 + (float(MM._hash2(row, 0.0, 6.0)) - 0.5) * MM.ROW_PHASE_JITTER


def _joints(row):
    """某一层全部竖缝的去相位位置（块长单位）。"""
    return [k + (float(MM._hash2(k, row, 8.0)) - 0.5) * JIT * 0.5 for k in range(-9, 10)]


class StoneFieldTests(unittest.TestCase):
    def test_fu_spans_exactly_the_stone(self):
        """fu 落在 [0,1)：块内位置按本块实际跨度归一。"""
        _, c = _wall()
        fu = _v(c['fu'])
        self.assertGreaterEqual(float(fu.min()), 0.0)
        self.assertLess(float(fu.max()), 1.0)

    def test_block_length_within_spec(self):
        """块长 ∈ 名义块长 × [1 − jitter/2, 1 + jitter/2] = 60~110 cm，且长短不齐。"""
        _, c = _wall(n=900)
        W = _v(c['W']) * 85.0
        self.assertGreaterEqual(float(W.min()), 85.0 * (1.0 - JIT * 0.5) - 1e-6)
        self.assertLessEqual(float(W.max()), 85.0 * (1.0 + JIT * 0.5) + 1e-6)
        self.assertGreater(float(W.std()), 3.0)

    def test_ids_are_integers_and_hash_constant_per_stone(self):
        """层号 / 块号是整数；同一块的逐块随机数逐像素恒定。"""
        _, c = _wall()
        row, col, r4 = _v(c['row']), _v(c['col']), _v(c['rand4'])
        self.assertTrue(np.allclose(row, np.rint(row)))
        self.assertTrue(np.allclose(col, np.rint(col)))
        ids, uniq = _stones(c)
        for i in uniq[::5]:
            self.assertEqual(len(np.unique(r4[ids == i])), 1)

    def test_seams_are_consistent_between_neighbours(self):
        """缝位一致：沿一行扫过去，块号只逐块 +1，接缝两侧的 fu 分别贴着 1 与 0（无重叠带 / 空带）。"""
        U, c = _wall(n=1400)
        fu, col = _v(c['fu']), np.rint(_v(c['col'])).astype(np.int64)
        worst = 0.0
        for y in range(0, U.shape[0], 37):
            cc = col[y]
            jumps = np.flatnonzero(np.diff(cc) != 0)
            self.assertTrue(np.all(np.diff(cc)[jumps] == 1), "块号只应逐块 +1（层内）")
            for j in jumps:
                worst = max(worst, abs(1.0 - fu[y, j]) + abs(fu[y, j + 1]))
        self.assertLess(worst, 0.02)          # 采样步 ≈ 0.003 块长

    def test_joint_gap_between_courses(self):
        """错缝：相邻层竖缝至少隔 stagger − ROW_PHASE_JITTER − jitter/2 倍块长（叠不成通缝）。"""
        bound = 0.5 - MM.ROW_PHASE_JITTER - JIT * 0.5
        self.assertGreater(bound, 0.05)
        worst = 9.0
        for row in range(-6, 6):
            for x in _joints(row):
                for y in _joints(row + 1):
                    d = abs(_phase(row) + x - _phase(row + 1) - y)
                    if d < 0.95:
                        worst = min(worst, d)
        self.assertGreaterEqual(worst, bound - 1e-9)

    def test_row_phase_alternates_half_a_block(self):
        """奇数层错半块：相邻层相位差 ≈ 0.5（±ROW_PHASE_JITTER）。"""
        for r in range(-4, 4):
            self.assertAlmostEqual(abs(_phase(r) - _phase(r + 1)), 0.5, delta=MM.ROW_PHASE_JITTER + 1e-9)


class RoundedSdfTests(unittest.TestCase):
    R, SH = 0.035 / 0.42, 0.005 / 0.42      # 圆角 3.5 cm / 半缝 0.5 cm

    def _one_stone(self, n=400, **kw):
        """单块居中采样：fu / fv ∈ (0,1)，W = 1。"""
        t = (np.arange(n) + 0.5) / n
        FU, FV = np.meshgrid(t, t)
        return t, _v(MM.rounded_sdf(MM.E(MM.NUM, FU), MM.E(MM.NUM, FV), 1.0, CW, CH,
                                     self.R, self.SH, **kw))

    def test_seam_is_two_half_widths(self):
        """格边中点落在缝里半缝宽（两块各让半缝 → 缝宽 1 cm）；缝沿在离格边半缝宽处；中心 = 半高 − 半缝。"""
        t, d = self._one_stone()
        mid = d.shape[0] // 2
        self.assertAlmostEqual(float(d[0, mid]), -self.SH, delta=CH / len(t))
        self.assertAlmostEqual(float(d[mid, mid]), CH * 0.5 - self.SH, delta=CH / len(t))   # 采样点不正在中心
        col = d[:, mid]
        first_in = np.flatnonzero(col >= 0.0)[0]        # 竖中线上第一个石面采样：上一个在缝里
        self.assertLess(float(t[first_in - 1]), self.SH / CH)
        self.assertAlmostEqual(float(t[first_in]), self.SH / CH, delta=1.5 / len(t))

    def test_corners_are_round_not_chamfer(self):
        """四角是圆弧不是 45° 倒角：格角处内向距离 = r − √2·(r + 半缝)；弧上的点 d ≈ 0。"""
        r, sh = self.R, self.SH
        n = 1600                                   # 采样步 ≈ 0.0013 UV（≈ 0.5 mm），弧上取点的取整误差才够小
        _, d = self._one_stone(n)
        self.assertAlmostEqual(float(d[0, 0]), r - np.sqrt(2.0) * (r + sh), delta=CW / n)
        re_ = r + sh
        for ang in np.linspace(0.0, np.pi / 2.0, 9)[1:-1]:      # 弧心离两边各 r + 半缝、半径 r
            iy = int(round((re_ - r * np.sin(ang)) / CH * n))      # fv 按层高归一
            ix = int(round((re_ - r * np.cos(ang)) / CW * n))      # fu 按块长归一
            self.assertAlmostEqual(float(d[iy, ix]), 0.0, delta=0.004)

    def test_chip_eats_the_corner(self):
        """崩角：该角半径加成后，格角缺口按 (1 − √2)·加成 再深进去；对边与石面中心不变。"""
        n = 400
        extra = 0.045 / 0.42
        _, plain = self._one_stone(n)
        _, chip = self._one_stone(n, chip_here=1.0, chip_amt=extra)
        self.assertAlmostEqual(float(chip[0, 0]) - float(plain[0, 0]),
                               (1.0 - np.sqrt(2.0)) * extra, delta=1e-4)     # 采样点是首个格心，不是正角
        self.assertAlmostEqual(float(chip[n // 2, n - 1]), float(plain[n // 2, n - 1]), delta=1e-9)
        self.assertAlmostEqual(float(chip[n // 2, n // 2]), float(plain[n // 2, n // 2]), delta=1e-9)


class TierAndChipTests(unittest.TestCase):
    def test_tier_shares(self):
        """三档占比约 22 / 56 / 22（2 万块抽样，±1.5%），凸 / 凹互斥。"""
        r4 = MM._hash2(np.arange(20000.0), 3.0, 1000.0)
        proud, rec = MM.tier_of(MM.E(MM.NUM, r4))
        proud, rec = _v(proud), _v(rec)
        self.assertFalse(np.any((proud > 0) & (rec > 0)))
        self.assertAlmostEqual(float(proud.mean()), 0.22, delta=0.015)
        self.assertAlmostEqual(float(rec.mean()), 0.22, delta=0.015)

    def test_chip_probability_per_corner(self):
        """崩角按「块 × 角」独立掷：概率 = prob，加成比例 ∈ [0,1) 且几乎不重。"""
        col = np.repeat(np.arange(3000.0), 4)
        cid = np.tile(np.arange(4.0), 3000)
        X = np.where(cid % 2 == 0, -0.3, 0.3)
        Y = np.where(cid < 2, -0.3, 0.3)
        here, unit = MM.chip_mask(MM.E(MM.NUM, col), MM.E(MM.NUM, np.zeros_like(col)),
                                  MM.E(MM.NUM, X), MM.E(MM.NUM, Y), SEED, 0.22)
        here, unit = _v(here), _v(unit)
        self.assertAlmostEqual(float(here.mean()), 0.22, delta=0.02)
        self.assertTrue(np.all((unit >= 0.0) & (unit < 1.0)))
        self.assertGreater(len(np.unique(np.rint(unit * 1e6))), 0.99 * len(unit))


class HashTests(unittest.TestCase):
    def test_hash_is_deterministic_and_spread(self):
        """整数格点哈希：同格同值、范围 [0,1)、大致均匀、换 seed 就换值。"""
        a = MM._hash2(np.arange(500.0), 7.0, 3.0)
        self.assertTrue(np.array_equal(a, MM._hash2(np.arange(500.0), 7.0, 3.0)))
        self.assertTrue(np.all((a >= 0.0) & (a < 1.0)))
        self.assertAlmostEqual(float(a.mean()), 0.5, delta=0.03)
        self.assertFalse(np.array_equal(a, MM._hash2(np.arange(500.0), 7.0, 4.0)))


if __name__ == "__main__":
    unittest.main()
