# -*- coding: utf-8 -*-
"""乱石琢石族 `rubble` 接进管线的纯 Python 核对（不进 Blender，读源码文本 + 跑 layer_materials）。

覆盖 PB-11m「做什么」第 2、3 条里不进 Blender 就能验的部分：
1. 混材块的取数视图（layer_materials.plan）：乱石在下时腰线是蓝灰扁石、带 66 / 17 的高与外扩，
   不出隅石；既有石砖在下的混材块腰线视图一字未变（仍只有 belt 一键）——四族不许变的回归锁；
2. 上轻下重：乱石与石砖同重，木上压乱石违规、乱石上压木合规，五层乱石超范围；
3. 材质名对得上：rubble 行里点名的每个材质名都在装配名表（buildings.MATERIAL_ALIAS）里，
   每个装配名解析到的注册 key 都在材质库的 `_BUILDERS` 里——拼错一个字母这里就报红
   （Blender 里拼错只会在烘卡时才炸）；
4. 贴图尺度对得上：主墙一张贴图的米数（materials.MASONRY_TEX）= 窗框窗拱石别名里写的那张贴图的米数
   ——别名靠 scale = 贴图米数 / 目标米数 调谐，两处的「贴图米数」各写了一遍。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import os
import re
import sys
import unittest

# 把工具目录加进 path，直接 import 同级模块（纯脚本目录，非包）
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import layer_materials
import shell_materials

PIPE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MATERIALS_PY = os.path.join(PIPE, "materials.py")
BUILDINGS_PY = os.path.join(PIPE, "buildings.py")

#: rubble 行里取值是「装配材质名」的键（屋顶 slate 也是装配名：slate → slate_roof）
RUBBLE_MATERIAL_KEYS = ("walls", "roof", "belt", "footing", "rake", "cornice", "win_frame",
                        "win_lintel", "win_trim", "win_sill", "win_lip", "door_sill",
                        "chimney_mat", "chimney_cap", "pilaster")


def _block_keys(text, open_line, pattern):
    """从 `open_line` 起到顶格 `}` 止的那一段里按 pattern 抠键（读源码文本，不 import Blender 脚本）。"""
    start = text.index(open_line)
    body = text[start:text.index("\n}", start)]
    return re.findall(pattern, body, flags=re.M)


def _tables():
    with open(MATERIALS_PY, "r", encoding="utf-8") as f:
        mat = f.read()
    with open(BUILDINGS_PY, "r", encoding="utf-8") as f:
        bld = f.read()
    builders = set(_block_keys(mat, "_BUILDERS = {", r"^    '([a-z_0-9]+)':"))
    alias = dict(_block_keys(bld, "MATERIAL_ALIAS = {", r'^\s+"([a-z_0-9]+)":\s*\("([a-z_0-9]+)"'))
    return mat, bld, builders, alias


class MixedMaterialPlanTests(unittest.TestCase):
    """混材块：乱石层的腰带把尺寸带给块生成器；既有族的视图不变。"""

    def _plan(self, mats):
        rows = {n: shell_materials.SHELL_MATERIALS[n] for n in set(mats)}
        return layer_materials.plan(mats, len(mats), rows[mats[0]], mats[0])

    def test_rubble_below_carry_band_size(self):
        """乱石在下、木在上：第 2 层地面的腰线取自乱石行——蓝灰扁石 + 66 / 17；乱石无隅石。"""
        p = self._plan(["rubble", "wood"])
        self.assertEqual(p["belt_row"](1),
                         {"belt": "bluestone", "belt_h": 66.0, "belt_out": 17.0, "belt_side_out": 0.0})
        self.assertIsNone(p["quoins"])
        self.assertIsNone(p["quoins_h"])
        self.assertEqual(p["materials"], ("rubble", "wood"))

    def test_two_rubble_storeys_then_wood(self):
        """两层乱石再压木：两道腰线都是蓝灰带尺寸；屋顶行是木（木行没写檐口压条 → 不出）。"""
        p = self._plan(["rubble", "rubble", "wood"])
        for i in (1, 2):
            self.assertEqual(p["belt_row"](i), {"belt": "bluestone", "belt_h": 66.0, "belt_out": 17.0,
                                                "belt_side_out": 0.0}, i)
        self.assertNotIn("cornice", p["roof_row"])
        self.assertEqual(p["storeys"], tuple(shell_materials.SHELL_MATERIALS["rubble"]["storeys"][:2])
                         + (shell_materials.SHELL_MATERIALS["wood"]["storeys"][0],))

    def test_stone_below_wood_view_unchanged(self):
        """回归锁：石砖在下的混材块，腰线视图仍只有 belt 一键（不带 belt_h / belt_out），隅石照旧。"""
        p = self._plan(["stone", "wood"])
        self.assertEqual(p["belt_row"](1), {"belt": "white_stone"})
        self.assertEqual(p["quoins"], "white_stone")
        self.assertEqual(p["quoins_h"], shell_materials.SHELL_MATERIALS["stone"]["storeys"][0])

    def test_same_material_block_takes_single_material_path(self):
        """全层同料归单料老路径：plan 返回 None（乱石也一样）。"""
        self.assertIsNone(self._plan(["rubble", "rubble"]))

    def test_quoins_run_stops_at_rubble(self):
        """乱石算重料（上轻下重的权重口径）但不出隅石：石砖在下、乱石在上时，
        隅石料取自石砖行，段高只数石砖那一层——不会顺着乱石层画到顶。"""
        self.assertIn("rubble", layer_materials.HEAVY_MATERIALS)
        stone_h = shell_materials.SHELL_MATERIALS["stone"]["storeys"][0]
        p = self._plan(["stone", "rubble"])
        self.assertEqual(p["quoins"], "white_stone")
        self.assertEqual(p["quoins_h"], stone_h)
        # 对照：石砖上压石砖，段高数满两层（既有行为不变）
        self.assertEqual(self._plan(["stone", "stone", "wood"])["quoins_h"],
                         shell_materials.SHELL_MATERIALS["stone"]["storeys"][0]
                         + shell_materials.SHELL_MATERIALS["stone"]["storeys"][1])


class WeightTests(unittest.TestCase):
    """上轻下重的合法性（layer_materials.violation）。"""

    def test_rubble_above_wood_is_illegal(self):
        """木上压乱石：上轻下重。"""
        self.assertIn("上轻下重", layer_materials.violation(["wood", "rubble"], 2, "wood"))

    def test_wood_above_rubble_is_legal(self):
        """乱石上压木（底商上覆木骨层）合规。"""
        self.assertEqual(layer_materials.violation(["rubble", "wood"], 2, "rubble"), "")

    def test_rubble_and_stone_interleave_is_legal(self):
        """乱石与石砖同重：石上压乱石、乱石上压石、乱石上压砖都合规。"""
        self.assertEqual(layer_materials.violation(["stone", "rubble"], 2, "stone"), "")
        self.assertEqual(layer_materials.violation(["rubble", "stone"], 2, "rubble"), "")
        self.assertEqual(layer_materials.violation(["rubble", "brick"], 2, "rubble"), "")

    def test_five_rubble_storeys_out_of_range(self):
        self.assertIn("层数范围", layer_materials.violation(["rubble"] * 5, 5, "rubble"))


class MaterialNameTests(unittest.TestCase):
    """rubble 行点名的材质名都能解析到材质库的注册 key；贴图尺度两处写得一致。"""

    def test_every_named_material_resolves(self):
        _mat, _bld, builders, alias = _tables()
        row = shell_materials.SHELL_MATERIALS["rubble"]
        for key in RUBBLE_MATERIAL_KEYS:
            name = row[key]
            self.assertIn(name, alias, "rubble.%s=%r 不在装配名表 buildings.MATERIAL_ALIAS 里" % (key, name))
            self.assertIn(alias[name], builders,
                          "装配名 %r 解析到的 key %r 不在 materials._BUILDERS 里" % (name, alias[name]))

    def test_alias_targets_exist(self):
        """整张装配名表都解析得到（新加的 limestone / bluestone / limestone_trim 也在内）。"""
        _mat, _bld, builders, alias = _tables()
        for name, key in alias.items():
            self.assertIn(key, builders, "装配名 %r → key %r 不在 _BUILDERS 里" % (name, key))
        for name in ("limestone", "bluestone"):
            self.assertIn(name, alias)
            self.assertEqual(alias[name], name)

    def test_texture_tile_metres_agree(self):
        """纵向一张贴图 2.45 米（主墙 5 层 / 腰线 9 层）；横向按块宽档铺满块宽（tile_m_u = 档宽）。"""
        with open(MATERIALS_PY, "r", encoding="utf-8") as f:
            mat = f.read()
        with open(BUILDINGS_PY, "r", encoding="utf-8") as f:
            bld = f.read()
        base = re.findall(
            r"'(limestone|bluestone)':\s*dict\(prefix='\1_w3',\s*tile_m=([0-9.]+),\s*tile_m_u=3\)",
            mat)
        self.assertEqual(sorted(k for k, _ in base), ["bluestone", "limestone"],
                         "基础档应指向 _w3 贴图（块内按宽度换 key）")
        self.assertEqual(len(set(v for _, v in base)), 1, "两张贴图的纵向米数应相同")
        m = re.search(r'"limestone_trim":\s*\("limestone",\s*dict\(scale=([0-9.]+) / ([0-9.]+)\)\)', bld)
        self.assertIsNotNone(m, "buildings.MATERIAL_ALIAS['limestone_trim'] 的写法变了")
        self.assertAlmostEqual(float(m.group(1)), 2.45, places=3)
        self.assertAlmostEqual(float(m.group(2)), 2.1, places=3, msg="窗框窗拱石的目标铺贴米数")


if __name__ == "__main__":
    unittest.main()
