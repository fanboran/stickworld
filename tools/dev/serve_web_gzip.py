#!/usr/bin/env python3
"""本地预览 Web 构建（单页或整个作品集目录）：对 .pck / .wasm 做 gzip 并带
Content-Encoding 返回。

Godot 导出的 pck 不内压；Web 端原样下载太慢。正式托管交给带 gzip/Brotli 的
静态服务器即可；本脚本只服务本机验收（COOP/COEP 也给足，方便切到线程构建）。
支持子目录（如作品集页面里的 /map/index.pck），按文件 mtime 缓存压缩结果。
不 chdir 到站点根，避免 Windows 下锁住构建目录导致重新导出失败。
"""
import argparse
import gzip
import os
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


class Handler(SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    gz_cache: dict = {}

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def handle_one_request(self):
        # 浏览器/probe 中途断开（reload、关标签）会抛 ConnectionResetError；
        # 不接住会打印整段栈并让连接线程异常退出。
        try:
            super().handle_one_request()
        except (ConnectionResetError, BrokenPipeError):
            self.close_connection = True

    def _send_gzip(self, body: bytes, content_type: str):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Encoding", "gzip")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (ConnectionResetError, BrokenPipeError):
            pass

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        fs = self.translate_path(path)
        if os.path.isfile(fs) and path.endswith((".pck", ".wasm")):
            st = os.stat(fs)
            key = (fs, st.st_mtime, st.st_size)
            body = self.gz_cache.get(key)
            if body is None:
                with open(fs, "rb") as f:
                    body = gzip.compress(f.read(), 9)
                self.gz_cache[key] = body
                print("gzip %s %d -> %d" % (path, st.st_size, len(body)))
            ctype = "application/wasm" if path.endswith(".wasm") else "application/octet-stream"
            self._send_gzip(body, ctype)
            return
        super().do_GET()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("root", nargs="?", default="stick-world/build/web-map")
    ap.add_argument("--port", type=int, default=8770)
    ap.add_argument("--bind", default="127.0.0.1")
    args = ap.parse_args()
    root = os.path.abspath(args.root)
    if not os.path.isdir(root):
        print("缺少目录", root, file=sys.stderr)
        return 1
    handler = partial(Handler, directory=root)
    srv = ThreadingHTTPServer((args.bind, args.port), handler)
    print("root", root)
    print("http://%s:%d/" % (args.bind, args.port))
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
