# -*- coding: utf-8 -*-
"""course_fit 的纯 Python 单测（不进 Blender）。

钉三件事：
1. 任意墙带高度下，端点 V 落在整数层缝上（`fit_v(z0)=0`、`fit_v(z1)=n·层高_uv`）；
2. 只动点名材质：非目标材质 / 水平面 / 带外小构件逐项不变；
3. 变异开关：`enabled=False` 关掉对齐后，同一断言必须报红（防「测试空转」）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import unittest
import os
import sys

# 把工具目录加进 path，直接 import 同级模块（纯脚本目录，非包）
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import course_fit as CF


def _aligned(z0, z1, mat, z):
    """断言 z 是整数层的边界（容差 1e-9 层）。"""
    v = CF.fit_v(z, z0, z1, mat)
    k = v / CF.course_uv(mat)
    return abs(k - round(k)) < 1e-9


class BandScaleTests(unittest.TestCase):
    def test_brick_course_is_eight_centimetres(self):
        """砖层 = 8 cm = 0.190476 UV = 6.095 px（1x）；与 materials._b_brick 的 uv_cm(8.0) 同源。"""
        self.assertAlmostEqual(CF.course_uv("brick"), 0.08 / 0.42, places=12)
        self.assertAlmostEqual(CF.course_px("brick"), 0.08 / 0.42 * 32.0, places=12)

    def test_limestone_course_is_49_centimetres(self):
        """乱石主墙一层 = 2.45 m / 5 层 = 49 cm（hand_stone 的 TILE_V_M / rows）。"""
        self.assertAlmostEqual(CF.course_uv("limestone"), (2.45 / 5.0) / 0.42, places=12)

    def test_band_scale_is_nearest_integer(self):
        """任意高度：取最近整数层；相对误差 ≤ BAND_TOL 才接受，否则 None。"""
        px = CF.course_px("brick")
        for span in range(5, 1200):
            n = CF.band_scale(0.0, float(span), "brick")
            want = max(1, int(round(span / px)))
            err = abs(want * px / span - 1.0)
            if err <= CF.BAND_TOL:
                self.assertEqual(n, want, span)
            else:
                self.assertIsNone(n, span)

    def test_degenerate_band_is_rejected(self):
        self.assertIsNone(CF.band_scale(10.0, 10.0, "brick"))
        self.assertIsNone(CF.band_scale(10.0, 9.0, "brick"))
        self.assertIsNone(CF.band_scale(0.0, 100.0, "wood"))


class JointAlignmentTests(unittest.TestCase):
    def _check(self, mat, z0, z1, enabled=True):
        self.assertTrue(_aligned(z0, z1, mat, z0), (mat, z0, z1))
        self.assertTrue(_aligned(z0, z1, mat, z1), (mat, z0, z1))
        # 端点都在缝上还不够：中间点必须落在层内（不是被压成 0 层）
        n = CF.band_scale(z0, z1, mat)
        self.assertIsNotNone(n)
        self.assertGreaterEqual(n, 1)

    def test_arbitrary_brick_heights_snap_to_courses(self):
        """任意砖墙高度（1 层到 60 层）：墙底 / 墙顶 V 都是砖层边界。"""
        px = CF.course_px("brick")
        z0 = 20.0
        for n in range(2, 61):
            z1 = z0 + n * px + ((n % 3) - 1) * px * 0.02   # ±2% 的非整层高度
            if CF.band_scale(z0, z1, "brick") is None:
                continue
            self._check("brick", z0, z1)

    def test_rubble_storey_height_snaps(self):
        """乱石层高（典型 257 / 267 px 与任意 ±20% 扰动）：墙带端点落在 49 cm 层缝上。"""
        for h in (257.0, 267.0, 205.0, 310.0, 180.0):
            z0 = 9.0
            z1 = z0 + h
            if CF.band_scale(z0, z1, "limestone") is None:
                continue
            self._check("limestone", z0, z1)

    def test_face_mapping_uses_band_anchor(self):
        """`fit_face` 返回的逐点 V：z0 → 0，z1 → n·层高_uv；带上方按同一斜率外推。"""
        bands = {"brick": [(20.0, 275.0)]}
        zs = [20.0, 275.0]
        vs = CF.fit_face("brick", 0.0, zs, bands)
        self.assertIsNotNone(vs)
        self.assertAlmostEqual(vs[0], 0.0, places=9)
        n = CF.band_scale(20.0, 275.0, "brick")
        self.assertAlmostEqual(vs[1], n * CF.course_uv("brick"), places=9)
        # 山墙三角从墙带顶继续向上：同一斜率，端点 = 墙带顶 V + 高度差 × 斜率
        above = CF.fit_face("brick", 0.0, [275.0, 275.0 + 50.0], bands)
        self.assertGreater(above[1], above[0])


class NonTargetTests(unittest.TestCase):
    def test_non_brick_material_untouched(self):
        bands = {"brick": [(20.0, 275.0)], "limestone": [(9.0, 240.0)]}
        self.assertIsNone(CF.fit_face("wood", 0.0, [20.0, 275.0], bands))
        self.assertIsNone(CF.fit_face("stone", 0.0, [20.0, 275.0], bands))
        self.assertIsNone(CF.fit_face("bluestone", 0.0, [20.0, 275.0], bands))

    def test_horizontal_face_untouched(self):
        """窗台顶 / 压顶顶面是水平面（|nz| ≥ 0.5）：不拟合，否则顶面纹理被压扁。"""
        bands = {"brick": [(20.0, 275.0)]}
        self.assertIsNone(CF.fit_face("brick", 1.0, [20.0, 275.0], bands))
        self.assertIsNone(CF.fit_face("brick", 0.8, [20.0, 275.0], bands))

    def test_no_band_untouched(self):
        self.assertIsNone(CF.fit_face("brick", 0.0, [20.0, 275.0], {}))
        self.assertIsNone(CF.fit_face("brick", 0.0, [20.0, 275.0], {"brick": []}))

    def test_small_piece_outside_tolerance_untouched(self):
        """窄券石 / 薄线脚不到两层：容差外不拟合（保持世界坐标，避免砌块被压扁）。"""
        bands = {"brick": [(0.0, CF.course_px("brick") * 1.4)]}
        self.assertIsNone(CF.fit_face("brick", 0.0, [0.0, CF.course_px("brick") * 1.4], bands))


class MutationTests(unittest.TestCase):
    """变异测试：把对齐关掉，同一条「端点落在层缝」断言必须失败。"""

    def test_disabling_alignment_turns_the_test_red(self):
        bands = {"brick": [(20.0, 275.0)]}
        zs = [20.0, 275.0]

        def assert_aligned(enabled):
            vs = CF.fit_face("brick", 0.0, zs, bands, enabled=enabled)
            if vs is None:
                # 关掉对齐时块生成器不写 V——实际留在面上的就是世界坐标投影
                vs = [z * CF.UV_PER_PX for z in zs]
            for v in vs:
                k = v / CF.course_uv("brick")
                self.assertLess(abs(k - round(k)), 1e-6,
                                "端点 V 不在砖层边界上")

        with self.assertRaises(AssertionError):
            assert_aligned(False)


class PickBandTests(unittest.TestCase):
    def test_prefers_narrow_step_band(self):
        """阶梯级带叠在整层墙带里：取更窄的一条（级带），级顶压顶才不会被墙带斜率带偏。"""
        self.assertEqual(CF.pick_band(500.0, [(100.0, 900.0), (480.0, 520.0)]),
                         (480.0, 520.0))
        self.assertEqual(CF.pick_band(950.0, [(100.0, 900.0), (480.0, 520.0)]),
                         (100.0, 900.0))
        self.assertEqual(CF.pick_band(50.0, [(100.0, 900.0)]), (100.0, 900.0))


if __name__ == "__main__":
    unittest.main()
