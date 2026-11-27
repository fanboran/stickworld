# -*- coding: utf-8 -*-
"""配方表（recipes.RECIPES 十个功能配方）的单测（纯 Python，标准库 unittest，不依赖 Blender / Godot）。

覆盖任务书 PB-4 验收四条：
1. 逐配方跑变体 0..19：合法变体数与面宽范围逐一等于任务书表格，并把该表打印一遍（附米换算）；
2. size 在体量级表里、opening 是四种开口之一；
3. parts 每项都有 part / on 两键，on 是本配方某个块的 role（主导块是 main）；
4. 同配方同变体号两次 compose 结果相等（抽 3 个配方各 1 个合法变体）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import os
import sys
import unittest

# 把工具目录加进 path，直接 import 同级 compose / recipes（纯脚本目录，非包）
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import compose
import recipes

#: 任务书表格的期望值：配方 → (合法变体数, 面宽最小格, 面宽最大格)
EXPECTED_TABLE = {
    "cottage": (8, 18, 24),
    "house": (8, 21, 28),
    "shop": (10, 21, 28),
    "tavern": (9, 32, 48),
    "bakery": (10, 31, 39),
    "smithy": (15, 32, 47),
    "warehouse": (16, 35, 48),
    "barn": (12, 32, 52),
    "inn": (19, 32, 48),
    "guildhall": (9, 32, 40),
}

#: 面宽换算：每格折算的米数（格 × 0.42）
CELL_METERS = 0.42

#: 开口风格的四种合法取值（验收第 2 条）
OPENING_KINDS = ("door_win", "door_forge", "open_stall", "gate")


def _is_legal(recipe, variant):
    """该变体号能否通过顶层 compose（抛 CompositionError 算不合法）。"""
    try:
        compose.compose(recipe, variant)
    except compose.CompositionError:
        return False
    return True


def _measure(key):
    """跑一个配方变体 0..19：返回 (合法变体数, 合法变体的面宽最小格, 最大格)。"""
    count = 0
    widths = []
    for v in range(20):
        if _is_legal(recipes.RECIPES[key], v):
            count += 1
            widths.append(compose.compose(recipes.RECIPES[key], v)["frontage"])
    if count == 0:
        return 0, None, None
    return count, min(widths), max(widths)


class TestVariantTable(unittest.TestCase):
    """验收第 1 条：变体 0..19 实跑，合法数与面宽逐一等于任务书表格。"""

    def test_variant_table(self):
        # 键集合双向对齐：多配方、少配方都算错
        self.assertEqual(set(recipes.RECIPES), set(EXPECTED_TABLE))
        rows = []
        for key in recipes.RECIPES:
            count, lo, hi = _measure(key)
            rows.append((key, count, lo, hi))
            self.assertGreaterEqual(count, 5, "%s 合法变体应不少于 5 个" % key)
        # 先打印实测表（配方 / 合法数 / 面宽格 / 面宽米），再逐行断言
        print()
        print("配方         合法变体数(/20)  面宽(格)   面宽(米)")
        for key, count, lo, hi in rows:
            print("%-12s %6d          %3d~%3d     %.2f~%.2f"
                  % (key, count, lo, hi, lo * CELL_METERS, hi * CELL_METERS))
        for key, count, lo, hi in rows:
            self.assertEqual((count, lo, hi), EXPECTED_TABLE[key],
                             "%s 实测 (合法数, 面宽min, 面宽max)=%r 与任务书表不符"
                             % (key, (count, lo, hi)))


class TestRecipeFields(unittest.TestCase):
    """验收第 2、3 条：size / opening / parts 的字段口径。"""

    def test_size_and_opening(self):
        for key, recipe in recipes.RECIPES.items():
            self.assertIn(recipe["size"], recipes.SIZE_CLASS_CELLS, key)
            self.assertIn(recipe["opening"], OPENING_KINDS, key)

    def test_parts_keys_and_roles(self):
        for key, recipe in recipes.RECIPES.items():
            # 未写 role 的块会被 instantiate 补成 main，这里按同口径取角色集合
            roles = {b.get("role", "main") for b in recipe["blocks"]}
            for item in recipe["parts"]:
                self.assertIn("part", item, key)
                self.assertIn("on", item, key)
                self.assertIn(item["on"], roles,
                              "%s 的部件挂点 on=%r 不是本配方任何块的 role" % (key, item["on"]))
                self.assertIn(item["part"], recipes.PART_NAMES,
                              "%s 的部件 part=%r 不在部件词表里" % (key, item["part"]))

    # 块的屋顶取值（定值或候选元组）都在屋顶词表里
    def test_roof_names(self):
        for key, recipe in recipes.RECIPES.items():
            for block in recipe["blocks"]:
                roofs = block["roof"] if isinstance(block["roof"], tuple) else (block["roof"],)
                for roof in roofs:
                    self.assertIn(roof, recipes.ROOF_NAMES, "%s 的屋顶 %r" % (key, roof))


class TestDeterminism(unittest.TestCase):
    """验收第 4 条：同配方同变体号两次 compose 结果相等。"""

    def test_compose_twice_equal(self):
        # 抽 3 个配方（小宅 / 酒馆 / 行会堂），各取第一个合法变体号
        for key in ("cottage", "tavern", "guildhall"):
            variant = next(v for v in range(20) if _is_legal(recipes.RECIPES[key], v))
            self.assertEqual(
                compose.compose(recipes.RECIPES[key], variant),
                compose.compose(recipes.RECIPES[key], variant),
                "%s 变体 %d" % (key, variant))


if __name__ == "__main__":
    unittest.main()
