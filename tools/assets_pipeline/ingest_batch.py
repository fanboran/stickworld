#!/usr/bin/env python3
"""视觉资产原始版入库（手动压缩包 / 目录 / 未来 API 直出共用同一入口）。

用法：
    python tools/assets_pipeline/ingest_batch.py \
        --source F:/Downloads/xxx.zip \
        --type UI图标 --batch 风格统一第一波_128 \
        --via manual \
        --ref stick-world/assets/icons/齿轮_128.png ...

行为：
- 把源图片/压缩包原样复制到 stick-world/assets/_raw/视觉/<type>/<batch>/originals/；
- 压缩包额外原样保留到 <batch>/source/；
- 在 tools/assets_pipeline/batches/<type>_<batch>.md 写批次登记（含尺寸、字节、sha256）；
- 只增不改：同批次已存在且内容不一致时拒绝覆盖，内容一致则幂等通过。
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import os
import pathlib
import shutil
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
RAW_ROOT = ROOT / "stick-world" / "assets" / "_raw" / "视觉"
BATCH_ROOT = ROOT / "tools" / "assets_pipeline" / "batches"
TYPES = ("概念设计", "PBR", "UI图标")
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".bmp", ".tif", ".tiff"}


def sha256(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def image_info(path: pathlib.Path) -> tuple[str, str]:
    """返回 (尺寸, 模式)；Pillow 不可用时返回占位。"""
    try:
        from PIL import Image  # type: ignore
    except Exception:
        return ("?", "?")
    try:
        with Image.open(path) as im:
            return (f"{im.width}x{im.height}", im.mode)
    except Exception as exc:  # 损坏图仍保留原文件，但登记里标出来
        return ("读取失败", str(exc))


def collect_from_zip(zip_path: pathlib.Path) -> tuple[list[tuple[str, bytes]], dict]:
    entries = []
    seen = set()
    with zipfile.ZipFile(zip_path) as z:
        for info in z.infolist():
            if info.is_dir():
                continue
            name = info.filename.replace("\\", "/").split("/")[-1]
            if not name or name in (".", ".."):
                raise SystemExit(f"非法文件名：{info.filename!r}")
            if pathlib.Path(name).suffix.lower() not in IMAGE_EXTS:
                raise SystemExit(f"压缩包内含非图片文件：{info.filename!r}")
            if name in seen:
                raise SystemExit(f"压缩包内重名文件：{name!r}")
            seen.add(name)
            entries.append((name, z.read(info)))
    return entries, {"archive_name": zip_path.name}


def collect_from_sources(sources: list[str]) -> tuple[list[tuple[str, bytes]], dict]:
    entries = []
    seen = set()
    meta = {}
    for src in sources:
        p = pathlib.Path(src)
        if not p.exists():
            raise SystemExit(f"源路径不存在：{src}")
        if p.is_file() and p.suffix.lower() == ".zip":
            z_entries, z_meta = collect_from_zip(p)
            entries.extend(z_entries)
            meta.update(z_meta)
            for name, _ in z_entries:
                if name in seen:
                    raise SystemExit(f"多个源之间重名：{name!r}")
                seen.add(name)
            continue
        files = [p] if p.is_file() else sorted(x for x in p.rglob("*") if x.is_file())
        for f in files:
            if f.suffix.lower() not in IMAGE_EXTS:
                continue
            name = f.name
            if name in seen:
                raise SystemExit(f"多个源之间重名：{name!r}")
            seen.add(name)
            entries.append((name, f.read_bytes()))
    if not entries:
        raise SystemExit("未找到任何图片文件")
    return entries, meta


def build_manifest(type_name: str, batch: str, via: str, source_desc: str,
                   out_dir: pathlib.Path, refs: list[tuple[str, str]],
                   files: list[dict], note: str) -> str:
    lines = [
        f"# 批次：{type_name} / {batch}",
        "",
        f"- 日期：{datetime.date.today().isoformat()}",
        f"- 入口：{'API 直出' if via == 'api' else '手动转交'}（{source_desc}）",
        f"- 原图目录：`{out_dir.relative_to(ROOT).as_posix()}/originals/`",
        f"- 状态：原始版已入库（待验收 / 派生）",
    ]
    if note:
        lines.append(f"- 备注：{note}")
    lines += ["", "## 参考图（入参原图）", ""]
    if refs:
        lines += ["| 路径 | sha256 |", "|---|---|"]
        lines += [f"| `{p}` | `{h}` |" for p, h in refs]
    else:
        lines.append("待补：请在批次登记里补上参考图仓库路径与 sha256。")
    lines += ["", "## 原始输出（只增不改）", "",
              "| 文件 | 尺寸 | 模式 | 字节 | sha256 |", "|---|---|---|---:|---|"]
    for f in files:
        lines.append(f"| `{f['name']}` | {f['size']} | {f['mode']} | {f['bytes']} | `{f['sha256']}` |")
    lines += ["", "## 派生命令（后续）", "",
              "- 原始版是唯一来源；缩放、通道拆分、压缩后的成品放正式 assets 路径，不覆盖本目录。", ""]
    return "\n".join(lines)


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="视觉资产原始版入库（手动压缩包/目录/API 直出共用入口）")
    ap.add_argument("--source", nargs="+", required=True, help="压缩包、图片目录或图片文件")
    ap.add_argument("--type", required=True, choices=TYPES, help="资产类型")
    ap.add_argument("--batch", required=True, help="批次短名，如 风格统一第一波_128")
    ap.add_argument("--via", choices=("manual", "api"), default="manual", help="入口方式")
    ap.add_argument("--ref", action="append", default=[], help="参考图仓库路径，可重复")
    ap.add_argument("--note", default="", help="批次备注")
    args = ap.parse_args()

    if "/" in args.batch or "\\" in args.batch or ".." in args.batch:
        raise SystemExit("batch 名不能包含路径分隔符")
    entries, meta = collect_from_sources(args.source)
    out_dir = RAW_ROOT / args.type / args.batch
    orig_dir = out_dir / "originals"
    orig_dir.mkdir(parents=True, exist_ok=True)

    # 既有批次检查：只允许幂等重跑，不允许覆盖旧原始版
    existing = {p.name: sha256(p) for p in orig_dir.glob("*") if p.is_file()}
    incoming = {name: hashlib.sha256(data).hexdigest() for name, data in entries}
    if existing and existing != incoming:
        raise SystemExit(f"批次已存在且内容不一致，拒绝覆盖：{orig_dir}")
    if not existing:
        for name, data in entries:
            (orig_dir / name).write_bytes(data)
        for src in args.source:
            p = pathlib.Path(src)
            if p.is_file() and p.suffix.lower() == ".zip":
                src_dir = out_dir / "source"
                src_dir.mkdir(exist_ok=True)
                shutil.copy2(p, src_dir / p.name)

    refs = []
    for ref in args.ref:
        rp = (ROOT / ref) if not pathlib.Path(ref).is_absolute() else pathlib.Path(ref)
        if not rp.exists():
            raise SystemExit(f"参考图不存在：{ref}")
        try:
            rel = rp.resolve().relative_to(ROOT.resolve()).as_posix()
        except ValueError:
            rel = rp.as_posix()
        refs.append((rel, sha256(rp)))

    files = []
    for name, data in sorted(entries):
        p = orig_dir / name
        size, mode = image_info(p)
        files.append({"name": name, "size": size, "mode": mode, "bytes": len(data),
                      "sha256": incoming[name]})
    source_desc = ", ".join(
        (pathlib.Path(s).name if pathlib.Path(s).suffix.lower() == ".zip" else s) for s in args.source
    )
    manifest = build_manifest(args.type, args.batch, args.via, source_desc, out_dir, refs, files, args.note)
    BATCH_ROOT.mkdir(parents=True, exist_ok=True)
    mp = BATCH_ROOT / f"{args.type}_{args.batch}.md"
    mp.write_text(manifest, encoding="utf-8")

    print(f"OK  originals: {orig_dir}  ({len(entries)} files)")
    print(f"OK  manifest : {mp}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
