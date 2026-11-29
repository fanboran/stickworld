# -*- coding: utf-8 -*-
"""开敞结构的柱列纯函数单测（纯 Python，标准库 unittest，不依赖 Blender / Godot）。

`canopy.column_count` / `canopy.column_xs` 是门厅（`porch.py`）与开敞结构共用的柱列口径：
柱数 / 柱位在系统 Python 里直接判，不用起 Blender。门厅从这个文件转出同名函数
（`porch._column_count` / `porch._column_xs` 是别名），上下限常量 `COL_MIN` / `COL_MAX` /
`COL_PITCH` 也只有这一份。

验收（任务书 PB-8a）：块宽 → 柱数与柱位——柱数落在门厅的 4~6 根上下限里、柱位落在块宽之内。
另加两条：柱列对称（柱位关于块心成对）、间距不小于目标间距；正中不留单柱（柱数恒为偶数）。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import os
import sys
import unittest

# 把工具目录加进 path，直接 import 同级 canopy（纯脚本目录，非包）
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import canopy


class ColumnLatticeTests(unittest.TestCase):
    """柱列纯函数：块宽 → 柱数 / 柱位（1~2 开间 = 6~16 格 = 192~512 px）。"""

    #: 开敞结构的块宽（px）：1 开间 6/7/8 格、2 开间 12/14/16 格
    WIDTHS = (192.0, 224.0, 256.0, 384.0, 448.0, 512.0)

    # 柱数：夹在门厅的上下限（4~6）里，且恒为偶数（正中不开柱，5 根时正对棚心）
    def test_count_bounds_and_even(self):
        seen = set()
        for W in self.WIDTHS:
            n = canopy.column_count(W)
            self.assertGreaterEqual(n, canopy.COL_MIN, "W=%.0f 柱数 %d 少于下限" % (W, n))
            self.assertLessEqual(n, canopy.COL_MAX, "W=%.0f 柱数 %d 超过上限" % (W, n))
            self.assertEqual(n % 2, 0, "W=%.0f 柱数 %d 不是偶数（正中会立一根柱）" % (W, n))
            seen.add(n)
        self.assertEqual(seen, {4, 6}, "窄块应得 4 根、宽块应得 6 根，实测 %r" % (seen,))

    # 柱位：落在块宽之内（两端各内缩 16）、关于块心对称、间距相等且不小于目标间距
    def test_xs_inside_symmetric_even_pitch(self):
        for W in self.WIDTHS:
            n = canopy.column_count(W)
            xs = canopy.column_xs(W, n)
            self.assertEqual(len(xs), n, "W=%.0f 柱位个数与柱数不符" % W)
            self.assertGreaterEqual(min(xs), -W / 2.0 + 16.0 - 1e-9,
                                    "W=%.0f 最左柱悬出块边：%.2f" % (W, min(xs)))
            self.assertLessEqual(max(xs), W / 2.0 - 16.0 + 1e-9,
                                 "W=%.0f 最右柱悬出块边：%.2f" % (W, max(xs)))
            for a, b in zip(xs, reversed(xs)):
                self.assertAlmostEqual(a, -b, msg="W=%.0f 柱列不对称" % W)
            gaps = [xs[i + 1] - xs[i] for i in range(n - 1)]
            for gap in gaps:
                self.assertAlmostEqual(gap, gaps[0], msg="W=%.0f 柱距不等" % W)
            self.assertGreaterEqual(gaps[0], canopy.COL_PITCH - 1e-9,
                                    "W=%.0f 柱距 %.2f 小于目标间距 %.2f"
                                    % (W, gaps[0], canopy.COL_PITCH))

    # 单根柱的退化分支：落在块心（门厅与棚都不走这条，口径本身仍要守）
    def test_single_column_at_center(self):
        self.assertEqual(canopy.column_xs(192.0, 1), [0.0])


if __name__ == "__main__":
    unittest.main()
