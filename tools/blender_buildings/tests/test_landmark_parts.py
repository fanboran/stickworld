# -*- coding: utf-8 -*-
"""标志部件的实做表（`attach.plan` 里的 arch / lantern / dome / clock / bell）单测——纯 Python。

跑法：python -m unittest discover -s tools/blender_buildings/tests -v

定位在 `portal.py`（拱门）与 `belfry.py`（钟楼四件）。每件一组「落在宿主上」的用例（任务书 PB-6c 验收）：
坐标按宿主块（`built` 行）的实做事实算——拱门板落在开口两侧、压过旧的平楣门套、台阶落到门口踏步石的高度；
灯亭骑在塔块屋脊上、脚埋进屋面、开口在「见天线」以上；圆顶扣得住灯亭；钟面在塔身顶层正面的窗位上；
钟挂在灯亭里。
画几何那一步要 bpy，不在这里测（烘卡矩阵与验收出图看）。
"""

import math
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import attach
import belfry
import portal

CELL = 32.0
TAN_TILT = math.tan(math.radians(26.0))      # 烘焙相机俯角（见天线按它算）
RISE = 110.0                                 # 石族起坡（shell_materials）

#: 石造主块：7 开间 × 7 格、4 层、进深 272（市政厅 / 兵营主导块的实做事实）
STONE_MAIN = dict(W=1568.0, bays=7, D=272.0, storeys=(215.0, 205.0, 205.0, 205.0))
DOOR = ("door", 0.0, 56.0, 8.0, 158.0)
GATE = ("gate", 0.0, 168.0, 8.0, 178.0)
MAIN = (("main", "stone"),)
TOWER = (("tower", "stone"),)


def _built(index=0, material="stone", W=256.0, bays=1, D=192.0, storeys=(215.0, 205.0),
           roof="eave", over=52.0, openings=(), dz=0.0, dx=None, dy=-40.0):
    """最小实做块事实（同 test_attach._built，补了标志件要读的 overhang / 逐层地面）。"""
    if dx is None:
        dx = W / 2.0
    plinth = attach.SHELL_MATERIALS[material]["footing_h"]
    zs = [plinth]
    for h in storeys:
        zs.append(zs[-1] + h)
    return {
        "index": index, "dx": dx, "dy": dy, "dz": dz, "closed": (), "shed_side": None,
        "spec": {
            "W": W, "D": D, "depth": D, "jetty": 0.0, "bays": bays,
            "plinth_h": plinth, "storey_h": list(storeys), "eave_h": zs[-1],
            "overhang": over, "floor_z": zs, "y_face": [-D / 2.0] * len(storeys),
            "door_w": 56.0, "openings": list(openings), "windows": [],
            "chimney_x": None, "chimney_y": None, "chimney_w": 30.0, "roof": roof,
            "shed_line": None, "stall_counter_top": None,
        },
    }


def _a(part, block=0, opening=None, x=4.0, bay=0, **extra):
    """挂点表一项（`compose.anchor_parts` 的输出形状，含透传的 style）。"""
    d = {"part": part, "block": block, "bay": bay, "opening": opening, "x": x}
    d.update(extra)
    return d


def _plan(built, anchors, blocks):
    """组合器返回值的壳：parts 是挂点表，blocks 是逐块（按 built 的顺序）的 (role, 材质)。"""
    comp = {"parts": list(anchors),
            "blocks": [{"block": {"index": b["index"], "role": r, "material": mt}}
                       for b, (r, mt) in zip(built, blocks)]}
    return attach.plan(comp, built, CELL)


def _one(part, built, anchors, blocks):
    """整表一起 plan（标志件之间互相看），返回实做表里第一件 part 与整张表。"""
    out = _plan(built, anchors, blocks)
    return next(i for i in out if i["part"] == part), out


class TestArch(unittest.TestCase):
    """拱门：拱券板落在 door / gate 开口上、压过旧的平楣门套，台阶落到门口。"""

    def test_door_arch_on_opening(self):
        b = _built(openings=[DOOR], **STONE_MAIN)
        item, _ = _one("arch", [b], [_a("arch", opening="door", x=24.5)], MAIN)
        self.assertTrue(item["shown"], item["note"])
        self.assertEqual(item["px"], b["dx"])                 # 开口中心
        self.assertEqual(item["y"], b["dy"] - 272.0 / 2.0)    # 首层前墙外皮
        self.assertGreaterEqual(item["z_spring"], 158.0 + 8.0)   # 新楣石盖过旧门楣（8 高）
        self.assertLessEqual(item["z_spring"] - item["lintel_h"], 158.0)
        self.assertGreaterEqual(item["aw"], 56.0 + 16.0)      # 洞口让开旧门框（两侧各 8）
        self.assertLessEqual(item["pw"], 1568.0 / 7.0)        # 板不出开间
        # 拱顶收进层间腰线顶，不切上层窗
        self.assertEqual(item["z_cap"], b["spec"]["floor_z"][1])
        self.assertLess(item["z_crown"], item["z_cap"])
        self.assertEqual((item["mat"], item["trim"]), ("stone", "white_stone"))

    def test_brick_host_takes_brick(self):
        b = _built(material="brick", openings=[DOOR], W=1568.0, bays=7, D=272.0,
                   storeys=(220.0, 205.0, 205.0))
        item, _ = _one("arch", [b], [_a("arch", opening="door", x=24.5)],
                       (("main", "brick"),))
        self.assertTrue(item["shown"], item["note"])
        self.assertEqual(item["mat"], "brick")
        self.assertEqual(item["trim"], "white_stone")

    def test_stair_lands_on_doorstep(self):
        """台阶：3~5 级、顶与门口踏步石同高（踏步石 10 高）、宽出门洞两侧各一步。"""
        b = _built(openings=[DOOR], **STONE_MAIN)
        item, _ = _one("arch", [b], [_a("arch", opening="door", x=24.5)], MAIN)
        self.assertTrue(3 <= item["steps"] <= 5)
        self.assertEqual(item["z_step"], 10.0)
        self.assertAlmostEqual(item["stair_w"], item["aw"] + 2.0 * item["tread"])
        self.assertAlmostEqual(item["stair_y"], item["y"] - item["steps"] * item["tread"])
        self.assertLess(item["stair_y"], item["y"])            # 在墙之前

    def test_gate_arch_covers_old_lintel_and_leaves(self):
        b = _built(openings=[GATE], **STONE_MAIN)
        item, _ = _one("arch", [b], [_a("arch", opening="gate", x=24.5)], MAIN)
        self.assertTrue(item["shown"], item["note"])
        self.assertGreaterEqual(item["z_spring"], 178.0 + 18.0)   # 盖过旧过梁（18 高）
        self.assertGreaterEqual(item["aw"], 168.0 + 18.0)      # 让开三扇门的外框（9）
        self.assertLessEqual(item["z_cap"], b["spec"]["floor_z"][1] + 48.0)   # 不切一层窗台
        self.assertEqual(item["steps"], 4)

    def test_narrow_tower_jamb_clamps(self):
        """西塔那种窄塔：侧壁收到下限，板不超出塔身。"""
        b = _built(openings=[("gate", 0.0, 148.5, 8.0, 178.0)],
                   storeys=(215.0, 205.0, 205.0, 205.0))
        item, _ = _one("arch", [b], [_a("arch", opening="gate")], TOWER)
        self.assertTrue(item["shown"], item["note"])
        self.assertEqual(item["jw"], portal.JAMB_MIN)
        self.assertLessEqual(item["pw"], 256.0)

    def test_no_door_no_arch(self):
        b = _built(openings=[("forge", 0.0, 86.0, 48.0, 152.0)], **STONE_MAIN)
        item, _ = _one("arch", [b], [_a("arch", opening="forge", x=24.5)], MAIN)
        self.assertFalse(item["shown"])
        self.assertIn("门", item["note"])

    def test_unknown_style_not_shown(self):
        b = _built(openings=[DOOR], **STONE_MAIN)
        item, _ = _one("arch", [b], [_a("arch", opening="door", x=24.5, style="ogee")], MAIN)
        self.assertFalse(item["shown"])
        self.assertIn("拱形", item["note"])

    def test_porch_in_front_hides_arch(self):
        """门开间前立着柱廊门厅：檐枋底在门楣之上不远处，拱头整段被挡——不画并记原因。"""
        main = _built(openings=[DOOR], dx=1360.0, dy=0.0, **STONE_MAIN)
        porch = _built(index=3, material="wood", W=224.0, D=80.0, storeys=(195.0,),
                       roof="shed", dx=1360.0, dy=-176.0)
        item, _ = _one("arch", [main, porch], [_a("arch", opening="door", x=42.5)],
                       (("main", "stone"), ("porch", "wood")))
        self.assertFalse(item["shown"])
        self.assertIn("柱廊门厅", item["note"])

    def test_crown_host_no_arch(self):
        b = _built(openings=[DOOR], dz=852.0, **STONE_MAIN)
        item, _ = _one("arch", [b], [_a("arch", opening="door", x=24.5)], MAIN)
        self.assertFalse(item["shown"])
        self.assertIn("落地", item["note"])


class TestLantern(unittest.TestCase):

    def _tower(self):
        b = _built(dz=852.0)
        item, _ = _one("lantern", [b], [_a("lantern", opening="win", x=4.0)], TOWER)
        return b, item

    def test_on_tower_ridge(self):
        b, item = self._tower()
        self.assertTrue(item["shown"], item["note"])
        self.assertEqual((item["px"], item["y"]), (b["dx"], b["dy"]))   # 塔块中心 = 屋脊线
        self.assertLessEqual(item["size"], min(256.0, 192.0))          # 不超出塔身
        ridge = b["spec"]["eave_h"] + 852.0 + RISE
        # 脚埋进屋面：前脸处的屋面高之下
        z_face = ridge - RISE * (item["size"] / 2.0) / (192.0 / 2.0 + 52.0)
        self.assertLessEqual(item["z_foot"], z_face)
        # 「见天线」在屋脊之上：穿过灯亭开口的视线越过屋脊看得到天
        self.assertGreaterEqual(item["z_sky"], ridge + item["size"] / 2.0 * TAN_TILT)
        # 开口段在见天线以上留足一圈柱廊
        self.assertGreaterEqual(item["z_deck"] - item["z_sky"], 56.0)
        self.assertEqual(item["z_cap"], item["z_deck"] + 22.0)

    def test_crown_dz_lifts_lantern(self):
        item0, _ = _one("lantern", [_built()], [_a("lantern", opening="win")], TOWER)
        _b, item = self._tower()
        self.assertAlmostEqual(item["z_cap"] - item0["z_cap"], 852.0)

    def test_bell_lantern_opens_wide(self):
        """挂钟的灯亭前脸不立中柱、改一个宽拱：拱洞至少是钟径的两倍，钟不被柱子劈开。"""
        anchors = [_a("lantern", style="arcade"), _a("bell")]
        lan, out = _one("lantern", [_built()], anchors, TOWER)
        self.assertTrue(lan["wide"])
        open_w = lan["size"] - 2.0 * belfry.PIER - 8.0
        self.assertGreaterEqual(open_w, 2.0 * 2.0 * out[1]["r"])
        plain, _ = _one("lantern", [_built()], [_a("lantern", style="arcade")], TOWER)
        self.assertFalse(plain["wide"])

    def test_needs_tower_with_eave_roof(self):
        item, _ = _one("lantern", [_built()], [_a("lantern")], MAIN)
        self.assertFalse(item["shown"])
        self.assertIn("塔", item["note"])
        item, _ = _one("lantern", [_built(roof="gable")], [_a("lantern")], TOWER)
        self.assertFalse(item["shown"])
        self.assertIn("屋脊", item["note"])

    def test_unknown_style_not_shown(self):
        item, _ = _one("lantern", [_built()], [_a("lantern", style="pagoda")], TOWER)
        self.assertFalse(item["shown"])
        self.assertIn("样式", item["note"])


class TestDome(unittest.TestCase):

    def test_dome_sits_on_lantern_and_covers_it(self):
        b = _built(dz=852.0)
        anchors = [_a("lantern", opening="win"), _a("dome")]
        _first, out = _one("lantern", [b], anchors, TOWER)
        lan, dome = out[0], out[1]
        self.assertTrue(dome["shown"], dome["note"])
        self.assertEqual(dome["z_base"], lan["z_cap"])               # 扣在灯亭檐口板上
        self.assertGreaterEqual(dome["r"], lan["size"] / 2.0)       # 盖得住柱廊
        self.assertLessEqual(dome["r"], (lan["size"] + 28.0) / 2.0)  # 不出檐口板
        self.assertLessEqual(dome["r"] * 2.0, min(256.0, 192.0))    # 不超出塔身
        self.assertGreater(dome["z_apex"], dome["z_base"] + 40.0)
        self.assertEqual((dome["px"], dome["y"]), (lan["px"], lan["y"]))

    def test_dome_before_lantern_in_table(self):
        """挂点表里 dome 排在 lantern 前面也扣得到灯亭（不靠书写顺序）。"""
        b = _built()
        anchors = [_a("dome"), _a("lantern", opening="win")]
        dome, out = _one("dome", [b], anchors, TOWER)
        self.assertEqual(dome["z_base"], out[1]["z_cap"])

    def test_dome_without_lantern_sits_on_ridge(self):
        b = _built()
        item, _ = _one("dome", [b], [_a("dome")], TOWER)
        self.assertTrue(item["shown"], item["note"])
        self.assertGreaterEqual(item["z_base"], b["spec"]["eave_h"] + RISE - 20.0)

    def test_styles(self):
        b = _built()
        tops = {}
        for style in ("dome", "cap", "spire"):
            item, _ = _one("dome", [b], [_a("dome", style=style)], TOWER)
            self.assertTrue(item["shown"], item["note"])
            self.assertEqual(item["style"], style)
            tops[style] = item["z_apex"] - item["z_base"]
        self.assertGreater(tops["spire"], tops["cap"])
        self.assertGreater(tops["cap"], tops["dome"])
        item, _ = _one("dome", [b], [_a("dome", style="onion")], TOWER)
        self.assertFalse(item["shown"])
        self.assertIn("样式", item["note"])

    def test_needs_tower(self):
        item, _ = _one("dome", [_built()], [_a("dome")], MAIN)
        self.assertFalse(item["shown"])
        self.assertIn("塔", item["note"])

    def test_flag_on_dome_apex(self):
        """同一座塔上有圆顶 / 尖顶时，旗杆立到顶帽的顶尖上，不和灯亭打架。"""
        b = _built(dz=852.0)
        anchors = [_a("flag"), _a("lantern", opening="win"), _a("dome", style="cap")]
        flag, out = _one("flag", [b], anchors, TOWER)
        dome = out[2]
        self.assertTrue(flag["shown"], flag["note"])
        self.assertTrue(dome["flagged"])
        self.assertEqual(flag["z"], dome["z_apex"] - 6.0)
        # 没有顶帽时旗还在屋脊上（原口径）
        only, _ = _one("flag", [b], [_a("flag")], TOWER)
        self.assertEqual(only["z"], b["spec"]["eave_h"] + 852.0 + RISE - 24.0)


class TestClock(unittest.TestCase):

    def test_clock_on_top_storey_front(self):
        b = _built(dz=852.0, storeys=(215.0, 205.0, 205.0))
        item, _ = _one("clock", [b], [_a("clock")], TOWER)
        self.assertTrue(item["shown"], item["note"])
        self.assertEqual((item["px"], item["y"]), (b["dx"], b["dy"] - 96.0))
        top = b["spec"]["floor_z"][-2] + 852.0                      # 顶层地面
        self.assertGreater(item["z_disc"], top)
        self.assertLessEqual(item["z_disc"] + item["r"] * 1.14,
                             b["spec"]["eave_h"] + 852.0 - 2.0)      # 檐下
        self.assertGreaterEqual(item["z_disc"] - item["r"] * 1.14, top)
        self.assertLessEqual(item["r"] * 1.14 + 14.0, 256.0 / 2.0 - 46.0)   # 让开角部隅石

    def test_panel_covers_window(self):
        """钟面牌盖住顶层那扇窗（窗框 / 券石 / 窗台唇都在牌后）。"""
        win = {"ow": 70.2, "oh": 77.0, "z0": 237.0 + 62.0, "head": 35.1, "trim": 3.0}
        p = belfry.clock_panel(win, z_disc=338.5, r=38.0, z_hi=440.0)
        self.assertLessEqual(p["x0"], -(70.2 / 2.0 + 9.5))
        self.assertGreaterEqual(p["x1"], 70.2 / 2.0 + 9.5)
        self.assertLessEqual(p["z0"], win["z0"] - 10.0)
        self.assertGreaterEqual(p["z1"], win["z0"] + win["oh"] + win["head"] + 10.5)
        self.assertLessEqual(p["z1"], 440.0)

    def test_needs_tower(self):
        item, _ = _one("clock", [_built()], [_a("clock")], MAIN)
        self.assertFalse(item["shown"])
        self.assertIn("塔", item["note"])


class TestBell(unittest.TestCase):

    def test_bell_hangs_in_lantern(self):
        b = _built(storeys=(215.0, 205.0, 205.0, 205.0))
        anchors = [_a("lantern", opening="door"), _a("bell", opening="door")]
        bell, out = _one("bell", [b], anchors, TOWER)
        lan = out[0]
        self.assertTrue(bell["shown"], bell["note"])
        self.assertEqual(bell["z_hang"], lan["z_deck"] + 4.0)       # 从檐枋底下挂
        lip = bell["z_hang"] - 15.0 - 2.6 * bell["r"] - 8.0
        self.assertGreaterEqual(lip, lan["z_sky"] - 6.0)            # 钟身在见天线以上
        self.assertLess(bell["y"], b["dy"])                          # 挂在灯亭里偏前
        self.assertGreater(bell["y"], b["dy"] - lan["size"] / 2.0)
        self.assertLessEqual(bell["r"], 17.0)

    def test_no_lantern_no_bell(self):
        item, _ = _one("bell", [_built()], [_a("bell", opening="door")],
                       TOWER)
        self.assertFalse(item["shown"])
        self.assertIn("灯亭", item["note"])


if __name__ == "__main__":
    unittest.main()
