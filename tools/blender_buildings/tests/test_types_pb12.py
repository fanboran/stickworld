# -*- coding: utf-8 -*-
"""PB-12d/e/f/g 四类建筑形制的单测（纯 Python，不依赖 Blender / bpy）。

覆盖四件事：
* 条纹布棚（PB-12d）：部件词表、shop / tavern 配方确实出带棚变体、挂点几何（布料 / 高度 /
  不切窗楣）、`style` 选靛蓝款；
* 鱼鳞石板瓦（PB-12e）：轮转表与 rubble_house 的奇偶变体取料；
* 玻璃花房（PB-12f）：greenhouse 材质族的墙 / 骨架 / 窗族口径、新配方的合法变体与主块材质；
* 圆润厚重茅草（PB-12g）：轮转表、cottage 奇偶变体、`roof_shape` 的规制（只接檐口朝街茅草顶）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import attach
import compose
import recipes
import shell_materials

CELL = 32.0


def _legal(recipe, variant):
    try:
        compose.compose(recipe, variant)
    except compose.CompositionError:
        return False
    return True


def _built(material="brick", W=672.0, bays=3, D=228.0, jetty=0.0, eave=421.0,
           plinth=16.0, storeys=(205.0,), roof="eave", open_door=True,
           windows=(), counter_top=None):
    """最小实做块事实（同 test_attach 的 `_built`，按本批用例要用的字段裁）。"""
    floors = len(storeys)
    y_face = [-D / 2.0] + [-D / 2.0 - jetty] * (floors - 1)
    zs = [plinth]
    for h in storeys:
        zs.append(zs[-1] + h)
    openings = [("door", 0.0, 56.0, 8.0, 158.0)] if open_door else []
    return {
        "index": 0, "dx": W / 2.0, "dy": 0.0, "dz": 0.0, "closed": (),
        "shed_side": None,
        "spec": {
            "W": W, "D": D, "depth": D, "jetty": jetty, "bays": bays,
            "plinth_h": plinth, "storey_h": list(storeys), "eave_h": eave,
            "overhang": 60.0, "floor_z": zs, "y_face": y_face, "door_w": 56.0,
            "openings": openings, "windows": list(windows),
            "chimney_x": None, "chimney_y": None, "chimney_w": 30.0, "roof": roof,
            "shed_line": None, "stall_counter_top": counter_top,
        },
    }


def _plan(part, built, bay=1, opening="win", style=None):
    anchor = {"part": part, "block": 0, "bay": bay, "opening": opening,
              "x": (bay + 0.5) * (built["spec"]["W"] / built["spec"]["bays"]) / CELL}
    if style:
        anchor["style"] = style
    comp = {"parts": [anchor],
            "blocks": [{"block": dict(material=built_material(built), index=0)}]}
    return attach.plan(comp, [built], CELL)[0]


def built_material(built):
    """本用例的宿主材质（只影响部件定高时的材质行取数）。"""
    return built.get("_material", "brick")


class CanvasAwningTests(unittest.TestCase):
    """PB-12d：条纹布棚挂件。"""

    def test_part_in_vocabulary(self):
        self.assertIn("awning_canvas", recipes.PART_NAMES)

    def test_shop_and_tavern_have_canvas_variants(self):
        """店面（挂在敞口开间）与酒馆（挂在一层窗上）都有合法变体真挂出布棚。"""
        for key, opening in (("shop", "stall"), ("tavern", "win")):
            seen = []
            for v in range(20):
                try:
                    out = compose.compose(recipes.RECIPES[key], v)
                except compose.CompositionError:
                    continue
                for a in out["parts"]:
                    if a["part"] == "awning_canvas":
                        self.assertEqual(a["opening"], opening, (key, v))
                        seen.append(v)
            self.assertTrue(seen, "%s 的合法变体里没有布棚变体" % key)

    def test_site_over_stall_keeps_shop_window_clear(self):
        """敞口开间：布棚前缘（再低 22）压在一层橱窗上沿之上，不挡橱窗。"""
        b = _built(counter_top=107.0)
        item = _plan("awning_canvas", b, bay=0, opening="stall")
        self.assertTrue(item["shown"])
        top1 = b["spec"]["floor_z"][1]
        self.assertEqual(item["z"], top1 - 26.0)
        self.assertGreater(item["z"] - item["drop"], top1 - 36.0 - 15.0)
        self.assertAlmostEqual(item["w"], 224.0 * attach.CANVAS_W_FRAC, places=1)
        self.assertEqual(item["cloth"], "canvas_stripe")

    def test_site_over_window_above_lintel(self):
        """窗开间：布棚挂点抬到窗楣之上 12；`style='blue'` 换靛蓝条布。"""
        b = _built(windows=[{"cx": 0.0, "ow": 76.0, "z0": 85.0, "z1": 193.0}])
        item = _plan("awning_canvas", b, bay=1, opening="win", style="blue")
        self.assertTrue(item["shown"])
        self.assertGreaterEqual(item["z"], 193.0 + 12.0)
        self.assertEqual(item["cloth"], "canvas_stripe_blue")
        self.assertGreaterEqual(item["valance"], 3)


class SlateScaleTests(unittest.TestCase):
    """PB-12e：深蓝鱼鳞石板瓦（roof_mat 轮转）。"""

    def test_rotation_table(self):
        self.assertEqual(tuple(recipes.SLATE_SCALE_ROOF), (None, "slate_scale"))
        self.assertEqual(tuple(recipes.RUBBLE_ROOF_MAT),
                         (None, "slate_scale", "stone_slab", "slate_scale"))

    def test_rubble_house_alternates_scale_roof(self):
        recipe = recipes.RECIPES["rubble_house"]
        surfaces = set()
        for v in range(20):
            blocks = compose.instantiate(recipe, v, "rubble_house")
            main = next(b for b in blocks if b.get("role") == "main")
            if v % 2 == 1:
                self.assertEqual(main.get("roof_mat"), "slate_scale", v)
            else:
                # 偶数变体：现行石板瓦（不写键）与石片顶轮转——两条都要覆盖到
                self.assertIn(main.get("roof_mat"), (None, "stone_slab"), v)
            surfaces.add(main.get("roof_mat"))
        self.assertIn("slate_scale", surfaces)
        self.assertIn("stone_slab", surfaces)
        self.assertIn(None, surfaces)


class GreenhouseTests(unittest.TestCase):
    """PB-12f：锻铁骨架 + 铅条玻璃的玻璃花房。"""

    def setUp(self):
        self.row = shell_materials.SHELL_MATERIALS["greenhouse"]
        self.recipe = recipes.RECIPES["greenhouse"]

    def test_family_row(self):
        self.assertEqual(self.row["walls"], "glass_lead")
        self.assertEqual(self.row["walls_upper"], "glass_lead")
        self.assertEqual(self.row["roof"], "glass_roof")
        self.assertEqual(self.row["frame"], "iron")
        self.assertEqual(self.row["win_frame"], "iron")
        self.assertEqual(self.row["win_ground"], "greenhouse")
        self.assertEqual(self.row["roof_cap_mat"], "iron")
        self.assertEqual(self.row["roof_under"], "iron")
        self.assertIsNone(self.row["quoins"])
        self.assertEqual(len(self.row["storeys"]), self.row["max_floors"])

    def test_weight_light_like_wood(self):
        """玻璃与铁比砌体轻：与木同权，且轻于石 / 砖。"""
        w = shell_materials.MATERIAL_WEIGHT
        self.assertEqual(w["greenhouse"], w["wood"])
        self.assertLess(w["greenhouse"], w["stone"])

    def test_recipe_main_is_greenhouse(self):
        legal = [v for v in range(20) if _legal(self.recipe, v)]
        self.assertGreaterEqual(len(legal), 6)
        for v in legal:
            out = compose.compose(self.recipe, v)
            main = next(p["block"] for p in out["blocks"]
                        if p["block"].get("role") == "main")
            self.assertEqual(main["material"], "greenhouse", v)
            self.assertTrue(self.row["min_floors"] <= main["storeys"]
                            <= self.row["max_floors"], v)
            self.assertIn(main["roof"], ("eave", "gable"), v)
            self.assertIn("win", main["ground"], v)


class RoundThatchTests(unittest.TestCase):
    """PB-12g：圆润厚重茅草（roof_shape 轮转）。"""

    def test_rotation_table(self):
        self.assertEqual(tuple(recipes.ROUND_THATCH), (None, "round"))

    def test_cottage_alternates_round_roof(self):
        recipe = recipes.RECIPES["cottage"]
        for v in range(20):
            blocks = compose.instantiate(recipe, v, "cottage")
            main = next(b for b in blocks if b.get("role") == "main")
            if v % 2 == 1:
                self.assertEqual(main.get("roof_shape"), "round", v)
            else:
                self.assertNotIn("roof_shape", main, v)

    def _base(self, **over):
        spec = dict(material="thatch", bays=3, storeys=1, roof="eave",
                    ground=["win", "door", "win"])
        spec.update(over)
        return dict(name="t_round", level="R1", size="S1", opening="door_win",
                    blocks=[spec], parts=[])

    def test_unknown_shape_rejected(self):
        for v in range(3):
            with self.assertRaises(compose.CompositionError) as cm:
                compose.compose(self._base(roof_shape="dome"), v)
            self.assertIn("屋顶形制", str(cm.exception))

    def test_round_only_on_eave_thatch(self):
        """round 只接檐口朝街的茅草顶：山墙朝街 / 非茅草料都拦下。"""
        cases = (dict(roof="gable", roof_shape="round"),
                 dict(material="wood", roof_shape="round"))
        for over in cases:
            for v in range(3):
                with self.assertRaises(compose.CompositionError) as cm:
                    compose.compose(self._base(**over), v)
                self.assertIn("只接檐口朝街的茅草顶", str(cm.exception))


if __name__ == "__main__":
    unittest.main()
