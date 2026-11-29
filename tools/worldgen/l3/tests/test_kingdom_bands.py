# -*- coding: utf-8 -*-
"""王国色带的单测。

两类用例：
  - SyntheticTests：不依赖真实数据，用最小构造守归属链与「相邻王国错开」规则；
  - RealDataTests：读真实战略图数据（子模块已检出的工位都能跑；没检出则整类跳过），守现行数据的
    零冲突与带内占比。

跑法（工位根）：python -m unittest discover -s tools/worldgen/l3/tests
变异自检（验完改回）：`kingdom_bands.hue_centers` 的 min_sep 改成 0 → 真实数据的错开那条必红；
把 `palette.assign_from_tiles` 里的分组透传去掉 → 带内占比那条必红（无带分配只有约三成在带内）。"""
import json
import os
import sys
import unittest

L3 = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, L3)

import kingdom_bands  # noqa: E402
import palette  # noqa: E402

GAME_CFG = os.path.normpath(os.path.join(
    L3, "..", "..", "..", "stick-world", "config", "strategic_map"))
KINGDOMS_PATH = os.path.normpath(os.path.join(
    L3, "..", "..", "..", "stick-world", "modules", "world_map", "data", "kingdoms.json"))
PARAMS_PATH = os.path.join(L3, "state_params.json")
HAS_DATA = all(os.path.isfile(p) for p in (
    os.path.join(GAME_CFG, "l3_city.json"),
    os.path.join(GAME_CFG, "political_data.json"),
    KINGDOMS_PATH))


def _load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def _hex(rgb):
    return "#%02X%02X%02X" % tuple(rgb)


class HueTests(unittest.TestCase):
    def test_round_trip_through_palette(self):
        # 正向（本模块）与 palette.oklab_to_rgb（逆向）互为往返：色相回得来（量化到 8 位，容差 2°）
        for hue in (0.0, 37.0, 128.5, 200.0, 311.0):
            lab = palette.oklch_to_oklab(0.7, 0.09, hue)
            back = kingdom_bands.srgb_to_oklch_hue(_hex(palette.oklab_to_rgb(*lab)))
            d = abs(back - hue) % 360.0
            self.assertLess(min(d, 360.0 - d), 2.0, (hue, back))


class SyntheticTests(unittest.TestCase):
    """不依赖真实数据。"""

    RED, ORANGE = "#D1342B", "#F2A23A"

    def _kd(self, kid, regions, primary):
        return {"id": kid, "regions": regions, "primary": primary, "secondary": "#5C7A99"}

    def test_kingdom_of_states_chain(self):
        # 都城 → 城市地块的 region → 王国；区域没人认领 / 没有都城 → 无归属
        city = {"tiles": [{"label": 1, "region": 8}, {"label": 2, "region": 8},
                          {"label": 3, "region": 4}, {"label": 4, "region": 99}],
                "states": {"s_a": {"capital": "settlement_city_001"},
                           "s_b": {"capital": "settlement_city_003"},
                           "s_c": {"capital": "settlement_city_004"},
                           "s_d": {"capital": ""}}}
        kingdoms = [self._kd("flame", [8], self.RED), self._kd("green", [4, 5], "#1E7F5A")]
        self.assertEqual(kingdom_bands.kingdom_of_states(city, kingdoms),
                         {"s_a": "flame", "s_b": "green", "s_c": None, "s_d": None})

    def test_adjacent_kingdoms_get_separated_hues(self):
        # 两个相邻、主色色相几乎一样的王国不能挤进同一族色；不相邻的王国只看自己的主色
        kingdoms = [self._kd("a", [1], self.RED), self._kd("b", [2], "#E04438"),
                    self._kd("c", [3], "#2B66C4")]
        centers = kingdom_bands.hue_centers(kingdoms, {"a": {"b"}, "b": {"a"}}, 20, 10.0, min_sep=2)
        self.assertGreaterEqual(kingdom_bands._ring_dist(centers["a"], centers["b"], 20), 2)
        alone = kingdom_bands.hue_centers(kingdoms, {}, 20, 10.0, min_sep=2)
        self.assertEqual(centers["c"], alone["c"])

    def test_neutral_primary_falls_back_to_secondary(self):
        # 近白的主色没有可辨色相：与「主色就是那个辅色」的王国拿到同一个中心
        white = [self._kd("w", [1], "#EEF3F8")]
        steel = [self._kd("s", [1], "#5C7A99")]
        self.assertEqual(kingdom_bands.hue_centers(white, {}, 20, 10.0)["w"],
                         kingdom_bands.hue_centers(steel, {}, 20, 10.0)["s"])

    def test_build_shapes(self):
        kingdoms = [self._kd("a", [1], self.RED), self._kd("b", [2], "#2B66C4")]
        city = {"tiles": [{"label": 1, "region": 1}, {"label": 2, "region": 2}],
                "states": {"s_a": {"capital": "settlement_city_001"},
                           "s_b": {"capital": "settlement_city_002"},
                           "s_x": {"capital": ""}}}
        group, band, centers = kingdom_bands.build(city, {}, kingdoms, {"hue_count": 20, "hue_offset_deg": 10.0})
        self.assertEqual(group, {"s_a": 1, "s_b": 2, "s_x": 0})
        self.assertIsNone(band[0])
        for gid in (1, 2):
            self.assertEqual(band[gid], {(centers[kingdoms[gid - 1]["id"]] - 1) % 20,
                                         centers[kingdoms[gid - 1]["id"]],
                                         (centers[kingdoms[gid - 1]["id"]] + 1) % 20})


@unittest.skipUnless(HAS_DATA, "战略图子模块未检出")
class RealDataTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.city = _load(os.path.join(GAME_CFG, "l3_city.json"))
        cls.pdata = _load(os.path.join(GAME_CFG, "political_data.json"))
        cls.kingdoms = _load(KINGDOMS_PATH)["kingdoms"]
        cls.spec = _load(PARAMS_PATH)["colors"]
        cls.label_to_sid = {int(k.split("_")[-1]): v for k, v in cls.pdata["city_owners"].items()}
        cls.sizes = {sid: int(cls.city["states"][sid].get("n_cities", 0))
                     for sid in cls.city["states"]}
        cls.nbrs = palette.label_adjacency(cls.city["tiles"], cls.label_to_sid)
        cls.group, cls.band, cls.centers = kingdom_bands.build(
            cls.city, cls.nbrs, cls.kingdoms, cls.spec)

    def test_every_state_has_a_kingdom(self):
        # 十三个区域都有王国认领：没有无归属的政权；没有地块的王国（source_council）一个政权都没有
        self.assertTrue(all(g > 0 for g in self.group.values()))
        index = kingdom_bands.group_index(self.kingdoms)
        counts = {kid: 0 for kid in index}
        for g in self.group.values():
            counts[self.kingdoms[g - 1]["id"]] += 1
        self.assertEqual(counts["source_council"], 0)
        self.assertEqual(max(counts, key=counts.get), "polar_tribes")

    def test_adjacent_kingdoms_separated(self):
        n_hue = int(self.spec["hue_count"])
        adj = kingdom_bands.kingdom_adjacency(
            self.nbrs, kingdom_bands.kingdom_of_states(self.city, self.kingdoms))
        self.assertTrue(adj, "真实数据上应有相邻王国")
        for kid, others in adj.items():
            for nb in others:
                self.assertGreaterEqual(
                    kingdom_bands._ring_dist(self.centers[kid], self.centers[nb], n_hue), 2, (kid, nb))

    def test_assignment_no_conflict_and_mostly_in_band(self):
        cands = palette.build_candidates(self.spec)
        min_de = float(self.spec["min_delta_e"])
        assigned, conflicts = palette.assign_from_tiles(
            cands, self.city["tiles"], self.label_to_sid, self.sizes, min_de,
            self.group, self.band)
        self.assertEqual(conflicts, [])
        in_band = sum(1 for sid, a in assigned.items()
                      if self.group[sid] and a["hue"] in self.band[self.group[sid]])
        self.assertGreaterEqual(in_band, int(len(assigned) * 0.93))

    def test_no_band_is_bitwise_unchanged(self):
        # 不传分组 = 原来的无带分配，逐位不变
        cands = palette.build_candidates(self.spec)
        min_de = float(self.spec["min_delta_e"])
        a1, _ = palette.assign_from_tiles(
            cands, self.city["tiles"], self.label_to_sid, self.sizes, min_de)
        order = sorted(self.sizes.keys(), key=lambda s: (-self.sizes.get(s, 0), s))
        a2, _ = palette.assign_colors(cands, order, self.nbrs, min_de)
        self.assertEqual({s: a1[s]["rgb"] for s in a1}, {s: a2[s]["rgb"] for s in a2})


if __name__ == "__main__":
    unittest.main()
