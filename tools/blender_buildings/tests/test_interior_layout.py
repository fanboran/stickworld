# -*- coding: utf-8 -*-
"""室内布局 I0/I1 单测：校验规则逐条红/绿、6 模板全绿、市政厅玩家居室专项、平面图冒烟。

跑法：python -m unittest discover -s tools/blender_buildings/tests

覆盖：
* 家具目录（29 件，字段/高度带/类别齐全）；
* `interior_layout.validate` 的每条规则至少 1 个红用例 + 1 个绿用例
  （tier / room / overlap / door / stair / connect / support / flue / window /
  interact / height / anchor / exterior）；
* 6 个模板配 `archetypes.json::interior_defaults` 全绿；
* town_hall 的玩家床/楼梯/门净空专项；
* 平面图与联系表生成冒烟；
* `TIER_ROWS` 与 `buildings.py` 的 tier 表用 AST 逐值比对（本工具不 import bpy）；
* `gridspec` 的 interior 块强校验（stair_core / flues / anchors / 模板存在）与旧数据放行。
"""

import ast
import copy
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
PIPE = os.path.dirname(HERE)
if PIPE not in sys.path:
    sys.path.insert(0, PIPE)

import gridspec as G  # noqa: E402
import interior_layout as L  # noqa: E402

TEMPLATES = ("house_small", "tavern", "smithy", "bakery", "warehouse", "town_hall")


def tmpl(tid):
    """读模板深拷贝（用例里随便改，不污染磁盘）。"""
    return copy.deepcopy(L.load_template(tid))


def block(tid):
    b = L.default_block(tid)
    assert b is not None, "archetypes.json 缺 interior_defaults[%s]" % tid
    return copy.deepcopy(b)


def rules(issues):
    return {i.rule for i in issues}


def issues_of(t, furniture, b=None):
    return L.validate(t, furniture, b)


# ================================================================ 目录与尺寸

class CatalogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_furniture_count_and_ids(self):
        """首批 29 件：设计文档 §5.1 列表全覆盖。"""
        expect = {
            "bed_single", "table", "stool", "chest", "wardrobe", "shelf", "barrel",
            "sack", "fireplace", "forge", "anvil", "quench_barrel", "tool_rack",
            "oven", "bread_rack", "counter", "barrel_rack", "desk", "bookcase",
            "crate", "banner", "wall_lamp", "chandelier", "cauldron", "weapon_rack",
            "bunk_bed", "altar", "bench", "candlestick",
        }
        self.assertEqual(set(self.furniture), expect)
        self.assertGreaterEqual(len(self.furniture), 20)
        self.assertLessEqual(len(self.furniture), 30)

    def test_furniture_fields(self):
        for iid, it in self.furniture.items():
            for key in ("footprint", "height_class", "height_px", "anchor",
                        "rotatable", "wall_required", "floor_required", "clearance",
                        "interaction", "tags", "capacity", "light", "fire_risk",
                        "variants"):
                self.assertIn(key, it, iid)
            self.assertIn(it["category"], L.CATEGORIES, iid)
            self.assertIn(it["anchor"], L.ANCHORS, iid)

    def test_catalog_bad_category_rejected(self):
        import json
        with open(L.FURNITURE_PATH, "r", encoding="utf-8") as f:
            data = json.load(f)
        bad = copy.deepcopy(data)
        bad["items"][0]["category"] = "bogus"
        with tempfile.TemporaryDirectory() as td:
            p = os.path.join(td, "f.json")
            with open(p, "w", encoding="utf-8") as f:
                json.dump(bad, f, ensure_ascii=False)
            with self.assertRaises(ValueError):
                L.load_furniture(p)


class TierSnapshotTests(unittest.TestCase):
    """TIER_ROWS 是 buildings.py 各 *_TIERS 的镜像；用 AST 比对，不 import bpy。"""

    def _eval_node(self, node):
        """只支持 tier 表用到的写法：字面量 / list / tuple / dict / dict(...) / 负号。"""
        if isinstance(node, ast.Constant):
            return node.value
        if isinstance(node, ast.List):
            return [self._eval_node(v) for v in node.elts]
        if isinstance(node, ast.Tuple):
            return tuple(self._eval_node(v) for v in node.elts)
        if isinstance(node, ast.Dict):
            return {self._eval_node(k): self._eval_node(v)
                    for k, v in zip(node.keys, node.values)}
        if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub):
            return -self._eval_node(node.operand)
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) \
                and node.func.id == "dict":
            out = {}
            for k in node.keywords:
                out[k.arg] = self._eval_node(k.value)
            return out
        raise AssertionError("tier 表出现未支持的写法：%r" % node)

    def _tiers(self, tree, name):
        for node in tree.body:
            if isinstance(node, ast.Assign) and any(
                    isinstance(t, ast.Name) and t.id == name for t in node.targets):
                return self._eval_node(node.value)
        raise AssertionError("buildings.py 找不到 %s" % name)

    def test_tier_snapshot_matches_buildings(self):
        path = os.path.join(PIPE, "buildings.py")
        with open(path, "r", encoding="utf-8") as f:
            tree = ast.parse(f.read())
        cases = [
            ("house", "HOUSE_TIERS", 12, "wall"),
            ("tavern", "TAVERN_TIERS", 12, "storey"),
            ("smithy1", "SMITHY1_TIERS", 8, "post_h"),
            ("bakery", "BAKERY_TIERS", 12, "wall"),
            ("warehouse", "WAREHOUSE_TIERS", 12, "wall"),
            ("town_hall", "TOWNHALL_TIERS", 12, "storey"),
        ]
        for def_name, table, width, height_key in cases:
            row = self._tiers(tree, table)[width]
            snap = L.TIER_ROWS[def_name][width]
            self.assertAlmostEqual(snap["depth_px"], row["D"], msg=def_name)
            wt = row.get("wt", row.get("post"))
            self.assertAlmostEqual(snap["wall_thickness"], wt, msg=def_name)
            if height_key == "storey":
                self.assertEqual(snap["floor_heights_px"],
                                 [float(row["storey"])] * len(snap["floor_heights_px"]),
                                 def_name)
            else:
                self.assertEqual(snap["floor_heights_px"], [float(row[height_key])],
                                 def_name)

    def test_derived_cells(self):
        """进深 = 净进深 / 32 取整：流氓软件不许自造尺寸。"""
        self.assertEqual(L.tier_dims("house", 12)["depth"], 5)       # (200-40)/32=5
        self.assertEqual(L.tier_dims("smithy1", 8)["depth"], 4)      # (176-32)/32=4.5→4
        self.assertEqual(L.tier_dims("bakery", 12)["depth"], 4)      # (196-40)/32=4.875→4


# ================================================================ 6 模板全绿

class AllTemplatesGreenTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_six_templates_green_with_blocks(self):
        for tid in TEMPLATES:
            issues = L.validate(L.load_template(tid), self.furniture, block(tid))
            self.assertEqual(issues, [], "\n".join(str(i) for i in issues))

    def test_six_templates_green_interior_only(self):
        """不给外立面块时室内规则也应全绿（外立面规则跳过）。"""
        for tid in TEMPLATES:
            issues = issues_of(L.load_template(tid), self.furniture)
            self.assertEqual(issues, [], "\n".join(str(i) for i in issues))

    def test_gridspec_defaults_cover_all_templates(self):
        data = G.load()
        self.assertEqual(set(data["interior_defaults"]), set(TEMPLATES))


# ================================================================ 规则：每条红/绿

class TierRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_tier_red(self):
        t = tmpl("house_small")
        t["grid_cells"] = [12, 4]
        self.assertIn("tier", rules(issues_of(t, self.furniture)))

    def test_tier_red_floor_heights(self):
        t = tmpl("house_small")
        t["floor_heights_px"] = [230]
        self.assertIn("tier", rules(issues_of(t, self.furniture)))

    def test_tier_green(self):
        self.assertNotIn("tier", rules(issues_of(tmpl("house_small"), self.furniture)))


class RoomRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_room_not_tiled_red(self):
        t = tmpl("house_small")
        t["rooms"][0]["rect"] = [0, 0, 6, 5]       # 留下 x=6 一列无主
        self.assertIn("room", rules(issues_of(t, self.furniture)))

    def test_room_overlap_red(self):
        t = tmpl("house_small")
        t["rooms"][0]["rect"] = [0, 0, 8, 5]       # 与卧室重叠一列
        self.assertIn("room", rules(issues_of(t, self.furniture)))

    def test_room_green(self):
        self.assertNotIn("room", rules(issues_of(tmpl("house_small"), self.furniture)))


class OverlapRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_overlap_same_layer_red(self):
        t = tmpl("house_small")
        t["required"].append({"id": "stool", "room": "living", "cell": [5, 4], "rot": 0})
        self.assertIn("overlap", rules(issues_of(t, self.furniture)))

    def test_overlap_out_of_room_red(self):
        t = tmpl("house_small")
        for ent in t["required"]:
            if ent["id"] == "bed_single":
                ent["cell"] = [4, 0]                 # 卧室的床搬进起居
        self.assertIn("overlap", rules(issues_of(t, self.furniture)))

    def test_wall_required_red(self):
        t = tmpl("house_small")
        for ent in t["required"]:
            if ent["id"] == "chest" and ent["room"] == "bedroom":
                ent["cell"] = [9, 2]                 # 木箱悬在房间中间
        self.assertIn("overlap", rules(issues_of(t, self.furniture)))

    def test_wall_item_over_floor_item_green(self):
        """壁灯挂在柜子/桌子上方是同格叠层，不算重叠。"""
        t = tmpl("smithy")
        t["optional"].append({"id": "wall_lamp", "room": "store", "cell": [6, 3], "rot": 0})
        self.assertNotIn("overlap", rules(issues_of(t, self.furniture)))


class DoorRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_door_clearance_red(self):
        t = tmpl("house_small")
        t["required"].append({"id": "barrel", "room": "living", "cell": [2, 3], "rot": 0})
        self.assertIn("door", rules(issues_of(t, self.furniture)))

    def test_door_not_adjacent_red(self):
        t = tmpl("town_hall")
        for d in t["doors"]:
            if d["floor"] == 0 and d["cell"] == [3, 3]:
                d["to"] = "office"                   # 门厅门指向隔壁不邻接的办公室
        self.assertIn("door", rules(issues_of(t, self.furniture, block("town_hall"))))

    def test_door_on_blocking_furniture_red(self):
        t = tmpl("house_small")
        t["required"].append({"id": "barrel", "room": "living", "cell": [2, 4], "rot": 0})
        self.assertIn("door", rules(issues_of(t, self.furniture)))

    def test_door_green(self):
        self.assertNotIn("door", rules(issues_of(tmpl("house_small"), self.furniture)))


class StairRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_stair_room_furniture_red(self):
        t = tmpl("tavern")
        t["required"].append({"id": "crate", "room": "stair", "cell": [9, 3], "rot": 0})
        self.assertIn("stair", rules(issues_of(t, self.furniture)))

    def test_landing_blocked_red(self):
        t = tmpl("tavern")
        t["required"].append({"id": "crate", "room": "stair", "cell": [10, 0], "rot": 0})
        self.assertIn("stair", rules(issues_of(t, self.furniture)))

    def test_missing_stair_red(self):
        t = tmpl("tavern")
        t["stairs"] = []
        self.assertIn("stair", rules(issues_of(t, self.furniture)))

    def test_stair_rect_not_in_stair_room_red(self):
        t = tmpl("tavern")
        t["stairs"][0]["rect"] = [7, 0, 2, 3]        # 梯段挪进散座
        self.assertIn("stair", rules(issues_of(t, self.furniture)))

    def test_stair_green(self):
        self.assertNotIn("stair", rules(issues_of(tmpl("tavern"), self.furniture)))


class ConnectRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_no_inner_door_red(self):
        t = tmpl("house_small")
        t["doors"] = [d for d in t["doors"] if d["to"] == "street"]
        self.assertIn("connect", rules(issues_of(t, self.furniture)))

    def test_upper_floor_without_stair_red(self):
        t = tmpl("tavern")
        t["stairs"] = []
        self.assertIn("connect", rules(issues_of(t, self.furniture)))

    def test_connect_green(self):
        self.assertNotIn("connect", rules(issues_of(tmpl("tavern"), self.furniture)))


class SupportRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def _with_wardrobe(self, reinforced):
        t = tmpl("tavern")
        if reinforced:
            for r in t["rooms"]:
                if r["id"] == "guest_b":
                    r["tags"] = list(r["tags"]) + ["reinforced"]
        t["required"].append({"id": "wardrobe", "room": "guest_b",
                              "cell": [7, 1], "rot": 0})
        return t

    def test_heavy_upstairs_red(self):
        issues = issues_of(self._with_wardrobe(False), self.furniture)
        self.assertIn("support", rules(issues))

    def test_heavy_upstairs_reinforced_green(self):
        issues = issues_of(self._with_wardrobe(True), self.furniture)
        self.assertNotIn("support", rules(issues))

    def test_support_green(self):
        self.assertNotIn("support", rules(issues_of(tmpl("tavern"), self.furniture)))


class FlueRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_appliance_without_flue_red(self):
        t = tmpl("smithy")
        t["flues"] = []
        self.assertIn("flue", rules(issues_of(t, self.furniture, block("smithy"))))

    def test_flue_not_in_footprint_red(self):
        t = tmpl("smithy")
        t["flues"] = [{"floor": 0, "cell": [0, 3], "serves": "forge"}]
        self.assertIn("flue", rules(issues_of(t, self.furniture, block("smithy"))))

    def test_flue_misaligned_with_facade_red(self):
        b = block("smithy")
        b["flues"] = [{"bay": 0, "x_cells": 7.0}]
        issues = issues_of(tmpl("smithy"), self.furniture, b)
        self.assertIn("flue", rules(issues))

    def test_flue_green(self):
        self.assertNotIn("flue", rules(issues_of(tmpl("smithy"), self.furniture,
                                                 block("smithy"))))


class WindowRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_low_furniture_under_window_red(self):
        t = tmpl("house_small")
        for ent in t["required"]:
            if ent["id"] == "table" and ent["room"] == "bedroom":
                ent["cell"] = [7, 3]                 # 桌子挪走，窗下换麻袋
        t["required"].append({"id": "sack", "room": "bedroom", "cell": [9, 4], "rot": 0})
        self.assertIn("window", rules(issues_of(t, self.furniture)))

    def test_high_window_shelf_green(self):
        """仓库高窗窗台 180，180 高的货架在窗下可读。"""
        t = tmpl("warehouse")
        t["optional"].append({"id": "shelf", "room": "storage",
                              "cell": [7, 4], "rot": 180})
        self.assertNotIn("window", rules(issues_of(t, self.furniture, block("warehouse"))))

    def test_window_green(self):
        self.assertNotIn("window", rules(issues_of(tmpl("house_small"), self.furniture)))


class InteractRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_boxed_in_chest_red(self):
        t = tmpl("house_small")
        t["required"].append({"id": "barrel", "room": "bedroom", "cell": [8, 0], "rot": 0})
        t["required"].append({"id": "barrel", "room": "bedroom", "cell": [7, 1], "rot": 0})
        self.assertIn("interact", rules(issues_of(t, self.furniture)))

    def test_interact_green(self):
        self.assertNotIn("interact", rules(issues_of(tmpl("house_small"), self.furniture)))


class HeightRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_tall_item_in_low_room_red(self):
        t = tmpl("house_small")
        t["required"].append({"id": "weapon_rack", "room": "bedroom",
                              "cell": [9, 0], "rot": 0})
        self.assertIn("height", rules(issues_of(t, self.furniture)))

    def test_height_green(self):
        issues = issues_of(tmpl("house_small"), self.furniture)
        self.assertNotIn("height", rules(issues))


class AnchorRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_forge_outside_anchor_red(self):
        t = tmpl("smithy")
        for ent in t["required"]:
            if ent["id"] == "forge":
                ent["cell"] = [0, 0]
        self.assertIn("anchor", rules(issues_of(t, self.furniture, block("smithy"))))

    def test_anchor_moved_red(self):
        b = block("smithy")
        b["anchors"]["anvil"]["cells"] = [6, 1, 1, 1]
        self.assertIn("anchor", rules(issues_of(tmpl("smithy"), self.furniture, b)))

    def test_anchor_missing_role_red(self):
        t = tmpl("smithy")
        for ent in t["required"]:
            if ent.get("role") == "forge":
                ent.pop("role")
        self.assertIn("anchor", rules(issues_of(t, self.furniture, block("smithy"))))

    def test_anchor_green(self):
        self.assertNotIn("anchor", rules(issues_of(tmpl("smithy"), self.furniture,
                                                   block("smithy"))))


class ExteriorRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_two_floor_without_stair_core_red(self):
        b = block("tavern")
        b["stair_core"] = None
        self.assertIn("exterior", rules(issues_of(tmpl("tavern"), self.furniture, b)))

    def test_wrong_bays_red(self):
        b = block("tavern")
        b["bays"] = 4
        self.assertIn("exterior", rules(issues_of(tmpl("tavern"), self.furniture, b)))

    def test_wrong_door_bay_red(self):
        b = block("tavern")
        b["door_bays"] = [2]
        self.assertIn("exterior", rules(issues_of(tmpl("tavern"), self.furniture, b)))

    def test_wrong_window_bay_red(self):
        b = block("house_small")
        b["window_bays"] = [[0]]
        self.assertIn("exterior", rules(issues_of(tmpl("house_small"), self.furniture, b)))

    def test_wrong_depth_px_red(self):
        b = block("house_small")
        b["depth_px"] = 240
        self.assertIn("exterior", rules(issues_of(tmpl("house_small"), self.furniture, b)))

    def test_wrong_template_id_red(self):
        b = block("house_small")
        b["template"] = "tavern"
        self.assertIn("exterior", rules(issues_of(tmpl("house_small"), self.furniture, b)))

    def test_exterior_green(self):
        self.assertNotIn("exterior", rules(issues_of(tmpl("tavern"), self.furniture,
                                                     block("tavern"))))


# ================================================================ 市政厅专项

class TownHallTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()
        cls.template = L.load_template("town_hall")
        cls.block = block("town_hall")
        cls.layout = L.expand(cls.template, cls.furniture)

    def _placement(self, role=None, item=None, room=None):
        for p in self.layout.placements:
            if role and p.role != role:
                continue
            if item and p.item_id != item:
                continue
            if room and p.room != room:
                continue
            return p
        return None

    def test_green(self):
        issues = L.validate(self.template, self.furniture, self.block)
        self.assertEqual(issues, [], "\n".join(str(i) for i in issues))

    def test_player_bed_against_back_wall(self):
        bed = self._placement(role="player_bed")
        self.assertIsNotNone(bed)
        self.assertEqual(bed.floor, 1)
        self.assertEqual(bed.room, "player_room")
        self.assertEqual(bed.rect, (8, 0, 2, 3))
        self.assertEqual(bed.y, 0, "床必须靠后墙（y=0）")
        room = self.layout.room_by_id(1, "player_room")
        self.assertIsNotNone(room)
        rx, ry, rw, rh = room["rect"]
        self.assertTrue(rx <= bed.x and bed.x + bed.w <= rx + rw)
        self.assertTrue(ry <= bed.y and bed.y + bed.h <= ry + rh)

    def test_player_bed_foot_passage_one_cell(self):
        """床脚留 1 格通道：y=3 的两格可走且无家具。"""
        blocked = L._blocked_map(self.layout)
        for x in (8, 9):
            self.assertNotIn((1, x, 3), blocked)
            self.assertEqual(self.layout.room_at(1, x, 3)["id"], "player_room")

    def test_player_table_under_window(self):
        table = [p for p in self.layout.placements
                 if p.room == "player_room" and p.item_id == "table"]
        self.assertEqual(len(table), 1)
        t = table[0]
        self.assertEqual(t.rect, (10, 4, 2, 1))
        self.assertEqual(t.y, self.layout.depth - 1, "桌必须在临窗一排（前墙）")
        wins = [w for w in self.template["windows"] if w["floor"] == 1]
        covered = set()
        for w in wins:
            covered.update(range(min(w["cells"]), max(w["cells"]) + 1))
        self.assertTrue({10, 11} & covered, "玩家居室窗必须覆盖桌子的开间")

    def test_stair_core_bay_and_rect(self):
        core = self.block["stair_core"]
        self.assertEqual(core["bay"], 1)
        stair = self.template["stairs"][0]
        self.assertEqual(stair["rect"], [4, 0, 2, 3])
        band0 = int(core["bay"] * self.layout.width / self.block["bays"])
        band1 = int((core["bay"] + 1) * self.layout.width / self.block["bays"])
        self.assertTrue(band0 <= stair["rect"][0])
        self.assertTrue(stair["rect"][0] + stair["rect"][2] <= band1)

    def test_stair_room_empty(self):
        for p in self.layout.placements:
            room = self.layout.room_at(p.floor, p.x, p.y)
            if room and room.get("type") == "stair":
                self.assertFalse(p.blocks_walk,
                                 "楼梯间摆了挡路家具：%s @ %r" % (p.item_id, (p.x, p.y)))

    def test_stair_room_furniture_red(self):
        t = copy.deepcopy(self.template)
        t["required"].append({"id": "stool", "room": "stair", "floor": 1,
                              "cell": [6, 0], "rot": 0})
        self.assertIn("stair", rules(L.validate(t, self.furniture, self.block)))

    def test_bed_foot_blocked_red(self):
        t = copy.deepcopy(self.template)
        t["required"].append({"id": "crate", "room": "player_room",
                              "cell": [8, 3], "rot": 0})
        self.assertIn("door", rules(L.validate(t, self.furniture, self.block)))

    def test_player_bed_removed_red(self):
        t = copy.deepcopy(self.template)
        t["required"] = [e for e in t["required"] if e.get("role") != "player_bed"]
        self.assertIn("anchor", rules(L.validate(t, self.furniture, self.block)))

    def test_flues_align_to_both_chimneys(self):
        xs = sorted(float(f["x_cells"]) for f in self.block["flues"])
        self.assertEqual(len(xs), 2)
        cells = sorted(int(f["cell"][0]) for f in self.template["flues"])
        self.assertEqual(cells, [0, 11])
        for x, cell in zip(xs, cells):
            self.assertTrue(cell <= x < cell + 1)

    def test_door_clearance_two_cells(self):
        """玩家居室门（楼梯→居室）两侧各 2 格净空。"""
        blocked = L._blocked_map(self.layout)
        for cell in [(5, 3), (6, 3), (9, 3), (10, 3)]:
            self.assertNotIn((1, cell[0], cell[1]), blocked, cell)


# ================================================================ 平面图冒烟

class RenderTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.furniture = L.load_furniture()

    def test_render_plan_smoke(self):
        from PIL import Image
        with tempfile.TemporaryDirectory() as td:
            p = L.render_plan(L.load_template("town_hall"), self.furniture,
                              os.path.join(td, "town_hall.png"),
                              L.default_block("town_hall"), scale=24)
            self.assertTrue(os.path.isfile(p))
            with Image.open(p) as im:
                self.assertGreater(im.width, 400)
                self.assertGreater(im.height, 300)
                self.assertGreater(os.path.getsize(p), 8000)

    def test_render_sheet_smoke(self):
        with tempfile.TemporaryDirectory() as td:
            paths = []
            for tid in ("house_small", "smithy"):
                paths.append(L.render_plan(L.load_template(tid), self.furniture,
                                           os.path.join(td, tid + ".png"), scale=20))
            sheet = L.render_sheet(paths, os.path.join(td, "sheet.png"), cols=2)
            self.assertTrue(os.path.isfile(sheet))
            self.assertGreater(os.path.getsize(sheet), 8000)


# ================================================================ gridspec interior 块

class GridSpecInteriorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = G.load()

    def _bad(self, mutate):
        d = copy.deepcopy(self.data)
        mutate(d)
        with self.assertRaises(ValueError):
            G.validate(d)

    def test_defaults_have_all_keys(self):
        for tid, b in self.data["interior_defaults"].items():
            for key in ("template", "mode", "bays", "floors", "floor_heights_px",
                        "depth_px", "door_bays", "window_bays", "stair_core",
                        "flues", "anchors"):
                self.assertIn(key, b, "%s 缺 %s" % (tid, key))

    def test_two_floor_without_stair_core_rejected(self):
        def mutate(d):
            d["interior_defaults"]["tavern"]["stair_core"] = None
        self._bad(mutate)

    def test_smithy_without_flues_rejected(self):
        def mutate(d):
            d["interior_defaults"]["smithy"]["flues"] = []
        self._bad(mutate)

    def test_bakery_without_anchors_rejected(self):
        def mutate(d):
            d["interior_defaults"]["bakery"]["anchors"] = {}
        self._bad(mutate)

    def test_unknown_template_rejected(self):
        def mutate(d):
            d["functions"]["tavern"]["interior"]["template"] = "nope"
        self._bad(mutate)

    def test_floor_heights_length_rejected(self):
        def mutate(d):
            d["interior_defaults"]["tavern"]["floor_heights_px"] = [229]
        self._bad(mutate)

    def test_interior_ok(self):
        G.validate(self.data)

    def test_mill_none_has_no_requirements(self):
        spec = G.build("mill", "timber", bays=2, floors=1, data=self.data)
        ib = spec["interior"]
        self.assertEqual(ib["mode"], "none")
        self.assertEqual(ib["template"], "")
        self.assertIsNone(ib["stair_core"])

    def test_build_resolves_defaults(self):
        spec = G.build("tavern", "timber", bays=3, floors=2, data=self.data)
        ib = spec["interior"]
        self.assertEqual(ib["template"], "tavern")
        self.assertEqual(ib["mode"], "cutaway")
        self.assertEqual(ib["floors"], 2)
        self.assertEqual(ib["floor_heights_px"], [229.0, 229.0])
        self.assertEqual(ib["stair_core"]["bay"], 2)
        self.assertEqual(set(ib["anchors"]), {"counter", "barrel_rack"})

    def test_build_non_default_floors_clears_heights(self):
        """非默认层数不静默编造层高：heights 清空并标 height_unresolved。"""
        spec = G.build("tavern", "timber", bays=3, floors=3, data=self.data)
        ib = spec["interior"]
        self.assertEqual(ib["floors"], 3)
        self.assertEqual(ib["floor_heights_px"], [])
        self.assertTrue(ib.get("height_unresolved"))

    def test_legacy_catalog_without_interior_passes(self):
        """旧配方没有 interior 字段时按缺省放行。"""
        d = copy.deepcopy(self.data)
        d.pop("interior_defaults", None)
        for f in d["functions"].values():
            f.pop("interior", None)
        G.validate(d)          # 不抛
        spec = G.build("tavern", "timber", bays=3, floors=2, data=d)
        self.assertEqual(spec["interior"]["mode"], "none")

    def test_signature_not_affected(self):
        a = G.build("tavern", "rubble", 3, 2, data=self.data)
        b = G.build("tavern", "rubble", 3, 2, data=self.data)
        self.assertEqual(a["signature"], b["signature"])
        self.assertIn("interior", a)


if __name__ == "__main__":
    unittest.main()
