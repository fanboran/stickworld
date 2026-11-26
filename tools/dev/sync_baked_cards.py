#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""把 Blender 烘焙工作区里的建筑卡同步进随包资产目录（纯机械拷贝，列出新增 / 变更）。

用法（仓库根下执行）：
  python tools/dev/sync_baked_cards.py                  # 全量同步 png + cards.json
  python tools/dev/sync_baked_cards.py --dry            # 只列会动哪些文件，不拷
  python tools/dev/sync_baked_cards.py --only shell_    # 只同步文件名以 shell_ 开头的卡
  python tools/dev/sync_baked_cards.py --only shell_ --prune shell_   # 并清掉源里已没有的旧 shell_ 卡

源  stick-world/temp/proto25d/cards/        blender_proto.py 的产物（albedo / _glow / _night 三张）
目标 stick-world/modules/hd2d/assets/tex/proto25d/cards/ 与 .../proto25d/cards.json

约定：
  - 按文件内容（sha1）判「新增 / 变更 / 未变」，只拷新增与变更。
  - cards.json 是烘焙脚本合并写回的**全量清单**（旧条目保留），始终同步；`--only` 只约束 png。
  - 只重烘了一类卡时用 `--only`，免得工作区里过期的其他卡把入库版本盖回去。
  - 不带 `--prune` 时目标里有而源里没有的不动；带了就删掉该前缀下的这类 png、.import 与清单条目。

为什么是工装：回写以前靠手敲拷贝命令（见 docs/技术/架构/建筑管线/HD-2D街景系统.md §三），
容易拷错层级或漏 glow / night；这里只认两个固定路径，弱代理照跑即可。
"""
from __future__ import annotations

import argparse
import hashlib
import json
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
    ap.add_argument("--prune", default="", help="删掉目标里该前缀下、源里已不存在的 png 及其 cards.json 条目")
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
    # --prune：换档位后旧卡在源里没了（烘焙脚本的 cards.json 是合并写回，旧条目会留着）
    pruned = [p.name for p in sorted(DST.glob("*.png"))
              if p.name.startswith(args.prune) and not (SRC / p.name).exists()]
    json_state = "未变"
    if not DST_JSON.exists():
        json_state = "新增"
    elif (SRC.parent / "cards.json").exists() and _digest(SRC.parent / "cards.json") != _digest(DST_JSON):
        json_state = "变更"

    print("[SYNC] 源 %d 张（前缀 %r）→ 新增 %d / 变更 %d / 未变 %d；cards.json %s；清理 %d"
          % (len(pngs), args.only, len(added), len(changed), same, json_state, len(pruned)))
    for name in added:
        print("[SYNC]   + %s" % name)
    for name in changed:
        print("[SYNC]   ~ %s" % name)
    for name in pruned:
        print("[SYNC]   - %s" % name)
    if args.dry:
        print("[SYNC] --dry：未拷贝")
        return 0
    for name in added + changed:
        shutil.copy2(SRC / name, DST / name)
    for name in pruned:
        (DST / name).unlink()
        # Godot 的导入旁车一并清掉，免得留下指向空文件的 .import
        side = DST / (name + ".import")
        if side.exists():
            side.unlink()
    src_json = SRC.parent / "cards.json"
    if src_json.exists():
        shutil.copy2(src_json, DST_JSON)
    if pruned and DST_JSON.exists():
        gone = {n[:-4] for n in pruned}                      # 去掉 .png
        gone |= {n[:-9] for n in pruned if n.endswith("_glow.png")}
        gone |= {n[:-10] for n in pruned if n.endswith("_night.png")}
        data = json.loads(DST_JSON.read_text(encoding="utf-8"))
        kept = [e for e in data if e.get("card") not in gone]
        DST_JSON.write_text(json.dumps(kept, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
        print("[SYNC] cards.json 清掉 %d 条已删卡的条目" % (len(data) - len(kept)))
    print("[SYNC] 完成 → %s" % DST)
    return 0


if __name__ == "__main__":
    sys.exit(main())
