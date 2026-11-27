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


RECIPE = {"name": "tavern", "size": "S3", "blocks": [
    dict(material="brick", bays=4, bay_cells=6, storeys=3, ground=["door", "win", "win", "win"]),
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
            blk(1, role="porch", rel="front", ground=["blank"]),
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
                blk(1, role="porch", rel="front", storeys=2, ground=["blank"]),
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

    # ── 顶层 compose ─────────────────────────────────────────────────────────

    # 酒馆配方：主导 4×6=24 临街、右翼 2×6=12 贴右、后厢 1 开间居中挂后排；
    # 总面宽 36 落在 S3 [31, 52]，parts 是部件挂点表占位（空表）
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


if __name__ == "__main__":
    unittest.main()
