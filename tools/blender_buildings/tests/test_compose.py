# -*- coding: utf-8 -*-
"""块组合器·实例化 的单测（纯 Python，标准库 unittest，不依赖 Blender / Godot）。

跑法：python -m unittest discover -s tools/blender_buildings/tests -v
"""

import os
import sys
import unittest

# 把工具目录加进 path，直接 import 同级 compose / recipes（纯脚本目录，非包）
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import compose
import recipes


def _recipe(*blocks):
    """测试用最小配方壳：本步只消费 blocks 字段。"""
    return dict(blocks=list(blocks))


class TestInstantiate(unittest.TestCase):
    """compose.instantiate：确定性、变体差异、可选块、ground、缺省与体量级表。"""

    # 1. 确定性：同配方同名字同变体号，连续两次调用输出逐字段相等
    def test_determinism_same_variant(self):
        recipe = _recipe(
            dict(bays=(3, 4), storeys=(2, 3), roof=("gable", "eave"),
                 ground=["door", "win", ("win", "shopfront")], jetty=True),
            dict(role="wing", side="right", bays=(1, 2), storeys=(1, 2), chance=0.6),
        )
        a = compose.instantiate(recipe, 7, name="tavern")
        b = compose.instantiate(recipe, 7, name="tavern")
        self.assertEqual(a, b)

    # 2. 变体有差异：bays / storeys 在 20 个变体里都取到过不止一个值
    def test_variants_differ(self):
        recipe = _recipe(dict(bays=(2, 4), storeys=(1, 3)))
        bays_values = {compose.instantiate(recipe, v)[0]["bays"] for v in range(20)}
        storeys_values = {compose.instantiate(recipe, v)[0]["storeys"] for v in range(20)}
        self.assertGreater(len(bays_values), 1)
        self.assertGreater(len(storeys_values), 1)

    # 3. 可选块：chance=0.0 恒不出现；chance=1.0 恒出现；chance=0.5 有出现也有缺席
    def test_chance_block(self):
        never = _recipe(dict(bays=1, chance=0.0))
        always = _recipe(dict(bays=1, chance=1.0))
        for v in range(30):
            self.assertEqual(len(compose.instantiate(never, v)), 0, "chance=0.0 应恒丢弃")
            self.assertEqual(len(compose.instantiate(always, v)), 1, "chance=1.0 应恒保留")
        half = _recipe(dict(bays=2), dict(bays=1, chance=0.5))
        kept = sum(1 for v in range(40) if len(compose.instantiate(half, v)) == 2)
        self.assertGreater(kept, 0, "chance=0.5 在 40 次取样里应至少出现一次")
        self.assertLess(kept, 40, "chance=0.5 在 40 次取样里应至少缺席一次")

    # 4. ground：不足 bays 补 win、超出截断、元组元素被取成其中之一
    def test_ground_pad_truncate_choice(self):
        padded = compose.instantiate(_recipe(dict(bays=3, ground=["door"])), 0)[0]
        self.assertEqual(padded["ground"], ["door", "win", "win"])
        truncated = compose.instantiate(
            _recipe(dict(bays=2, ground=["door", "win", "win", "win"])), 0)[0]
        self.assertEqual(truncated["ground"], ["door", "win"])
        picks = {
            compose.instantiate(
                _recipe(dict(bays=4, ground=["door", "win", "win", ("win", "shopfront")])), v
            )[0]["ground"][3]
            for v in range(24)
        }
        self.assertLessEqual(picks, {"win", "shopfront"})
        self.assertEqual(len(picks), 2, "元组候选在 24 个变体里两个取值都应出现")

    # 5. width 与缺省：width = bays*bay_cells；role/rel 缺省；可选块丢弃后 index 仍是书写序号
    def test_width_defaults_index(self):
        recipe = _recipe(
            dict(bays=2, bay_cells=7, storeys=2, jetty=True),
            dict(role="wing", side="right", bays=(1, 2), storeys=1, chance=0.5),
        )
        for v in range(20):
            blocks = compose.instantiate(recipe, v)
            self.assertEqual(blocks[0]["width"], blocks[0]["bays"] * blocks[0]["bay_cells"])
            self.assertEqual(blocks[0]["role"], "main")  # 未写 role 的块拿缺省
            self.assertEqual(blocks[0]["rel"], "abut")   # 未写 rel 的块拿缺省
            self.assertEqual(blocks[0]["index"], 0)
            self.assertTrue(blocks[0]["jetty"])          # 没提到的字段原样带过去
            self.assertTrue(all(b["width"] == b["bays"] * b["bay_cells"] for b in blocks))
            if len(blocks) == 2:
                self.assertEqual(blocks[1]["index"], 1)  # 可选块在场时 index=书写序号
            else:
                self.assertEqual(blocks[0]["index"], 0)  # 可选块被丢弃后 index 不变

    # 5b. bay_cells 缺省从 6/7/8 取，width 与之自洽
    def test_bay_cells_default(self):
        recipe = _recipe(dict(bays=(2, 4), storeys=1))
        cells_seen = set()
        for v in range(20):
            block = compose.instantiate(recipe, v)[0]
            self.assertIn(block["bay_cells"], (6, 7, 8))
            self.assertEqual(block["width"], block["bays"] * block["bay_cells"])
            cells_seen.add(block["bay_cells"])
        self.assertGreater(len(cells_seen), 1, "缺省 bay_cells 应随变体号有差异")


class TestRecipes(unittest.TestCase):
    # 6. 体量级表：五个体量级齐全、每个区间 lo <= hi
    def test_size_class_cells(self):
        self.assertEqual(set(recipes.SIZE_CLASS_CELLS), {"S1", "S2", "S3", "S4", "S5"})
        for size_class, (lo, hi) in recipes.SIZE_CLASS_CELLS.items():
            self.assertLessEqual(lo, hi, "%s 区间应 lo <= hi" % size_class)


if __name__ == "__main__":
    unittest.main()
