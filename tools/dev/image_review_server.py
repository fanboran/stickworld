#!/usr/bin/env python3
"""图片审阅台本地服务器：静态文件 + 标记落盘 + 待删移出。

- POST /save-review        把导出文件写到 portfolio-review/exports/<时间戳>/
- GET  /load-marks         读 portfolio-review/marks.json
- POST /save-marks         写 portfolio-review/marks.json（页面标记服务端备份）
- POST /move-review-trash  把待删文件/目录移到 F:\\VSCode\\stickworld-废弃图片，
                           保留相对路径；移完裁剪 data.js/manifest，页面刷新即消失
"""

from __future__ import annotations

import json
import shutil
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(r"F:\VSCode\stickworld")
REVIEW = ROOT / "portfolio-review"
OUT_ROOT = REVIEW / "exports"
MARKS = REVIEW / "marks.json"
TRASH_ROOT = Path(r"F:\VSCode\stickworld-废弃图片")


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def end_headers(self):
        if self.path.endswith((".html", ".js", ".css")):
            self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def send_json(self, code: int, payload: dict) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_json(self) -> dict:
        length = int(self.headers.get("Content-Length", "0"))
        return json.loads(self.rfile.read(length).decode("utf-8"))

    def do_GET(self):
        if self.path.split("?", 1)[0].rstrip("/") == "/load-marks":
            if MARKS.exists():
                try:
                    self.send_json(200, json.loads(MARKS.read_text(encoding="utf-8")))
                    return
                except Exception as exc:  # noqa: BLE001
                    self.send_json(500, {"ok": False, "error": repr(exc)})
                    return
            self.send_json(200, {"status": {}, "folderStatus": {}})
            return
        super().do_GET()

    def do_POST(self):
        route = self.path.split("?", 1)[0].rstrip("/")
        try:
            payload = self.read_json()
        except Exception as exc:  # noqa: BLE001
            self.send_json(400, {"ok": False, "error": f"bad json: {exc!r}"})
            return

        if route == "/save-review":
            self.handle_save_review(payload)
        elif route == "/save-marks":
            self.handle_save_marks(payload)
        elif route == "/move-review-trash":
            self.handle_move_trash(payload)
        else:
            self.send_error(404, "not found")

    # ---------- marks ----------

    def handle_save_marks(self, payload: dict) -> None:
        MARKS.parent.mkdir(parents=True, exist_ok=True)
        MARKS.write_text(
            json.dumps(
                {
                    "updated": time.strftime("%Y-%m-%d %H:%M:%S"),
                    "status": payload.get("status") or {},
                    "folderStatus": payload.get("folderStatus") or {},
                },
                ensure_ascii=False,
                indent=1,
            ),
            encoding="utf-8",
        )
        self.send_json(200, {"ok": True})

    # ---------- export ----------

    def handle_save_review(self, payload: dict) -> None:
        try:
            files = payload.get("files") or {}
            if not isinstance(files, dict) or not files:
                raise ValueError("files is empty")
            stamp = time.strftime("%Y%m%d-%H%M%S")
            out = OUT_ROOT / stamp
            out.mkdir(parents=True, exist_ok=True)
            written = 0
            for name, content in files.items():
                safe = Path(str(name)).name
                if not safe.endswith((".json", ".txt")):
                    continue
                (out / safe).write_text(str(content), encoding="utf-8")
                written += 1
            print(f"[review] wrote {written} files -> {out}", flush=True)
            self.send_json(200, {"ok": True, "dir": str(out), "count": written})
        except Exception as exc:  # noqa: BLE001
            self.send_json(500, {"ok": False, "error": repr(exc)})

    # ---------- move to trash ----------

    def handle_move_trash(self, payload: dict) -> None:
        try:
            paths = [Path(p) for p in (payload.get("paths") or [])]
            dirs = [Path(p) for p in (payload.get("dirs") or [])]
            moved, errors = move_to_trash(paths, dirs)
            pruned = prune_manifest()
            stamp = time.strftime("%Y%m%d-%H%M%S")
            if moved:
                TRASH_ROOT.mkdir(parents=True, exist_ok=True)
                log = TRASH_ROOT / f"moved-{stamp}.json"
                log.write_text(
                    json.dumps(
                        {"moved": [str(p) for p in moved], "errors": errors},
                        ensure_ascii=False,
                        indent=1,
                    ),
                    encoding="utf-8",
                )
            print(
                f"[review] moved {len(moved)} items -> {TRASH_ROOT}, pruned {pruned} entries",
                flush=True,
            )
            self.send_json(
                200,
                {
                    "ok": True,
                    "dest": str(TRASH_ROOT),
                    "moved": len(moved),
                    "pruned": pruned,
                    "errors": errors,
                },
            )
        except Exception as exc:  # noqa: BLE001
            self.send_json(500, {"ok": False, "error": repr(exc)})


def is_under(path: Path, root: Path) -> bool:
    try:
        path.resolve().relative_to(root.resolve())
        return True
    except ValueError:
        return False


def unique_dest(dest: Path) -> Path:
    if not dest.exists():
        return dest
    n = 2
    while True:
        candidate = dest.with_name(f"{dest.stem}__{n}{dest.suffix}")
        if not candidate.exists():
            return candidate
        n += 1


def move_to_trash(paths: list[Path], dirs: list[Path]) -> tuple[list[Path], list[str]]:
    moved: list[Path] = []
    errors: list[str] = []
    TRASH_ROOT.mkdir(parents=True, exist_ok=True)

    # 目录按深度排序，父目录先移；被父目录覆盖的子目录跳过。
    normalized_dirs: list[Path] = []
    for d in dirs:
        if not d.exists() or not d.is_dir():
            errors.append(f"目录不存在：{d}")
            continue
        if not is_under(d, ROOT) or d.resolve() == ROOT.resolve():
            errors.append(f"拒绝移动工程外/工程根：{d}")
            continue
        normalized_dirs.append(d)
    normalized_dirs.sort(key=lambda p: len(p.parts))

    kept_dirs: list[Path] = []
    for d in normalized_dirs:
        if any(k == d or k in d.parents for k in kept_dirs):
            continue
        kept_dirs.append(d)

    for d in kept_dirs:
        rel = d.resolve().relative_to(ROOT.resolve())
        dest = unique_dest(TRASH_ROOT / rel)
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(d), str(dest))
        moved.append(d)

    for p in paths:
        if not p.exists() or not p.is_file():
            errors.append(f"文件不存在：{p}")
            continue
        if not is_under(p, ROOT):
            errors.append(f"拒绝移动工程外文件：{p}")
            continue
        if any(k == p or k in p.parents for k in kept_dirs):
            continue
        rel = p.resolve().relative_to(ROOT.resolve())
        dest = unique_dest(TRASH_ROOT / rel)
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(p), str(dest))
        moved.append(p)

    return moved, errors


def prune_manifest() -> int:
    data_js = REVIEW / "data.js"
    if not data_js.exists():
        return 0
    raw = data_js.read_text(encoding="utf-8")
    prefix = "window.REVIEW_DATA="
    if not (raw.startswith(prefix) and raw.endswith(";")):
        return 0
    data = json.loads(raw[len(prefix) : -1])
    before = len(data.get("images", []))
    data["images"] = [im for im in data.get("images", []) if Path(im["abs"]).exists()]
    data["total"] = len(data["images"])
    kinds: dict[str, int] = {}
    for im in data["images"]:
        kinds[im["kind"]] = kinds.get(im["kind"], 0) + 1
    data["kinds"] = kinds
    data_js.write_text(
        prefix + json.dumps(data, ensure_ascii=False, separators=(",", ":")) + ";",
        encoding="utf-8",
    )
    (REVIEW / "manifest.json").write_text(
        json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8"
    )
    return before - len(data["images"])


def main() -> None:
    OUT_ROOT.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", 8765), Handler)
    print(f"http://127.0.0.1:8765/portfolio-review/", flush=True)
    print(f"exports -> {OUT_ROOT}", flush=True)
    print(f"trash   -> {TRASH_ROOT}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
