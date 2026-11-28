# -*- coding: utf-8 -*-
"""摆放表 → 实做坐标（`placement.placement_of`）单测——纯 Python，不依赖 Blender / bpy。

跑法：python -m unittest discover -s tools/blender_buildings/tests -v

覆盖块组合装配器 §三 Blender 侧第 4 步的四条换算：
  front 块    x = 宿主 x0 + bay × 开间宽，背面贴宿主前脸（y 在宿主之前）；
  abut 块     前脸与宿主前脸齐平（临街面齐平规则）；
  crown 块    底面 = 宿主底面 + 宿主各层高之和（叠塔逐级累加）、x 按摆放表；
  attach 块   前脸贴宿主后脸（y 在宿主进深之后）。
另有一组用真实配方摆放表跑的整表不变量（town_hall / cathedral），确认照表施工不会自己挪位。
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import compose
import placement
import recipes
from shell_materials import SHELL_MATERIALS

CELL = placement.CELL


def _item(index, x0, w, rel, host, role="wing", bays=1, row=0, z_base=0):
    """摆放表一行（block 只带换算用得着的字段）。"""
    return {"block": {"index": index, "role": role, "bays": bays},
            "x0": x0, "w": w, "row": row, "z_base": z_base, "rel": rel, "host": host}


def _built(index, D, eave, dy=0.0, dz=0.0):
    """逐块实做事实的最小壳（placement_of 只读 spec.D / spec.eave_h / dy / dz）。"""
    return {"index": index, "spec": {"D": D, "eave_h": eave},
            "dx": 0.0, "dy": dy, "dz": dz}


class TestRelations(unittest.TestCase):

    def test_main_is_the_flush_reference(self):
        """主导块 dy = 0、dz = 0；dx = (x0 + w/2) × CELL（左翼先排时 x0 不是 0）。"""
        dx, dy, dz = placement.placement_of(
            _item(0, x0=18, w=49, rel="abut", host=None, role="main", bays=7), {})
        self.assertEqual(dx, (18 + 49 / 2.0) * CELL)
        self.assertEqual((dy, dz), (0.0, 0.0))

    def test_abut_front_face_flush_with_host(self):
        """abut 块前脸 = 宿主前脸（(D_宿主 − D_本块) / 2 的既有齐平口径）。"""
        host = _built(0, D=272.0, eave=852.0)
        item = _item(1, x0=0, w=21, rel="abut", host=0)
        _dx, dy, dz = placement.placement_of(item, {0: host})
        self.assertAlmostEqual(dy, -272.0 / 2.0 + placement.depth_of(item) / 2.0)
        self.assertAlmostEqual(dy - placement.depth_of(item) / 2.0, -272.0 / 2.0)  # 前脸齐平
        self.assertEqual(dz, 0.0)

    def test_front_back_face_touches_host_front(self):
        """front 块背面贴宿主前脸：x 落在宿主 bay 开间中心、y 在宿主之前（更负）。"""
        host_item = dict(_item(0, x0=18, w=49, rel="abut", host=None, role="main", bays=7),
                         block={"index": 0, "role": "main", "bays": 7, "bay_cells": 7})
        host = _built(0, D=272.0, eave=852.0)
        item = _item(3, x0=host_item["x0"] + 3 * 7, w=7, rel="front", host=0,
                     role="porch", bays=1)
        dx, dy, dz = placement.placement_of(item, {0: host})
        # x = 宿主 x0 + bay × 开间宽，再取块心
        self.assertAlmostEqual(dx, (host_item["x0"] + 3 * 7 + 7 / 2.0) * CELL)
        self.assertAlmostEqual(dx, passage_center(host_item["x0"], 49, 3, 7))
        self.assertAlmostEqual(dy + placement.D_PORCH / 2.0, -272.0 / 2.0)  # 背面 = 宿主前脸
        self.assertLess(dy, -272.0 / 2.0)                                    # 在宿主之前
        self.assertEqual(dz, 0.0)

    def test_crown_base_on_host_wall_top(self):
        """crown 底面 = 宿主底面 dz + 宿主各层高之和（eave_h）；前脸照齐平规则。"""
        host = _built(0, D=272.0, eave=852.0, dz=0.0)
        item = _item(4, x0=38, w=8, rel="crown", host=0, role="tower")
        dx, dy, dz = placement.placement_of(item, {0: host})
        self.assertEqual(dz, 852.0)
        self.assertAlmostEqual(dx, (38 + 8 / 2.0) * CELL)
        self.assertAlmostEqual(dy - placement.depth_of(item) / 2.0, -272.0 / 2.0)

    def test_crown_stacks_on_another_crown(self):
        """crown 的宿主可以是另一个 crown（叠塔）：底面逐级累加。"""
        host = _built(4, D=192.0, eave=442.0, dy=-40.0, dz=852.0)
        item = _item(5, x0=40, w=6, rel="crown", host=4, role="dome")
        _dx, _dy, dz = placement.placement_of(item, {4: host})
        self.assertEqual(dz, 852.0 + 442.0)

    def test_recess_follows_crown_rule(self):
        """recess（退台）与 crown 同一套换算：底面抬到宿主墙顶、前脸照齐平规则。"""
        host = _built(0, D=272.0, eave=647.0)
        item = _item(6, x0=26, w=35, rel="recess", host=0, role="wing", bays=5)
        _dx, dy, dz = placement.placement_of(item, {0: host})
        self.assertAlmostEqual(dy - placement.depth_of(item) / 2.0, -272.0 / 2.0)
        self.assertEqual(dz, 647.0)

    def test_attach_front_face_touches_host_back(self):
        """attach 块前脸贴宿主后脸：y = 宿主后脸 + 本块 D/2（在宿主进深之后）。"""
        host = _built(0, D=272.0, eave=852.0)
        item = _item(2, x0=64, w=24, rel="attach", host=0, role="transept", bays=3)
        _dx, dy, _dz = placement.placement_of(item, {0: host})
        self.assertAlmostEqual(dy - placement.depth_of(item) / 2.0, 272.0 / 2.0)
        self.assertGreater(dy, 272.0 / 2.0)

    def test_unknown_host_raises(self):
        with self.assertRaises(ValueError):
            placement.placement_of(_item(1, 0, 7, "front", 99), {})

    def test_unknown_rel_raises(self):
        with self.assertRaises(ValueError):
            placement.placement_of(_item(1, 0, 7, "bridge", 0), {0: _built(0, 272.0, 852.0)})


def passage_center(host_x0, host_w, bay, bay_cells):
    """宿主第 bay 个开间的中心 x（px）——独立于 placement 的第二个口径，防止两处同错。"""
    return (host_x0 + bay * bay_cells) * CELL + bay_cells * CELL / 2.0


class TestZeroSeamPairs(unittest.TestCase):
    """贴建侧判据：同排同层、x 零缝相接的块对（crown 插在中间不能把真共墙对隔开）。"""

    def test_crown_between_host_and_wing_does_not_break_pair(self):
        rows = [
            _item(1, 0, 18, "abut", 0),
            _item(0, 18, 49, "abut", None, role="main", bays=7),
            _item(4, 38, 8, "crown", 0, role="tower", z_base=4),   # 与地面块 x 相接也不是共墙
            _item(2, 67, 21, "abut", 0),
        ]
        pairs = placement.zero_seam_pairs(rows)
        got = sorted((a["block"]["index"], b["block"]["index"]) for a, b in pairs)
        self.assertEqual(got, [(0, 2), (1, 0)])

    def test_different_row_or_z_is_not_a_pair(self):
        rows = [
            _item(0, 0, 21, "abut", None, role="main"),
            _item(3, 21, 7, "front", 0, role="porch", row=-1),      # 街前，不是共墙
            _item(4, 21, 8, "crown", 0, role="tower", z_base=4),    # 屋顶层，不是共墙
        ]
        self.assertEqual(placement.zero_seam_pairs(rows), [])

    def test_town_hall_main_and_right_wing_are_paired(self):
        comp = compose.compose(recipes.RECIPES["town_hall"], 0)
        idx = set((a["block"]["index"], b["block"]["index"])
                  for a, b in placement.zero_seam_pairs(comp["blocks"]))
        self.assertIn((0, 2), idx)      # 主导块 → 右翼
        self.assertIn((1, 0), idx)      # 左翼 → 主导块
        self.assertNotIn((0, 4), idx)   # 主导块与 crown 塔不是共墙


def _recipe_built(rows):
    """照 `construction_order` 逐块算坐标，返回 (construction_order, index→实做事实)。

    spec 只补 placement_of 要读的 D / eave_h：进深同 `placement.depth_of`，墙顶高同
    `block.build_block` 的 eave = 勒脚 + 逐层净高（材质表口径，不 import bpy）。"""
    built, order = {}, placement.construction_order(rows)
    for item in order:
        blk = item["block"]
        m = SHELL_MATERIALS[blk["material"]]
        eave = m["footing_h"] + sum(m["storeys"][:int(blk["storeys"])])
        dx, dy, dz = placement.placement_of(item, built)
        built[blk["index"]] = {"index": blk["index"],
                               "spec": {"D": placement.depth_of(item), "eave_h": eave},
                               "dx": dx, "dy": dy, "dz": dz}
    return order, built


class TestRecipeTableInvariants(unittest.TestCase):
    """真实配方摆放表：照表施工后各关系的相对位置不变量。"""

    def _check(self, key, variant=0):
        comp = compose.compose(recipes.RECIPES[key], variant)
        rows = comp["blocks"]
        order, built = _recipe_built(rows)
        main = next(r for r in rows if r["block"].get("role") == "main")
        main_row = built[main["block"]["index"]]
        self.assertEqual(order[0]["block"]["index"], main["block"]["index"],
                         "施工次序必须宿主先行：主导块最先")
        for item in rows:
            blk = item["block"]
            row = built[blk["index"]]
            if blk.get("role") == "main":
                self.assertEqual((row["dy"], row["dz"]), (0.0, 0.0))
            if item["rel"] == "front":
                host_item = next(r for r in rows if r["block"]["index"] == item["host"])
                bay = blk.get("bay", host_item["block"]["bays"] // 2)
                self.assertEqual(item["x0"], host_item["x0"] + bay * host_item["block"]["bay_cells"])
                self.assertAlmostEqual(row["dy"] + placement.D_PORCH / 2.0,
                                       placement.front_face(built[item["host"]]))
            elif item["rel"] == "crown":
                host_row = built[item["host"]]
                self.assertEqual(row["dz"], host_row["dz"] + host_row["spec"]["eave_h"])
            elif item["rel"] == "attach":
                host_row = built[item["host"]]
                self.assertAlmostEqual(row["dy"] - row["spec"]["D"] / 2.0,
                                       placement.back_face(host_row))
            if item["row"] == 0 and item["z_base"] == 0:
                self.assertAlmostEqual(placement.front_face(row),
                                       placement.front_face(main_row),
                                       msg="临街排块 index=%s 的前脸不齐平" % blk["index"])

    def test_town_hall(self):
        self._check("town_hall")

    def test_cathedral(self):
        self._check("cathedral")


if __name__ == "__main__":
    unittest.main()
