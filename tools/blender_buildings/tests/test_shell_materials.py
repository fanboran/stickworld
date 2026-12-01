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


class RubbleRowTests(unittest.TestCase):
    """乱石琢石族 `rubble`（19 §5.7，PB-11m）：城镇主流行的口径——主墙 / 腰线是样例贴图材质，
    蓝灰腰带外挑、檐口压条、无隅石、单层起、四层封顶、与石砖同重。"""

    def setUp(self):
        self.m = shell_materials.SHELL_MATERIALS["rubble"]

    def test_textured_wall_and_trim(self):
        """墙 = 石灰岩贴图、腰线 / 勒脚 / 山墙压顶 / 檐口压条 = 蓝灰扁石贴图；
        窗框深木、券石/窗台蓝灰石——同料石框在浅米墙上读不出洞边（同 stone 族白石框的道理）。"""
        self.assertEqual(self.m["walls"], "limestone")
        self.assertEqual(self.m["belt"], "bluestone")
        self.assertEqual(self.m["footing"], "bluestone")
        self.assertEqual(self.m["rake"], "bluestone")
        self.assertEqual(self.m["cornice"], "bluestone")
        self.assertEqual(self.m["win_frame"], "timber")
        for key in ("win_lintel", "win_trim", "win_sill", "win_lip"):
            self.assertEqual(self.m[key], "bluestone", key)

    def test_band_sizes(self):
        """蓝灰腰带 66 px 高（0.86 米）、外扩 17 px（22 厘米）；檐口压条 10 px（0.14 米）；勒脚 9 px（12 厘米）。"""
        self.assertEqual((self.m["belt_h"], self.m["belt_out"]), (66.0, 17.0))
        self.assertEqual(self.m["cornice_h"], 10.0)
        self.assertEqual(self.m["footing_h"], 9.0)

    def test_no_quoins_single_storey_allowed(self):
        """不出隅石、不外挑；单层起、四层封顶；石板顶。"""
        self.assertIsNone(self.m["quoins"])
        self.assertIsNone(self.m["frame"])
        self.assertEqual(self.m["jetty"], 0.0)
        self.assertEqual((self.m["min_floors"], self.m["max_floors"]), (1, 4))
        self.assertEqual(self.m["roof"], "slate")

    def test_storeys_fit_arch_window_under_band(self):
        """层高 = 楼板到楼板：每个上面压着腰带的层，腰带之下要装得下整扇拱窗（窗台 + 矩形段 + 拱头）再留余量。"""
        stone_arch = dict(sill=62.0, h=77.0, w=78.0)
        for i, (h, scale) in enumerate(zip(self.m["storeys"][:3],
                                           (self.m["win_scale"], self.m["upper_win_scale"],
                                            self.m["upper_win_scale"]))):
            ow = stone_arch["w"] * scale
            window_top = stone_arch["sill"] + stone_arch["h"] + ow / 2.0
            self.assertGreaterEqual(h - self.m["belt_h"], window_top + 10.0, "第 %d 层" % (i + 1))

    def test_weight_equals_stone(self):
        """上轻下重的权重：乱石琢石与石砖 / 砖同重（石上可压乱石、乱石上可压石）。"""
        w = shell_materials.MATERIAL_WEIGHT
        self.assertEqual(w["rubble"], 3)
        self.assertEqual(w["rubble"], w["stone"])
        self.assertLess(w["wood"], w["rubble"])

    def test_other_families_have_no_optional_band_keys(self):
        """可选键只有 rubble 行写了：既有四族不带 belt_h / cornice / rake 等，做法不变；
        rubble 行的这些键齐全。"""
        optional = ("belt_h", "belt_out", "belt_side_out", "footing_side_out", "cornice", "cornice_h", "rake",
                    "win_lintel", "win_trim", "win_sill", "win_lip", "door_sill", "chimney_mat", "chimney_cap",
                    "pilaster")
        for name in ("thatch", "wood", "stone", "brick"):
            self.assertEqual([k for k in optional if k in shell_materials.SHELL_MATERIALS[name]], [],
                             "%s 行不该带 rubble 的可选键" % name)
        self.assertEqual([k for k in optional if k not in self.m], [])


if __name__ == "__main__":
    unittest.main()
