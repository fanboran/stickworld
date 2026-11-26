#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""把 Blender 烘焙工作区里的建筑卡同步进随包资产目录（纯机械拷贝，列出新增 / 变更）。

用法（仓库根下执行）：
  python tools/dev/sync_baked_cards.py            # 全量同步 png + cards.json
  python tools/dev/sync_baked_cards.py --dry      # 只列会动哪些文件，不拷
  python tools/dev/sync_baked_cards.py --only shell_     # 只同步文件名以 shell_ 开头的卡

源  stick-world/temp/proto25d/cards/        blender_proto.py 的产物（albedo / _glow / _night 三张）
目标 stick-world/modules/hd2d/assets/tex/proto25d/cards/ 与 .../proto25d/cards.json

约定：
  - 按文件内容（sha1）判「新增 / 变更 / 未变」，只拷新增与变更；目标里有而源里没有的不删。
  - cards.json 是烘焙脚本合并写回的**全量清单**，始终同步；`--only` 只约束 png。
  - 只重烘了一类卡时用 `--only`，免得工作区里过期的其他卡把入库版本盖回去。

为什么是工装：回写以前靠手敲拷贝命令（见 docs/技术/架构/建筑管线/HD-2D街景系统.md §三），
容易拷错层级或漏 glow / night；这里只认两个固定路径，弱代理照跑即可。
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
SRC = REPO / "stick-world" / "temp" / "proto25d" / "cards"
DST = REPO / "stick-world" / "modules" / "hd2d" / "assets" / "tex" / "proto25d" / "cards"
DST_JSON = DST.parent / "cards.json"


def _digest(path: Path) -> str:
    return hashlib.sha1(path.read_bytes()).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser(description="同步烘焙工作区的建筑卡进随包资产目录")
    ap.add_argument("--dry", action="store_true", help="只列出会动的文件，不拷贝")
    ap.add_argument("--only", default="", help="只同步文件名以该前缀开头的 png")
    args = ap.parse_args()

    if not SRC.is_dir():
        print("[SYNC] FAIL 找不到烘焙工作区 %s（先跑 blender_proto.py）" % SRC)
        return 1
    DST.mkdir(parents=True, exist_ok=True)

    pngs = sorted(p for p in SRC.glob("*.png") if p.name.startswith(args.only))
    added: list[str] = []
    changed: list[str] = []
    same = 0
    for src in pngs:
        dst = DST / src.name
        if not dst.exists():
            added.append(src.name)
        elif _digest(src) == _digest(dst):
            same += 1
        else:
            changed.append(src.name)
    json_state = "未变"
    if not DST_JSON.exists():
        json_state = "新增"
    elif (SRC.parent / "cards.json").exists() and _digest(SRC.parent / "cards.json") != _digest(DST_JSON):
        json_state = "变更"

    print("[SYNC] 源 %d 张（前缀 %r）→ 新增 %d / 变更 %d / 未变 %d；cards.json %s"
          % (len(pngs), args.only, len(added), len(changed), same, json_state))
    for name in added:
        print("[SYNC]   + %s" % name)
    for name in changed:
        print("[SYNC]   ~ %s" % name)
    if args.dry:
        print("[SYNC] --dry：未拷贝")
        return 0
    for name in added + changed:
        shutil.copy2(SRC / name, DST / name)
    src_json = SRC.parent / "cards.json"
    if src_json.exists():
        shutil.copy2(src_json, DST_JSON)
    print("[SYNC] 完成 → %s" % DST)
    return 0


if __name__ == "__main__":
    sys.exit(main())
