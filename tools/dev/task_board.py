#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""任务看板校验：读 `docs/项目/交接/活跃任务登记.md` 的 BOARD 表，检查工位/分支/脏状态/WIP。

为什么需要：长任务并行时，派工依据不能是聊天记忆。看板是调度唯一真相源；本脚本把它变成
可执行检查——缺字段、工位不存在、分支不存在、WIP 超限、两个任务共用工位/分支都会报错。

用法（仓库根下）：
  python tools/dev/task_board.py
  python tools/dev/task_board.py --json
退出码：0 = 看板健康；1 = 有错误（逐条打印）。
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
BOARD = REPO / "docs" / "项目" / "交接" / "活跃任务登记.md"
BEGIN = "<!-- BOARD:BEGIN -->"
END = "<!-- BOARD:END -->"
COLS = ("id", "priority", "task", "place", "status", "next", "gate", "invariants")
WIP_STATUS = ("进行中", "准备开工")
WIP_LIMIT = 4


def _cells(line: str) -> list[str]:
    parts = [p.strip() for p in line.strip().strip("|").split("|")]
    return parts


def parse_board(path: Path = BOARD) -> list[dict]:
    text = path.read_text(encoding="utf-8")
    if BEGIN not in text or END not in text:
        raise ValueError("活跃任务登记.md 缺 BOARD 标记")
    body = text.split(BEGIN, 1)[1].split(END, 1)[0]
    rows: list[dict] = []
    for line in body.splitlines():
        line = line.strip()
        if not line.startswith("|"):
            continue
        cells = _cells(line)
        if len(cells) != len(COLS):
            raise ValueError("看板行列数 %d（应 %d）：%s" % (len(cells), len(COLS), line))
        if cells[0] in ("id", "---") or set(cells[0]) <= {"-", ":"}:
            continue
        rows.append(dict(zip(COLS, cells)))
    return rows


def _git(cwd: Path, *args: str) -> str:
    try:
        out = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True,
                             text=True, encoding="utf-8", errors="replace")
    except OSError as exc:
        return "ERR:%s" % exc
    return out.stdout.strip() if out.returncode == 0 else "ERR:%s" % (out.stderr.strip() or out.returncode)


def _place(cell: str) -> tuple[str, str]:
    """从 `工位` / `分支` 两段反引号里取路径与分支；缺一报空串。"""
    found = re.findall(r"`([^`]+)`", cell)
    if len(found) >= 2:
        return found[0], found[1]
    return (found[0], "") if found else ("", "")


def collect(rows: list[dict]) -> tuple[list[dict], list[str]]:
    errors: list[str] = []
    seen_wt: dict[str, str] = {}
    seen_br: dict[str, str] = {}
    wip = 0
    out: list[dict] = []
    for r in rows:
        rid = r["id"]
        if not all(r[k] for k in COLS):
            errors.append("%s 缺字段：%s" % (rid, [k for k in COLS if not r[k]]))
        wt, br = _place(r["place"])
        if not wt:
            errors.append("%s 工位格缺反引号路径" % rid)
            continue
        if not br:
            errors.append("%s 工位格缺分支" % rid)
        if wt in seen_wt:
            errors.append("%s 与 %s 共用工位 %s" % (rid, seen_wt[wt], wt))
        if br in seen_br:
            errors.append("%s 与 %s 共用分支 %s" % (rid, seen_br[br], br))
        seen_wt[wt] = rid
        seen_br[br] = rid
        if r["status"] in WIP_STATUS:
            wip += 1
        wt_path = REPO / wt
        exists = wt_path.is_dir()
        if not exists:
            errors.append("%s 工位不存在：%s" % (rid, wt))
            head = dirty = ahead = ""
        else:
            head = _git(wt_path, "log", "-1", "--format=%h %s")
            dirty = "脏" if _git(wt_path, "status", "--porcelain") else "净"
            ahead = _git(wt_path, "rev-list", "--left-right", "--count", "main...%s" % br)
        if br and _git(REPO, "rev-parse", "--verify", "refs/heads/%s" % br).startswith("ERR:"):
            errors.append("%s 分支不存在：%s" % (rid, br))
        out.append({"id": rid, "priority": r["priority"], "task": r["task"],
                    "worktree": wt, "branch": br, "status": r["status"],
                    "next": r["next"], "gate": r["gate"], "invariants": r["invariants"],
                    "exists": exists, "head": head, "dirty": dirty, "ahead_behind": ahead})
    if wip > WIP_LIMIT:
        errors.append("WIP=%d 超过上限 %d" % (wip, WIP_LIMIT))
    return out, errors


def main() -> int:
    ap = argparse.ArgumentParser(description="任务看板校验")
    ap.add_argument("--json", action="store_true", help="输出 JSON")
    args = ap.parse_args()
    try:
        rows = parse_board()
    except ValueError as exc:
        print("[BOARD] FAIL %s" % exc)
        return 1
    tasks, errors = collect(rows)
    if args.json:
        print(json.dumps({"tasks": tasks, "errors": errors}, ensure_ascii=False, indent=1))
        return 1 if errors else 0
    print("%-4s %-4s %-10s %-8s %-8s %s" % ("id", "优先", "状态", "工位", "干净", "分支/HEAD"))
    for t in tasks:
        print("%-4s %-4s %-10s %-8s %-8s %s @ %s" % (
            t["id"], t["priority"], t["status"],
            "有" if t["exists"] else "缺", t["dirty"] or "-",
            t["branch"], t["head"] or "-"))
    wip = sum(1 for t in tasks if t["status"] in WIP_STATUS)
    print("\nWIP %d/%d" % (wip, WIP_LIMIT))
    if errors:
        print("\n[BOARD] FAIL")
        for e in errors:
            print("  - " + e)
        return 1
    print("[BOARD] PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
