# -*- coding: utf-8 -*-
"""材质表与体量级表的单测（纯 Python，不进 Blender）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import os
import re
import unittest

import shell_materials
import recipes

PIPE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILDINGS_PY = os.path.join(PIPE, "buildings.py")


def _window_spec(name):
    """从 buildings.py 的 `WINDOW_SPEC` 文本里抠一档窗的键（该文件 import bpy，不能直接 import）。

    `dict(...)` 体内含 `grid=(2, 3)` 这类嵌套括号，不能用正则的非贪婪括号匹配，
    这里按括号配平截出整段。
    """
    with open(BUILDINGS_PY, "r", encoding="utf-8") as f:
        text = f.read()
    start = text.find('"%s":' % name)
    if start < 0:
        raise AssertionError("WINDOW_SPEC 里没有 %r" % name)
    i = text.index("dict(", start) + len("dict(")
    depth, j = 1, i
    while depth > 0:
        c = text[j]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        j += 1
    body = text[i:j - 1]
    out = {}
    for k in ("arch", "lintel", "trim_mat", "sill_mat", "lip_mat", "mat", "frame"):
        mm = re.search(r'%s="([a-z_0-9]+)"' % k, body)
        if mm:
            out[k] = mm.group(1)
    return out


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


class WindowMaterialTests(unittest.TestCase):
    """窗部料的族间口径（创始人已确认）：rubble 深木框 + 蓝灰石券/窗台；wood 木框；
    brick / stone 白石；greenhouse 铁。料在材质行（win_frame）与窗规格表（WINDOW_SPEC）
    两处，这里两处都锁。"""

    def test_brick_surround_is_white_stone(self):
        """砖：窗框 / 券石 / 窗台 / 压边 / 薄唇全白石（红砖墙上的同料砖券读不出拱圈）。"""
        m = shell_materials.SHELL_MATERIALS["brick"]
        self.assertEqual(m["win_frame"], "white_stone")
        w = _window_spec("brick_arch")
        self.assertEqual(w.get("lintel"), "white_stone")
        self.assertEqual(w.get("sill_mat"), "white_stone")
        self.assertEqual(w.get("trim_mat"), "white_stone")
        self.assertEqual(w.get("arch"), "segmental")

    def test_stone_arch_is_white_stone(self):
        """石砖：圆拱券石与窗框 / 窗台同白石细料（米黄石砖墙上的同料券石读不出拱圈）。"""
        m = shell_materials.SHELL_MATERIALS["stone"]
        self.assertEqual(m["win_frame"], "white_stone")
        w = _window_spec("stone_arch")
        self.assertEqual(w.get("lintel"), "white_stone")
        self.assertEqual(w.get("sill_mat"), "white_stone")
        self.assertEqual(w.get("trim_mat"), "white_stone")
        self.assertEqual(w.get("arch"), "round")

    def test_rubble_dark_frame_and_bluestone_surround(self):
        """乱石：深木框 + 蓝灰石券 / 窗台 / 压边 / 薄唇（与腰线同料）。"""
        m = shell_materials.SHELL_MATERIALS["rubble"]
        self.assertEqual(m["win_frame"], "timber")
        for key in ("win_lintel", "win_trim", "win_sill", "win_lip"):
            self.assertEqual(m[key], "bluestone", key)

    def test_wood_and_thatch_frames_are_timber(self):
        """木 / 茅草：木框（窗台走窗规格表的石料，不是同料木台）。"""
        for fam in ("wood", "thatch"):
            self.assertEqual(shell_materials.SHELL_MATERIALS[fam]["win_frame"], "timber", fam)
            w = _window_spec("town_cross" if fam == "wood" else "cottage_square")
            self.assertEqual(w.get("lintel"), "timber", fam)
            self.assertEqual(w.get("trim_mat"), "wood_light", fam)

    def test_greenhouse_is_iron_end_to_end(self):
        """玻璃花房：窗框 / 券（平楣）/ 压边 / 窗台 / 薄唇全是铁——窗台不能落一块白石唇。"""
        m = shell_materials.SHELL_MATERIALS["greenhouse"]
        self.assertEqual(m["win_frame"], "iron")
        w = _window_spec("greenhouse")
        self.assertEqual(w.get("lintel"), "iron")
        self.assertEqual(w.get("trim_mat"), "iron")
        self.assertEqual(w.get("sill_mat"), "iron")
        self.assertEqual(w.get("lip_mat"), "iron")

    def test_stone_front_doors_share_window_frame(self):
        """石造立面的门框取 `win_frame`（门框与窗框同料）：源码锁住这条接线。"""
        with open(os.path.join(PIPE, "block_openings.py"), "r", encoding="utf-8") as f:
            src = f.read()
        self.assertIn('frame_mat=m["win_frame"] if stone else m["frame"]', src)
        self.assertIn('_STONE_FRONTS = ("stone", "brick", "rubble")', src)


if __name__ == "__main__":
    unittest.main()
