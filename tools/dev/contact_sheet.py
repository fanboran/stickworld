#!/usr/bin/env python3
"""把一批验收截图拼成联系表（contact sheet），供创始人一眼判读多图批次。

用法：
  python tools/dev/contact_sheet.py <目录> <输出.png> [--cols 4] [--thumb 480]
                                    [--pattern *.png] [--title 标题]

约定：
  - 目录内按文件名排序；每图等比缩进 thumb×thumb 单元格，附文件名标签；
  - 深色底 + 白字标签（与游戏 UI 黑玻璃底一致）；
  - 尺寸不足以放标签时自动缩小字号；缺字体时退回默认位图字体。

为什么是工装：五线验收会产出几十张图，逐张贴对话既慢又难对照；
一张联系表 = 一次判读（AGENTS「工位按 AI 的最优操作方式改造」）。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

PAD = 12
LABEL_H = 22
BG = (18, 16, 14)
FG = (232, 228, 220)
DIM = (150, 145, 138)


def _font(size: int) -> ImageFont.ImageFont:
    for name in ("msyh.ttc", "simhei.ttf", "Segoe UI.ttf", "arial.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("src", help="截图目录")
    ap.add_argument("out", help="输出 PNG 路径")
    ap.add_argument("--cols", type=int, default=4)
    ap.add_argument("--thumb", type=int, default=480, help="单元格边长（px）")
    ap.add_argument("--pattern", default="*.png")
    ap.add_argument("--title", default="")
    args = ap.parse_args()

    src = Path(args.src)
    if not src.is_dir():
        print(f"[contact] 目录不存在：{src}", file=sys.stderr)
        return 2
    files = sorted(p for p in src.glob(args.pattern) if p.is_file())
    if not files:
        print(f"[contact] 目录内无匹配图片：{src}/{args.pattern}", file=sys.stderr)
        return 2

    cols = max(1, args.cols)
    rows = (len(files) + cols - 1) // cols
    cell = args.thumb
    label_font = _font(max(12, min(16, cell // 30)))
    title_font = _font(max(18, cell // 18))
    title_h = 40 if args.title else 0
    width = PAD + cols * (cell + PAD)
    height = PAD + title_h + rows * (cell + LABEL_H + PAD)

    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    if args.title:
        draw.text((PAD, PAD), args.title, fill=FG, font=title_font)

    for i, path in enumerate(files):
        r, c = divmod(i, cols)
        x = PAD + c * (cell + PAD)
        y = PAD + title_h + r * (cell + LABEL_H + PAD)
        try:
            img = Image.open(path).convert("RGB")
        except OSError as exc:
            draw.text((x, y), f"读取失败: {path.name}", fill=DIM, font=label_font)
            print(f"[contact] 跳过 {path}: {exc}", file=sys.stderr)
            continue
        img.thumbnail((cell, cell), Image.LANCZOS)
        ox = x + (cell - img.width) // 2
        oy = y + (cell - img.height) // 2
        sheet.paste(img, (ox, oy))
        label = path.stem
        if len(label) > 48:
            label = label[:45] + "..."
        tw = draw.textlength(label, font=label_font)
        draw.text((x + max(0, (cell - tw) // 2), y + cell + 4), label, fill=DIM, font=label_font)

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out, optimize=True)
    print(f"[contact] {len(files)} 张 -> {out.resolve()} ({sheet.width}x{sheet.height})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
