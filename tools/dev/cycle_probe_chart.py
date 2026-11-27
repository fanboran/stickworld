#!/usr/bin/env python3
"""世界地图「反复操作」显存 / 节点探针（tests/dev/world_map_cycle_probe.gd）的出图。

用法：
  python tools/dev/cycle_probe_chart.py temp/shots_w2/cycle_log.txt --out temp/shots_w2/cycles.png

每个场景一格：上格画三条 MB 线（显存 vram / 常驻内存 static / 纹理显存 tex），下格画节点数
（左轴）与孤儿节点数（右轴）；预热轮灰底，判定与首末值写进格标题。

约定：
  - 输入可以是同一份日志里多次起跑的拼接（CYCLE_RUN … CYCLE_SUMMARY），同一场景取最后一次
    有采样的起跑；日志里没有的场景不出格；
  - 纵轴贴数据范围（不强制从 0 起）——平的时候线是平的，每轮漏一点能一眼看出斜势；
  - 格标题的「预热后→末轮」直接抄 CYCLE_SUMMARY 行，图与日志同一份账；
  - 缺中文字体时退回默认位图字体（标签变方块，数值仍可读）。
"""

from __future__ import annotations

import argparse
import math
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ORDER = ["l3toggle", "political", "drill", "l1", "zoom"]

BG = (18, 16, 14)
PLOT_BG = (27, 24, 21)
WARM_BG = (44, 40, 35)
GRID = (52, 48, 42)
FG = (232, 228, 220)
DIM = (150, 145, 138)
OK = (118, 196, 112)
BAD = (232, 96, 84)
COLORS = {
    "vram": (232, 163, 61),
    "static": (96, 165, 226),
    "tex": (118, 190, 96),
    "nodes": (186, 146, 222),
    "orphans": (224, 90, 78),
}
LABELS = {
    "vram": "显存 vram",
    "static": "常驻内存 static",
    "tex": "纹理显存 tex",
    "nodes": "节点数 nodes（下格左轴）",
    "orphans": "孤儿节点 orphans（下格右轴）",
}

W = 1800
ML, MR = 112, 112
HEADER_H = 64
TITLE_H = 34
TOP_H = 130
GAP_H = 30
BOT_H = 100
X_AXIS_H = 22
PANEL_PAD = 18

RUN_RE = re.compile(r"CYCLE_RUN cycle=(\S+) n=(\d+) warmup=(\d+) leak=(\S+)")
CYCLE_RE = re.compile(
    r"CYCLE (\S+) i=(\d+) static=([\d.]+) vram=([\d.]+) tex=([\d.]+) "
    r"nodes=(\d+) orphans=(\d+)")
SUMMARY_RE = re.compile(
    r"CYCLE_SUMMARY (\S+) vram ([\d.]+)→([\d.]+) \(([+-][\d.]+)MB, ([+-][\d.]+)MB/轮\) "
    r"static ([\d.]+)→([\d.]+) \(([+-][\d.]+)MB, ([+-][\d.]+)MB/轮\) "
    r"nodes (\d+)→(\d+) orphans (\d+) 判定=(FLAT|GROWING)")
WHY_RE = re.compile(r"CYCLE_WHY (\S+) (.*)")


@dataclass
class Run:
    """一次起跑（CYCLE_RUN … CYCLE_SUMMARY）。"""

    scenario: str
    warmup: int
    leak: str
    samples: list[dict] = field(default_factory=list)
    summary: dict | None = None
    why: str = ""


def _font(size: int, bold: bool = False) -> ImageFont.ImageFont:
    names = ("msyhbd.ttc", "msyh.ttc") if bold else ("msyh.ttc", "simhei.ttf")
    for name in names + ("Segoe UI.ttf", "arial.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def parse_log(text: str) -> list[Run]:
    """逐行解析：返回全部起跑（按出现顺序），采样 / 汇总挂到场景名对得上的当前起跑上。"""
    runs: list[Run] = []
    cur: Run | None = None
    for line in text.splitlines():
        m = RUN_RE.search(line)
        if m:
            cur = Run(m[1], int(m[3]), m[4])
            runs.append(cur)
            continue
        m = CYCLE_RE.search(line)
        if m and cur is not None and cur.scenario == m[1]:
            cur.samples.append({
                "i": int(m[2]), "static": float(m[3]), "vram": float(m[4]),
                "tex": float(m[5]), "nodes": int(m[6]), "orphans": int(m[7]),
            })
            continue
        m = SUMMARY_RE.search(line)
        if m and cur is not None and cur.scenario == m[1]:
            cur.summary = {
                "vram": (float(m[2]), float(m[3])), "vram_d": float(m[4]), "vram_k": float(m[5]),
                "static": (float(m[6]), float(m[7])), "static_d": float(m[8]), "static_k": float(m[9]),
                "nodes": (int(m[10]), int(m[11])), "orphans_max": int(m[12]), "verdict": m[13],
            }
            continue
        m = WHY_RE.search(line)
        if m and cur is not None and cur.scenario == m[1]:
            cur.why = m[2]
    return runs


def _ticks(lo: float, hi: float, count: int = 5) -> list[float]:
    """lo..hi 的整齐刻度（步长 1 / 2 / 2.5 / 5 × 10^k，约 count 段）。"""
    if hi - lo <= 0:
        hi = lo + 1.0
    raw = (hi - lo) / count
    mag = 10 ** math.floor(math.log10(raw))
    step = next((k for k in (1, 2, 2.5, 5, 10) if k * mag >= raw), 10) * mag
    out: list[float] = []
    t = math.ceil(lo / step - 1e-9) * step
    while t <= hi + step * 1e-6:
        out.append(t)
        t += step
    return out


def _span(values: list[float], pad: float, floor: float) -> tuple[float, float]:
    """数值范围外扩 pad 比例；范围不足 floor 时两侧各撑开 floor / 2（贴范围的轴才看得出小斜势）。"""
    lo, hi = min(values), max(values)
    if hi - lo < floor:
        mid = (hi + lo) * 0.5
        return mid - floor * 0.5, mid + floor * 0.5
    slack = (hi - lo) * pad
    return lo - slack, hi + slack


def _fmt(t: float, span: float) -> str:
    if span >= 10:
        return f"{t:.0f}"
    return f"{t:.2f}" if span < 1 else f"{t:.1f}"


def _draw_series(draw: ImageDraw.ImageDraw, xs: list[int], ys: list[int], color) -> None:
    if len(xs) >= 2:
        draw.line(list(zip(xs, ys)), fill=color, width=2, joint="curve")
    for x, y in zip(xs, ys):
        draw.ellipse((x - 2, y - 2, x + 2, y + 2), fill=color)


def _plot(draw: ImageDraw.ImageDraw, run: Run, x0: int, x1: int, y0: int, y1: int,
          keys: list[str], right_key: str | None) -> None:
    """一张子图：keys 画在左轴，right_key（若有）画在右轴。返回前把网格 / 刻度 / 曲线都画完。"""
    n = len(run.samples)
    if n == 0:
        return
    draw.rectangle((x0, y0, x1, y1), fill=PLOT_BG)
    xs = [round(x0 + (x1 - x0) * (s["i"] - run.samples[0]["i"]) / max(1, n - 1)) for s in run.samples]
    # 预热轮灰底：边界落在最后一个预热点与第一个计入点之间
    if run.warmup > 0:
        cut = x0 + (x1 - x0) * (run.warmup - 0.5) / max(1, n - 1)
        draw.rectangle((x0, y0, cut, y1), fill=WARM_BG)

    lo, hi = _span([s[k] for s in run.samples for k in keys], 0.08, 1.0)
    tick_font = _font(13)

    def ymap(v: float) -> int:
        return round(y1 - (v - lo) / (hi - lo) * (y1 - y0))

    for t in _ticks(lo, hi):
        y = ymap(t)
        draw.line((x0, y, x1, y), fill=GRID, width=1)
        label = _fmt(t, hi - lo)
        draw.text((x0 - 8 - draw.textlength(label, font=tick_font), y - 8), label, fill=DIM, font=tick_font)
    for k in keys:
        _draw_series(draw, xs, [ymap(s[k]) for s in run.samples], COLORS[k])
    if right_key is not None:
        top = max(1, max(s[right_key] for s in run.samples)) * 1.25

        def rmap(v: float) -> int:
            return round(y1 - v / top * (y1 - y0))

        for t in _ticks(0.0, top, 4):
            label = f"{t:.0f}"
            draw.text((x1 + 8, rmap(t) - 8), label, fill=DIM, font=tick_font)
        _draw_series(draw, xs, [rmap(s[right_key]) for s in run.samples], COLORS[right_key])
    # x 刻度：轮次（下格画在外层，这里只管 y）
    if run.warmup > 0:
        cut = xs[min(run.warmup, n - 1)] - (xs[1] - xs[0]) // 2 if n > 1 else x0
        for y in range(y0, y1, 8):   # 预热 | 计入 的分界虚线
            draw.line((cut, y, cut, min(y1, y + 4)), fill=DIM, width=1)


def _title(draw: ImageDraw.ImageDraw, run: Run, x0: int, x1: int, y: int) -> None:
    big, small = _font(19, bold=True), _font(14)
    draw.text((x0, y), run.scenario, fill=FG, font=big)
    tx = x0 + draw.textlength(run.scenario, font=big) + 14
    s = run.summary
    if s is None:
        note = "未跑完（无 CYCLE_SUMMARY）" + (f" · 自检钩子 leak={run.leak}" if run.leak != "none" else "")
        draw.text((tx, y + 4), note, fill=DIM, font=small)
        return
    verdict = s["verdict"]
    draw.text((tx, y + 3), f"判定={verdict}", fill=OK if verdict == "FLAT" else BAD, font=_font(16, bold=True))
    leak = f" · 自检钩子 leak={run.leak}" if run.leak != "none" else ""
    right = (f"显存 {s['vram'][0]:.1f}→{s['vram'][1]:.1f}MB（{s['vram_d']:+.1f}MB，{s['vram_k']:+.3f}MB/轮）"
             f" · 常驻 {s['static'][0]:.1f}→{s['static'][1]:.1f}MB（{s['static_d']:+.1f}MB）"
             f" · 节点 {s['nodes'][0]}→{s['nodes'][1]} · 孤儿最大 {s['orphans_max']}"
             f" · 计入 {len(run.samples) - min(run.warmup, len(run.samples))} 轮{leak}")
    draw.text((x1 - draw.textlength(right, font=small), y + 6), right, fill=FG, font=small)


def draw_chart(runs: dict[str, Run]) -> Image.Image:
    names = [n for n in ORDER if n in runs]
    panel_h = TITLE_H + TOP_H + GAP_H + BOT_H + X_AXIS_H + PANEL_PAD
    height = HEADER_H + panel_h * len(names) + 8
    img = Image.new("RGB", (W, height), BG)
    draw = ImageDraw.Draw(img)
    # 页眉：标题 + 图例
    draw.text((ML, 14), "世界地图反复操作探针 · 每场景一格（横轴 = 轮次，灰底 = 预热轮不计入）",
              fill=FG, font=_font(20, bold=True))
    lx = ML
    for key in ("vram", "static", "tex", "nodes", "orphans"):
        draw.line((lx, 50, lx + 26, 50), fill=COLORS[key], width=3)
        draw.text((lx + 34, 40), LABELS[key], fill=DIM, font=_font(14))
        lx += 34 + draw.textlength(LABELS[key], font=_font(14)) + 26
    x0, x1 = ML, W - MR
    tick_font = _font(13)
    for row, name in enumerate(names):
        run = runs[name]
        top = HEADER_H + row * panel_h
        _title(draw, run, x0, x1, top + 4)
        _plot(draw, run, x0, x1, top + TITLE_H, top + TITLE_H + TOP_H, ["vram", "static", "tex"], None)
        bot0 = top + TITLE_H + TOP_H + GAP_H
        _plot(draw, run, x0, x1, bot0, bot0 + BOT_H, ["nodes"], "orphans")
        # 两格之间的 x 刻度（只画一排，上下两格共用横轴）
        n = len(run.samples)
        if n:
            for s in run.samples:
                if s["i"] % 5 == 0 or s["i"] == n - 1:
                    x = round(x0 + (x1 - x0) * (s["i"] - run.samples[0]["i"]) / max(1, n - 1))
                    label = str(s["i"])
                    draw.text((x - draw.textlength(label, font=tick_font) / 2, bot0 - 22), label,
                              fill=DIM, font=tick_font)
            draw.text((x0, bot0 + BOT_H + 2), "轮次 i", fill=DIM, font=tick_font)
        if run.warmup > 0 and n:
            cut = x0 + (x1 - x0) * (run.warmup - 0.5) / max(1, n - 1)
            draw.text((cut + 8, bot0 - 22), "← 预热", fill=DIM, font=tick_font)
    return img


def main() -> int:
    # Windows 管道下 stdout 可能是 GBK：统一 UTF-8，免得「→」一类字符把出图带崩
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser()
    ap.add_argument("log", help="探针输出日志（可含多次起跑）")
    ap.add_argument("--out", required=True, help="输出 PNG 路径")
    args = ap.parse_args()

    src = Path(args.log)
    if not src.is_file():
        print(f"[cycle_chart] 日志不存在：{src}", file=sys.stderr)
        return 2
    runs = parse_log(src.read_text(encoding="utf-8", errors="replace"))
    latest: dict[str, Run] = {}
    for run in runs:
        if run.samples:
            latest[run.scenario] = run
    missing = [n for n in ORDER if n not in latest]
    if not latest:
        print(f"[cycle_chart] 日志里没有 CYCLE 采样行：{src}", file=sys.stderr)
        return 2
    if missing:
        print(f"[cycle_chart] 日志缺场景（不出格）：{', '.join(missing)}", file=sys.stderr)
    img = draw_chart(latest)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, optimize=True)
    verdicts = ", ".join(f"{n}={latest[n].summary['verdict']}" if latest[n].summary else f"{n}=未跑完"
                         for n in ORDER if n in latest)
    print(f"[cycle_chart] {len(latest)} 场景（{verdicts}） -> {out.resolve()} ({img.width}x{img.height})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
