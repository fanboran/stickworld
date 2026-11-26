# -*- coding: utf-8 -*-
"""props.py —— 建筑道具层（管线 v3 · 写实 PBR）

为什么单独一层
--------------
创始人参考图 `assets/_raw/建筑/smithy.png` 里，道具（带铁箍木桶、铁砧、火炉橙色
火光、长凳、木墩、煤桶）贡献了约 1/3 的画面信息量。建筑本体再准，光秃秃一小块
立面在游戏里也读作"空"。本模块把道具做成可复用积木，由装配器/探针统一挂载。

约定（与 buildings.py 的公共 API 对齐，**不修改 buildings.py**）
--------------
* **正面 = -Y**（与 `window(face_dir=-1.0)`、`door()` 一致）。**落地**道具摆在建筑
  **包围盒最外沿**之外：`y = front_y - depth/2`，`front_y` 取 `measure(ob)["y"][0]`。
  **挂墙件**不能按最外沿贴 —— 深门廊/雨棚立面上最外沿比真实墙面靠前 1.2~1.8m，
  按它挂会整排悬空；挂墙件一律贴 `wall_y_of(...)` 求出的**真实前墙面**（可传
  `wall_y` / `wall_depth`，缺省按 `WALL_PROTRUSION` 从最外沿内退）。
* z 向上，地面 z=0；`box_bottom` 的 xy 是水平中心。
* 确定性：所有随机走 `random.Random(seed)`；同一 seed 逐顶点同结果。
* 材质名沿用 buildings 的材质表（见 `buildings.SPEC_COLOR` / `MATERIAL_ALIAS`）。
  深腔用 `glass`（近黑、非金属），发热用 `fire` / `ember`（自发光）；**要看清内胆
  的照明玻璃**（灯笼/烛罩/蒸馏甑）走 `clear_glass()`，不用低透射的 `glass`/`glass_lead`。

跑法：装配器里 `import props as P; P.dress(b, "smithy", W, front_y, seed=...)`。
"""

import math
import random

import buildings as B

CELL = B.CELL


# ---------------------------------------------------------------- 工具

def _ring(b, center, radius, height, mat, segments=14, axis="Z", taper=1.0):
    b.cylinder(center, radius, height, mat, segments=segments, axis=axis, taper=taper)


def _strip(b, mat, pts, outward=None):
    """一条折线带（薄板贴面），pts 为世界坐标列表。"""
    if len(pts) >= 3:
        b.poly(list(pts), mat, outward=outward)


def _arc_pts(cx, cz, y, r, a0, a1, steps=10):
    """XZ 平面上的圆弧点列（用于炉口/桶口拱形）。"""
    out = []
    for i in range(steps + 1):
        t = float(i) / steps
        a = a0 + (a1 - a0) * t
        out.append((cx + r * math.cos(a), y, cz + r * math.sin(a)))
    return out


def clear_glass():
    """**能看见内胆的照明玻璃 key**：优先 `glazing_win`（并行新增，alpha 真透明），
    未注册则回退 `glass_clear`。

    为什么不能沿用 `glass`（→ glass_win）或 `glass_lead`：两者透射都低
    （glass_lead 最高 0.30），灯笼/烛罩罩上后灯芯与光核被吃掉，游戏尺寸下整盏
    读作"黑灯笼"。`glass_lead` 只留给"灯没点着"的铅条分格款。

    **只给"要看穿罩子看里面"的件用**（灯笼 / 六棱玻璃灯 / 烛罩）。玻璃器皿
    （蒸馏甑 / 瓶 / 高脚杯）的**形体本身**就是读法，要用有色半透的
    `glass_bottle` / `glass_clear` —— 全透明的 glazing_win 会让它们整个消失。
    """
    try:
        return B.magic_key(("glazing_win", "glass_clear"))
    except Exception:
        return "glass_clear"


# ================================================================ 容器类

def barrel(b, x=0.0, y=0.0, z=0.0, r=15.0, h=42.0, mat="wood", band_mat="iron",
           staves=16, bands=3, belly=1.10, lying=False, open_top=False, water=False):
    """木桶（腰鼓形桶身 + 铁箍）。

    腰鼓形靠"下锥 + 上锥"两段拼出，比直筒一眼更像桶；`lying=True` 侧躺（桶口朝
    观察者 -Y），`water=True` 桶口加水面（淬火桶/水桶）。
    """
    if lying:
        cy, cz = y, z + r * belly
        mid = h * 0.5
        _ring(b, (x, cy - mid / 2.0, cz), r, mid, mat, staves, "Y", taper=belly)
        _ring(b, (x, cy + mid / 2.0, cz), r * belly, mid, mat, staves, "Y", taper=1.0 / belly)
        for i in range(bands):
            t = (i + 0.5) / bands
            _ring(b, (x, cy - h * 0.5 + t * h, cz), r * (belly if 0.25 < t < 0.75 else 1.02),
                  3.4, band_mat, staves, "Y")
        if water:
            b.cylinder((x, cy - h * 0.5 - 1.0, cz), r * 0.9, 1.2, "glass", staves, "Y")
        else:
            _ring(b, (x, cy - h * 0.5 - 1.0, cz), r * 0.9, 2.6, "wood_dark", staves, "Y")
        return
    mid = h * 0.46
    _ring(b, (x, y, z + mid / 2.0), r, mid, mat, staves, "Z", taper=belly)
    _ring(b, (x, y, z + mid + (h - mid) / 2.0), r * belly, h - mid, mat, staves, "Z",
          taper=1.0 / belly)
    for i in range(bands):
        t = 0.5 / bands + (1.0 - 1.0 / bands) * (float(i) / max(1, bands - 1)) if bands > 1 else 0.5
        _ring(b, (x, y, z + h * t), r * (belly if 0.30 < t < 0.70 else 1.03), 3.2,
              band_mat, staves)
    if open_top:
        if water:
            b.cylinder((x, y, z + h - 1.5), r * belly * 0.92, 1.4, "glass", staves)
    else:
        _ring(b, (x, y, z + h - 1.5), r * belly * 0.9, 3.0, "wood_dark", staves)


def bucket(b, x=0.0, y=0.0, z=0.0, r=10.0, h=22.0, mat="wood", band_mat="iron",
           handle=True):
    """提桶（上宽下窄 + 一道铁箍 + 提梁）。"""
    _ring(b, (x, y, z + h / 2.0), r * 0.86, h, mat, 12, "Z", taper=1.18)
    _ring(b, (x, y, z + h * 0.86), r * 1.02, 2.6, band_mat, 12)
    if handle:
        for sx in (-1.0, 1.0):
            b.box_bottom((3.0, 3.0, 12.0), (x + sx * r * 0.95, y), z + h - 1.0, band_mat)


def trough(b, x=0.0, y=0.0, z=0.0, w=76.0, d=26.0, h=24.0, mat="wood"):
    """水槽（四壁 + 水面）。"""
    t = 6.0
    b.box_bottom((w, t, h), (x, y - d / 2.0 + t / 2.0), z, mat)
    b.box_bottom((w, t, h), (x, y + d / 2.0 - t / 2.0), z, mat)
    b.box_bottom((t, d - 2 * t, h), (x - w / 2.0 + t / 2.0, y), z, mat)
    b.box_bottom((t, d - 2 * t, h), (x + w / 2.0 - t / 2.0, y), z, mat)
    b.box_bottom((w - 2 * t, d - 2 * t, 2.0), (x, y), z + h * 0.62, "glass")


def sack(b, x=0.0, y=0.0, z=0.0, r=13.0, h=30.0, mat="canvas", ear=True):
    """麻袋（下鼓上收 + 扎口）。"""
    _ring(b, (x, y, z + h * 0.35), r, h * 0.7, mat, 12, "Z", taper=0.62)
    b.cylinder((x, y, z + h * 0.72), r * 0.42, h * 0.26, mat, 10, "Z", taper=0.75)
    if ear:
        b.box_bottom((7.0, 5.0, 9.0), (x - 3.0, y), z + h * 0.9, mat)
        b.box_bottom((7.0, 5.0, 7.0), (x + 4.0, y), z + h * 0.88, mat)


def crate(b, x=0.0, y=0.0, z=0.0, s=28.0, h=24.0, mat="wood", batten="wood_dark"):
    """货箱（板面 + 四角压条）。"""
    b.box_bottom((s, s * 0.78, h), (x, y), z, mat)
    e = 3.5
    for sx in (-1.0, 1.0):
        b.box_bottom((e, s * 0.78 + 1.0, h + 1.0), (x + sx * (s / 2.0 - e / 2.0), y), z, batten)
    b.box_bottom((s + 1.0, s * 0.78 + 1.0, e), (x, y), z + h - e, batten)
    b.box_bottom((s + 1.0, s * 0.78 + 1.0, e), (x, y), z + 2.0, batten)


def chest(b, x=0.0, y=0.0, z=0.0, w=48.0, d=30.0, h=32.0, mat="wood", iron="iron"):
    """铁件木柜（箱体 + 铁带 + 锁扣）。"""
    b.box_bottom((w, d, h), (x, y), z, mat)
    b.box_bottom((w, d + 1.0, h * 0.30), (x, y), z + h * 0.70, mat)
    for sx in (-0.42, 0.42):
        b.box_bottom((7.0, d + 2.0, h + 1.0), (x + sx * w, y), z, iron)
    b.box_bottom((12.0, 6.0, 12.0), (x, y - d / 2.0 - 2.0), z + h * 0.36, iron)


def log_pile(b, x=0.0, y=0.0, z=0.0, rows=2, per_row=5, r=8.0, seed=0):
    """柴垛：木料沿 X 横堆，**端面朝观察者**（-Y）——游戏尺寸下也一眼读作柴火。"""
    rng = random.Random(seed)
    span = per_row * (r * 2.0 + 2.0)
    y0 = y
    for row in range(rows):
        for i in range(per_row):
            lx = x - span / 2.0 + (i + 0.5) * (span / per_row)
            lz = z + r + row * (r * 1.85)
            ln = 34.0 + rng.uniform(-3.0, 3.0)
            yy = y0 + rng.uniform(-1.5, 1.5)
            _ring(b, (lx, yy, lz), r * rng.uniform(0.85, 1.05), ln, "wood_light", 10, "Y")
            _ring(b, (lx, yy - ln / 2.0 - 0.6, lz), r * 0.72, 1.6, "wood_dark", 10, "Y")
    for i in range(2):                                   # 立柱挡柴
        b.box_bottom((7.0, 7.0, z + rows * r * 1.85 + 10.0 - z), 
                     (x + (i * 2 - 1) * (span / 2.0 + 5.0), y), z, "timber")


def plank_pile(b, x=0.0, y=0.0, z=0.0, w=64.0, n=7, t=3.2, seed=0):
    """晾/存木板：层叠薄板，端面参差。"""
    rng = random.Random(seed)
    for i in range(n):
        zz = z + t * (i + 0.5)
        b.box_bottom((w + rng.uniform(-5.0, 5.0), 22.0, t),
                     (x + rng.uniform(-2.5, 2.5), y), zz, "wood_light")
    for sx in (-1.0, 1.0):
        b.box_bottom((6.0, 24.0, n * t + 2.0), (x + sx * (w / 2.0 - 4.0), y), z, "timber")


def coal_pile(b, x=0.0, y=0.0, z=0.0, w=44.0, h=18.0, seed=0):
    """煤/矿石堆：低矮堆体 + 碎块。

    必须用**深色**（`iron` 的金属基底接近黑）——`stone_dark` 是给墙面石灰岩用的
    浅灰，堆出来读成"一小堆雪"。
    """
    rng = random.Random(seed)
    _ring(b, (x, y, z + h * 0.30), w * 0.42, h * 0.60, "iron", 12, "Z", taper=0.35)
    for i in range(9):
        b.box_bottom((7.5, 7.5, 6.5),
                     (x + rng.uniform(-1.0, 1.0) * w * 0.36,
                      y + rng.uniform(-1.0, 1.0) * w * 0.26), z,
                     "iron" if i % 3 else "stone_dark",
                     rot=(rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2),
                          rng.uniform(0.0, 3.0)))


def haystack(b, x=0.0, y=0.0, z=0.0, r=26.0, h=44.0, mat="thatch", pole=True,
             tufts=7, seed=0):
    """草垛：**低矮圆顶锥**（不是尖锥）+ 散落草梢 + 中柱。

    尖锥在游戏尺寸下会被读成"金色小帐篷"；草垛的正确轮廓是矮胖圆顶 —— 底径大、
    顶部收得快但带圆弧，所以用"下段缓锥 + 上段急锥"两节拼。
    """
    rng = random.Random(seed)
    _ring(b, (x, y, z + h * 0.22), r, h * 0.44, mat, 16, "Z", taper=0.78)
    _ring(b, (x, y, z + h * 0.66), r * 0.78, h * 0.44, mat, 16, "Z", taper=0.42)
    _ring(b, (x, y, z + h * 0.90), r * 0.33, h * 0.20, mat, 14, "Z", taper=0.30)
    for i in range(tufts):                                    # 散落草梢（破掉完美曲面）
        th = rng.uniform(0.0, math.pi * 2.0)
        rr = rng.uniform(0.55, 1.0)
        hz = rng.uniform(0.05, 0.55)
        b.box((6.0, 6.0, 14.0),
              (x + math.cos(th) * r * rr, y + math.sin(th) * r * rr, z + h * hz),
              "straw", rot=(rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), th))
    if pole:
        b.box_bottom((8.0, 8.0, h * 0.55), (x, y), z + h * 0.45, "timber")


# ================================================================ 铁匠/工坊

def anvil(b, x=0.0, y=0.0, z=0.0, mat="iron", stump=True, stump_h=36.0):
    """铁砧（砧角 + 砧尾 + 可选木墩），总高约 62。"""
    base = z + stump_h if stump else z
    if stump:
        _ring(b, (x, y, z + stump_h / 2.0), 17.0, stump_h, "wood_dark", 14)
        _ring(b, (x, y, z + 3.0), 18.5, 6.0, "timber", 14)
    b.box_bottom((36.0, 21.0, 6.0), (x, y), base, mat)                  # 砧座
    b.box_bottom((17.0, 14.0, 13.0), (x, y), base + 6.0, mat)           # 腰
    b.box_bottom((46.0, 20.0, 9.0), (x, y), base + 19.0, mat)           # 砧面
    b.cylinder((x + 30.0, y, base + 23.5), 6.0, 20.0, mat, 10, "X", taper=0.30)  # 砧角
    b.box_bottom((14.0, 17.0, 6.0), (x - 29.0, y), base + 19.0, mat)    # 砧尾
    return {"top": base + 28.0}


def tongs(b, x=0.0, y=0.0, z=0.0, mat="iron"):
    """火钳（两根交叉细杆 + 钳口）。"""
    for sx in (-1.0, 1.0):
        b.box(  # 手柄段
            (5.0, 4.0, 34.0), (x + sx * 5.0, y, z + 17.0), mat,
            rot=(0.0, sx * math.radians(9.0), 0.0))
        b.box_bottom((4.0, 3.0, 22.0), (x + sx * 8.0, y), z + 30.0, mat,
                     rot=(0.0, -sx * math.radians(11.0), 0.0))


def tools_rack(b, x=0.0, y=0.0, z=0.0, w=54.0, mat="timber"):
    """挂墙工具架（横梁 + 挂钩 + 锤与钳），装在立面上。"""
    b.box_bottom((w, 6.0, 7.0), (x, y), z, mat)
    for i in range(3):
        hx = x - w / 2.0 + (i + 0.5) * (w / 3.0)
        b.box_bottom((4.0, 5.0, 9.0), (hx, y - 4.0), z - 9.0, "iron")
    b.box_bottom((9.0, 7.0, 16.0), (x - w / 4.0, y - 7.0), z - 30.0, "iron")     # 锤头
    b.box_bottom((4.0, 4.0, 22.0), (x - w / 4.0, y - 7.0), z - 52.0, "wood")     # 锤柄
    b.box_bottom((13.0, 5.0, 9.0), (x + w / 4.0, y - 7.0), z - 22.0, "iron")     # 钳


def grindstone(b, x=0.0, y=0.0, z=0.0, r=24.0, mat="stone_dark"):
    """磨石（立轮 + 木架 + 摇柄）。"""
    for sx in (-1.0, 1.0):
        b.box_bottom((8.0, 26.0, 34.0), (x + sx * 9.0, y), z, "timber")
    _ring(b, (x, y, z + 34.0 + r * 0.55), r, 13.0, mat, 16, "X")
    b.cylinder((x + 8.0, y, z + 34.0 + r * 0.55), 2.4, 22.0, "iron", 8, "X")
    b.cylinder((x + 20.0, y, z + 34.0 + r * 0.55), 3.0, 16.0, "wood", 8, "X")
    b.box_bottom((26.0, 18.0, 6.0), (x, y), z + 28.0, "timber")


def quench_barrel(b, x=0.0, y=0.0, z=0.0):
    """淬火桶（桶 + 水面 + 插着的铁件）。"""
    barrel(b, x, y, z, r=14.0, h=40.0, open_top=True, water=True)
    b.box((4.0, 4.0, 40.0), (x + 5.0, y, z + 38.0), "iron",
          rot=(0.0, math.radians(18.0), 0.0))
    b.box((4.0, 4.0, 34.0), (x - 6.0, y + 2.0, z + 36.0), "iron",
          rot=(0.0, math.radians(-13.0), 0.0))


# ================================================================ 家具

def bench(b, x=0.0, y=0.0, z=0.0, w=64.0, d=28.0, h=34.0, mat="wood",
          back=False, legs=4):
    """长凳/工作台（带可选靠背）。"""
    b.box_bottom((w, d, 6.0), (x, y), z + h - 6.0, mat)
    if legs == 4:
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                b.box_bottom((7.0, 7.0, h - 6.0),
                             (x + sx * (w / 2.0 - 7.0), y + sy * (d / 2.0 - 7.0)), z, mat)
    else:
        for sx in (-1.0, 1.0):
            b.box_bottom((9.0, d - 4.0, h - 6.0), (x + sx * (w / 2.0 - 8.0), y), z, mat)
    if back:
        for sx in (-1.0, 1.0):
            b.box_bottom((7.0, 7.0, 30.0), (x + sx * (w / 2.0 - 7.0), y + d / 2.0 - 5.0),
                         z + h - 6.0, mat)
        b.box_bottom((w, 6.0, 9.0), (x, y + d / 2.0 - 5.0), z + h + 20.0, mat)


def stool(b, x=0.0, y=0.0, z=0.0, r=13.0, h=28.0, mat="wood", legs=3):
    """圆凳/三脚凳。"""
    _ring(b, (x, y, z + h - 4.0), r, 7.0, mat, 12)
    for i in range(legs):
        th = 2.0 * math.pi * i / legs + 0.4
        b.box_bottom((6.0, 6.0, h - 7.0),
                     (x + math.cos(th) * r * 0.58, y + math.sin(th) * r * 0.58), z, mat)


def table(b, x=0.0, y=0.0, z=0.0, w=62.0, d=34.0, h=44.0, mat="wood"):
    """桌面（板缝 + 四腿 + 横撑）。"""
    b.box_bottom((w, d, 6.0), (x, y), z + h - 6.0, mat)
    b.box_bottom((w, d * 0.9, 4.0), (x, y), z + h - 11.0, mat)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((7.0, 7.0, h - 10.0),
                         (x + sx * (w / 2.0 - 7.0), y + sy * (d / 2.0 - 7.0)), z, mat)
    for sy in (-1.0, 1.0):
        b.box_bottom((w - 14.0, 5.0, 5.0), (x, y + sy * (d / 2.0 - 7.0)), z + h * 0.36, mat)


def signboard(b, x=0.0, y=0.0, z=0.0, w=54.0, h=40.0, mat="wood_dark",
              strap="iron", swing=0.0):
    """悬挂招牌（铁支架 + 吊链 + 木板），挂在立面外。"""
    arm = w * 0.62
    b.box_bottom((7.0, 7.0, 34.0), (x, y), z + h + 6.0, strap)          # 立杆
    b.box((arm, 7.0, 7.0), (x, y - arm / 2.0, z + h + 34.0), strap)     # 横臂
    b.box((w, h, 6.0), (x, y - arm * 0.82, z + h * 0.5), mat, rot=(0.0, math.radians(swing), 0.0))
    for sx in (-1.0, 1.0):
        b.box_bottom((4.0, 4.0, 12.0),
                     (x + sx * (w / 2.0 - 6.0), y - arm * 0.82), z + h - 4.0, strap)
    b.box_bottom((w + 5.0, 7.0, 5.0), (x, y - arm * 0.82), z + h - 4.0, mat)   # 上压条
    b.box_bottom((w + 5.0, 7.0, 5.0), (x, y - arm * 0.82), z, mat)             # 下压条


def lantern(b, x=0.0, y=0.0, z=0.0, s=17.0, h=26.0, bracket=True, lit=True,
            glass=None):
    """灯笼/风灯（铁框 + 玻璃四面 + 顶盖 + 暖光核心）。

    罩体默认走 `clear_glass()`（清水玻璃）—— **必须能看见 `fire` 灯芯**：早期用
    `glass`/`glass_lead` 时透射只有 0.16~0.30，整盏灯在游戏尺寸下发黑（实测）。
    想要"没点灯的黑灯笼"才显式传 `glass="glass_lead"`。
    """
    glass = glass if glass else clear_glass()
    if bracket:
        b.box_bottom((6.0, 6.0, h + 18.0), (x, y), z + h * 0.35, "iron")
        b.box((14.0, 6.0, 6.0), (x, y - 7.0, z + h + 12.0), "iron")
        b.box_bottom((3.0, 3.0, 9.0), (x, y - 12.0), z + h + 3.0, "iron")
    bz = z + h * 0.35
    b.box_bottom((s, s, 4.0), (x, y, ), bz - 4.0, "iron")                     # 底
    b.box_bottom((s * 0.8, s * 0.8, h), (x, y), bz, glass)                    # 玻璃体
    for sx in (-1.0, 1.0):                                                   # 四角框
        b.box_bottom((3.0, 3.0, h), (x + sx * s * 0.42, y - s * 0.42), bz, "iron")
        b.box_bottom((s + 1.0, 3.0, 3.0), (x, y - sx * s * 0.42), bz + h * 0.5, "iron")
    b.box_bottom((s * 1.05, s * 1.05, 7.0), (x, y), bz + h, "iron")           # 顶盖
    if lit:
        b.box_bottom((s * 0.42, s * 0.42, h * 0.5), (x, y), bz + h * 0.22, "fire")


def pot(b, x=0.0, y=0.0, z=0.0, r=11.0, h=20.0, mat="stone_dark", plant=True,
        seed=0, foliage="foliage"):
    """陶罐/花盆：直口厚唇 + 两只小耳；`plant=True` 加一丛阔叶绿植。

    刻意不做成"锥形"——锥体在游戏尺寸下会被读成尖顶小帐篷（我踩过）。罐身用
    直筒 + 外翻厚唇，轮廓才有"罐"的读法。
    """
    rng = random.Random(seed)
    _ring(b, (x, y, z + h * 0.44), r * 0.86, h * 0.88, mat, 14, "Z", taper=1.02)
    _ring(b, (x, y, z + h * 0.88), r * 0.90, h * 0.12, mat, 14, "Z", taper=1.22)  # 口沿外翻
    for sx in (-1.0, 1.0):                                                       # 双耳
        b.box_bottom((4.0, 5.0, 9.0), (x + sx * r * 0.92, y), z + h * 0.68, mat)
    if plant:
        b.cylinder((x, y, z + h * 0.92), r * 0.82, 4.0, "cavity", 12)            # 盆土暗面
        for i in range(6):
            th = rng.uniform(0.0, math.pi * 2.0)
            rr = rng.uniform(0.0, r * 0.5)
            b.box((7.0, 7.0, 13.0),
                  (x + math.cos(th) * rr, y + math.sin(th) * rr, z + h + 9.0),
                  foliage, rot=(rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35), 0.0))


def planter(b, x=0.0, y=0.0, z=0.0, w=44.0, d=18.0, h=20.0, mat="wood",
            seed=0, foliage="foliage"):
    """长条花槽（窗台/墙根用）：木槽 + 一排阔叶。"""
    t = 5.0
    b.box_bottom((w, d, h), (x, y), z, mat)
    b.box_bottom((w, d * 0.86, h * 0.18), (x, y), z + h * 0.8, "cavity")   # 土面
    rng = random.Random(seed)
    n = max(2, int(w / 14.0))
    for i in range(n):
        px = x - w / 2.0 + (i + 0.5) * (w / n)
        for k in range(3):
            b.box((9.0, 9.0, 16.0),
                  (px + rng.uniform(-4.0, 4.0), y + rng.uniform(-3.0, 3.0),
                   z + h + 9.0), foliage,
                  rot=(rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), 0.0))


def ladder(b, x=0.0, y=0.0, z=0.0, h=110.0, w=22.0, mat="wood", lean=9.0):
    """木梯（两根边梁 + 横档），靠墙斜立。"""
    r = math.radians(lean)
    for sx in (-1.0, 1.0):
        b.box((5.0, 5.0, h), (x + sx * w / 2.0, y + math.sin(r) * h * 0.5, z + math.cos(r) * h / 2.0),
              mat, rot=(r, 0.0, 0.0))
    for i in range(int(h / 18.0)):
        zz = z + math.cos(r) * (12.0 + i * 18.0)
        yy = y + math.sin(r) * (12.0 + i * 18.0)
        b.box((w + 3.0, 4.0, 4.0), (x, yy, zz), mat)


# ================================================================ 运输/围挡

def cart(b, x=0.0, y=0.0, z=0.0, w=96.0, d=44.0, mat="wood", iron="iron",
         loaded=0, seed=0):
    """两轮木板车（辐条车轮 + 车厢 + 辕杆 + 载货）。

    车轮是"车"的辨认特征，必须做够大：轮径 60（≈0.79m，符合农用板车），并且
    **带轮辋 + 六根辐条**，否则缩到游戏尺寸只剩一个圆饼，会被读成"地上的圆木片"。
    """
    wr = 30.0
    hub = z + wr
    for sy in (-1.0, 1.0):
        wy = y + sy * (d * 0.54)
        _ring(b, (x - w * 0.20, wy, hub), wr * 0.86, 9.0, "wood_dark", 18, "Y")   # 轮板
        _ring(b, (x - w * 0.20, wy, hub), wr, 4.5, iron, 18, "Y")                 # 轮辋
        for k in range(6):                                                        # 辐条
            a = math.pi * k / 3.0
            b.box((wr * 0.70, 4.0, 5.0),
                  (x - w * 0.20 + math.cos(a) * wr * 0.46, wy,
                   hub + math.sin(a) * wr * 0.46), mat, rot=(0.0, a, 0.0))
        _ring(b, (x - w * 0.20, wy, hub), 7.0, 12.0, "iron", 10, "Y")             # 轮毂
    b.box_bottom((w, d, 9.0), (x, y), z + wr - 4.0, mat)                          # 车厢底
    for sx in (-1.0, 1.0):                                                        # 侧板
        b.box_bottom((9.0, d, 26.0), (x + sx * (w / 2.0 - 4.5), y), z + wr + 5.0, mat)
    b.box_bottom((w, 9.0, 26.0), (x, y + d / 2.0 - 4.5), z + wr + 5.0, mat)       # 后板
    b.box_bottom((w, 9.0, 16.0), (x, y - d / 2.0 + 4.5), z + wr + 5.0, mat)       # 前板（矮）
    for sx in (-1.0, 1.0):                                                        # 辕杆
        b.box((w * 0.52, 7.0, 7.0), (x + (w / 2.0 + w * 0.24), y + sx * d * 0.30,
                                     z + wr + 1.0), mat)
    b.box_bottom((11.0, d * 0.64, 10.0), (x + w / 2.0 + w * 0.48, y), z + wr, mat)  # 横把手
    rng = random.Random(seed)
    if loaded:
        n = max(1, loaded)
        for i in range(n):
            px = x - w * 0.32 + (i * (w * 0.64 / (n - 1)) if n > 1 else 0.0)
            if i % 2 == 0:
                crate(b, px, y + rng.uniform(-3.0, 3.0), z + wr + 5.0, s=27.0, h=23.0)
            else:
                sack(b, px, y + rng.uniform(-3.0, 3.0), z + wr + 5.0, r=12.0, h=26.0)


def wheelbarrow(b, x=0.0, y=0.0, z=0.0, mat="wood"):
    """独轮小推车。"""
    _ring(b, (x + 26.0, y, z + 15.0), 15.0, 6.0, mat, 14, "Y")
    b.box_bottom((50.0, 30.0, 7.0), (x, y), z + 20.0, mat)
    for sx in (-1.0, 1.0):
        b.box_bottom((6.0, 30.0, 15.0), (x + sx * 25.0, y), z + 6.0, mat)
    b.box_bottom((48.0, 6.0, 15.0), (x, y + 12.0), z + 6.0, mat)
    for sx in (-1.0, 1.0):
        b.box((44.0, 5.0, 5.0), (x - 38.0, y + sx * 9.0, z + 26.0), mat)
    b.box_bottom((16.0, 16.0, 5.0), (x + 46.0, y), z + 40.0, mat)


def fence(b, x0, x1, y=0.0, z=0.0, h=54.0, posts=None, mat="wood",
          wattle=False, seed=0, x=0.0):
    """栅栏：默认横杆式（立柱 + 两道横杆），`wattle=True` 编条篱（铁匠铺/田园感）。

    x 为整段平移量（挂载调度用统一站位），x0/x1 是相对跨度。
    """
    x0 = x0 + x
    x1 = x1 + x
    span = abs(x1 - x0)
    if posts is None:
        posts = max(2, int(round(span / 46.0)) + 1)
    rng = random.Random(seed)
    xs = [x0 + (x1 - x0) * (float(i) / (posts - 1)) for i in range(posts)]
    for px in xs:
        b.box_bottom((8.0, 8.0, h + 4.0), (px, y), z, mat)
    if wattle:
        n = int(span / 11.0)
        for i in range(n):
            wx = x0 + (x1 - x0) * ((i + 0.5) / n)
            b.box((span / n + 3.0, 6.0, 5.0), (wx, y, z + h * (0.28 + 0.44 * (i % 2))), mat,
                  rot=(0.0, rng.uniform(-0.10, 0.10), 0.0))
    else:
        for t in (0.45, 0.82):
            b.box((span, 6.0, 7.0), ((x0 + x1) / 2.0, y, z + h * t), mat)
    return {"span": span}


def banner(b, x=0.0, y=0.0, z=0.0, w=26.0, h=54.0, mat="tile", pole=True):
    """垂幡（染色布面 + 上下压条 + 可选挑杆）。

    布面用**染色**（`tile` 是暗砖红、`brick` 是暖橙红）而不是 `canvas` —— 麻布本色
    是灰白，挂出来读成"灰床单"。旗帜是中世纪街景最省钱的"有人味"信号。
    """
    if pole:
        b.box_bottom((6.0, 6.0, h + 22.0), (x, y), z - 12.0, "wood_dark")
        b.box((w + 10.0, 6.0, 6.0), (x, y - w * 0.35 + 3.0, z + h + 6.0), "wood_dark")
    b.box((w, 4.0, h), (x, y, z + h * 0.5), mat)
    b.box((w * 0.55, 2.5, h * 0.72), (x, y - 2.5, z + h * 0.54), "brick")   # 中条徽记
    b.box_bottom((w + 4.0, 6.0, 5.0), (x, y), z + h - 2.0, "iron")
    b.box_bottom((w + 4.0, 6.0, 5.0), (x, y), z, "iron")


def clothesline(b, x0, x1, y=0.0, z=100.0, items=3, seed=0, x=0.0):
    """晾衣绳（两端绑墙 + 挂布）；x 为整段平移量，x0/x1 是相对跨度。

    挂布用**染色布**（tile/brick/canvas 三种交错）——一律麻布本色会读成一片灰床单。
    """
    x0 = x0 + x
    x1 = x1 + x
    b.box((abs(x1 - x0), 2.5, 2.5), ((x0 + x1) / 2.0, y, z), "wood_dark")
    rng = random.Random(seed)
    cloths = ("canvas", "tile", "brick", "plaster_old")
    for i in range(items):
        px = x0 + (x1 - x0) * ((i + 1.0) / (items + 1.0))
        w = rng.uniform(20.0, 34.0)
        hh = rng.uniform(28.0, 48.0)
        b.box((w, 3.0, hh), (px, y, z - hh / 2.0), cloths[i % len(cloths)])


def well(b, x=0.0, y=0.0, z=0.0, r=26.0, mat="stone_dark", roof=True):
    """水井（石圈 + 双柱 + 顶棚 + 吊绳吊桶）。"""
    _ring(b, (x, y, z + 16.0), r, 32.0, mat, 16, "Z")
    _ring(b, (x, y, z + 31.0), r * 0.86, 4.0, "glass", 16)              # 井口暗
    for sx in (-1.0, 1.0):
        b.box_bottom((8.0, 8.0, 76.0), (x + sx * r * 0.82, y), z + 32.0, "timber")
    if roof:
        b.box((r * 2.3, r * 1.9, 7.0), (x, y, z + 112.0), "wood_dark")
        _ring(b, (x, y, z + 124.0), r * 1.02, 18.0, "thatch", 12, "Z", taper=0.1)
    b.cylinder((x, y, z + 100.0), 2.2, 22.0, "wood_dark", 8, "Z")
    bucket(b, x, y, z + 74.0, r=8.0, h=16.0)


def grind_post(b, x=0.0, y=0.0, z=0.0, mat="wood"):
    """拴马桩/系物桩。"""
    b.box_bottom((11.0, 11.0, 84.0), (x, y), z, mat)
    b.box_bottom((15.0, 15.0, 8.0), (x, y), z + 76.0, mat)
    b.box((26.0, 5.0, 5.0), (x, y, z + 70.0), "iron")


def hay_fork(b, x=0.0, y=0.0, z=0.0):
    """干草叉（柄 + 三齿）斜靠墙。"""
    b.box((4.5, 4.5, 82.0), (x, y, z + 41.0), "wood", rot=(math.radians(-12.0), 0.0, 0.0))
    for i in range(3):
        b.box((3.0, 3.0, 22.0), (x + (i - 1) * 6.0, y + 5.0, z + 88.0), "iron",
              rot=(math.radians(-12.0), 0.0, 0.0))


# ================================================================ 立面挂载

def flower_box(b, x=0.0, y=0.0, z=0.0, w=40.0, mat="wood", seed=0):
    """窗台花箱（挂在窗下沿）。"""
    b.box_bottom((w, 15.0, 14.0), (x, y), z, mat)
    b.box_bottom((w - 4.0, 12.0, 3.0), (x, y), z + 11.0, "thatch_old")
    rng = random.Random(seed)
    for i in range(int(w / 9.0)):
        px = x - w / 2.0 + (i + 0.5) * (w / max(1, int(w / 9.0)))
        b.box((5.0, 5.0, 11.0), (px, y + rng.uniform(-2.0, 2.0), z + 15.0), "thatch",
              rot=(rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25), 0.0))


def rope_coil(b, x=0.0, y=0.0, z=0.0, r=12.0, mat="canvas"):
    """成盘缆绳。"""
    for k in range(3):
        _ring(b, (x, y, z + 5.0 + k * 5.0), r - k * 0.9, 4.5, mat, 14)


def mooring_post(b, x=0.0, y=0.0, z=0.0):
    """码头系缆桩（铁环 + 木桩）。"""
    b.box_bottom((14.0, 14.0, 46.0), (x, y), z, "timber")
    b.box_bottom((18.0, 18.0, 7.0), (x, y), z + 40.0, "wood_dark")
    _ring(b, (x, y, z + 33.0), 10.0, 4.0, "iron", 12, "X")


# ================================================================ 二轮：市集/民生道具
#
# 尺寸纪律（与既有 34 件一致）
# ------------------------------
# * 一律按**现实尺寸**建模（1 世界单位 ≈ 1.31cm，1 格 = 32 单位 = 0.42m），
#   挂载时由 `GAME_SCALE` 统一放大到"游戏尺寸可辨"。
# * 只有 r/h/w/d/s 能当主尺寸参数 —— `dress()` 的缩放**只认这五个键**；其余内部
#   尺寸必须从主尺寸派生（`fx = w * 0.42` 之类），否则放大后比例会走形。
# * 复合道具内部调用的子道具（筐、桶、箱）也要按同一比例派生尺寸，否则会出现
#   "放大的摊子上摆着没放大的菜筐"。

def _euler_to(dx, dy, dz):
    """把"局部 +Z 指向 d"的欧拉角解出来（XYZ 序，rz=0）—— 斜腿/斜撑/辕杆用。"""
    ln = math.sqrt(dx * dx + dy * dy + dz * dz) or 1.0
    dx, dy, dz = dx / ln, dy / ln, dz / ln
    rx = math.asin(max(-1.0, min(1.0, -dy)))
    cx = math.cos(rx)
    if abs(cx) < 1e-6:
        return (rx, 0.0, 0.0)
    return (rx, math.atan2(dx / cx, dz / cx), 0.0)


def _strut(b, p0, p1, size, mat, thick=None):
    """两点之间的一根方料（斜腿/斜撑/吊臂/辕杆）—— 免得手算欧拉角。

    `buildings.Builder.box` 只吃轴对齐或欧拉旋转的盒子，斜构件一律靠这个包一层。
    """
    dx, dy, dz = (p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2])
    ln = math.sqrt(dx * dx + dy * dy + dz * dz)
    if ln < 1e-6:
        return
    b.box((size, size if thick is None else thick, ln),
          ((p0[0] + p1[0]) / 2.0, (p0[1] + p1[1]) / 2.0, (p0[2] + p1[2]) / 2.0),
          mat, rot=_euler_to(dx, dy, dz))


def _open_vat(b, x=0.0, y=0.0, z=0.0, r=26.0, h=26.0, mat="wood", seg=16, t=None,
              water=None, band=None, inner="cavity"):
    """**开口**圆盆/圆缸：一圈切向壁板 + 内腔底 + 可选液面 + 可选铁箍。

    为什么不能用 `cylinder`：Builder 的柱体**两头都封盖**，顶盖会把内腔与液面全盖住，
    "敞口容器"就死了。所以壁板必须由 seg 块切向薄板拼（微俯视下能看见的恰好是
    "壁顶一圈 + 内腔暗面 + 液面"这三层）。`trough()` 用四块方板是因为它是方的。
    """
    t = t if t is not None else max(3.0, r * 0.16)
    chord = 2.0 * math.pi * (r - t * 0.5) / seg + 1.6
    for i in range(seg):
        a = 2.0 * math.pi * (i + 0.5) / seg
        cx = x + math.cos(a) * (r - t * 0.5)
        cy = y + math.sin(a) * (r - t * 0.5)
        b.box((t, chord, h), (cx, cy, z + h * 0.5), mat, rot=(0.0, 0.0, a))
    b.cylinder((x, y, z + t * 0.6), r - t, t, inner, seg, "Z")          # 内腔底（暗）
    if water is not None:
        b.cylinder((x, y, z + h - 1.0), r - t * 1.25, 2.0, water, seg)  # 液面
    else:
        b.cylinder((x, y, z + h - 1.6), r - t * 1.15, 1.6, inner, seg)
    if band is not None:
        _ring(b, (x, y, z + h * band), r + 0.6, 3.4, "iron", seg)
    return {"r": r, "h": h}


def _cloth_over_rim(b, x, y, z, r, h, cloth, rng, width=None):
    """一块布搭在缸/盆沿上（缸口一段 + 外垂到地 + 内搭一段）——"有人在干活"的信号。"""
    w = width if width else r * 1.5
    y0 = y - r * 0.55
    b.box((w, r * 0.95, 4.0), (x, y0, z + h + 1.5), cloth)                     # 搭在缸口
    b.box((w, 4.5, h * 1.28), (x, y0 - r * 0.52, z + h * 0.64), cloth,
          rot=(math.radians(-8.0), 0.0, 0.0))                                  # 外垂到地
    b.box((w * 0.78, 4.0, h * 0.46), (x, y0 + r * 0.38, z + h * 0.80), cloth,
          rot=(math.radians(14.0), 0.0, 0.0))                                  # 内搭一段
    b.box((w * 1.02, 3.0, 5.0), (x, y0, z + h - 1.0), cloth if rng.random() < 0.5
          else "cloth_ochre")                                                  # 缸口垂下的褶


def _hen(b, x=0.0, y=0.0, z=0.0, s=1.0, mat="canvas"):
    """母鸡（卵形身 + 竖颈 + 头 + 红冠 + 上翘尾）：3~4 只在笼边走动，"有人养"的信号。

    游戏尺寸下只有 ~30px，所以**不做腿**（细腿会读成"小桌子"）；比例必须是
    "**长 > 高**的卵形身"（第一轮做成半径≈半长的球体，缩下去读成一朵白花）。
    体色用暖白/暖褐的织物材质（`canvas` / `cloth_ochre`）——在这个尺度它们就是
    "一块暖色羽毛"；不要用 `plaster_old`（冷灰会读成石头）。
    """
    _ring(b, (x, y, z + 8.5 * s), 7.6 * s, 26.0 * s, mat, 10, "X", taper=0.62)   # 身
    b.box_bottom((16.0 * s, 13.0 * s, 4.0 * s), (x - 1.0 * s, y), z, mat)        # 腹底（落地）
    b.box((6.0 * s, 6.0 * s, 11.0 * s), (x + 10.0 * s, y, z + 15.0 * s), mat,
          rot=(0.0, math.radians(-16.0), 0.0))                                   # 颈
    b.cylinder((x + 13.0 * s, y, z + 21.0 * s), 5.0 * s, 9.0 * s, mat, 8, "X")   # 头
    b.box_bottom((3.6 * s, 3.6 * s, 4.0 * s), (x + 13.0 * s, y), z + 24.0 * s,
                 "cloth_red")                                                    # 冠
    b.box((3.0 * s, 2.8 * s, 3.0 * s), (x + 18.0 * s, y, z + 19.5 * s), "produce_root",
          rot=(0.0, math.radians(12.0), 0.0))                                    # 喙
    b.box((11.0 * s, 2.6 * s, 6.0 * s), (x - 14.0 * s, y, z + 15.0 * s), mat,
          rot=(0.0, math.radians(-38.0), 0.0))                                   # 翘尾


def _fish(b, x=0.0, y=0.0, z=0.0, ln=34.0, r=7.0, mat="fish", seed=0):
    """一条鱼（头朝 -X）：两节纺锤身 + 浅色腹线 + 背/胸/尾鳍 + 两眼（湿光靠材质）。

    鱼在游戏尺寸下是一条 ~50px 的横条，读法全靠三件事：**纺锤轮廓 + 浅腹（与深色
    背一撞）+ 鳍的碎边**；三者缺一就会被读成"一坨灰纸"。
    """
    cz = z + r * 0.98
    _ring(b, (x + ln * 0.26, y, cz), r, ln * 0.48, mat, 10, "X", taper=0.34)     # 后段（收尾）
    _ring(b, (x - ln * 0.25, y, cz), r * 0.86, ln * 0.50, mat, 10, "X", taper=0.78)  # 前段（头）
    b.box((ln * 0.66, r * 1.15, r * 0.26), (x - ln * 0.05, y, cz - r * 0.80), "canvas")
    b.box((ln * 0.30, 2.0, r * 0.72), (x - ln * 0.02, y, cz + r * 0.94), mat,
          rot=(0.0, math.radians(-16.0), 0.0))                                   # 背鳍
    for sz in (1.0, -1.0):
        b.box((ln * 0.20, 2.0, r * 0.92), (x + ln * 0.55, y, cz + sz * r * 0.60), mat,
              rot=(0.0, math.radians(38.0 * sz), 0.0))                           # 尾鳍
    b.box((ln * 0.16, 2.5, r * 0.55), (x - ln * 0.14, y, cz - r * 0.40), mat,
          rot=(0.0, math.radians(22.0), 0.0))                                    # 胸鳍
    for sy in (-1.0, 1.0):
        b.cylinder((x - ln * 0.40, y + sy * r * 0.78, cz + r * 0.26), r * 0.20, 2.0,
                   "iron", 8, "Y")                                               # 眼
    _ = seed


def _jug(b, x=0.0, y=0.0, z=0.0, r=17.0, h=30.0, mat="clay"):
    """双耳细颈瓶（酒/油/水）：鼓腹 + 收肩 + 细颈 + 外翻口 + 双耳。"""
    _ring(b, (x, y, z + h * 0.30), r * 0.90, h * 0.60, mat, 14, "Z", taper=1.08)
    _ring(b, (x, y, z + h * 0.68), r * 0.98, h * 0.24, mat, 14, "Z", taper=0.64)
    b.cylinder((x, y, z + h * 0.86), r * 0.46, h * 0.22, mat, 12)
    _ring(b, (x, y, z + h * 0.98), r * 0.60, h * 0.07, mat, 12)
    for sx in (-1.0, 1.0):
        b.box_bottom((5.0, 4.0, h * 0.34), (x + sx * r * 0.84, y), z + h * 0.50, mat)


def _basket_load(b, x, y, z_top, r, mat, seed, n=7, k=None):
    """筐面堆货（叶菜/根菜/鱼）：在筐口之上堆一坨，破掉"空筐"的读法。"""
    rng = random.Random(seed)
    k = k if k else r * 0.52
    for i in range(n):
        th = rng.uniform(0.0, math.pi * 2.0)
        rad = rng.uniform(0.0, r * 0.46)
        b.box((k, k, k * 0.72),
              (x + math.cos(th) * rad, y + math.sin(th) * rad,
               z_top + k * 0.32 + rng.uniform(0.0, k * 0.26)),
              mat, rot=(rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35), th))


def basket(b, x=0.0, y=0.0, z=0.0, r=19.0, h=19.0, mat="wicker", rim="wood_light",
           handle=False, bottom=True):
    """柳条筐：敞口微外翻 + 口沿加固圈 + 可选提梁。"""
    _ring(b, (x, y, z + h * 0.47), r * 0.80, h * 0.94, mat, 14, "Z", taper=1.22)
    _ring(b, (x, y, z + h * 0.93), r * 1.04, h * 0.16, rim, 14)
    if bottom:
        b.cylinder((x, y, z + 2.0), r * 0.76, 3.0, rim, 12)
    if handle:
        for sx in (-1.0, 1.0):
            b.box((4.5, 5.0, h * 0.70), (x + sx * r * 0.88, y, z + h * 0.80), mat)
        b.box((r * 1.76, 5.0, 5.0), (x, y, z + h * 1.14), mat)


def produce_baskets(b, x=0.0, y=0.0, z=0.0, r=19.0, h=19.0, seed=0):
    """菜筐堆：两只落地筐 + 一只叠在上面，筐面堆叶菜/根菜。"""
    basket(b, x - r * 1.05, y, z, r=r, h=h)
    _basket_load(b, x - r * 1.05, y, z + h * 0.88, r, "produce", seed + 1)
    basket(b, x + r * 1.05, y - 2.0, z, r=r * 0.95, h=h * 0.95)
    _basket_load(b, x + r * 1.05, y - 2.0, z + h * 0.90, r * 0.95, "produce_root", seed + 2)
    basket(b, x - r * 1.05, y + 1.0, z + h, r=r * 0.86, h=h * 0.84, handle=True)
    _basket_load(b, x - r * 1.05, y + 1.0, z + h + h * 0.80, r * 0.86, "produce",
                 seed + 3, n=5)


def market_stall(b, x=0.0, y=0.0, z=0.0, w=170.0, d=88.0, h=165.0, mat="timber",
                 cloth="cloth_ochre", goods=True, seed=0):
    """市集摊：四柱 + 前柜台（布围裙 + 台面货）+ 前低后高的斜布篷 + 前缘布幔 + 摊下堆货。

    正面 = -Y。三条经验值（都是"从正面看会不会穿帮"倒推的，不要随手改）：
      ① **篷前缘必须高过台面货在屏幕上的顶**：相机俯角 20°，篷前缘（在 y 更靠前处）
         下垂的布幔会遮住它身后的台面货 —— 所以前柱取 `h*0.88`、布幔只挂 14 左右，
         台面货高度压到 `h*0.20` 以内，屏幕上前者才始终在后者上方。
      ② **布篷要压得住柜台**：后柱 h、前柱 h*0.88，前后落差 20~25 单位，
         在 20° 俯角下算下来正好能看见布面（再平就压成一条线）。
      ③ **台前不做整片木板墙**：一块落地木墙会把摊子读成"棚屋"；改成布围裙
         （垂到台面下 ~55%）+ 露出的台腿与摊下堆货，"摊"的读法才成立。
    """
    rng = random.Random(seed)
    fx = w / 170.0                      # dress() 只缩放主尺寸，内部小件按此比例跟随
    pw = 9.0 * fx
    x0, x1 = x - w / 2.0 + pw * 0.6, x + w / 2.0 - pw * 0.6
    yb, yf = y + d / 2.0 - pw * 0.6, y - d / 2.0 + pw * 0.6
    pf = h * 0.88                                                               # 前柱高
    for px in (x0, x1):
        for (py, ph) in ((yb, h), (yf, pf)):
            b.box_bottom((pw, pw, ph), (px, py), z, mat)
    b.box((w + 6.0 * fx, 7.0 * fx, 7.0 * fx), (x, yb, z + h - 12.0 * fx), mat)     # 后梁
    b.box((w + 6.0 * fx, 6.0 * fx, 6.0 * fx), (x, yf, z + pf - 9.0 * fx), mat)     # 前梁
    for px in (x0, x1):                                                            # 侧向斜撑
        _strut(b, (px, yb, z + h - 12.0 * fx), (px, yf, z + pf - 9.0 * fx),
               6.0 * fx, mat)
    # 布篷（前低后高）+ 前后压条 + 前缘布幔
    cz_top = z + h - 6.0 * fx
    cz_bot = z + pf - 4.0 * fx
    y_a, y_b = yb, yf - 18.0 * fx
    rx = math.atan2(cz_top - cz_bot, y_a - y_b)
    ln = math.hypot(y_a - y_b, cz_top - cz_bot)
    b.box((w + 16.0 * fx, ln, 3.0 * fx), (x, (y_a + y_b) / 2.0, (cz_top + cz_bot) / 2.0),
          cloth, rot=(rx, 0.0, 0.0))
    b.box((w + 17.0 * fx, 5.0 * fx, 5.0 * fx), (x, y_a, cz_top + 2.0 * fx), mat)
    b.box((w + 17.0 * fx, 4.0 * fx, 4.0 * fx), (x, y_b, cz_bot - 1.0 * fx), mat)
    nf = max(3, int(w / 42.0))
    for i in range(nf):
        fw = (w + 14.0 * fx) / nf - 5.0 * fx
        fxp = x - (w + 14.0 * fx) / 2.0 + (i + 0.5) * ((w + 14.0 * fx) / nf)
        fh = (14.0 + rng.uniform(-3.0, 4.0)) * fx
        b.box((fw, 3.0 * fx, fh), (fxp, y_b - 0.5 * fx, cz_bot - fh * 0.5 - 2.0 * fx), cloth)
    # 柜台（台面 + 布围裙 + 台腿）
    ct_h = h * 0.42
    ct_w = w - 12.0 * fx
    ct_d = d * 0.62
    cy = y - d * 0.10
    b.box_bottom((ct_w, ct_d, 8.0 * fx), (x, cy), z + ct_h, mat)
    b.box_bottom((ct_w + 4.0 * fx, 5.0 * fx, 5.0 * fx), (x, cy - ct_d / 2.0 + 2.0 * fx),
                 z + ct_h + 8.0 * fx, mat)                                      # 台沿
    b.box((ct_w, 3.5 * fx, ct_h * 0.55), (x, cy - ct_d / 2.0 - 2.0 * fx,
                                          z + ct_h - ct_h * 0.28), cloth)       # 布围裙
    b.box_bottom((ct_w - 10.0 * fx, ct_d * 0.78, 4.0 * fx), (x, cy), z + ct_h * 0.42, "wood")
    for sx in (-1.0, 1.0):
        b.box_bottom((7.0 * fx, ct_d, ct_h), (x + sx * (ct_w / 2.0 - 6.0 * fx), cy),
                     z + 2.0 * fx, mat)
    # 台面货（高度压在 h*0.20 以内，否则会在屏幕上顶到前缘布幔）
    if goods:
        top = z + ct_h + 8.0 * fx
        if w >= 140.0:
            basket(b, x - ct_w * 0.30, cy, top, r=16.0 * fx, h=14.0 * fx)
            _basket_load(b, x - ct_w * 0.30, cy, top + 12.0 * fx, 15.0 * fx, "produce",
                         seed + 5, n=6, k=8.0 * fx)
            crate(b, x + ct_w * 0.06, cy + 2.0 * fx, top, s=28.0 * fx, h=22.0 * fx)
            _basket_load(b, x + ct_w * 0.06, cy + 2.0 * fx, top + 20.0 * fx, 17.0 * fx,
                         "produce_root", seed + 6, n=6, k=8.0 * fx)
            basket(b, x + ct_w * 0.36, cy, top, r=14.0 * fx, h=13.0 * fx)
            _basket_load(b, x + ct_w * 0.36, cy, top + 11.0 * fx, 13.0 * fx, "bread",
                         seed + 7, n=5, k=9.0 * fx)
        else:
            basket(b, x - ct_w * 0.24, cy, top, r=16.0 * fx, h=14.0 * fx)
            _basket_load(b, x - ct_w * 0.24, cy, top + 12.0 * fx, 15.0 * fx, "produce",
                         seed + 5, n=6, k=8.0 * fx)
            crate(b, x + ct_w * 0.26, cy + 2.0 * fx, top, s=26.0 * fx, h=20.0 * fx)
    sack(b, x - ct_w * 0.34, cy + 6.0 * fx, z, r=11.0 * fx, h=26.0 * fx)
    barrel(b, x + ct_w * 0.36, cy + 4.0 * fx, z, r=12.0 * fx, h=34.0 * fx, bands=2)


def market_table(b, x=0.0, y=0.0, z=0.0, w=120.0, d=60.0, h=62.0, mat="wood",
                 cloth="cloth_blue", goods="produce", seed=0):
    """市集案桌（搁凳 + 台板 + 桌裙 + 台面货）：可单摆，也可摆在摊篷下。

    `goods`：`produce` 菜果 / `cheese` 奶酪（圆形酪轮 + 案板 + 刀）。
    """
    rng = random.Random(seed)
    fw = w / 120.0
    b.box_bottom((w, d, 7.0 * fw), (x, y), z + h, mat)
    b.box_bottom((w - 6.0 * fw, d - 6.0 * fw, 4.0 * fw), (x, y), z + h - 9.0 * fw, mat)
    for sx in (-1.0, 1.0):
        b.box_bottom((9.0 * fw, d - 8.0 * fw, h - 4.0 * fw),
                     (x + sx * (w / 2.0 - 10.0 * fw), y), z + 2.0 * fw, "timber")
        b.box_bottom((7.0 * fw, 6.0 * fw, 30.0 * fw),
                     (x + sx * (w / 2.0 - 10.0 * fw), y - d / 2.0 + 4.0 * fw), z, "timber")
    b.box_bottom((w - 26.0 * fw, 5.0 * fw, 5.0 * fw), (x, y), z + h * 0.40, "timber")
    b.box((w + 5.0 * fw, 4.0 * fw, 30.0 * fw), (x, y - d / 2.0 - 1.0 * fw, z + h - 22.0 * fw),
          cloth)                                                            # 桌裙
    top = z + h + 7.0 * fw
    if goods == "cheese":
        for (dx, rr, hh) in ((-w * 0.30, 17.0, 9.0), (-w * 0.10, 15.0, 8.0), (w * 0.14, 13.0, 8.0)):
            _ring(b, (x + dx * fw, y, top + rr * 0.9 * fw), rr * 0.9 * fw, hh * fw,
                  "bread", 14, "Y")
        b.box_bottom((w * 0.30, 12.0 * fw, 5.0 * fw), (x + w * 0.33, y - 2.0 * fw), top,
                     "wood_light")
        b.box((24.0 * fw, 3.0 * fw, 13.0 * fw), (x + w * 0.33, y - 10.0 * fw,
                                                top + 11.0 * fw), "iron")     # 酪刀
    else:
        basket(b, x - w * 0.30, y, top, r=16.0 * fw, h=15.0 * fw)
        _basket_load(b, x - w * 0.30, y, top + 13.0 * fw, 16.0 * fw, "produce", seed + 1, n=6)
        basket(b, x + w * 0.30, y, top, r=15.0 * fw, h=14.0 * fw)
        _basket_load(b, x + w * 0.30, y, top + 12.0 * fw, 15.0 * fw, "produce_root",
                     seed + 2, n=6)
        _jug(b, x + w * 0.06, y + 6.0 * fw, top, r=12.0 * fw, h=22.0 * fw)
        for i in range(2):
            b.box((10.0 * fw, 10.0 * fw, 9.0 * fw),
                  (x - w * 0.08 + i * 12.0 * fw, y - 10.0 * fw, top + 4.0 * fw),
                  "bread", rot=(rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), 0.0))


def awning(b, x=0.0, y=0.0, z=0.0, w=140.0, cloth="cloth_red",
           arms="iron", valance=4):
    """纯布篷（挂立面）：墙面横梁 + 两根斜撑杆 + 斜布面 + 前缘不等长布幔。

    y = **真实前墙面**（贴面件由 `dress()` 定位，见 `wall_y_of`）。布面向 -Y 伸出
    `w*0.42`，靠墙侧高、外缘低 —— 微俯视下能看见布面，不会被压成一条线（§8.1）。

    布幔**必须同色**：两色交替会被读成"一块块方盒"而不是垂布（一轮踩过）。
    布幔之间留缝、长度不一、上缘压一道深色条，"垂布"的读法才立得住。
    """
    proj = w * 0.42
    drop = w * 0.20
    z_top = z + drop
    y0, y1 = y, y - proj
    b.box((w, 7.0, 7.0), (x, y - 3.0, z_top), "timber")                        # 墙面横梁
    for sx in (-1.0, 1.0):                                                     # 斜撑杆
        _strut(b, (x + sx * (w / 2.0 - 6.0), y0 - 2.0, z_top),
               (x + sx * (w / 2.0 - 6.0), y1 + 4.0, z + 2.0), 5.5, arms)
    rx = math.atan2(drop, y0 - y1)
    ln = math.hypot(y0 - y1, drop)
    b.box((w + 12.0, ln, 3.0), (x, (y0 + y1) / 2.0, (z_top + z) / 2.0), cloth,
          rot=(rx, 0.0, 0.0))
    b.box((w + 13.0, 5.0, 5.0), (x, y0 - 2.0, z_top + 2.0), "timber")          # 靠墙压条
    b.box((w + 13.0, 4.0, 4.0), (x, y1 + 2.0, z), "timber")                    # 外缘压条
    n = max(2, int(valance))
    for i in range(n):
        fw = (w + 10.0) / n - w * 0.035
        fxp = x - (w + 10.0) / 2.0 + (i + 0.5) * ((w + 10.0) / n)
        fh = w * 0.14 * (1.0 + 0.26 * ((i % 2) * 2 - 1))
        b.box((fw, 3.0, fh), (fxp, y1 + 1.5, z - fh * 0.5 - 1.0), cloth)
        b.box((fw + 1.5, 4.0, 4.0), (fxp, y1 + 2.5, z - 2.0), "timber")         # 幔上压条


def hanging_sign(b, x=0.0, y=0.0, z=0.0, w=48.0, h=38.0, arm=None, mat="wood_dark",
                 iron="iron", board_mat="cloth_red", emblem=True, swing=0.0):
    """铁艺挂招牌（贴面）：墙面铁座 + 挑臂 + 卷草 + 吊环 + 木牌（可带彩绘牌面）。

    与 `signboard`（旧）的分工：那个是"铁支架 + 木牌"的通用款；这个专做**铁艺挑臂
    挂招牌**（锻铁卷草 + 双吊环 + 彩绘牌面），市集/店铺立面用它才有中世纪街味。
    """
    arm = arm if arm else w * 1.25
    b.box_bottom((10.0, 6.0, h * 1.30), (x, y - 2.0), z - 4.0, iron)           # 墙面竖座
    for k in range(3):
        b.box_bottom((14.0, 9.0, 5.0), (x, y - 3.0), z - 2.0 + k * (h * 0.55), iron)
    _strut(b, (x, y - 3.0, z + h * 1.05), (x, y - arm, z + h * 0.86), 6.0, iron)  # 挑臂（略上翘）
    b.box((6.0, 6.0, 15.0), (x, y - arm * 0.93, z + h * 0.86), iron)
    _ring(b, (x, y - arm * 0.60, z + h * 0.76), 7.5, 4.5, iron, 10, "Y")        # 卷草
    _strut(b, (x, y - arm * 0.66, z + h * 0.80), (x, y - arm * 0.30, z + h * 0.28),
           4.5, iron)                                                           # 斜拉杆
    for sx in (-1.0, 1.0):                                                      # 吊环
        b.box_bottom((3.4, 3.4, 10.0), (x + sx * (w * 0.30), y - arm * 0.86),
                     z + h * 0.60, iron)
    b.box((w, 4.0, h), (x, y - arm * 0.96, z + h * 0.06), mat,
          rot=(0.0, math.radians(swing), 0.0))
    b.box((w + 5.0, 6.0, 4.5), (x, y - arm * 0.96, z + h * 0.52), iron)
    b.box((w + 5.0, 6.0, 4.5), (x, y - arm * 0.96, z - h * 0.44), iron)
    if emblem:
        b.box((w * 0.56, 3.0, h * 0.56), (x, y - arm * 0.96 - 3.6, z + h * 0.04), board_mat)


def standing_board(b, x=0.0, y=0.0, z=0.0, w=44.0, h=66.0, mat="wood",
                   panel="white_stone"):
    """A 字招牌：两块斜立板 + 顶部铁铰 + 白色板面（摊前/店门口的招揽牌）。"""
    for sy in (-1.0, 1.0):
        for sx in (-1.0, 1.0):
            _strut(b, (x + sx * w * 0.44, y + sy * 3.0, z + 2.0),
                   (x + sx * w * 0.10, y + sy * 12.0, z + h), 4.5, mat)
        b.box((w * 0.94, 5.0, h * 0.86), (x, y + sy * 9.0, z + h * 0.48), mat,
              rot=(math.radians(9.0 * sy), 0.0, 0.0))
    b.box((w * 0.74, 3.0, h * 0.56), (x, y - 11.5, z + h * 0.55), panel,
          rot=(math.radians(-9.0), 0.0, 0.0))
    b.box((w * 0.9, 6.0, 6.0), (x, y, z + h - 2.0), "iron")


def fish_table(b, x=0.0, y=0.0, z=0.0, w=110.0, d=52.0, h=60.0, mat="wood", seed=0):
    """鱼摊案板：厚案板 + 三条约 0.45m 的鱼 + 鱼刀 + 台下鱼篓与提桶。"""
    fw = w / 110.0
    b.box_bottom((w, d, 9.0 * fw), (x, y), z + h, "wood_light")               # 厚案板
    b.box_bottom((w + 8.0 * fw, 6.0 * fw, 6.0 * fw), (x, y - d / 2.0 + 3.0 * fw),
                 z + h + 9.0 * fw, "wood")
    for sx in (-1.0, 1.0):
        b.box_bottom((10.0 * fw, d - 10.0 * fw, h - 6.0 * fw),
                     (x + sx * (w / 2.0 - 12.0 * fw), y), z, "timber")
    b.box_bottom((w - 20.0 * fw, d - 16.0 * fw, 5.0 * fw), (x, y), z + h * 0.52, "timber")
    basket(b, x - w * 0.30, y, z + h * 0.52 + 5.0 * fw, r=15.0 * fw, h=14.0 * fw)
    _basket_load(b, x - w * 0.30, y, z + h * 0.52 + 19.0 * fw, 15.0 * fw, "fish", seed + 1, n=5)
    bucket(b, x + w * 0.33, y + 2.0 * fw, z + h * 0.52 + 5.0 * fw,
           r=9.0 * fw, h=18.0 * fw)
    top = z + h + 9.0 * fw
    for i in range(3):
        _fish(b, x - w * 0.30 + i * (w * 0.30), y - 9.0 * fw + i * 7.0 * fw, top,
              ln=w * 0.40, r=w * 0.082, seed=seed + i)
    b.box((30.0 * fw, 3.0 * fw, 15.0 * fw), (x + w * 0.44, y + 12.0 * fw, top + 14.0 * fw),
          "iron")                                                              # 鱼刀
    b.box_bottom((26.0 * fw, 16.0 * fw, 8.0 * fw), (x - w * 0.46, y + 9.0 * fw),
                 top, "white_stone")                                           # 盐箱


def pottery_row(b, x=0.0, y=0.0, z=0.0, n=5, r=17.0, h=30.0, mat="clay", seed=0):
    """陶器摊：一列大小不一的陶罐/双耳瓶 + 一只侧倒（破掉"一排站桩"的读法）。"""
    rng = random.Random(seed)
    span = r * 2.4 * n
    for i in range(n):
        px = x - span / 2.0 + (i + 0.5) * (span / n)
        rr = r * rng.uniform(0.72, 1.10)
        hh = h * rng.uniform(0.70, 1.15)
        py = y + rng.uniform(-2.0, 2.0)
        if i % 3 == 1:
            _jug(b, px, py, z, r=rr, h=hh, mat=mat)
        else:
            pot(b, px, py, z, r=rr, h=hh, mat=mat, plant=False)
    _ring(b, (x + span * 0.5 + r * 0.95, y, z + r * 0.92), r * 0.90, h * 0.72,
          mat, 12, "Y", taper=0.92)                                             # 侧倒的一只


def wash_tub(b, x=0.0, y=0.0, z=0.0, r=30.0, h=26.0, mat="wood", cloth="cloth_blue",
             cloth2="cloth_red", board=True, bucket_side=True, seed=0):
    """洗衣盆：木箍大盆 + 盆内水面 + 搭在盆沿的湿布 + 斜靠的搓衣板 + 提桶。"""
    rng = random.Random(seed)
    _open_vat(b, x, y, z, r, h, mat, seg=18, t=r * 0.16, water="water", band=0.55)
    _cloth_over_rim(b, x + r * 0.55, y - r * 0.30, z, r * 0.92, h, cloth, rng,
                    width=r * 0.85)
    if board:
        # 搓衣板**靠在盆外侧**（底在身前地面、上端搭在盆沿）：塞进盆里会被盆壁整个
        # 挡住（微俯视下"看不见"就等于没做）。
        bw, bh = r * 1.15, h * 2.1
        bx = x - r * 0.40
        p0 = (bx, y - r * 1.32, z + 2.0)
        p1 = (bx, y - r * 0.46, z + h * 1.95)
        _strut(b, p0, p1, bw, "wood_light", thick=3.6)
        for i in range(4):
            t = 0.18 + i * 0.21
            px = bx
            py = p0[1] + (p1[1] - p0[1]) * t - 2.6
            pz = p0[2] + (p1[2] - p0[2]) * t
            b.box((bw * 0.86, 2.4, 2.6), (px, py, pz), "wood_light",
                  rot=_euler_to(0.0, p1[1] - p0[1], p1[2] - p0[2]))
    if bucket_side:
        bucket(b, x + r * 1.32, y + r * 0.30, z, r=r * 0.32, h=h * 0.76)
        b.box((6.0, 5.0, 10.0), (x + r * 1.05, y + r * 0.20, z + h * 0.9), cloth2,
              rot=(math.radians(-12.0), 0.0, math.radians(20.0)))
    _ = rng


def dye_pots(b, x=0.0, y=0.0, z=0.0, n=3, r=21.0, h=32.0, mat="clay", seed=0):
    """染缸组：数口陶缸（深靛液面）+ 缸沿搭着的染色布 + 靠着的搅棍。"""
    rng = random.Random(seed)
    gap = r * 2.5
    for i in range(n):
        px = x - (n - 1) * gap / 2.0 + i * gap
        py = y + rng.uniform(-3.0, 3.0)
        rv = r * rng.uniform(0.88, 1.08)
        hv = h * rng.uniform(0.86, 1.06)
        _open_vat(b, px, py, z, rv, hv, mat, seg=16, t=rv * 0.20, water="dye_bath",
                  band=0.60)
        if i % 2 == 0:
            _cloth_over_rim(b, px + rv * 0.30, py - rv * 0.35, z, rv * 0.9, hv,
                            "cloth_blue" if i == 0 else "cloth_red", rng,
                            width=rv * 0.9)
        else:
            b.box((5.0, 5.0, hv * 1.95), (px - rv * 0.80, py - rv * 0.25, z + hv * 0.95),
                  "wood", rot=(0.0, math.radians(-20.0), 0.0))                   # 搅棍
            b.box((rv * 0.55, 4.0, hv * 0.80), (px - rv * 1.40, py - rv * 0.30, z + hv * 0.72),
                  "cloth_blue", rot=(0.0, math.radians(-9.0), 0.0))             # 绞布挂杆


def sack_stack(b, x=0.0, y=0.0, z=0.0, r=13.0, h=30.0, seed=0, patch=True):
    """麻袋堆：底层三袋 + 中层两袋 + 顶一袋（逐层错位、层间下沉 20% 才像压着堆）。"""
    rng = random.Random(seed)
    rows = ((0, (-1.0, 0.0, 1.0)), (1, (-0.5, 0.5)), (2, (0.0,)))
    for (lv, offs) in rows:
        lz = z + lv * h * 0.80
        for k in offs:
            px = x + k * r * 1.85 + rng.uniform(-1.5, 1.5)
            py = y + rng.uniform(-3.0, 3.0)
            sack(b, px, py, lz, r=r, h=h * (1.0 - 0.06 * lv), mat="sack", ear=(lv > 1))
            if patch and rng.random() < 0.55:
                b.box((r * 0.9, 3.0, r * 0.7), (px, py - r * 0.95, lz + h * 0.40),
                      "cloth_ochre" if rng.random() < 0.5 else "cloth_red")


def barrel_stand(b, x=0.0, y=0.0, z=0.0, w=104.0, r=13.0, bl=34.0, h=44.0,
                 mat="timber", tap=True):
    """双层酒桶架：四腿木架，下层两只横躺落地、上层两只落在横档上（带龙头）。"""
    lg = max(6.0, w * 0.085)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((lg, lg, h + 6.0), (x + sx * (w / 2.0 - lg * 0.6),
                                            y + sy * (bl * 0.62)), z, mat)
    for sy in (-1.0, 1.0):
        b.box((w, 7.0, 7.0), (x, y + sy * (bl * 0.62), z + h), mat)             # 上层横档
        _strut(b, (x + w / 2.0 - lg * 0.6, y + sy * (bl * 0.62), z + h),
               (x + w / 2.0 - lg * 0.6, y + sy * (bl * 0.62), z), lg * 0.7, mat)
    for sx in (-1.0, 1.0):                                                      # 侧向斜撑
        _strut(b, (x - sx * (w / 2.0 - lg * 0.6), y - bl * 0.62, z + h),
               (x - sx * (w / 2.0 - lg * 0.6), y + bl * 0.62, z + h), lg * 0.7, mat)
    for sx in (-1.0, 1.0):
        barrel(b, x + sx * (w * 0.25), y, z, r=r, h=bl, lying=True)             # 下层
        barrel(b, x + sx * (w * 0.25), y, z + h + 3.5, r=r * 0.94, h=bl * 0.94,
               lying=True)                                                      # 上层
    if tap:
        b.cylinder((x - w * 0.25, y - bl * 0.5 - 3.0, z + h + r * 0.9), 3.0, 10.0,
                   "iron", 8, "Y")
        b.box_bottom((9.0, 6.0, 7.0), (x - w * 0.25, y - bl * 0.5 - 9.0),
                     z + h + r * 0.6, "iron")


def bread_tray(b, x=0.0, y=0.0, z=0.0, w=60.0, h=76.0, d=34.0, mat="wood",
               loaves=5, seed=0):
    """面包架：三层（微前倾）托盘 + 圆面包/长棍 + 盖布角 + 立柱与顶梁。"""
    rng = random.Random(seed)
    fw = w / 60.0
    for sx in (-1.0, 1.0):
        b.box_bottom((7.0 * fw, 7.0 * fw, h), (x + sx * (w / 2.0 - 5.0 * fw), y),
                     z, "timber")
    b.box((w + 6.0 * fw, 5.0 * fw, 5.0 * fw), (x, y, z + h), "timber")
    tilt = math.radians(-7.0)
    for i in range(3):
        sz = z + 12.0 * fw + i * (h * 0.30)
        b.box((w, d, 5.0 * fw), (x, y, sz), mat, rot=(tilt, 0.0, 0.0))
        b.box((w + 3.0 * fw, 4.0 * fw, 5.0 * fw), (x, y - d / 2.0, sz + 3.0 * fw), "timber")
        nn = max(2, loaves // 2)
        for k in range(nn):
            px = x - w * 0.34 + (k + 0.5) * (w * 0.68 / nn)
            rr = w * 0.10 * rng.uniform(0.80, 1.15)
            if i == 1:
                b.box((w * 0.30, rr * 1.5, rr * 0.95), (px, y, sz + 3.0 * fw + rr * 0.5),
                      "bread", rot=(0.0, 0.0, rng.uniform(-0.25, 0.25)))
            else:
                _ring(b, (px, y, sz + 3.0 * fw + rr * 0.52), rr * 0.92, rr * 0.92,
                      "bread", 12, "Y")
    b.box((w * 0.5, d * 0.9, 4.0 * fw), (x + w * 0.22, y, z + 12.0 * fw + h * 0.60 + 6.0 * fw),
          "canvas")                                                             # 盖布


def herb_rack(b, x=0.0, y=0.0, z=0.0, w=64.0, n=6, seed=0, mat="timber"):
    """墙面草药晾架（贴面）：横杆 + 两只托架 + 一束束倒挂的香草/蒜辫。"""
    rng = random.Random(seed)
    b.box((w, 7.0, 7.0), (x, y, z), mat)                                        # 横杆
    for sx in (-1.0, 1.0):                                                      # 托架
        b.box_bottom((6.0, 6.0, 16.0), (x + sx * (w / 2.0 - 8.0), y + 3.0), z - 13.0, mat)
        b.box((22.0, 6.0, 6.0), (x + sx * (w / 2.0 - 14.0), y + 6.0, z - 4.0), mat)
    for i in range(n):
        px = x - w * 0.42 + (i + 0.5) * (w * 0.84 / n)
        ln = w * rng.uniform(0.36, 0.56)
        mm = "foliage" if i % 2 == 0 else "straw"
        _ring(b, (px, y - 2.0, z - 5.0 - ln * 0.5), ln * 0.09, ln, mm, 10, "Z", taper=1.32)
        b.box((7.0, 5.0, 5.0), (px, y - 2.0, z - 6.0), "rope")
        if i % 3 == 2:
            b.box((5.0, 5.0, 9.0), (px + 4.0, y - 2.0, z - 12.0 - ln), "produce_root")


def lantern_post(b, x=0.0, y=0.0, z=0.0, h=196.0, arm=None, mat="timber", lit=True,
                 s=None):
    """立柱灯笼：石座 + 木柱 + 铁箍/挂环 + 挑臂 + 灯笼（自发光）+ 斜撑。

    灯笼复用既有 `lantern()`（`belt/materials` 的 `lamp` 自发光玻璃），所以夜里
    亮的是同一套材质，不会出现"柱子上的灯和门口灯不是一个色"。
    """
    arm = arm if arm else h * 0.16
    s = s if s else h * 0.098
    k = s / 19.0                                    # 内部小件的等比系数（s=19 为标称值）
    b.box_bottom((26.0 * k, 26.0 * k, 12.0 * k), (x, y), z, "stone_dark")
    b.box_bottom((12.0 * k, 12.0 * k, h), (x, y), z + 10.0 * k, mat)
    b.box_bottom((16.0 * k, 16.0 * k, 8.0 * k), (x, y), z + h * 0.35, "iron")
    _ring(b, (x, y, z + h * 0.62), 8.0 * k, 5.0 * k, "iron", 12, "X")
    b.box((arm, 7.0 * k, 7.0 * k), (x, y - arm * 0.5, z + h - 5.0 * k), "iron")   # 挑臂
    _strut(b, (x, y - 3.0 * k, z + h - 26.0 * k),
           (x, y - arm + 5.0 * k, z + h - 8.0 * k), 5.0 * k, "iron")              # 斜撑
    b.box_bottom((5.0 * k, 5.0 * k, 12.0 * k), (x, y - arm + 4.0 * k), z + h - 20.0 * k,
                 "iron")
    lantern(b, x, y - arm + 4.0 * k, z + h - 32.0 * k, s=s, h=s * 1.5,
            bracket=False, lit=lit)


def chicken_coop(b, x=0.0, y=0.0, z=0.0, w=92.0, d=60.0, h=56.0, mat="wood",
                 roof_mat="wood_shingle", hens=3, seed=0):
    """鸡笼：木板笼身 + 单坡顶 + 出入洞（朝前）+ 带横档的踏板坡道 + 散养母鸡。"""
    rng = random.Random(seed)
    fw = w / 92.0
    b.box_bottom((w, d, h), (x, y), z, mat)                                     # 笼身
    b.box_bottom((w * 0.30, 4.0 * fw, h * 0.40), (x - w * 0.16, y - d / 2.0 - 1.0 * fw),
                 z + 2.0 * fw, "cavity")                                        # 出入洞
    b.box((w * 0.34, 5.0 * fw, h * 0.40), (x - w * 0.16, y - d / 2.0 - 3.0 * fw, z + h * 0.22),
          "timber")                                                             # 洞框
    b.box((w + 12.0 * fw, d + 16.0 * fw, 6.0 * fw), (x, y, z + h + 5.0 * fw), roof_mat,
          rot=(math.radians(-7.0), 0.0, 0.0))                                   # 单坡顶
    rl = h * 0.95                                                               # 坡道
    ry = y - d / 2.0 - rl * 0.44
    rz = z + h * 0.21
    ang = math.radians(-58.0)          # 绕 X 转 → 盒子**长边必须是局部 Z**（局部 Y 是坡长会埋进地里）
    b.box((w * 0.30, 4.0 * fw, rl), (x - w * 0.16, ry, rz), "wood_light", rot=(ang, 0.0, 0.0))
    for i in range(4):                                                          # 坡道横档
        s = -rl * 0.34 + i * rl * 0.24
        b.box((w * 0.30 + 3.0 * fw, 3.0 * fw, 3.0 * fw),
              (x - w * 0.16, ry + s * 0.848, rz + s * 0.530), "wood_light", rot=(ang, 0.0, 0.0))
    hs = fw * 1.5
    # 站位全部落在笼身**前方**（oy ≤ -0.6 → y - d*0.6，笼身前沿在 -0.5）：站进笼子
    # 里就是穿模；同时避开 x -0.31w..-0.01w 那段坡道。
    spots = ((-0.62, -0.66), (0.16, -0.92), (0.46, -1.10), (-0.30, -1.18))
    for i in range(max(0, min(hens, len(spots)))):
        (ox, oy) = spots[i]
        _hen(b, x + w * ox, y + d * oy, z, s=hs,
             mat="canvas" if i % 2 == 0 else "cloth_ochre")
    _ = rng


def cart_loaded(b, x=0.0, y=0.0, z=0.0, w=110.0, d=52.0, seed=0, sacks=2, barrels=1,
                hay=True):
    """载货板车：复用 `cart` 的辐条轮组/车厢/辕杆，再压上箱 + 袋 + 卧桶 + 草捆。"""
    cart(b, x=x, y=y, z=z, w=w, d=d, loaded=0)
    fw = w / 110.0
    top = z + 30.0 + 5.0
    crate(b, x - w * 0.22, y + 2.0 * fw, top, s=w * 0.24, h=w * 0.20)
    crate(b, x - w * 0.22, y + 2.0 * fw, top + w * 0.20, s=w * 0.20, h=w * 0.17)
    for i in range(sacks):
        sack(b, x + w * 0.14 + i * w * 0.15, y - 6.0 * fw + i * 5.0 * fw, top,
             r=w * 0.10, h=w * 0.24)
    if barrels:
        barrel(b, x + w * 0.30, y + 3.0 * fw, top, r=w * 0.10, h=w * 0.27, lying=True)
    if hay:
        hay_bale(b, x + w * 0.03, y + 4.0 * fw, top + w * 0.20, w=w * 0.42,
                 d=26.0 * fw, h=22.0 * fw, mat="thatch", seed=seed)
    basket(b, x - w * 0.52, y + d * 0.48, top - 12.0 * fw, r=12.0 * fw, h=12.0 * fw,
           handle=True)


def stone_pile(b, x=0.0, y=0.0, z=0.0, w=88.0, h=40.0, seed=0, cut=True):
    """石料堆：底层一坨深色碎石 + 上面两块**浅色**方整料石 + 撬棍。

    对比是刻意的：碎石用 `stone_dark`、料石用 `stone`。全用浅石在沙土地上会糊成
    一坨"沙堆"，深浅一撞才读得出"石料 + 待砌的料石"。
    """
    rng = random.Random(seed)
    # 底床做成**低平的碎石床**而不是圆锥：圆锥在 20° 俯视下侧面全在暗部，会读成
    # "一顶深色小帐篷"（草垛也踩过同一个坑）。
    _ring(b, (x, y, z + h * 0.09), w * 0.44, h * 0.20, "stone_dark", 12, "Z", taper=0.90)
    for i in range(11):
        a = rng.uniform(0.0, math.pi * 2.0)
        rad = rng.uniform(0.0, w * 0.40)
        s = w * rng.uniform(0.09, 0.17)
        b.box((s, s * 0.82, s * 0.62),
              (x + math.cos(a) * rad, y + math.sin(a) * rad * 0.62,
               z + h * 0.16 + rng.uniform(0.0, h * 0.16)),
              "stone_dark" if i % 3 else "stone",
              rot=(rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), rng.uniform(0.0, 3.0)))
    if cut:
        b.box_bottom((w * 0.42, w * 0.24, h * 0.30), (x - w * 0.10, y), z + h * 0.20, "stone")
        b.box_bottom((w * 0.30, w * 0.20, h * 0.24), (x + w * 0.06, y + w * 0.05),
                     z + h * 0.50, "stone")
        b.box((6.0, 6.0, h * 0.48), (x + w * 0.34, y - w * 0.12, z + h * 0.42), "timber",
              rot=(0.0, math.radians(16.0), 0.0))


def firewood_basket(b, x=0.0, y=0.0, z=0.0, r=20.0, h=22.0, seed=0, lean=2):
    """柴篓：柳条筐 + 竖插的劈柴（端面朝上）+ 斜靠的两根长柴。"""
    rng = random.Random(seed)
    basket(b, x, y, z, r=r, h=h)
    for i in range(7):
        th = rng.uniform(0.0, math.pi * 2.0)
        rad = rng.uniform(0.0, r * 0.62)
        ln = h * rng.uniform(1.5, 2.1)
        lx, ly = x + math.cos(th) * rad, y + math.sin(th) * rad
        b.cylinder((lx, ly, z + ln / 2.0), r * 0.17, ln, "wood_light", 8, "Z",
                   taper=rng.uniform(0.86, 1.0))
        b.cylinder((lx, ly, z + ln - 0.8), r * 0.16, 1.8, "wood_dark", 8, "Z")
    for i in range(lean):
        b.box((6.0, 6.0, h * 1.6), (x + (i * 2 - 1) * r * 0.85, y + r * 0.45, z + h * 0.72),
              "wood", rot=(math.radians(-14.0), 0.0, math.radians((i * 2 - 1) * 10.0)))


def milk_churn(b, x=0.0, y=0.0, z=0.0, r=12.0, h=54.0, mat="iron", lid=True, handle=True):
    """奶桶（束颈高桶）：下宽上收 + 束颈 + 盖 + 双耳 + 底圈。"""
    _ring(b, (x, y, z + h * 0.40), r * 0.92, h * 0.80, mat, 14, "Z", taper=0.74)
    _ring(b, (x, y, z + h * 0.84), r * 0.70, h * 0.10, mat, 14)
    b.cylinder((x, y, z + h * 0.94), r * 0.76, h * 0.08, mat, 14)
    _ring(b, (x, y, z + 2.0), r * 1.02, 4.0, mat, 14)
    if lid:
        b.cylinder((x, y, z + h * 0.99), r * 0.80, 3.0, mat, 14)
        b.box_bottom((5.0, 5.0, 5.0), (x, y), z + h * 1.02, mat)
    if handle:
        for sx in (-1.0, 1.0):
            b.box_bottom((3.0, 4.0, 12.0), (x + sx * r * 0.82, y), z + h * 0.66, mat)


def crate_stack(b, x=0.0, y=0.0, z=0.0, s=30.0, h=26.0, n=3, seed=0, plank=True):
    """货箱堆：三层箱（逐层错位微转）+ 顶上一块散板 + 脚边一捆绳。"""
    rng = random.Random(seed)
    for i in range(n):
        crate(b, x + rng.uniform(-3.0, 3.0), y + rng.uniform(-3.0, 3.0),
              z + i * (h + 1.0), s=s * (1.0 - 0.05 * i), h=h * (1.0 - 0.05 * i))
    if plank:
        b.box((s * 1.5, s * 0.7, 3.0), (x - s * 0.05, y + s * 0.1, z + n * (h + 1.0) + 1.5),
              "wood_light", rot=(0.0, 0.0, math.radians(rng.uniform(-8.0, 8.0))))
        rope_coil(b, x + s * 0.95, y - s * 0.9, z, r=s * 0.42)


def water_butt(b, x=0.0, y=0.0, z=0.0, r=16.0, h=54.0, lid=True, tap=True, bucket2=True):
    """接雨水的立桶：高桶（开口 + 水面）+ 半边板盖 + 铁龙头 + 接水桶。"""
    barrel(b, x, y, z, r=r, h=h, bands=3, mat="wood", open_top=True, water=True)
    if lid:
        for sx in (-1.0, 1.0):
            b.box_bottom((r * 1.3, 5.0, 5.0), (x + sx * r * 0.66, y), z + h - 1.0,
                         "wood_dark")
    if tap:
        b.cylinder((x, y - r * 1.06, z + h * 0.36), 3.2, 12.0, "iron", 8, "Y")
        _ring(b, (x, y - r * 1.06 - 6.0, z + h * 0.30), 4.0, 9.0, "iron", 8, "X")
    if bucket2:
        bucket(b, x + r * 0.55, y - r * 1.55, z, r=r * 0.52, h=h * 0.30)


def hay_bale(b, x=0.0, y=0.0, z=0.0, w=76.0, d=42.0, h=34.0, mat="thatch", seed=0,
             fork=False):
    """草捆（方捆）：两道绳 + 参差的草梢端面（破掉"方盒"的读法）。"""
    rng = random.Random(seed)
    fw = w / 76.0
    b.box_bottom((w, d, h), (x, y), z, mat)
    for i in range(2):
        _ring(b, (x + (i * 2 - 1) * w * 0.26, y, z + h * 0.5), h * 0.56, 3.0 * fw,
              "rope", 12, "X")
    for i in range(8):
        b.box((7.0 * fw, 5.0 * fw, 5.0 * fw),
              (x + w * 0.5 + rng.uniform(-1.0, 1.0),
               y + rng.uniform(-d * 0.4, d * 0.4), z + rng.uniform(3.0, h - 3.0)),
              "straw", rot=(rng.uniform(-0.6, 0.6), rng.uniform(-0.6, 0.6), 0.0))
    if fork:
        hay_fork(b, x + w * 0.42, y + d * 0.30, z)


def stew_pot(b, x=0.0, y=0.0, z=0.0, r=22.0, h=26.0, mat="iron", fire=True, ladle=True):
    """吊锅灶：三脚铁架 + 挂链 + 吊锅（能看见汤面）+ 灶膛余烬（自发光）+ 长柄勺。"""
    top = z + h * 3.0
    for i in range(3):
        a = 2.0 * math.pi * i / 3.0 + math.pi / 2.0
        _strut(b, (x + math.cos(a) * r * 1.05, y + math.sin(a) * r * 1.05, z),
               (x, y, top), r * 0.30, "iron")
    _ring(b, (x, y, top + 4.0), r * 0.22, 8.0, "iron", 10)
    b.box_bottom((r * 0.16, r * 0.16, 14.0), (x, y), top - 8.0, "iron")        # 挂链
    _open_vat(b, x, y, top - 34.0, r, h, mat, seg=16, t=r * 0.15, water="water")
    for sx in (-1.0, 1.0):
        b.box_bottom((r * 0.30, 4.0, 5.0), (x + sx * r * 0.66, y), top - 30.0, "iron")
    _ring(b, (x, y, z + 5.0), r * 0.85, 11.0, "stone_dark", 12)                # 灶圈
    if fire:
        for i in range(5):
            a = math.pi * 2.0 * i / 5.0
            b.box((9.0, 9.0, 7.0),
                  (x + math.cos(a) * r * 0.36, y + math.sin(a) * r * 0.36, z + 9.0),
                  "ember", rot=(0.0, 0.0, a))
        b.box_bottom((r * 0.68, r * 0.68, 8.0), (x, y), z + 8.0, "fire")
    if ladle:
        _strut(b, (x + r * 1.45, y - r * 0.45, z), (x + r * 0.45, y - r * 0.22, top - 26.0),
               4.5, "wood")
        b.cylinder((x + r * 0.50, y - r * 0.22, top - 30.0), r * 0.26, 8.0, "iron", 10)


def broom_bundle(b, x=0.0, y=0.0, z=0.0, h=118.0, n=2, seed=0):
    """靠墙的扫帚/柴捆（贴面）：柄上端抵墙，草梢在下端散开成帚。"""
    rng = random.Random(seed)
    for i in range(n):
        px = x + (i - (n - 1) / 2.0) * h * 0.14
        _strut(b, (px, y - h * 0.22, z), (px, y - 4.0, z + h), h * 0.042, "wood_light")
        for k in range(5):
            th = -0.5 + k * 0.25
            _strut(b, (px + math.sin(th) * h * 0.04, y - h * 0.20, z + h * 0.22),
                   (px + math.sin(th) * h * 0.10,
                    y - h * 0.26 - rng.uniform(0.0, h * 0.04), z + 2.0),
                   h * 0.034, "straw")
        _ring(b, (px, y - h * 0.21, z + h * 0.19), h * 0.058, h * 0.05, "rope", 10, "X")


def flower_bucket(b, x=0.0, y=0.0, z=0.0, r=10.0, h=21.0, n=9, seed=0, bucket2=True):
    """花桶：木提桶里插一把剪下的花（红/蓝花头 + 绿叶茎），旁边再来一只空桶。"""
    rng = random.Random(seed)
    bucket(b, x, y, z, r=r, h=h)
    for i in range(n):
        th = rng.uniform(0.0, math.pi * 2.0)
        rad = rng.uniform(0.0, r * 0.60)
        ln = h * rng.uniform(1.05, 1.65)
        sx, sy = x + math.cos(th) * rad, y + math.sin(th) * rad
        b.box((2.6, 2.6, ln), (sx, sy, z + h + ln * 0.5 - 3.0), "foliage",
              rot=(rng.uniform(-0.22, 0.22), rng.uniform(-0.22, 0.22), 0.0))
        b.box((6.5, 6.5, 6.0),
              (sx + rng.uniform(-2.0, 2.0), sy + rng.uniform(-2.0, 2.0), z + h + ln - 2.0),
              "cloth_red" if i % 2 == 0 else "cloth_blue",
              rot=(rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), rng.uniform(0.0, 3.0)))
    if bucket2:
        bucket(b, x + r * 2.6, y + 3.0, z, r=r * 0.86, h=h * 0.86)


# ================================================================ 三轮：玻璃 / 魔法 / 宗教 / 军政农事
#
# 尺寸纪律（与既有 60 件完全一致，见上）
# ------------------------------
# * 一律**现实尺寸**建模（1 格 = 32 单位 = 0.42m），挂载由 `GAME_SCALE`（1.45×）
#   统一放大到"游戏尺寸可辨"；每件 docstring 里给出真实尺寸，便于反算。
# * 主尺寸只能用 r/h/w/d/s —— `dress()` 的缩放**只认这五个键**，其余内部尺寸必须
#   从主尺寸派生（`t = w * 0.09`），否则放大后比例走形。
# * **玻璃件必须带不透明骨架**：分格由材质承担（`stained_glass` 18cm 格 /
#   `glass_lead` 13cm 格），几何只做外框 / 角柱 / 铁箍。纯玻璃块在游戏尺寸下会读成
#   "一块发光的彩色纸片"。
# * 自发光一律走材质（`lamp` / `fire` / `ember` / `crystal` / `rune_glow` /
#   `glow_water`），几何不另做辉光片 —— 光晕交给探针的合成器 bloom。
# * 挂墙件（FLUSH）的进深必须 ≤10 单位：`dress()` 把它们贴到**真实前墙面**
#   （`wall_y_of()`，缺省按 `WALL_PROTRUSION` 从包围盒最外沿内退），厚了会一半埋进墙里。


def _ring_band(b, cx, cy, z, r, width, h, mat, seg=24):
    """水平圆环**带**：N 块切向薄板拼出的中空圆环（贴地法阵 / 石盆口沿用）。

    不能用 `cylinder`：Builder 的柱体两头封盖，实心圆盘会把环里的东西全盖住
    （与 `_open_vat` 同一个坑）。环带很薄（2~5 单位），微俯视下读作"地上一圈刻痕"。
    """
    chord = 2.0 * math.pi * r / seg + 1.2
    for i in range(seg):
        a = 2.0 * math.pi * (i + 0.5) / seg
        b.box((width, chord, h),
              (cx + math.cos(a) * r, cy + math.sin(a) * r, z + h / 2.0),
              mat, rot=(0.0, 0.0, a))


def _candle(b, x=0.0, y=0.0, z=0.0, h=10.0, r=None, lit=True, holder="bronze",
            drip=True):
    """小蜡烛（铜/铁烛托 + 烛焰 + 垂下的蜡泪）。

    烛焰用 `lamp`（暖橙自发光，强度 2.5）—— 与门口灯笼同一套材质，不会出现
    "供烛比灯笼黄"的错位。蜡泪是**必要的**：没有它，蜡烛只剩一根白柱子。
    """
    r = r if r else h * 0.30
    if holder:
        _ring(b, (x, y, z + h * 0.11), r * 1.75, h * 0.22, holder, 10)
        b.cylinder((x, y, z + h * 0.02), r * 2.0, h * 0.05, holder, 10)
    _ring(b, (x, y, z + h * 0.55), r, h * 0.90, "canvas", 10, "Z", taper=1.05)
    if drip:
        b.box_bottom((r * 0.7, r * 0.5, h * 0.34), (x + r * 0.85, y), z + h * 0.28, "canvas")
        b.box_bottom((r * 0.6, r * 0.5, h * 0.22), (x - r * 0.8, y + r * 0.4), z + h * 0.44,
                     "canvas")
    if lit:
        b.box_bottom((r * 0.9, r * 0.9, h * 0.32), (x, y), z + h * 1.00, "lamp")


def _wheel(b, x=0.0, y=0.0, z=0.0, wr=26.0, mat="wood", rim="iron", axis="Y",
           spokes=6, thickness=9.0):
    """车轮（轮辋 + 轮毂 + 辐条）：`axis="Y"` 轮面朝观察者，`axis="Z"` 平躺。

    车轮的辨认特征是**辐条** —— 缺了它，缩到游戏尺寸只剩一个圆饼，被读成
    "地上的圆木片"（`cart` 里踩过同样的坑）。
    """
    if axis == "Y":
        _ring(b, (x, y, z), wr * 0.86, thickness, mat, 18, "Y")
        for k in range(spokes):
            a = math.pi * k / (spokes / 2.0)
            b.box((wr * 0.74, thickness * 0.5, wr * 0.13),
                  (x + math.cos(a) * wr * 0.46, y, z + math.sin(a) * wr * 0.46),
                  mat, rot=(0.0, a, 0.0))
        _ring(b, (x, y, z), wr, thickness * 0.5, rim, 18, "Y")
        _ring(b, (x, y, z), wr * 0.24, thickness * 1.35, rim, 10, "Y")
    else:
        _ring(b, (x, y, z + thickness * 0.5), wr * 0.86, thickness, mat, 18, "Z")
        for k in range(spokes):
            a = math.pi * k / (spokes / 2.0)
            b.box((wr * 0.74, wr * 0.13, thickness * 0.5),
                  (x + math.cos(a) * wr * 0.46, y + math.sin(a) * wr * 0.46,
                   z + thickness * 0.5), mat, rot=(0.0, 0.0, a))
        _ring(b, (x, y, z + thickness * 0.5), wr, thickness * 0.5, rim, 18, "Z")
        _ring(b, (x, y, z + thickness * 0.6), wr * 0.24, thickness * 1.3, rim, 10, "Z")


# ---------------------------------------------------------------- 玻璃系

def stained_glass_panel(b, x=0.0, y=0.0, z=0.0, w=46.0, h=68.0, frame="iron",
                        broken=True, sill=True, seed=0):
    """彩窗玻璃板（墙挂残片）：铁框 + 三联窗 + 破角 + 底托。**0.60 × 0.89 m**。

    铅条分格由 `stained_glass` 材质给出（18×20cm 宝石色块 + 1.8cm 铅条），几何只做
    外框与两根中竖梃 —— **透明的玻璃必须有不透明骨架**，否则在游戏尺寸下读成
    "一块彩色发光板"。破角露 `cavity` 暗腔 + 底托上几片碎玻璃，比完好一块更像"残片"。
    """
    rng = random.Random(seed)
    t = w * 0.11                      # 框料宽 6.6cm
    d = w * 0.13                      # 框料厚 7.8cm（挂墙件必须薄）
    b.box((w, d, t), (x, y, z + h - t / 2.0), frame)
    b.box((w, d, t), (x, y, z + t / 2.0), frame)
    for sx in (-1.0, 1.0):
        b.box((t, d, h), (x + sx * (w / 2.0 - t / 2.0), y, z + h / 2.0), frame)
    for i in (1, 2):                  # 两根中竖梃（把玻璃分成三联）
        b.box((t * 0.50, d * 0.72, h - 2.0 * t),
              (x - w / 2.0 + i * (w / 3.0), y, z + h / 2.0), frame)
    gw, gh = w - 2.0 * t, h - 2.0 * t
    b.box((gw, d * 0.40, gh), (x, y, z + h / 2.0), "stained_glass")
    if broken:
        b.box((gw * 0.36, d * 0.62, gh * 0.24),          # 右上角塌掉，露暗腔
              (x + gw * 0.30, y - d * 0.05, z + h * 0.74), "cavity")
        for i in range(3):                                # 底托上的碎玻璃
            s = gw * rng.uniform(0.05, 0.10)
            b.box((s, d * 0.5, s * 0.8),
                  (x + gw * rng.uniform(-0.44, 0.44), y - d * 0.55, z + t * 0.55 + s * 0.4),
                  "stained_glass",
                  rot=(rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), 0.0))
    if sill:
        b.box((w * 1.20, d * 1.9, t * 0.85), (x, y + d * 0.35, z - t * 0.45), "stone_dark")
        for sx in (-1.0, 1.0):                            # 两个挂托
            b.box((t * 0.5, d * 1.6, t * 1.7),
                  (x + sx * (w * 0.36), y + d * 0.30, z - t * 2.0), "iron")


def stained_arch_frame(b, x=0.0, y=0.0, z=0.0, w=54.0, h=104.0, lean=12.0, seed=0):
    """尖拱彩窗残框（斜靠墙根）：石框 + 残窗 + 配重石。**1.04 × 2.01 m**。

    尖拱用**两段斜梁**拼（游戏尺寸下折线拱与真拱不可辨，还省面）；窗分三联，
    中联塌掉露暗腔；拱脚压配重石、脚下一摊碎玻璃。`lean` 为斜靠角（默认 12°）。
    """
    rng = random.Random(seed)
    r = math.radians(lean)
    t = w * 0.11
    d = w * 0.12
    H = h * 0.84

    def _P(dx, dz):
        return (x + dx, y + math.sin(r) * dz, z + math.cos(r) * dz)

    def _put(dx, dz, mat, sw, sd, sh):
        px, py, pz = _P(dx, dz)
        b.box((sw, sd, sh), (px, py, pz), mat, rot=(-r, 0.0, 0.0))

    for sx in (-1.0, 1.0):            # 两根直边
        _strut(b, _P(sx * (w * 0.5 - t * 0.5), 0.0), _P(sx * (w * 0.5 - t * 0.5), H),
               d, "stone", thick=t)
    for sx in (-1.0, 1.0):            # 两段斜梁（尖拱）
        _strut(b, _P(sx * (w * 0.5 - t * 0.5), H), _P(0.0, H + h * 0.16), d, "stone",
               thick=t)
    _strut(b, _P(-w * 0.05, H + h * 0.15), _P(w * 0.05, H + h * 0.15), d * 1.05,
           "stone_dark", thick=t * 1.25)                       # 拱顶石
    gw = (w - 3.0 * t) / 3.0
    gh = H - 2.0 * t
    for i in range(3):
        dx = (i - 1) * gw
        if i == 1:                                            # 中联塌掉
            _put(dx, t + gh * 0.52, "cavity", gw * 0.84, d * 0.42, gh * 0.92)
            _put(dx, t + gh * 0.10, "stained_glass", gw * 0.84, d * 0.34, gh * 0.18)
        else:
            _put(dx, t + gh * 0.5, "stained_glass", gw * 0.84, d * 0.40, gh)
    _put(0.0, H + h * 0.08, "stained_glass", w * 0.26, d * 0.36, h * 0.11)
    for dz in (t + gh * 0.30, t + gh * 0.74):                 # 两道横档
        _put(0.0, dz, "stone_dark", w - 2.0 * t, d * 0.62, t * 0.5)
    b.box_bottom((w * 0.95, w * 0.5, h * 0.045), (x, y - w * 0.10), z, "stone_dark")
    for i in range(4):                                        # 脚下碎玻璃
        s = w * rng.uniform(0.05, 0.09)
        b.box((s, s * 0.5, s * 0.7),
              (x + w * rng.uniform(-0.5, 0.5), y - w * rng.uniform(0.20, 0.55),
               z + s * 0.3), "stained_glass",
              rot=(rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), 0.0))


def glass_lantern(b, x=0.0, y=0.0, z=0.0, h=46.0, s=None, lit=True,
                  glass=None, hang=False, seed=0):
    """玻璃灯笼（六棱玻璃罩 + 铁框 + 暖光核）：**全高 0.60 m**。

    与一轮 `lantern`（方、小、四面铁框风灯）的分工：这个是**六棱收腰**的大玻璃罩。
    罩体默认 `clear_glass()`（清水玻璃，透射最高 0.94）—— **必须能看见里面的 `lamp`
    光核**：用 `glass_lead`（透射仅 0.30）时整盏灯在游戏尺寸下发暗、读作"黑灯笼"。
    想要铅条分格款就传 `glass="glass_lead"`，但那样只能当"没点灯"的灯用。
    """
    glass = glass if glass else clear_glass()
    s = s if s else h * 0.60
    r = s / 2.0
    iz = z + h * 0.10
    if hang:
        _ring(b, (x, y, z + h * 1.00), r * 0.32, h * 0.055, "iron", 10)
        b.box_bottom((r * 0.16, r * 0.16, h * 0.16), (x, y), z + h * 0.94, "iron")
    else:
        b.box_bottom((r * 1.5, r * 1.5, h * 0.05), (x, y), z, "iron")
    b.box_bottom((r * 1.52, r * 1.52, h * 0.08), (x, y), iz - h * 0.06, "iron")   # 底托
    _ring(b, (x, y, iz + h * 0.18), r * 0.94, h * 0.32, glass, 6, "Z", taper=1.06)
    _ring(b, (x, y, iz + h * 0.50), r * 1.00, h * 0.30, glass, 6, "Z", taper=0.74)
    _ring(b, (x, y, iz + h * 0.76), r * 0.74, h * 0.22, glass, 6, "Z", taper=0.54)
    for i in range(6):                                       # 六根角棱
        a = 2.0 * math.pi * (i + 0.5) / 6.0
        b.box((r * 0.13, r * 0.13, h * 0.60),
              (x + math.cos(a) * r * 0.90, y + math.sin(a) * r * 0.90, iz + h * 0.40),
              "iron", rot=(0.0, 0.0, a))
    _ring(b, (x, y, iz + h * 0.05), r * 1.05, h * 0.06, "iron", 6)
    _ring(b, (x, y, iz + h * 0.80), r * 0.72, h * 0.05, "iron", 6)
    b.box_bottom((r * 1.55, r * 1.55, h * 0.10), (x, y), iz + h * 0.88, "iron")   # 顶盖
    b.box_bottom((r * 0.34, r * 0.34, h * 0.12), (x, y), iz + h * 0.98, "iron")   # 顶钮
    if lit:
        # 光核要**够大**（六棱柱的内心 = 0.87r，核做到 0.90r 仍塞得下）：
        # 核小了就只能从玻璃缝里看见一个亮点，读不出"这盏灯亮着"。
        b.box_bottom((r * 0.90, r * 0.90, h * 0.48), (x, y), iz + h * 0.14, "lamp")
        b.cylinder((x, y, iz + h * 0.16), r * 0.62, h * 0.05, "fire", 10)
    _ = seed


def potion_bottles(b, x=0.0, y=0.0, z=0.0, w=52.0, h=56.0, d=None, n=6, seed=0):
    """药剂瓶组（双层木架 + 大小瓶 + 蜡封 + 纸签）：**0.68 × 0.73 m**。

    瓶子的第一读法是**细长颈 + 蜡封口**（不是"一排玻璃圆柱"），所以每瓶都由
    "鼓腹 + 细颈 + 蜡封"三节拼；上层小瓶、下层大瓶（架的层级才读得出来），
    另有一支**侧躺**破掉"一排站桩"。
    """
    rng = random.Random(seed)
    d = d if d else w * 0.44
    t = w * 0.07
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((t, t, h), (x + sx * (w / 2.0 - t / 2.0),
                                     y + sy * (d / 2.0 - t / 2.0)), z, "timber")
    b.box_bottom((w, t * 0.6, h * 0.92), (x, y + d / 2.0 - t * 0.5), z, "wood_light")
    for kz in (0.42, 0.90):
        b.box_bottom((w, d, t * 0.7), (x, y), z + h * kz, "wood")
        b.box_bottom((w * 1.06, d * 1.06, t * 0.35), (x, y), z + h * kz + t * 0.7,
                     "wood_light")
    shelf = (z + h * 0.42 + t * 1.05, z + h * 0.90 + t * 1.05)
    n_low = min(n, 3)
    n_up = max(0, n - 3)
    for i in range(n):
        up = i >= n_low
        k = (i - n_low) if up else i
        cnt = n_up if up else n_low
        px = x - w * 0.30 + (k + 0.5) * (w * 0.60 / max(1, cnt))
        # 瓶身**骑在层板前缘**（微俯视下才看得见整只瓶，而不是被层板挡住下半截）
        py = y - d * 0.16 + rng.uniform(-d * 0.06, d * 0.06)
        pz = shelf[1] if up else shelf[0]
        br = w * (rng.uniform(0.070, 0.088) if up else rng.uniform(0.090, 0.120))
        bh = h * (rng.uniform(0.24, 0.32) if up else rng.uniform(0.28, 0.38))
        mat = ("glass_bottle", "glass_clear", "glass_bottle")[i % 3]
        if i == n - 1:                                       # 侧躺的一支（沿 X）
            _ring(b, (px, py, pz + br), br, bh * 0.84, mat, 10, "X", taper=0.74)
            b.cylinder((px - bh * 0.60, py, pz + br), br * 0.34, bh * 0.28, mat, 8, "X")
            b.cylinder((px - bh * 0.78, py, pz + br), br * 0.42, bh * 0.10, "cloth_red",
                       8, "X")
            continue
        _ring(b, (px, py, pz + bh * 0.34), br, bh * 0.68, mat, 10, "Z", taper=0.94)
        _ring(b, (px, py, pz + bh * 0.74), br * 0.94, bh * 0.26, mat, 10, "Z", taper=0.40)
        b.cylinder((px, py, pz + bh * 0.90), br * 0.30, bh * 0.22, mat, 8)
        b.cylinder((px, py, pz + bh * 1.02), br * 0.40, bh * 0.10, "cloth_red", 8)
        if i % 2 == 0:
            b.box((br * 1.3, br * 0.16, bh * 0.30), (px, py - br * 1.02, pz + bh * 0.34),
                  "parchment")


def alembic(b, x=0.0, y=0.0, z=0.0, h=108.0, w=None, heat=True, seed=0):
    """蒸馏器（三足炉 + 葫芦玻璃甑 + 铜曲颈 + 接液瓶）：**全高 1.42 m**。

    四段同框才是"蒸馏器"：**炉火（自发光）→ 玻璃葫芦甑 → 铜曲颈 → 侧面接液瓶**，
    缺任何一段都会被读成"大花瓶"或"火锅"。铜管用 `bronze`（暖金 + 铜绿），
    炉膛走 `fire`/`ember`。甑体保留 `glass_bottle`（绿厚玻璃，透射 0.58~0.82）：
    它的**形体本身**是这段读法，必须看得见 —— 换成全透明的 `clear_glass()`（缺省解析到
    `glazing_win`，alpha 真透明）后甑体在游戏尺寸下直接消失，只剩炉子 + 铜管 + 瓶子。
    接液瓶同理用绿瓶玻璃（小体量、有色反而更像"接了东西"）。
    """
    w = w if w else h * 0.44
    fr = w * 0.46
    b.box_bottom((w * 0.98, w * 0.98, h * 0.03), (x, y), z, "iron")
    for i in range(3):
        a = 2.0 * math.pi * i / 3.0 + math.pi / 6.0
        b.box_bottom((w * 0.075, w * 0.075, h * 0.11),
                     (x + math.cos(a) * fr * 0.82, y + math.sin(a) * fr * 0.82), z, "iron")
    _ring(b, (x, y, z + h * 0.19), fr, h * 0.28, "iron", 14)
    _ring(b, (x, y, z + h * 0.335), fr * 0.90, h * 0.035, "iron", 14)
    if heat:
        b.box_bottom((fr * 1.05, fr * 1.05, h * 0.075), (x, y), z + h * 0.12, "ember")
        b.box_bottom((fr * 0.62, fr * 0.62, h * 0.10), (x, y), z + h * 0.13, "fire")
    bz = z + h * 0.35
    _ring(b, (x, y, bz + h * 0.10), fr * 0.82, h * 0.20, "glass_bottle", 14, "Z",
          taper=1.06)                                          # 下鼓
    _ring(b, (x, y, bz + h * 0.25), fr * 0.87, h * 0.14, "glass_bottle", 14, "Z",
          taper=0.50)                                          # 收腰
    _ring(b, (x, y, bz + h * 0.38), fr * 0.44, h * 0.13, "glass_bottle", 12, "Z",
          taper=1.90)                                          # 上球
    _ring(b, (x, y, bz + h * 0.50), fr * 0.84, h * 0.12, "glass_bottle", 12, "Z",
          taper=0.30)                                          # 甑颈
    nk = bz + h * 0.56
    _strut(b, (x, y, nk), (x + w * 0.18, y, nk + h * 0.11), w * 0.075, "bronze")
    _strut(b, (x + w * 0.18, y, nk + h * 0.11), (x + w * 0.40, y - w * 0.07, nk + h * 0.02),
           w * 0.065, "bronze")
    b.cylinder((x + w * 0.40, y - w * 0.07, nk + h * 0.005), w * 0.038, h * 0.06,
               "bronze", 10, "Z")
    fx = x - w * 0.56                                        # 接液瓶 + 小灯
    _ring(b, (fx, y, z + h * 0.11), w * 0.14, h * 0.18, "glass_bottle", 10, "Z",
          taper=1.04)
    b.cylinder((fx, y, z + h * 0.24), w * 0.05, h * 0.09, "glass_bottle", 8)
    b.cylinder((fx, y, z + h * 0.28), w * 0.062, h * 0.03, "cloth_red", 8)
    _ring(b, (fx, y, z + h * 0.035), w * 0.10, h * 0.07, "iron", 10)
    b.box_bottom((w * 0.10, w * 0.10, h * 0.05), (fx, y), z + h * 0.06,
                 "fire" if heat else "cloth_ochre")
    _ = seed


def candle_glass(b, x=0.0, y=0.0, z=0.0, h=50.0, s=None, lit=True, seed=0):
    """玻璃罩烛台（木座 + 铜箍 + 蜡烛 + 清水玻璃罩）：**全高 0.66 m**。

    罩体用 `clear_glass()`（有 45cm 假反射斜带 + 灰雾斑，缩到游戏尺寸仍读得出"有层
    玻璃"，透射够高才看得见里面的烛焰）—— 酒馆窗台 / 旅店门厅的常见灯具。
    """
    cg = clear_glass()
    s = s if s else h * 0.38
    r = s / 2.0
    b.box_bottom((s * 1.65, s * 1.65, h * 0.055), (x, y), z, "wood_dark")
    _ring(b, (x, y, z + h * 0.10), r * 0.62, h * 0.08, "bronze", 12)
    _ring(b, (x, y, z + h * 0.17), r * 0.20, h * 0.10, "bronze", 10)
    _ring(b, (x, y, z + h * 0.28), r * 0.30, h * 0.10, "canvas", 10)      # 蜡烛
    if lit:
        b.box_bottom((r * 0.28, r * 0.28, h * 0.06), (x, y), z + h * 0.38, "lamp")
    _ring(b, (x, y, z + h * 0.45), r, h * 0.54, cg, 12)                   # 玻璃罩
    for i in range(4):                                                    # 罩体竖棱
        a = 2.0 * math.pi * i / 4.0
        b.box((r * 0.10, r * 0.10, h * 0.55),
              (x + math.cos(a) * r * 0.99, y + math.sin(a) * r * 0.99, z + h * 0.45),
              "iron", rot=(0.0, 0.0, a))
    _ring(b, (x, y, z + h * 0.41), r * 1.08, h * 0.05, "bronze", 12)
    b.cylinder((x, y, z + h * 0.74), r * 0.86, h * 0.05, "bronze", 12)
    b.box_bottom((r * 0.46, r * 0.46, h * 0.07), (x, y), z + h * 0.76, "bronze")
    _ = seed


def crystal_orb(b, x=0.0, y=0.0, z=0.0, r=16.0, stand=True, seed=0):
    """水晶球座（青铜三足座 + 磨砂水晶球）：**球径 0.42 m / 全高 0.56 m**。

    球体用**三段渐缩圆柱**拼（Builder 无球体图元）：下段 0.62r→0.96r、中段等径、
    上段 0.96r→0.60r 再收一个顶帽。三段球与真球在游戏尺寸下不可辨，且六/十六棱
    的分面反而给了"晶体"的转折感（`crystal` 材质的面心亮 / 厚边暗正需要它）。
    """
    if stand:
        sh = r * 1.6
        for i in range(3):
            a = 2.0 * math.pi * i / 3.0 + math.pi / 6.0
            _strut(b, (x + math.cos(a) * r * 0.86, y + math.sin(a) * r * 0.86, z),
                   (x + math.cos(a) * r * 0.40, y + math.sin(a) * r * 0.40, z + sh * 0.86),
                   r * 0.13, "bronze")
        _ring(b, (x, y, z + sh * 0.88), r * 1.05, r * 0.13, "bronze", 14)
        _ring(b, (x, y, z + sh * 0.98), r * 0.60, r * 0.12, "bronze", 12)
        bz = z + sh * 1.02
    else:
        bz = z
    _ring(b, (x, y, bz + r * 0.34), r * 0.62, r * 0.68, "crystal", 16, "Z", taper=1.55)
    _ring(b, (x, y, bz + r * 1.00), r * 0.99, r * 0.30, "crystal", 16, "Z")
    _ring(b, (x, y, bz + r * 1.64), r * 0.94, r * 0.70, "crystal", 16, "Z", taper=0.66)
    b.cylinder((x, y, bz + r * 1.98), r * 0.40, r * 0.10, "crystal", 10)
    _ = seed


def hourglass(b, x=0.0, y=0.0, z=0.0, h=40.0, s=None, sand=True, frame="bronze",
              seed=0):
    """沙漏（铜/木框 + 双锥玻璃 + 流沙）：**全高 0.52 m**。

    玻璃锥必须**锥尖相对**（taper 收到 0.14 而不收到 0：完全收死会破面），中间留
    约 6% 的颈。锥体用 `glass_bottle`（绿瓶玻璃）而不是清水玻璃 —— 沙漏的**剪影就是
    那对玻璃锥**，`glass_clear` 在游戏尺寸下等于没画（只剩一个框 + 一团沙，读作"小钟"，
    实测踩过）；绿玻璃有明确轮廓，里面才轮到沙说话。
    沙用 `produce_root`（暗橙黄土）而不是 `sand`/`cloth_ochre`：`sand` 是地面材质
    （近白）在沙土地上等于隐形；`cloth_ochre` 暖赭仍偏浅、缩到游戏尺寸后沙与玻璃
    糊成一片，只有更暗的土色才读得出"玻璃里有一坨沙"。沙按上下两盏的**锥形**填：
    下盏一坨平顶堆、上盏一个倒锥漏斗、中间一道粗流沙，三处合起来才是"在漏"。
    """
    s = s if s else h * 0.46
    r = s / 2.0
    t = h * 0.075
    b.box_bottom((s * 1.34, s * 1.34, t), (x, y), z, frame)
    b.box_bottom((s * 1.34, s * 1.34, t), (x, y), z + h - t, frame)
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0 + math.pi / 4.0
        b.box((s * 0.13, s * 0.13, h - 2.0 * t),
              (x + math.cos(a) * r * 0.90, y + math.sin(a) * r * 0.90, z + h / 2.0), frame)
    hh = h - 2.0 * t
    _ring(b, (x, y, z + t + hh * 0.25), r * 0.96, hh * 0.50, "glass_bottle", 12, "Z",
          taper=0.14)
    _ring(b, (x, y, z + h - t - hh * 0.25), r * 0.96 * 0.14, hh * 0.50, "glass_bottle", 12,
          "Z", taper=1.0 / 0.14)
    if sand:
        # 下盏：平顶沙堆（底部满、顶面收窄）
        _ring(b, (x, y, z + t + hh * 0.16), r * 0.88, hh * 0.32, "produce_root", 12, "Z",
              taper=0.40)
        # 流沙：够粗（r*0.16 → 游戏里约 2px），细线读不出"在漏"
        b.cylinder((x, y, z + h * 0.37), r * 0.16, h * 0.24, "produce_root", 6)
        # 上盏：倒锥漏斗（沙面在下、向颈部收）
        _ring(b, (x, y, z + h * 0.50 + hh * 0.11), r * 0.16, hh * 0.22, "produce_root", 10,
              "Z", taper=3.4)
    _ = seed


def inkwell_quill(b, x=0.0, y=0.0, z=0.0, w=44.0, d=None, n=3, seed=0):
    """墨水瓶 + 羽毛笔 + 羊皮纸（书案小件组）：**0.58 × 0.36 m**。

    "羽毛"是辨认特征：一根斜插的**长羽**（轴 + 三片羽片 + 羽根）比"一支笔"好读；
    墨水瓶必须是**小方瓶**（厚玻璃 + 深墨），圆瓶在游戏尺寸下只是一个暗点。
    """
    rng = random.Random(seed)
    d = d if d else w * 0.62
    t = w * 0.075
    b.box_bottom((w, d, t), (x, y), z, "wood")
    for sy in (-1.0, 1.0):
        b.box((w, t * 0.6, t * 0.9), (x, y + sy * (d / 2.0 - t * 0.3), z + t * 0.5), "wood_light")
    for sx in (-1.0, 1.0):
        b.box((t * 0.6, d, t * 0.9), (x + sx * (w / 2.0 - t * 0.3), y, z + t * 0.5),
              "wood_light")
    top = z + t
    # 三只小方墨瓶（厚玻璃 + 铜盖）
    for i in range(max(1, n)):
        bx = x - w * 0.28 + i * (w * 0.18)
        bh = w * rng.uniform(0.11, 0.16)
        bw = bh * 0.82
        b.box_bottom((bw, bw, bh), (bx, y + d * 0.10), top, "glass_bottle")
        b.box_bottom((bw * 1.12, bw * 1.12, bh * 0.10), (bx, y + d * 0.10), top + bh,
                     "bronze")
        b.box((bw * 0.5, bw * 0.06, bh * 0.20), (bx, y + d * 0.10 - bw * 0.56, top + bh * 0.5),
              "parchment")
    # 铺开的羊皮纸 + 卷起的一端 + 蜡封
    b.box_bottom((w * 0.36, d * 0.60, t * 0.22), (x + w * 0.26, y - d * 0.10), top,
                 "parchment", rot=(0.0, 0.0, math.radians(8.0)))
    b.cylinder((x + w * 0.05, y - d * 0.10, top + t * 0.5), d * 0.30, w * 0.22,
               "parchment", 10, "Y")
    b.box((w * 0.05, w * 0.04, w * 0.03), (x + w * 0.30, y - d * 0.22, top + t * 0.2),
          "cloth_red")
    # 羽毛笔（斜插，羽片三片；羽片必须够大 —— 细羽在游戏尺寸下就是"两根白线"）
    qx, qy = x - w * 0.46, y - d * 0.08
    p0 = (qx, qy, top)
    p1 = (qx + w * 0.26, qy + w * 0.06, top + w * 1.02)
    _strut(b, p0, p1, w * 0.045, "canvas")
    for k in range(3):
        fx = qx + w * (0.12 + 0.045 * k)
        fz = top + w * (0.60 + 0.16 * k)
        b.box((w * 0.05, w * 0.22, w * 0.34), (fx, qy + w * 0.05, fz), "canvas",
              rot=(0.0, math.radians(-26.0), 0.0))
    b.box((w * 0.05, w * 0.05, w * 0.10), (p0[0], p0[1], p0[2] + w * 0.03), "bronze")


def glass_crate(b, x=0.0, y=0.0, z=0.0, s=44.0, h=42.0, n=5, seed=0):
    """玻璃器皿箱（货箱 + 彩色玻璃器 + 草垫）：**0.58 × 0.55 m**。

    器皿三色混装（`glass_clear` 高脚杯 / `stained_glass` 彩杯 / `glass_bottle` 细瓶），
    箱内垫 `straw`，**一只高杯探出箱口** —— 既破掉"装箱整齐"的读法，也让人从正面
    看见箱里装的是什么。端板比长板矮（能看进箱内，也符合箱子的做法）。
    """
    rng = random.Random(seed)
    t = s * 0.09
    d = s * 0.82
    b.box_bottom((s, d, t), (x, y), z, "wood")
    for sy in (-1.0, 1.0):
        # 长板压到 0.56h、端板 0.44h：**得能看进箱里**（板高过器物时整箱读作"一个
        # 木盒"，里面装什么都不重要了 —— 实测第一版就是这个毛病）
        b.box_bottom((s, t, h * 0.56), (x, y + sy * (d / 2.0 - t / 2.0)), z, "wood")
    for sx in (-1.0, 1.0):
        b.box_bottom((t, d, h * 0.44), (x + sx * (s / 2.0 - t / 2.0), y), z, "wood_light")
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((t * 1.3, t * 1.3, h * 0.66),
                         (x + sx * (s / 2.0 - t * 0.7), y + sy * (d / 2.0 - t * 0.7)), z,
                         "timber")
    b.box_bottom((s - 2.0 * t, d - 2.0 * t, h * 0.24), (x, y), z + t, "straw")
    top = z + t + h * 0.24
    # 器皿以**浅色玻璃**为主（`stained_glass` 彩杯 / `glass_clear` 高脚杯），
    # 只用一只 `glass_bottle` 深绿瓶：全用瓶玻璃时整箱在游戏尺寸下读作"一箱黑棍"。
    pal = ("stained_glass", "glass_clear", "stained_glass", "glass_clear", "glass_bottle")
    for i in range(n):
        px = x - s * 0.30 + (i % 3) * (s * 0.30)
        py = y + (d * 0.15 if i < 3 else -d * 0.15)
        mat = pal[i % len(pal)]
        bh = h * rng.uniform(0.46, 0.72)
        br = s * rng.uniform(0.090, 0.130)
        _ring(b, (px, py, top + bh * 0.34), br, bh * 0.68, mat, 12, "Z", taper=0.84)
        _ring(b, (px, py, top + bh * 0.76), br * 0.86, bh * 0.34, mat, 12, "Z", taper=0.32)
        b.cylinder((px, py, top + bh * 0.94), br * 0.28, bh * 0.20, mat, 8)
    for i in range(3):                                        # 垫草从缝里冒出来
        a = x - s * 0.22 + i * (s * 0.22)
        b.box((s * 0.14, d * 0.16, h * 0.10), (a, y - d * 0.26, top + h * 0.04), "straw",
              rot=(0.0, 0.0, rng.uniform(-0.4, 0.4)))
    _ring(b, (x + s * 0.30, y - d * 0.30, z + h * 0.60), s * 0.105, h * 0.74,
          "stained_glass", 12, "Z", taper=0.36)               # 探出箱口的高杯


# ---------------------------------------------------------------- 魔法系

def rune_stone(b, x=0.0, y=0.0, z=0.0, h=150.0, w=None, d=None, seed=0):
    """符文石碑（方尖碑 + 凹刻符文带 + 基座）：**0.51 × 1.97 m**。

    符文带用 `rune_glow`（材质自带 26×30cm 符文格 + 刻痕自发光 + 9cm 渗光）。
    "凹刻"由**两侧凸出的石壁柱 + 上下石楣**给出：符文面比壁柱退 4 单位，
    微俯视下就成立（真挖凹槽在道具层不值得，且会破面）。
    """
    w = w if w else h * 0.34
    d = d if d else w * 0.60
    b.box_bottom((w * 1.42, d * 1.40, h * 0.10), (x, y), z, "stone_dark")
    b.box_bottom((w * 1.20, d * 1.18, h * 0.05), (x, y), z + h * 0.10, "white_stone")
    bz = z + h * 0.15
    bh = h * 0.74
    b.box_bottom((w, d, bh), (x, y), bz, "stone")
    b.box((w * 0.54, d * 0.26, bh * 0.70), (x, y - d * 0.44, bz + bh * 0.52), "rune_glow")
    for sx in (-1.0, 1.0):                                    # 两侧壁柱（比符文面更凸）
        b.box_bottom((w * 0.17, d * 0.34, bh), (x + sx * w * 0.34, y - d * 0.44), bz,
                     "stone_dark")
    for kz in (0.16, 0.90):                                   # 下槛 + 上楣
        b.box_bottom((w * 0.92, d * 0.30, h * 0.035), (x, y - d * 0.44), bz + bh * kz,
                     "stone_dark")
    b.box_bottom((w * 0.78, d * 0.80, h * 0.07), (x, y), bz + bh, "stone")
    _ring(b, (x, y, bz + bh + h * 0.10), w * 0.55, h * 0.07, "stone_dark", 4, "Z", taper=0.28)
    _ = seed


def crystal_cluster(b, x=0.0, y=0.0, z=0.0, w=58.0, h=56.0, n=4, seed=0):
    """水晶簇摆件（岩基座 + 2~4 根六棱晶柱）：**0.76 × 0.73 m**。

    晶柱用 `buildings.crystal_shard`（六棱柱 + 上尖锥）。**长短必须各异** ——
    等长等角的晶簇在游戏尺寸下会读成"一排玻璃管"。岩基是深色碎石（`stone_dark`），
    与浅色晶柱撞色，才读得出"从石头里长出来"。
    """
    rng = random.Random(seed)
    _ring(b, (x, y, z + h * 0.10), w * 0.42, h * 0.20, "stone_dark", 10, "Z", taper=0.78)
    for i in range(7):
        a = rng.uniform(0.0, 2.0 * math.pi)
        rad = rng.uniform(0.0, w * 0.34)
        s = w * rng.uniform(0.10, 0.19)
        b.box((s, s * 0.86, s * 0.62),
              (x + math.cos(a) * rad, y + math.sin(a) * rad * 0.60,
               z + h * 0.10 + rng.uniform(0.0, h * 0.10)),
              "stone_dark" if i % 3 else "stone",
              rot=(rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), rng.uniform(0.0, 3.0)))
    for i in range(max(2, n)):
        a = 2.0 * math.pi * i / max(2, n) + rng.uniform(-0.35, 0.35)
        rad = w * (0.06 if i == 0 else rng.uniform(0.14, 0.30))
        B.crystal_shard(b, x + math.cos(a) * rad, y + math.sin(a) * rad * 0.55,
                        z + h * 0.16, w * rng.uniform(0.07, 0.13),
                        h * (0.86 if i == 0 else rng.uniform(0.40, 0.76)),
                        mat="crystal", segments=6)


def cauldron(b, x=0.0, y=0.0, z=0.0, r=24.0, h=28.0, brew="glow_water", fire=True,
             ladle=True, seed=0):
    """炼金坩埚（铁三足 + 发光药液 + 灶膛余烬 + 长柄勺）：**口径 0.63 m**。

    敞口走 `_open_vat`（四壁 + 内腔暗面 + 液面），液面换 `glow_water` ——
    **锅里的读法就是"在冒光"**，用 `water` 会读成一口清水锅。锅体压深（iron）+
    三足 + 双耳 + 锅底柴堆（`fire`/`ember`）。
    """
    leg = h * 0.44
    _open_vat(b, x, y, z + leg, r, h, "iron", seg=16, t=r * 0.15, water=brew, band=0.52)
    for i in range(3):
        a = 2.0 * math.pi * i / 3.0 + math.pi / 6.0
        _strut(b, (x + math.cos(a) * r * 0.74, y + math.sin(a) * r * 0.74, z),
               (x + math.cos(a) * r * 0.60, y + math.sin(a) * r * 0.60, z + leg + h * 0.20),
               r * 0.16, "iron")
    for sx in (-1.0, 1.0):                                    # 双耳
        _ring(b, (x + sx * r * 1.02, y, z + leg + h * 0.84), r * 0.22, r * 0.10, "iron",
              10, "X")
    if fire:
        for i in range(5):
            a = 2.0 * math.pi * i / 5.0
            b.box((r * 0.72, r * 0.13, r * 0.13),
                  (x + math.cos(a) * r * 0.48, y + math.sin(a) * r * 0.48, z + h * 0.07),
                  "wood_dark", rot=(0.0, 0.0, a))
        b.box_bottom((r * 0.86, r * 0.86, h * 0.10), (x, y), z + leg * 0.20, "ember")
        b.box_bottom((r * 0.48, r * 0.48, h * 0.12), (x, y), z + leg * 0.26, "fire")
    if ladle:
        # 长柄勺**挂在锅沿上**（勺碗停在锅口，别沉在药液里 —— 沉进去在微俯视下
        # 会读成"锅里有个洞"）
        _strut(b, (x + r * 1.62, y - r * 0.55, z + leg * 0.60),
               (x + r * 0.86, y - r * 0.20, z + leg + h * 1.02), r * 0.10, "iron")
        b.cylinder((x + r * 0.78, y - r * 0.18, z + leg + h * 1.00), r * 0.28, r * 0.18,
                   "iron", 10)
        b.box((r * 0.62, r * 0.10, r * 0.10), (x + r * 1.04, y - r * 0.22,
                                               z + leg + h * 1.00), "iron",
              rot=(0.0, math.radians(20.0), 0.0))
    _ = seed


def book_stack(b, x=0.0, y=0.0, z=0.0, w=36.0, h=32.0, n=5, seed=0):
    """魔法书堆（3~5 本皮面书 + 铜扣 + 斜靠的一本）：**0.47 × 0.42 m**。

    一本书 = **深色皮面（比书页大一圈）+ 浅色书口（parchment）+ 铜扣 + 书脊箍**；
    逐本错位微转 + 一本斜靠，才不是"一叠砖"。书口那一条浅色是整堆书唯一的亮部，
    游戏尺寸下全靠它读"这是书"。
    """
    rng = random.Random(seed)
    bh = h * 0.135
    for i in range(max(1, n)):
        bw = w * rng.uniform(0.76, 1.0)
        bd = bw * rng.uniform(0.68, 0.84)
        lz = z + i * bh * 0.94
        rot = (0.0, 0.0, rng.uniform(-0.30, 0.30))
        cx = x + rng.uniform(-w * 0.07, w * 0.07)
        cy = y + rng.uniform(-w * 0.05, w * 0.05)
        b.box_bottom((bw, bd, bh * 0.72), (cx, cy), lz, "leather", rot=rot)
        # 书口要**厚且偏前**：一条浅色带是整堆书唯一的亮部，游戏尺寸下全靠它读"书"
        b.box_bottom((bw * 0.94, bd * 0.90, bh * 0.50), (cx, cy - bd * 0.09),
                     lz + bh * 0.11, "parchment", rot=rot)
        b.box((bw * 0.12, bd * 1.05, bh * 0.80), (cx - bw * 0.32, cy, lz + bh * 0.40),
              "bronze", rot=rot)
        b.box((bw * 0.16, bd * 0.20, bh * 0.16), (cx + bw * 0.28, cy, lz + bh * 0.60),
              "bronze", rot=rot)
        if i % 2 == 0:                                        # 露出的书签带
            b.box((bw * 0.08, bd * 0.06, bh * 0.9), (cx + bw * 0.10, cy - bd * 0.62,
                                                     lz + bh * 0.2), "cloth_red", rot=rot)
    b.box((w * 0.84, h * 0.05, h * 0.84), (x - w * 0.66, y, z + h * 0.42), "leather",
          rot=(0.0, math.radians(16.0), 0.0))                 # 斜靠的一本
    b.box((w * 0.08, h * 0.02, h * 0.34), (x + w * 0.12, y - h * 0.08, z + h * 0.82),
          "cloth_red")                                        # 书签带


def scroll_rack(b, x=0.0, y=0.0, z=0.0, w=72.0, h=94.0, d=None, seed=0):
    """卷轴架（木格架 + 竖插 / 横搁卷轴 + 封蜡）：**0.94 × 1.23 m**。

    卷轴 = **纸卷（parchment）+ 两端轴头（leather）+ 蜡封（cloth_red）**。
    上格竖插一排（只露上端与蜡封）、中格横搁一层、侧边斜靠一卷摊开一半的地图 ——
    三种朝向交错，才读得出"档案架"而不是"一堆棍子"。
    """
    rng = random.Random(seed)
    d = d if d else w * 0.34
    t = w * 0.09
    for sx in (-1.0, 1.0):
        b.box_bottom((t, d, h), (x + sx * (w / 2.0 - t / 2.0), y), z, "timber")
    b.box_bottom((w, t * 0.7, h), (x, y + d / 2.0 - t * 0.35), z, "wood_light")   # 背板
    for kz in (0.04, 0.40, 0.70, 0.95):                      # 三层板 + 顶板
        b.box_bottom((w, d, t * 0.6), (x, y), z + h * kz, "wood")
    px = x - w * 0.30                                       # 竖插的卷轴（上格）
    for i in range(5):
        cz = z + h * 0.40 + t * 0.6
        ox = x - w * 0.36 + i * (w * 0.18)
        sr = w * rng.uniform(0.045, 0.065)
        sh = h * rng.uniform(0.30, 0.48)
        b.cylinder((ox, y, cz + sh * 0.5), sr, sh, "parchment", 10, "Z")
        _ring(b, (ox, y, cz + sh), sr * 1.12, sr * 0.35, "leather", 10)
        b.box((sr * 0.6, sr * 0.5, sr * 0.7), (ox, y - sr * 0.9, cz + sh * 0.86),
              "cloth_red")
    for i in range(4):                                      # 横搁的卷轴（中格）
        cy = y - d * 0.10 + i * (d * 0.14)
        cz = z + h * 0.70 + t * 0.6
        sr = w * rng.uniform(0.045, 0.06)
        b.cylinder((x + w * 0.06, cy, cz + sr), sr, w * 0.72, "parchment", 10, "X")
        for sx in (-1.0, 1.0):
            _ring(b, (x + w * 0.06 + sx * w * 0.36, cy, cz + sr), sr * 1.15, sr * 0.5,
                  "leather", 10, "X")
    b.box((w * 0.30, d * 0.06, h * 0.46), (x - w * 0.66, y - d * 0.30, z + h * 0.24),
          "parchment", rot=(0.0, math.radians(-12.0), 0.0))  # 斜靠的地图
    b.box((w * 0.30, d * 0.06, h * 0.10), (x - w * 0.66, y - d * 0.42, z + h * 0.05),
          "parchment", rot=(0.0, math.radians(-4.0), 0.0))
    _ = px


def censer(b, x=0.0, y=0.0, z=0.0, h=36.0, r=None, smoke=True, lit=True, seed=0):
    """香炉（青铜三足炉 + 镂空盖 + 香烟）：**全高 0.47 m**。

    盖顶做**镂空排气**（一圈小方孔 + 顶钮），炉膛余烬从缝里透光；烟用两段细锥
    （`canvas`，浅灰）向上收 —— 游戏尺寸下"有烟"比"盖上有孔"容易读出来。
    """
    r = r if r else h * 0.30
    leg = h * 0.30
    bowl = h * 0.44
    _open_vat(b, x, y, z + leg, r, bowl, "bronze", seg=14, t=r * 0.14, water=None)
    for i in range(3):
        a = 2.0 * math.pi * i / 3.0 + math.pi / 6.0
        _strut(b, (x + math.cos(a) * r * 0.86, y + math.sin(a) * r * 0.86, z),
               (x + math.cos(a) * r * 0.52, y + math.sin(a) * r * 0.52, z + leg + bowl * 0.7),
               r * 0.15, "bronze")
    for sx in (-1.0, 1.0):                                   # 双耳
        _ring(b, (x + sx * r * 1.00, y, z + leg + bowl * 0.66), r * 0.20, r * 0.09,
              "bronze", 10, "X")
    lz = z + leg + bowl
    if lit:
        b.cylinder((x, y, lz + h * 0.02), r * 0.72, h * 0.05, "ember", 12)
    lid = h * 0.34
    _ring(b, (x, y, lz + lid * 0.5), r * 0.94, lid, "bronze", 14, "Z", taper=0.34)
    for i in range(6):                                       # 镂空排气孔
        a = 2.0 * math.pi * i / 6.0
        b.box((r * 0.20, r * 0.20, lid * 0.30),
              (x + math.cos(a) * r * 0.50, y + math.sin(a) * r * 0.50, lz + lid * 0.28),
              "cavity", rot=(0.0, 0.0, a))
    b.box_bottom((r * 0.26, r * 0.26, lid * 0.30), (x, y), lz + lid * 0.92, "bronze")
    _ring(b, (x, y, lz + lid * 1.30), r * 0.14, r * 0.07, "bronze", 10, "Y")
    if smoke:
        for (dx, dz, ln, rr) in ((r * 0.10, lid * 0.95, h * 0.70, r * 0.26),
                                 (-r * 0.20, lid * 0.90, h * 1.00, r * 0.20)):
            b.cylinder((x + dx, y + r * 0.06, lz + dz + ln * 0.5), rr, ln, "canvas", 8,
                       "Z", taper=0.30)
    _ = seed


def summon_circle(b, x=0.0, y=0.0, z=0.0, r=60.0, lit=True, shards=4, seed=0):
    """召唤阵石盘（**地面贴片件**）：直径 1.57 m 的凹刻法阵。

    三层全在**水平面**上（否则 20° 俯角下会被压成一条线）：
      ① 外圈石环（`stone`）与底面石板；
      ② 环内**符文圈 + 内核圈 + 6 条放射符线**（`rune_glow`，走 `_ring_band` 与薄盒）；
      ③ 阵心**辉光池**（`glow_water`）+ 四角晶柱（`crystal_shard`）。
    放射线必须用薄盒子拼：Builder 没有"平面圆弧"图元。
    """
    _ring(b, (x, y, z + 1.2), r, 2.4, "stone", 24)                    # 底面石板
    _ring_band(b, x, y, z + 2.4, r * 0.99, r * 0.13, 2.6, "stone_dark", seg=24)
    _ring_band(b, x, y, z + 3.4, r * 0.80, r * 0.11, 2.2, "rune_glow", seg=24)
    _ring_band(b, x, y, z + 3.4, r * 0.42, r * 0.09, 2.2, "rune_glow", seg=16)
    for k in range(6):
        a = 2.0 * math.pi * k / 6.0
        b.box((r * 0.74, r * 0.055, 1.6),
              (x + math.cos(a) * r * 0.61, y + math.sin(a) * r * 0.61, z + 3.9),
              "rune_glow", rot=(0.0, 0.0, a))
    if lit:
        b.cylinder((x, y, z + 3.2), r * 0.34, 1.4, "glow_water", 20)
    for k in range(max(0, shards)):
        a = 2.0 * math.pi * k / max(1, shards) + math.pi / 4.0
        B.crystal_shard(b, x + math.cos(a) * r * 1.02, y + math.sin(a) * r * 1.02, z,
                        r * 0.07, r * 0.24, mat="crystal", segments=6)
    _ = seed


def magic_spring(b, x=0.0, y=0.0, z=0.0, r=36.0, h=56.0, seed=0):
    """魔力泉石盆（八角盆 + 发光泉水 + 环生晶簇）：**盆径 0.94 m / 全高 0.74 m**。

    八角盆走 `_open_vat(seg=8)`；水面 `glow_water` **比盆沿低 6 单位**（看得见"水在
    盆里"而不是一块发光盖板）；盆沿一圈白石唇 + 外围 5 根晶柱 ——"魔力"的载体是
    那些晶柱，光靠发光水面会读成"一口装了荧光液的缸"。
    """
    rng = random.Random(seed)
    plinth = h * 0.24
    bw = h * 0.60
    b.box_bottom((r * 1.34, r * 1.34, plinth), (x, y), z, "stone_dark")
    _open_vat(b, x, y, z + plinth, r, bw, "stone", seg=8, t=r * 0.17, water="glow_water")
    _ring_band(b, x, y, z + plinth + bw, r, r * 0.24, h * 0.035, "white_stone", seg=12)
    for i in range(5):
        a = 2.0 * math.pi * i / 5.0 + 0.5
        B.crystal_shard(b, x + math.cos(a) * r * 1.06, y + math.sin(a) * r * 1.06, z,
                        r * rng.uniform(0.09, 0.14), h * rng.uniform(0.20, 0.44),
                        mat="crystal", segments=6)
    for i in range(3):                                        # 盆底散落的晶粒
        a = rng.uniform(0.0, 2.0 * math.pi)
        rad = rng.uniform(r * 1.15, r * 1.50)
        s = r * 0.12
        b.box((s, s * 0.8, s * 1.4), (x + math.cos(a) * rad, y + math.sin(a) * rad, z),
              "crystal", rot=(rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3),
                              rng.uniform(0.0, 3.0)))


def staff_rack(b, x=0.0, y=0.0, z=0.0, w=58.0, h=88.0, d=None, n=3, seed=0):
    """法杖架（木框 + 斜靠法杖）：**0.76 × 1.16 m**。

    法杖 = 长木杆 + 顶端饰。**顶饰必须各不相同**（一杆晶体 / 一杆铜环 / 一杆缠布），
    否则读成"一捆晾衣杆"；三杆斜角也各不同，才像随手靠上去的。
    """
    rng = random.Random(seed)
    d = d if d else w * 0.44
    t = w * 0.085
    for sx in (-1.0, 1.0):
        b.box_bottom((t, d * 0.80, h), (x + sx * (w / 2.0 - t / 2.0), y + d * 0.10), z,
                     "timber")
        b.box_bottom((t * 2.0, d * 1.30, h * 0.055),
                     (x + sx * (w / 2.0 - t / 2.0), y + d * 0.10), z, "timber")
    for kz in (0.40, 0.92):
        b.box((w, d * 0.40, t * 0.7), (x, y + d * 0.10, z + h * kz), "wood_light")
    b.box_bottom((w, d * 0.70, t * 0.5), (x, y + d * 0.10), z + h * 0.40, "wood_dark")
    # 法杖一律**立在架子前方**（y - d*0.30）：塞在框内会与立柱、横档糊成一片
    for i in range(max(1, n)):
        a = (-0.30 + (0.60 / max(1, n - 1)) * i) if n > 1 else 0.0
        ln = h * rng.uniform(0.92, 1.12)
        bx, by = x + math.sin(a) * h * 0.24, y - d * 0.30
        _strut(b, (bx - math.sin(a) * ln * 0.5, by, z),
               (bx + math.sin(a) * ln * 0.5, by, z + ln), w * 0.055, "wood")
        tx = bx + math.sin(a) * ln * 0.5
        ty = by
        if i == 0:
            B.crystal_shard(b, tx, ty, z + ln - w * 0.04, w * 0.080, w * 0.32,
                            mat="crystal", segments=6)
        elif i == 1:
            _ring(b, (tx, ty, z + ln + w * 0.04), w * 0.120, w * 0.030, "bronze", 12, "Y")
            _ring(b, (tx, ty - w * 0.02, z + ln + w * 0.04), w * 0.072, w * 0.034, "patina",
                  12, "Y")
        elif i == 2:
            b.box((w * 0.12, w * 0.12, w * 0.28), (tx, ty, z + ln - w * 0.24), "cloth_red")
    _ = rng


def astrolabe(b, x=0.0, y=0.0, z=0.0, r=19.0, stand=True, h=None, seed=0):
    """星盘（铜盘 + 内环 + 窥衡 + Y 形支架）：**盘径 0.25 m / 全高 0.39 m**。

    盘面是**双层铜环**（外环亮、内环走 `patina` 旧铜）+ 一圈刻度齿 + 一条可转窥衡；
    立在 Y 形三足架上比挂墙好读（盘面朝观察者 -Y）。
    """
    sh = h if h else r * 2.1
    if stand:
        for i in range(3):
            a = 2.0 * math.pi * i / 3.0 + math.pi / 2.0
            _strut(b, (x + math.cos(a) * r * 0.72, y + math.sin(a) * r * 0.40, z),
                   (x + math.cos(a) * r * 0.16, y + math.sin(a) * r * 0.08, z + sh * 0.86),
                   r * 0.11, "bronze")
        _ring(b, (x, y, z + sh * 0.88), r * 0.30, r * 0.10, "bronze", 12)
        cz = z + sh * 1.0
    else:
        cz = z + r * 1.1
    b.cylinder((x, y, cz), r, r * 0.09, "bronze", 18, "Y")
    b.cylinder((x, y - r * 0.06, cz), r * 0.74, r * 0.07, "patina", 18, "Y")
    b.cylinder((x, y - r * 0.10, cz), r * 0.30, r * 0.06, "bronze", 12, "Y")
    for i in range(12):
        a = 2.0 * math.pi * i / 12.0
        b.box((r * 0.16, r * 0.05, r * 0.05),
              (x + math.cos(a) * r * 0.88, y - r * 0.07, cz + math.sin(a) * r * 0.88),
              "patina", rot=(0.0, -a, 0.0))
    b.box((r * 2.25, r * 0.05, r * 0.07), (x, y - r * 0.15, cz), "patina",
          rot=(0.0, 0.0, math.radians(28.0)))
    _ring(b, (x, y - r * 0.02, cz + r * 1.08), r * 0.15, r * 0.05, "bronze", 12, "Y")
    _ = seed


# ---------------------------------------------------------------- 宗教系

def altar(b, x=0.0, y=0.0, z=0.0, w=88.0, h=72.0, d=None, cloth="cloth_red",
          candles=4, book=True, seed=0):
    """小祭坛（石台 + 白石十字浮雕 + 祭布 + 四角烛）：**1.36 × 1.05 m**。

    石台三段（底座 / 束腰墩 / 外挑台面）；正面浮雕是**白石十字**（竖板 + 横板两片）；
    台面垂一块祭布（垂到台面下 40%）+ 台面正中一本经书（`leather` 书壳 + `parchment`
    书口）；四角铜烛台。**祭布与烛台**是"这是祭坛而不是普通石桌"的两个信号，缺一就塌。
    """
    rng = random.Random(seed)
    d = d if d else w * 0.52
    b.box_bottom((w * 1.06, d * 1.06, h * 0.11), (x, y), z, "stone_dark")
    b.box_bottom((w * 0.80, d * 0.84, h * 0.50), (x, y), z + h * 0.11, "stone")
    b.box_bottom((w * 1.14, d * 1.12, h * 0.10), (x, y), z + h * 0.62, "white_stone")
    top = z + h * 0.72
    fy = y - d * 0.45
    b.box((w * 0.13, d * 0.14, h * 0.30), (x, fy, z + h * 0.34), "white_stone")
    b.box((w * 0.42, d * 0.14, h * 0.09), (x, fy, z + h * 0.40), "white_stone")
    for sx in (-1.0, 1.0):
        b.box_bottom((w * 0.10, d * 0.26, h * 0.52), (x + sx * w * 0.34, y - d * 0.26),
                     z + h * 0.10, "stone_dark")
    b.box((w * 1.02, d * 0.05, h * 0.32), (x, y - d * 0.56, z + h * 0.56), cloth)
    b.box((w * 0.44, d * 1.10, h * 0.025), (x, y, top + h * 0.012), cloth)
    for i in range(max(0, candles)):
        sx = -1.0 if i % 2 == 0 else 1.0
        sy = -1.0 if i < 2 else 1.0
        _candle(b, x + sx * w * 0.42, y + sy * d * 0.36, top, h * 0.15, lit=True)
    if book:
        b.box_bottom((w * 0.25, d * 0.25, h * 0.05), (x, y + d * 0.02), top, "leather")
        b.box_bottom((w * 0.23, d * 0.23, h * 0.03), (x, y + d * 0.02), top + h * 0.05,
                     "parchment")
    _ = rng


def font(b, x=0.0, y=0.0, z=0.0, r=18.0, h=58.0, seed=0):
    """圣水盆（八角束腰石盆 + 水面）：**盆径 0.58 m / 全高 0.87 m**。

    八角盆走 `_open_vat(seg=8)`；束腰墩是上下两个反向的八角锥台（**细腰**才有"盆"
    的读法，直筒会读成石墩）；盆里的水用 `water`（**不发光**：圣水盆是清水，
    发光是魔力泉的事），靠内腔暗面把液面高光衬出来。
    """
    b.box_bottom((r * 2.15, r * 2.15, h * 0.08), (x, y), z, "stone_dark")
    _ring(b, (x, y, z + h * 0.285), r * 0.88, h * 0.25, "white_stone", 8, "Z", taper=0.58)
    _ring(b, (x, y, z + h * 0.51), r * 0.51, h * 0.22, "white_stone", 8, "Z", taper=2.05)
    _open_vat(b, x, y, z + h * 0.62, r, h * 0.34, "white_stone", seg=8, t=r * 0.19,
              water="water")
    _ring_band(b, x, y, z + h * 0.96, r, r * 0.22, h * 0.035, "stone_dark", seg=12)
    _ = seed


def pew(b, x=0.0, y=0.0, z=0.0, w=112.0, h=56.0, d=None, back=True, shelf=True,
        kneeler=True, seed=0):
    """教堂长椅（实心端板 + 高靠背 + 书槽 + 跪凳）：**1.83 × 0.79 m**。

    与 `bench` 的分工：`bench` 是四腿 / 两腿的通用长凳；pew 是**两块实心端板**
    （教会家具的标志）+ 后倾靠背板 + 背后书槽 + 底下的跪凳。端板顶部收窄成"扶手"
    —— 这一刀是"长凳"变"教堂椅"的关键。
    """
    d = d if d else w * 0.40
    t = w * 0.055
    seat_h = h * 0.46
    for sx in (-1.0, 1.0):
        px = x + sx * (w / 2.0 - t / 2.0)
        b.box_bottom((t, d, seat_h), (px, y + d * 0.08), z, "timber")
        b.box_bottom((t, d * 0.62, h * 0.34), (px, y + d * 0.20), z + seat_h, "timber")
        b.box_bottom((t * 1.25, d * 0.88, h * 0.055), (px, y + d * 0.12), z + h * 0.90,
                     "timber")
    b.box_bottom((w - 2.0 * t, d * 0.66, t * 0.30), (x, y - d * 0.02), z + seat_h - t * 0.30,
                 "wood")
    b.box_bottom((w - 2.0 * t, d * 0.20, t * 0.26), (x, y - d * 0.30), z + seat_h - t * 0.30,
                 "wood_light")
    if back:
        b.box((w, t * 0.45, h * 0.52), (x, y + d * 0.30, z + h * 0.66), "wood",
              rot=(math.radians(-7.0), 0.0, 0.0))
        b.box((w, t * 0.45, t * 0.30), (x, y + d * 0.26, z + h * 0.92), "timber")
    if shelf:
        b.box((w - 2.0 * t, d * 0.20, t * 0.24), (x, y + d * 0.34, z + h * 0.70), "wood_light")
    if kneeler:
        b.box_bottom((w - 2.0 * t, d * 0.18, t * 0.26), (x, y - d * 0.40), z + h * 0.09,
                     "wood")
        for sx in (-1.0, 1.0):
            b.box_bottom((t * 0.7, d * 0.18, h * 0.09),
                         (x + sx * (w / 2.0 - t * 1.2), y - d * 0.40), z, "timber")
    _ = seed


def candle_rack(b, x=0.0, y=0.0, z=0.0, w=56.0, h=76.0, tiers=3, seed=0):
    """供烛架（三层铁架 + 排烛 + 蜡泪）：**0.87 × 1.10 m**。

    三层做成**后高前低的阶梯**（每层比下层靠后 11% 进深、高 29% 架高）：微俯视下
    后排烛才不会被前排整排挡死（"三层"得看得见三层）。板沿垂一排**蜡泪** ——
    没有蜡泪的供烛架读作"铁架子"。
    """
    rng = random.Random(seed)
    t = w * 0.09
    for sx in (-1.0, 1.0):
        px = x + sx * (w / 2.0 - t / 2.0)
        b.box_bottom((t, w * 0.34, h), (px, y - w * 0.05), z, "iron")
        for sy in (-1.0, 1.0):
            _strut(b, (px, y - w * 0.05 + sy * w * 0.15, z),
                   (px, y - w * 0.05, z + h * 0.18), t * 0.45, "iron")
    b.box_bottom((w * 1.02, w * 0.40, t * 0.45), (x, y - w * 0.05), z, "iron")
    for k in range(max(1, tiers)):
        tz = z + h * (0.24 + 0.29 * k)
        ty = y - w * 0.11 + w * 0.11 * k
        b.box_bottom((w * 0.92, w * 0.24, t * 0.45), (x, ty), tz, "iron")
        b.box_bottom((w * 0.96, w * 0.27, t * 0.20), (x, ty), tz - t * 0.32, "iron")
        for i in range(5):
            px = x - w * 0.34 + i * (w * 0.17)
            ch = h * rng.uniform(0.09, 0.15)
            _candle(b, px, ty, tz + t * 0.30, ch, lit=(rng.random() < 0.72), holder=None)
        for i in range(4):
            px = x - w * 0.27 + i * (w * 0.18)
            dl = rng.uniform(0.03, 0.075) * h
            b.box((w * 0.022, w * 0.022, dl),
                  (px, ty - w * 0.12, tz - t * 0.32 - dl * 0.5), "canvas")


# ---------------------------------------------------------------- 军事 / 农事

def weapon_rack(b, x=0.0, y=0.0, z=0.0, w=80.0, h=106.0, d=None, seed=0):
    """兵器架（A 字木架 + 长矛 / 剑 / 盾）：**1.05 × 1.39 m**。

    A 字架 = 两对交叉斜腿 + 两道横杆；横杆上挂**两支长矛**（矛头朝上）、斜挂**一把剑**；
    架脚靠**圆盾 + 鸢盾**两面 —— 三件同框才读作"兵器架"，只有矛会读成"晾衣杆"。
    """
    rng = random.Random(seed)
    d = d if d else w * 0.34
    t = w * 0.075
    for sx in (-1.0, 1.0):
        px = x + sx * (w / 2.0 - t)
        for sy in (-1.0, 1.0):
            _strut(b, (px - sy * d * 0.34, y + sy * d * 0.5, z),
                   (px + sy * d * 0.10, y, z + h * 0.86), t, "timber", thick=t)
    for kz in (0.50, 0.88):
        b.box((w, t * 0.8, t * 0.8), (x, y, z + h * kz), "wood_light")
    for i, sx in enumerate((-0.55, -0.15)):                   # 两支长矛（头朝上）
        px = x + sx * w
        _strut(b, (px, y - d * 0.10, z + h * 0.06), (px, y - d * 0.02, z + h * 1.08),
               t * 0.42, "wood_light")
        b.cylinder((px, y - d * 0.02, z + h * 1.14), t * 0.52, h * 0.13, "iron", 8, "Z",
                   taper=0.10)
        b.box((t * 0.9, t * 0.5, t * 0.6), (px, y - d * 0.02, z + h * 1.04), "iron")
    sx0 = x + w * 0.22                                        # 斜挂的剑
    _strut(b, (sx0 - w * 0.16, y - d * 0.10, z + h * 0.26),
           (sx0 + w * 0.16, y - d * 0.10, z + h * 0.94), t * 0.45, "iron")
    b.box((t * 2.6, t * 0.8, t * 0.8), (sx0 - w * 0.155, y - d * 0.10, z + h * 0.28),
          "bronze")
    b.box((t * 0.7, t * 0.7, t * 1.5), (sx0 - w * 0.19, y - d * 0.10, z + h * 0.18),
          "leather")
    # 架脚两面盾：**抬到与架腿相靠的高度**并加大（贴地的圆盘会被读成"地上的木片"）
    _ring(b, (x - w * 0.40, y - d * 0.62, z + h * 0.34), w * 0.21, w * 0.06, "wood_light",
          16, "Y")
    _ring(b, (x - w * 0.40, y - d * 0.66, z + h * 0.34), w * 0.215, w * 0.022, "iron",
          16, "Y")
    _ring(b, (x - w * 0.40, y - d * 0.70, z + h * 0.34), w * 0.07, w * 0.05, "iron", 10,
          "Y")
    b.box((w * 0.34, w * 0.06, h * 0.42), (x + w * 0.42, y - d * 0.60, z + h * 0.34),
          "wood_light")
    b.box((w * 0.22, w * 0.07, h * 0.16), (x + w * 0.42, y - d * 0.62, z + h * 0.12),
          "wood_light")
    b.box((w * 0.08, w * 0.08, h * 0.10), (x + w * 0.42, y - d * 0.64, z + h * 0.40),
          "iron")
    _ = rng


def training_dummy(b, x=0.0, y=0.0, z=0.0, h=142.0, w=None, shield=True, seed=0):
    """训练木桩（十字架 + 草裹躯干 + 铁盔 + 盾）：**全高 1.86 m**。

    十字架（立杆 + 横臂）+ **草裹躯干**（`thatch` 的鼓形筒 + 两道绳箍）+ 麻布头 +
    扣着的铁桶盔 + 挂在横臂上的盾 + 脚边草堆。躯干必须**比人粗**（草裹身直径 ≈0.45 m），
    细了读作"一根棍子"；盔和盾负责一眼读出"这是个假人"。
    """
    w = w if w else h * 0.30
    pw = w * 0.16
    torso_h = h * 0.34
    tz = z + h * 0.30
    b.box_bottom((pw, pw, h * 0.92), (x, y), z, "wood")
    b.box((w, pw * 0.9, pw * 0.9), (x, y, z + h * 0.72), "wood_light")
    _ring(b, (x, y, tz + torso_h * 0.48), w * 0.62, torso_h, "thatch", 14, "Z", taper=1.10)
    _ring(b, (x, y, tz + torso_h * 0.98), w * 0.62, torso_h * 0.24, "thatch", 14, "Z",
          taper=0.55)
    for kz in (0.30, 0.66):
        _ring(b, (x, y, tz + torso_h * kz), w * 0.65, w * 0.07, "rope", 14)
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0
        b.box((w * 0.16, w * 0.10, w * 0.20),
              (x + math.cos(a) * w * 0.56, y + math.sin(a) * w * 0.40,
               tz + torso_h * (0.15 + 0.60 * ((i % 3) / 3.0))), "straw",
              rot=(0.0, 0.0, a))
    b.box_bottom((w * 0.34, w * 0.30, w * 0.30), (x, y), tz + torso_h * 1.06, "canvas")
    _ring(b, (x, y, tz + torso_h * 1.30), w * 0.20, w * 0.17, "iron", 12, "Z", taper=0.80)
    _ring(b, (x, y, tz + torso_h * 1.19), w * 0.24, w * 0.045, "iron", 12)
    if shield:
        _ring(b, (x - w * 0.42, y - w * 0.26, z + h * 0.60), w * 0.34, w * 0.06,
              "wood_light", 14, "Y")
        _ring(b, (x - w * 0.42, y - w * 0.30, z + h * 0.60), w * 0.35, w * 0.022, "iron",
              14, "Y")
        _ring(b, (x - w * 0.42, y - w * 0.34, z + h * 0.60), w * 0.10, w * 0.055, "iron",
              10, "Y")
        b.box((w * 0.56, w * 0.05, w * 0.14), (x - w * 0.42, y - w * 0.33,
                                              z + h * 0.60), "cloth_red")
    for i in range(5):
        a = math.pi * i / 5.0
        b.box((w * 0.30, w * 0.22, w * 0.14),
              (x + math.cos(a) * w * 0.42, y + math.sin(a) * w * 0.42, z + w * 0.07),
              "straw", rot=(0.0, 0.0, a))


def archery_target(b, x=0.0, y=0.0, z=0.0, h=106.0, w=None, arrows=3, seed=0):
    """箭靶（三脚架 + 草靶 + 插箭）：**全高 1.39 m / 靶径 0.62 m**。

    靶面 = 稻草圆盘（`thatch`）朝 -Y + 两圈布环（外圈 `cloth_red`、靶心 `canvas`）
    + 铁箍 + 三脚架；靶上斜插 3 支箭 —— **箭羽**是识别特征，没有羽的箭只是三根棍。
    """
    rng = random.Random(seed)
    w = w if w else h * 0.58
    tr = w * 0.52
    cz = z + h * 0.62
    for i in range(3):
        a = 2.0 * math.pi * i / 3.0 + math.pi / 6.0
        _strut(b, (x + math.cos(a) * w * 0.46, y + w * 0.30 + math.sin(a) * w * 0.20, z),
               (x, y + w * 0.10, cz - tr * 0.25), w * 0.075, "timber")
    _ring(b, (x, y, cz), tr, w * 0.16, "thatch", 18, "Y")
    _ring(b, (x, y - w * 0.09, cz), tr * 0.66, w * 0.03, "cloth_red", 18, "Y")
    _ring(b, (x, y - w * 0.11, cz), tr * 0.30, w * 0.03, "canvas", 14, "Y")
    _ring(b, (x, y - w * 0.02, cz), tr * 1.05, w * 0.05, "iron", 18, "Y")
    for i in range(max(0, arrows)):
        a = -0.9 + 1.8 * (float(i) / max(1, arrows - 1)) if arrows > 1 else 0.0
        px = x + math.sin(a) * tr * 0.62
        pz = cz + math.cos(a) * tr * 0.62
        ln = w * 0.62
        _strut(b, (px, y - w * 0.30, pz + ln * 0.14), (px, y + w * 0.16, pz - ln * 0.10),
               w * 0.028, "wood_light")
        b.box((w * 0.05, w * 0.14, w * 0.05), (px + w * 0.03, y - w * 0.24, pz + ln * 0.08),
              "cloth_red", rot=(0.0, math.radians(20.0), 0.0))
    _ = rng


def beehive(b, x=0.0, y=0.0, z=0.0, w=46.0, h=64.0, boxes=3, bees=4, seed=0):
    """蜂箱（分层木箱 + 入口缝 + 立架 + 蜜蜂）：**0.60 × 0.84 m**。

    立架（四腿 + 台板）→ 2~4 层木箱（逐层微错位）→ 略大的箱盖压石头；最下层前方
    一道**深色入口缝 + 起落板**，缝口附近几只蜜蜂（微小深色块）——"蜂箱"与
    "一摞箱子"的区别全在入口与那几只蜂。
    """
    rng = random.Random(seed)
    t = w * 0.08
    leg = h * 0.16
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((t, t, leg), (x + sx * (w / 2.0 - t / 2.0),
                                       y + sy * (w * 0.36 - t / 2.0)), z, "timber")
    b.box_bottom((w, w * 0.76, t * 0.8), (x, y), z + leg, "wood_light")
    bz = z + leg + t * 0.8
    nb = max(1, boxes)
    bh = (h - leg - t) / nb * 0.90
    for i in range(nb):
        ox = rng.uniform(-w * 0.03, w * 0.03)
        rot = (0.0, 0.0, rng.uniform(-0.05, 0.05))
        b.box_bottom((w, w * 0.72, bh), (x + ox, y), bz + i * bh,
                     "wood" if i % 2 == 0 else "wood_light", rot=rot)
        b.box((w * 1.04, w * 0.75, t * 0.22), (x + ox, y, bz + (i + 1) * bh), "wood_dark",
              rot=rot)
    b.box((w * 0.34, w * 0.10, bh * 0.16), (x, y - w * 0.37, bz + bh * 0.22), "cavity")
    b.box((w * 0.60, w * 0.14, t * 0.25), (x, y - w * 0.42, bz - t * 0.20), "wood_light")
    b.box_bottom((w * 1.10, w * 0.82, t * 0.45), (x, y), bz + nb * bh, "wood_dark")
    b.box_bottom((w * 0.34, w * 0.28, t * 0.9), (x + w * 0.24, y), bz + nb * bh + t * 0.45,
                 "stone_dark")
    for i in range(max(0, bees)):
        a = rng.uniform(0.0, math.pi)
        rad = rng.uniform(w * 0.34, w * 0.70)
        bs = w * 0.045
        b.box((bs, bs, bs * 0.8),
              (x + math.cos(a) * rad, y - math.sin(a) * rad * 0.5,
               bz + bh * rng.uniform(0.2, 1.0)), "iron",
              rot=(rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), rng.uniform(0.0, 3.0)))


def saddle_rack(b, x=0.0, y=0.0, z=0.0, w=82.0, h=104.0, d=None, boots=True, seed=0):
    """马鞍架（交叉木架 + 鞍 + 马镫 + 辔头 + 马靴）：**1.08 × 1.36 m**。

    架 = 两副 X 形交叉腿 + 顶梁；鞍 = 座垫（两片微翘）+ 前后鞍桥（前高后矮）+ 两侧
    鞍翼（`leather` 垂片）+ 马镫（皮带 + 铁环）；侧梁挂辔头（皮带 + 铁衔 + 缰绳）、
    另一侧挂一双马靴。鞍与镫是"马的装备"的唯一读法，缺了就只是一张板凳。
    """
    rng = random.Random(seed)
    d = d if d else w * 0.34
    t = w * 0.075
    top = z + h * 0.86
    for sx in (-1.0, 1.0):
        px = x + sx * (w / 2.0 - t * 1.2)
        for sy in (-1.0, 1.0):
            _strut(b, (px - sy * d * 0.42, y + sy * d * 0.5, z),
                   (px + sy * d * 0.12, y, top), t, "wood_light", thick=t)
    b.box((w, d * 0.42, t * 0.6), (x, y, top), "wood_light")
    b.box((w * 0.30, w * 0.22, h * 0.05), (x, y, z + h * 0.12), "timber")
    # 鞍下垫一块**染色鞍毯**（`leather` 与木架同为褐色，中间必须有一层亮色分开，
    # 否则整个架子在游戏尺寸下糊成一坨棕色）
    b.box((w * 0.60, d * 0.70, h * 0.035), (x - w * 0.02, y, top + h * 0.025),
          "cloth_red")
    b.box((w * 0.52, d * 0.62, h * 0.055), (x - w * 0.02, y, top + h * 0.075), "leather",
          rot=(0.0, math.radians(-6.0), 0.0))
    b.box((w * 0.34, d * 0.56, h * 0.05), (x - w * 0.16, y, top + h * 0.12), "leather",
          rot=(0.0, math.radians(9.0), 0.0))
    b.box((w * 0.10, d * 0.34, h * 0.15), (x + w * 0.22, y, top + h * 0.14), "leather")
    b.box((w * 0.12, d * 0.34, h * 0.08), (x - w * 0.24, y, top + h * 0.11), "leather")
    for sy in (-1.0, 1.0):                                    # 鞍翼 + 马镫
        b.box((w * 0.42, t * 0.5, h * 0.16), (x - w * 0.02, y + sy * d * 0.44,
                                              top - h * 0.03), "leather")
        _strut(b, (x - w * 0.02, y + sy * d * 0.44, top - h * 0.06),
               (x - w * 0.02, y + sy * d * 0.52, top - h * 0.30), t * 0.35, "leather")
        _ring(b, (x - w * 0.02, y + sy * d * 0.54, top - h * 0.34), w * 0.055, t * 0.4,
              "iron", 10, "X")
    _strut(b, (x - w * 0.46, y, top), (x - w * 0.46, y - d * 0.20, top - h * 0.30),
           t * 0.45, "leather")                               # 辔头垂带
    for sz in (1.0, -1.0):
        _strut(b, (x - w * 0.46, y - d * 0.20, top - h * 0.22),
               (x - w * 0.46 + sz * w * 0.10, y - d * 0.24, top - h * 0.34), t * 0.35,
               "leather")
    b.cylinder((x - w * 0.46, y - d * 0.24, top - h * 0.42), t * 0.30, w * 0.16, "iron",
               8, "X")
    if boots:
        for sy in (-1.0, 1.0):
            b.box((w * 0.11, d * 0.30, h * 0.22), (x + w * 0.42, y + sy * d * 0.30,
                                                   top - h * 0.10), "leather")
            b.box((w * 0.11, d * 0.44, h * 0.10), (x + w * 0.42, y + sy * d * 0.34,
                                                   top - h * 0.21), "leather")
    _ = rng


def fork_stand(b, x=0.0, y=0.0, z=0.0, w=52.0, h=98.0, n=3, seed=0):
    """干草叉架（底座 + 2~3 把立着的干草叉 / 木耙）：**0.68 × 1.28 m**。

    底座 = 厚板 + 两块夹木（把柄夹住）；叉**直立、齿朝斜前上方** —— 齿朝下会被读成
    扫帚，齿朝上才读得出"干草叉"。最后一把是木耙（一根横木 + 5 个木齿），与前两把的
    读法拉开，免得整排"一个模子"。
    """
    rng = random.Random(seed)
    d = w * 0.42
    b.box_bottom((w, d, h * 0.055), (x, y), z, "timber")
    for sx in (-1.0, 1.0):
        b.box_bottom((w * 0.16, d * 0.9, h * 0.10), (x + sx * w * 0.24, y), z + h * 0.055,
                     "wood_dark")
    for i in range(max(1, n)):
        a = (-0.22 + (0.44 / max(1, n - 1)) * i) if n > 1 else 0.0
        ln = h * rng.uniform(0.86, 1.0)
        bx = x - w * 0.26 + i * (w * 0.26)
        p0 = (bx, y, z + h * 0.10)
        p1 = (bx + math.sin(a) * ln * 0.16, y - math.sin(a) * ln * 0.10,
              z + h * 0.10 + ln)
        _strut(b, p0, p1, w * 0.035, "wood_light")
        if i == max(1, n) - 1:                                # 木耙
            b.box((w * 0.34, w * 0.05, w * 0.05), (p1[0], p1[1] - w * 0.04, p1[2]),
                  "wood", rot=(0.0, math.radians(-16.0), 0.0))
            for k in range(5):
                tx = p1[0] - w * 0.15 + k * (w * 0.075)
                b.box((w * 0.035, w * 0.035, w * 0.16),
                      (tx, p1[1] - w * 0.05, p1[2] - w * 0.10), "wood")
        else:                                                 # 干草叉（三齿朝上）
            for k in range(3):
                tx = p1[0] + (k - 1) * w * 0.075
                b.box((w * 0.030, w * 0.030, w * 0.30),
                      (tx, p1[1] - w * 0.05, p1[2] + w * 0.13), "iron",
                      rot=(math.radians(16.0), 0.0, 0.0))
    _ = rng


def wheel_pile(b, x=0.0, y=0.0, z=0.0, w=76.0, h=66.0, n=3, seed=0):
    """木车轮堆（两只立轮 + 一只平躺 + 轮轴）：**0.99 × 0.87 m**。

    两只立轮靠后（辐条相位不同，堆起来才不呆）、一只**平躺**在前当"工作台"，
    旁边一根轮轴 + 一只轮毂 —— 立/卧两种朝向同框，才读得出"轮子堆"而不是"三个圆"。
    """
    rng = random.Random(seed)
    wr = w * 0.34
    for sx in (-1.0, 1.0):
        rr = rng.uniform(-0.16, 0.16)
        cx = x + sx * wr * 0.58
        cy = y + wr * (0.34 if sx > 0 else 0.26)
        _ring(b, (cx, cy, z + wr * 0.94), wr * 0.86, w * 0.12, "wood", 18, "Y")
        for k in range(6):
            a = math.pi * k / 3.0 + rr
            b.box((wr * 0.74, w * 0.06, wr * 0.13),
                  (cx + math.cos(a) * wr * 0.46, cy, z + wr * 0.94 + math.sin(a) * wr * 0.46),
                  "wood", rot=(0.0, a, 0.0))
        _ring(b, (cx, cy, z + wr * 0.94), wr, w * 0.06, "iron", 18, "Y")
        _ring(b, (cx, cy, z + wr * 0.94), wr * 0.24, w * 0.17, "iron", 10, "Y")
    _wheel(b, x + w * 0.08, y - wr * 0.60, z, wr=wr * 0.92, mat="wood", axis="Z",
           spokes=6, thickness=w * 0.13)
    b.box((w * 0.90, w * 0.09, w * 0.09), (x - w * 0.06, y + wr * 0.76, z + w * 0.06),
          "timber", rot=(0.0, 0.0, math.radians(6.0)))
    _ = h


def wine_cart(b, x=0.0, y=0.0, z=0.0, w=124.0, d=56.0, barrels=3, seed=0):
    """酒桶车（两轮平板车 + 卧桶 + 龙头 + 接酒壶）：**1.62 × 0.73 m**。

    与 `cart_loaded`（箱 + 袋 + 草捆的杂货板车）的分工：这个是**酒商的卧桶车**
    —— 车体矮、轮子大、桶**横躺（桶轴顺车宽）**，一只桶端有铜龙头与接酒壶，车尾
    塞两只提具。桶横躺是卧桶车的标志，竖着码桶会读成"送水的"。
    """
    rng = random.Random(seed)
    wr = w * 0.25
    hub = z + wr
    b.box_bottom((w, d, w * 0.06), (x, y), z + wr - w * 0.06, "wood")
    for sx in (-1.0, 1.0):
        b.box_bottom((w * 0.07, d, w * 0.14), (x + sx * (w / 2.0 - w * 0.035), y),
                     z + wr - w * 0.03, "wood")
    for sy in (-1.0, 1.0):
        _wheel(b, x - w * 0.20, y + sy * (d * 0.56), hub, wr=wr, mat="wood", axis="Y",
               spokes=6, thickness=w * 0.05)
    for sy in (-1.0, 1.0):
        b.box((w * 0.50, w * 0.055, w * 0.055), (x + w * 0.72, y + sy * d * 0.28,
                                                z + wr - w * 0.02), "wood")
    b.box_bottom((w * 0.08, d * 0.64, w * 0.07), (x + w * 0.94, y), z + wr - w * 0.05,
                 "wood")
    br = d * 0.28
    bl = w * 0.28
    deck = z + wr - w * 0.03
    for i in range(max(1, barrels)):
        bx = x - w * 0.22 + (i % 2) * (w * 0.44)
        bz = deck + (br * 2.25 if i >= 2 else 0.0)
        barrel(b, bx, y, bz, r=br, h=bl, lying=True, bands=3)
        if i == 0:
            b.cylinder((bx, y - bl * 0.5 - w * 0.02, bz + br), w * 0.022, w * 0.05,
                       "bronze", 8, "Y")
            b.box((w * 0.05, w * 0.04, w * 0.05),
                  (bx, y - bl * 0.5 - w * 0.05, bz + br * 0.55), "bronze")
    _jug(b, x + w * 0.34, y - d * 0.30, z, r=w * 0.075, h=w * 0.16)
    bucket(b, x + w * 0.40, y + d * 0.30, z, r=w * 0.06, h=w * 0.14)
    _ = rng


def shield_plaque(b, x=0.0, y=0.0, z=0.0, w=42.0, h=48.0, mat="wood_light", boss="iron",
                  crossed=True, seed=0):
    """盾牌浮雕（墙上挂饰：鸢盾 + 交叉兵器）：**0.55 × 0.63 m**（挂墙件）。

    鸢盾 = 上矩形 + 下"折角楔"（两块绕 Y 微转的板拼出尖底，比阶梯收分更像盾）；
    盾面用**浅色木**（`wood_light`）+ 一道 `cloth_red` 横带 + 铁盾心与包边 ——
    深色木盾挂在木墙/木门楣上等于隐形（实测），浅盾面 + 红横带才读得出"纹章盾"。
    背后交叉的剑与矛**伸出盾外**，这是它在游戏尺寸下的第二读法。厚度压到 0.07 m。
    """
    t = w * 0.13
    b.box((w, t, h * 0.56), (x, y, z + h * 0.72), mat)
    for sx in (-1.0, 1.0):
        b.box((w * 0.62, t, h * 0.24), (x + sx * w * 0.20, y, z + h * 0.24), mat,
              rot=(0.0, -sx * math.radians(20.0), 0.0))
    b.box((w * 0.72, t * 1.15, h * 0.13), (x, y - t * 0.08, z + h * 0.66), "cloth_red")
    b.box((w * 1.04, t * 0.7, h * 0.07), (x, y, z + h * 0.93), boss)
    for sx in (-1.0, 1.0):
        b.box((w * 0.06, t * 0.7, h * 0.56), (x + sx * (w / 2.0 - w * 0.03), y,
                                              z + h * 0.72), boss)
    _ring(b, (x, y - t * 0.60, z + h * 0.62), w * 0.15, t * 0.40, "bronze", 12, "Y")
    if crossed:
        _strut(b, (x - w * 0.50, y + t * 0.55, z + h * 0.04),
               (x + w * 0.50, y + t * 0.55, z + h * 1.02), w * 0.055, "iron")
        _strut(b, (x + w * 0.50, y + t * 0.55, z + h * 0.04),
               (x - w * 0.50, y + t * 0.55, z + h * 1.02), w * 0.06, "bronze")
        b.box((w * 0.26, t * 0.5, w * 0.055), (x - w * 0.44, y + t * 0.55, z + h * 0.06),
              "bronze")
    b.box((w * 0.16, t * 0.5, h * 0.10), (x, y + t * 0.8, z - h * 0.06), boss)
    for i in range(3):
        s = w * 0.055
        b.box((s, s * 0.5, s * 1.4),
              (x - w * 0.14 + i * w * 0.14, y + t * 0.4, z - h * 0.10 - s), "iron")
    _ = seed


def scarecrow(b, x=0.0, y=0.0, z=0.0, h=150.0, w=None, seed=0):
    """稻草人（十字架 + 麻布衣 + 草手草脚 + 草帽 + 一只乌鸦）：**全高 1.97 m**。

    十字架（立杆 + 横臂）+ **麻布衣**（`cloth_ochre` 前后两片垂布 + 腰带）+ 稻草头 +
    破草帽（草辫锥 + 宽檐）+ 手 / 脚露出的草束；肩上停一只黑乌鸦（`iron` 块 + 喙）。
    横臂两端的草手与垂布是"被风吹过"的信号，也是它区别于"立着的十字架"的地方。
    """
    rng = random.Random(seed)
    w = w if w else h * 0.34
    pw = w * 0.10
    b.box_bottom((pw, pw, h * 0.86), (x, y), z, "wood")
    b.box((w, pw * 0.9, pw * 0.9), (x, y, z + h * 0.74), "wood_light")
    for sx in (-1.0, 1.0):
        for k in range(3):
            a = (k - 1) * 0.30
            b.box((w * 0.06, w * 0.05, w * 0.26),
                  (x + sx * w * 0.48, y + math.sin(a) * w * 0.06, z + h * 0.74 + w * 0.06),
                  "straw", rot=(0.0, sx * a, 0.0))
    for sy in (-1.0, 1.0):
        b.box((w * 0.78, w * 0.05, h * 0.42), (x, y + sy * w * 0.16, z + h * 0.46),
              "cloth_ochre", rot=(math.radians(4.0 * sy), 0.0, 0.0))
    b.box((w * 0.80, w * 0.22, w * 0.07), (x, y, z + h * 0.42), "rope")
    _ring(b, (x, y, z + h * 0.88), w * 0.20, h * 0.13, "thatch", 12, "Z", taper=0.80)
    _ring(b, (x, y, z + h * 0.98), w * 0.34, h * 0.055, "thatch", 14, "Z", taper=0.62)
    _ring(b, (x, y, z + h * 1.02), w * 0.19, h * 0.09, "thatch", 12, "Z", taper=0.55)
    for sx in (-1.0, 1.0):
        for k in range(3):
            b.box((w * 0.055, w * 0.05, w * 0.22),
                  (x + sx * w * 0.10 + (k - 1) * w * 0.05, y - w * 0.04, z + w * 0.05),
                  "straw", rot=(0.0, 0.0, (k - 1) * 0.30))
    b.box_bottom((w * 0.30, w * 0.16, w * 0.10), (x, y), z + h * 0.005, "straw")
    b.box((w * 0.12, w * 0.16, w * 0.09), (x - w * 0.30, y, z + h * 0.79), "iron")
    b.box((w * 0.05, w * 0.05, w * 0.03), (x - w * 0.36, y - w * 0.07, z + h * 0.78),
          "produce_root")
    _ = rng


# ================================================================ 六轮：街道家具
#
# 创始人点名「路灯花坛之类的建筑也可以有」。分工：`dress()` 管"建筑门口那一圈"，
# 本节管**街道公共家具**（路灯/花坛/长椅/市政件），由 `dress_street()` 按节奏
# 摆沿街两侧（供 HD-2D 主街与城市布局消费）。
#
# 尺寸纪律与既有件一致：现实尺寸建模（1m ≈ 76 单位）、主尺寸只用 r/h/w/d/s、
# 每件带 seed。路灯自发光走 `lamp`/`fire`（与门口灯笼同一套，夜里不会异色）；
# 喷泉水用 `water`（深色水面，不是玻璃）；花头用染布色（与 flower_bucket 同口径）。

def _lamp_head(b, x, y, z, s, lit=True):
    """油路灯头：铁底板 + 清玻璃罩（看得见灯芯）+ 四角框 + 四棱锥顶帽 + 灯芯。

    玻璃必须走 `clear_glass()`（真透明）——低透射玻璃会把整盏灯吃成黑块（一轮踩过）；
    顶帽用 4 段急锥柱体 = 四棱锥，微俯视下正好读作"灯帽"。
    """
    g = clear_glass()
    b.box_bottom((s, s, 3.0), (x, y), z, "iron")
    b.box_bottom((s * 0.84, s * 0.84, s * 1.42), (x, y), z + 3.0, g)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((2.6, 2.6, s * 1.42), (x + sx * s * 0.44, y + sy * s * 0.44),
                         z + 3.0, "iron")
    b.box_bottom((s * 1.08, s * 1.08, 3.5), (x, y), z + 3.0 + s * 1.42, "iron")
    _ring(b, (x, y, z + 6.5 + s * 1.42 + s * 0.34), s * 0.74, s * 0.68, "iron", 4,
          "Z", taper=0.30)
    b.cylinder((x, y, z + 7.0 + s * 1.42 + s * 0.68 + s * 0.10), s * 0.11, s * 0.22,
               "iron", 8)
    if lit:
        b.box_bottom((s * 0.40, s * 0.40, s * 0.72), (x, y), z + 4.0 + s * 0.30, "fire")


def lamp_post_stone(b, x=0.0, y=0.0, z=0.0, h=200.0, lit=True, seed=0, r=None):
    """石柱油灯（全高 ~2.6m）：石砌双级底座 + 收分石柱 + 柱头 + 油灯头。

    与既有 `lantern_post`（木柱挑臂挂灯）的分工：石柱款是**镇广场/石砌街**的门面，
    灯头坐在柱顶而不是挑出去，剪影是一条重心的直线。`seed` 只影响石座细缝的微差。
    """
    r = r if r else h * 0.055
    b.box_bottom((h * 0.16, h * 0.16, h * 0.07), (x, y), z, "stone")
    b.box_bottom((h * 0.125, h * 0.125, h * 0.05), (x, y), z + h * 0.07, "stone_dark")
    _ring(b, (x, y, z + h * 0.12 + h * 0.36), r, h * 0.72, "stone", 10, "Z", taper=0.80)
    _ring(b, (x, y, z + h * 0.48), r * 1.22, h * 0.030, "stone_dark", 10)
    b.box_bottom((r * 2.6, r * 2.6, h * 0.045), (x, y), z + h * 0.84, "stone_dark")
    b.box_bottom((r * 2.2, r * 2.2, h * 0.028), (x, y), z + h * 0.885, "stone")
    _lamp_head(b, x, y, z + h * 0.915, s=h * 0.098, lit=lit)
    _ = seed


def lamp_post_iron(b, x=0.0, y=0.0, z=0.0, h=225.0, lit=True, seed=0, r=None):
    """铁艺弯臂挂灯（全高 ~3.0m）：铁座 + 细铁杆 + 弯臂（三段折线，带滚轮环）+ 挂灯。

    弯臂不能一根直杆斜出去——三段折出"先平伸再下钩"的弧感，才是铁艺的读法；
    臂根加一个 X 向圆环（卷轴装饰），破掉"路灯杆=电线杆"的现代感。
    """
    r = r if r else h * 0.025
    a = h * 0.24                                              # 臂长
    b.box_bottom((h * 0.15, h * 0.15, h * 0.035), (x, y), z, "stone")
    b.box_bottom((h * 0.10, h * 0.10, h * 0.045), (x, y), z + h * 0.035, "iron")
    _ring(b, (x, y, z + h * 0.08 + h * 0.46), r, h * 0.92, "iron", 10, "Z", taper=0.72)
    _ring(b, (x, y, z + h * 0.42), r * 1.9, h * 0.018, "iron", 10)
    top = z + h
    b.box((a * 0.55, r * 0.9, r * 0.9), (x, y - a * 0.26, top - r * 0.4), "iron")
    _strut(b, (x, y, top - h * 0.02), (x, y - a * 0.5, top + h * 0.012), r * 1.1, "iron")
    _strut(b, (x, y - a * 0.5, top + h * 0.012), (x, y - a * 0.85, top - h * 0.02),
           r * 1.0, "iron")
    _strut(b, (x, y - a * 0.85, top - h * 0.02), (x, y - a, top - h * 0.085), r * 0.9,
           "iron")
    _ring(b, (x, y, top - h * 0.055), h * 0.030, h * 0.016, "iron", 10, "X")   # 卷轴环
    s = h * 0.082
    b.box_bottom((3.0, 3.0, s * 0.5), (x, y - a + s * 0.1), top - h * 0.085 - s * 0.5,
                 "iron")                                       # 挂钩短杆
    _lamp_head(b, x, y - a, top - h * 0.085 - s * 0.5, s=s, lit=lit)
    _ = seed


def wall_sconce(b, x=0.0, y=0.0, z=0.0, h=36.0, lit=True, seed=0):
    """壁灯（挂立面，FLUSH）：墙面背板 + 下探弯臂 + 小油灯头。

    y = 真实前墙面（`dress()` 自动贴，进深 ~16 单位外挑）。灯头比路灯小一档
    （s = h*0.36），夜里亮起来是立面上的"点光"信号。
    """
    b.box_bottom((h * 0.34, 3.5, h * 0.95), (x, y + 1.5), z - h * 0.18, "iron")
    _strut(b, (x, y, z + h * 0.30), (x, y - h * 0.30, z + h * 0.06), h * 0.09, "iron")
    _strut(b, (x, y - h * 0.30, z + h * 0.06), (x, y - h * 0.42, z), h * 0.08, "iron")
    _lamp_head(b, x, y - h * 0.42, z - h * 0.52, s=h * 0.36, lit=lit)
    _ = seed


def _flower_clump(b, x, y, z, s, rng, palette=None, n=5):
    """一丛花：绿叶茎 + 花头。花头走染布色（cloth_red/ochre/blue），与
    `flower_bucket` 同口径 —— 游戏尺寸下它们就是"一团饱和色"，比任何"花瓣几何"都耐看。
    """
    palette = palette or ("cloth_red", "cloth_ochre", "cloth_blue")
    for i in range(n):
        th = rng.uniform(0.0, math.pi * 2.0)
        rad = rng.uniform(0.0, s * 1.7)
        ln = s * rng.uniform(2.0, 3.4)
        sx, sy = x + math.cos(th) * rad, y + math.sin(th) * rad
        b.box((2.2, 2.2, ln), (sx, sy, z + ln * 0.5), "foliage",
              rot=(rng.uniform(-0.26, 0.26), rng.uniform(-0.26, 0.26), 0.0))
        b.box((s * 1.55, s * 1.55, s * 1.15), (sx, sy, z + ln + s * 0.35),
              palette[i % len(palette)],
              rot=(rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), rng.uniform(0.0, 3.0)))


def flower_bed_round(b, x=0.0, y=0.0, z=0.0, r=55.0, h=34.0, seed=0, flowers=True):
    """圆形石砌花坛（直径 ~1.45m）：八边形石缘墙 + 石压顶 + 内腔土面 + 花丛分色区。

    花丛**按扇区分色**（ rng 把圆分成 2~3 个扇区，每区一个主色）——一环杂色
    会读成"插满小旗"，分色区才是花坛的种法。
    """
    rng = random.Random(seed)
    _ring_band(b, x, y, z, r, max(8.0, r * 0.17), h, "stone", seg=8)
    _ring_band(b, x, y, z + h, r + r * 0.02, r * 0.26, 4.0, "stone_dark", seg=8)
    b.cylinder((x, y, z + h * 0.44), r * 0.82, h * 0.7, "cavity", 8)
    if flowers:
        zones = rng.choice((2, 3))
        for zi in range(zones):
            a0 = 2.0 * math.pi * zi / zones + rng.uniform(-0.2, 0.2)
            pal = (("cloth_red", "cloth_ochre"), ("cloth_blue", "cloth_red"),
                   ("cloth_ochre", "cloth_blue"))[zi % 3]
            for k in range(6):
                a = a0 + (k + 0.5) * (2.0 * math.pi / zones / 6.0)
                rad = r * rng.uniform(0.12, 0.66)
                _flower_clump(b, x + math.cos(a) * rad, y + math.sin(a) * rad,
                              z + h - 4.0, r * 0.095, rng, palette=pal, n=5)
        _flower_clump(b, x, y, z + h - 3.0, r * 0.11, rng,
                      palette=("cloth_red", "cloth_blue"), n=6)      # 圆心一丛
        for k in range(7):                                   # 几茎高出来的（破平均高度）
            a = rng.uniform(0.0, math.pi * 2.0)
            rad = r * rng.uniform(0.1, 0.55)
            b.box((2.6, 2.6, r * rng.uniform(0.36, 0.52)),
                  (x + math.cos(a) * rad, y + math.sin(a) * rad, z + h + r * 0.17),
                  "foliage", rot=(rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), 0.0))
    _ = rng


def flower_bed_long(b, x=0.0, y=0.0, z=0.0, w=170.0, d=44.0, h=38.0, seed=0):
    """长条木箱花池（长 ~2.2m）：木箱四壁 + 角柱 + 土面 + 分段花带。

    花**沿长度分段换色**（每 3~4 丛换一段主色），比一色到底或逐丛杂色都更像"种出来"的。
    """
    rng = random.Random(seed)
    t = d * 0.13
    for sy in (-1.0, 1.0):
        b.box_bottom((w, t, h), (x, y + sy * (d / 2.0 - t / 2.0)), z, "wood")
    for sx in (-1.0, 1.0):
        b.box_bottom((t, d - 2 * t, h), (x + sx * (w / 2.0 - t / 2.0), y), z, "wood")
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box_bottom((t * 1.3, t * 1.3, h + 3.0),
                         (x + sx * (w / 2.0 - t * 0.6), y + sy * (d / 2.0 - t * 0.6)), z,
                         "wood_dark")
    b.box_bottom((w - 2 * t, d - 2 * t, 2.5), (x, y), z + h * 0.72, "cavity")
    n = max(3, int(w / 22.0))
    seg = 0
    for i in range(n):
        if i % 3 == 0:
            seg += 1
        pal = (("cloth_red", "cloth_ochre"), ("cloth_blue", "cloth_red"),
               ("cloth_ochre", "cloth_blue"))[seg % 3]
        px = x - w / 2.0 + t + (i + 0.5) * ((w - 2 * t) / n)
        _flower_clump(b, px, y + rng.uniform(-d * 0.12, d * 0.12), z + h - 4.0,
                      d * 0.10, rng, palette=pal, n=4)
    _ = rng


def hanging_basket(b, x=0.0, y=0.0, z=0.0, r=16.0, seed=0, on_post=False, post_r=None):
    """吊篮（FLUSH / 灯柱两用）：墙面托架（或柱箍短臂）+ 三链 + 柳条篮 + 溢出花球。

    `on_post=True` 时挂在灯柱/挑臂上（柱箍代替墙板）——`dress_street()` 用这个
    口径把吊篮挂到路灯上；挂立面走 `dress()` 的 FLUSH 贴墙口径。花要**鼓出篮沿**
    （花心高于沿 1~2 单位）+ 1~2 条垂蔓，"吊"的读法靠垂蔓不靠链。
    """
    rng = random.Random(seed)
    post_r = post_r if post_r else r * 0.34
    if on_post:
        _ring(b, (x, y, z - r * 0.55), post_r + 3.0, r * 0.5, "iron", 12)
        b.box((post_r * 2.4 + r * 1.4, post_r * 1.6, 3.5),
              (x, y - post_r - r * 0.32, z - r * 0.55), "iron")
        tip_y = y - post_r * 1.8 - r * 0.35
    else:
        b.box_bottom((r * 0.9, 3.5, r * 0.9), (x, y + 1.5), z - r * 0.5, "iron")
        _strut(b, (x, y, z - r * 0.10), (x, y - r * 1.05, z - r * 0.55), r * 0.14, "iron")
        tip_y = y - r * 1.05
    hook_z = z - r * 0.75
    b.cylinder((x, tip_y, hook_z), r * 0.10, r * 0.35, "iron", 8)
    bz = hook_z - r * 0.85
    for k in range(3):
        a = 2.0 * math.pi * k / 3.0 + 0.5
        _strut(b, (x, tip_y, hook_z),
               (x + math.cos(a) * r * 0.92, tip_y + math.sin(a) * r * 0.92, bz + r * 0.5),
               1.8, "iron")
    basket(b, x, tip_y, bz - r * 0.28, r=r, h=r * 0.62, mat="wicker")
    b.cylinder((x, tip_y, bz + r * 0.30), r * 0.72, 2.5, "cavity", 12)          # 土面
    _flower_clump(b, x, tip_y, bz + r * 0.32, r * 0.26, rng,
                  palette=("cloth_red", "cloth_ochre"), n=6)
    for k in range(2):                                            # 垂蔓
        a = 2.0 * math.pi * k / 2.0 + 1.2
        b.box((3.0, 3.0, r * 0.9),
              (x + math.cos(a) * r * 0.95, tip_y + math.sin(a) * r * 0.95,
               bz - r * 0.28), "foliage",
              rot=(math.radians(18.0), 0.0, a))


def planter_ring(b, x=0.0, y=0.0, z=0.0, r=34.0, h=18.0, seed=0, tufts=True):
    """树池围圈（直径 ~0.9m）：六段石缘 + 隆起土面 + 几簇草。

    石缘**加高到 18**（0.24m）——早先 15 高 + 内腔贴地，游戏尺寸下读成"井盖"；
    土面做成中间隆起的慢锥，圈里才看得出"填了土"。
    """
    _ring_band(b, x, y, z, r, r * 0.38, h, "stone", seg=6)
    b.cylinder((x, y, z + h * 0.42), r * 0.80, h * 0.84, "cavity", 12, "Z", taper=0.80)
    if tufts:
        rng = random.Random(seed)
        for k in range(5):
            a = rng.uniform(0.0, math.pi * 2.0)
            rad = r * rng.uniform(0.2, 0.55)
            b.box((5.5, 5.5, 9.0), (x + math.cos(a) * rad, y + math.sin(a) * rad,
                                    z + h * 0.72), "foliage",
                  rot=(rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), a))
        for k in range(3):                                   # 木屑覆盖层（破纯色土面）
            a = rng.uniform(0.0, math.pi * 2.0)
            rad = r * rng.uniform(0.3, 0.6)
            b.box_bottom((6.0, 4.0, 2.0), (x + math.cos(a) * rad, y + math.sin(a) * rad),
                         z + h * 0.78, "straw")


def bench_wood(b, x=0.0, y=0.0, z=0.0, w=130.0, d=44.0, h=44.0, seed=0, mat="wood"):
    """木长椅（带靠背 + 扶手，全高 ~1.15m）：端架 + 座面板条 + 斜靠背 + 扶手。

    与既有 `bench`（无靠背条凳/工作台）的分工：这是街边"坐下来"的家具，
    靠背与扶手是它的辨认特征。靠背**斜 12°**，直立的背板会读成"一块门板"。
    """
    k = w / 130.0
    lean = math.radians(-12.0)
    for sx in (-1.0, 1.0):
        fx = x + sx * (w / 2.0 - 7.0 * k)
        b.box_bottom((9.0 * k, d * 0.9, h * 0.62), (fx, y), z, "timber")
        b.box_bottom((9.0 * k, d * 0.9, h * 0.42), (fx, y + d * 0.18), z + h * 0.30,
                     "timber")                                   # 后腿（升出座面）
        b.box_bottom((9.0 * k, 7.0 * k, h * 0.30), (fx, y - d * 0.30), z + h - 4.0,
                     mat)                                        # 扶手托
        b.box((9.0 * k * 0.9, d * 0.78, 6.0 * k), (fx, y - d * 0.12, z + h + 14.0 * k),
              mat)                                               # 扶手
    for i in range(4):                                            # 座面 4 条板
        sy = y - d * 0.36 + i * (d * 0.72 / 3.0)
        b.box_bottom((w - 6.0 * k, d * 0.155, 4.5), (x, sy), z + h - 4.5, mat)
    for i in range(3):                                            # 靠背 3 条板（斜）
        bz = z + h + (16.0 + i * 13.0) * k
        by = y + d * 0.34 + math.sin(-lean) * (bz - (z + h)) * 0.5
        b.box((w - 6.0 * k, 7.5 * k, 3.6), (x, by, bz), mat, rot=(lean, 0.0, 0.0))
    _ = seed


def bench_stone(b, x=0.0, y=0.0, z=0.0, w=120.0, d=40.0, h=44.0, seed=0,
                mat="stone", foot="stone_dark"):
    """石凳（无背，全高 ~0.58m）：双墩 + 厚石板面（板面出挑）。

    石凳**不做靠背**——石料的靠背会读成"一段矮墙"；无背厚板才是广场石凳。
    与 bench_wood 成对出现在 dress_street 的组配方里。
    """
    k = w / 120.0
    for sx in (-1.0, 1.0):
        b.box_bottom((26.0 * k, d * 0.86, h * 0.70), (x + sx * (w / 2.0 - 18.0 * k), y),
                     z, foot)
    b.box_bottom((w, d, 12.0 * k), (x, y), z + h - 12.0 * k, mat)
    b.box_bottom((w * 0.96, d * 0.5, 3.0 * k), (x, y - d * 0.12), z + h * 0.40,
                 "white_stone")                                  # 板下踢脚线（刻缝）
    _ = seed


def table_outdoor(b, x=0.0, y=0.0, z=0.0, w=96.0, h=58.0, seed=0, stools=3):
    """露天桌+凳组（占径 ~2.2m）：圆桌面 + 束腰支柱 + 十字脚 + 环桌三凳。

    凳子**贴桌沿摆放且留出手肘空隙**（凳心半径 = w*0.62）；高度 0.76m/0.45m
    是啤酒园桌的现实档，别拔高——高脚桌会读成"吧台"。
    """
    k = w / 96.0
    _ring(b, (x, y, z + h - 3.0), w * 0.5, 6.0 * k, "wood_light", 14)
    b.cylinder((x, y, z + h * 0.34), w * 0.09, h * 0.62, "wood", 10, "Z", taper=1.25)
    b.box_bottom((w * 0.56, w * 0.10, 5.0 * k), (x, y), z, "wood_dark")
    b.box_bottom((w * 0.10, w * 0.56, 5.0 * k), (x, y), z, "wood_dark")
    b.cylinder((x, y, z + h * 0.70), w * 0.13, 4.0 * k, "wood_dark", 10)        # 束腰
    rng = random.Random(seed)
    for i in range(max(0, stools)):
        a = 2.0 * math.pi * i / max(1, stools) + rng.uniform(-0.15, 0.15)
        stool(b, x + math.cos(a) * w * 0.62, y + math.sin(a) * w * 0.62, z,
              r=w * 0.14, h=h * 0.62, legs=3)
    _ = rng


def fountain_small(b, x=0.0, y=0.0, z=0.0, r=50.0, h=110.0, seed=0):
    """小石喷泉（全高 ~1.45m）：八角水池 + 中央柱 + 上承水盘 + 水柱。

    水面一律 `water`（深色水面）——探针里试过玻璃系材质，微俯视下"水像玻璃"；
    `water` 的暗色 + 涟漪才是水的读法。**池沿与水面只差 4 单位**、水面半径收到
    池沿内 1/8 —— 早先水面沉在池底、池沿又是深色石，游戏尺寸下整口池"消失"，
    只剩一只悬空的接水盘（实测踩过）。
    """
    _ring_band(b, x, y, z, r, r * 0.18, h * 0.30, "stone", seg=8)
    _ring_band(b, x, y, z + h * 0.30, r + 2.0, r * 0.26, 4.5, "stone_dark", seg=8)
    b.cylinder((x, y, z + h * 0.30 - 4.5), r * 0.86, 2.6, "water", 12)          # 池水
    # 柱身从池底（0.10h）直通上承水盘（0.72h）——中心 = 两端中点，别再写错
    b.cylinder((x, y, z + h * 0.41), r * 0.19, h * 0.62, "stone", 10, "Z", taper=0.72)
    bw = h * 0.72
    _ring(b, (x, y, z + bw + h * 0.045), r * 0.36, h * 0.09, "stone", 10, "Z", taper=1.45)
    _ring_band(b, x, y, z + bw + h * 0.085, r * 0.44, r * 0.10, 3.5, "stone_dark", seg=10)
    b.cylinder((x, y, z + bw + h * 0.068), r * 0.32, 2.4, "water", 10)          # 盘水
    b.cylinder((x, y, z + bw + h * 0.06), 3.2, h * 0.26, "water", 8)            # 水柱
    b.cylinder((x, y, z + bw + h * 0.10), r * 0.07, h * 0.07, "bronze", 8)      # 喷口
    _ = seed


def fountain_grand(b, x=0.0, y=0.0, z=0.0, r=115.0, h=260.0, seed=0):
    """大喷泉（三层，全高 ~3.4m，给大城市广场）：宽池 + 中盘 + 顶盘 + 青铜顶饰。

    三层盘**半径逐层收**（r → 0.46r → 0.24r），高度节奏 0 / 0.42 / 0.75 —— 这是
    巴洛克三层喷泉的标准构图；柱身每层加一圈石座（盘下的"托"），不然读成"叠蛋糕"。
    """
    _ring_band(b, x, y, z, r, r * 0.12, h * 0.15, "stone", seg=12)
    _ring_band(b, x, y, z + h * 0.15, r + 3.0, r * 0.16, 5.0, "stone_dark", seg=12)
    b.cylinder((x, y, z + h * 0.15 - 9.0), r * 0.88, 2.8, "water", 16)
    b.cylinder((x, y, z + h * 0.26), r * 0.26, h * 0.32, "stone", 12, "Z", taper=0.85)
    _ring(b, (x, y, z + h * 0.36), r * 0.20, h * 0.035, "stone_dark", 10)
    my = z + h * 0.42
    _ring(b, (x, y, my + h * 0.035), r * 0.46, h * 0.07, "stone", 12, "Z", taper=1.35)
    _ring_band(b, x, y, my + h * 0.068, r * 0.52, r * 0.07, 3.5, "stone_dark", seg=12)
    b.cylinder((x, y, my + h * 0.055), r * 0.38, 2.6, "water", 12)
    b.cylinder((x, y, z + h * 0.615), r * 0.085, h * 0.27, "stone", 10, "Z", taper=0.85)
    uy = z + h * 0.75
    _ring(b, (x, y, uy + h * 0.028), r * 0.24, h * 0.055, "stone", 10, "Z", taper=1.40)
    _ring_band(b, x, y, uy + h * 0.052, r * 0.27, r * 0.05, 3.0, "stone_dark", seg=10)
    b.cylinder((x, y, uy + h * 0.042), r * 0.19, 2.4, "water", 10)
    b.cylinder((x, y, z + h * 0.85), r * 0.045, h * 0.10, "water", 8)           # 顶水柱
    b.cylinder((x, y, z + h * 0.94), r * 0.075, r * 0.15, "bronze", 10)         # 青铜顶球
    _ = seed


def notice_board(b, x=0.0, y=0.0, z=0.0, w=110.0, h=190.0, seed=0):
    """公告板（全高 ~2.5m）：双柱 + 木框板身 + 软木内芯 + 纸页 + 单坡小瓦顶。

    纸页要**大小不一、微转、个别斜挂**——一板整整齐齐的同尺寸纸会读成"格栅"；
    夹一张染红布的"告示"，是中世纪市镇公告板的一眼记号。
    """
    rng = random.Random(seed)
    for sx in (-1.0, 1.0):
        b.box_bottom((10.0, 10.0, h * 0.92), (x + sx * (w / 2.0 - 5.0), y), z, "timber")
    bz, bh = z + h * 0.36, h * 0.42
    b.box_bottom((w, 6.0, bh), (x, y), bz, "wood_dark")
    b.box_bottom((w - 14.0, 3.0, bh - 12.0), (x, y - 2.5), bz + 6.0, "wood_light")
    for i in range(rng.randint(6, 9)):
        pw = rng.uniform(11.0, 17.0)
        ph = rng.uniform(13.0, 22.0)
        px = x - (w - 26.0) / 2.0 + rng.uniform(0.0, w - 26.0)
        b.box((pw, 1.2, ph), (px, y - 4.4, bz + 6.0 + ph * 0.55 + rng.uniform(0.0, bh - ph - 14.0)),
              "cloth_red" if i == 0 else "parchment",
              rot=(rng.uniform(-0.06, 0.06), 0.0, rng.uniform(-0.10, 0.10)))
    rz = bz + bh + 2.0
    for sy in (-1.0, 1.0):                                       # 单坡小瓦顶（两片搭接）
        b.box((w + 10.0, bh * 0.42, 3.5), (x, y + sy * bh * 0.19, rz + sy * bh * 0.10 + 4.0),
              "shingle", rot=(math.radians(-24.0 * sy), 0.0, 0.0))
    for sx in (-1.0, 1.0):
        b.box_bottom((4.0, 4.0, 8.0), (x + sx * (w / 2.0 - 3.0), y), rz, "wood_dark")


def flag_pole(b, x=0.0, y=0.0, z=0.0, h=300.0, seed=0, cloth="cloth_blue"):
    """旗杆（全高 ~3.9m）：石座 + 木杆 + 悬旗 + 青铜顶球。

    旗面**永远微斜**（rot z 4°）——笔直的旗面读成"一块木板"；旗幅布用染布色，
    与 banner 同口径（麻布本色=灰床单）。
    """
    rng = random.Random(seed)
    b.box_bottom((h * 0.10, h * 0.10, h * 0.04), (x, y), z, "stone")
    b.cylinder((x, y, z + h * 0.04 + h * 0.025), h * 0.035, h * 0.05, "stone_dark", 10,
               "Z", taper=0.72)
    _ring(b, (x, y, z + h * 0.09 + h * 0.44), h * 0.013, h * 0.88, "wood_dark", 8)
    fz = z + h * 0.74
    fw, fh = h * 0.21, h * 0.13
    b.box((fw, 2.5, fh), (x + fw * 0.5 + h * 0.013, y, fz), cloth,
          rot=(0.0, math.radians(-3.0), math.radians(4.0)))
    b.box((fw * 0.5, 2.0, fh * 0.62),
          (x + fw * 0.55 + h * 0.013, y - 2.4, fz - fh * 0.06), "brick",
          rot=(0.0, math.radians(-3.0), math.radians(4.0)))
    b.box_bottom((4.0, 4.0, 5.0), (x + 3.0, y), fz + fh * 0.6, "iron")
    b.cylinder((x, y, z + h * 0.985), h * 0.014, h * 0.03, "bronze", 8)
    _ = rng


def statue_base(b, x=0.0, y=0.0, z=0.0, s=60.0, h=185.0, seed=0, mat="stone_dark"):
    """雕像基座+披风石像（全高 ~2.4m，广场中心用）：三级基座 + 长袍立像剪影。

    石像**只做剪影**（长袍锥身 + 肩 + 头 + 后披一片）——写实脸部在这个游戏尺寸
    下必然糊成一团，剪影反而立得住（与火柴人的"造型风格化"同一逻辑）。
    """
    b.box_bottom((s + 26.0, s + 26.0, s * 0.16), (x, y), z, "stone")
    b.box_bottom((s + 12.0, s + 12.0, s * 0.20), (x, y), z + s * 0.16, "stone_dark")
    b.box_bottom((s, s, h * 0.30), (x, y), z + s * 0.36, "stone")
    b.box_bottom((s + 4.0, s + 4.0, s * 0.06), (x, y), z + s * 0.36 + h * 0.30,
                 "stone_dark")
    pz = z + s * 0.36 + h * 0.30 + s * 0.06
    ph = h - (pz - z) - s * 0.10
    # 石像只做剪影：**外撇袍摆 + 收腰 + 肩台 + 头**四段读法（纯直锥会读成方尖碑）
    _ring(b, (x, y, pz + ph * 0.06), s * 0.40, ph * 0.12, mat, 10, "Z", taper=1.12)
    _ring(b, (x, y, pz + ph * 0.44), s * 0.30, ph * 0.80, mat, 10, "Z", taper=0.66)
    b.box_bottom((s * 0.62, s * 0.36, s * 0.13), (x, y - s * 0.02), pz + ph * 0.88, mat)
    b.cylinder((x, y, pz + ph * 0.945), s * 0.10, s * 0.06, mat, 8)              # 颈
    b.cylinder((x, y, pz + ph * 0.985), s * 0.105, s * 0.19, mat, 8)             # 头
    _ring(b, (x, y, pz + ph * 1.02), s * 0.125, s * 0.10, mat, 8, "Z", taper=0.55)  # 兜帽
    b.box_bottom((s * 0.20, s * 0.07, ph * 0.62), (x, y + s * 0.28), pz + ph * 0.28,
                 mat)                                                            # 后披
    b.box((s * 0.11, s * 0.11, s * 0.38), (x + s * 0.26, y + s * 0.08, pz + ph * 0.58),
          mat, rot=(math.radians(-24.0), 0.0, 0.0))                              # 前臂（持物姿）
    b.box_bottom((s * 0.05, s * 0.05, s * 0.16), (x, y - s * 0.34), pz + ph * 0.30,
                 mat)                                                            # 前袍开缝
    _ = seed


def milestone(b, x=0.0, y=0.0, z=0.0, h=70.0, seed=0):
    """里程碑/路标石（全高 ~0.9m）：石垫 + 圆顶碑身 + 刻牌 + 里程刻痕。

    圆顶用 X 向半圆柱（与碑身同宽的"拱头"），方头小碑会读成"界桩方墩"。
    """
    w = h * 0.28
    b.box_bottom((w + 8.0, w * 0.72, h * 0.09), (x, y), z, "stone_dark")
    b.box_bottom((w, w * 0.56, h * 0.66), (x, y), z + h * 0.09, "stone")
    b.cylinder((x, y, z + h * 0.75), w * 0.5, w * 0.56, "stone", 10, "X")
    b.box_bottom((w * 0.62, 1.5, h * 0.30), (x, y - w * 0.29), z + h * 0.38,
                 "white_stone")                                  # 刻牌
    for i in range(3):
        b.box_bottom((w * 0.34, 0.8, 2.2), (x, y - w * 0.315), z + h * (0.44 + i * 0.075),
                     "iron")                                     # 里程刻痕
    _ = seed


def signpost(b, x=0.0, y=0.0, z=0.0, h=190.0, seed=0, arms=3):
    """指路牌（多臂，全高 ~2.5m）：木柱 + 2~4 块指向牌（长短/高低/指向错落）。

    各臂**沿 X 指向街两端**（沿街读法）、长度与高度全错开——三块同长同高的臂
    会读成"电线杆横担"。牌端加小尖头（两块斜拼），是路牌"指过去"的关键。
    """
    rng = random.Random(seed)
    b.box_bottom((h * 0.09, h * 0.09, h * 0.05), (x, y), z, "stone_dark")
    b.box_bottom((h * 0.045, h * 0.045, h * 0.94), (x, y), z + h * 0.05, "wood_dark")
    for i in range(max(2, arms)):
        az = z + h * (0.46 + i * 0.17) + rng.uniform(-4.0, 4.0)
        sgn = -1.0 if i % 2 == 0 else 1.0
        ln = h * rng.uniform(0.24, 0.36)
        ax = x + sgn * (h * 0.045 / 2.0 + ln / 2.0)
        b.box_bottom((ln, 7.0, 6.0), (ax, y - h * 0.012), az, "wood")
        b.box((12.0, 6.5, 5.5), (ax + sgn * ln * 0.5, y - h * 0.012, az + 2.5), "wood",
              rot=(0.0, 0.0, math.radians(sgn * 45.0)))          # 端头尖
        b.box_bottom((5.0, 8.0, h * 0.05), (x + sgn * h * 0.03, y - h * 0.012),
                     az + h * 0.025, "iron")
    b.cylinder((x, y, z + h * 0.99), h * 0.017, h * 0.035, "iron", 8)
    _ = rng


def horse_trough(b, x=0.0, y=0.0, z=0.0, w=96.0, d=36.0, h=34.0, seed=0,
                 mat="stone_dark"):
    """石马槽（长 ~1.26m）：双墩 + 石槽身 + 厚沿 + 槽内水面。

    与既有 `trough`（木质、无脚、贴墙用）的分工：这是街边牲口饮水台，石料 + 脚
    + 厚沿是它的"公共设施"读法。**街面一侧的槽壁只做 55% 高**——20° 微俯视下
    全高槽壁会把水面挡死（atan(槽深/壁高)>43° 才看得见内腔），整件就塌成
    "一块方石墩"（实测踩过）；矮墙露出一线深色水面才是"装着水的槽"。
    """
    t = d * 0.18
    for sx in (-1.0, 1.0):
        b.box_bottom((20.0, d * 0.80, h * 0.28), (x + sx * (w / 2.0 - 14.0), y), z, mat)
    for sy in (1.0,):                                            # 后壁（全高）
        b.box_bottom((w, t, h), (x, y + sy * (d / 2.0 - t / 2.0)), z + h * 0.10, mat)
    b.box_bottom((t, d - 2 * t, h), (x - (w / 2.0 - t / 2.0), y), z + h * 0.10, mat)
    b.box_bottom((t, d - 2 * t, h), (x + (w / 2.0 - t / 2.0), y), z + h * 0.10, mat)
    b.box_bottom((w, t, h * 0.55), (x, y - (d / 2.0 - t / 2.0)), z + h * 0.10, mat)
    b.box_bottom((w + 4.0, t + 4.0, 5.0), (x, y + (d / 2.0 - t / 2.0)),
                 z + h * 0.10 + h - 5.0, "stone")                # 后沿厚压顶
    for sx in (-1.0, 1.0):
        b.box_bottom((t + 4.0, d + 4.0, 5.0), (x + sx * (w / 2.0 - t / 2.0), y),
                     z + h * 0.10 + h - 5.0, "stone")            # 端头压顶
    b.box_bottom((w - 2 * t, d - 2 * t, 2.4), (x, y), z + h * 0.10 + h * 0.48, "water")
    _ = seed


def water_tap(b, x=0.0, y=0.0, z=0.0, h=110.0, seed=0):
    """公用水龙头/压水井（全高 ~1.45m）：木背架 + 铁管弯嘴 + 抬杆 + 落水石盆。

    出水嘴**必须下弯**（两段折管），直挺挺一根管读成"旗杆"；石盆接在嘴下、
    盆里给水面——"有人来打水"的整套读法就齐了。
    """
    b.box_bottom((h * 0.12, h * 0.09, h), (x, y + h * 0.055), z, "timber")
    b.box_bottom((h * 0.16, h * 0.12, h * 0.05), (x, y), z, "stone")
    _strut(b, (x, y + h * 0.03, z + h * 0.05), (x, y + h * 0.03, z + h * 0.72),
           h * 0.045, "iron")
    _strut(b, (x, y + h * 0.03, z + h * 0.72), (x, y - h * 0.16, z + h * 0.60),
           h * 0.045, "iron")
    _strut(b, (x, y - h * 0.16, z + h * 0.60), (x, y - h * 0.19, z + h * 0.52),
           h * 0.042, "iron")
    b.box_bottom((h * 0.055, h * 0.055, h * 0.035), (x, y - h * 0.20), z + h * 0.49,
                 "iron")                                         # 嘴口
    b.box((h * 0.05, h * 0.05, h * 0.26), (x + h * 0.06, y + h * 0.05, z + h * 0.86),
          "iron", rot=(0.0, math.radians(-32.0), 0.0))           # 抬杆
    b.box_bottom((h * 0.30, h * 0.24, h * 0.09), (x, y - h * 0.16), z, "stone_dark")
    b.box_bottom((h * 0.22, h * 0.16, 2.2), (x, y - h * 0.16), z + h * 0.075, "water")
    _ = seed


def barrel_planter(b, x=0.0, y=0.0, z=0.0, r=18.0, h=42.0, seed=0):
    """桶栽花（桶高 ~0.55m）：半敞旧桶 + 土面 + 溢出花球 + 垂蔓。

    与既有 `flower_bucket`（提桶插剪花，花是一根根茎挑着的）的分工：桶栽是
    **整球花冠盖过桶沿** + 两条垂蔓，"种在桶里"的蓬盛感。桶身复用 `barrel()`。
    """
    rng = random.Random(seed)
    barrel(b, x, y, z, r=r, h=h, bands=3, open_top=True)
    b.cylinder((x, y, z + h - 2.0), r * 0.84, 3.0, "cavity", 14)
    _flower_clump(b, x, y, z + h + 1.0, r * 0.30, rng,
                  palette=("cloth_red", "cloth_ochre", "cloth_red"), n=9)
    for k in range(2):
        a = 2.0 * math.pi * k / 2.0 + 0.8
        b.box((3.2, 3.2, r * 1.05),
              (x + math.cos(a) * r * 0.88, y + math.sin(a) * r * 0.88, z + h - r * 0.36),
              "foliage", rot=(math.radians(24.0), 0.0, a))


#: 街道家具的成组配方（组内 x 间距 = 前一件半宽 + 后一件半宽 + GAP）：
#: 长椅类必配一件"花"——没有花的椅子是"候车室"，有花才是"街景"。
STREET_GROUPS = (
    (("bench_wood", 0.0), ("barrel_planter", 0.78)),
    (("bench_stone", 0.0), ("flower_bed_round", 0.92)),
    (("flower_bed_long", 0.0),),
    (("table_outdoor", 0.0),),
)

#: 单件小家什（组槽位随机补）：路标/里程碑给街段"这里通到哪"的信号。
STREET_SMALLS = ("signpost", "milestone", "planter_ring", "water_tap")


def dress_street(W, seed=0, lamp_every=(8.0, 12.0), group_every=(10.0, 16.0),
                 density=1.0, plaza_x=None, plaza_half=5.0, plaza_kind="fountain_small",
                 entrance=5.0, notice=True, lamps=("lamp_post_stone", "lamp_post_iron")):
    """沿一条 W 格长的街**两侧**摆街道家具，返回摆放清单（供 HD-2D 主街/城市消费）。

    节奏（都可调）：
    * **路灯等距、两侧错位**：同侧间距 = `lamp_every` 区间内抽的周期 p（格），
      两侧相位差 p/2 —— 对面那盏永远落在两盏之间，这是街灯的标准种法；
    * **家具成组**：每 `group_every`（格）一个组槽位（配方见 `STREET_GROUPS`，
      长椅必配花）；槽位被灯/邻组占了就在 ±2 格内**换位重试**（4 次），全占才丢；
      `density`（0.5~1.5）缩放组距与挂篮/小件概率；
    * **公告板放街口**（距街端 `entrance` 格，豁免街端净空检查），旗杆偶尔守对侧街口；
    * **喷泉留给广场位**：`plaza_x`（格，相对街中心）给定的保护区内不清场
      不摆灯椅，中央放 `plaza_kind`（fountain_small/fountain_grand/statue_base），
      两侧一对 planter_ring 陪衬。

    返回：[{"name","x","side","y_off","kw"}, ...]。x=世界单位（街中心为 0）；
    side +1=远侧（贴建筑基线）、-1=近侧（前场带）、0=街轴中央（广场件）；
    y_off=建议外移量（`DEPTH` 半深，供调用方把家具中心摆到自己的参考线上）。
    确定性：同一 (W, seed, 参数) 逐项同结果。
    """
    rng = random.Random(seed * 6131 + 5)
    X0, X1 = -W * CELL / 2.0, W * CELL / 2.0
    out = []
    # 占位一律按**挂载宽**（WIDTH×GAME_SCALE，×0.94 容差）——挂载放大后真实footprint
    # 超出建模宽，按建模宽排会互相压边。灯与家具分两条占用表：**组内件允许与灯共位**
    # （花坛/长椅在灯杆侧前方是真实街景的常态，y 已错开），但家具彼此不叠。
    occ = {-1: [], 1: []}                  # 家具（硬占用）
    lamps_occ = {-1: [], 1: []}            # 路灯（软占用）
    pl = None
    if plaza_x is not None:
        pl = (plaza_x * CELL - plaza_half * CELL, plaza_x * CELL + plaza_half * CELL)
    end0, end1 = X0 + entrance * CELL * 0.5, X1 - entrance * CELL * 0.5

    def _eff_w(name):
        return WIDTH.get(name, 40.0) * GAME_SCALE * 0.94

    def _blocked(side, x0, x1, ends=True, soft=False):
        if pl and x0 < pl[1] and x1 > pl[0]:
            return True
        if ends and (x0 < end0 or x1 > end1):
            return True
        if any(x0 < b1 and x1 > b0 for (b0, b1) in occ[side]):
            return True
        if not soft:
            return any(x0 < b1 and x1 > b0 for (b0, b1) in lamps_occ[side])
        return False

    def _put(name, x, side, **kw):
        w = _eff_w(name)
        out.append({"name": name, "x": round(x, 1), "side": side,
                    "y_off": round(DEPTH.get(name, 30.0) * 0.5, 1), "kw": kw})
        # 吊篮挂在灯柱上，与柱共位是设计语义，不占地面净空
        if side and name != "hanging_basket":
            (lamps_occ if name in lamps else occ)[side].append((x - w / 2.0, x + w / 2.0))

    # ① 路灯：等距 + 两侧错位半周期（首盏落在街口 0.3~0.7 周期内，别让街端半条街没灯）
    p = rng.uniform(*lamp_every) * CELL
    x = X0 + rng.uniform(0.3, 0.7) * p
    side0 = rng.choice((-1.0, 1.0))
    li = 0
    while x < X1 - p * 0.25:
        side = side0 if li % 2 == 0 else -side0
        lw = _eff_w(lamps[li % len(lamps)])
        if not _blocked(side, x - lw / 2.0, x + lw / 2.0):
            kind = lamps[li % len(lamps)]
            _put(kind, x, side)
            if rng.random() < 0.35 * density:                      # 灯柱挂吊篮
                _put("hanging_basket", x + rng.uniform(-4.0, 4.0), side,
                     on_post=True, post_r=7.0 if kind == "lamp_post_iron" else 9.0)
        li += 1
        x += p * 0.5
    # ② 街口公告板 +（偶尔）对侧旗杆——**先于家具组占位**（公告板守街口是硬节奏，
    #   不能被先到的组挤掉；街具豁免街端净空，本来就守街口）
    if notice:
        nx = X0 + entrance * CELL * 0.7
        nw = _eff_w("notice_board")
        if not _blocked(1, nx - nw / 2.0, nx + nw / 2.0, ends=False, soft=True):
            _put("notice_board", nx, 1)
        if rng.random() < 0.55:
            fx = X1 - entrance * CELL * 0.7
            fw = _eff_w("flag_pole")
            if not _blocked(1, fx - fw / 2.0, fx + fw / 2.0, ends=False, soft=True):
                _put("flag_pole", fx, 1)
    # ③ 家具组：两侧各一条组游标；从槽位起**向前扫描**找第一个放得下的位置
    #   （组内件与灯共位合法 → 只躲家具/广场/街端，窗口足够放下组）
    for side in (1, -1):
        gx = X0 + entrance * CELL + rng.uniform(1.0, 3.0) * CELL
        while gx < X1 - entrance * CELL:
            names = STREET_GROUPS[rng.randrange(len(STREET_GROUPS))]
            wds = [_eff_w(nm) for (nm, _o) in names]
            span = sum(wds) + 14.0 * (len(names) - 1)
            placed = False
            tx = gx - span / 2.0
            while tx + span < X1 - entrance * CELL * 0.5:
                if not _blocked(side, tx, tx + span, soft=True):
                    cur = tx
                    for ((nm, _o), wd) in zip(names, wds):
                        _put(nm, cur + wd / 2.0, side, seed=int(rng.randrange(1 << 30)))
                        cur += wd + 14.0
                    if rng.random() < 0.35 * density:              # 组尾补小件
                        sn = STREET_SMALLS[rng.randrange(len(STREET_SMALLS))]
                        swd = _eff_w(sn)
                        sx = cur + swd * 0.30
                        if not _blocked(side, sx - swd / 2.0, sx + swd / 2.0, soft=True):
                            _put(sn, sx, side)
                    placed = True
                    break
                tx += CELL * 0.5
            gx += rng.uniform(*group_every) * CELL / max(0.35, density)
            _ = placed
    # ④ 广场件：中央喷泉/雕像 + 一对树池
    if pl:
        kind = plaza_kind if plaza_kind else "fountain_small"
        out.append({"name": kind, "x": round((pl[0] + pl[1]) / 2.0, 1), "side": 0,
                    "y_off": 0.0, "kw": {"seed": int(rng.randrange(1 << 30))}})
        ring_dx = (pl[1] - pl[0]) * 0.5 + WIDTH["planter_ring"] * 0.7
        for sgn in (-1.0, 1.0):
            out.append({"name": "planter_ring", "x": round((pl[0] + pl[1]) / 2.0 + sgn * ring_dx, 1),
                        "side": 0, "y_off": 0.0,
                        "kw": {"seed": int(rng.randrange(1 << 30))}})
    return out


# ================================================================ 挂载调度

#: 游戏内 1:1 可辨的默认放大系数。道具按"现实尺寸"建模（桶高 0.55m、铁砧全高 1.2m），
#: 但本游戏 1px ≈ 1.31cm、屏幕上一栋房才 200~410px 高 —— 现实尺寸的道具缩到游戏
#: 尺寸就只剩十几个像素，读不出是什么。§9.2 的出厂门禁要求"游戏尺寸可辨"，所以
#: 挂载时统一放大到 1.45 倍（现实尺寸仍记录在各自 docstring 里，便于反算）。
GAME_SCALE = 1.45

#: **小件补偿放大**（在 `GAME_SCALE` 之上再乘，只影响挂载，不改建模尺寸）。
#: 桌面摆件（沙漏 0.52m / 墨水瓶组 0.58×0.36m / 玻璃罩烛台 0.66m …）现实尺寸本就
#: 半米级，×1.45 后在游戏里仍只有十几个像素、读不出是什么。放开 GAME_SCALE 会连带
#: 把桶/车/长凳全部放大（比例锚崩），所以只在挂载时给这些小件补一档 —— 建模尺寸与
#: docstring 里的现实尺寸原样保留，反算时把这里的系数算上即可。
MOUNT_SCALE = {
    "hourglass": 1.55,
    "inkwell_quill": 1.50,
    "candle_glass": 1.30,
    "censer": 1.20,
    "astrolabe": 1.20,
    "crystal_orb": 1.15,
    "rope_coil": 1.15,
}


def mount_scale(name):
    """单件的挂载补偿系数（供 `dress()` 与探针共用同一口径）。"""
    return MOUNT_SCALE.get(name, 1.0)

#: 每种建筑类型的前场配方：(道具名, 侧别, kwargs)。侧别 -1 = 门左侧、+1 = 门右侧；
#: 列表**从前到后即优先级**，宽度不够或没位置时从尾部丢弃。
#: 之所以按"门左右两侧向外铺"而不是按全宽均分：门是立面的视觉锚点，道具必须
#: 对称铺开且**绝不压门**（§8.3 门口可读），贪心两侧排布天然满足这两条。
DRESS = {
    "house": [
        ("barrel", -1, dict(r=15.0, h=42.0, bands=3)),
        ("log_pile", 1, dict(rows=2, per_row=4)),
        ("bench", -1, dict(w=52.0, h=32.0)),
        ("haystack", 1, dict(r=20.0, h=38.0)),
        ("ladder", -1, dict(h=96.0)),
        ("pot", 1, dict(r=10.0, h=16.0)),
        # ---- 二轮追加（一律挂在尾部：宽不够时从尾部丢，既有排布不动）----
        ("firewood_basket", 1, dict(r=20.0, h=22.0)),
        ("basket", -1, dict(r=17.0, h=17.0)),
        ("milk_churn", -1, dict(r=11.0, h=50.0)),
    ],
    "townhouse": [
        ("signboard", -1, dict(w=48.0, h=36.0, swing=2.5)),
        ("crate", 1, dict(s=28.0, h=24.0)),
        ("lantern", 1, dict(s=15.0, h=24.0)),
        ("sack", -1, dict(r=12.0, h=28.0)),
        ("pot", -1, dict(r=9.0, h=15.0)),
        ("clothesline", 1, dict(x0=-30.0, x1=30.0, z=120.0, items=2)),
        # ---- 二轮追加（尾部低优先级）----
        ("flower_bucket", 1, dict(r=10.0, h=20.0)),
        ("basket", -1, dict(r=17.0, h=17.0)),
        ("hanging_sign", -1, dict(w=42.0, h=32.0, z=178.0)),
    ],
    "barn": [
        ("cart", 1, dict(w=92.0, loaded=3)),
        ("haystack", -1, dict(r=24.0, h=44.0)),
        ("trough", 1, dict(w=70.0, h=22.0)),
        ("hay_fork", -1, {}),
        ("log_pile", -1, dict(rows=2, per_row=5)),
        ("fence", 1, dict(x0=-30.0, x1=30.0, wattle=True)),
        # ---- 二轮追加 ----
        ("hay_bale", 1, dict(w=76.0, h=34.0)),
        ("chicken_coop", -1, dict(w=88.0, h=52.0)),
        ("basket", 1, dict(r=17.0, h=17.0)),
        # ---- 三轮追加（农事；谷仓前场本来就该有这些）----
        ("beehive", -1, dict()),
        ("fork_stand", 1, dict()),
        ("wheel_pile", -1, dict()),
        ("scarecrow", 1, dict(h=118.0)),
    ],
    "smithy": [
        ("anvil", -1, {}),
        ("quench_barrel", 1, {}),
        ("barrel", -1, dict(r=15.0, h=42.0, bands=3)),
        ("log_pile", 1, dict(rows=2, per_row=4)),
        ("tools_rack", -1, dict(w=48.0)),
        ("grindstone", 1, dict(r=22.0)),
        ("stool", -1, {}),
        ("coal_pile", 1, dict(w=40.0, h=16.0)),
        # ---- 二轮追加 ----
        ("stone_pile", -1, dict(w=84.0, h=38.0)),
        ("barrel_stand", 1, dict(w=100.0)),
        ("broom_bundle", -1, dict(h=104.0)),
    ],
    "windmill": [
        ("cart", 1, dict(w=96.0, loaded=4)),
        ("sack", -1, dict(r=13.0, h=30.0)),
        ("grindstone", 1, dict(r=24.0)),
        ("sack", -1, dict(r=11.0, h=26.0)),
        ("fence", -1, dict(x0=-30.0, x1=30.0)),
        # ---- 二轮追加 ----
        ("sack_stack", 1, dict(r=12.0, h=28.0)),
        ("basket", -1, dict(r=16.0, h=16.0)),
    ],
    "cathedral": [
        ("lantern", -1, dict(s=19.0, h=30.0)),
        ("lantern", 1, dict(s=19.0, h=30.0)),
        ("flower_box", -1, dict(w=44.0)),
        ("flower_box", 1, dict(w=44.0)),
        ("bench", 1, dict(w=56.0, h=32.0, back=True)),
        # ---- 二轮追加（教堂门前是市集的老传统）----
        ("lantern_post", -1, dict(h=190.0)),
        ("market_table", 1, dict(w=110.0, goods="produce")),
        # ---- 三轮追加（宗教器物；从尾部增强，宽不够时先丢这些）----
        ("pew", 1, dict()),
        ("font", -1, dict()),
        ("candle_rack", -1, dict()),
        ("stained_arch_frame", 1, dict()),
    ],
    "tower": [
        ("barrel", -1, dict(r=14.0, h=40.0)),
        ("crate", 1, dict(s=26.0, h=22.0)),
        ("banner", 1, dict(w=24.0, h=50.0)),
    ],
    "gatehouse": [
        ("banner", -1, dict(w=24.0, h=52.0)),
        ("lantern", -1, dict(s=17.0, h=26.0)),
        ("barrel", 1, dict(r=14.0, h=40.0)),
        ("crate", 1, dict(s=24.0, h=20.0)),
        ("market_table", 1, dict(w=104.0, goods="cheese")),
        ("sack_stack", -1, dict(r=12.0, h=28.0)),
        # ---- 三轮追加（军械；城门是守军的门面）----
        ("weapon_rack", 1, dict()),
        ("shield_plaque", -1, dict(z=176.0)),
        ("archery_target", 1, dict(h=94.0)),
    ],
    "lighthouse": [
        ("rope_coil", -1, dict(r=13.0)),
        ("mooring_post", -1, {}),
        ("crate", 1, dict(s=28.0, h=24.0)),
        ("barrel", 1, dict(r=14.0, h=40.0)),
        ("water_butt", -1, dict(r=15.0, h=52.0)),
        ("firewood_basket", 1, dict(r=18.0, h=20.0)),
    ],
    # ---- 二轮新增配方：店铺 / 市集 -------------------------------------------
    #: 店铺立面：布篷 + 挂招牌 + 台案 + 筐货 + 面包架。
    #: 顺序说明：townhouse 的门偏在**左起第一开间**（door_x ≈ -218，左侧只剩极窄一条
    #: 墙面），所以大件先占**右侧**的连续墙面，小件再走左。篷布 w=120 是"外缘恰好压在
    #: 窗楣之上、靠墙缘又不超过一层檐口（207）、左右也不压门框"的尺寸，别随手放大。
    "shop": [
        ("awning", 1, dict(w=120.0, z=168.0)),
        ("hanging_sign", 1, dict(w=46.0, h=36.0, z=182.0)),
        ("market_table", 1, dict(w=118.0, goods="cheese")),
        ("flower_bucket", -1, dict(r=10.0, h=20.0)),
        ("bread_tray", -1, dict(w=56.0, h=72.0)),
        ("produce_baskets", -1, dict(r=18.0, h=18.0)),
        ("sack_stack", 1, dict(r=12.0, h=28.0)),
        ("basket", 1, dict(r=17.0, h=17.0)),
    ],
    #: 市集立面（广场边一排摊）：摊篷领衔，后面才是桶架/菜筐/陶器/袋堆/箱堆
    "market": [
        ("market_stall", 1, dict(w=170.0, d=88.0, h=165.0, cloth="cloth_ochre")),
        ("barrel_stand", -1, dict(w=104.0)),
        ("produce_baskets", 1, dict(r=18.0, h=18.0)),
        ("pottery_row", -1, dict(n=5, r=17.0, h=30.0)),
        ("sack_stack", 1, dict(r=13.0, h=30.0)),
        ("crate_stack", -1, dict(s=30.0, h=26.0)),
    ],
    # ---- 三轮新增配方：炼金坊 / 教堂 / 图书馆 ---------------------------------
    #: 炼金坊立面：**装配器自带前场的蒸馏台 + 小火盆 + 玻璃瓶组 + 药草晾架**，所以本
    #: 配方**只补空位**、不重复摆同类家什（早期放了 alembic / cauldron / potion_bottles，
    #: 与装配器那套前后各一层、读作"两套叠在一起"）。留下的都是装配器没有的：
    #: 符文碑 / 晶簇 / 玻璃器皿箱 / 香炉 / 书堆 / 法杖架 / 水晶球。
    #: `dress(..., reserved=...)` 可传入装配器**前场占位区间**，本配方会绕开那些 x 段。
    "alchemy": [
        ("rune_stone", 1, dict(h=132.0)),
        ("crystal_cluster", -1, dict()),
        ("glass_crate", 1, dict()),
        ("censer", -1, dict()),
        ("book_stack", 1, dict()),
        ("staff_rack", -1, dict()),
        ("crystal_orb", 1, dict()),
    ],
    #: 教堂立面：**祭坛领衔**，供烛架 / 彩窗板挂墙 / 圣水盆 /
    #: 香炉 / 长椅；尖拱残框靠墙根。顺序 = 优先级（宽不够从尾部丢），
    #: 所以"彩窗板 + 祭坛 + 烛架"这三件一定在前四位 —— 8 格立面也保得住。
    #: 彩窗板是 FLUSH 件（几何进深 6），挂在**真实前墙面**上（见 `WALL_PROTRUSION`
    #: 与 `dress(..., wall_y=...)`）：cathedral 的尖拱门廊前凸 ~0.4D，若拿建筑包围盒
    #: 最外沿当墙面，两块板会整片浮在门廊前方 ~1.6m 的空中（正交微俯视下"读不出"但
    #: 是硬穿帮），所以这里必须退到 `-D/2` 的墙面上。
    #: z=262：抬到**门廊拱顶（≈232）与自家尖拱长窗（146~238）之上**、钟楼玫瑰窗之上、
    #: 檐口（418）之下的一段净墙面 —— 低了会正好叠在建筑自己的彩窗上（两层彩窗）。
    "chapel": [
        # 彩窗板**必须排最前**：FLUSH 件一旦被 pack_sides 挤过立面端头 → 挂在半空
        # （地面件溢出立面只是"堆到屋前"，挂墙件溢出就是穿帮）。先占住门两侧。
        ("stained_glass_panel", -1, dict(z=262.0)),
        ("stained_glass_panel", 1, dict(z=262.0)),
        ("altar", 1, dict()),
        ("candle_rack", -1, dict()),
        ("font", -1, dict()),
        ("censer", 1, dict()),
        ("pew", -1, dict()),
        ("stained_arch_frame", 1, dict()),
    ],
    #: 图书馆立面：卷轴架领衔，书堆 / 星盘 / 水晶球 / 墨水瓶 / 沙漏 / 玻璃灯 /
    #: 法杖架；一块彩窗板挂高窗位。全是"桌面小件 + 档案架"的组合，与 shop 的
    #: 货摊组合刻意不重合。
    "library": [
        # 同上：挂墙的彩窗板排最前（溢出面就成"空中窗格"）
        ("stained_glass_panel", -1, dict(z=214.0)),
        ("scroll_rack", 1, dict()),
        ("book_stack", -1, dict()),
        ("astrolabe", 1, dict()),
        ("crystal_orb", -1, dict()),
        ("inkwell_quill", 1, dict()),
        ("hourglass", -1, dict()),
        ("glass_lantern", 1, dict()),
        ("staff_rack", -1, dict()),
    ],
    # ---- 店种立面配方（载体 shop，烘成立面变体卡；识别元素见《聚落等级与建筑分级》
    # §四）。全部由现有道具组合，不新造几何。
    #
    # 预算（8 格店面）：门占左开间，右开间是整面橱窗——门右侧净宽约 156px，加出檐
    # 之下的 52px（`dress(spill=0.20)`，道具不出卡面）。落地件按**登记占位宽**
    # （WIDTH × GAME_SCALE）排布，预算只够 1~2 件；所以每种店的辨识件是：彩色
    # 雨篷（大色块，红/蓝/赭）或橱窗陈列（挂在橱窗玻璃前），落地件作辅证。
    # 雨篷登记宽 152 排不进预算，配方里用 `pack_w` 按实际宽度占位。
    # 列表从前到后即优先级，宽度不够时从尾部丢弃。
    #: 书店：蓝雨篷 + 卷轴架 + 立牌
    "shop_books": [
        ("awning", 1, dict(w=112.0, pack_w=112.0, z=168.0, cloth="cloth_blue")),
        ("scroll_rack", 1, dict(w=46.0, h=78.0)),
        ("standing_board", 1, dict(w=36.0, h=58.0)),
        ("chest", 1, dict(w=40.0, h=34.0)),
    ],
    #: 兵器铺：红雨篷 + 兵器架 + 木桶
    "shop_weapons": [
        ("awning", 1, dict(w=112.0, pack_w=112.0, z=168.0, cloth="cloth_red")),
        ("weapon_rack", 1, dict(w=64.0, h=100.0)),
        ("barrel", 1, dict(r=14.0, h=40.0)),
        ("shield_plaque", 1, dict(z=120.0)),
    ],
    #: 药剂店：赭雨篷 + 瓶架 + 立牌
    "shop_apothecary": [
        ("awning", 1, dict(w=112.0, pack_w=112.0, z=168.0, cloth="cloth_ochre")),
        ("potion_bottles", 1, dict(w=52.0, h=56.0)),
        ("standing_board", 1, dict(w=36.0, h=58.0)),
        ("herb_rack", 1, dict(w=54.0, z=124.0)),
    ],
    #: 裁缝铺：晾衣绳（橱窗前）+ 布柜 + 布匹箱
    "shop_tailor": [
        ("clothesline", 1, dict(x0=-10.0, x1=86.0, z=118.0, items=3)),
        ("chest", 1, dict(w=48.0, h=36.0, d=32.0)),
        ("crate", 1, dict(s=36.0, h=30.0)),
        ("hanging_sign", 1, dict(w=44.0, h=34.0, z=200.0, board_mat="cloth_blue")),
    ],
    #: 木匠铺：橱窗工具架 + 板料堆 + 木箱
    "shop_carpenter": [
        ("tools_rack", 1, dict(w=50.0, z=126.0)),
        ("plank_pile", 1, dict(w=56.0, n=6)),
        ("crate", 1, dict(s=38.0, h=30.0)),
        ("ladder", 1, dict(h=96.0)),
    ],
    #: 肉铺：红雨篷 + 大案台
    "shop_butchery": [
        ("awning", 1, dict(w=112.0, pack_w=112.0, z=168.0, cloth="cloth_red")),
        ("market_table", 1, dict(w=84.0)),
        ("barrel", 1, dict(r=14.0, h=40.0)),
    ],
    #: 珠宝行：蓝招牌 + 托盘小柜 + 立牌
    "shop_jeweller": [
        ("hanging_sign", 1, dict(w=44.0, h=34.0, z=200.0, board_mat="cloth_blue")),
        ("chest", 1, dict(w=52.0, h=40.0, d=36.0)),
        ("standing_board", 1, dict(w=36.0, h=58.0)),
        ("lantern", 1, dict(s=15.0, h=24.0)),
    ],
}

#: 道具落地占位宽（建模尺寸，未乘 GAME_SCALE）——排布用，宁可略宽也不要重叠。
WIDTH = {
    "barrel": 42.0, "bucket": 28.0, "trough": 82.0, "sack": 32.0, "crate": 42.0,
    "chest": 56.0, "log_pile": 100.0, "plank_pile": 74.0, "coal_pile": 50.0,
    "haystack": 56.0, "anvil": 74.0, "tongs": 30.0, "tools_rack": 60.0,
    "grindstone": 58.0, "quench_barrel": 44.0, "bench": 72.0, "stool": 34.0,
    "table": 70.0, "signboard": 64.0, "lantern": 40.0, "pot": 34.0,
    "ladder": 40.0, "cart": 136.0, "wheelbarrow": 120.0, "fence": 88.0,
    "well": 68.0, "banner": 36.0, "clothesline": 84.0, "hay_fork": 28.0,
    "grind_post": 30.0, "rope_coil": 32.0, "mooring_post": 30.0,
    "flower_box": 54.0,
    # ---- 二轮：市集/民生 ----
    "market_stall": 206.0, "market_table": 128.0, "awning": 152.0,
    "hanging_sign": 64.0, "standing_board": 54.0, "basket": 44.0,
    "produce_baskets": 88.0, "fish_table": 120.0, "pottery_row": 102.0,
    "wash_tub": 100.0, "sack_stack": 68.0, "barrel_stand": 116.0,
    "bread_tray": 66.0, "dye_pots": 138.0, "herb_rack": 70.0,
    "lantern_post": 52.0, "chicken_coop": 104.0, "cart_loaded": 152.0,
    "stone_pile": 96.0, "firewood_basket": 46.0, "milk_churn": 30.0,
    "crate_stack": 44.0, "water_butt": 40.0, "hay_bale": 84.0, "stew_pot": 62.0,
    "broom_bundle": 40.0, "flower_bucket": 44.0,
    # ---- 三轮：玻璃 / 魔法 / 宗教 / 军政农事 ----
    # 挂墙件（`stained_glass_panel` / `shield_plaque`）的占位宽刻意**小于**几何宽：
    # 它们贴墙立/挂，不需要地面净空，pack_sides 的占位只用于横向切分。
    "stained_glass_panel": 36.0, "stained_arch_frame": 60.0, "glass_lantern": 32.0,
    "potion_bottles": 52.0, "alembic": 50.0, "candle_glass": 26.0, "crystal_orb": 30.0,
    "hourglass": 26.0, "inkwell_quill": 48.0, "glass_crate": 46.0,
    "rune_stone": 60.0, "crystal_cluster": 58.0, "cauldron": 46.0, "book_stack": 38.0,
    "scroll_rack": 78.0, "censer": 28.0, "summon_circle": 126.0, "magic_spring": 82.0,
    "staff_rack": 56.0, "astrolabe": 36.0,
    "altar": 100.0, "font": 40.0, "pew": 120.0, "candle_rack": 62.0,
    "weapon_rack": 86.0, "training_dummy": 62.0, "archery_target": 58.0,
    "beehive": 50.0, "saddle_rack": 86.0, "fork_stand": 56.0, "wheel_pile": 80.0,
    "wine_cart": 160.0, "shield_plaque": 34.0, "scarecrow": 68.0,
    # ---- 六轮：街道家具（占位宽按几何宽取整，宁可略宽不重叠）----
    "lamp_post_stone": 36.0, "lamp_post_iron": 44.0, "wall_sconce": 30.0,
    "flower_bed_round": 116.0, "flower_bed_long": 180.0, "hanging_basket": 36.0,
    "planter_ring": 74.0, "bench_wood": 140.0, "bench_stone": 128.0,
    "table_outdoor": 190.0, "fountain_small": 106.0, "fountain_grand": 240.0,
    "notice_board": 118.0, "flag_pole": 40.0, "statue_base": 92.0,
    "milestone": 36.0, "signpost": 90.0, "horse_trough": 104.0,
    "water_tap": 44.0, "barrel_planter": 48.0,
}

#: 道具名 -> 函数（供配方表与外部直接调用）
TABLE = {
    "barrel": barrel, "bucket": bucket, "trough": trough, "sack": sack,
    "crate": crate, "chest": chest, "log_pile": log_pile, "plank_pile": plank_pile,
    "coal_pile": coal_pile, "haystack": haystack, "anvil": anvil, "tongs": tongs,
    "tools_rack": tools_rack, "grindstone": grindstone, "quench_barrel": quench_barrel,
    "bench": bench, "stool": stool, "table": table, "signboard": signboard,
    "lantern": lantern, "pot": pot, "planter": planter, "ladder": ladder, "cart": cart,
    "wheelbarrow": wheelbarrow, "fence": fence, "banner": banner,
    "clothesline": clothesline, "well": well, "grind_post": grind_post,
    "hay_fork": hay_fork, "flower_box": flower_box, "rope_coil": rope_coil,
    "mooring_post": mooring_post,
    # ---- 二轮：市集/民生 ----
    "basket": basket, "produce_baskets": produce_baskets, "market_stall": market_stall,
    "market_table": market_table, "awning": awning, "hanging_sign": hanging_sign,
    "standing_board": standing_board, "fish_table": fish_table,
    "pottery_row": pottery_row, "wash_tub": wash_tub, "dye_pots": dye_pots,
    "sack_stack": sack_stack, "barrel_stand": barrel_stand, "bread_tray": bread_tray,
    "herb_rack": herb_rack, "lantern_post": lantern_post,
    "chicken_coop": chicken_coop, "cart_loaded": cart_loaded, "stone_pile": stone_pile,
    "firewood_basket": firewood_basket, "milk_churn": milk_churn,
    "crate_stack": crate_stack, "water_butt": water_butt, "hay_bale": hay_bale,
    "stew_pot": stew_pot, "broom_bundle": broom_bundle, "flower_bucket": flower_bucket,
    # ---- 三轮：玻璃 / 魔法 / 宗教 / 军政农事 ----
    "stained_glass_panel": stained_glass_panel, "stained_arch_frame": stained_arch_frame,
    "glass_lantern": glass_lantern, "potion_bottles": potion_bottles,
    "alembic": alembic, "candle_glass": candle_glass, "crystal_orb": crystal_orb,
    "hourglass": hourglass, "inkwell_quill": inkwell_quill, "glass_crate": glass_crate,
    "rune_stone": rune_stone, "crystal_cluster": crystal_cluster, "cauldron": cauldron,
    "book_stack": book_stack, "scroll_rack": scroll_rack, "censer": censer,
    "summon_circle": summon_circle, "magic_spring": magic_spring,
    "staff_rack": staff_rack, "astrolabe": astrolabe,
    "altar": altar, "font": font, "pew": pew, "candle_rack": candle_rack,
    "weapon_rack": weapon_rack, "training_dummy": training_dummy,
    "archery_target": archery_target, "beehive": beehive, "saddle_rack": saddle_rack,
    "fork_stand": fork_stand, "wheel_pile": wheel_pile, "wine_cart": wine_cart,
    "shield_plaque": shield_plaque, "scarecrow": scarecrow,
    # ---- 六轮：街道家具 ----
    "lamp_post_stone": lamp_post_stone, "lamp_post_iron": lamp_post_iron,
    "wall_sconce": wall_sconce, "flower_bed_round": flower_bed_round,
    "flower_bed_long": flower_bed_long, "hanging_basket": hanging_basket,
    "planter_ring": planter_ring, "bench_wood": bench_wood, "bench_stone": bench_stone,
    "table_outdoor": table_outdoor, "fountain_small": fountain_small,
    "fountain_grand": fountain_grand, "notice_board": notice_board,
    "flag_pole": flag_pole, "statue_base": statue_base, "milestone": milestone,
    "signpost": signpost, "horse_trough": horse_trough, "water_tap": water_tap,
    "barrel_planter": barrel_planter,
}

#: 贴面件（挂墙，不做进深外移）
FLUSH = ("tools_rack", "signboard", "flower_box", "clothesline",
         "awning", "hanging_sign", "herb_rack", "broom_bundle",
         # ---- 三轮：挂墙件（进深 ≤10 单位，`dress()` 把 y 贴到真实墙面）----
         "stained_glass_panel", "shield_plaque",
         # ---- 六轮：街道家具挂墙件（壁灯 / 吊篮；吊篮 on_post 时不经 dress()）----
         "wall_sconce", "hanging_basket")
#: 按跨度摆放的件（用 x0/x1 相对跨度 + 统一平移量）
SPAN = ("fence", "clothesline")
#: 各自的前后进深（决定 y 外移多少）。**口径**：这里给的是"外移量 × 2"，而
#: `dress()` 的 `y = front_y - DEPTH*0.5` 是**不乘 GAME_SCALE** 的，所以新道具按
#: "现实进深 × 1.45 × 1.15" 给值 —— 宁可多推出去一点，也不让放大的道具插进墙里。
DEPTH = {"log_pile": 22.0, "plank_pile": 22.0, "cart": 46.0, "wheelbarrow": 40.0,
         "well": 40.0, "trough": 26.0, "haystack": 44.0, "bench": 28.0,
         "table": 34.0, "fence": 8.0, "grindstone": 26.0, "ladder": 14.0,
         "hay_fork": 12.0, "coal_pile": 34.0,
         # ---- 二轮 ----
         "market_stall": 164.0, "market_table": 92.0, "standing_board": 46.0,
         "basket": 62.0, "produce_baskets": 70.0, "fish_table": 86.0,
         "pottery_row": 70.0, "wash_tub": 96.0, "sack_stack": 64.0,
         "barrel_stand": 70.0, "bread_tray": 56.0, "dye_pots": 72.0,
         "lantern_post": 50.0, "chicken_coop": 196.0, "cart_loaded": 86.0,
         "stone_pile": 92.0, "firewood_basket": 66.0, "milk_churn": 42.0,
         "crate_stack": 54.0, "water_butt": 62.0, "hay_bale": 68.0,
         "stew_pot": 74.0, "flower_bucket": 48.0,
         # ---- 三轮：口径同既有（现实进深 × 1.45 × 1.15，宁可多推出去）----
         "stained_arch_frame": 58.0, "glass_lantern": 46.0, "potion_bottles": 46.0,
         "alembic": 58.0, "candle_glass": 34.0, "crystal_orb": 44.0,
         "hourglass": 34.0, "inkwell_quill": 52.0, "glass_crate": 70.0,
         "rune_stone": 62.0, "crystal_cluster": 78.0, "cauldron": 62.0,
         "book_stack": 46.0, "scroll_rack": 56.0, "censer": 34.0,
         "summon_circle": 170.0, "magic_spring": 100.0, "staff_rack": 56.0,
         "astrolabe": 44.0, "altar": 88.0, "font": 70.0, "pew": 84.0,
         "candle_rack": 52.0, "weapon_rack": 60.0, "training_dummy": 56.0,
         "archery_target": 60.0, "beehive": 56.0, "saddle_rack": 60.0,
         "fork_stand": 44.0, "wheel_pile": 62.0, "wine_cart": 90.0,
         "scarecrow": 44.0,
         # ---- 六轮：口径同既有（现实进深 × 1.45 × 1.15，宁可多推出去）----
         "lamp_post_stone": 50.0, "lamp_post_iron": 50.0,
         "flower_bed_round": 184.0, "flower_bed_long": 74.0,
         "planter_ring": 114.0, "bench_wood": 74.0, "bench_stone": 68.0,
         "table_outdoor": 168.0, "fountain_small": 168.0, "fountain_grand": 386.0,
         "notice_board": 60.0, "flag_pole": 50.0, "statue_base": 134.0,
         "milestone": 34.0, "signpost": 34.0, "horse_trough": 62.0,
         "water_tap": 68.0, "barrel_planter": 62.0}

#: 各配方的**门廊 / 门楼前凸量**（单位，实测 = `shape_bbox` 前沿 − 真实前墙面）。
#: 值为 [(建筑宽 W, 前凸量), ...]（同族建筑前凸随宽度近似等比，按 W 线性插值/外推）。
#:
#: 为什么需要这张表：`dress()` 拿到的 `front_y` 是**建筑包围盒最外沿**，而门廊
#: （cathedral 尖拱门廊）与门楼（library）都比真实前墙面**再前凸 95~135 单位
#: （1.2~1.8m）**。挂墙件若按最外沿贴，就会整排浮在门廊前方空中 —— 正交 20° 微俯视
#: 下投影只错开 ~cos20°×130 ≈ 122 单位，肉眼读不出，但是硬穿帮。
#: 只登记**前凸量确认很大、且挂墙件落在主墙面上是对的**的配方；其余一律维持旧口径
#: （rowhouse 的挑楼、shop 的出檐本身就是挂高件的正确贴面；library 的中央门楼太宽，
#: 无脑内退会把挂件埋进门楼实体）。要精确贴墙就显式传 `dress(wall_y=...)`
#: （推荐 `-spec["depth"]/2`）+ `flush_reserved=[门廊 x 区间]`。
WALL_PROTRUSION = {
    "cathedral": [(256.0, 95.0), (384.0, 127.0)],      # 尖拱门廊（实体，凸 0.4D）
    "chapel":    [(256.0, 95.0), (384.0, 127.0)],      # 同 cathedral
}

#: 门廊**比门洞每侧多出的半宽**（`porch_w = door_w + 2*val`）。挂墙件退到墙面后若仍
#: 落在这个 x 带内，就会埋进门廊实体里（cathedral 的门廊是凸出的实心体量，不是凹进
#: 的洞）—— 所以 `dress()` 在缺省情况下自动把这段 x 当挂墙件的避让区。
WALL_PORCH = {
    "cathedral": 30.0,
    "chapel": 30.0,
}


def wall_y_of(kind, W, front_y, wall_y=None, wall_depth=None):
    """求挂墙件要贴的**真实前墙面 y**。

    优先级：显式 `wall_y` > 显式 `wall_depth`（从最外沿往建筑内退的量）>
    `WALL_PROTRUSION` 按配方/宽度插值 > 维持旧口径（返回 `front_y`）。
    """
    if wall_y is not None:
        return float(wall_y)
    if wall_depth is not None:
        return front_y + float(wall_depth)
    pts = WALL_PROTRUSION.get(kind)
    if not pts:
        return front_y
    if len(pts) == 1 or W <= pts[0][0]:
        return front_y + pts[0][1]
    if W >= pts[-1][0]:
        return front_y + pts[-1][1]
    (w0, p0), (w1, p1) = pts[0], pts[-1]
    t = (W - w0) / (w1 - w0)
    return front_y + p0 + (p1 - p0) * t


def pack_sides(W, items, door_x, door_w, gap=14.0, spill=0.30, clear=10.0,
               scale=GAME_SCALE, reserved=None, flush_reserved=None):
    """把道具从门口向左右两侧铺开，返回 [(name, x)]；放不下的从尾部丢弃。

    保证：① 任何道具不与门洞重叠（左右游标从门边 clear 处起步）；
    ② 同侧道具之间留 gap；③ 允许溢出立面两端 spill×W，视觉上更像"堆在屋前"；
    ④ `reserved` 是**落地件**要绕开的 x 区间（装配器自带前场家什占位），
    `flush_reserved` 是**挂墙件**要绕开的 x 区间（凸出门廊/门楼的实体，免得挂件
    埋进去看不见；默认沿用 `reserved`）。跨度件（栅栏/晾衣绳）不受限。
    """
    lo = -W / 2.0 - W * spill
    hi = W / 2.0 + W * spill
    # **两层游标**：挂墙件（FLUSH）与落地件各自独立推进 —— 挂高件在 z 上另起一层，
    # 不该吃掉落地件在门两侧的位置（否则 chapel 的彩窗板把祭坛挤出门外）。
    cur = {"Lg": door_x - door_w / 2.0 - clear, "Rg": door_x + door_w / 2.0 + clear,
           "Lf": door_x - door_w / 2.0 - clear, "Rf": door_x + door_w / 2.0 + clear}
    if flush_reserved is None:
        flush_reserved = reserved
    rz = sorted((min(a, b), max(a, b)) for (a, b) in (reserved or []))
    rzf = sorted((min(a, b), max(a, b)) for (a, b) in (flush_reserved or []))

    def _hits(zone, c0, c1):
        return [(x0, x1) for (x0, x1) in zone if c0 < x1 and c1 > x0]

    out = []
    for (name, side, kw) in items:
        # pack_w：配方显式给占位宽（模型单位），覆盖登记表——登记宽按道具默认
        # 尺寸量定，配方把道具做窄时按登记宽排会白占位、把同侧后件挤掉
        w = kw.get("pack_w", WIDTH.get(name, 40.0)) * scale
        if name in SPAN:                       # 跨度件：按自身跨度算占位
            w = abs(kw.get("x1", 0.0) - kw.get("x0", 0.0)) * scale + 20.0
        if name in SPAN:
            zone, ck = None, None
        elif name in FLUSH:
            zone, ck = rzf, "f"
        else:
            zone, ck = rz, "g"
        key = ("L" if side < 0 else "R") + (ck or "g")
        if key[0] == "L":
            cx = cur[key] - w / 2.0
            for _ in range(8):                 # 撞上占用区就继续往左让位
                hit = _hits(zone, cx - w / 2.0, cx + w / 2.0) if zone else None
                if not hit:
                    break
                cur[key] = hit[0][0] - gap
                cx = cur[key] - w / 2.0
            if cx - w / 2.0 < lo:
                continue
            cur[key] = cx - w / 2.0 - gap
        else:
            cx = cur[key] + w / 2.0
            for _ in range(8):
                hit = _hits(zone, cx - w / 2.0, cx + w / 2.0) if zone else None
                if not hit:
                    break
                cur[key] = hit[0][1] + gap
                cx = cur[key] + w / 2.0
            if cx + w / 2.0 > hi:
                continue
            cur[key] = cx + w / 2.0 + gap
        out.append((name, cx, side, kw))
    return out


def dress(b, kind, W, front_y, seed=0, door_x=0.0, door_w=50.0, y_jitter=4.0,
          scale=GAME_SCALE, max_items=None, wall_y=None, wall_depth=None,
          reserved=None, flush_reserved=None, spill=0.30):
    """给一个立面挂上该类型的全部道具。

    参数
    ----
    b        : `buildings.Builder`（与建筑同一个 builder，同对象同材质槽）
    kind     : DRESS 的键（house/townhouse/barn/smithy/windmill/cathedral/...）
    W        : 建筑网格宽（格 × 32）
    front_y  : 建筑**包围盒最外沿** y（= measure(ob)["y"][0]）；落地道具摆在它 -Y 侧
    seed     : 确定性种子（建议与建筑的 seed 派生同源）
    spill    : 道具可溢出立面两端的幅度（× W）。探针默认 0.30（"堆在屋前"）；
               烘成立面卡时收小——道具出了卡面会与邻卡穿插（店种配方用 0.20，
               即出檐比 52/256，道具留在出檐之下）
    wall_y   : 真实前墙面 y（推荐传 `-spec["depth"]/2`）。挂墙件贴它而不是最外沿
    wall_depth : 从 `front_y` 往建筑内退多少才是墙面（与 `wall_y` 二选一，`wall_y` 优先）
    reserved : 装配器**自带前场家什已占的 x 区间** [(x0, x1), ...]；落地件绕开，只补空位
    flush_reserved : 挂墙件要绕开的 x 区间（凸出门廊/门楼的实体）；缺省沿用 `reserved`
    返回     : 挂载清单 (道具名, x, y)，供自检打印

    y 取值规则：
    * **挂墙件（FLUSH）贴真实前墙面** `wall_y_of(...) - 4`。深门廊 / 凹进立面上
      `front_y`（包围盒最外沿）比墙面靠前 90~130 单位，直接按它挂会整排悬空。
    * 其余按道具自身进深从 `front_y` 外移，再加 0~y_jitter 的抖动 —— 一排道具
      不在同一 y 才读得出"摆在地上"而不是"贴在墙上"。
    * 小件（沙漏 / 墨水瓶 / 烛罩…）在 `GAME_SCALE` 之上再乘 `MOUNT_SCALE` 补偿放大。
    """
    recipe = DRESS.get(kind)
    if not recipe:
        return []
    rng = random.Random(seed * 977 + 13)
    items = recipe if max_items is None else recipe[:max_items]
    if flush_reserved is None and reserved is None and kind in WALL_PORCH:
        # 缺省防空：退到墙面后别落在凸出门廊的 x 带里（否则埋进门廊实体看不见）
        half = door_w / 2.0 + WALL_PORCH[kind]
        flush_reserved = [(-half, half)]
    plan = pack_sides(W, items, door_x, door_w, scale=scale, reserved=reserved,
                      flush_reserved=flush_reserved, spill=spill)
    flush_y = wall_y_of(kind, W, front_y, wall_y, wall_depth) - 4.0
    placed = []
    for (pname, x, side, kw) in plan:
        fn = TABLE.get(pname)
        if fn is None:
            continue
        p = dict(kw)
        p.pop("pack_w", None)         # 占位宽只管排布，不传给道具构造器
        zz = p.pop("z", 0.0)          # 挂墙件可自带 z 偏移（如晾衣绳挂高）
        if pname in FLUSH:
            y = flush_y
        else:
            y = front_y - DEPTH.get(pname, 30.0) * 0.5 - rng.uniform(0.0, y_jitter)
        eff = scale * mount_scale(pname)
        if eff != 1.0:
            for k in ("r", "h", "w", "d", "s"):
                if k in p:
                    p[k] = p[k] * eff
        p["seed"] = int(rng.randrange(1 << 30))
        try:
            fn(b, x=x, y=y, z=zz, **p)
        except TypeError:
            p.pop("seed", None)
            fn(b, x=x, y=y, z=zz, **p)
        placed.append((pname, round(x, 1), round(y, 1)))
    return placed
