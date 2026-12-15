#!/usr/bin/env python3
"""把每域性能探针日志解析成预算报表（tools/dev/perf_budget.sh 的解析内核）。

用法：
    python tools/dev/perf_budget_parse.py --out <目录> --targets <json> --domains sim_tick,battle_render

读取 <目录>/<domain>.log，写 <目录>/summary.csv 与 <目录>/summary.md，并把 Markdown 表打到 stdout。
仅用标准库，系统 Python 即可运行。
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from pathlib import Path


def _metric(line: str, key: str):
    m = re.search(r'"%s"\s*:\s*([^,}]+)' % re.escape(key), line)
    if not m:
        return None
    raw = m.group(1).strip().strip('"')
    try:
        return float(raw)
    except ValueError:
        return raw


def _last_perf_line(text: str) -> str:
    lines = [ln for ln in text.splitlines() if ln.startswith("[PERF] ")]
    return lines[-1] if lines else ""


def parse_sim_tick(text: str):
    line = _last_perf_line(text)
    rows = []
    tps = _metric(line, "ticks_per_sec")
    if tps is not None:
        rows.append(("tick_ms", round(1000.0 / float(tps), 2), "ms", None, "info", "= 1000 / ticks_per_sec"))
    for key in ("ticks_per_sec", "target", "speed_ratio"):
        v = _metric(line, key)
        if v is not None:
            rows.append((key, v, "tick/s" if key == "ticks_per_sec" else "x" if key == "speed_ratio" else "", None, "info", ""))
    return {"extra": {} if line else {"error": "未找到 [PERF] 行"}, "rows": rows}


def parse_battle_render(text: str):
    line = _last_perf_line(text)
    rows = []
    for key, unit in (
        ("fps_median", "fps"),
        ("fps_avg", "fps"),
        ("worst_frame_ms", "ms"),
        ("draw_calls_median", "draws"),
    ):
        v = _metric(line, key)
        if v is not None:
            rows.append((key, v, unit, None, "info", ""))
    extra = {}
    preset = _metric(line, "preset")
    if preset is not None:
        extra["preset"] = preset
    for key in ("char_rig_3d_hosts", "MultiMeshInstance3D", "MeshInstance3D", "Line2D"):
        v = _metric(line, key)
        if v is not None:
            extra[key] = v
    return {"extra": extra if line else {"error": "未找到 [PERF] 行"}, "rows": rows}


def parse_world_render(text: str):
    line = _last_perf_line(text)
    rows = []
    for key, unit in (
        ("frame_ms_avg", "ms"),
        ("fps_avg", "fps"),
        ("frame_ms_median", "ms"),
        ("frame_ms_p05", "ms"),
        ("worst_frame_ms", "ms"),
        ("proc_ms_avg", "ms"),
        ("phys_ms_avg", "ms"),
    ):
        v = _metric(line, key)
        if v is not None:
            rows.append((key, v, unit, None, "info", ""))
    return {"extra": {} if line else {"error": "未找到 [PERF] 行"}, "rows": rows}


_RP_RE = re.compile(
    r"^\[RenderPerf\]\s+(?P<prefix>\S+)\s+fps=(?P<fps>\d+)\s+帧ms mean=(?P<mean>[\d.]+)"
    r"\s+p50=(?P<p50>[\d.]+)\s+p95=(?P<p95>[\d.]+)\s+max=(?P<max>[\d.]+)"
    r"\s+\| draws=(?P<draws>\d+)\s+vidMem=(?P<vidmem>\d+)MB\s+texMem=(?P<texmem>\d+)MB"
    r"\s+\| 实体=(?P<entities>\d+)\s+宿主=(?P<hosts>\d+)"
)
_RP_ACC_RE = re.compile(
    r"^\[RenderPerf\]\s+(?P<prefix>\S+)\s+分账\s+process=(?P<proc>[\d.]+)ms"
    r"\s+physics=(?P<phys>[\d.]+)ms\s+物理档=(?P<tier>\d+)"
)
_SP_RE = re.compile(
    r"^\[StickProf\]\s+(?P<prefix>\S+)\s+(?P<name>.+?)\s+(?P<ms>[\d.]+)\s+ms/窗\s+(?P<hits>\d+)\s+段"
)


def parse_arena_breakdown(text: str, cfg: dict):
    rows = []
    extra = {}
    final_frame = None
    final_acc = None
    final_prof = []  # (name, ms, hits) for final window
    in_final = False
    for ln in text.splitlines():
        m = _RP_RE.match(ln)
        if m:
            if m.group("prefix") == "最终":
                in_final = True
                final_frame = m.groupdict()
            else:
                in_final = False
            continue
        m = _RP_ACC_RE.match(ln)
        if m:
            if m.group("prefix") == "最终":
                in_final = True
            final_acc = m.groupdict()
            continue
        m = _SP_RE.match(ln)
        if m:
            if in_final:
                final_prof.append((m.group("name").strip(), float(m.group("ms")), int(m.group("hits"))))
            continue

    if final_frame:
        extra["fps"] = int(final_frame["fps"])
        extra["frame_mean_ms"] = float(final_frame["mean"])
        extra["frame_p50_ms"] = float(final_frame["p50"])
        extra["frame_p95_ms"] = float(final_frame["p95"])
        extra["frame_max_ms"] = float(final_frame["max"])
        extra["draws"] = int(final_frame["draws"])
        rows.append(("frame_p95_ms", extra["frame_p95_ms"], "ms", None, "info", ""))
        rows.append(("fps", extra["fps"], "fps", None, "info", ""))
        rows.append(("frame_mean_ms", extra["frame_mean_ms"], "ms", None, "info", ""))
        rows.append(("draws", extra["draws"], "draws", None, "info", ""))
        extra["entities"] = int(final_frame["entities"])
        extra["hosts"] = int(final_frame["hosts"])
    else:
        extra["error"] = "未找到 [RenderPerf] 最终行"

    if final_acc:
        extra["process_ms"] = float(final_acc["proc"])
        extra["physics_ms"] = float(final_acc["phys"])
        extra["phys_tier"] = int(final_acc["tier"])
        rows.append(("process_ms", extra["process_ms"], "ms", None, "info", ""))
        rows.append(("physics_ms", extra["physics_ms"], "ms", None, "info", ""))

    if not final_prof:
        extra["stick_prof"] = "无 StickProf 行（需要 STICK_PROF=1）"
        return {"extra": extra, "rows": rows}

    fps = float(extra.get("fps", 0) or 0)
    window = float(cfg.get("arena_window_secs", 10))
    frames_est = max(1.0, fps * window)
    ticks_est = max(1.0, window * 30.0)
    prof_domain_count = 0
    for cat in cfg.get("stick_prof_domains", []):
        total_ms = 0.0
        hits = 0
        matched = []
        for name, ms, h in final_prof:
            if any(p in name for p in cat.get("patterns", [])):
                total_ms += ms
                hits += h
                matched.append(name)
        if not matched:
            continue
        denom = frames_est if cat.get("basis") == "frame" else ticks_est
        per_unit = total_ms / denom
        budget = float(cat.get("budget_ms", 0.0))
        op = "<="
        status = "PASS" if per_unit <= budget else "FAIL"
        unit = "ms/帧(估)" if cat.get("basis") == "frame" else "ms/tick(估)"
        prof_domain_count += 1
        rows.append((
            "StickProf:" + cat["name"],
            round(per_unit, 2),
            unit,
            budget,
            status,
            "窗口合计 %.1fms / %d 段（约 %s 命中）" % (
                total_ms, hits,
                "/".join(matched[:4]) + ("…" if len(matched) > 4 else ""),
            ),
        ))
    extra["stick_prof_domains"] = prof_domain_count
    return {"extra": extra, "rows": rows}


_SMAP_RE = re.compile(r"^R0\(冷\)\s+(?P<layer>L\d)\.(?P<phase>\S+)\s*=\s*(?P<ms>[\d.]+)ms")


def parse_smap_open(text: str):
    sums = {"L1": 0.0, "L2": 0.0, "L3": 0.0}
    phases = {"L1": 0, "L2": 0, "L3": 0}
    for ln in text.splitlines():
        m = _SMAP_RE.match(ln)
        if m:
            layer = m.group("layer")
            sums[layer] = sums.get(layer, 0.0) + float(m.group("ms"))
            phases[layer] = phases.get(layer, 0) + 1
    rows = []
    for layer in ("L1", "L2", "L3"):
        if phases[layer] > 0:
            rows.append((layer + "_cold_ms", round(sums[layer], 2), "ms", None,
                         "info", "%d 相合计" % phases[layer]))
    return {"extra": {} if any(phases.values()) else {"error": "未找到 R0(冷) 行"}, "rows": rows}


def eval_rows(domain: str, parsed: dict, cfg: dict):
    """把 cfg.domains[domain].metrics 的预算规则应用到解析结果上。"""
    metrics = cfg.get("domains", {}).get(domain, {}).get("metrics", [])
    out = []
    by_name = {}
    for r in parsed["rows"]:
        row = list(r)
        if row[0] not in by_name:
            by_name[row[0]] = row
        out.append(row)
    for rule in metrics:
        key = rule["key"]
        op = rule["op"]
        target = float(rule["value"])
        unit = rule.get("unit", "")
        why = rule.get("why", "")
        if key in by_name:
            row = by_name[key]
            actual = float(row[1])
            ok = actual >= target if op == ">=" else actual <= target
            row[3] = target
            row[4] = "PASS" if ok else "FAIL"
            row[5] = why
        else:
            out.append([key, "N/A", unit, target, "FAIL", "缺少指标；" + why])
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--targets", required=True)
    ap.add_argument("--domains", required=True)
    ap.add_argument("--fail-on-budget", action="store_true")
    args = ap.parse_args()

    out_dir = Path(args.out)
    cfg = json.loads(Path(args.targets).read_text(encoding="utf-8"))
    domains = [d.strip() for d in args.domains.split(",") if d.strip()]

    all_rows = []
    extra_dump = {}
    for dom in domains:
        log_path = out_dir / (dom + ".log")
        if not log_path.exists():
            all_rows.append([dom, "(log)", "N/A", "", "", "FAIL", "未找到日志 %s" % log_path.name])
            continue
        text = log_path.read_text(encoding="utf-8", errors="replace")
        if dom == "sim_tick":
            parsed = parse_sim_tick(text)
        elif dom == "battle_render":
            parsed = parse_battle_render(text)
        elif dom == "world_render":
            parsed = parse_world_render(text)
        elif dom == "arena_breakdown":
            parsed = parse_arena_breakdown(text, cfg)
        elif dom == "smap_open":
            parsed = parse_smap_open(text)
        else:
            parsed = {"extra": {"error": "未知域"}, "rows": []}
        rows = eval_rows(dom, parsed, cfg)
        for r in rows:
            all_rows.append([dom] + r)
        if parsed["extra"]:
            extra_dump[dom] = parsed["extra"]

    # CSV
    csv_path = out_dir / "summary.csv"
    with csv_path.open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["domain", "metric", "actual", "unit", "budget", "status", "note"])
        for r in all_rows:
            w.writerow(r[:7])

    # Markdown
    md_lines = [
        "# 每域性能预算报表",
        "",
        "采集时间: %s" % out_dir.name,
        "",
        "| 域 | 指标 | 实测 | 预算 | 状态 | 说明 |",
        "|---|---|---:|---:|---|---|",
    ]
    fails = 0
    for dom, metric, actual, unit, budget, status, note in all_rows:
        if status == "FAIL":
            fails += 1
        budget_s = "" if budget is None or budget == "" else "%s %s" % (budget, unit)
        actual_s = "%s %s" % (actual, unit) if unit else str(actual)
        md_lines.append("| %s | %s | %s | %s | %s | %s |" % (
            dom, metric, actual_s, budget_s, status, note))
    if extra_dump:
        md_lines += ["", "## 采集备注", "", "```json",
                     json.dumps(extra_dump, ensure_ascii=False, indent=2), "```"]
    md = "\n".join(md_lines) + "\n"
    (out_dir / "summary.md").write_text(md, encoding="utf-8")
    print(md)
    print("[perf-budget] CSV: %s" % csv_path)
    print("[perf-budget] MD:  %s" % (out_dir / "summary.md"))
    print("[perf-budget] 预算不过项: %d" % fails)
    return 1 if (args.fail_on_budget and fails > 0) else 0


if __name__ == "__main__":
    sys.exit(main())
