# -*- coding: utf-8 -*-
"""首层摆法规则（`ground_rules.violation` / `gate_width`）的单测：纯 Python，不依赖 Blender。

跑法：python -m unittest discover -s tools/blender_buildings/tests -v
规则是什么见 `ground_rules.py` 头注。
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import ground_rules as G

#: 常用开间宽（px）：6 格 = 192，8 格 = 256
BAY6 = 6 * G.CELL_PX
BAY8 = 8 * G.CELL_PX


class LegalTests(unittest.TestCase):
    """合规摆法：整面敞口 / 混排敞口 / 居中大门 / 偏置大门 / 实墙 / 单开间。"""

    def test_whole_face_stall(self):
        self.assertEqual(G.violation(["stall"] * 3, 3, BAY6), "")

    def test_mixed_stall(self):
        # 店面：一间敞口 + 门 + 两窗（真实配方 shop 的写法）
        self.assertEqual(G.violation(["stall", "door", "win", "win"], 4, BAY6), "")
        # 敞口在中间、连着两间，两侧是墙开间
        self.assertEqual(G.violation(["win", "stall", "stall", "door", "win"], 5, BAY6), "")

    def test_centered_gate(self):
        # 仓库式：六开间、大门落在第 2 间（偶数开间的偏置）
        self.assertEqual(
            G.violation(["win", "win", "gate", "win", "win", "win"], 6, BAY6), "")
        # 谷仓式：大门落在第 0 间
        self.assertEqual(G.violation(["gate", "win", "win", "win"], 4, BAY6), "")
        # 单块壳体卡的居中大门（奇数开间）
        self.assertEqual(G.violation(["blank", "gate", "blank"], 3, BAY6), "")

    def test_plain_walls_and_single_bay(self):
        self.assertEqual(G.violation(["door"], 1, BAY8), "")
        self.assertEqual(G.violation(["blank", "blank"], 2, BAY8), "")


class GateWidthTests(unittest.TestCase):
    """门宽：按整块宽取式 → 夹进所在开间（两侧各留 24 px）。"""

    def test_by_block_width(self):
        # 居中大门的单块卡（开间 ≥ 224）：整块宽 0.58 倍超过 168，仍取 168
        self.assertEqual(G.gate_width(3 * 224.0, 224.0), G.GATE_W_MAX)

    def test_clamped_by_narrow_bay(self):
        # 一开间 150：留 24 后只剩 126，比整块宽取式窄
        self.assertAlmostEqual(G.gate_width(600.0, 150.0), 126.0)
        # 开间刚好放得下 168（最低可建开间 192）
        self.assertAlmostEqual(G.gate_width(6 * 192.0, BAY6), G.GATE_W_MAX)


class ViolationTests(unittest.TestCase):
    """不合规摆法：长度 / 未知种类 / 两座大门 / 开间太窄的大门 / 开间数非法。"""

    def test_length_mismatch(self):
        self.assertIn("长度", G.violation(["door", "win"], 3, BAY6))
        self.assertIn("长度", G.violation(["door", "win", "win"], 2, BAY6))

    def test_unknown_kind(self):
        self.assertIn("未知首层开口", G.violation(["door", "shopfront", "win"], 3, BAY6))

    def test_two_gates(self):
        why = G.violation(["gate", "win", "gate", "win"], 4, BAY6)
        self.assertIn("至多一座", why)

    def test_gate_bay_too_narrow(self):
        # 开间 120：留 24 后只剩 96，放不下下限 110
        why = G.violation(["win", "gate", "win"], 3, 120.0)
        self.assertIn("太窄", why)
        self.assertIn("110", why)

    def test_zero_bays(self):
        with self.assertRaises(ValueError):
            G.violation([], 0, BAY6)


if __name__ == "__main__":
    unittest.main()
