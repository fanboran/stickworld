# -*- coding: utf-8 -*-
"""宽度档与任意块宽档位行的单测（纯 Python，不进 Blender）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import unittest

import tiers


class TierForTests(unittest.TestCase):
    def test_tier_widths_return_table_rows(self):
        """落在五档上的宽度原样返回档位行——单块壳体卡的行为不变。"""
        for w, row in tiers.SHELL_TIERS.items():
            got = tiers.tier_for(w, row["bays"])
            self.assertEqual(got["D"], row["D"], w)
            self.assertEqual(got["door_w"], row["door_w"], w)
            self.assertEqual(got["bays"], row["bays"], w)

    def test_narrow_clamped_to_shallowest_tier(self):
        """比最窄档还窄（一开间附属块）不再变浅，门用窄门，开间数照传。"""
        got = tiers.tier_for(6, 1)
        self.assertEqual(got["D"], tiers.SHELL_TIERS[12]["D"])
        self.assertEqual(got["door_w"], 52.0)
        self.assertEqual(got["bays"], 1)

    def test_between_tiers_interpolates(self):
        """落在两档之间按拐点线性插值：14 = 12 与 16 的中点。"""
        d12, d16 = tiers.SHELL_TIERS[12]["D"], tiers.SHELL_TIERS[16]["D"]
        self.assertAlmostEqual(tiers.tier_for(14, 2)["D"], (d12 + d16) / 2.0)
        # 20 与 24 之间：21 = 224 + 16 × 1/4
        self.assertAlmostEqual(tiers.tier_for(21, 3)["D"], 228.0)

    def test_wide_grows_then_caps(self):
        """宽于最宽档每格加深 4 px，到 272 封顶。"""
        self.assertAlmostEqual(tiers.tier_for(30, 4)["D"], 240.0 + 4.0 * 6)
        self.assertAlmostEqual(tiers.tier_for(40, 5)["D"], 272.0)

    def test_door_width_threshold(self):
        self.assertEqual(tiers.tier_for(16, 2)["door_w"], 52.0)
        self.assertEqual(tiers.tier_for(18, 3)["door_w"], 56.0)
        self.assertEqual(tiers.tier_for(7, 1)["door_w"], 52.0)

    def test_monotonic_depth(self):
        """进深随宽度单调不降。"""
        depths = [tiers.tier_for(w, 1)["D"] for w in range(6, 41)]
        self.assertEqual(depths, sorted(depths))


if __name__ == "__main__":
    unittest.main()
