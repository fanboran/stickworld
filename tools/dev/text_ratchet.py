#!/usr/bin/env python3
"""界面文字量棘轮：逐界面态数「面上常驻的可见文字」，只许降不许升。

用法: python tools/dev/text_ratchet.py [--update] [--only=<态名子串>] [--list]
                                      [--baseline=<路径>] [--out=<json 路径>]

做什么：调 Godot 无窗跑 tests/dev/text_ratchet.tscn，遍历每个界面态的可见文字
控件（Label / Button / RichTextLabel / LineEdit / TabBar / TabContainer / Tree，
判据见该场景头注），落 JSON，再与 tools/dev/text_ratchet_baseline.json 比较：

  R1 任一态 chars 超基线 → exit 1（列出态名、基线值、实测值、差值）
  R2 任一态 blocks 超基线 → exit 1（同）
  全部不超 → [PASS]；有下降的态逐条提示「可收缩至 X」——基线只许跟着回填，
  不许为了抹平波动上调。

这是「界面文字最少化」（AGENTS.md 核心约束、docs/设计/UI/01-设计语言.md §1.7）
的硬验收口：界面整改后跑一遍，涨了就说明有字没删干净或新加了字。

局限：直接 draw_string 画的字遍历不到（战略图城市名 / 王国名牌、剖视图与街景条
的部分标注、指挥链板自绘文字）；悬停 tooltip 不算常驻。清单与对账注记见基线
JSON 的 states.<id>.report/note 两列。

基线维护：--update 用本次实测数字覆盖基线（其余态的既有注记保留；新增态取
REPORT_REF 里的审计对照数当注记）。基线 JSON 可手改 note 说明差异原因。
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
PROJECT = os.path.join(ROOT, "stick-world")
SCENE = "res://tests/dev/text_ratchet.tscn"
BASELINE = os.path.join(SCRIPT_DIR, "text_ratchet_baseline.json")
DEFAULT_OUT = os.path.join(PROJECT, "temp", "text_ratchet.json")
GODOT_DEFAULT = r"F:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
# Godot 退出期段错误（引擎已知现象，与 headless 直跑同）：Unix 139 / Windows 0xC0000005。
# 退出前 JSON 已落盘，按成功处理（与 tools/dev/shot.sh 的 139 口径一致）。
EXIT_SEGFAULT = (139, 3221225477)

# ── 审计对照表：态 id → (报告块数, 报告字数, 差异说明) ─────────────────────────
# 数字取自 docs/项目/审计/文字量审计-聚落背包与HUD-2026-11-29.md 与
# docs/项目/审计/文字量审计-流程战略与战场-2026-11-29.md 各节表头；None = 该态
# 报告没单列数字（辅助清单 / 属别的屏）。差异原因写在 note。
REPORT_REF = {
    "main_menu": (8, 46,
                  "报告 8 块 / 46 字（发行版口径）；实测含开发构建限定入口 7 块 / 65 字，"
                  "«8+7 / 46+65» 与实测一致"),
    "settle_org_start": (55, 296,
                         "报告 55 块 / 296 字；实测只量到 Label/Button 面（题头 / 页脚 / "
                         "右栏说明），左树槽行与待业名册行由 settlement_slot_row.gd 整行 "
                         "draw_string 自绘，遍历不到——差额即自绘文字"),
    "inventory_overview": (101, 400,
                           "报告 101 块 / 400 字；实测接近。差额来自热键角标与"
                           "「背包 N 项」件数随夹具不同（本工装 23 项同报告）"),
    "codex_goods": (26, 231,
                    "报告 26 块 / 231 字；块数一致，字数差 1（报告逐句人工核字，"
                    "量数取控件 get_parsed_text，个别标点计法不同）"),
    "skill_ledger": (35, 371,
                     "报告 35 块 / 371 字（截图态人口 10）；本工装用 load_demo 人口 57。"
                     "报告把统计行拆成 3 块，面板实渲染为一行——块数 -3、字数随人口 +6"),
}


def godot_exe() -> str:
    return os.environ.get("GODOT") or GODOT_DEFAULT


def run_godot(only: list, out_path: str) -> tuple:
    """跑采集场景，返回 (退出码, stdout+stderr)。"""
    cmd = [godot_exe(), "--headless", "--path", PROJECT, SCENE, "--", "--out=" + out_path]
    if only:
        cmd.append("--states=" + ",".join(only))
    proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                          errors="replace", timeout=1800)
    return proc.returncode, (proc.stdout or "") + (proc.stderr or "")


def load_baseline() -> dict:
    if not os.path.isfile(BASELINE):
        return {"states": {}}
    with open(BASELINE, encoding="utf-8") as f:
        return json.load(f)


def save_baseline(data: dict) -> None:
    with open(BASELINE, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=False)
        f.write("\n")


def matches(state_id: str, only: str) -> bool:
    return not only or only in state_id


def list_states() -> int:
    code, text = run_godot([], os.path.join(tempfile.gettempdir(), "text_ratchet_list.json"))
    print(text)
    return 0 if code in (0,) + EXIT_SEGFAULT else 1


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True, description="界面文字量棘轮")
    ap.add_argument("--update", action="store_true", help="把本次实测数字写进基线")
    ap.add_argument("--only", default="", help="只跑/只比 id 含该子串的态")
    ap.add_argument("--baseline", default=BASELINE, help="基线 JSON 路径")
    ap.add_argument("--out", default=DEFAULT_OUT, help="采集 JSON 落点")
    ap.add_argument("--list", action="store_true", help="只列态 id（调试用）")
    args = ap.parse_args()
    if args.list:
        return list_states()

    out_path = os.path.abspath(args.out)
    if os.path.isfile(out_path):
        os.remove(out_path)   # 防陈旧 JSON 冒充本次结果
    code, log = run_godot([args.only] if args.only else [], out_path)
    if code not in (0,) + EXIT_SEGFAULT:
        print(log)
        print(f"[FAIL] 采集场景退出码 {code}（139 = 退出期段错误，与 headless 直跑同，不作数）")
        return 1
    if not os.path.isfile(out_path):
        print(log)
        print(f"[FAIL] 采集器没写出 JSON：{out_path}")
        return 1
    with open(out_path, encoding="utf-8") as f:
        measured = json.load(f).get("states", {})
    if args.only:
        measured = {k: v for k, v in measured.items() if matches(k, args.only)}
    if not measured:
        print(log)
        print("[FAIL] 没有量到任何态（检查 --only 或工装）")
        return 1

    base = load_baseline()
    base_states = base.setdefault("states", {})

    if args.update:
        for sid, cur in measured.items():
            ref = REPORT_REF.get(sid)
            old = base_states.get(sid, {})
            entry = {"blocks": cur["blocks"], "chars": cur["chars"]}
            if ref is not None:
                entry["report"] = {"blocks": ref[0], "chars": ref[1]}
            if "report" in old:
                entry["report"] = old["report"]
            note = old.get("note") or (ref[2] if ref else "")
            if note:
                entry["note"] = note
            base_states[sid] = entry
        save_baseline(base)
        print(f"[PASS] 基线已更新（{len(measured)} 态）-> {args.baseline}")
        for sid in measured:
            cur = measured[sid]
            print(f"  {sid:<30} blocks={cur['blocks']:<4} chars={cur['chars']}")
        return 0

    failures = []
    shrinks = []
    print("=== 逐态（基线 → 实测，块 / 字）===")
    for sid in measured:
        cur = measured[sid]
        b = base_states.get(sid)
        if b is None:
            failures.append(f"{sid} 未入基线（blocks={cur['blocks']}, chars={cur['chars']}）"
                            "——跑 --update 入册后再提交")
            print(f"  [FAIL] {sid:<28} 未入基线  {cur['blocks']} / {cur['chars']}")
            continue
        bb, bc = int(b.get("blocks", 0)), int(b.get("chars", 0))
        cb, cc = int(cur["blocks"]), int(cur["chars"])
        flag = "=" if (cb, cc) == (bb, bc) else ("↑" if cb > bb or cc > bc else "↓")
        print(f"  {sid:<28} {bb:>4} / {bc:>5}  →  {cb:>4} / {cc:>5}  {flag}")
        if cc > bc:
            failures.append(f"{sid} 字数 {bc} → {cc}（+{cc - bc}）")
        if cb > bb:
            failures.append(f"{sid} 块数 {bb} → {cb}（+{cb - bb}）")
        if cc < bc or cb < bb:
            shrinks.append((sid, bb, bc, cb, cc))

    print()
    missing = [s for s in base_states if s not in measured and matches(s, args.only)]
    if missing:
        print(f"  [提示] 基线里有 {len(missing)} 态本次没量到（--only 过滤或工装到不了）："
              + "、".join(missing))
    if shrinks:
        print("=== 可收缩 ===")
        for sid, bb, bc, cb, cc in shrinks:
            print(f"  {sid} 基线 {bb} 块 / {bc} 字 → 现值 {cb} 块 / {cc} 字，"
                  f"可收缩至 {cb} / {cc}（跑 --update 回填）")
    if failures:
        print("=== 棘轮红线 ===")
        for msg in failures:
            print(f"  [FAIL] {msg}")
        return 1
    print("=== 棘轮红线 ===")
    print(f"  [PASS] {len(measured)} 态均未超基线")
    return 0


if __name__ == "__main__":
    sys.exit(main())
