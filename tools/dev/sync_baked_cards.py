#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""把 Blender 烘焙工作区里的建筑卡同步进随包资产目录（纯机械拷贝，列出新增 / 变更）。

用法（仓库根下执行）：
  python tools/dev/sync_baked_cards.py                  # 全量同步 png + 两份清单
  python tools/dev/sync_baked_cards.py --dry            # 只列会动哪些文件，不拷
  python tools/dev/sync_baked_cards.py --only shell_    # 只同步文件名以 shell_ 开头的卡
  python tools/dev/sync_baked_cards.py --only shell_ --prune shell_   # 并清掉源里已没有的旧 shell_ 卡

源  stick-world/temp/proto25d/cards/        blender_proto.py 的产物（albedo / _glow / _night 三张，功能卡与组合卡混放）
    stick-world/temp/proto25d/cards.json   全量清单（工作区不分流）
目标 stick-world/modules/hd2d/assets/tex/proto25d/cards/      功能卡（卡名不含 `_c_`）与功能卡清单 cards.json
     stick-world/modules/hd2d/assets/tex/proto25d/composed/   组合卡（卡名含 `_c_`，独立 submodule）与组合卡清单

约定：
  - 落哪个目录按**文件名分**：含 `_c_` 的卡（png 与其 .import 旁车）落 `composed/`，其余落 `cards/`
    ——与 `Hd2dAPI.card_rel_dir()` 同一判据（运行时贴图检索按它分流）。
  - 清单按条目 `card` 是否含 `_c_` 拆成 `cards.json`（功能卡）与 `composed/cards.json`（组合卡），
    条目内容不改、原序保留；两份都始终同步，`--only` 只约束 png。
  - 按文件内容（sha1）判「新增 / 变更 / 未变」，只拷新增与变更。
  - 只重烘了一类卡时用 `--only`，免得工作区里过期的其他卡把入库版本盖回去。
  - 不带 `--prune` 时目标里有而源里没有的不动；带了就删掉该前缀下的这类 png、.import 与清单条目。
    （增量烘卡的工作区可以只装这一轮烘的卡：清单由烘焙器拿随包镜像垫底，同步只拷新增与变更。

为什么是工装：回写以前靠手敲拷贝命令（见 docs/技术/架构/建筑管线/HD-2D街景系统.md §三），
容易拷错层级或漏 glow / night；这里只认两个固定路径，弱代理照跑即可。
组合卡落在 submodule 里：同步完须**在 submodule 内提交**，再在主仓 bump 指针（AGENTS.md）。
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
SRC = REPO / "stick-world" / "temp" / "proto25d" / "cards"
SRC_JSON = SRC.parent / "cards.json"
TEX = REPO / "stick-world" / "modules" / "hd2d" / "assets" / "tex" / "proto25d"
DST_FUNC = TEX / "cards"
DST_COMP = TEX / "composed"


def _digest(path: Path) -> str:
    return hashlib.sha1(path.read_bytes()).hexdigest()


def _is_composed(name: str) -> bool:
    """组合卡判据：名字含 `_c_`（与 Hd2dAPI.card_rel_dir 同一条）。"""
    return "_c_" in name


def _dst_dir(png_name: str) -> Path:
    """这张卡该落哪个随包目录。"""
    return DST_COMP if _is_composed(png_name) else DST_FUNC


def _card_of_png(name: str) -> str:
    """png 文件名 → 卡名（去 .png 与 _glow / _night 通道后缀）。"""
    base = name[:-4] if name.endswith(".png") else name
    for suffix in ("_glow", "_night"):
        if base.endswith(suffix):
            return base[: -len(suffix)]
    return base


def _split_manifest(data: list) -> tuple[list, list]:
    """全量清单拆两份：功能卡（不含 _c_）与组合卡（含 _c_），各保原序。"""
    func = [e for e in data if not _is_composed(str(e.get("card", "")))]
    comp = [e for e in data if _is_composed(str(e.get("card", "")))]
    return func, comp


def _manifest_state(path: Path, entries: list) -> str:
    """这份清单落盘后会怎样：新增（目标没有）/ 变更（内容不同）/ 未变。"""
    text = json.dumps(entries, ensure_ascii=False, indent=1) + "\n"
    if not path.exists():
        return "新增"
    return "未变" if path.read_text(encoding="utf-8") == text else "变更"


def _write_manifest(path: Path, entries: list) -> None:
    """写一份清单（格式与 blender_proto.py 同款 indent=1）；内容没变不落盘。"""
    text = json.dumps(entries, ensure_ascii=False, indent=1) + "\n"
    if path.exists() and path.read_text(encoding="utf-8") == text:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description="同步烘焙工作区的建筑卡进随包资产目录（组合卡分流 composed/）")
    ap.add_argument("--dry", action="store_true", help="只列出会动的文件，不拷贝")
    ap.add_argument("--only", default="", help="只同步文件名以该前缀开头的 png")
    ap.add_argument("--prune", default="", help="删掉目标里该前缀下、源里已不存在的 png 及其清单条目")
    args = ap.parse_args()

    if not SRC.is_dir():
        print("[SYNC] FAIL 找不到烘焙工作区 %s（先跑 blender_proto.py）" % SRC)
        return 1
    DST_FUNC.mkdir(parents=True, exist_ok=True)
    DST_COMP.mkdir(parents=True, exist_ok=True)

    pngs = sorted(p for p in SRC.glob("*.png") if p.name.startswith(args.only))
    added: list[str] = []
    changed: list[str] = []
    same = 0
    for src in pngs:
        dst = _dst_dir(src.name) / src.name
        if not dst.exists():
            added.append(src.name)
        elif _digest(src) == _digest(dst):
            same += 1
        else:
            changed.append(src.name)
    # --prune：换档位后旧卡在源里没了（烘焙脚本的 cards.json 是合并写回，旧条目会留着）
    # 两个目标目录都要扫——分流后旧卡可能落在任何一边
    # 不带 --prune 时这张表必须是空的：空串前缀对任何文件名都成立，不挡住就会把「库里有、工作区
    # 没有」的卡整批当成待清理——增量烘卡的工作区不是全量超集时，真跑会删掉其余整库并摘掉清单条目
    pruned: list[Path] = []
    if args.prune:
        for d in (DST_FUNC, DST_COMP):
            pruned += [p for p in sorted(d.glob("*.png"))
                       if p.name.startswith(args.prune) and not (SRC / p.name).exists()]

    func_entries: list = []
    comp_entries: list = []
    have_manifest = False
    if SRC_JSON.exists():
        try:
            data = json.loads(SRC_JSON.read_text(encoding="utf-8"))
            if isinstance(data, list):
                func_entries, comp_entries = _split_manifest(data)
                have_manifest = True
        except Exception as e:                                  # 源清单损坏：不拦 png 同步，只报一句
            print("[SYNC] ! 源清单解析失败，清单不动：%s（%s）" % (SRC_JSON, e))
    # --prune 掉的卡条目同步从对应那份清单里摘除
    gone = {_card_of_png(p.name) for p in pruned}
    func_kept = [e for e in func_entries if e.get("card") not in gone]
    comp_kept = [e for e in comp_entries if e.get("card") not in gone]
    dst_json_func = DST_FUNC.parent / "cards.json"
    dst_json_comp = DST_COMP / "cards.json"
    func_state = _manifest_state(dst_json_func, func_kept) if have_manifest else "不动"
    comp_state = _manifest_state(dst_json_comp, comp_kept) if have_manifest else "不动"

    print("[SYNC] 源 %d 张（前缀 %r）→ 新增 %d / 变更 %d / 未变 %d；清理 %d；清单 %s / %s"
          % (len(pngs), args.only, len(added), len(changed), same, len(pruned),
             func_state, comp_state))
    for name in added:
        print("[SYNC]   + %s/%s" % (_dst_dir(name).name, name))
    for name in changed:
        print("[SYNC]   ~ %s/%s" % (_dst_dir(name).name, name))
    for p in pruned:
        print("[SYNC]   - %s/%s" % (p.parent.name, p.name))
    if args.dry:
        print("[SYNC] --dry：未拷贝")
        return 0

    for name in added + changed:
        shutil.copy2(SRC / name, _dst_dir(name) / name)
    for p in pruned:
        p.unlink()
        # Godot 的导入旁车一并清掉，免得留下指向空文件的 .import
        side = p.with_name(p.name + ".import")
        if side.exists():
            side.unlink()

    if have_manifest:
        _write_manifest(dst_json_func, func_kept)
        _write_manifest(dst_json_comp, comp_kept)
        dropped = (len(func_entries) - len(func_kept)) + (len(comp_entries) - len(comp_kept))
        print("[SYNC] 清单 → cards.json %d 条 / composed/cards.json %d 条%s"
              % (len(func_kept), len(comp_kept),
                 "；清掉 %d 条已删卡条目" % dropped if dropped else ""))
    print("[SYNC] 完成 → %s 与 %s" % (DST_FUNC, DST_COMP))
    return 0


if __name__ == "__main__":
    sys.exit(main())
