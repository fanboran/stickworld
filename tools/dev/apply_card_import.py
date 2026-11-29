#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把导入参数模板的 [params] 段整段套到卡片贴图的 .import 旁车上（纯 Python）。

PB-7 组合卡入库批用：先 `godot --headless --path stick-world --import` 给新 PNG 生成默认
.import，再用本工装把模板（tools/dev/card_import_template.txt，PB-10a 选型结论）的
`[params]` 段整段覆盖进去——`[remap]` / `[deps]` 不动（uid 与 ctex 路径是 Godot 的账）。
改完必须删 `.godot/imported/` 里对应的 ctex 再 `--headless --import` 重建——不删会拿陈旧
ctex 原样进包（AGENTS.md 的坑）。

模板定位口径：按**行首精确等于** `[params]` 的行截到文件尾（模板头注里也会提到这个词，
不能子串查找）。.import 同理：`[params]` 段在该文件末段（[remap] → [deps] → [params]），
从它的 `[params]` 行起整段替换为模板段。

用法（仓库根下执行）：

    python tools/dev/apply_card_import.py --contains _c_ \
        --template stick-world/tools/dev/card_import_template.txt --dry   # 先看清单
    python tools/dev/apply_card_import.py --contains _c_ --template ...   # 真改
    python tools/dev/apply_card_import.py --template ...                  # 不带 --contains 即卡目录全量
    python tools/dev/apply_card_import.py --template ... \
        --dir stick-world/temp/proto25d/cards                            # 也可点名烘焙工作区

`--contains` 按卡文件名（不含 .import 后缀）子串过滤，如 `_c_` 只动组合卡。
缺省目标是随包卡目录两处：`stick-world/modules/hd2d/assets/tex/proto25d/cards`（功能卡）与
`.../proto25d/composed`（组合卡，submodule）；`--dir` 可重复，点名其他卡目录
（烘焙工作区的旁车同口径套模板，工作区不分流仍只有 `cards/` 一处）。
"""
import argparse
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
DEFAULT_DIR = REPO / "stick-world" / "modules" / "hd2d" / "assets" / "tex" / "proto25d" / "cards"
## 缺省扫的两处随包卡目录：功能卡 cards/ + 组合卡 composed/（组合卡子模块没检出时该目录为空，扫不到就不动）
DEFAULT_DIRS = [DEFAULT_DIR, DEFAULT_DIR.parent / "composed"]


def read_params(template_path: Path) -> str:
    """读模板，取行首精确等于 `[params]` 的行到文件尾（即参数段全文，含尾换行）。"""
    lines = template_path.read_text(encoding="utf-8").splitlines(keepends=True)
    for i, line in enumerate(lines):
        if line.rstrip("\r\n") == "[params]":
            return "".join(lines[i:])
    raise SystemExit("[APPLY] FAIL 模板里没有行首精确的 [params] 行：%s" % template_path)


def apply_dir(card_dir: Path, params: str, contains: str, dry: bool) -> tuple:
    """对一个卡目录逐个 .import 套参数段。返回 (改写数, 未变数, 清单行)。"""
    n_changed, n_same, lines_out = 0, 0, []
    for side in sorted(card_dir.glob("*.png.import")):
        if contains and contains not in side.name[: -len(".import")]:
            continue                                  # 按卡文件名子串过滤
        text = side.read_text(encoding="utf-8")
        lines = text.splitlines(keepends=True)
        cut = None
        for i, line in enumerate(lines):
            if line.rstrip("\r\n") == "[params]":
                cut = i
                break
        if cut is None:
            lines_out.append("[APPLY]   ! 无 [params] 段，跳过 %s" % side.name)
            continue
        new_text = "".join(lines[:cut]) + params
        # Godot 写的 [params] 段在文件末尾，替换段即到文件尾；规范化结尾恰好一个换行
        if not new_text.endswith("\n"):
            new_text += "\n"
        if new_text == text:
            n_same += 1
            continue
        lines_out.append("[APPLY]   %s %s" % ("(dry)" if dry else "~", side.name))
        if not dry:
            side.write_text(new_text, encoding="utf-8", newline="\n")
        n_changed += 1
    return n_changed, n_same, lines_out


def main() -> int:
    ap = argparse.ArgumentParser(description="卡片 .import 套导入参数模板（[params] 段整段覆盖）")
    ap.add_argument("--template", required=True, help="模板文件（取其 [params] 段到文件尾）")
    ap.add_argument("--contains", default="", help="只改卡文件名含该子串的 .import（如 _c_ 只动组合卡）；缺省全量")
    ap.add_argument("--dir", action="append", default=[],
                    help="卡目录（可重复）；缺省扫随包卡目录两处 %s 与 %s"
                    % (DEFAULT_DIRS[0], DEFAULT_DIRS[1]))
    ap.add_argument("--dry", action="store_true", help="只列会改哪些文件，不改")
    args = ap.parse_args()

    params = read_params(Path(args.template))
    dirs = [Path(d) for d in args.dir] or DEFAULT_DIRS
    total_changed, total_same = 0, 0
    for d in dirs:
        if not d.is_dir():
            # 组合卡 submodule 没检出时 composed/ 是空目录（甚至在盘上都不存在）——
            # 缺省扫描跳过它，点名 --dir 才当错误
            if not args.dir:
                print("[APPLY] 跳过（无此目录）%s" % d)
                continue
            print("[APPLY] FAIL 找不到卡目录 %s" % d)
            return 1
        n_changed, n_same, lines = apply_dir(d, params, args.contains, args.dry)
        total_changed += n_changed
        total_same += n_same
        print("[APPLY] %s → 模板 %s（过滤 %r）：%d 个待改 / %d 个已同"
              % (d, args.template, args.contains or "全量", n_changed, n_same))
        for line in lines:
            print(line)
    print("[APPLY] %s：共 %d 个改写 / %d 个已同" % ("--dry 未改" if args.dry else "完成",
                                                   total_changed, total_same))
    print("[APPLY] 记得删 .godot/imported/ 里对应的 ctex 再 --headless --import 重建（AGENTS.md 的坑）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
