#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""fetch_sapling.py —— 拉取树生成插件 Sapling Tree Gen（建筑管线建模期工具）到 external/。

external/ 在 .gitignore 里（第三方参考物不入库），所以插件的取用必须可复现：本工装从 Blender
官方扩展平台下载**钉死版本**的 zip，核对 sha256 后原样解压到
`external/sapling-tree-gen/sapling_tree_gen/`。`tools/blender_buildings/trees.py` 只认这个目录；
已就位（标记文件在、哈希对得上）则跳过。

    python tools/blender_buildings/fetch_sapling.py            # 缺才拉
    python tools/blender_buildings/fetch_sapling.py --force    # 删掉重拉

许可：GPL-3.0-or-later。进游戏的只有用它烘出来的卡图，不含它的任何代码，运行时零依赖。
下载物是不可信数据：只走官方域名、哈希对不上就删、解压前挡掉越界路径；本工装不执行其中任何东西
（执行只发生在 Blender 里建模时 import 它，那已是建模流程本身）。只依赖 requests（它自带 CA 证书包——
本机系统 Python 的 urllib 过不了证书校验）。
"""
import argparse
import hashlib
import io
import json
import os
import shutil
import sys
import zipfile

import requests

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
DEST = os.path.join(REPO, "external", "sapling-tree-gen")
PKG = os.path.join(DEST, "sapling_tree_gen")
MARK = os.path.join(DEST, ".fetched.json")

#: 钉死的版本：Blender ≥ 5.2（本机 5.3）。升级 = 改这三行并重跑 --force
VERSION = "1.2.0"
SHA256 = "3c334e52a52a40a35a4ee768a70cad7569e3ca1323c0b787092057e39a8d6ecd"
URL = ("https://extensions.blender.org/download/sha256:%s/add-on-sapling-tree-gen-v%s.zip"
       % (SHA256, VERSION))


def _present():
    if not os.path.isfile(MARK) or not os.path.isfile(os.path.join(PKG, "__init__.py")):
        return False
    try:
        return json.load(io.open(MARK, encoding="utf-8")).get("sha256") == SHA256
    except Exception:
        return False


def fetch():
    if _present():
        print("[sapling] 已就位：%s（v%s）" % (PKG, VERSION))
        return 0
    if os.path.isdir(DEST):
        shutil.rmtree(DEST)
    os.makedirs(DEST)
    r = requests.get(URL, headers={"User-Agent": "stickworld-fetch"}, timeout=120)
    r.raise_for_status()
    data = r.content
    got = hashlib.sha256(data).hexdigest()
    if got != SHA256:
        shutil.rmtree(DEST, ignore_errors=True)
        print("[sapling] 哈希不符：期望 %s，实得 %s——已删除下载物" % (SHA256, got), file=sys.stderr)
        return 1
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        for name in zf.namelist():
            target = os.path.realpath(os.path.join(PKG, name))
            if not (target + os.sep).startswith(os.path.realpath(PKG) + os.sep):
                shutil.rmtree(DEST, ignore_errors=True)
                print("[sapling] 压缩包内有越界路径：%s——已放弃" % name, file=sys.stderr)
                return 1
        zf.extractall(PKG)
    with io.open(MARK, "w", encoding="utf-8") as fh:
        json.dump({"version": VERSION, "sha256": SHA256, "source": URL}, fh, indent=1)
    print("[sapling] v%s → %s（sha256 核对通过）" % (VERSION, PKG))
    return 0


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="拉取 Sapling Tree Gen 到 external/（钉死版本 + sha256 核对）")
    ap.add_argument("--force", action="store_true", help="删掉已有的重新拉取")
    args = ap.parse_args()
    if args.force and os.path.isdir(DEST):
        shutil.rmtree(DEST)
    return fetch()


if __name__ == "__main__":
    sys.exit(main())
