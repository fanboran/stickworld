#!/usr/bin/env python3
"""把 2×2 透明底图标网格切成 128×128 单图标。

约定：输入文件名形如 `01_原木_木材_木板_木梁_2x2.png`，下划线分隔的顺序即
左上、右上、左下、右下四个图标的名称。每格裁到 alpha 包围盒，加留白居中，
LANCZOS 缩到 128×128 RGBA。

用法：
    python tools/assets_pipeline/slice_icon_grid.py --source <网格目录或zip> --out <输出目录>
"""
from __future__ import annotations

import argparse
import pathlib
import sys
import zipfile

from PIL import Image

CANVAS = 128
ALPHA_THRESHOLD = 8
PADDING_RATIO = 0.08


def parse_names(filename: str) -> list[str] | None:
    stem = pathlib.Path(filename).stem
    if not stem.endswith("_2x2"):
        return None
    body = stem[:-4]
    parts = body.split("_")
    if len(parts) < 2:
        return None
    # 去掉开头的序号
    if parts[0].isdigit():
        parts = parts[1:]
    return parts if len(parts) == 4 else None


def slice_one(grid: Image.Image, out_dir: pathlib.Path, names: list[str]) -> list[pathlib.Path]:
    rgba = grid.convert("RGBA")
    w, h = rgba.size
    cw, ch = w // 2, h // 2
    boxes = [(0, 0, cw, ch), (cw, 0, w, ch), (0, ch, cw, h), (cw, ch, w, h)]
    written = []
    for idx, (name, box) in enumerate(zip(names, boxes)):
        cell = rgba.crop(box)
        alpha = cell.getchannel("A").point(lambda v: 255 if v > ALPHA_THRESHOLD else 0)
        bbox = alpha.getbbox()
        if not bbox:
            raise SystemExit(f"网格第 {idx + 1} 格为空：{name}")
        obj = cell.crop(bbox)
        ow, oh = obj.size
        side = int(max(ow, oh) * (1 + 2 * PADDING_RATIO))
        canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        canvas.alpha_composite(obj, ((side - ow) // 2, (side - oh) // 2))
        canvas = canvas.resize((CANVAS, CANVAS), Image.LANCZOS)
        dst = out_dir / f"{name}_{CANVAS}.png"
        canvas.save(dst)
        written.append(dst)
    return written


def collect_grids(source: str) -> list[tuple[str, bytes]]:
    p = pathlib.Path(source)
    if not p.exists():
        raise SystemExit(f"source 不存在：{source}")
    if p.is_file() and p.suffix.lower() == ".zip":
        z = zipfile.ZipFile(p)
        items = []
        for info in z.infolist():
            if info.is_dir():
                continue
            name = info.filename.replace("\\", "/").split("/")[-1]
            if name.lower().endswith(".png"):
                items.append((name, z.read(info)))
        return items
    if p.is_file() and p.suffix.lower() == ".png":
        return [(p.name, p.read_bytes())]
    if p.is_dir():
        return [(x.name, x.read_bytes()) for x in sorted(p.glob("*.png"))]
    raise SystemExit(f"不支持的 source：{source}")


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="2×2 透明底图标网格切图")
    ap.add_argument("--source", required=True, help="网格目录、zip 或单张 png")
    ap.add_argument("--out", required=True, help="输出目录")
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    # 允许直接从文件读入字节；临时写入内存
    import io
    count = 0
    for fname, data in collect_grids(args.source):
        names = parse_names(fname)
        if not names:
            print("skip", fname)
            continue
        grid = Image.open(io.BytesIO(data))
        written = slice_one(grid, out, names)
        count += len(written)
        print(fname, "->", ", ".join(p.name for p in written))
    if count == 0:
        raise SystemExit("没有找到 *_2x2.png 网格")
    print(f"OK {count} icons -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
