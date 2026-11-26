# -*- coding: utf-8 -*-
"""立面验收出图：卡联系表 + 「改前 → 改后」并排 + 窗部 1:1 局部。

用法（工位根目录，Python 3 + Pillow）：
  python tools/dev/facade_sheets.py --out temp/shots_x --before 053de039
  python tools/dev/facade_sheets.py --out temp/shots_y --cards shell_wood_f2_w24 \\
      --box shell_wood_f2_w24=300,150,1000,560 --title "木楼改横楣后"

产物（都在 --out 下）：
  shells_after.png      清单里全部壳体卡的缩略联系表（看整体轮廓与配色）
  before_after.png      指定卡的「改前（--before 那次提交里的入库图）→ 改后」并排
  windows_1to1.png      指定卡的窗部 1:1 局部（卡像素原尺寸，裁剪框由 --box 给）

为什么是工装：缩略联系表看不出窗棂、埋框、假拱、构件悬空这类缺陷——它们只在卡像素原尺寸下
可见。改窗 / 改立面后的验收出图必须带 1:1 局部，三张图一起交，别只交联系表。
"""
import argparse
import json
import os
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
CARDS = os.path.join("stick-world", "modules", "hd2d", "assets", "tex", "proto25d", "cards")
MANIFEST = os.path.join("stick-world", "modules", "hd2d", "assets", "tex", "proto25d",
                        "cards.json")

#: 默认四材质代表卡（宽 24 格或次宽档）
DEFAULT_CARDS = ["shell_brick_f3_w24", "shell_stone_f3_w24", "shell_wood_f3_w18",
                 "shell_thatch_f1_w20"]
#: 默认窗部裁剪框（卡像素）：取一整扇窗，带窗台与窗顶
DEFAULT_BOX = {"shell_brick_f3_w24": "290,640,760,1010",
               "shell_stone_f3_w24": "290,640,760,1010",
               "shell_wood_f3_w18": "300,430,770,780",
               "shell_thatch_f1_w20": "330,420,800,760"}
BG = (40, 44, 52, 255)


def load(path):
    im = Image.open(path).convert("RGBA")
    bg = Image.new("RGBA", im.size, BG)
    bg.alpha_composite(im)
    return bg


def font(size=22):
    for p in ("C:/Windows/Fonts/msyh.ttc", "/usr/share/fonts/truetype/wqy/wqy-microhei.ttc"):
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def sheet_all(out, title):
    tmp = os.path.join(out, "_all")
    shutil.rmtree(tmp, ignore_errors=True)
    os.makedirs(tmp)
    names = sorted({e["card"] for e in json.load(open(MANIFEST, encoding="utf-8"))
                    if e["card"].startswith("shell_")})
    for n in names:
        shutil.copy(os.path.join(CARDS, n + ".png"), os.path.join(tmp, n + ".png"))
    dst = os.path.join(out, "shells_after.png")
    subprocess.run([sys.executable, os.path.join(HERE, "contact_sheet.py"), tmp, dst,
                    "--cols", "8", "--thumb", "300", "--title", title], check=True)
    return names


def sheet_before_after(out, names, rev, title):
    pb = os.path.join(out, "_before")
    shutil.rmtree(pb, ignore_errors=True)
    os.makedirs(pb)
    rel = os.path.relpath(CARDS, ROOT).replace(os.sep, "/")
    for n in names:
        p = subprocess.run(["git", "show", "%s:%s/%s.png" % (rev, rel, n)], capture_output=True)
        if p.returncode != 0:
            raise SystemExit("取不到 %s 在 %s 里的入库图" % (n, rev))
        open(os.path.join(pb, n + ".png"), "wb").write(p.stdout)
    f = font()
    rows = []
    for n in names:
        a, b = load(os.path.join(pb, n + ".png")), load(os.path.join(CARDS, n + ".png"))
        k = 430.0 / max(a.height, b.height)
        rows.append((n, a.resize((int(a.width * k), int(a.height * k)), Image.LANCZOS),
                     b.resize((int(b.width * k), int(b.height * k)), Image.LANCZOS)))
    w = max(a.width + b.width + 64 for _, a, b in rows) + 40
    h = sum(max(a.height, b.height) + 52 for _, a, b in rows) + 80
    sheet = Image.new("RGBA", (w, h), (24, 26, 30, 255))
    dr = ImageDraw.Draw(sheet)
    dr.text((20, 16), title, font=f, fill=(235, 235, 235, 255))
    y = 60
    for n, a, b in rows:
        sheet.alpha_composite(a, (20, y + 30))
        sheet.alpha_composite(b, (a.width + 64, y + 30))
        dr.text((20, y + 2), n, font=f, fill=(200, 200, 200, 255))
        y += max(a.height, b.height) + 52
    sheet.save(os.path.join(out, "before_after.png"))


def sheet_1to1(out, names, boxes, title):
    crops = []
    for n in names:
        if n not in boxes:
            continue
        x0, y0, x1, y1 = [float(v) for v in boxes[n].split(",")]
        crops.append((n, load(os.path.join(CARDS, n + ".png")).crop((int(x0), int(y0), int(x1), int(y1)))))
    if not crops:
        return
    f = font()
    w = sum(c.width for _, c in crops) + 16 * (len(crops) - 1) + 40
    h = max(c.height for _, c in crops) + 96
    sheet = Image.new("RGBA", (w, h), (24, 26, 30, 255))
    dr = ImageDraw.Draw(sheet)
    dr.text((20, 14), title, font=f, fill=(235, 235, 235, 255))
    x = 20
    for n, c in crops:
        dr.text((x, 54), n, font=font(18), fill=(200, 200, 200, 255))
        sheet.alpha_composite(c, (x, 84))
        x += c.width + 16
    sheet.save(os.path.join(out, "windows_1to1.png"))


def main():
    ap = argparse.ArgumentParser(description="立面验收出图（联系表 + 前后并排 + 窗部 1:1）")
    ap.add_argument("--out", default=os.path.join("temp", "shots_facade"))
    ap.add_argument("--cards", default=",".join(DEFAULT_CARDS), help="前后并排 / 1:1 局部用的卡名")
    ap.add_argument("--box", action="append", default=[], help="卡名=x0,y0,x1,y1（卡像素），可重复")
    ap.add_argument("--before", default=None, help="改前入库图所在的提交（不给就不出前后并排）")
    ap.add_argument("--title", default="立面验收")
    ap.add_argument("--no-all", action="store_true", help="不出全部壳体卡的缩略联系表")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    names = [s.strip() for s in a.cards.split(",") if s.strip()]
    boxes = dict(DEFAULT_BOX)
    for b in a.box:
        k, v = b.split("=", 1)
        boxes[k.strip()] = v
    made = []
    if not a.no_all:
        n = sheet_all(a.out, a.title)
        print("联系表 %d 张" % len(n))
        made.append("shells_after.png")
    if a.before:
        sheet_before_after(a.out, names, a.before, "%s：%s（左） → 现在（右）" % (a.title, a.before[:8]))
        made.append("before_after.png")
    sheet_1to1(a.out, names, boxes, "%s · 窗部 1:1 局部（卡像素原尺寸）" % a.title)
    made.append("windows_1to1.png")
    for m in made:
        print(os.path.abspath(os.path.join(a.out, m)).replace(os.sep, "/"))


main()
