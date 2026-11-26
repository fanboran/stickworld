#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""窗规格体检：按《19-建筑规制与模块化拼接》§5.4 核对 buildings.py 的 WINDOW_SPEC。

buildings.py 依赖 bpy，必须在 Blender 里跑（仓库根下执行）：

  "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup -P tools/dev/check_window_spec.py

核对对象＝居室窗（乡舍 / 城镇住宅两档的世俗窗），每种窗按开间 4 / 6 / 7 / 8 格
（128 / 192 / 224 / 256 像素）各解一次实际窗宽，逐项核：
  比例     高 / 宽落在 1 : 1.2 ~ 1 : 1.5（§5.4 表； taller 的落地窗 / 公建窗不在本表；拱窗的高 = 矩形段 + 拱头）
  最小宽   ≥ 0.7 米（禁细条窗；1 米 = STICKMAN_H / 1.70 像素）
  必备件   grid（窗棂分格）非空、arch（窗顶）有值、trim > 0（窗框）
末行 `[WINSPEC] PASS` 或 `[WINSPEC] FAIL ← 不合规项`，FAIL 时退出码 1。
（退出码用 os._exit：Blender 后台模式会吞掉 sys.exit 的码，进程照样返回 0。）

为什么是工装：窗「像不像细条」靠肉眼判联系表不可靠，也不可回归——改窗规格后跑它，
比例越界当场报出来，弱代理也能自查。
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..", "blender_buildings")))
import buildings as B  # noqa: E402

#: 居室窗（§5.4 表的前两行 + 各装配器声明的人文窗型）
RESIDENTIAL = ("cottage_square", "street", "hall", "chamber", "pitch", "side",
               "town_cross", "stone_arch", "brick_arch")
#: 开间宽取样（像素）：4 / 6 / 7 / 8 格 × 32px
BAY_WIDTHS = (128.0, 192.0, 224.0, 256.0)
RATIO_BAND = (1.2, 1.5)
MIN_W_M = 0.7


def main():
    px_per_m = B.STICKMAN_H / 1.70
    fails = []
    print("[WINSPEC] %-18s %6s %7s %7s %6s   %s" % ("窗型", "开间px", "宽px", "高px", "高/宽", "米 宽×高"))
    for kind in RESIDENTIAL:
        if kind not in B.WINDOW_SPEC:
            fails.append("%s 不在 WINDOW_SPEC 里" % kind)
            continue
        s = B.WINDOW_SPEC[kind]
        for bay in BAY_WIDTHS:
            r = B.win_rect(kind, bay_w=bay)
            ht = r["oh"] + r["head"]          # 拱窗的高含拱头（圆拱 / 弧拱的拱头是窗的一部分）
            ratio = ht / max(r["ow"], 1e-6)
            wm = r["ow"] / px_per_m
            ok = RATIO_BAND[0] - 1e-6 <= ratio <= RATIO_BAND[1] + 1e-6 and wm >= MIN_W_M - 1e-6
            print("[WINSPEC] %-18s %6.0f %7.1f %7.1f %6.2f   %.2f×%.2f%s"
                  % (kind, bay, r["ow"], ht, ratio, wm, ht / px_per_m,
                     "" if ok else "   ← 越界"))
            if not ok:
                fails.append("%s@开间%.0f 高/宽=%.2f 宽=%.2f 米" % (kind, bay, ratio, wm))
        if not s.get("grid"):
            fails.append("%s 缺窗棂分格 grid" % kind)
        if not s.get("arch"):
            fails.append("%s 缺窗顶 arch" % kind)
        if float(s.get("trim", 0.0)) <= 0.0:
            fails.append("%s 缺窗框 trim" % kind)
    rest = [k for k in B.WINDOW_SPEC if k not in RESIDENTIAL]
    print("[WINSPEC] 未核对（非居室窗型）：%s" % ", ".join(rest))
    if fails:
        print("[WINSPEC] FAIL ← " + "；".join(fails))
        sys.stdout.flush()
        os._exit(1)
    print("[WINSPEC] PASS")
    sys.stdout.flush()
    os._exit(0)


main()
