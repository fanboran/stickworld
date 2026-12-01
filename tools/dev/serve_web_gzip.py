#!/usr/bin/env python3
"""本地预览战略图 WebGL 构建：对 index.pck 做 gzip 并带 Content-Encoding 返回。

Godot 导出的 pck 不内压；Web 端原样下载太慢。正式托管交给带 gzip/Brotli 的
静态服务器即可；本脚本只服务本机验收（COOP/COEP 也给足，方便切到线程构建）。
"""
import argparse
import gzip
import os
import sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


PCK_NAME = "index.pck"
WASM_NAME = "index.wasm"


class Handler(SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    pck_gz = b""
    wasm_gz = b""

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def _send_gzip(self, body: bytes, content_type: str):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Encoding", "gzip")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path.endswith("/" + PCK_NAME):
            self._send_gzip(self.pck_gz, "application/octet-stream")
            return
        if path.endswith("/" + WASM_NAME):
            self._send_gzip(self.wasm_gz, "application/wasm")
            return
        super().do_GET()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("root", nargs="?", default="stick-world/build/web-map")
    ap.add_argument("--port", type=int, default=8770)
    ap.add_argument("--bind", default="127.0.0.1")
    args = ap.parse_args()
    root = os.path.abspath(args.root)
    pck = os.path.join(root, PCK_NAME)
    if not os.path.exists(pck):
        print("缺少", pck, "（先跑 tools/dev/export_map_web.sh）", file=sys.stderr)
        return 1
    raw = open(pck, "rb").read()
    Handler.pck_gz = gzip.compress(raw, 9)
    print("pck raw %d -> gzip %d" % (len(raw), len(Handler.pck_gz)))
    wasm = os.path.join(root, WASM_NAME)
    if os.path.exists(wasm):
        raw = open(wasm, "rb").read()
        Handler.wasm_gz = gzip.compress(raw, 9)
        print("wasm raw %d -> gzip %d" % (len(raw), len(Handler.wasm_gz)))
    os.chdir(root)
    srv = ThreadingHTTPServer((args.bind, args.port), Handler)
    print("http://%s:%d/" % (args.bind, args.port))
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
