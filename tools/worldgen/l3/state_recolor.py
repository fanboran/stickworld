"""政权配色重排（只改颜色不动领土）。

现行口径：**政权色块按同一王国同色族**（创始人 2026-11-30 定）——政权按都城所在地块归王国，
每个王国一个色相中心（取王国主色的色相，地图上相邻的王国错开），政权在王国的色带内按明度档区分；
相邻国 OKLab ΔE ≥ 阈值的底线不变（为区分邻国才越带）。分组与色带见 `kingdom_bands.py`。

候选色与贪心分配在 `palette.py`（含城块共享边邻接提取），与生成器走同一套函数：
  - 只调色不重跑领土：跑本工具（秒级，只改 color 字段 + 刷 bin）
  - 任何生成器跑完（V2 `state_build_v2.py` 注入后、旧 R7 `state_expand_lite.py`）都再跑一次本工具——
    现行颜色以本工具的输出为准

产物（就地 patch，保留其余字段）：
  - config/strategic_map/l3_city.json          states[sid].color（政治图运行时 LUT 真相源）
  - config/strategic_map/political_data.json   states[sid].color + meta.color_source
  - config/strategic_map/l2_packs/*/l2_world.json  states[sid].color（L2 政权表同源）
  - config/strategic_map/l1_world.json         states[].color（出生城邦表；编号对不上就不动这个文件）
  - config/strategic_map/l1_province_politics.json  provinces[*].color（L1 省份政治侧表，与政权表三方对齐）
  - output/<preview>.png                       2048 预览（ID mask 新 LUT 上色，验收用）

改完必须刷 bin + import（同仓库约定）：
  godot --headless --path stick-world --script res://tools/worldgen/l_world_bake.gd
  godot --headless --path stick-world --import

用法：
  python state_recolor.py [--dry-run] [--no-preview] [--no-band]
    --no-band  不按王国分组（旧的无带结果，留作对照）
"""

import argparse
import glob
import json
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import kingdom_bands  # noqa: E402  （同目录模块，脚本方式运行时 sys.path 首项即 HERE）
import palette  # noqa: E402

OUTPUT_DIR = os.path.join(os.path.dirname(HERE), "output")
GAME_CFG = os.path.normpath(os.path.join(
    HERE, "..", "..", "..", "stick-world", "config", "strategic_map"))
KINGDOMS_PATH = os.path.normpath(os.path.join(
    HERE, "..", "..", "..", "stick-world", "modules", "world_map", "data", "kingdoms.json"))
PARAMS_PATH = os.path.join(HERE, "state_params.json")
PREVIEW_NAME = "palette_v4_kingdom_preview_2048.png"

# ID mask 保留码与运行时 PoliticalLut 同源
OCEAN_RGB = (30, 55, 95)
CODE_FREE, CODE_LAKE, CODE_NEIGHBOR = 253, 254, 255
FREE_RGB = (110, 110, 110)
LAKE_RGB = (72, 116, 158)
NEIGHBOR_RGB = (115, 115, 115)


def sid_of_label(label):
    return "settlement_city_%03d" % int(label)


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def dump_json(path, data):
    # 原样保留每个文件自己的版式：视图包（l3_city / l2_packs）是 V2 写的单行紧凑 JSON，政权表与
    # L1 是缩进 1；不按一种版式整份重写（否则一个颜色字段的改动会变成上千万行的假差异）。
    # 行尾一律 LF（子模块 .gitattributes：*.json text eol=lf），中文不转义。
    with open(path, "rb") as f:
        compact = b"\n" not in f.read(4096)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        if compact:
            json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
        else:
            json.dump(data, f, ensure_ascii=False, indent=1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true", help="只算不写")
    ap.add_argument("--no-preview", action="store_true", help="不输出预览大图")
    ap.add_argument("--no-band", action="store_true",
                    help="不按王国分组（旧的无带结果，留作对照）")
    args = ap.parse_args()

    params = load_json(PARAMS_PATH)
    spec = params["colors"]
    min_de = float(spec.get("min_delta_e", 0.105))

    city_path = os.path.join(GAME_CFG, "l3_city.json")
    pdata_path = os.path.join(GAME_CFG, "political_data.json")
    city_json = load_json(city_path)
    pdata = load_json(pdata_path)
    states = city_json["states"]

    label_to_sid = {int(k.split("_")[-1]): v
                    for k, v in pdata["city_owners"].items()}
    sizes = {sid: int(states[sid].get("n_cities", 0)) for sid in states}
    candidates = palette.build_candidates(spec)
    print("候选色 %d（%d 色相 × %d 明度档），政权 %d" % (
        len(candidates), int(spec["hue_count"]), len(spec["tiers"]), len(states)))

    # 王国同色族：分组与色带（kingdom_bands.py 唯一真相源）
    state_group = group_band = centers = None
    kingdoms = None
    if not args.no_band:
        kingdoms = load_json(KINGDOMS_PATH)["kingdoms"]
        state_group, group_band, centers = kingdom_bands.build(
            city_json, palette.label_adjacency(city_json["tiles"], label_to_sid),
            kingdoms, spec)

    assigned, conflicts = palette.assign_from_tiles(
        candidates, city_json["tiles"], label_to_sid, sizes, min_de,
        state_group=state_group, group_band=group_band)
    colors = {sid: tuple(assigned[sid]["rgb"]) for sid in assigned}

    # 指标：相邻对最小色差（功能底线 = 相邻国可区分）
    nbrs = palette.label_adjacency(city_json["tiles"], label_to_sid)
    des = []
    in_band = 0
    for sid, ns in nbrs.items():
        for nb in ns:
            if sid < nb and sid in assigned and nb in assigned:
                des.append(palette.delta_e(assigned[sid]["lab"], assigned[nb]["lab"]))
    if state_group is not None:
        for sid, a in assigned.items():
            g = state_group.get(sid, 0)
            if g and a["hue"] in group_band[g]:
                in_band += 1
        print("王国同色族：带内 %d / %d（越带只为区分邻国）" % (in_band, len(assigned)))
    if des:
        print("相邻国 ΔE：min=%.3f p05=%.3f median=%.3f（阈值 %.3f）= 冲突 %d 对" % (
            min(des), float(np.percentile(des, 5)), float(np.median(des)),
            min_de, len(conflicts)))
    used_cand = {(assigned[s]["hue"], assigned[s]["tier"]) for s in assigned}
    print("用色 %d / 候选 %d（复用 %d）" % (
        len(used_cand), len(candidates), len(assigned) - len(used_cand)))
    if conflicts:
        print("  [warn] 未达阈值的相邻对（前 10）：%s" % conflicts[:10])

    # 分组明细：每个王国的中心色相、政权数、带内数
    if state_group is not None:
        index = kingdom_bands.group_index(kingdoms)
        n_by = {}
        in_by = {}
        for sid, a in assigned.items():
            g = state_group.get(sid, 0)
            if not g:
                continue
            n_by[g] = n_by.get(g, 0) + 1
            if a["hue"] in group_band[g]:
                in_by[g] = in_by.get(g, 0) + 1
        for kd in kingdoms:
            g = index[kd["id"]]
            print("  %-14s 中心 hue%-2d 色带 %s | 政权 %3d 带内 %3d" % (
                kd["id"], centers[kd["id"]], sorted(group_band[g]),
                n_by.get(g, 0), in_by.get(g, 0)))
        n_free = sum(1 for g in state_group.values() if not g)
        if n_free:
            print("  （无归属政权 %d 个，不限带）" % n_free)

    # 采样打印（大国在前）
    for sid in sorted(states, key=lambda s: (-sizes.get(s, 0), s))[:6]:
        c = assigned[sid]
        print("  %-22s 城%3d  hue%-3d L%.2f → RGB%s" % (
            sid, sizes[sid], c["hue"], c["L"], colors[sid]))

    if args.dry_run:
        print("--dry-run：不写文件")
        return

    # ---- 回写：l3_city.json / political_data.json ----
    for sid, rgb in colors.items():
        states[sid]["color"] = list(rgb)
        if sid in pdata["states"]:
            pdata["states"][sid]["color"] = list(rgb)
    if state_group is not None:
        pdata["meta"]["color_source"] = (
            "OKLCH 感知均匀色轮派生 + 王国同色族（政权按都城所在地块归王国，王国色相中心取主色色相、"
            "相邻王国错开，带外候选记罚；贪心图着色保证相邻国 OKLab ΔE ≥ %.3f；"
            "工具 state_recolor.py / palette.py / kingdom_bands.py）" % min_de)
        pdata["meta"]["color_palette_version"] = "v4-oklch-%dx%d-kingdom" % (
            int(spec["hue_count"]), len(spec["tiers"]))
    else:
        pdata["meta"]["color_source"] = (
            "OKLCH 感知均匀色轮派生（观感返工第三批 C23：%d 色相 × %d 明度档等彩度候选，"
            "贪心图着色保证相邻国 OKLab ΔE ≥ %.3f，工具 state_recolor.py / palette.py）"
            % (int(spec["hue_count"]), len(spec["tiers"]), min_de))
        pdata["meta"]["color_palette_version"] = "v3-oklch-%dx%d" % (
            int(spec["hue_count"]), len(spec["tiers"]))
    dump_json(city_path, city_json)
    dump_json(pdata_path, pdata)

    # ---- 回写：L2 全量 pack ----
    n_pack = 0
    for pack_dir in sorted(glob.glob(os.path.join(GAME_CFG, "l2_packs", "*"))):
        p = os.path.join(pack_dir, "l2_world.json")
        if not os.path.isfile(p):
            continue
        d = load_json(p)
        st = d.get("states")
        if not isinstance(st, dict):
            continue
        touched = False
        for sid in st:
            if sid in colors:
                st[sid]["color"] = list(colors[sid])
                touched = True
        if touched:
            dump_json(p, d)
            n_pack += 1
    print("已回写 L2 pack %d 份" % n_pack)

    # ---- 回写：出生 L1（按 state_id 对齐；V2 政权表与出生城邦表编号不同，对不上就不动这个文件）----
    l1_path = os.path.join(GAME_CFG, "l1_world.json")
    l1 = load_json(l1_path)
    n_l1 = 0
    for st in l1.get("states", []):
        sid = st.get("state_id", "")
        if sid in colors:
            st["color"] = list(colors[sid])
            n_l1 += 1
    if n_l1:
        dump_json(l1_path, l1)
    print("已回写出生 L1 城邦色 %d 条" % n_l1)

    # ---- 回写：L1 省份政治侧表（state_id ↔ lut_index ↔ color 三方对齐，test_province_politics 守着）----
    pp_path = os.path.join(GAME_CFG, "l1_province_politics.json")
    n_pp = 0
    if os.path.isfile(pp_path):
        pp = load_json(pp_path)
        provs = pp.get("provinces", {})
        if isinstance(provs, dict):
            for pr in provs.values():
                sid = str(pr.get("state_id", ""))
                if sid in colors:
                    pr["color"] = list(colors[sid])
                    n_pp += 1
        if n_pp:
            dump_json(pp_path, pp)
    print("已回写 L1 省份政治侧表 %d 省" % n_pp)

    # ---- 预览大图（ID mask × 新 LUT，2048）----
    if not args.no_preview:
        mask_path = os.path.join(GAME_CFG, "l3_political_id_8192.png")
        mask = Image.open(mask_path).convert("L")
        lut = np.zeros((256, 3), dtype=np.uint8)
        lut[0] = OCEAN_RGB
        lut[CODE_FREE] = FREE_RGB
        lut[CODE_LAKE] = LAKE_RGB
        lut[CODE_NEIGHBOR] = NEIGHBOR_RGB
        for sid, rgb in colors.items():
            idx = int(states[sid].get("lut_index", 0))
            if 0 < idx < 256:
                lut[idx] = rgb
        arr = np.asarray(mask)
        rgb = lut[arr]
        out = Image.fromarray(rgb).resize((2048, 2048), Image.NEAREST)
        prev = os.path.join(
            OUTPUT_DIR, PREVIEW_NAME if state_group is not None
            else "palette_v3_preview_2048.png")
        out.save(prev)
        print("预览 → %s" % prev)


if __name__ == "__main__":
    main()
