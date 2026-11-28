# -*- coding: utf-8 -*-
"""部件挂载的坐标表（`attach.plan`）单测——纯 Python，不依赖 Blender / bpy。

跑法：python -m unittest discover -s tools/blender_buildings/tests -v

只测「挂点表 → 实做表」这一层：挂点格坐标乘 `cell` 得像素、各部件的高度 / 进深口径、
挂不了的情形（山墙朝街不挂老虎窗、贴建侧最外界线不挂壁柱、单坡宿主烟囱改挂低檐端）。
画几何那一步要 bpy，不在这里测（烘卡矩阵与验收出图看）。
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import attach

CELL = 32.0


def _built(index=0, material="brick", W=672.0, bays=3, D=228.0, jetty=0.0, depth=228.0,
           eave=421.0, plinth=16.0, storeys=(205.0,), roof="eave", over=60.0,
           openings=(), windows=(), closed=(), shed_side=None, shed_line=None,
           counter_top=None, dx=None, dy=0.0, dz=0.0):
    """最小实做块事实（`block.build_block` 的第二个返回值 + 平移量），字段按需覆写。"""
    if dx is None:
        dx = W / 2.0          # 单块组合：摆放表 x0=0，dx = (0 + w/2) × CELL
    floors = len(storeys)
    y_face = [-D / 2.0] + [-D / 2.0 - jetty] * (floors - 1)
    zs = [plinth]
    for h in storeys:
        zs.append(zs[-1] + h)
    return {
        "index": index, "dx": dx, "dy": dy, "dz": dz, "closed": tuple(closed),
        "shed_side": shed_side,
        "spec": {
            "W": W, "D": D, "depth": depth, "jetty": jetty, "bays": bays,
            "plinth_h": plinth, "storey_h": list(storeys), "eave_h": eave,
            "overhang": over, "floor_z": zs, "y_face": y_face, "door_w": 56.0,
            "openings": list(openings), "windows": list(windows),
            "chimney_x": None, "chimney_y": None, "chimney_w": 30.0, "roof": roof,
            "shed_line": shed_line, "stall_counter_top": counter_top,
        },
    }


def _comp(parts, block=None):
    """组合器的返回值壳：parts 是挂点表，blocks 是配方块（材质在这里）。"""
    blk = dict(material="brick", index=0)
    blk.update(block or {})
    return {"parts": list(parts), "blocks": [{"block": blk}]}


def _bx(bay, bays=3, W=672.0):
    """单块组合（x0=0）里开间中心的格坐标。"""
    return (bay + 0.5) * (W / bays) / CELL


def _anchor(part, bay=1, opening="door", x=None, block=0, bays=3, W=672.0):
    return {"part": part, "block": block, "bay": bay, "opening": opening,
            "x": _bx(bay, bays, W) if x is None else x}


def _one(part, built, anchor, block=None):
    """跑一件部件，返回实做表里那一项。"""
    return attach.plan(_comp([anchor], block), [built], CELL)[0]


class TestPlanBasics(unittest.TestCase):

    def test_cell_scale_is_applied(self):
        """挂点 x 是格，实做 px = x × cell——换一倍 cell，像素跟着翻倍。"""
        a = _anchor("flag", bay=1, x=10.5)
        b = _built(openings=[("door", 0.0, 56.0, 8.0, 158.0)])
        item = _one("flag", b, a)
        self.assertEqual(item["px"], 10.5 * CELL)
        self.assertEqual(attach.plan(_comp([a]), [b], 64.0)[0]["px"], 10.5 * 64.0)
        self.assertEqual(item["x"], 10.5)

    def test_one_entry_per_anchor_in_order(self):
        """挂点表每一项都出一行（挂不了的 shown=False 也留行），顺序不变。"""
        anchors = [_anchor("sign", x=2.0), _anchor("dormer", x=4.0),
                   _anchor("pilasters", bay=0, opening=None, x=0.0)]
        b = _built()
        out = attach.plan(_comp(anchors), [b], CELL)
        self.assertEqual([i["part"] for i in out], [a["part"] for a in anchors])
        self.assertEqual([i["x"] for i in out], [a["x"] for a in anchors])

    def test_unknown_host_keeps_row(self):
        """挂点指向不在组合里的块：留行、shown=False、记原因。"""
        item = attach.plan(_comp([_anchor("flag", block=3)]), [_built()], CELL)[0]
        self.assertFalse(item["shown"])
        self.assertIn("不在组合里", item["note"])

    def test_unhandled_part_keeps_row(self):
        """词表里有、本批不接的部件（lamp 等）：留行、shown=False。"""
        item = attach.plan(_comp([_anchor("lamp", opening="lamp")]), [_built()], CELL)[0]
        self.assertFalse(item["shown"])
        self.assertIn("不接", item["note"])


class TestPorch(unittest.TestCase):

    def test_door_pentice_above_lintel(self):
        b = _built(openings=[("door", -224.0, 56.0, 8.0, 158.0)], bays=3, W=672.0)
        item = _one("porch", b, _anchor("porch", bay=0))
        self.assertTrue(item["shown"])
        self.assertGreaterEqual(item["z"], 158.0 + 14.0)      # 门楣之上
        self.assertLessEqual(item["z"] + 8.0, b["spec"]["eave_h"])
        self.assertEqual(item["w"], 104.0)                    # 门斗宽取缺省（开间够宽）

    def test_gate_pentice_wider(self):
        """大门披檐：宽 = 开间宽 − 16（比门斗宽），前伸更深。"""
        b = _built(openings=[("gate", 0.0, 150.0, 8.0, 178.0)], bays=3, W=672.0)
        item = _one("porch", b, _anchor("porch", bay=1, opening="gate"))
        self.assertEqual(item["w"], 672.0 / 3.0 - 16.0)
        self.assertGreater(item["depth"], 46.0)

    def test_no_opening_no_porch(self):
        b = _built(openings=[("door", -224.0, 56.0, 8.0, 158.0)])
        item = _one("porch", b, _anchor("porch", bay=2))
        self.assertFalse(item["shown"])


class TestSign(unittest.TestCase):

    def _px(self, bay, bays=3):
        b = _built(bays=bays, W=bays * 224.0)
        return _one("sign", b, _anchor("sign", bay=bay))["px"]

    def test_boundary_side_by_door_position(self):
        """门在左半边用右界线、右半边用左界线、正中用右界线。"""
        bw = 224.0
        self.assertEqual(self._px(0), bw)                 # 左半 → 右界线
        self.assertEqual(self._px(1), 2.0 * bw)           # 正中 → 右界线
        self.assertEqual(self._px(2), 2.0 * bw)           # 右半 → 左界线

    def test_below_belt(self):
        """牌顶在一层腰线之下：腰线 14 厚，铁座顶 = 牌顶 + 16，两项都要让开。"""
        b = _built()
        item = _one("sign", b, _anchor("sign"))
        belt_bottom = b["spec"]["floor_z"][1] - 14.0
        self.assertLessEqual(item["z_top"] + 16.0, belt_bottom)


class TestAwningAndShopWindow(unittest.TestCase):

    def test_awning_over_stall_sits_under_eave_beam(self):
        """敞口开间：横杆压在檐枋（18 厚、顶在墙顶）之下的自带横杆那条线上。"""
        b = _built()
        item = _one("awning", b, _anchor("awning", bay=0, opening="stall"))
        top1 = b["spec"]["floor_z"][1]
        self.assertEqual(item["z"], top1 - 34.0)
        self.assertLess(item["z"] + 8.0, top1 - 18.0)     # 不越进檐枋
        self.assertEqual(item["hooks"], 2)                # 中段钩子由敞口段自带横杆负责
        self.assertAlmostEqual(item["w"], 224.0 * attach.AWNING_FRAC, places=1)

    def test_awning_over_door_below_belt_above_window(self):
        b = _built(windows=[{"cx": -224.0, "ow": 76.0, "z0": 85.0, "z1": 193.0}],
                   openings=[("door", 0.0, 56.0, 8.0, 158.0)])
        item = _one("awning", b, _anchor("awning", bay=1, opening="door"))
        self.assertGreater(item["z"], 193.0)               # 一层窗楣之上
        self.assertLessEqual(item["z"] + 8.0, b["spec"]["floor_z"][1] - 14.0)

    def test_shop_window_stands_on_counter(self):
        """橱窗台面 = 敞口柜台台面 + 3；窗头顶到自带横杆下皮（−2），不重复出柜台。"""
        b = _built(counter_top=16.0 + 91.0)
        item = _one("shop_window", b, _anchor("shop_window", bay=0, opening="stall"))
        self.assertEqual(item["z_sill"], 16.0 + 91.0 + 3.0)
        self.assertAlmostEqual(item["z_sill"] + item["h"] + 15.0,
                               b["spec"]["floor_z"][1] - 36.0, places=1)
        self.assertAlmostEqual(item["w"], 224.0 - attach.SHOP_MARGIN, places=1)

    def test_shop_window_needs_stall(self):
        b = _built(counter_top=107.0)
        item = _one("shop_window", b, _anchor("shop_window", bay=1, opening="door"))
        self.assertFalse(item["shown"])
        item = _one("shop_window", _built(), _anchor("shop_window", bay=0,
                                                     opening="stall"))
        self.assertFalse(item["shown"])                    # 宿主没有敞口柜台


class TestDormer(unittest.TestCase):

    def test_eave_host_has_dormer_below_ridge(self):
        b = _built(roof="eave", eave=421.0, storeys=(205.0, 200.0))
        item = _one("dormer", b, _anchor("dormer", x=11.0))
        self.assertTrue(item["shown"])
        top = item["roof_z"] - item["embed"] + item["h"] + item["rise"]
        ridge = b["spec"]["eave_h"] + 118.0                # brick rise
        self.assertLess(top, ridge)                        # 不抬剪影
        # 前脸处的屋面比埋深更低：窗体下缘不悬空
        h = attach.hosts(_comp([]), [b])[0]
        front_z = attach._roof_z(h, item["px"], item["y"] - item["depth"] / 2.0)
        self.assertLess(item["roof_z"] - item["embed"], front_z)

    def test_gable_host_has_no_dormer(self):
        item = _one("dormer", _built(roof="gable"), _anchor("dormer"))
        self.assertFalse(item["shown"])
        self.assertIn("山墙", item["note"])


class TestChimney(unittest.TestCase):

    def test_forge_chimney_over_forge_body(self):
        """炉口开间：烟囱落在炉体后肩（x = 炉口中心，不进炉口前方）。"""
        b = _built(openings=[("forge", -224.0, 86.0, 42.0, 146.0)], bays=3)
        item = _one("chimney", b, _anchor("chimney", bay=0, opening="forge", x=3.5))
        self.assertTrue(item["shown"])
        self.assertEqual(item["px"], 3.5 * CELL)          # 炉口开间中心
        self.assertAlmostEqual(item["y"], -228.0 / 2.0 + 228.0 * 0.26, places=1)
        self.assertGreater(item["top"] - item["roof"], 8.0)

    def test_wall_chimney_on_pier(self):
        """普通开间：x = 开间左界线（窗间墙），落在屋面里侧，柱顶压到屋脊之下。"""
        b = _built(bays=3, W=672.0)
        item = _one("chimney", b, _anchor("chimney", bay=1, x=11.0))
        self.assertEqual(item["px"], 224.0)               # 开间 1 的左边线
        self.assertAlmostEqual(item["y"], -114.0 + 228.0 * 0.24, places=1)
        self.assertEqual(item["top"], b["spec"]["eave_h"] + 118.0 - 4.0)
        # 不压窗：窗在开间中心，烟囱在界线上
        self.assertEqual(abs(item["px"] - _bx(1) * CELL), 224.0 / 2.0)

    def test_wall_chimney_clamped_inside_wall(self):
        """界线在墙端（bay 0 的左界线）时把柱身夹进墙内，不许一半悬在墙外。"""
        b = _built(bays=3, W=672.0)
        item = _one("chimney", b, _anchor("chimney", bay=0))
        self.assertGreaterEqual(item["px"] - b["dx"] - attach.CHIMNEY_W / 2.0,
                                -336.0 + 4.0)

    def test_shed_host_chimney_on_low_eave(self):
        """单坡宿主：改挂低檐那一端，柱顶压到高压边之下，且露得出可见段。"""
        b = _built(material="wood", roof="shed", storeys=(205.0,), bays=1, W=224.0,
                   shed_side="right", shed_line=(230.0, 333.0), eave=221.0)
        item = _one("chimney", b, _anchor("chimney", bay=0, opening="win", bays=1, W=224.0),
                    block={"material": "wood"})
        self.assertTrue(item["shown"])
        self.assertEqual(item["top"], 333.0 - 4.0)
        self.assertGreater(item["px"] - b["dx"], 0.0)      # 低檐端（右）
        self.assertLessEqual(item["px"] - b["dx"], 112.0 - attach.CHIMNEY_W / 2.0)
        self.assertLess(item["roof"], item["top"])

    def test_thatch_host_gets_stone_chimney(self):
        b = _built(material="thatch", plinth=0.0, eave=205.0, bays=1, W=192.0)
        item = _one("chimney", b, _anchor("chimney", bay=0, bays=1, W=192.0),
                    block={"material": "thatch"})
        self.assertEqual(item["mat"], "stone_dark")


class TestFlagAndPilasters(unittest.TestCase):

    def test_flag_on_ridge(self):
        b = _built()
        item = _one("flag", b, _anchor("flag", bay=2, opening="gate"))
        self.assertEqual(item["px"], _bx(2) * CELL)
        self.assertEqual(item["y"], attach._ridge_y(attach.hosts(_comp([]), [b])[0]))
        self.assertEqual(item["z"], b["spec"]["eave_h"] + 118.0 - 24.0)

    def test_flag_on_gable_ridge_line(self):
        """山墙朝街：屋脊沿 Y 在块心，旗杆落在块心而不是开间中心。"""
        item = _one("flag", _built(roof="gable", dx=96.0), _anchor("flag", bay=1))
        self.assertEqual(item["px"], 96.0)

    def test_flag_needs_ridge(self):
        """单坡宿主没有屋脊（高压边贴着邻块），不挂旗。"""
        item = _one("flag", _built(roof="shed", shed_side="right",
                                   shed_line=(230.0, 333.0)),
                    _anchor("flag", bay=0, bays=1, W=224.0))
        self.assertFalse(item["shown"])
        self.assertIn("屋脊", item["note"])

    def test_pilaster_skips_closed_edge(self):
        """贴建侧最外一条界线不挂，其余照挂。"""
        b = _built(closed=("left",), bays=3, W=672.0, material="brick")
        self.assertFalse(_one("pilasters", b, _anchor("pilasters", bay=0, opening=None,
                                                      x=0.0))["shown"])
        inner = _one("pilasters", b, _anchor("pilasters", bay=1, opening=None, x=224.0))
        self.assertTrue(inner["shown"])
        self.assertEqual((inner["z0"], inner["z1"]), (16.0, 421.0))
        self.assertEqual(inner["mat"], "white_stone")

    def test_pilaster_timber_on_wood(self):
        b = _built(material="wood")
        item = _one("pilasters", b, _anchor("pilasters", bay=1, opening=None, x=224.0),
                    block={"material": "wood"})
        self.assertEqual(item["mat"], "timber")

    def test_crown_host_lifts_part_z_by_dz(self):
        """挂在被抬到墙顶的 crown（塔）上的部件：z 坐标统一加宿主块的 dz。"""
        b = _built(storeys=(205.0,), dz=852.0)
        item = _one("flag", b, _anchor("flag"))
        self.assertTrue(item["shown"])
        # _flag：z = 檐口 + 材质 rise − 24，再加塔块 dz
        self.assertEqual(item["z"], 421.0 + 118.0 - 24.0 + 852.0)
        self.assertEqual(_one("flag", _built(), _anchor("flag"))["z"], 421.0 + 118.0 - 24.0)


if __name__ == "__main__":
    unittest.main()
