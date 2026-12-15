# -*- coding: utf-8 -*-
"""小游戏图标·手机尺寸对照表：把小游戏用到的母题按界面上的真实显示尺寸缩出来摆在一起，
看 18~30 逻辑像素下还认不认得出。只读正片图标库成品，不渲染、不合成。

出图到 <仓库根>/temp/minigame_sheet/：
  sheet_p*.png   总表——每枚母题一格：用在哪 ＋ 64 原图 ＋ 30/24/20/18/16 像素缩略，
                 深色底与中灰底各一行（界面是黑玻璃，图标要在深色上立得住）
  rows.png       列表行仿真——物品按仓库页的样子排成行（图标 28 像素），出 2 倍图

用到的母题从小游戏源码里读（对照表＋物品目录＋其余 icon: '…'），不另维护清单；
库里没有成品的标「矢量」（代码画的顶位）或「占位」（手绘方框写首字）。

用法:
  python tools/optional/icon_modeling/minigame_sheet.py              # 全部
  python tools/optional/icon_modeling/minigame_sheet.py 原木 铁锭     # 只看指定母题"""
import io
import os
import re
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
MG = os.path.join(ROOT, "stick-minigame")
SRC = os.path.join(MG, "src")
LIB = os.path.join(ROOT, "stick-world", "assets", "icons")
OUT = os.path.join(ROOT, "temp", "minigame_sheet")

# 界面上的真实显示尺寸（逻辑像素）：卡片 30、列表行 28、用料行 18、按钮与页签 20~24
SIZES = (30, 24, 20, 18, 16)
DARK, GRAY = (13, 15, 19), (58, 63, 71)
PAGE = 10  # 每页几枚母题

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")


def read(*rel):
    return io.open(os.path.join(SRC, *rel), encoding="utf-8").read()


def font(sz):
    for p in ("C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/simhei.ttf"):
        try:
            return ImageFont.truetype(p, sz)
        except Exception:
            pass
    return ImageFont.load_default()


# ── 用到的母题：母题 -> [(用在哪, 条目id)]，按出现顺序 ──────────────────────────
need = {}


def add(name, where, key=""):
    need.setdefault(name, [])
    if (where, key) not in need[name]:
        need[name].append((where, key))


# 目录里的 id -> 中文名（建筑、组织、产地）
names = {}
for fn in ("buildings.ts", "orgs.ts", "terrain.ts"):
    for k, v in re.findall(r"id:\s*'(\w+)'\s*,\s*name:\s*'([^']+)'", read("core", "catalog", fn)):
        names[k] = v

icons_ts = read("app", "ui", "icons.ts")
WHERE = {"BUILDING_ICON": "建筑", "ORG_ICON": "组织", "SITE_ICON": "产地", "TAB_ICON": "页签"}
for m in re.finditer(r"(BUILDING_ICON|ORG_ICON|SITE_ICON|TAB_ICON)[^=]*=\s*\{(.*?)\n\};", icons_ts, re.S):
    table, body = m.group(1), m.group(2)
    for k, v in re.findall(r"(\w+):\s*(?:SEAL|'([^']+)')", body):
        add("印章" if v == "" else v, WHERE[table], names.get(k, k))

items = []  # (物品id, 物品名, 类别, 母题)——目录顺序即仓库页顺序
for iid, nm, cat, ic in re.findall(
        r"id:\s*'(\w+)'\s*,\s*name:\s*'([^']+)'\s*,\s*cat:\s*'(\w+)'\s*,\s*icon:\s*'([^']+)'",
        read("core", "catalog", "items.ts")):
    items.append((iid, nm, cat, ic))
    add(ic, "物品", nm)

# 矢量顶位：成品没到位时的备胎，登记处不一定还在（成品齐了就删）
_vec = os.path.join(SRC, "app", "ui", "itemIcons.ts")
vectors = set(re.findall(r'registerVectorIcon\(\s*"([^"]+)"', io.open(_vec, encoding="utf-8").read())) if os.path.exists(_vec) else set()

for dp, dn, fns in os.walk(SRC):
    for f in fns:
        if not f.endswith(".ts") or f in ("icons.ts", "items.ts", "itemIcons.ts"):
            continue
        rel = os.path.relpath(os.path.join(dp, f), SRC).replace("\\", "/")
        if rel.startswith("core/catalog"):
            continue
        text = io.open(os.path.join(dp, f), encoding="utf-8").read()
        for ic in re.findall(r"icon:\s*'([^']+)'", text):
            add(ic, "界面", os.path.splitext(f)[0])
        # 纯图标钮的面孔与面板标题的图标也是按母题名取图：iconButton(id, {…}, '母题')、shell(ui, {…}, '标题', '母题')
        for ic in re.findall(r"iconButton\(\s*[^,]+,\s*\{[^}]*\},\s*'([^']+)'", text):
            add(ic, "图标钮", os.path.splitext(f)[0])
        for ic in re.findall(r"shell\(\s*\w+,\s*\{[^}]*\},\s*'[^']*',\s*'([^']+)'", text):
            add(ic, "面板标题", os.path.splitext(f)[0])


def status(name):
    if os.path.exists(os.path.join(LIB, name + "_64.png")):
        return "ok"
    return "vector" if name in vectors else "placeholder"


# 顺序：物品（目录序）→ 建筑 → 组织 → 产地 → 页签 → 图标钮与面板标题 → 其余界面
rank = {"物品": 0, "建筑": 1, "组织": 2, "产地": 3, "页签": 4, "图标钮": 5, "面板标题": 5, "界面": 6}
wanted = sys.argv[1:]


def order(item):
    name, uses = item
    return (min(rank[w] for w, _ in uses), [u for u in items if u[3] == name][0][1] if any(w == "物品" for w, _ in uses) else "")


motifs = [it for it in need.items() if not wanted or it[0] in wanted]
motifs.sort(key=order)
os.makedirs(OUT, exist_ok=True)


def lib_img(name):
    p = os.path.join(LIB, name + "_64.png")
    return Image.open(p).convert("RGBA") if os.path.exists(p) else None


def placeholder(name, px, st):
    """库里没有成品时的替代格：矢量顶位写「矢量」，通用占位写首字（与游戏里缺图的回退同口径）"""
    im = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rectangle([0.5, 0.5, px - 1.5, px - 1.5], outline=(255, 255, 255, 90), width=1)
    txt = "矢量" if st == "vector" else name[0]
    d.text((px / 2, px / 2), txt, font=font(max(8, int(px * (0.36 if st == "vector" else 0.55)))),
           fill=(200, 205, 214, 200), anchor="mm")
    return im


def thumb(name, px, st, img):
    if img is None:
        return placeholder(name, px, st)
    return img.resize((px, px), Image.LANCZOS)


# ── 总表 ────────────────────────────────────────────────────────────────────
F_T, F_N, F_U, F_S = font(20), font(17), font(13), font(11)
NAME_W, USE_W, CELL0, CELL = 118, 250, 76, 52
BLOCK_H = 2 * (CELL0 + 14)
pages = [motifs[i:i + PAGE] for i in range(0, len(motifs), PAGE)] or [[]]
for pi, chunk in enumerate(pages):
    W = NAME_W + USE_W + CELL0 + len(SIZES) * CELL + 16
    H = 46 + len(chunk) * (BLOCK_H + 6) + 8
    sheet = Image.new("RGB", (W, H), (28, 31, 37))
    d = ImageDraw.Draw(sheet)
    d.text((10, 12), "小游戏图标·手机尺寸对照表  第 %d/%d 页" % (pi + 1, len(pages)), font=F_T, fill=(236, 238, 244))
    d.text((NAME_W + USE_W + 6, 20), "64 原图 →", font=F_S, fill=(150, 156, 168))
    for si, s in enumerate(SIZES):
        x = NAME_W + USE_W + CELL0 + si * CELL + 4
        d.text((x + 2, 20), "%d" % s, font=F_S, fill=(150, 156, 168))
    for r, (name, uses) in enumerate(chunk):
        y = 46 + r * (BLOCK_H + 6)
        st = status(name)
        d.text((10, y + BLOCK_H / 2), name, font=F_N, fill=(236, 238, 244), anchor="lm")
        tag = {"ok": "", "vector": "矢量", "placeholder": "占位"}[st]
        if tag:
            d.text((10, y + BLOCK_H / 2 + 20), tag, font=F_S, fill=(250, 209, 77), anchor="lm")
        # 用在哪：最多三行
        txt = "、".join(w if w == "物品" or not k else "%s·%s" % (w, k) for w, k in uses)
        for li in range(3):
            seg = txt[li * 30:(li + 1) * 30]
            if seg:
                d.text((NAME_W, y + BLOCK_H / 2 + (li - 1) * 16), seg, font=F_U, fill=(170, 176, 188), anchor="lm")
        img = lib_img(name) if st == "ok" else None
        for bi, bg in enumerate((DARK, GRAY)):
            by = y + bi * (CELL0 + 14)
            d.rectangle([NAME_W + USE_W, by, W - 8, by + CELL0 + 8], fill=bg)
            t = thumb(name, 64, st, img)
            sheet.paste(t, (NAME_W + USE_W + 6, by + 7), t)
            for si, s in enumerate(SIZES):
                t = thumb(name, s, st, img)
                x = NAME_W + USE_W + CELL0 + si * CELL + 4
                sheet.paste(t, (x + (CELL - 6 - s) // 2, by + 7 + (64 - s) // 2), t)
    path = os.path.join(OUT, "sheet_p%d.png" % (pi + 1))
    sheet.save(path)
    print("saved", path)

# ── 列表行仿真：物品按仓库页的样子排成行 ───────────────────────────────────
CAT = {"basic": "基础原料", "mat": "材料", "prod": "制品"}
S2 = 2  # 出 2 倍图：一张图上一个物理像素就是二倍屏手机上的一个物理像素
ROW_H, ICON, COL_W = 46, 28, 390
half = (len(items) + 1) // 2 or 1
cols = [items[:half], items[half:]]
H2 = 40 + (half + len(CAT)) * (ROW_H + 2) * S2
W2 = len(cols) * COL_W * S2 + (len(cols) + 1) * 16
sheet = Image.new("RGB", (W2, H2), (8, 9, 12))
d = ImageDraw.Draw(sheet)
d.text((16, 10), "仓库页列表行仿真（图标 28 逻辑像素，2 倍图）", font=F_T, fill=(236, 238, 244))
F_ROW, F_CNT, F_SEC = font(15 * S2), font(14 * S2), font(13 * S2)
for ci, col in enumerate(cols):
    x0 = 16 + ci * (COL_W * S2 + 16)
    y0 = 40
    d.rectangle([x0, y0, x0 + COL_W * S2, H2 - 16], fill=(18, 20, 25))
    y = y0 + 8
    last = None
    for iid, nm, cat, ic in col:
        if cat != last:
            y += 6
            d.text((x0 + 24, y), CAT.get(cat, cat), font=F_SEC, fill=(150, 156, 168))
            y += (26 + 2) * S2
            last = cat
        img = lib_img(ic)
        t = thumb(ic, ICON * S2, status(ic), img)
        sheet.paste(t, (x0 + 24, y + (ROW_H * S2 - ICON * S2) // 2), t)
        d.text((x0 + 24 + ICON * S2 + 20, y + ROW_H * S2 // 2), nm, font=F_ROW, fill=(237, 240, 245), anchor="lm")
        d.text((x0 + COL_W * S2 - 24, y + ROW_H * S2 // 2), "128", font=F_CNT, fill=(160, 166, 178), anchor="rm")
        y += (ROW_H + 2) * S2
path = os.path.join(OUT, "rows.png")
sheet.save(path)
print("saved", path)

miss = [n for n in need if status(n) != "ok"]
print("用到的母题 %d 枚；库里没有成品的 %d 枚：%s" % (len(need), len(miss), " ".join(sorted(miss))))
