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
import ground_rules
import layer_materials
import recipes
import shell_materials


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

    # 5c. 材质写 "main" 的块跟主导块同材质：主导块材质随变体号变、配楼跟着变；
    #     写了具体材质的块不受影响；主导块自己写 "main" 不改（留给规制条报错）
    def test_material_follows_main(self):
        recipe = _recipe(dict(material=("stone", "brick"), bays=5, storeys=3),
                         dict(material="main", role="wing", side="right", bays=2, storeys=2),
                         dict(material="wood", role="wing", side="left", bays=2, storeys=2))
        seen = set()
        for v in range(12):
            blocks = compose.instantiate(recipe, v)
            self.assertEqual(blocks[1]["material"], blocks[0]["material"], "配楼应与主导块同材质")
            self.assertEqual(blocks[2]["material"], "wood", "写了具体材质的块不受影响")
            seen.add(blocks[0]["material"])
        self.assertEqual(seen, {"stone", "brick"})
        only = compose.instantiate(_recipe(dict(material="main", bays=2, storeys=1)), 0)
        self.assertEqual(only[0]["material"], "main")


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


# ---------------------------------------------------------------------------
# PB-3c：六条合法性（validate）与顶层 compose 的用例。造块助手 blk 与配方
# RECIPE 均照任务书原样；违例用例断言错误信息含条名与 index=N。
# ---------------------------------------------------------------------------


def blk(index, role="wing", rel="abut", material="wood", bays=3, bay_cells=6, storeys=1, ground=None, **extra):
    """手写一个块 dict（字段同 instantiate 的输出）；ground 缺省 = 第一间门、其余窗。"""
    b = dict(index=index, role=role, rel=rel, material=material, bays=bays, bay_cells=bay_cells,
             storeys=storeys, upper="per_bay", width=bays * bay_cells)
    b["ground"] = ["door"] + ["win"] * (bays - 1) if ground is None else list(ground)
    b.update(extra)
    return b


RECIPE = {"name": "tavern", "level": "R2", "size": "S3", "blocks": [
    dict(material="brick", bays=3, bay_cells=8, storeys=3, ground=["win", "door", "win"]),
    dict(material="brick", role="wing", rel="abut", side="right", bays=2, bay_cells=6, storeys=2, ground=["win", "win"]),
    dict(material="wood", role="annex", rel="attach", bays=1, bay_cells=6, storeys=1, ground=["win"]),
]}


class ValidateTests(unittest.TestCase):
    """compose.validate 六条合法性（合法 4 例 + 违例 15 例）与顶层 compose。"""

    # ── 合法用例（任务书：validate(place([...])) 不抛）────────────────────────

    # 附属块的开间数：1 开间的块一格开口只能是门或窗之一——写 door 就没有窗（规制条要每块
    # 除门廊外至少一个窗），写 win 才合法（附属块自己不需要门，连通条只要求它的宿主有可通行
    # 开口）。下面带门的附属块都取 2 开间「门 + 窗」。
    def test_legal_attach_wing(self):
        # 合法用例 1：主导 2 层 + attach 附属 2 开间 1 层——承重（x ⊆ 宿主、宿主在临街
        # 排地面）与主从（附属矮 1 层）应过
        compose.validate(compose.place([
            blk(0, role="main", storeys=2),
            blk(1, rel="attach", bays=2),
        ]))

    def test_legal_attach_wing_single_bay_window_only(self):
        # 合法用例 1b：1 开间的附属块只有窗、没有门——合法（宿主有门即可）
        compose.validate(compose.place([
            blk(0, role="main", storeys=2),
            blk(1, rel="attach", bays=1, ground=["win"]),
        ]))

    def test_legal_single_storey_wing(self):
        # 合法用例 3：主导 1 层 3 开间 + 右侧 2 开间 1 层侧翼——单层建筑靠面宽分主从
        compose.validate(compose.place([
            blk(0, role="main"),
            blk(1, side="right", bays=2),
        ]))

    # 合法用例 2：主导 2 层 + crown 塔 2 开间 3 层——塔不受主从层数限制
    def test_legal_crown_tower(self):
        compose.validate(compose.place([
            blk(0, role="main", storeys=2),
            blk(1, rel="crown", role="tower", bays=2, storeys=3),
        ]))

    # 合法用例 4：主导 2 层 + front 门廊 1 层无窗——门廊免查「有窗」
    def test_legal_front_porch(self):
        compose.validate(compose.place([
            blk(0, role="main", storeys=2),
            blk(1, role="porch", rel="front", bays=1, ground=["blank"]),
        ]))

    # ── 违例用例（assertRaises(CompositionError)，信息含条名与 index=N）────────

    # 承重 1：附属块 3 开间 18 格宽、宿主只有 2 开间 12 格——place 居中得
    # x0=(12-18)//2=-3，左端落在宿主 x0=0 之外
    def test_loadbearing_attach_wider_than_host(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", bays=2, storeys=3),
                blk(1, rel="attach", bays=3),
            ]))
        self.assertIn("违反承重", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 承重 2：门廊两层——front 只能 1 层
    def test_loadbearing_front_two_storeys(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", storeys=2),
                blk(1, role="porch", rel="front", bays=1, storeys=2, ground=["blank"]),
            ]))
        self.assertIn("违反承重", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 承重 3：门廊挂在后排附属块（row=1）上——宿主不在临街排地面上
    def test_loadbearing_front_host_back_row(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", storeys=2),
                blk(1, rel="attach", bays=3),
                blk(2, role="porch", rel="front", ground=["blank"], host=1),
            ]))
        self.assertIn("违反承重", str(cm.exception))
        self.assertIn("index=2", str(cm.exception))

    # 上轻下重：石塔（权重 3）叠在木主导块（权重 2）顶上
    def test_lighter_above_crown_heavier_material(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", storeys=3),
                blk(1, rel="crown", role="tower", bays=1, storeys=2, material="stone"),
            ]))
        self.assertIn("违反上轻下重", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 连通 1：附属块的宿主（主导块）首层全是窗、没有可通行开口；左侧翼有门，
    # 所以临街排那条不违例——违例落在附属块上
    def test_passage_host_without_opening(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", storeys=2, ground=["win", "win", "win"]),
                blk(1, rel="attach", bays=1, ground=["win"]),
                blk(2, side="left", bays=1),
            ]))
        self.assertIn("违反连通", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 连通 2：临街排连续两块（主导、右侧翼）都没有可通行开口——报段首块
    def test_passage_two_consecutive_blocks(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", ground=["win", "win", "win"]),
                blk(1, bays=1, ground=["win"]),
            ]))
        self.assertIn("违反连通", str(cm.exception))
        self.assertIn("index=0", str(cm.exception))

    # 连通 3：临街排只有一块且它没有可通行开口
    def test_passage_single_street_block(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", ground=["win", "win", "win"]),
            ]))
        self.assertIn("违反连通", str(cm.exception))
        self.assertIn("index=0", str(cm.exception))

    # 连通 4：屋顶上的块不参与「沿街相邻」——主导块 3 层、两翼都只有窗、屋顶叠一座钟楼：
    #          按旧口径钟楼（row 随宿主 = 0）排进临街排，把右翼和主导块隔开、判出一段连续
    #          无开口；实际两翼都贴着有门的主导块，合法
    def test_passage_ignores_roof_blocks(self):
        compose.validate(compose.place([
            blk(1, side="left", bays=2, ground=["win", "win"]),
            blk(0, role="main", storeys=3, material="brick"),
            blk(2, side="right", bays=2, ground=["win", "win"]),
            blk(3, role="tower", rel="crown", bays=1, storeys=2, material="stone", ground=["win"]),
        ]))
        # 没有屋顶块时同一条真违例照报：两翼之间没有主导块（都是窗），连续两块无开口
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(1, side="left", bays=2, ground=["win", "win"]),
                blk(0, role="main", storeys=3, ground=["win", "win", "win"]),
                blk(2, side="right", bays=2, ground=["win", "win"]),
            ]))
        self.assertIn("违反连通", str(cm.exception))

    # 主从 1：两个主导块——报第二个及之后的第一个
    def test_hierarchy_two_mains(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main"),
                blk(1, role="main", bays=1),
            ]))
        self.assertIn("违反主从", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 主从 2：主导 2 层、侧翼同高——附属块须矮至少 1 层
    def test_hierarchy_wing_same_height(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", storeys=2),
                blk(1, bays=1, storeys=2),
            ]))
        self.assertIn("违反主从", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 主从 3：单层主导块的侧翼开间数不少于主导块（3 不少于 3）——单层靠面宽分主从
    def test_hierarchy_wing_not_narrower(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main"),
                blk(1, bays=3),
            ]))
        self.assertIn("违反主从", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 主从 4：塔 3 开间——tower 只要求 ≤ 2 开间
    def test_hierarchy_tower_three_bays(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", storeys=2),
                blk(1, rel="crown", role="tower", bays=3, storeys=1),
            ]))
        self.assertIn("违反主从", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 规制 1：bay_cells=5 不在 (6, 7, 8) 里
    def test_regulation_bay_cells(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main"),
                blk(1, bays=1, bay_cells=5),
            ]))
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 规制 2：茅草只能 1 层（材质表 max_floors=1）
    def test_regulation_thatch_two_storeys(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", storeys=3),
                blk(1, bays=1, material="thatch", storeys=2),
            ]))
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("index=1", str(cm.exception))

    # 规制 3：材质不在材质表里
    def test_regulation_unknown_material(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([blk(0, role="main", material="marble")]))
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("index=0", str(cm.exception))

    # 规制 4：单层、没有窗（首层全是门/空墙）
    def test_regulation_no_window(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([
                blk(0, role="main", ground=["door", "blank", "blank"]),
            ]))
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("index=0", str(cm.exception))

    # 规制 5：屋顶不在词表里（hip 还没接；缺 roof 键按 eave 算，不报）
    def test_regulation_roof(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place([blk(0, role="main", roof="hip")]))
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("index=0", str(cm.exception))
        self.assertIn("hip", str(cm.exception))
        compose.validate(compose.place([blk(0, role="main", roof="shed")]))

    # ── 顶层 compose ─────────────────────────────────────────────────────────

    # 酒馆配方：主导 4×6=24 临街、右翼 2×6=12 贴右、后厢 1 开间居中挂后排；
    # 总面宽 36 落在 S3 [31, 52]；配方没写 parts，部件挂点表是空表
    def test_compose_tavern(self):
        out = compose.compose(RECIPE, 0)
        self.assertEqual(out["frontage"], 36)
        self.assertEqual(out["parts"], [])
        self.assertEqual([(p["x0"], p["w"], p["row"]) for p in out["blocks"]],
                         [(0, 24, 0), (24, 12, 0), (9, 6, 1)])
        self.assertEqual([p["block"]["index"] for p in out["blocks"]], [0, 1, 2])

    # 同配方同变体号整个 dict 相等（实例化、摆放、校验、面宽全链路确定）
    def test_compose_deterministic(self):
        self.assertEqual(compose.compose(RECIPE, 7), compose.compose(RECIPE, 7))

    # 体量级断言：36 格落不进 S2 [19, 31]、也落不进 S4 [60, 143]；不在表里的
    # S9 与去掉 size 键同样抛 CompositionError
    def test_compose_size_class(self):
        for size in ("S2", "S4", "S9"):
            with self.assertRaises(compose.CompositionError) as cm:
                compose.compose(dict(RECIPE, size=size), 0)
            self.assertIn("违反体量级", str(cm.exception), size)
        no_size = dict(RECIPE)
        del no_size["size"]
        with self.assertRaises(compose.CompositionError) as cm:
            compose.compose(no_size, 0)
        self.assertIn("违反体量级", str(cm.exception))


# ---------------------------------------------------------------------------
# PB-8a：开敞结构（role="canopy"）。canopy 只有柱与顶、没有墙——它自己那几条规制
# （1 层 / 茅草或木 / 只能 abut / 不能当宿主 / 首层不设开口）在「开敞结构」条里判，
# 免查窗在规制条。每个反例都只被本条约住：主导块 3 层、棚 1 层，主从条放行；棚首层
# 全 blank 属于合规摆法（ground_rules 的 blank），单独一块无开口也不触发连通条。
# ---------------------------------------------------------------------------


def _canopy(**extra):
    """开敞结构的块（canopy 的合规基线）：1 层、木、沿街贴排、首层全 blank。"""
    base = dict(role="canopy", rel="abut", material="wood", bays=2, storeys=1,
                ground=["blank", "blank"])
    base.update(extra)
    return blk(1, **base)


class CanopyTests(unittest.TestCase):
    """compose.validate 的「开敞结构」条：合规两例（木 / 茅草）+ 五例违例。"""

    def _violation(self, *blocks):
        """place + validate 的第一处违例信息（不管哪条，由调用方断言条名）。"""
        with self.assertRaises(compose.CompositionError) as cm:
            compose.validate(compose.place(list(blocks)))
        return str(cm.exception)

    # 合规：木柱棚与茅草棚各一例——1 层、沿街贴排、首层全 blank，只有柱子与顶
    def test_legal_canopy(self):
        for mat in ("wood", "thatch"):
            compose.validate(compose.place([
                blk(0, role="main", bays=3, storeys=3),
                _canopy(material=mat),
            ]))

    # 违例 1：2 层——木族层数范围（1~3）与主从条都放行，只有开敞结构条拦得住
    def test_canopy_two_storeys(self):
        msg = self._violation(blk(0, role="main", bays=3, storeys=3),
                              _canopy(storeys=2))
        self.assertIn("违反开敞结构", msg)
        self.assertIn("index=1", msg)
        self.assertIn("1 层", msg)

    # 违例 2：石造——柱子棚只能茅草 / 木（石族自身 2 层起，本条先报出「材质」）
    def test_canopy_stone(self):
        msg = self._violation(blk(0, role="main", bays=3, storeys=3),
                              _canopy(material="stone"))
        self.assertIn("违反开敞结构", msg)
        self.assertIn("index=1", msg)
        self.assertIn("stone", msg)

    # 违例 3：rel=front——本批不做凸出的悬挑棚，棚只能沿街贴排
    def test_canopy_front(self):
        msg = self._violation(blk(0, role="main", bays=3, storeys=3),
                              _canopy(rel="front"))
        self.assertIn("违反开敞结构", msg)
        self.assertIn("index=1", msg)
        self.assertIn("front", msg)

    # 违例 4：给棚顶上再压一座塔（crown 以棚为宿主）——开敞柱列承不住
    def test_canopy_as_host(self):
        tower = blk(2, role="tower", rel="crown", bays=1, storeys=1,
                    ground=["win"], host=1)
        msg = self._violation(blk(0, role="main", bays=3, storeys=3),
                              _canopy(), tower)
        self.assertIn("违反开敞结构", msg)
        self.assertIn("index=1", msg)
        self.assertIn("宿主", msg)

    # 违例 5：首层开出开口——没有墙就没有开口，ground 只能是 blank
    def test_canopy_ground_opening(self):
        msg = self._violation(blk(0, role="main", bays=3, storeys=3),
                              _canopy(ground=["door", "blank"]))
        self.assertIn("违反开敞结构", msg)
        self.assertIn("index=1", msg)
        self.assertIn("blank", msg)


# ---------------------------------------------------------------------------
# 等级规制（19 §六）：主导块开间数按等级、R2 起奇数开间、奇数开间的正门居中。
# 三条各有一个「只被本条约住」的探针：R3 主块 3 开间只过不了等级区间、R2 主块 4 开间只
# 过不了奇偶、R2 主块 3 开间门偏置只过不了居中——去掉任一条，都有专门的用例报红。
# ---------------------------------------------------------------------------


def _level_recipe(level, bays, ground, size, bay_cells=6, storeys=2, material="brick"):
    """只含一个主块的探针配方：体量级与面宽先配好，让等级规制是唯一可能报的一条。"""
    return dict(name="probe", level=level, size=size, opening="door_win",
                blocks=[dict(material=material, bays=bays, bay_cells=bay_cells,
                             storeys=storeys, roof="eave", ground=list(ground))])


class LevelRegulationTests(unittest.TestCase):
    """compose 的等级规制三条：两个控制例 + 五例反例 + 不带配方时跳过。"""

    # 控制例 1：R2 主块 5 开间、正门在正中一间——过（30 格落进 S2）
    def test_legal_odd_centered(self):
        out = compose.compose(_level_recipe("R2", 5, ["win", "win", "door", "win", "win"],
                                           "S2"), 0)
        self.assertEqual(out["frontage"], 30)

    # 控制例 2：R1 可以双开间、门在偏侧（19 §六：双开间只用于附属体与 R0~R1）——
    # 2 开间主块 + 1 开间附属，总面宽 24 落进 S1
    def test_legal_r1_double_bays(self):
        recipe = dict(name="probe", level="R1", size="S1", opening="door_win", blocks=[
            dict(material="thatch", bays=2, bay_cells=8, storeys=1, roof="eave",
                 ground=["door", "win"]),
            dict(material="thatch", role="annex", rel="abut", bays=1, bay_cells=8,
                 storeys=1, roof="shed", ground=["win"]),
        ])
        self.assertEqual(compose.compose(recipe, 0)["frontage"], 24)

    # 反例 1：主块开间数出等级区间——R3（5~7）只有 3 开间、R2（3~5）有 7 开间；
    # 两例都是奇数开间、门也在正中，只违等级开间数这一条
    def test_bays_out_of_level(self):
        for level, bays, cells, size, ground in (
                ("R3", 3, 7, "S2", ["win", "door", "win"]),
                ("R2", 7, 6, "S3", ["win", "win", "win", "door", "win", "win", "win"])):
            with self.assertRaises(compose.CompositionError) as cm:
                compose.compose(_level_recipe(level, bays, ground, size, bay_cells=cells), 0)
            self.assertIn("违反规制", str(cm.exception))
            self.assertIn("开间数 %d 不在等级 %s" % (bays, level), str(cm.exception))

    # 反例 2：R2 主块 4 开间（偶数）——在等级区间里、也没有正中一间，只违奇偶
    def test_even_bays_main(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.compose(_level_recipe("R2", 4, ["door", "win", "win", "win"], "S2"), 0)
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("偶数", str(cm.exception))
        self.assertIn("index=0", str(cm.exception))

    # 反例 3：R3 主块 4 开间——行会堂那处系统性偏离（等级 5~7 却出 4 开间）
    def test_r3_four_bays(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.compose(_level_recipe("R3", 4, ["win", "door", "win", "win"], "S2",
                                          storeys=3), 0)
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("开间数 4 不在等级 R3", str(cm.exception))

    # 反例 4：R2 主块 3 开间（奇数）但门在偏侧——只违「正门落在中间开间」
    def test_odd_bays_door_off_center(self):
        with self.assertRaises(compose.CompositionError) as cm:
            compose.compose(_level_recipe("R2", 3, ["door", "win", "win"], "S2",
                                          bay_cells=7), 0)
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("正中开间 1", str(cm.exception))
        self.assertIn("[0]", str(cm.exception))

    # 反例 5：配方没写 level——直接报（十个配方都必须写，不许静默放行）
    def test_missing_level(self):
        recipe = _level_recipe("R2", 5, ["win", "win", "door", "win", "win"], "S3")
        del recipe["level"]
        with self.assertRaises(compose.CompositionError) as cm:
            compose.compose(recipe, 0)
        self.assertIn("等级", str(cm.exception))

    # 直接对摆放表调 validate（不带配方）不查等级三条：等级在配方上、摆放表里没有
    def test_validate_without_recipe_skips_levels(self):
        placement = compose.place([
            blk(0, role="main", bays=4, storeys=2, ground=["door", "win", "win", "win"]),
        ])
        compose.validate(placement)                       # 不带配方：只过六条
        with self.assertRaises(compose.CompositionError):  # 带配方：R2 主块 4 开间报偶数
            compose.validate(placement, dict(name="probe", level="R2"))


# ---------------------------------------------------------------------------
# 部件挂点表。摆放表用 blk + place 手搭：主导块 3 开间（门 + 2 窗）x0=0、宽 18；
# 右翼 2 开间（门 + 窗）x0=18。配方的块条目只用到 role / ground / chance。
# ---------------------------------------------------------------------------

MAIN_SPEC = dict(material="wood", bays=3, bay_cells=6, storeys=2, ground=["door", "win", "win"])
WING_SPEC = dict(material="wood", role="wing", side="right", bays=2, bay_cells=6, storeys=1,
                 ground=["door", "win"])


def _placed():
    return compose.place([
        blk(0, role="main", storeys=2, ground=["door", "win", "win"]),
        blk(1, bays=2, ground=["door", "win"]),
    ])


def _anchors(*parts, blocks=(MAIN_SPEC, WING_SPEC), placement=None, variant=0):
    recipe = dict(name="t", blocks=list(blocks), parts=list(parts))
    return compose.anchor_parts(recipe, placement or _placed(), variant, "t")


def _xys(anchors):
    """挂点表 → [(part, block, bay, x)]，断言用（opening 另外单独查）。"""
    return [(a["part"], a["block"], a["bay"], a["x"]) for a in anchors]


class AnchorTests(unittest.TestCase):
    """compose.anchor_parts：挂点怎么选、配方写错怎么报（装配器设计 §三第 5 步）。"""

    # 1. 写了 at：取 ground == at 的开间，每个这种开间各挂一个；x = 开间中心（格）
    def test_at_picks_matching_bays(self):
        anchors = _anchors(dict(part="porch", on="main", at="door"),
                           dict(part="awning", on="main", at="win"))
        self.assertEqual(_xys(anchors), [("porch", 0, 0, 3.0),
                                         ("awning", 0, 1, 9.0), ("awning", 0, 2, 15.0)])
        self.assertEqual([a["opening"] for a in anchors], ["door", "win", "win"])

    # 2. 宿主按 role 找：挂在右翼上的门廊落在右翼的门开间（x = 18 + 3）
    def test_host_resolved_by_role(self):
        anchors = _anchors(dict(part="sign", on="wing", at="door"))
        self.assertEqual(_xys(anchors), [("sign", 1, 0, 21.0)])

    # 3. 没写 at：只挂正中一个开间——奇数开间取正中、偶数开间取偏右的那个
    def test_no_at_middle_bay(self):
        self.assertEqual(_xys(_anchors(dict(part="flag", on="main"))),
                         [("flag", 0, 1, 9.0)])
        self.assertEqual(_xys(_anchors(dict(part="chimney", on="wing"))),
                         [("chimney", 1, 1, 27.0)])

    # 4. count：定值——2 个取首尾、超过开间数就全取；闭区间按变体号取 1 或 2，两个值都出现过
    def test_count(self):
        self.assertEqual(_xys(_anchors(dict(part="dormer", on="main", count=2))),
                         [("dormer", 0, 0, 3.0), ("dormer", 0, 2, 15.0)])
        self.assertEqual([a["bay"] for a in _anchors(dict(part="dormer", on="main", count=9))],
                         [0, 1, 2])
        # count 也能给「写了 at」的部件限量：两个窗开间取 1 个 → 取候选里的正中（偏右）
        self.assertEqual(_xys(_anchors(dict(part="awning", on="main", at="win", count=1))),
                         [("awning", 0, 2, 15.0)])
        sizes = {len(_anchors(dict(part="dormer", on="main", count=(1, 2)), variant=v))
                 for v in range(20)}
        self.assertEqual(sizes, {1, 2})

    # 5. 界线部件（壁柱）：挂在开间界线上——主导块 3 开间 4 条界线，x = 0/6/12/18，
    #    bay = 界线序号、opening = None；count=2 取两端
    def test_edge_part(self):
        anchors = _anchors(dict(part="pilasters", on="main"))
        self.assertEqual(_xys(anchors), [("pilasters", 0, 0, 0), ("pilasters", 0, 1, 6),
                                         ("pilasters", 0, 2, 12), ("pilasters", 0, 3, 18)])
        self.assertEqual([a["opening"] for a in anchors], [None] * 4)
        self.assertEqual(_xys(_anchors(dict(part="pilasters", on="main", count=2))),
                         [("pilasters", 0, 0, 0), ("pilasters", 0, 3, 18)])

    # 6. chance=0 恒不挂、chance=1 恒挂；chance=0.5 两种都有
    def test_chance(self):
        for v in range(20):
            self.assertEqual(_anchors(dict(part="flag", on="main", chance=0.0), variant=v), [])
            self.assertEqual(len(_anchors(dict(part="flag", on="main", chance=1.0), variant=v)), 1)
        seen = {len(_anchors(dict(part="flag", on="main", chance=0.5), variant=v))
                for v in range(30)}
        self.assertEqual(seen, {0, 1})

    # 7. 可选块这个变体没出现：挂在它上面的部件不出现；出现了就挂上
    def test_optional_host_absent(self):
        for chance, expect in ((0.0, []), (1.0, [("chimney", 1, 1, 27.0)])):
            spec = dict(WING_SPEC, chance=chance)
            recipe = dict(name="t", blocks=[MAIN_SPEC, spec],
                          parts=[dict(part="chimney", on="wing")])
            for v in range(6):
                placement = compose.place(compose.instantiate(recipe, v, "t"))
                self.assertEqual(_xys(compose.anchor_parts(recipe, placement, v, "t")), expect)

    # 8. 这个变体没开出那种开口（ground 里的候选元组取到了另一头）：不挂，不报
    def test_at_missing_in_variant(self):
        recipe = dict(name="t",
                      blocks=[dict(MAIN_SPEC, ground=["door", "win", ("win", "stall")])],
                      parts=[dict(part="awning", on="main", at="stall")])
        sizes = set()
        for v in range(20):
            placement = compose.place(compose.instantiate(recipe, v, "t"))
            sizes.add(len(compose.anchor_parts(recipe, placement, v, "t")))
        self.assertEqual(sizes, {0, 1})

    # 9. 同 role 多块：每块各挂一份，按摆放表顺序（左翼 index 2 在前、右翼 index 1 在后；
    #    左翼落到主导块左侧，整栋平移后主导块 x0=12）
    def test_every_block_of_role(self):
        left = dict(WING_SPEC, side="left", ground=["win", "win"])
        recipe = dict(name="t", blocks=[MAIN_SPEC, WING_SPEC, left],
                      parts=[dict(part="dormer", on="wing")])
        placement = compose.place(compose.instantiate(recipe, 0, "t"))
        self.assertEqual([(p["x0"], p["w"]) for p in placement], [(0, 12), (12, 18), (30, 12)])
        self.assertEqual(_xys(compose.anchor_parts(recipe, placement, 0, "t")),
                         [("dormer", 2, 1, 9.0), ("dormer", 1, 1, 39.0)])

    # 9b. style 透传 / rel 过滤：同 role 不同关系的块各挂各的（西塔 abut / 交叉塔 crown）；
    #     没写 style 的挂点不带这个键
    def test_style_passthrough_and_rel_filter(self):
        west = dict(material="stone", role="tower", rel="abut", side="left", bays=1, bay_cells=8,
                    storeys=4, roof="eave", ground=["gate"])
        crossing = dict(material="stone", role="tower", rel="crown", bays=1, bay_cells=8,
                        storeys=2, roof="eave", ground=["win"])
        recipe = dict(name="t", blocks=[MAIN_SPEC, west, crossing], parts=[
            dict(part="dome", on="tower", style="spire"),
            dict(part="lantern", on="tower", rel="crown", style="pointed"),
            dict(part="arch", on="tower", at="gate", style="point"),
            dict(part="clock", on="tower"),
        ])
        placement = compose.place(compose.instantiate(recipe, 0, "t"))
        rels = dict((p["block"]["index"], p["rel"]) for p in placement)
        anchors = compose.anchor_parts(recipe, placement, 0, "t")
        got = [(a["part"], rels[a["block"]], a.get("style")) for a in anchors]
        self.assertEqual(sorted(got[:2]), [("dome", "abut", "spire"), ("dome", "crown", "spire")])
        self.assertEqual(got[2:], [("lantern", "crown", "pointed"), ("arch", "abut", "point"),
                                   ("clock", "abut", None), ("clock", "crown", None)])
        self.assertEqual([("style" in a) for a in anchors[4:]], [False, False])   # 没写 style 不带键
        self.assertEqual([("rel" in a) for a in anchors], [False] * 6)   # rel 是过滤条件，不进挂点
        with self.assertRaises(compose.CompositionError) as cm:
            compose.anchor_parts(
                dict(name="t", blocks=[MAIN_SPEC, west, crossing],
                     parts=[dict(part="dome", on="tower", rel="front")]), placement, 0, "t")
        self.assertIn("违反规制", str(cm.exception))
        self.assertIn("rel=", str(cm.exception))

    # 10. 配方写错就报「违反规制」：部件名不在词表 / on 不是配方里的 role / at 不可能开出
    def test_recipe_errors(self):
        cases = [
            (dict(part="chimny", on="main"), "chimny"),
            (dict(part="flag", on="tower"), "tower"),
            (dict(part="awning", on="main", at="stall"), "stall"),
            (dict(part="pilasters", on="main", at="door"), "at="),
        ]
        for part, needle in cases:
            with self.assertRaises(compose.CompositionError) as cm:
                _anchors(part)
            self.assertIn("违反规制", str(cm.exception), part)
            self.assertIn(needle, str(cm.exception), part)

    # 顶层 compose 带出挂点表：输出序跟配方 parts 的书写序（主导块 3 开间 24 宽 x0=0、
    # 右翼 12 宽 x0=24、后厢 6 宽居中 x0=9）；确定性覆盖 parts
    def test_compose_parts(self):
        recipe = dict(RECIPE, parts=[
            dict(part="porch", on="main", at="door"),
            dict(part="flag", on="wing"),
            dict(part="pilasters", on="annex"),
        ])
        out = compose.compose(recipe, 0)
        self.assertEqual(_xys(out["parts"]), [
            ("porch", 0, 1, 12.0),
            ("flag", 1, 1, 33.0),
            ("pilasters", 2, 0, 9.0), ("pilasters", 2, 1, 15.0)])
        self.assertEqual(out["parts"], compose.compose(recipe, 0)["parts"])

    # 12. 真实配方表全量：每个合法变体的每个挂点都落在宿主块的范围里、开间对得上、
    #     写了 at 的开口种类对得上；并打印每个配方头一个合法变体的挂点（人眼核对用）
    def test_real_recipes_anchors(self):
        print()
        print("配方       变体 面宽  部件挂点（部件@块.开间(x格)）")
        checked = 0
        for key, recipe in recipes.RECIPES.items():
            first = True
            for v in range(20):
                try:
                    out = compose.compose(recipe, v)
                except compose.CompositionError:
                    continue
                hosts = {p["block"]["index"]: p for p in out["blocks"]}
                for a in out["parts"]:
                    host = hosts[a["block"]]
                    block = host["block"]
                    spec = next(s for s in recipe["parts"] if s["part"] == a["part"]
                                and s["on"] == block.get("role", "main"))
                    top = block["bays"] + 1 if a["part"] in compose.EDGE_PARTS else block["bays"]
                    self.assertTrue(0 <= a["bay"] < top, (key, v, a))
                    self.assertTrue(host["x0"] <= a["x"] <= host["x0"] + host["w"], (key, v, a))
                    if "at" in spec:
                        self.assertEqual(a["opening"], spec["at"], (key, v, a))
                    checked += 1
                if first:
                    first = False
                    print("%-10s v%-2d %3d格  %s" % (
                        key, v, out["frontage"],
                        ", ".join("%s@%d.%d(%.1f)" % (a["part"], a["block"], a["bay"], a["x"])
                                  for a in out["parts"]) or "-"))
        self.assertGreater(checked, 250, "真实配方表（107 个合法变体）应放出两百多个挂点")


    # 13. 真实配方全量：组合器放行的每个变体、每个块，首层摆法都要合 `ground_rules` 的规。
    #     组合器原先不查摆法、块生成器只认「整面敞口 + 居中大门」——116 个合法变体里有 30 个
    #     （店面 10 / 谷仓 12 / 仓库 8）过得了组合器、建不出来。这条用例卡的是那个缺口：
    #     放行 = 建得出来。
    def test_real_recipes_ground_rules(self):
        composed, bad = 0, []
        for key, recipe in recipes.RECIPES.items():
            for v in range(20):
                try:
                    out = compose.compose(recipe, v)
                except compose.CompositionError:
                    continue
                composed += 1
                for p in out["blocks"]:
                    blk = p["block"]
                    why = ground_rules.violation(
                        blk["ground"], blk["bays"], blk["bay_cells"] * ground_rules.CELL_PX)
                    if why:
                        bad.append("%s v%d 块%d bays=%d ground=%s：%s"
                                   % (key, v, blk["index"], blk["bays"],
                                      "/".join(blk["ground"]), why))
        print("\n真实配方：组合器放行 %d 个变体，首层摆法不合规 %d 处" % (composed, len(bad)))
        for line in bad:
            print("  " + line)
        self.assertGreater(composed, 100, "真实配方表应放出上百个合法变体（配方表被改空？）")
        self.assertEqual(bad, [], "组合器放行了建不出来的变体")

    # 14. 变异验证：把店面的首层摆法改成两座大门，组合器必须在规制条拦下（同一份规则，
    #     块生成器侧也拦）——不放行到 Blender 才炸
    def test_real_recipe_two_gates_rejected(self):
        shop = recipes.RECIPES["shop"]
        spec = dict(shop["blocks"][0], ground=["gate", "win", "gate", "win"])
        recipe = dict(shop, blocks=[spec])
        for v in range(20):
            with self.assertRaises(compose.CompositionError) as cm:
                compose.compose(recipe, v)
            self.assertIn("首层摆法", str(cm.exception), v)
            self.assertIn("至多一座", str(cm.exception), v)


# ---------------------------------------------------------------------------
# PB-11m：乱石琢石族 rubble 的四个配方。组合器的合法性读材质行（层数范围 / 权重 / 首层摆法），
# 新族进了 shell_materials 就自动过——这组用例卡的是「放行 = 建得出来」的前提：每个合法变体里
# 主导块确实是 rubble、层数落进材质行的范围、首层摆法合规，且同一变体两次 compose 相等。
# ---------------------------------------------------------------------------
RUBBLE_RECIPES = ("rubble_house", "rubble_smithy", "rubble_warehouse", "rubble_town_hall")


def _compose_ok(recipe, variant):
    try:
        compose.compose(recipe, variant)
    except compose.CompositionError:
        return False
    return True


class RubbleRecipeTests(unittest.TestCase):
    def test_every_rubble_recipe_has_legal_variants(self):
        """四个配方都放得出合法变体；每个合法变体的主导块材质是 rubble、层数在材质行的范围内。"""
        row = compose.SHELL_MATERIALS["rubble"]
        for key in RUBBLE_RECIPES:
            recipe = recipes.RECIPES[key]
            legal = [v for v in range(20) if _compose_ok(recipe, v)]
            self.assertGreaterEqual(len(legal), 6, key)
            for v in legal:
                out = compose.compose(recipe, v)
                main = next(p["block"] for p in out["blocks"] if p["block"].get("role") == "main")
                self.assertEqual(main["material"], "rubble", (key, v))
                self.assertTrue(row["min_floors"] <= main["storeys"] <= row["max_floors"], (key, v))
                for p in out["blocks"]:
                    why = ground_rules.violation(
                        p["block"]["ground"], p["block"]["bays"],
                        p["block"]["bay_cells"] * ground_rules.CELL_PX)
                    self.assertEqual(why, "", (key, v, p["block"]["index"]))

    def test_rubble_house_spans_one_to_three_storeys(self):
        """乱石民居的合法变体里 1 / 2 / 3 层都出得来（乱石砌不受层数下限约束，19 §5.7）。"""
        recipe = recipes.RECIPES["rubble_house"]
        seen = {compose.instantiate(recipe, v)[0]["storeys"] for v in range(20)
                if _compose_ok(recipe, v)}
        self.assertTrue({1, 2, 3} <= seen, seen)

    def test_rubble_compose_deterministic(self):
        for key in RUBBLE_RECIPES:
            recipe = recipes.RECIPES[key]
            v = next(v for v in range(20) if _compose_ok(recipe, v))
            self.assertEqual(compose.compose(recipe, v), compose.compose(recipe, v), key)

    def test_rubble_weight_rules_in_mixed_blocks(self):
        """混材：乱石与石砖 / 砖同重——石上压乱石、乱石上压砖都合法，乱石在下压木（底商上覆木骨层）
        也合法；木上压乱石犯上轻下重；乱石 5 层超出材质行的层数范围。"""
        import layer_materials
        self.assertEqual(layer_materials.violation(["rubble", "wood", "wood"], 3), "")
        self.assertIn("上轻下重", layer_materials.violation(["wood", "rubble"], 2))
        self.assertEqual(layer_materials.violation(["stone", "rubble"], 2), "")
        self.assertEqual(layer_materials.violation(["rubble", "brick"], 2), "")
        self.assertIn("层数范围", layer_materials.violation(["rubble"] * 5, 5))


# ---------------------------------------------------------------------------
# PB-12c：公建屋顶的铜绿变体（块 spec 的可选字段 roof_mat，按变体号轮转）。
# 轮转表 `recipes.PATINA_ROOF` = Rotate(None, "patina")：偶数变体不写字段（走材质行的现行
# 屋顶——石 = 石板瓦、砖 = 陶瓦），奇数变体换铜绿。轮转按变体号走、不掷随机：20 个变体里
# 两半结构上必然都有，不靠随机抽样凑覆盖。柱廊门厅（academy 的 porch）走 porch.py、屋面
# 不读块的 roof_row，不参与轮转。
# ---------------------------------------------------------------------------

#: 登记屋顶变体的公建配方（recipes.py「公建」段：R4 四类 + 大教堂）
PUBLIC_ROOF_RECIPES = ("town_hall", "academy", "barracks", "chapel", "cathedral")

#: 登记了屋面**料**变体的全部配方：铜绿公建 + 鱼鳞瓦/石片顶的乱石民居 + 筒瓦/陶瓦/石板瓦的
#: 阶梯山墙砖配方。其余配方任何变体都不许带 roof_mat（见 test_other_recipes_untouched）。
ROOF_VARIANT_RECIPES = PUBLIC_ROOF_RECIPES + ("rubble_house", "brick_house_stepped",
                                              "brick_guildhall_stepped")

#: 屋面不读块 roof_row 的角色：porch 走 porch.py、canopy 走 canopy.py，各自取屋面
_NON_BLOCK_ROLES = ("porch", "canopy")


class PatinaRoofVariantTests(unittest.TestCase):
    """roof_mat 轮转：铜绿变体存在、每个公建配方都覆盖、轮转的另一半不带字段。"""

    # 1. 轮转表本身：两个相位（None = 现行 / patina = 铜绿）；公建的每个走块生成器的块都登记
    def test_rotation_table(self):
        self.assertEqual(tuple(recipes.PATINA_ROOF), (None, "patina"))
        for key in PUBLIC_ROOF_RECIPES:
            for spec in recipes.RECIPES[key]["blocks"]:
                if spec.get("role") in _NON_BLOCK_ROLES:
                    self.assertNotIn("roof_mat", spec, key)
                else:
                    self.assertEqual(spec.get("roof_mat"), recipes.PATINA_ROOF, key)

    # 2. 铜绿变体存在、每个公建配方都覆盖到：奇数变体铜绿、偶数变体现行；同一变体里各块
    #    一致（整栋楼一起换，不能主楼铜绿、翼楼石板）
    def test_patina_covers_every_public_recipe(self):
        for key in PUBLIC_ROOF_RECIPES:
            patina, plain = [], []
            for v in range(20):
                try:
                    out = compose.compose(recipes.RECIPES[key], v)
                except compose.CompositionError:
                    continue
                mats = {p["block"].get("roof_mat") for p in out["blocks"]
                        if p["block"].get("role") not in _NON_BLOCK_ROLES}
                self.assertEqual(len(mats), 1,
                                 "%s v%d 各块的 roof_mat 不一致：%r" % (key, v, mats))
                (patina if "patina" in mats else plain).append(v)
            self.assertTrue(patina, "%s 的 0-19 合法变体里没有铜绿顶变体" % key)
            self.assertTrue(plain, "%s 的合法变体里没有现行屋顶变体（轮转只覆盖一边）" % key)
            self.assertTrue(all(v % 2 == 1 for v in patina),
                            "%s 的铜绿变体应落在奇数号：%r" % (key, patina))
            self.assertTrue(all(v % 2 == 0 for v in plain),
                            "%s 的现行变体应落在偶数号：%r" % (key, plain))

    # 3. 不写 roof_mat 时结果与现状相同：轮转到现行屋顶（偶数变体）的整套组合结果与把配方里
    #    roof_mat 摘掉后逐字段相同——不带这个键、不额外消耗随机流（每字段独立种子），既有配方
    #    与块的取数一字未动
    def test_plain_phase_matches_recipe_without_roof_mat(self):
        for key in PUBLIC_ROOF_RECIPES:
            stripped = dict(recipes.RECIPES[key])
            stripped["blocks"] = [dict(b) for b in recipes.RECIPES[key]["blocks"]]
            for spec in stripped["blocks"]:
                spec.pop("roof_mat", None)
            for v in range(0, 20, 2):
                try:
                    got = compose.compose(recipes.RECIPES[key], v)
                    ref = compose.compose(stripped, v)
                except compose.CompositionError:
                    continue
                self.assertEqual(got, ref, "%s v%d 的现行屋顶相与应用前不一致" % (key, v))
                for p in got["blocks"]:
                    self.assertNotIn("roof_mat", p["block"],
                                     "%s v%d 轮转到现行时不该带 roof_mat" % (key, v))

    # 4. 没登记屋顶变体的配方（其余功能配方）任何变体都不多出这个键
    def test_other_recipes_untouched(self):
        for key, recipe in recipes.RECIPES.items():
            if key in ROOF_VARIANT_RECIPES:
                continue
            for v in range(20):
                for b in compose.instantiate(recipe, v, key):
                    self.assertNotIn("roof_mat", b, "%s v%d" % (key, v))

    # 5. layer_materials.roof_row：不写时原样返回同一行（材质表行不被复制 / 不污染）；写了
    #    才浅拷贝换料，行里其余取数（起坡等）跟着顶层材质
    def test_roof_row_passthrough(self):
        stone = shell_materials.SHELL_MATERIALS["stone"]
        self.assertIs(layer_materials.roof_row(stone), stone)
        patina = layer_materials.roof_row(stone, "patina")
        self.assertEqual(patina["roof"], "patina")
        self.assertEqual(stone["roof"], "slate", "换料不能写回材质表行")
        self.assertIsNot(patina, stone)
        layers = layer_materials.plan(["stone", "wood"], 2, stone, "stone", "patina")
        self.assertEqual(layers["roof_row"]["roof"], "patina")
        # 结构取数仍跟顶层（木）行：铜绿是屋面料，不是材质族
        self.assertEqual(layers["roof_row"]["rise"],
                         shell_materials.SHELL_MATERIALS["wood"]["rise"])
        plain = layer_materials.plan(["stone", "wood"], 2, stone, "stone")
        self.assertIs(plain["roof_row"], shell_materials.SHELL_MATERIALS["wood"])


if __name__ == "__main__":
    unittest.main()
