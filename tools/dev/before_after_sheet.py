#!/usr/bin/env python3
"""改前 / 改后并排对照图（UI 验收判读用）。

用法：
  单对：python tools/dev/before_after_sheet.py <改前图> <改后图> <输出.png> [--box x0,y0,x1,y1 …]
                                              [--scale 2] [--horizontal] [--title 标题]
  成批：python tools/dev/before_after_sheet.py --before-dir <改前目录> --after-dir <改后目录> --out-dir <输出目录>
                                              [--box x0,y0,x1,y1 …] [--scale 2] [--horizontal] [--pattern *.png]

约定：
  - 两图取同一矩形（`--box`，可多个；不给就是整图），左右并排或上下叠放，各贴「改前 / 改后」标签；
  - 成批模式按文件名配对（改前目录里每个图在改后目录里找同名），缺配对的跳过并报出来；
  - `--scale` 整数倍最近邻放大（默认 1 = 原尺寸）——判字号 / 裁字 / 相叠要看真实像素；
  - 默认取「长边较短」的排布（读图工具按长边缩放）：整图对照自然上下叠，宽扁的局部自然左右并排；
    `--horizontal` 强制左右并排。

为什么是工装：字号 / 布局类整改的验收要求「与改前并排的对照图」，逐对 手写 PIL 拼图是重复手搓；
两图同一矩形并排，差在哪一眼可比（AGENTS「工位按 AI 的最优操作方式改造」）。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

PAD = 8
LABEL_H = 20
GAP = 8
BG = (18, 16, 14)
FG = (232, 228, 220)
DIM = (150, 145, 138)
BEFORE = "改前"
AFTER = "改后"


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


def _crop(img: Image.Image, box: tuple[int, int, int, int], scale: int) -> Image.Image:
    x0, y0, x1, y1 = box
    tile = img.crop((max(0, x0), max(0, y0), min(img.width, x1), min(img.height, y1)))
    if scale != 1:
        tile = tile.resize((tile.width * scale, tile.height * scale), Image.NEAREST)
    return tile


def _pair(before: Image.Image, after: Image.Image, boxes: list, scale: int, horizontal: bool,
          out: Path, name: str) -> None:
    """一张对照图：每个 box 一组（改前 | 改后）。boxes = [(标签, (x0, y0, x1, y1))]。
    左右并排＝一组一行、组间竖叠；上下叠放＝组内先改前后改后，组间同样竖叠。"""
    font = _font(13)
    groups = [(label, _crop(before, box, scale), _crop(after, box, scale)) for label, box in boxes]

    def size(axis_is_x: bool) -> tuple[int, int]:
        rows = []
        for _, b, a in groups:
            if axis_is_x:
                rows.append((PAD + b.width + GAP + a.width + PAD, LABEL_H + max(b.height, a.height) + PAD))
            else:
                rows.append((PAD + max(b.width, a.width) + PAD,
                             LABEL_H + b.height + GAP + LABEL_H + a.height + GAP + PAD - GAP))
        return (max(w for w, _ in rows), sum(h for _, h in rows) + PAD)

    wide = size(True)
    tall = size(False)
    axis_is_x = horizontal or max(wide) <= max(tall)
    width, height = size(axis_is_x)
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    y = PAD
    for label, b, a in groups:
        tag_label = f"{name} {label}".strip()
        if axis_is_x:
            x = PAD
            for tag, tile in ((BEFORE, b), (AFTER, a)):
                draw.text((x, y), f"{tag} {tag_label}", fill=FG if tag == AFTER else DIM, font=font)
                sheet.paste(tile, (x, y + LABEL_H))
                x += tile.width + GAP
            y += LABEL_H + max(b.height, a.height) + PAD
        else:
            for tag, tile in ((BEFORE, b), (AFTER, a)):
                draw.text((PAD, y), f"{tag} {tag_label}", fill=FG if tag == AFTER else DIM, font=font)
                sheet.paste(tile, (PAD, y + LABEL_H))
                y += LABEL_H + tile.height + GAP
            y += PAD - GAP
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out, optimize=True)
    print(f"[before_after] {name} -> {out.resolve()} ({sheet.width}x{sheet.height}，{'左右' if axis_is_x else '上下'})")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("before", nargs="?", help="改前图")
    ap.add_argument("after", nargs="?", help="改后图")
    ap.add_argument("out", nargs="?", help="输出 PNG")
    ap.add_argument("--before-dir", help="成批：改前目录")
    ap.add_argument("--after-dir", help="成批：改后目录")
    ap.add_argument("--out-dir", help="成批：输出目录")
    ap.add_argument("--pattern", default="*.png")
    ap.add_argument("--box", action="append", default=[], type=_parse_box, help="x0,y0,x1,y1（两图同一矩形，可多个）")
    ap.add_argument("--scale", type=int, default=1, help="整数倍放大（默认 1 = 原尺寸）")
    ap.add_argument("--horizontal", action="store_true", help="强制左右并排（默认取长边较短的排布）")
    ap.add_argument("--title", default="", help="标签里附加的说明")
    args = ap.parse_args()
    scale = max(1, args.scale)

    def load(path: Path) -> Image.Image | None:
        try:
            return Image.open(path).convert("RGB")
        except OSError as exc:
            print(f"[before_after] 读不了 {path}: {exc}", file=sys.stderr)
            return None

    def boxes_of(b: Image.Image, a: Image.Image) -> list:
        return args.box or [(0, 0, min(b.width, a.width), min(b.height, a.height))]

    def labels(boxes: list) -> list:
        # 给了 --box 才贴坐标；--title 一律贴在标签尾
        return [((f"{x0},{y0}-{x1},{y1}" if args.box else "") + (f" {args.title}" if args.title else "")).strip()
                for x0, y0, x1, y1 in boxes]

    batch = bool(args.before_dir or args.after_dir or args.out_dir)
    if batch:
        if not (args.before_dir and args.after_dir and args.out_dir):
            ap.error("成批模式要同时给 --before-dir / --after-dir / --out-dir")
        src, dst, out_dir = Path(args.before_dir), Path(args.after_dir), Path(args.out_dir)
        if not src.is_dir() or not dst.is_dir():
            print("[before_after] --before-dir / --after-dir 须是目录", file=sys.stderr)
            return 2
        out_dir.mkdir(parents=True, exist_ok=True)
        made = skipped = 0
        for bp in sorted(p for p in src.glob(args.pattern) if p.is_file()):
            ap_ = dst / bp.name
            if not ap_.is_file():
                print(f"[before_after] 改后目录缺同名图，跳过：{bp.name}", file=sys.stderr)
                skipped += 1
                continue
            b, a = load(bp), load(ap_)
            if b is None or a is None:
                return 2
            boxes = boxes_of(b, a)
            _pair(b, a, list(zip(labels(boxes), boxes)), scale, args.horizontal, out_dir / bp.name, bp.stem)
            made += 1
        print(f"[before_after] 成批 {made} 对，跳过 {skipped} -> {out_dir.resolve()}")
        return 0 if made else 2

    if len([a for a in (args.before, args.after, args.out) if a]) != 3:
        ap.error("单对模式：<改前图> <改后图> <输出.png>（成批用 --before-dir / --after-dir / --out-dir）")
    b, a = load(Path(args.before)), load(Path(args.after))
    if b is None or a is None:
        return 2
    boxes = boxes_of(b, a)
    _pair(b, a, list(zip(labels(boxes), boxes)), scale, args.horizontal, Path(args.out), Path(args.before).stem)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
