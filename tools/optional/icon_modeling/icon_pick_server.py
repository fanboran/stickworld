# -*- coding: utf-8 -*-
"""图标取舍页的本地服务：只绑本机、不开浏览器。页面由 icon_pick_page.py 现生成；
在页上选了什么，自动存成 <仓库根>/temp/icon_pick.json（主会话直接读这个文件）。

用法:
  python tools/optional/icon_modeling/icon_pick_server.py                 # 默认端口 8766，旧版参照 main
  python tools/optional/icon_modeling/icon_pick_server.py --port 8799 --old afae0ba2
打开 http://127.0.0.1:8766/ 。出了新一批成品后，页上点「出了新成品，刷新页面」（或访问 /?fresh=1）重生成。
与 review_server.py 的分工：那个是建模验收（逐枚满意与否），这个是新旧取舍（哪枚保留旧版）。"""
import argparse
import io
import json
import os
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
# 控制台默认是 GBK，中文会炸；reconfigure 就地换编码，
# 不用 TextIOWrapper 包 buffer——旧壳被回收时会顺带关掉底层流
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
import icon_pick_page as pick  # noqa: E402

ROOT = pick.ROOT
RESULT = os.path.join(ROOT, "temp", "icon_pick.json")

# 进程内缓存：生成一次要跑两百多条 git show，不能每个请求都重来
CACHE = {"html": "", "at": 0.0, "names": set()}


def load_picks():
    try:
        with io.open(RESULT, encoding="utf-8") as f:
            data = json.load(f)
        notes = data.get("notes") if isinstance(data.get("notes"), dict) else {}
        return {
            "keep": list(data.get("keep", [])),
            "redo": list(data.get("redo", [])),
            "notes": {k: v for k, v in notes.items() if isinstance(v, str) and v.strip()},
        }
    except Exception:
        return {"keep": [], "redo": [], "notes": {}}


def save_picks(data):
    """只认页面认识的名字；先写临时文件再换名，断电也不留半个 json"""
    keep = sorted({n for n in data.get("keep", []) if n in CACHE["names"]})
    redo = sorted({n for n in data.get("redo", []) if n in CACHE["names"]})
    redo = [n for n in redo if n not in keep]
    notes = {}
    raw = data.get("notes")
    if isinstance(raw, dict):
        for name, text in raw.items():
            if name in CACHE["names"] and isinstance(text, str) and text.strip():
                notes[name] = text.strip()[:500]
    os.makedirs(os.path.dirname(RESULT), exist_ok=True)
    tmp = RESULT + ".tmp"
    with io.open(tmp, "w", encoding="utf-8") as f:
        json.dump(
            {"keep": keep, "redo": redo, "notes": notes, "savedAt": time.strftime("%Y-%m-%d %H:%M:%S")},
            f, ensure_ascii=False, indent=2,
        )
    os.replace(tmp, RESULT)
    return keep, redo, notes


def page_html(old_rev, fresh=False):
    if fresh or not CACHE["html"]:
        t0 = time.time()
        html, rows = pick.build_html(old_rev, served=True)
        CACHE["html"] = html
        CACHE["names"] = {r["name"] for r in rows}
        CACHE["at"] = time.time()
        print("[icon_pick] 页面已生成：%d 枚，%.1f 秒" % (len(rows), time.time() - t0), flush=True)
    return CACHE["html"]


class Handler(BaseHTTPRequestHandler):
    old_rev = "main"

    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        # 页面每次都问服务器要，别让浏览器留着旧成品
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        fresh = "fresh=1" in self.path
        if path in ("/", "/index.html"):
            self._send(200, page_html(self.old_rev, fresh).encode("utf-8"), "text/html; charset=utf-8")
        elif path == "/picks":
            self._send(200, json.dumps(load_picks(), ensure_ascii=False).encode("utf-8"))
        elif path == "/health":
            self._send(200, json.dumps({"ok": True, "motifs": len(CACHE["names"])}).encode("utf-8"))
        else:
            self._send(404, b'{"ok": false, "err": "not found"}')

    def do_POST(self):
        if self.path.split("?", 1)[0] != "/save":
            self._send(404, b'{"ok": false}')
            return
        try:
            n = int(self.headers.get("Content-Length") or 0)
            data = json.loads(self.rfile.read(n).decode("utf-8") if n else "{}")
            keep, redo, notes = save_picks(data)
            print("[icon_pick] 已保存：保留旧版 %d 枚，再改 %d 枚，批注 %d 条 → %s" % (len(keep), len(redo), len(notes), RESULT), flush=True)
            self._send(200, json.dumps({"ok": True, "path": RESULT, "keep": keep, "redo": redo, "notes": len(notes)}, ensure_ascii=False).encode("utf-8"))
        except Exception as e:  # 存不成要告诉页面，别让它以为存上了
            self._send(400, json.dumps({"ok": False, "err": str(e)}, ensure_ascii=False).encode("utf-8"))

    def log_message(self, fmt, *args):
        """每个请求都记一行太吵：只记非 200 的"""
        if str(args[1] if len(args) > 1 else "") != "200":
            super().log_message(fmt, *args)


def main():
    ap = argparse.ArgumentParser(description="图标取舍页的本地服务")
    ap.add_argument("--port", type=int, default=8766)
    ap.add_argument("--old", default="main", help="旧版取哪个修订（默认 main）")
    a = ap.parse_args()
    Handler.old_rev = a.old
    page_html(a.old)
    srv = ThreadingHTTPServer(("127.0.0.1", a.port), Handler)
    print("图标取舍页: http://127.0.0.1:%d/   （只绑本机，不开浏览器；选择自动存到 %s；Ctrl+C 退出）" % (a.port, RESULT), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
