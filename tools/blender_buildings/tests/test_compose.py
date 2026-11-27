# -*- coding: utf-8 -*-
"""块组合器（实例化 + 摆放）的单测（纯 Python，标准库 unittest，不依赖 Blender / Godot）。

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


def _block(index, role="main", rel="abut", bays=3, bay_cells=6, storeys=2, **extra):
    """手写测试块：字段按 instantiate 的输出口径补齐（width = bays * bay_cells）。"""
    out = dict(index=index, role=role, rel=rel, bays=bays, bay_cells=bay_cells,
               storeys=storeys)
    out["width"] = bays * bay_cells
    out.update(extra)
    return out


def _by_block(placement):
    """摆放表按块 index 索引，方便逐块断言。"""
    return {p["block"]["index"]: p for p in placement}


class TestPlace(unittest.TestCase):
    """compose.place / compose.frontage：五种关系落位、落侧缺省、确定性与报错。"""

    # abut：主导 3×6=18、右侧翼 2×6=12、左侧厢 1×6=6；左块先落负位，全表平移后 0 起
    def test_place_abut(self):
        main_b = _block(0, role="main")
        right_b = _block(1, role="wing", side="right", bays=2, storeys=1)
        left_b = _block(2, role="annex", side="left", bays=1, storeys=1)
        out = compose.place([main_b, right_b, left_b])
        # 输出序＝临街排从左到右：左厢、主导、右翼
        self.assertEqual([p["block"] for p in out], [left_b, main_b, right_b])
        left_p, main_p, right_p = out
        self.assertEqual((left_p["x0"], left_p["w"]), (0, 6))
        self.assertEqual((main_p["x0"], main_p["w"]), (6, 18))
        self.assertEqual((right_p["x0"], right_p["w"]), (24, 12))
        for p in (left_p, right_p):
            self.assertEqual(p["host"], 0)   # abut 块的宿主都是主导块的 index
            self.assertEqual(p["row"], 0)
            self.assertEqual(p["z_base"], 0)
        self.assertIsNone(main_p["host"])    # 主导块自己 host=None
        self.assertEqual(main_p["rel"], "abut")
        self.assertEqual(compose.frontage(out), 36)

    # attach：宿主 4×6=24、附属 1×6=6：缺省 center → 9；left → 0；right → 18
    def test_place_attach_align(self):
        for align, want in ((None, 9), ("left", 0), ("right", 18)):
            extra = {} if align is None else {"align": align}
            host = _block(0, bays=4, storeys=2)
            att = _block(1, role="porch", rel="attach", bays=1, storeys=1, **extra)
            out = compose.place([host, att])
            p = out[1]  # 临街排在先、后排（row=1）在后
            self.assertEqual((p["x0"], p["w"]), (want, 6), "align=%s" % align)
            self.assertEqual(p["row"], 1)
            self.assertEqual(p["z_base"], 0)
            self.assertEqual(p["host"], 0)

    # front：宿主 4×8：没写 bay 落中间开间（bays//2=2）→ x0=16；bay=3 → x0=24
    def test_place_front_bay(self):
        for extra, want in (({}, 16), ({"bay": 3}, 24)):
            host = _block(0, bays=4, bay_cells=8, storeys=2)
            # front 块自带 width=14≠8，证明 w 用的是宿主开间宽而不是本块 width
            front = _block(1, role="porch", rel="front", bays=2, bay_cells=7,
                           storeys=1, **extra)
            out = compose.place([host, front])
            p = out[1]
            self.assertEqual((p["x0"], p["w"]), (want, 8), "extra=%s" % extra)
            self.assertEqual(p["row"], -1)
            self.assertEqual(p["z_base"], 0)
            self.assertEqual(p["host"], 0)

    # crown：宿主 3×6、3 层，crown 块 width=18 → w=min(18, 2×6)=12、以宿主居中 x0=3
    def test_place_crown(self):
        host = _block(0, bays=3, bay_cells=6, storeys=3)
        crown = _block(1, role="tower", rel="crown", bays=3, bay_cells=6, storeys=1)
        out = compose.place([host, crown])
        p = out[1]
        self.assertEqual(p["w"], 12)
        self.assertEqual(p["x0"], 3)
        self.assertEqual(p["z_base"], 3)          # 宿主 z_base 0 + 宿主 3 层
        self.assertEqual(p["row"], out[0]["row"])  # row 随宿主

    # recess：同一宿主 → 让出两端各 1 开间：x0=6、w=(3-2)×6=6，同样叠在宿主顶上
    def test_place_recess(self):
        host = _block(0, bays=3, bay_cells=6, storeys=3)
        rec = _block(1, role="wing", rel="recess", bays=1, bay_cells=6, storeys=1)
        out = compose.place([host, rec])
        p = out[1]
        self.assertEqual((p["x0"], p["w"]), (6, 6))
        self.assertEqual(p["z_base"], 3)
        self.assertEqual(p["row"], out[0]["row"])

    # 落侧缺省两例：配方里有带 side 的块 → 不带 side 的落相反侧；全无 side → 一律右侧
    def test_place_side_defaults(self):
        host = _block(0, bays=2, storeys=1)
        right = _block(1, role="wing", rel="abut", side="right", bays=1, storeys=1)
        plain = _block(2, role="annex", rel="abut", bays=1, storeys=1)
        got = _by_block(compose.place([host, right, plain]))
        # 第一个带 side 的块在右 → 无 side 的 plain 排左，平移后它最左端 x0=0
        self.assertEqual((got[2]["x0"], got[2]["w"]), (0, 6))
        self.assertEqual(got[0]["x0"], 6)
        self.assertEqual(got[1]["x0"], 18)
        self.assertEqual(got[2]["host"], 0)
        # 全无 side：一律右侧，按 index 从小到大从贴近主导块往外排
        host2 = _block(0, bays=2, storeys=1)
        a = _block(1, role="wing", rel="abut", bays=1, storeys=1)
        b2 = _block(2, role="annex", rel="abut", bays=1, storeys=1)
        got2 = _by_block(compose.place([host2, a, b2]))
        self.assertEqual(got2[0]["x0"], 0)
        self.assertEqual((got2[1]["x0"], got2[2]["x0"]), (12, 18))

    # 确定性：同一输入两次 place 逐字段相同
    def test_place_deterministic(self):
        blocks = [
            _block(0, ground=["door", "win", "win"]),
            _block(1, role="porch", rel="attach", bays=1, storeys=1, align="left"),
            _block(2, role="porch", rel="front", bay=0, bays=1, storeys=1),
            _block(3, role="tower", rel="crown", bays=1, storeys=1),
        ]
        self.assertEqual(compose.place(blocks), compose.place(blocks))

    # 报错：未知 rel（信息带 rel 与块 index）、没有主导块
    def test_place_errors(self):
        with self.assertRaises(ValueError) as cm:
            compose.place([_block(0, role="main"),
                           _block(1, role="wing", rel="canopy", bays=1)])
        self.assertIn("canopy", str(cm.exception))
        self.assertIn("1", str(cm.exception))
        with self.assertRaises(ValueError):
            compose.place([_block(0, role="wing"),
                           _block(1, role="annex", rel="attach", bays=1)])


if __name__ == "__main__":
    unittest.main()
