# -*- coding: utf-8 -*-
"""组合卡择优器（tools/dev/pick_composed_cards.py）的单测（纯 Python，标准库 unittest）。

覆盖 PB-7 第 1 步验收：十五个配方每个 pick() 返回的变体号都合法（compose 不抛）、
数量 ≤ n、面宽序列单调不降、合法集的最窄与最宽在两端；
同一配方两次 pick 结果一致（确定性）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
    "dev"))

import compose  # noqa: E402
import recipes  # noqa: E402
import pick_composed_cards as P  # noqa: E402


class PickTests(unittest.TestCase):
    N = 4

    def test_all_recipes(self):
        """十五个配方逐个核对：合法、数量、单调、两端。"""
        for key, recipe in recipes.RECIPES.items():
            with self.subTest(recipe=key):
                legal = P.legal_variants(recipe)
                self.assertGreaterEqual(len(legal), 5,
                                        "%s 合法变体不足（%d 个）" % (key, len(legal)))
                widths = dict(legal)
                vs = P.pick(recipe, self.N)
                # 数量 ≤ n（合法变体都 ≥ 5，实际应恰为 n）
                self.assertLessEqual(len(vs), self.N)
                self.assertGreaterEqual(len(vs), 1)
                for v in vs:
                    # 变体号都合法：compose 不抛，且面宽与合法表一致
                    comp = compose.compose(recipe, v)
                    self.assertEqual(comp["frontage"], widths[v])
                # 面宽序列单调不降（按面宽从窄到宽排序）
                ws = [widths[v] for v in vs]
                self.assertEqual(ws, sorted(ws))
                # 最窄与最宽在两端
                all_ws = [w for _, w in legal]
                self.assertEqual(ws[0], min(all_ws), "%s 最窄不在端" % key)
                self.assertEqual(ws[-1], max(all_ws), "%s 最宽不在端" % key)

    def test_deterministic(self):
        """同配方两次 pick 逐个变体号相同（确定性硬要求）。"""
        for key in ("tavern", "chapel", "guildhall"):
            recipe = recipes.RECIPES[key]
            self.assertEqual(P.pick(recipe, self.N), P.pick(recipe, self.N))

    def test_n_edges(self):
        """n 的边界：n=2 只取最窄与最宽；n ≥ 合法数时全部保留（不足 n 个全留）。"""
        recipe = recipes.RECIPES["cottage"]                 # cottage 合法 8 个
        legal = P.legal_variants(recipe)
        vs2 = P.pick(recipe, 2)
        self.assertEqual(vs2, [legal[0][0], legal[-1][0]])  # 最窄、最宽
        vs_all = P.pick(recipe, 100)
        self.assertEqual(sorted(vs_all), sorted(v for v, _ in legal))
        self.assertEqual(P.pick(recipe, len(legal)), [v for v, _ in legal])


if __name__ == "__main__":
    unittest.main()
