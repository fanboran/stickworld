#!/usr/bin/env python3
"""把 2×2 图标网格（支持原生透明底或纯白/纯色底）切成 128×128 透明 RGBA 单图标。

约定：输入文件名形如 `01_原木_木材_木板_木梁_2x2.png`，下划线分隔的顺序即
左上、右上、左下、右下四个图标的名称（支持带分类前缀，如 `技能-近战` 会写为 `技能_近战_128.png`）。
每格裁到内容包围盒，加留白居中，LANCZOS 缩到 128×128 RGBA；若源图不带透明通道，
启用 `--remove-bg` 可从四角自动泛洪抠去纯色背景并对深色描边做去白边反预乘。

用法：
    python tools/assets_pipeline/slice_icon_grid.py --source <网格目录或zip> --out <输出目录> [--remove-bg] [--preview <审阅图.png>]
"""
from __future__ import annotations

import argparse
import collections
import io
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
    if parts[0].isdigit():
        parts = parts[1:]
    if len(parts) != 4:
        return None
    return [p.replace("-", "_") for p in parts]


def remove_solid_bg_flood(cell: Image.Image, tolerance: int = 34) -> Image.Image:
    """从四条边角泛洪去除纯色背景，并对紧邻深色描边的 1~2px 半透明白边做去毛边处理。"""
    rgba = cell.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()

    # 采样四角 4x4 中位背景色
    samples = []
    for sx in (0, 1, w - 2, w - 1):
        for sy in (0, 1, h - 2, h - 1):
            r, g, b, a = px[sx, sy]
            if a > 0:
                samples.append((r, g, b))
    if not samples:
        return rgba
    bg_r = sum(c[0] for c in samples) // len(samples)
    bg_g = sum(c[1] for c in samples) // len(samples)
    bg_b = sum(c[2] for c in samples) // len(samples)

    def dist(r: int, g: int, b: int) -> int:
        return max(abs(r - bg_r), abs(g - bg_g), abs(b - bg_b))

    visited = bytearray(w * h)
    q = collections.deque()

    def seed_pt(x: int, y: int) -> None:
        idx = y * w + x
        if visited[idx]:
            return
        r, g, b, a = px[x, y]
        if a <= ALPHA_THRESHOLD or dist(r, g, b) <= tolerance:
            visited[idx] = 1
            q.append((x, y))

    for x in range(w):
        seed_pt(x, 0)
        seed_pt(x, h - 1)
    for y in range(h):
        seed_pt(0, y)
        seed_pt(w - 1, y)

    while q:
        x, y = q.popleft()
        px[x, y] = (0, 0, 0, 0)
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h:
                idx = ny * w + nx
                if not visited[idx]:
                    r, g, b, a = px[nx, ny]
                    if a <= ALPHA_THRESHOLD or dist(r, g, b) <= tolerance:
                        visited[idx] = 1
                        q.append((nx, ny))

    # 反白边去毛边：紧邻透明背景的浅色过渡像素按亮度转线性 alpha 并向深墨色还原
    soft_tol = tolerance * 3
    fringe = []
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if (px[x - 1, y][3] == 0 or px[x + 1, y][3] == 0
                    or px[x, y - 1][3] == 0 or px[x, y + 1][3] == 0):
                d = dist(r, g, b)
                if d < soft_tol:
                    new_a = max(0, min(255, int(255 * d / soft_tol)))
                    if new_a <= 10:
                        fringe.append((x, y, (0, 0, 0, 0)))
                    else:
                        alpha_f = new_a / 255.0
                        nr = max(0, min(255, int((r - bg_r * (1.0 - alpha_f)) / alpha_f)))
                        ng = max(0, min(255, int((g - bg_g * (1.0 - alpha_f)) / alpha_f)))
                        nb = max(0, min(255, int((b - bg_b * (1.0 - alpha_f)) / alpha_f)))
                        fringe.append((x, y, (nr, ng, nb, new_a)))
    for x, y, val in fringe:
        px[x, y] = val
    return rgba


def _needs_bg_removal(rgba: Image.Image) -> bool:
    w, h = rgba.size
    corners = [rgba.getpixel((0, 0))[3], rgba.getpixel((w - 1, 0))[3],
               rgba.getpixel((0, h - 1))[3], rgba.getpixel((w - 1, h - 1))[3]]
    return all(a > 240 for a in corners)


def slice_one(grid: Image.Image, out_dir: pathlib.Path, names: list[str],
              remove_bg: bool = False) -> list[pathlib.Path]:
    rgba = grid.convert("RGBA")
    w, h = rgba.size
    cw, ch = w // 2, h // 2
    boxes = [(0, 0, cw, ch), (cw, 0, w, ch), (0, ch, cw, h), (cw, ch, w, h)]
    written = []
    for idx, (name, box) in enumerate(zip(names, boxes)):
        cell = rgba.crop(box)
        if remove_bg or _needs_bg_removal(cell):
            cell = remove_solid_bg_flood(cell)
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


def build_qa_sheet(paths: list[pathlib.Path], out_png: pathlib.Path) -> None:
    """生成暗底+浅底双拼审阅表，肉眼检查是否有白边、裁切异常或风格漂移。"""
    if not paths:
        return
    cols = min(8, len(paths))
    rows = (len(paths) + cols - 1) // cols
    cell = 144
    sheet = Image.new("RGB", (cols * cell, rows * cell * 2), (14, 16, 22))
    # 下半区铺暖纸浅底，检验深色轮廓在亮底上的表现
    light_bg = Image.new("RGB", (cols * cell, rows * cell), (242, 234, 218))
    sheet.paste(light_bg, (0, rows * cell))
    for i, p in enumerate(paths):
        im = Image.open(p).convert("RGBA")
        r, c = divmod(i, cols)
        x = c * cell + (cell - CANVAS) // 2
        y_dark = r * cell + (cell - CANVAS) // 2
        y_light = (rows + r) * cell + (cell - CANVAS) // 2
        sheet.paste(im, (x, y_dark), im)
        sheet.paste(im, (x, y_light), im)
    out_png.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_png)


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
    ap = argparse.ArgumentParser(description="2×2 图标网格切图（支持透明底与自动去纯色底）")
    ap.add_argument("--source", required=True, help="网格目录、zip 或单张 png")
    ap.add_argument("--out", required=True, help="输出目录")
    ap.add_argument("--remove-bg", action="store_true", help="强制对纯色底网格执行泛洪抠图与反白边")
    ap.add_argument("--preview", default="", help="可选：输出暗/浅双底审阅拼图路径")
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    all_written: list[pathlib.Path] = []
    for fname, data in collect_grids(args.source):
        names = parse_names(fname)
        if not names:
            print("skip", fname)
            continue
        grid = Image.open(io.BytesIO(data))
        written = slice_one(grid, out, names, remove_bg=args.remove_bg)
        all_written.extend(written)
        print(fname, "->", ", ".join(p.name for p in written))
    if not all_written:
        raise SystemExit("没有找到 *_2x2.png 网格")
    if args.preview:
        build_qa_sheet(all_written, pathlib.Path(args.preview))
        print(f"QA sheet -> {args.preview}")
    print(f"OK {len(all_written)} icons -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
