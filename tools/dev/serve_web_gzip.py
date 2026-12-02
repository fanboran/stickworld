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
import mimetypes
import os
import re
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


class Handler(SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    gz_cache: dict = {}
    _gzip_response = False

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        # 音频播放器拖动进度条需要 206 分段响应；普通文件也声明支持，浏览器才敢 seek
        if not self._gzip_response:
            self.send_header("Accept-Ranges", "bytes")
        super().end_headers()

    def _handle_range(self, fs: str) -> bool:
        m = re.fullmatch(r"bytes=(\d*)-(\d*)", self.headers.get("Range", "").strip())
        if not m:
            return False
        size = os.path.getsize(fs)
        first, last = m.group(1), m.group(2)
        if not first and not last:
            return False
        if not first:
            length = int(last)
            start = max(0, size - length)
            end = size - 1
        else:
            start = int(first)
            end = int(last) if last else size - 1
        if size <= 0 or start >= size or end < start:
            self.send_response(416)
            self.send_header("Content-Range", "bytes */%d" % size)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return True
        end = min(end, size - 1)
        length = end - start + 1
        self.send_response(206)
        self.send_header("Content-Type", mimetypes.guess_type(fs)[0] or "application/octet-stream")
        self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
        self.send_header("Content-Length", str(length))
        self.end_headers()
        try:
            with open(fs, "rb") as f:
                f.seek(start)
                self.wfile.write(f.read(length))
        except (ConnectionResetError, BrokenPipeError):
            pass
        return True

    def handle_one_request(self):
        # 浏览器/probe 中途断开（reload、关标签）会抛 ConnectionResetError；
        # 不接住会打印整段栈并让连接线程异常退出。
        try:
            super().handle_one_request()
        except (ConnectionResetError, BrokenPipeError):
            self.close_connection = True

    def _send_gzip(self, body: bytes, content_type: str):
        self._gzip_response = True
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
        self._gzip_response = False
        if os.path.isfile(fs) and self.headers.get("Range"):
            if self._handle_range(fs):
                return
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
