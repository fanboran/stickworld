#!/usr/bin/env python3
"""验收截图的原尺寸局部放大（看小字用）。

用法：
  python tools/dev/crop_zoom.py <图.png> <输出.png> --box x0,y0,x1,y1 [--box …] [--scale 2] [--vertical]

约定：
  - `--box` 给像素矩形（原图坐标），可给多个：多个时从左到右横拼成一张，各段上方贴坐标标签；
  - `--scale` 是放大倍数（默认 1 = 原尺寸；小字要 1080p 下逐字判读时给 2），整数倍最近邻，
    不做插值——判「字被裁 / 控件相叠 / 省略号截断」要看的是真实像素，模糊了反而看不出；
  - 多段默认取「长边较短」的排布（读图工具按长边缩放），`--vertical` 强制竖排。

为什么是工装：缩略图看不出窗棂、埋框、文字被挤没这类缺陷（队列档「验收出图带原尺寸局部」）；
判读 UI 验收图时反复手写 PIL 裁切是「重复手搓」，收成一个入口。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

PAD = 8
LABEL_H = 20
BG = (18, 16, 14)
FG = (232, 228, 220)


def _font(size: int) -> ImageFont.ImageFont:
    for name in ("msyh.ttc", "simhei.ttf", "Segoe UI.ttf", "arial.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def _parse_box(text: str) -> tuple[int, int, int, int]:
    parts = [int(p) for p in text.split(",")]
    if len(parts) != 4:
        raise argparse.ArgumentTypeError(f"--box 要四个整数 x0,y0,x1,y1，实得 {text!r}")
    x0, y0, x1, y1 = parts
    if x1 <= x0 or y1 <= y0:
        raise argparse.ArgumentTypeError(f"--box 右下须大于左上，实得 {text!r}")
    return x0, y0, x1, y1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("src", help="截图路径")
    ap.add_argument("out", help="输出 PNG 路径")
    ap.add_argument("--box", action="append", required=True, type=_parse_box, help="x0,y0,x1,y1（可多个）")
    ap.add_argument("--scale", type=int, default=1, help="整数倍放大（默认 1 = 原尺寸）")
    ap.add_argument("--vertical", action="store_true", help="多段竖排（横条形的截图区域放大后太宽，竖排才不被读图工具缩小）")
    args = ap.parse_args()

    src = Path(args.src)
    try:
        img = Image.open(src).convert("RGB")
    except OSError as exc:
        print(f"[crop] 读不了 {src}: {exc}", file=sys.stderr)
        return 2
    scale = max(1, args.scale)
    label_font = _font(13)
    tiles: list[tuple[str, Image.Image]] = []
    for (x0, y0, x1, y1) in args.box:
        box = (max(0, x0), max(0, y0), min(img.width, x1), min(img.height, y1))
        if box[2] <= box[0] or box[3] <= box[1]:
            print(f"[crop] 跳过越界空矩形 {x0},{y0},{x1},{y1}", file=sys.stderr)
            continue
        tile = img.crop(box)
        if scale != 1:
            tile = tile.resize((tile.width * scale, tile.height * scale), Image.NEAREST)
        tiles.append((f"{x0},{y0} - {x1},{y1}  ({x1 - x0}x{y1 - y0} x{scale})", tile))
    if not tiles:
        print("[crop] 没有有效矩形", file=sys.stderr)
        return 2

    # 段的排布：横排（默认，各段并排比对）或竖排（--vertical，横条区域放大后不至于过宽）
    def layout(axis_is_x: bool) -> tuple[int, int]:
        spans = [t.width if axis_is_x else t.height for _, t in tiles]
        cross = max(t.height if axis_is_x else t.width for _, t in tiles)
        long_side = PAD + sum(spans) + PAD * len(tiles)
        short_side = PAD + LABEL_H + cross + PAD
        return (long_side, short_side) if axis_is_x else (short_side, long_side)

    # 取两种排布里长边较短的那种：读图工具按长边缩放，长边越短越看得清字
    wide = layout(True)
    tall = layout(False)
    horizontal = (not args.vertical) and wide[0] <= tall[1]
    width, height = wide if horizontal else tall
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    cursor = PAD
    for label, tile in tiles:
        if horizontal:
            draw.text((cursor, PAD), label, fill=FG, font=label_font)
            sheet.paste(tile, (cursor, PAD + LABEL_H))
            cursor += tile.width + PAD
        else:
            draw.text((PAD, cursor), label, fill=FG, font=label_font)
            sheet.paste(tile, (PAD, cursor + LABEL_H))
            cursor += tile.height + LABEL_H + PAD

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out, optimize=True)
    print(f"[crop] {len(tiles)} 段 -> {out.resolve()} ({sheet.width}x{sheet.height})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
