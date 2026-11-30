# -*- coding: utf-8 -*-
"""暖色灰泥七色与剥落灰泥的单测（纯 Python，不进 Blender）。

守的东西：七色表与线性换算、材质 key 的拼法、块 spec 的 `plaster` 字段合法性、`upper_row` 的三态
（缺省卡必须原样返回同一个对象——缺省 key 的节点图与材质槽序才不变）、剥落灰泥每格 2~3 处缺口的保底
式子、配方轮转出的色都合法且够杂、一栋楼一种色（主导块的色被翼楼继承）、灰泥候选不扰动别的字段。

跑法：python -m unittest discover -s tools/blender_buildings/tests
变异自检（验完改回）：`upper_row` 里把「没写色就原样返回」改成总是拷贝 → `test_upper_row_three_states` 红；
`slot_presence` 里把 `max(anchor, …)` 改成只取第三处项 → `test_slot_presence_always_two_or_three` 红；
`compose.instantiate` 里去掉 `setdefault` 继承 → `test_wings_inherit_main_block_color` 红；
`material_for` / `upper_row` 无视 `peeled` → `test_upper_row_with_peeled` 红；去掉翼楼继承剥落 → `test_wings_inherit_peeled` 红。"""

import unittest

import compose
import plaster_colors as PC
import recipes
import shell_materials


def _legal(recipe):
    out = []
    for v in range(20):
        try:
            compose.compose(recipe, v)
        except compose.CompositionError:
            continue
        out.append(v)
    return out


class ColorTableTests(unittest.TestCase):
    def test_tables_cover_the_same_seven_names(self):
        for table in (PC.PLASTER_SRGB, PC.PLASTER_LABEL, PC.PLASTER_LINEAR):
            self.assertEqual(set(table), set(PC.PLASTER_NAMES))
        self.assertEqual(PC.PLASTER_NAMES[0], PC.PLASTER_DEFAULT)
        self.assertIsNone(PC.PLASTER_SRGB["cream"])

    def test_srgb_round_trip_and_cream_literal(self):
        for v in (0, 1, 12, 128, 254, 255):
            self.assertEqual(PC.linear_to_srgb(PC.srgb_to_linear(v)), v, v)
        # cream 抄的是现行线性底色的原字面值，不由十六进制反算
        self.assertEqual(PC.PLASTER_LINEAR["cream"], (0.700, 0.645, 0.498))
        self.assertTrue(PC.srgb_hex("cream").startswith("DA"), PC.srgb_hex("cream"))
        for name, hex_text in PC.PLASTER_SRGB.items():
            if hex_text:
                self.assertEqual(PC.srgb_hex(name), hex_text)

    def test_material_names(self):
        self.assertEqual(PC.plaster_material("cream"), "plaster")
        self.assertEqual(PC.plaster_material("terracotta"), "plaster_terracotta")
        self.assertEqual(len(PC.COLORED_MATERIALS), len(PC.PLASTER_NAMES) - 1)
        self.assertNotIn("plaster", PC.COLORED_MATERIALS)

    def test_violation(self):
        for value in (None, "cream", "terracotta"):
            self.assertEqual(PC.violation(value), "", value)
        for value in ("", "mauve", "Butter", 3, ("butter",)):
            self.assertTrue(PC.violation(value), value)


class UpperRowTests(unittest.TestCase):
    def test_upper_row_three_states(self):
        wood = shell_materials.SHELL_MATERIALS["wood"]
        self.assertEqual(wood["walls_upper"], "plaster")
        # 没写色 / 写的就是缺省色：原样返回同一个对象
        self.assertIs(PC.upper_row(wood, None), wood)
        self.assertIs(PC.upper_row(wood, "cream"), wood)
        # 上层不是灰泥填充的行（石 / 砖 / 乱石 / 茅草的 plaster_old）：不换
        for name in ("thatch", "stone", "brick", "rubble"):
            row = shell_materials.SHELL_MATERIALS[name]
            self.assertIs(PC.upper_row(row, "rose"), row, name)
        # 有色：浅拷贝，只动 walls_upper 一个键
        colored = PC.upper_row(wood, "butter")
        self.assertIsNot(colored, wood)
        self.assertEqual(colored["walls_upper"], "plaster_butter")
        self.assertIs(colored["storeys"], wood["storeys"])
        self.assertEqual([k for k in wood if colored[k] != wood[k]], ["walls_upper"])
        self.assertEqual(wood["walls_upper"], "plaster")


class StuccoTests(unittest.TestCase):
    def test_stucco_keys(self):
        self.assertEqual(PC.stucco_key(), "stucco")
        self.assertEqual(PC.stucco_key("rose"), "stucco_rose")
        self.assertEqual(PC.stucco_key(sub="stone"), "stucco_stone")
        self.assertEqual(PC.stucco_key("rose", "stone"), "stucco_rose_stone")
        keys = PC.stucco_keys()
        self.assertEqual(len(set(keys)), 14)
        self.assertEqual(keys[:7], ["stucco"] + ["stucco_" + n for n in PC.PLASTER_NAMES[1:]])
        self.assertEqual(keys[7:], [k + "_stone" for k in keys[:7]])
        with self.assertRaises(ValueError):
            PC.stucco_key("mauve")
        with self.assertRaises(ValueError):
            PC.stucco_key(sub="wood")

    def test_slot_presence_always_two_or_three(self):
        for anchor in (0.0, 1.0):
            for third in (0.0, 1.0):
                for pick in (0.0, 1.0):
                    out = PC.slot_presence(anchor, third, pick)
                    self.assertEqual(len(out), 4)
                    self.assertTrue(2 <= sum(out) <= 3, (anchor, third, pick, out))
        self.assertEqual(PC.slot_presence(0.0, 0.0, 0.0), (1.0, 0.0, 0.0, 1.0))   # 保底对角线
        self.assertEqual(PC.slot_presence(1.0, 0.0, 1.0), (0.0, 1.0, 1.0, 0.0))
        self.assertEqual(PC.slot_presence(0.0, 1.0, 0.0), (1.0, 1.0, 0.0, 1.0))   # 第三处落在靠下一排
        self.assertEqual(PC.slot_presence(0.0, 1.0, 1.0), (1.0, 0.0, 1.0, 1.0))


class RecipeTests(unittest.TestCase):
    ROTATED = ("house", "bakery", "inn")

    def test_wood_jetty_only(self):
        self.assertEqual(shell_materials.SHELL_MATERIALS["wood"]["jetty"], 26.0)
        for name in ("thatch", "stone", "brick", "rubble"):
            self.assertEqual(shell_materials.SHELL_MATERIALS[name]["jetty"], 0.0, name)

    def test_rotation_covers_three_or_more_colors(self):
        for key in self.ROTATED:
            colors = set()
            for v in _legal(recipes.RECIPES[key]):
                for b in compose.instantiate(recipes.RECIPES[key], v, key):
                    color = b.get("plaster")
                    self.assertEqual(PC.violation(color), "", (key, v, color))
                    colors.add(color)
            self.assertGreaterEqual(len(colors - {None}), 3, (key, colors))

    def test_wings_inherit_main_block_color(self):
        """旅店主楼是砖、左翼是木：主块挑的灰泥色落到翼楼上（翼楼的灰泥山墙与主楼同色）。"""
        for v in _legal(recipes.RECIPES["inn"]):
            blocks = compose.instantiate(recipes.RECIPES["inn"], v, "inn")
            main = next(b for b in blocks if b.get("role", "main") == "main")
            wing = next(b for b in blocks if b.get("role") == "wing")
            self.assertIn(main.get("plaster"), PC.PLASTER_NAMES, v)
            self.assertEqual(wing.get("plaster"), main["plaster"], v)

    def test_validate_rejects_unknown_color(self):
        base = recipes.RECIPES["house"]
        bad = dict(base, blocks=[dict(base["blocks"][0], plaster="mauve")])
        messages = []
        for v in range(20):
            try:
                compose.compose(bad, v)
            except compose.CompositionError as why:
                messages.append(str(why))
        self.assertTrue(any("plaster 色名" in m for m in messages), messages[:3])

    def test_plaster_candidate_leaves_other_fields_untouched(self):
        """灰泥候选按字段级独立随机源取值：把 plaster 从配方里摘掉，其余字段的实例化结果逐字段相同。"""
        for key in self.ROTATED:
            recipe = recipes.RECIPES[key]
            stripped = dict(recipe, blocks=[{k: val for k, val in b.items() if k != "plaster"}
                                            for b in recipe["blocks"]])
            for v in range(20):
                with_plaster = [{k: val for k, val in b.items() if k != "plaster"}
                                for b in compose.instantiate(recipe, v, key)]
                self.assertEqual(with_plaster, compose.instantiate(stripped, v, key), (key, v))

    def test_house_mixes_peeled_and_intact(self):
        """民居按变体号轮转剥落：轮到 None 的变体不带键（与没加这个字段之前逐字段相同），轮到 True 的才剥落。"""
        seen = set()
        for v in range(20):
            blocks = compose.instantiate(recipes.RECIPES["house"], v, "house")
            peeled = any(b.get("peeled") for b in blocks)
            seen.add(peeled)
            for b in blocks:
                self.assertIn(b.get("peeled"), (None, True), (v, b.get("peeled")))
        self.assertEqual(seen, {True, False})


class PeeledTests(unittest.TestCase):
    """`peeled`（上层灰泥剥落）：合法性、材质名、行视图、组合器校验与继承。"""

    def test_peel_violation(self):
        for value in (None, True, False):
            self.assertEqual(PC.peel_violation(value), "", value)
        for value in (0, 1, "yes", ""):
            self.assertTrue(PC.peel_violation(value), value)

    def test_material_for(self):
        self.assertEqual(PC.material_for(None), "plaster")
        self.assertEqual(PC.material_for("rose"), "plaster_rose")
        self.assertEqual(PC.material_for(None, True), "stucco")          # 缺省色剥落 = 光秃秃的 stucco
        self.assertEqual(PC.material_for("rose", True), "stucco_rose")   # 剥落只出砖底
        self.assertEqual(PC.material_for("rose", False), "plaster_rose")

    def test_upper_row_with_peeled(self):
        wood = shell_materials.SHELL_MATERIALS["wood"]
        row = PC.upper_row(wood, None, True)                 # 缺省色 + 剥落：要换材质名，所以是拷贝
        self.assertIsNot(row, wood)
        self.assertEqual(row["walls_upper"], "stucco")
        self.assertIs(PC.upper_row(wood, None, False), wood)  # 不剥落不写色：仍是同一个对象
        self.assertIs(PC.upper_row(wood, "cream", False), wood)
        for name in ("brick", "stone", "rubble", "thatch"):   # 上层不是灰泥填充：剥落也不去改
            other = shell_materials.SHELL_MATERIALS[name]
            self.assertIs(PC.upper_row(other, "rose", True), other, name)

    def test_validate_rejects_non_bool(self):
        base = recipes.RECIPES["house"]
        bad = dict(base, blocks=[dict(base["blocks"][0], peeled="yes")])
        messages = []
        for v in range(20):
            try:
                compose.compose(bad, v)
            except compose.CompositionError as why:
                messages.append(str(why))
        self.assertTrue(any("peeled 只认布尔" in m for m in messages), messages[:3])

    def test_wings_inherit_peeled(self):
        base = recipes.RECIPES["inn"]
        recipe = dict(base, blocks=[dict(base["blocks"][0], peeled=True), base["blocks"][1]])
        for v in _legal(recipe):
            blocks = compose.instantiate(recipe, v, "inn")
            self.assertTrue(all(b.get("peeled") for b in blocks), v)


if __name__ == "__main__":
    unittest.main()
