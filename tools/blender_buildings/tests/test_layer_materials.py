# -*- coding: utf-8 -*-
"""按层混材（`layer_materials.py` + `compose` 的逐层规制）的单测（纯 Python，不进 Blender）。

覆盖任务书 PB-9 的验收：
① 石 / 木 / 木的层高 215 / 205 / 200、石层拱窗木层十字窗（逐层材质行的窗形与布窗疏密）、
   隅石止于石层顶（连续重料段的顶）；
②「一层木二层石」（木上压石）被 `compose.validate` 拒；
③「木上压茅草」被拒；
④ 组合卡名的 `stone-wood` 材质段；
外加 `instantiate` 的 list 候选展开、全层同料归一、配方表里真的出得来混材变体。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import os
import sys
import unittest

# 把工具目录加进 path，直接 import 同级 compose / layer_materials（纯脚本目录，非包）
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import compose
import layer_materials
import recipes
import shell_materials

STONE = shell_materials.SHELL_MATERIALS["stone"]
WOOD = shell_materials.SHELL_MATERIALS["wood"]
BRICK = shell_materials.SHELL_MATERIALS["brick"]


def _mixed(materials=("stone", "wood", "wood"), floors=None, base="stone"):
    """石上木的逐层视图（缺省 3 层石 / 木 / 木，底料行取 stone）。"""
    if floors is None:
        floors = len(materials)
    base_row = shell_materials.SHELL_MATERIALS[base]
    return layer_materials.plan(list(materials), floors, base_row, base)


class StoreyHeightTests(unittest.TestCase):
    """① 层高按「同料连续段内序号」取该层材质的 storeys 段。"""

    def test_stone_wood_wood_heights(self):
        # 石 215 / 木 205 / 木 200：木层从自己的第 0 段起算，第二层木用第 1 段
        layers = _mixed()
        self.assertEqual(list(layers["storeys"]), [215.0, 205.0, 200.0])

    def test_wood_run_restarts_per_material(self):
        # 砖 / 木 / 木 同理：砖 220，木 205 / 200
        layers = _mixed(("brick", "wood", "wood"), base="brick")
        self.assertEqual(list(layers["storeys"]), [220.0, 205.0, 200.0])

    def test_short_material_repeats_last_segment(self):
        # 茅草只有 1 段层高：石上草两层，草层取末段（205）
        layers = _mixed(("stone", "thatch"), base="stone")
        self.assertEqual(list(layers["storeys"]), [215.0, 205.0])

    def test_single_material_is_none(self):
        # 全层同料＝现状：plan 返回 None，块生成器走单料老路径
        self.assertIsNone(_mixed(("stone", "stone"), base="stone"))
        self.assertIsNone(layer_materials.plan(None, 2, STONE, "stone"))


class WindowFormTests(unittest.TestCase):
    """① 石层拱窗、木层十字窗：逐层材质行给出墙 / 窗形 / 布窗疏密。"""

    def test_window_forms_per_layer(self):
        layers = _mixed()
        rows = layers["layer_rows"]
        # 地面层（石）：石砌圆拱窗 + 0.95 收窄；石层隔间开窗
        self.assertEqual(rows[0]["win_ground"], "stone_arch")
        self.assertEqual(rows[0]["win_scale"], 0.95)
        self.assertEqual(rows[0]["win_layout"], "stone")
        # 上层（木）：城镇十字窗、每开间一扇（与纯木楼一致，不继承石层的隔间开窗）
        for row in rows[1:]:
            self.assertEqual(row["win_upper"], "town_cross")
            self.assertEqual(row["upper_win_scale"], 1.0)
            self.assertEqual(row["win_layout"], "single")
            self.assertEqual(row["walls_upper"], WOOD["walls_upper"])
            self.assertEqual(row["frame"], "timber")


class QuoinTests(unittest.TestCase):
    """① 隅石只砌到从地面数起连续的重料段顶。"""

    def test_quoins_stop_at_stone_top(self):
        layers = _mixed()
        self.assertEqual(layers["quoins"], "white_stone")
        self.assertAlmostEqual(layers["quoins_h"], 215.0)

    def test_quoins_cover_two_heavy_layers(self):
        layers = _mixed(("stone", "stone", "wood"))
        self.assertAlmostEqual(layers["quoins_h"], 215.0 + 205.0)

    def test_brick_quoins_height(self):
        layers = _mixed(("brick", "wood"), base="brick")
        self.assertEqual(layers["quoins"], "white_stone")
        self.assertAlmostEqual(layers["quoins_h"], 220.0)

    def test_wood_ground_has_no_mixed_case(self):
        # 木层之上只能压木层（外挑常数），所以「木地面 + 别的料」不存在；全木是单料块
        self.assertIsNone(layer_materials.plan(["wood", "wood"], 2, WOOD, "wood"))


class WholeBlockTests(unittest.TestCase):
    """整块取法：墙厚 / 勒脚 / 屋顶 / 山墙 / 外挑 / 腰线。"""

    def test_bottom_material_owns_base(self):
        layers = _mixed()
        self.assertEqual(layers["wt"], STONE["wt"])
        self.assertEqual(layers["footing"], "stone_dark")
        self.assertEqual(layers["footing_h"], STONE["footing_h"])

    def test_top_material_owns_roof_and_gable(self):
        layers = _mixed()
        self.assertEqual(layers["roof_row"]["roof"], "shingle")
        self.assertEqual(layers["rise"], WOOD["rise"])
        self.assertEqual(layers["roof_row"]["walls_upper"], WOOD["walls_upper"])
        self.assertEqual(layers["roof_row"]["frame"], "timber")

    def test_jetty_is_max_over_layers(self):
        # 石 0 挑 + 木 26 挑（wood 行的 jetty：半木外挑）：所有上层统一前挑 26
        self.assertEqual(_mixed()["jetty"], 26.0)
        self.assertEqual(_mixed(("stone", "stone", "wood"))["jetty"], 26.0)

    def test_belt_takes_layer_below(self):
        # 石上木：换材处压白石腰线（下一层＝石）；木 / 木之间仍是木腰线
        layers = _mixed()
        self.assertEqual(layers["belt_row"](1), {"belt": "white_stone"})
        self.assertEqual(layers["belt_row"](2), {"belt": "timber"})


class LegalityTests(unittest.TestCase):
    """规则本身（`layer_materials.violation`）：合规空串，违例给原因。"""

    def test_legal_mixtures(self):
        self.assertEqual(layer_materials.violation(["stone", "wood"], 2), "")
        self.assertEqual(layer_materials.violation(["stone", "thatch"], 2), "")
        # 石 / 砖同权重：下重上不轻，合法
        self.assertEqual(layer_materials.violation(["stone", "brick"], 2), "")
        # 一层石头二层木头：石头自己 min_floors=2 不凑数，混材不要求
        self.assertEqual(layer_materials.violation(["stone", "wood"], 2, "stone"), "")

    def test_wood_under_stone_rejected(self):
        why = layer_materials.violation(["wood", "stone"], 2)
        self.assertIn("上轻下重", why)

    def test_thatch_above_wood_rejected(self):
        why = layer_materials.violation(["wood", "thatch"], 2)
        self.assertIn("木层之上", why)

    def test_structural_rules(self):
        self.assertIn("不在材质表里", layer_materials.violation(["stone", "marble"], 2))
        self.assertIn("层数", layer_materials.violation(["stone", "wood"], 3))
        self.assertIn("底料", layer_materials.violation(["stone", "wood"], 2, "brick"))
        five = ["stone"] + ["wood"] * 4
        self.assertIn("总层数", layer_materials.violation(five, 5))

    def test_wood_layers_only_wood_above(self):
        # 木层之后只能木层：更重的石 / 砖先被权重条拦（上轻下重），更轻的茅草由木层专属条拦
        self.assertEqual(layer_materials.violation(["stone", "wood", "wood"], 3), "")
        self.assertIn("木层之上", layer_materials.violation(["wood", "thatch"], 2))
        for above in ("stone", "brick"):
            self.assertIn("上轻下重",
                          layer_materials.violation(["wood", above], 2))


def _blk(index=0, role="main", rel="abut", material="stone", bays=3, bay_cells=6,
         storeys=2, ground=None, **extra):
    """手写块 dict（字段同 instantiate 的输出）。"""
    b = dict(index=index, role=role, rel=rel, material=material, bays=bays,
             bay_cells=bay_cells, storeys=storeys, upper="per_bay", width=bays * bay_cells)
    b["ground"] = ["win", "door", "win"] if ground is None else list(ground)
    b.update(extra)
    return b


class ValidateMixedTests(unittest.TestCase):
    """②③ 走 `compose.validate` 的规制条：一层木二层石被拒、木上压茅草被拒。"""

    def test_stone_wood_block_legal(self):
        b = _blk(material="stone", storeys=2, materials=["stone", "wood"])
        compose.validate(compose.place([b]))

    def test_wood_under_stone_block_rejected(self):
        b = _blk(material="wood", storeys=2, materials=["wood", "stone"])
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([b]))
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("上轻下重", str(cm.exception))
        self.assertIn("index=0", str(cm.exception))

    def test_thatch_above_wood_block_rejected(self):
        b = _blk(material="wood", storeys=2, materials=["wood", "thatch"])
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([b]))
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("木层之上", str(cm.exception))

    def test_crown_on_mixed_host_uses_top_material(self):
        # 宿主石底木顶：石塔压上来接触面是木，按上轻下重拒（块内逐层规则管不到块间）
        host = _blk(material="stone", storeys=3, materials=["stone", "wood", "wood"])
        tower = _blk(1, role="tower", rel="crown", material="stone", bays=1,
                     storeys=2, ground=["win"])
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([host, tower]))
        self.assertIn("上轻下重", str(cm.exception))


class InstantiateMixedTests(unittest.TestCase):
    """候选取值：list ＝ 逐层材质，按层数展开、末层重复到顶；全层同料归一成 material。"""

    def _recipe(self, material, storeys):
        return dict(blocks=[dict(material=material, bays=3, storeys=storeys,
                                 ground=["win", "door", "win"])])

    def test_list_candidate_expands_to_floors(self):
        out = compose.instantiate(self._recipe((["stone", "wood"],), 3), 0)[0]
        self.assertEqual(out["materials"], ["stone", "wood", "wood"])
        self.assertEqual(out["material"], "stone")

    def test_all_same_material_normalized(self):
        out = compose.instantiate(self._recipe((["wood", "wood"],), 2), 0)[0]
        self.assertEqual(out["material"], "wood")
        self.assertNotIn("materials", out)

    def test_scalar_candidate_unchanged(self):
        out = compose.instantiate(self._recipe(("stone", "brick"), 2), 0)[0]
        self.assertIn(out["material"], ("stone", "brick"))
        self.assertNotIn("materials", out)


class CardNameTests(unittest.TestCase):
    """④ 组合卡名的材质段：混材 `<底料>-<顶料>`，单料就是材质名（既有卡名不变）。"""

    def test_mixed_segment(self):
        block = dict(material="stone", materials=["stone", "wood", "wood"])
        self.assertEqual(layer_materials.card_material_segment(block), "stone-wood")

    def test_card_name_shape(self):
        self.assertEqual(compose.card_name("stone-wood", "house", 7, 24, "door_win"),
                         "shell_stone-wood_c_house_v7_w24_door_win")

    def test_single_material_segment_unchanged(self):
        self.assertEqual(layer_materials.card_material_segment(dict(material="brick")), "brick")


class RecipeMixedTests(unittest.TestCase):
    """配方表：house / shop 的合法变体里真的出得来混材（候选被删掉就报红）。"""

    def test_house_and_shop_emit_mixed_variants(self):
        seen = {}
        for key in ("house", "shop"):
            mats = set()
            for v in range(20):
                try:
                    out = compose.compose(recipes.RECIPES[key], v)
                except compose.CompositionError:
                    continue
                block = out["blocks"][0]["block"]
                if block.get("materials"):
                    mats.add(tuple(block["materials"]))
            self.assertTrue(mats, "%s 的 0-19 合法变体里没有混材块" % key)
            seen[key] = mats
        self.assertIn(("stone", "wood", "wood"), seen["house"])
        self.assertTrue(any(m[0] == "brick" for m in seen["shop"]),
                        "shop 应出得来砖上木")


if __name__ == "__main__":
    unittest.main()
