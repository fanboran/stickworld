#!/usr/bin/env python3
"""全库图片审阅页构建器（一次性工装）。

扫描主库 + 各 worktree 的项目产图根，按内容哈希去重，生成 360px WebP 缩略图，
产出 portfolio-review/ 下的 data.js（清单）与 thumbs/（缩略图）。
页面本身（index.html / style.css / app.js）是静态文件，不由此脚本改写。

用法：
    python tools/dev/image_review_build.py
    python tools/dev/image_review_build.py --workers 4 --thumb 360
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import sys
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

from PIL import Image, ImageFile

ImageFile.LOAD_TRUNCATED_IMAGES = True
Image.MAX_IMAGE_PIXELS = None

ROOT = Path(r"F:\VSCode\stickworld")
OUT = ROOT / "portfolio-review"
THUMBS = OUT / "thumbs"

EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"}
SKIP_DIRS = {".godot", "__pycache__", "node_modules", "external", "export", ".git"}

# 只收「截图 / 验收图 / 渲染图」产图根。
# 运行时资产（stick-world/assets、modules/**/assets、config/strategic_map）明确排除：
# 作品集挑的是能直接看的画面，不是游戏加载的贴图与地图数据。
BASE_ROOTS = [
    ROOT / "docs",
    ROOT / "temp",
    ROOT / "stick-world" / "temp",
]

RUNTIME_MARKERS = ("stick-world/assets/", "stick-world/modules/", "stick-world/config/")


def collect_roots() -> list[Path]:
    roots = list(BASE_ROOTS)
    wt_root = ROOT / ".temp"
    if wt_root.is_dir():
        for wt in sorted(wt_root.iterdir()):
            if not wt.is_dir():
                continue
            for sub in ("temp", "stick-world/temp", "docs/images"):
                p = wt / sub
                if p.is_dir():
                    roots.append(p)
    return [p for p in roots if p.is_dir()]


def iter_images() -> list[Path]:
    result: list[Path] = []
    for root in collect_roots():
        for dp, dn, fn in os.walk(root):
            dn[:] = [d for d in dn if d not in SKIP_DIRS]
            for name in fn:
                if name.endswith(".import"):
                    continue
                if Path(name).suffix.lower() in EXTS:
                    p = Path(dp) / name
                    rel = p.relative_to(ROOT).as_posix()
                    if any(marker in rel for marker in RUNTIME_MARKERS):
                        continue
                    result.append(p)
    return result


def process_one(path_str: str, thumb_px: int, thumb_dir_str: str) -> dict:
    p = Path(path_str)
    try:
        data = p.read_bytes()
        digest = hashlib.sha1(data).hexdigest()
        with Image.open(io.BytesIO(data)) as im:
            im.seek(0)
            width, height = im.size
            has_alpha = im.mode in ("RGBA", "LA") or (
                im.mode == "P" and "transparency" in im.info
            )
            im = im.convert("RGBA" if has_alpha else "RGB")
            im.thumbnail((thumb_px, thumb_px), Image.LANCZOS)
            thumb = Path(thumb_dir_str) / f"{digest[:16]}.webp"
            if not thumb.exists():
                im.save(thumb, "WEBP", quality=72, method=4)
        st = p.stat()
        return {
            "ok": True,
            "path": str(p),
            "hash": digest,
            "w": width,
            "h": height,
            "size": st.st_size,
            "mtime": int(st.st_mtime),
        }
    except Exception as exc:  # noqa: BLE001 - 单张失败不应中断整批
        return {"ok": False, "path": path_str, "error": repr(exc)}


def rel_posix(p: Path) -> str:
    return p.relative_to(ROOT).as_posix()


def path_priority(rel: str) -> int:
    if rel.startswith("docs/"):
        return 0
    if rel.startswith("temp/"):
        return 1
    if rel.startswith("stick-world/temp/"):
        return 2
    if rel.startswith("stick-world/assets/"):
        return 3
    if rel.startswith("stick-world/config/"):
        return 4
    if rel.startswith(".temp/"):
        return 5
    return 6


def source_group(rel: str) -> str:
    if rel.startswith("docs/"):
        return "文档"
    if rel.startswith("temp/"):
        return "主临时"
    if rel.startswith("stick-world/temp/"):
        return "工程临时"
    if rel.startswith("stick-world/assets/"):
        return "游戏资产"
    if rel.startswith("stick-world/config/"):
        return "战略图"
    if rel.startswith(".temp/"):
        parts = rel.split("/")
        wt = parts[1] if len(parts) > 1 else "worktree"
        if "/docs/" in rel:
            return f"{wt} · 文档"
        if "/stick-world/temp/" in rel:
            return f"{wt} · 工程"
        return f"{wt} · 临时"
    return "其他"


def branch_of(rel: str) -> str:
    if rel.startswith(".temp/"):
        parts = rel.split("/")
        return parts[1] if len(parts) > 1 else "worktree"
    return "main"


def kind_of(rel: str, group: str) -> str:
    low = rel.lower()
    name = low.rsplit("/", 1)[-1]
    if (
        "icon" in low
        or name.startswith(("icon_", "mot_", "_z_"))
        or "icons-fresh" in low
        or "icons-blender" in low
    ):
        return "icon"
    if any(
        k in low
        for k in (
            "stroke_ref",
            "pycheck",
            "/ref/",
            "_ref.",
            "mask",
            "alpha",
            "_id.",
            "_ink.",
            "_shade.",
            "reference",
        )
    ):
        return "reference"
    if any(
        k in low
        for k in (
            "dbg",
            "probe",
            "test",
            "crop",
            "diff",
            "compare",
            "check",
            "debug",
            "before_after",
            "before/",
            "after/",
        )
    ):
        return "debug"
    if any(
        k in low
        for k in (
            "worldgen",
            "strategic_map",
            "fields_preview",
            "states_v2",
            "settlements_preview",
            "blob_v2",
            "city_preview",
            "city_partition",
            "palette_",
            "terrain",
            "road_",
            "river_",
            "l1_",
            "l2_",
            "l3_",
        )
    ):
        return "map"
    if any(
        k in low
        for k in (
            "gallery",
            "bake",
            "blender",
            "facade",
            "plaster",
            "compose",
            "assembler",
            "material",
            "prop",
            "interior",
            "daynight",
            "ground",
            "nature",
            "shell_",
        )
    ):
        return "render"
    if any(
        k in low
        for k in (
            "shots",
            "shot_",
            "screen",
            "capture",
            "demo",
            "hud",
            "full-game",
            "weather",
            "narrative",
            "codex",
            "settlement",
            "ui-",
        )
    ):
        return "screenshot"
    if group == "游戏资产":
        return "asset"
    return "other"


def score_of(rel: str, group: str, kind: str, w: int, h: int, mtime: int) -> int:
    score = 0
    if group == "文档":
        score += 100
    if "gallery" in rel.lower():
        score += 30
    if "weather" in rel.lower() or "full-game" in rel.lower():
        score += 25
    if kind == "screenshot":
        score += 50
    elif kind == "render":
        score += 40
    elif kind == "map":
        score += 30
    elif kind == "icon":
        score += 12
    elif kind in ("reference", "debug"):
        score -= 60
    if w >= 1280 and h >= 720:
        score += 20
    if w >= 1900:
        score += 10
    if w * h >= 1_500_000:
        score += 10
    area = max(w * h, 1)
    if 0.2 <= w / h <= 5.0:
        score += 5
    # 近两周的产物优先（2026-11-16 起）
    if mtime >= 1763337600:
        score += 15
    return score


def build(args: argparse.Namespace) -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    THUMBS.mkdir(parents=True, exist_ok=True)
    files = iter_images()
    print(f"[scan] {len(files)} images in project roots", flush=True)
    if not files:
        print("[scan] empty", flush=True)
        return 1

    started = time.time()
    results: list[dict] = []
    errors: list[dict] = []
    with ProcessPoolExecutor(max_workers=args.workers) as pool:
        futures = [
            pool.submit(process_one, str(p), args.thumb, str(THUMBS)) for p in files
        ]
        for i, fut in enumerate(as_completed(futures), 1):
            res = fut.result()
            if res.get("ok"):
                results.append(res)
            else:
                errors.append(res)
            if i % 200 == 0 or i == len(futures):
                elapsed = time.time() - started
                rate = i / elapsed if elapsed else 0
                eta = (len(futures) - i) / rate if rate else 0
                print(
                    f"[thumb] {i}/{len(futures)}  {rate:.1f}/s  ETA {eta:.0f}s",
                    flush=True,
                )

    # 按内容哈希去重；同一张图保留路径优先级最高的一份。
    by_hash: dict[str, list[dict]] = {}
    for res in results:
        by_hash.setdefault(res["hash"], []).append(res)

    images: list[dict] = []
    for digest, group in by_hash.items():
        for item in group:
            item["rel"] = rel_posix(Path(item["path"]))
        group.sort(key=lambda x: (path_priority(x["rel"]), len(x["rel"]), -x["mtime"]))
        head = group[0]
        rel = head["rel"]
        src = source_group(rel)
        kind = kind_of(rel, src)
        w, h = head["w"], head["h"]
        images.append(
            {
                "id": digest[:16],
                "thumb": f"thumbs/{digest[:16]}.webp",
                "path": rel,
                "abs": head["path"].replace("\\", "/"),
                "dupes": [x["rel"] for x in group[1:]],
                "source": src,
                "branch": branch_of(rel),
                "kind": kind,
                "w": w,
                "h": h,
                "size": head["size"],
                "mtime": head["mtime"],
                "score": score_of(rel, src, kind, w, h, head["mtime"]),
            }
        )

    images.sort(key=lambda x: (-x["score"], -x["mtime"], x["path"]))
    counts: dict[str, int] = {}
    for im in images:
        counts[im["kind"]] = counts.get(im["kind"], 0) + 1

    data = {
        "generated": time.strftime("%Y-%m-%d %H:%M:%S"),
        "root": str(ROOT).replace("\\", "/"),
        "total": len(images),
        "kinds": counts,
        "images": images,
    }
    data_js = OUT / "data.js"
    data_js.write_text(
        "window.REVIEW_DATA=" + json.dumps(data, ensure_ascii=False, separators=(",", ":")) + ";",
        encoding="utf-8",
    )
    (OUT / "manifest.json").write_text(
        json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8"
    )
    print(
        f"[done] {len(images)} unique images, {len(errors)} errors, "
        f"{data_js.stat().st_size / 1024 / 1024:.1f} MB data.js",
        flush=True,
    )
    if errors:
        print("[errors] first 10:", flush=True)
        for err in errors[:10]:
            print("  ", err["path"], err["error"], flush=True)
    return 0


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--thumb", type=int, default=360)
    args = parser.parse_args()
    raise SystemExit(build(args))


if __name__ == "__main__":
    main()
