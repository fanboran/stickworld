# -*- coding: utf-8 -*-
"""材质表与体量级表的单测（纯 Python，不进 Blender）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import unittest

import shell_materials
import recipes


class MaterialTableTests(unittest.TestCase):
    def test_weights_follow_light_to_heavy(self):
        """上轻下重的权重序：茅草 < 木 ≤ 石 = 砖，键与材质表一致。"""
        self.assertEqual(set(shell_materials.MATERIAL_WEIGHT), set(shell_materials.SHELL_MATERIALS))
        w = shell_materials.MATERIAL_WEIGHT
        self.assertLess(w["thatch"], w["wood"])
        self.assertLessEqual(w["wood"], w["stone"])
        self.assertEqual(w["stone"], w["brick"])

    def test_storeys_match_floor_range(self):
        """每种材质的逐层净高段数 = 层数上限，且落在层数范围里。"""
        for name, m in shell_materials.SHELL_MATERIALS.items():
            self.assertEqual(len(m["storeys"]), m["max_floors"], name)
            self.assertLessEqual(m["min_floors"], m["max_floors"], name)


class SizeClassTests(unittest.TestCase):
    def test_levels_are_ordered_and_well_formed(self):
        """每级下限 ≤ 上限、下限为正，逐级的下限不倒挂（面宽越大级越高）。"""
        levels = sorted(recipes.SIZE_CLASS_CELLS)
        self.assertEqual(levels, ["S1", "S2", "S3", "S4", "S5"])
        prev_lo = 0
        for k in levels:
            lo, hi = recipes.SIZE_CLASS_CELLS[k]
            self.assertGreater(lo, 0, k)
            self.assertLessEqual(lo, hi, k)
            self.assertGreaterEqual(lo, prev_lo, k)
            prev_lo = lo


if __name__ == "__main__":
    unittest.main()
