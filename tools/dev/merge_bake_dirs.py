#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""merge_bake_dirs.py —— 并行烘卡的收尾合并（纯 Python，工装）。

背景：`blender_proto.py` 每跑完一批都会「读工作区 cards.json → 合并本批 → 写回」。
多个 Blender 进程同时写同一个工作区会互相覆盖清单；所以并行烘时用 `BAKE_OUT_DIR`
把每个进程的产物分到独立目录，收尾用本脚本合回：

    python tools/dev/merge_bake_dirs.py <并行目录1> [<并行目录2> ...]

做两件事（幂等，可重复跑）：
1. 把每个目录 `cards/*.png`（含 `_glow` / `_night`）拷进
   `stick-world/temp/proto25d/cards/`（同名覆盖，内容相同也照拷——数量小）；
2. 合并清单：以工作区 `stick-world/temp/proto25d/cards.json` 为底（没有就从随包镜像
   `cards/cards.json` + `composed/cards.json` 拼一份），按卡名覆盖各并行目录的同名条目；
   原有序保序，新条目追加。最后写回工作区清单（格式与 blender_proto 同款 indent=1）。

为什么是工装：全量重烘 170+ 张卡串行要一小时以上；分进程并行后清单合并是纯机械活，
不该让每个烘卡批次手写一遍（AGENTS「工位按 AI 的最优操作方式改造」）。
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
WORK = REPO / "stick-world" / "temp" / "proto25d"
WORK_CARDS = WORK / "cards"
WORK_JSON = WORK / "cards.json"
MIRROR = REPO / "stick-world" / "modules" / "hd2d" / "assets" / "tex" / "proto25d"


def _load_manifest(path: Path) -> list:
    if not path.is_file():
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as e:
        print("[merge] ! 清单解析失败 %s（%s）" % (path, e))
        return []
    return data if isinstance(data, list) else []


def _base_manifest() -> list:
    """工作区清单为底；没有就用随包镜像两份拼一份（与 src 合并口径相同）。"""
    data = _load_manifest(WORK_JSON)
    if data:
        return data
    data = _load_manifest(MIRROR / "cards" / "cards.json") + \
        _load_manifest(MIRROR / "composed" / "cards.json")
    return data


def main() -> int:
    ap = argparse.ArgumentParser(description="把 BAKE_OUT_DIR 并行烘焙目录合回工作区")
    ap.add_argument("dirs", nargs="+", help="并行烘焙的输出根（含 cards/ 与 cards.json）")
    ap.add_argument("--dry", action="store_true", help="只统计，不拷不写")
    a = ap.parse_args()

    WORK_CARDS.mkdir(parents=True, exist_ok=True)
    base = _base_manifest()
    order = [str(e.get("card")) for e in base]
    index = dict((str(e.get("card")), i) for i, e in enumerate(base))
    copied = 0
    added = 0
    replaced = 0

    for d in a.dirs:
        root = Path(d).resolve()
        cards = root / "cards"
        if not cards.is_dir():
            print("[merge] ! 跳过（没有 cards/）：%s" % root)
            continue
        for p in sorted(cards.glob("*.png")):
            if not a.dry:
                shutil.copy2(p, WORK_CARDS / p.name)
            copied += 1
        for e in _load_manifest(root / "cards.json"):
            card = str(e.get("card", ""))
            if not card:
                continue
            if card in index:
                base[index[card]] = e
                replaced += 1
            else:
                index[card] = len(base)
                order.append(card)
                base.append(e)
                added += 1
        print("[merge] %s → png %d 张" % (root, len(list(cards.glob('*.png')))))

    if not a.dry:
        text = json.dumps(base, ensure_ascii=False, indent=1) + "\n"
        WORK_JSON.write_text(text, encoding="utf-8")
    print("[merge] png %d 张 / 清单 %d 条（换 %d、增 %d）→ %s"
          % (copied, len(base), replaced, added, WORK_JSON))
    print("[MERGE_OK]" if not a.dry else "[MERGE_DRY]")
    return 0


if __name__ == "__main__":
    sys.exit(main())
