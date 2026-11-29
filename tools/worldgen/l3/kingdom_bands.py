"""王国色带：政权色块按「同一王国同色族」分配（创始人 2026-11-30 定）。

现行政权色的口径落在 state_recolor.py（只重排颜色）：任何生成器（V2 `state_build_v2.py` 注入后、
旧 R7 `state_expand_lite.py`）跑完都须经它落到现行颜色。本模块是这条口径的唯一真相源，管三件事：

  - **政权归王国**：照运行时 `map_style_kingdoms.gd::kingdom_of_state` 的同一条链——政权 `capital`
    （`settlement_city_NNN`）→ `l3_city.json` 的 `tiles` 里 `label == N` 的条目的 `region` →
    `modules/world_map/data/kingdoms.json` 里 `regions` 含该区域的王国。没有地块的王国（如清源议会）
    与都城落在外面的政权都归「无归属」（组号 0，不限带）。
  - **王国色相中心**：取王国 `primary` 的 OKLCH 色相（近白的主色没有可辨色相，改用 `secondary`），
    映射到候选色环的色相序号（`palette.build_candidates` 的序：offset + 360·i/n）。地图上相邻的王国
    中心至少隔 `min_sep` 个色相槽，邻接多的王国先占位；放不下时取间隔最大的，再按离意向色相近的。
  - **色带**：中心 ± 1 共 3 个色相。分配本身仍交给 `palette.assign_colors` 的
    `state_culture` / `culture_band`（带外候选记罚，ΔE 冲突时仍可越带——相邻国可区分是硬底线）。

设计出处：19 号 / 20 号文 palette 表——王国主辅色的用途是旗帜、政权色块、服饰。
"""

import math

import palette

# 近白 / 近灰的主色（三通道极差小于它）没有可辨色相，改用辅色定色相
_NEUTRAL_SPREAD = 0x18


def srgb_to_oklch_hue(hex_color: str) -> float:
    """`#RRGGBB` → OKLCH 色相角（度，0~360）。正向变换用 Björn Ottorsson 的参考矩阵
    （线性 sRGB → LMS → 立方根 → OKLab），与 palette.oklab_to_rgb 的逆向互为往返。"""
    h = hex_color.lstrip("#")
    rgb = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    l = 0.4122214708 * lin[0] + 0.5363325363 * lin[1] + 0.0514459929 * lin[2]
    m = 0.2119034982 * lin[0] + 0.6806995451 * lin[1] + 0.1073969566 * lin[2]
    s = 0.0883024619 * lin[0] + 0.2817178376 * lin[1] + 0.6299787005 * lin[2]
    l_ = l ** (1.0 / 3.0)
    m_ = m ** (1.0 / 3.0)
    s_ = s ** (1.0 / 3.0)
    a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
    b = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    return math.degrees(math.atan2(b, a)) % 360.0


def kingdom_of_states(city_json, kingdoms):
    """`{state_id: kingdom_id | None}`——归属链见模块头注。

    city_json = l3_city.json 整份（要 `tiles` 的 region 与 `states` 的 capital）。"""
    region_of_city = {int(t["label"]): int(t.get("region", 0))
                      for t in city_json.get("tiles", [])}
    region_to_kingdom = {}
    for kd in kingdoms:
        for r in kd.get("regions", []):
            region_to_kingdom[int(r)] = kd["id"]
    out = {}
    for sid, st in city_json.get("states", {}).items():
        cap = str(st.get("capital", ""))
        tail = cap.rsplit("_", 1)[-1]
        n = int(tail) if tail.isdigit() else -1
        out[sid] = region_to_kingdom.get(region_of_city.get(n, 0))
    return out


def group_index(kingdoms):
    """王国 id → 组号（按表序 1..N；0 留给无归属）。"""
    return {kd["id"]: i + 1 for i, kd in enumerate(kingdoms)}


def kingdom_adjacency(neighbors, state_kingdom):
    """`{kingdom_id: {相邻王国 id}}`——两个王国有任意一对相邻政权即相邻。"""
    adj = {}
    for sid, ns in neighbors.items():
        ka = state_kingdom.get(sid)
        if not ka:
            continue
        for nb in ns:
            kb = state_kingdom.get(nb)
            if kb and kb != ka:
                adj.setdefault(ka, set()).add(kb)
                adj.setdefault(kb, set()).add(ka)
    return adj


def _ring_dist(a, b, n):
    d = abs(a - b) % n
    return min(d, n - d)


def hue_centers(kingdoms, kingdom_adj, n_hue, hue_offset_deg=0.0, min_sep=2):
    """`{kingdom_id: 色相序号}`。

    邻接多的王国先占位；每个王国在候选槽里取：(与已占位的邻接王国都相隔 ≥ min_sep 的槽优先) →
    (间隔大的优先) → (离自己意向色相近的优先)。"""
    want = {}
    for kd in kingdoms:
        ch = [int(kd["primary"][i:i + 2], 16) for i in (1, 3, 5)]
        src = kd["secondary"] if max(ch) - min(ch) < _NEUTRAL_SPREAD else kd["primary"]
        want[kd["id"]] = srgb_to_oklch_hue(src)
    centers = {}
    ids = [kd["id"] for kd in kingdoms]
    for kid in sorted(ids, key=lambda k: (-len(kingdom_adj.get(k, ())), k)):
        placed = [centers[nb] for nb in kingdom_adj.get(kid, ()) if nb in centers]
        best = None
        for hi in range(n_hue):
            hue_deg = (hue_offset_deg + 360.0 * hi / n_hue) % 360.0
            d = abs(hue_deg - want[kid])
            gap = min([_ring_dist(hi, p, n_hue) for p in placed], default=n_hue)
            key = (0 if gap >= min_sep else 1, -min(gap, min_sep), min(d, 360.0 - d))
            if best is None or key < best[0]:
                best = (key, hi)
        centers[kid] = best[1]
    return centers


def build(city_json, neighbors, kingdoms, spec):
    """→ `(state_group, group_band, centers)`，直接喂 `palette.assign_from_tiles`。

    state_group：`{sid: 组号}`；group_band：`{组号: {色相序号…}}`（0 → None）。"""
    state_kingdom = kingdom_of_states(city_json, kingdoms)
    adj = kingdom_adjacency(neighbors, state_kingdom)
    n_hue = int(spec.get("hue_count", 16))
    centers = hue_centers(kingdoms, adj, n_hue, float(spec.get("hue_offset_deg", 0.0)))
    index = group_index(kingdoms)
    state_group = {sid: (index[k] if k else 0) for sid, k in state_kingdom.items()}
    group_band = {0: None}
    for kid, c in centers.items():
        group_band[index[kid]] = {(c - 1) % n_hue, c, (c + 1) % n_hue}
    return state_group, group_band, centers


def for_city_json(city_json, tiles, label_to_sid, spec, kingdoms_path):
    """`build` 的入口封装：自己算城块邻接、自己读 kingdoms.json。两个生成端都调它。"""
    import json
    with open(kingdoms_path, encoding="utf-8") as f:
        kingdoms = json.load(f)["kingdoms"]
    neighbors = palette.label_adjacency(tiles, label_to_sid)
    return build(city_json, neighbors, kingdoms, spec)
