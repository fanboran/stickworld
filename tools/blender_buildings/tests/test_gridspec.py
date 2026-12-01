# -*- coding: utf-8 -*-
"""M0 种子单测：形制族目录校验、GridSpec 融合改写、街道地块序列。"""

import copy
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
PIPE = os.path.dirname(HERE)
if PIPE not in sys.path:
    sys.path.insert(0, PIPE)

import gridspec as G  # noqa: E402
import street_plots as S  # noqa: E402


class GridSpecTests(unittest.TestCase):
    def test_catalog_valid(self):
        data = G.load()
        self.assertTrue(data["functions"])
        self.assertTrue(data["crafts"])

    def test_missing_fusion_rejected(self):
        data = G.load()
        bad = copy.deepcopy(data)
        bad["crafts"]["timber"]["fusion"].pop("mill")
        with self.assertRaises(ValueError):
            G.validate(bad)

    def test_fusion_rewrites(self):
        rubble = G.build("tavern", "rubble")
        timber = G.build("tavern", "timber")
        # 同功能不同工艺：屋面/窗形/构造必须不同（不是换皮）
        self.assertNotEqual(rubble["roof_surface"], timber["roof_surface"])
        self.assertNotEqual(rubble["windows"] if "windows" in rubble else rubble["openings"],
                            timber["openings"])
        self.assertNotEqual(rubble["construction"], timber["construction"])

    def test_signatures_unique(self):
        data = G.load()
        sigs = {G.build(f, c, data=data)["signature"]
                for f in data["functions"] for c in data["crafts"]}
        self.assertEqual(len(sigs), len(data["functions"]) * len(data["crafts"]))

    def test_depth_clamped_to_function_range(self):
        data = G.load()
        lo, hi = data["functions"]["smithy"]["depth_m"]
        spec = G.build("smithy", "rubble", depth_m=999.0, data=data)
        self.assertLessEqual(spec["depth_m"], hi)
        self.assertGreaterEqual(spec["depth_m"], lo)


class StreetPlotTests(unittest.TestCase):
    def test_deterministic(self):
        a = S.plan(12, 7)
        b = S.plan(12, 7)
        self.assertEqual([p["signature"] + str(p["plot"]) for p in a],
                         [p["signature"] + str(p["plot"]) for p in b])

    def test_diversity_and_shallow_paths(self):
        plots = S.plan(20, 7)
        self.assertGreaterEqual(len({p["plot"]["setback_cells"] for p in plots}), 2)
        self.assertGreaterEqual(len({round(p["depth_m"], 2) for p in plots}), 3)
        self.assertTrue(all(p["plot"]["path_m"] >= 0.3 for p in plots))
        self.assertTrue(any(p["plot"]["curb_cut"] for p in plots))
        self.assertGreaterEqual(len({p["signature"] for p in plots}), 8)


if __name__ == "__main__":
    unittest.main()
