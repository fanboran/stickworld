# -*- coding: utf-8 -*-
"""配方表（recipes.RECIPES 十个功能配方）的单测（纯 Python，标准库 unittest，不依赖 Blender / Godot）。

覆盖任务书 PB-4 / PB-4b 验收：
1. 逐配方跑变体 0..19：合法变体数与面宽范围逐一等于任务书表格，并把该表打印一遍（附米换算）；
2. size 在体量级表里、opening 是四种开口之一；
3. parts 每项都有 part / on 两键，on 是本配方某个块的 role（主导块是 main）；
4. 同配方同变体号两次 compose 结果相等（抽 3 个配方各 1 个合法变体）；
5. 等级规制（19 §六）：十个配方都点名 level、主块开间数落进等级区间、R2 起主块奇数开间、
   奇数开间的正门居中；`ground` 按开间数分摆法时覆盖该块的全部开间数取值。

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
    "house": (6, 21, 30),
    "shop": (7, 21, 30),
    "tavern": (10, 35, 49),
    "bakery": (13, 36, 47),
    "smithy": (9, 31, 47),
    "warehouse": (13, 35, 40),
    "barn": (14, 32, 52),
    "inn": (17, 32, 52),
    "guildhall": (13, 35, 49),
    # 阶梯山墙（PB-12b / PB-12g）：红砖 + 白隅石 + 阶梯山墙；族内多样性把变体号跨度扩到
    # house 40 / guildhall 32，合法变体数与面宽范围按实测登记（跨度见 recipes 的 `variants`）
    "brick_house_stepped": (18, 21, 30),
    "brick_guildhall_stepped": (21, 35, 49),
    # 公建（19 §十四 原型谱）：R4 四类 20 / 20 / 20 / 20，大教堂 20
    "town_hall": (20, 88, 97),
    "academy": (20, 75, 81),
    "barracks": (20, 73, 81),
    "chapel": (20, 64, 64),
    "cathedral": (20, 144, 144),
    # 乱石琢石（PB-11m）：做法照 house / smithy / warehouse / town_hall，主导块换 rubble 材质；
    # 配方名不同 → 各字段的随机源不同，合法变体数与面宽范围按实测登记
    "rubble_house": (10, 21, 30),
    "rubble_smithy": (8, 35, 48),
    "rubble_warehouse": (16, 35, 40),
    "rubble_town_hall": (20, 85, 97),
    # 乱石商业（PB-11o）：主导块换 rubble 的店面 / 酒馆 / 面包房 / 客栈，面宽区间同各自的原型
    "rubble_shop": (10, 21, 30),
    "rubble_tavern": (9, 31, 47),
    "rubble_bakery": (10, 31, 47),
    "rubble_inn": (18, 32, 52),
    # 玻璃花房（PB-12f）：五开间 × 7/8 格、单层或两层，S3；全 20 个变体合法
    "greenhouse": (20, 35, 40),
}

#: 面宽换算：每格折算的米数（格 × 0.42）
CELL_METERS = 0.42

#: 开口风格的四种合法取值（验收第 2 条）
OPENING_KINDS = ("door_win", "door_forge", "open_stall", "gate")

#: 等级 → 主块开间数区间（19 §六 等级表；独立抄一份，配方表写错就报）
LEVEL_BAYS_DESIGN = {"R0": (1, 2), "R1": (2, 3), "R2": (3, 5),
                     "R3": (5, 7), "R4": (7, 14), "R5": (14, 99)}

#: 入口开口种类（正门）：奇数开间时只许一处、落在正中（19 §六「偶数与奇数」）
ENTRANCE_KINDS = ("door", "gate")


def _span(recipe):
    """配方的变体号跨度：配方根写了 `variants` 就用它（族内轴多的配方扩到 32 / 40），缺省 20。"""
    return int(recipe.get("variants", 20))


def _is_legal(recipe, variant):
    """该变体号能否通过顶层 compose（抛 CompositionError 算不合法）。"""
    try:
        compose.compose(recipe, variant)
    except compose.CompositionError:
        return False
    return True


def _measure(key):
    """跑一个配方变体 0..跨度-1：返回 (合法变体数, 合法变体的面宽最小格, 最大格)。"""
    recipe = recipes.RECIPES[key]
    count = 0
    widths = []
    for v in range(_span(recipe)):
        if _is_legal(recipe, v):
            count += 1
            widths.append(compose.compose(recipe, v)["frontage"])
    if count == 0:
        return 0, None, None
    return count, min(widths), max(widths)


def _layouts(block):
    """块的 ground 展开成 [(开间数, 摆法)]：按开间数分摆法（dict）逐份列，列表是共用一份。"""
    ground = block["ground"]
    if isinstance(ground, dict):
        return sorted(ground.items())
    return [(bays, ground) for bays in compose.candidates(block["bays"])]


class TestVariantTable(unittest.TestCase):
    """验收第 1 条：变体 0..19 实跑，合法数与面宽逐一等于任务书表格。"""

    def test_variant_table(self):
        # 键集合双向对齐：多配方、少配方都算错
        self.assertEqual(set(recipes.RECIPES), set(EXPECTED_TABLE))
        rows = []
        for key in recipes.RECIPES:
            count, lo, hi = _measure(key)
            rows.append((key, count, lo, hi))
            self.assertGreaterEqual(count, 6, "%s 合法变体应不少于 6 个" % key)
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


class TestLevels(unittest.TestCase):
    """验收第 5 条：等级表与十个配方的等级／开间数／正门位置（19 §六）。"""

    # 等级表本身：六档齐全、区间与 19 §六 等级表一致、次序自低到高
    def test_level_tables(self):
        self.assertEqual(recipes.LEVEL_BAYS, LEVEL_BAYS_DESIGN)
        self.assertEqual(tuple(recipes.LEVEL_ORDER), tuple(LEVEL_BAYS_DESIGN))
        self.assertEqual(recipes.LEVEL_ODD_MIN, "R2", "双开间只许到 R1，R2 起主块奇数")

    # 十个配方都必须点名 level，且 level 在等级表里
    def test_every_recipe_has_level(self):
        for key, recipe in recipes.RECIPES.items():
            self.assertIn("level", recipe, "%s 没写 level" % key)
            self.assertIn(recipe["level"], recipes.LEVEL_BAYS, key)

    # 主块每个摆法的开间数都落进配方的等级区间；R2 起主块全是奇数开间
    def test_main_bays_within_level(self):
        odd_from = tuple(recipes.LEVEL_ORDER)[
            tuple(recipes.LEVEL_ORDER).index(recipes.LEVEL_ODD_MIN):]
        for key, recipe in recipes.RECIPES.items():
            main = next(b for b in recipe["blocks"] if b.get("role", "main") == "main")
            lo, hi = recipes.LEVEL_BAYS[recipe["level"]]
            bays_seen = [bays for bays, _ in _layouts(main)]
            self.assertTrue(bays_seen, "%s 的主块没有摆法" % key)
            for bays in bays_seen:
                self.assertTrue(lo <= bays <= hi,
                                "%s 主块 %d 开间不在 %s 的 [%d, %d] 里"
                                % (key, bays, recipe["level"], lo, hi))
                if recipe["level"] in odd_from:
                    self.assertEqual(bays % 2, 1,
                                     "%s 是 %s，主块 %d 开间应为奇数"
                                     % (key, recipe["level"], bays))

    # 主块每个奇数开间的摆法：正门只有一处、落在正中开间 bays // 2；
    # 双开间摆法（只许 R0~R1）没有正中开间，门落哪一间不限。
    # 写了 `entrance` 的配方（入口偏置变体）豁免「正中」，由各自变体的实例化结果判：
    # 门恰一处、落在 target 开间（见 TestSteppedDiversity）。
    def test_odd_layouts_entrance_centered(self):
        for key, recipe in recipes.RECIPES.items():
            main = next(b for b in recipe["blocks"] if b.get("role", "main") == "main")
            if "entrance" in main:
                continue
            for bays, layout in _layouts(main):
                if bays % 2 == 0:
                    continue
                entrances = [i for i, opening in enumerate(layout)
                             if opening in ENTRANCE_KINDS]
                self.assertEqual(entrances, [bays // 2],
                                 "%s 主块 %d 开间的入口开间 %r 不在正中 %d"
                                 % (key, bays, entrances, bays // 2))

    # 写了 entrance 的块：R2 起奇数开间的主块允许门偏置——等级规制仍查「恰一处入口」，
    # 不再要求正中；没写 entrance 的同一配方照样报「正门须居中」
    def test_entrance_field_relaxes_center_only(self):
        base = dict(name="probe", level="R2", size="S2", opening="door_win", blocks=[
            dict(material="brick", bays=3, bay_cells=7, storeys=2, roof="eave",
                 entrance="left", ground=["win", "door", "win"])])
        comp = compose.compose(base, 0)
        self.assertEqual(comp["blocks"][0]["block"]["ground"], ["door", "win", "win"])
        # 同一条偏置摆法不带 entrance 字段：仍按「正门须居中」报
        raw = dict(base, blocks=[dict(base["blocks"][0], ground=["door", "win", "win"])])
        raw["blocks"][0].pop("entrance")
        with self.assertRaises(compose.CompositionError) as cm:
            compose.compose(raw, 0)
        self.assertIn("正中开间", str(cm.exception))

    # ground 按开间数分摆法（dict）时，键必须与这个块的开间数取值域一致：
    # 漏一档 → instantiate 取到那一档就抛「没有摆法」；多一档 → 那档根本取不到
    def test_ground_covers_every_bays(self):
        for key, recipe in recipes.RECIPES.items():
            for block in recipe["blocks"]:
                if not isinstance(block["ground"], dict):
                    continue
                self.assertEqual(sorted(block["ground"]),
                                 sorted(compose.candidates(block["bays"])),
                                 "%s 的块 %r（bays=%r）的 ground 键 %r 与开间数取值域不符"
                                 % (key, block.get("role", "main"), block["bays"],
                                    sorted(block["ground"])))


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


class TestRoofGrammar(unittest.TestCase):
    """阶梯山墙与屋面排布变体（PB-12b / PB-12e 方向）在配方表里的接线。"""

    def test_roof_vocabulary(self):
        self.assertIn("stepped", recipes.ROOF_NAMES, "屋顶词表要收阶梯山墙")

    def test_stepped_recipes_use_stepped_roof(self):
        for key in ("brick_house_stepped", "brick_guildhall_stepped"):
            main = next(b for b in recipes.RECIPES[key]["blocks"]
                        if b.get("role", "main") == "main")
            self.assertEqual(main["roof"], "stepped", key)

    def test_roof_surface_variants_reach_recipes(self):
        """屋面排布变体（筒瓦 / 陶瓦 / 石板瓦）要真的落到配方变体上，不只是材质库里多几个 key。"""
        def surface_over_variants(key):
            seen = set()
            for v in range(_span(recipes.RECIPES[key])):
                try:
                    comp = compose.compose(recipes.RECIPES[key], v)
                except compose.CompositionError:
                    continue
                main = next(r["block"] for r in comp["blocks"]
                            if r["block"].get("role") == "main")
                seen.add(main.get("roof_mat"))
            return seen

        brick = (surface_over_variants("brick_house_stepped")
                 | surface_over_variants("brick_guildhall_stepped"))
        self.assertTrue({"pantile", "clay_tile", "slate"} <= brick,
                        "砖族阶梯配方的屋面轮转要覆盖筒瓦 / 陶瓦 / 石板瓦三种，实际 %r" % brick)
        self.assertIn("stone_slab", surface_over_variants("rubble_house"),
                      "乱石民居要有石片顶变体")


class TestSteppedDiversity(unittest.TestCase):
    """PB-12g：阶梯山墙族内多样性——同一配方的变体不靠宽度 / 层数区分。

    判据是块 spec 的族内轴（阶数 / 顶阶收分 / 抬升 / 阶高渐变 / 白隅石节奏 / 压顶厚 /
    窗组 / 入口 / 屋面料）的组合签名：同一配方 ≥12 个合法变体、签名两两不同，且每条轴
    在合法变体里都铺得开。几何是否真读得出来由烘卡人眼判（回执里有总览图）。"""

    RECIPES = ("brick_house_stepped", "brick_guildhall_stepped")
    AXES = ("step_count", "step_top", "step_lift", "step_taper",
            "quoin_rhythm", "cap_t", "win_group", "entrance", "roof_mat")

    def _mains(self, key):
        """该配方的合法变体 → [(变体号, 主导块 dict)]。"""
        recipe = recipes.RECIPES[key]
        out = []
        for v in range(_span(recipe)):
            try:
                comp = compose.compose(recipe, v)
            except compose.CompositionError:
                continue
            out.append((v, next(p["block"] for p in comp["blocks"]
                                if p["block"].get("role") == "main")))
        return out

    def test_variant_span_extended(self):
        for key in self.RECIPES:
            self.assertGreaterEqual(_span(recipes.RECIPES[key]), 32,
                                    "%s 的变体号跨度要够铺 12 张以上可辨变体" % key)

    def test_at_least_twelve_legal_variants(self):
        for key in self.RECIPES:
            self.assertGreaterEqual(len(self._mains(key)), 12, key)

    def test_signatures_distinct_without_width_floors(self):
        for key in self.RECIPES:
            sigs = {tuple(m.get(axis) for axis in self.AXES) for _, m in self._mains(key)}
            self.assertGreaterEqual(
                len(sigs), 12,
                "%s 的合法变体应有 ≥12 种不同签名（阶数 / 窗组 / 入口等），实际 %d"
                % (key, len(sigs)))

    def test_each_axis_spread(self):
        for key in self.RECIPES:
            mains = [m for _, m in self._mains(key)]
            self.assertEqual({m.get("step_count") for m in mains}, {3, 4, 5, 6}, key)
            self.assertEqual({m.get("win_group") for m in mains}, {1, 2, 3}, key)
            self.assertEqual({m.get("entrance") for m in mains},
                             {"center", "left", "right"}, key)
            self.assertEqual({m.get("quoin_rhythm") for m in mains},
                             {"every", "alternate", "corner"}, key)
            self.assertEqual({m.get("roof_mat") for m in mains},
                             {"pantile", "clay_tile", "slate"}, key)
            for axis in ("step_top", "step_lift", "step_taper", "cap_t"):
                self.assertGreaterEqual(len({m.get(axis) for m in mains}), 3,
                                        "%s 的 %s 应覆盖 ≥3 档" % (key, axis))

    def test_entrance_actually_moves_door(self):
        """入口变体不只记在字段上：首层门的位置就是 `compose._entrance_bay` 给的目标开间。"""
        for key in self.RECIPES:
            for v, m in self._mains(key):
                entrances = [i for i, opening in enumerate(m["ground"])
                             if opening in ("door", "gate")]
                self.assertEqual(
                    entrances, [compose._entrance_bay(m["entrance"], m["bays"])],
                    "%s v%d 的入口 %r 与 entrance=%r 不符"
                    % (key, v, entrances, m.get("entrance")))


if __name__ == "__main__":
    unittest.main()
