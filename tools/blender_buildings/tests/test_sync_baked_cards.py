# -*- coding: utf-8 -*-
"""卡库同步工装（tools/dev/sync_baked_cards.py）的单测（纯 Python，标准库 unittest）。

守一件事：不带 --prune 时，「库里有、烘焙工作区没有」的卡不许被动——PNG、.import 旁车、清单条目三样都在。
增量烘卡的工作区只装这一轮烘的卡是常态；--prune 的前缀判据不挡住空串的话，这类卡会被整批当成待清理项
删掉（预演时抓到：一轮只烘 58 张，清理项 486 张）。另核 --prune 带了才删、且只删该前缀下的；
--only 只约束 PNG，两份清单照常同步。

跑法：python -m unittest discover -s tools/blender_buildings/tests
变异自检（验完改回）：把 main() 里 `if args.prune:` 这道闸去掉 → test_no_prune_keeps_library 与
test_dry_run_touches_nothing 红。"""

import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "dev"))

import sync_baked_cards as S  # noqa: E402


def _png(path: Path, tag: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(tag)


class SyncTests(unittest.TestCase):
    """夹具：工作区只烘了 b（功能卡）与 a_c_x（组合卡），清单是全量（含没烘的 old / old_c_y）；
    库里四张都在、各带 .import 旁车，b / a_c_x 是旧字节。"""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.src = root / "ws" / "cards"
        self.dst_func = root / "lib" / "cards"
        self.dst_comp = root / "lib" / "composed"
        _png(self.src / "b.png", b"new-b")
        _png(self.src / "a_c_x.png", b"new-a")
        entries = [{"card": "b", "v": 2}, {"card": "old", "v": 1},
                   {"card": "a_c_x", "v": 2}, {"card": "old_c_y", "v": 1}]
        src_json = root / "ws" / "cards.json"
        src_json.write_text(json.dumps(entries), encoding="utf-8")
        for name, d in (("b.png", self.dst_func), ("old.png", self.dst_func),
                        ("a_c_x.png", self.dst_comp), ("old_c_y.png", self.dst_comp)):
            _png(d / name, b"old-bytes")
            _png(d / (name + ".import"), b"side")
        self.manifest_func = root / "lib" / "cards.json"
        self.manifest_comp = self.dst_comp / "cards.json"
        self.manifest_func.write_text(json.dumps([{"card": "b", "v": 1}, {"card": "old", "v": 1}]),
                                      encoding="utf-8")
        self.manifest_comp.write_text(json.dumps([{"card": "a_c_x", "v": 1}, {"card": "old_c_y", "v": 1}]),
                                      encoding="utf-8")
        for name, value in (("SRC", self.src), ("SRC_JSON", src_json),
                            ("DST_FUNC", self.dst_func), ("DST_COMP", self.dst_comp)):
            patcher = mock.patch.object(S, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def _run(self, *argv):
        out = io.StringIO()
        with mock.patch.object(sys, "argv", ["sync_baked_cards.py", *argv]), contextlib.redirect_stdout(out):
            code = S.main()
        return code, out.getvalue()

    def _cards(self, manifest: Path):
        return [e["card"] for e in json.loads(manifest.read_text(encoding="utf-8"))]

    def test_no_prune_keeps_library(self):
        """不带 --prune：库里有、工作区没有的两张卡三样都在；该同步的同步了，清单按工作区全量落。"""
        code, out = self._run()
        self.assertEqual(code, 0)
        self.assertIn("清理 0", out)
        for p in (self.dst_func / "old.png", self.dst_func / "old.png.import",
                  self.dst_comp / "old_c_y.png", self.dst_comp / "old_c_y.png.import"):
            self.assertTrue(p.exists(), "不带 --prune 不许动库里有、工作区没有的卡：%s" % p.name)
        self.assertEqual((self.dst_func / "b.png").read_bytes(), b"new-b")
        self.assertEqual((self.dst_comp / "a_c_x.png").read_bytes(), b"new-a")
        self.assertEqual(self._cards(self.manifest_func), ["b", "old"])
        self.assertEqual(self._cards(self.manifest_comp), ["a_c_x", "old_c_y"])

    def test_dry_run_touches_nothing(self):
        """--dry：一个字节都不写；清理项报 0（不是把没烘的卡都数成待清理）。"""
        before = {p: p.read_bytes() for d in (self.dst_func, self.dst_comp) for p in d.iterdir() if p.is_file()}
        code, out = self._run("--dry")
        self.assertEqual(code, 0)
        self.assertIn("清理 0", out)
        self.assertIn("--dry：未拷贝", out)
        after = {p: p.read_bytes() for d in (self.dst_func, self.dst_comp) for p in d.iterdir() if p.is_file()}
        self.assertEqual(before, after)

    def test_prune_removes_only_that_prefix(self):
        """--prune <前缀>：只删该前缀下、源里没有的卡（PNG + 旁车 + 清单条目）；别的不动。"""
        code, out = self._run("--prune", "old_c")
        self.assertEqual(code, 0)
        self.assertFalse((self.dst_comp / "old_c_y.png").exists())
        self.assertFalse((self.dst_comp / "old_c_y.png.import").exists())
        self.assertTrue((self.dst_func / "old.png").exists(), "不在前缀里的不删")
        self.assertTrue((self.dst_func / "old.png.import").exists())
        self.assertEqual(self._cards(self.manifest_comp), ["a_c_x"])
        self.assertEqual(self._cards(self.manifest_func), ["b", "old"])
        self.assertEqual((self.dst_func / "b.png").read_bytes(), b"new-b")

    def test_only_restricts_png_not_manifests(self):
        """--only 只约束 PNG：不在前缀里的卡不拷，两份清单照常按工作区全量落。"""
        code, _ = self._run("--only", "b")
        self.assertEqual(code, 0)
        self.assertEqual((self.dst_func / "b.png").read_bytes(), b"new-b")
        self.assertEqual((self.dst_comp / "a_c_x.png").read_bytes(), b"old-bytes", "--only 之外的 PNG 不拷")
        self.assertEqual(self._cards(self.manifest_comp), ["a_c_x", "old_c_y"])
        self.assertEqual(self._cards(self.manifest_func), ["b", "old"])


if __name__ == "__main__":
    unittest.main()
