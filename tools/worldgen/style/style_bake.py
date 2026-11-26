"""风格化世界底图烘焙器（世界地图风格化与文化视觉线）。

把生成端原始数据着色成漫画式地表：色块分层 + 量化光照（阴阳色块）+ 分层海洋与浪线
+ 海岸墨线 + 分级河网 + 纸纹，取代 B2 terrain_render 的 GIS 式连续着色。观感参照
《王国保卫战》的地图层次与色彩（明快饱和的平涂色块 + 清晰描边），不是数据可视化。

产物（安装到 modules/world_map/assets/style/，三视图按世界坐标裁切采样，单一真相源）：
  world_style_4096.png    彩色底图（RGB）——地形模式的底 / 政治模式的海湖底
  world_relief_4096.png   浮雕叠层（RGBA）——政治模式叠在不透明政权色上：海岸墨线 / 河流 /
                          山地阴阳面 / 等高线 / 林斑，让多边形色块读作画在地表上的领地
面状信息进底图，点状符号（树 / 山 / 城市图标）与屏幕恒定粗细的描边运行时矢量绘制——
任意缩放不糊。

分层原理：
  · 群系色块：9 种气候风格（按 L2 地区锚点，= 世界观 §六 王国地表）× 群系，地区间 soft 权重
    混合（色调连续过渡不出硬边）；群系边界走概率域多数票（消碎斑 + 平滑）
  · 海拔分带：低地 / 丘陵 / 山麓 / 裸岩 / 雪线 五阶色块，窄过渡 = 分层等高色带
  · 量化光照：hillshade 只在丘陵以上的陡坡施加，并量化成暗 / 中 / 亮三阶（连续渐变 = GIS 感）
  · 海岸：亚像素有符号距离场上的陆侧墨线 + 海侧暗边 = 漫画描边；内侧沙滩带
  · 海洋：近岸浅滩一环 + 外海分段，断续浪线；极北海冰、炎热大陆热带浅海
  · 河网：按到出水口的测地长度分级——主干粗而亮、上游细而淡，从源头渐粗汇入海
  · 纸纹：低频云影斑 + 交叉笔触噪声 + 细颗粒 = 手绘上色质感

色板与全部阈值外置 style_params.json（地表观感唯一真相源；运行时图例同读）。

用法：
  python style_bake.py [--data-root <worldgen/output>] [--out <安装目录>]
                       [--preview <预览目录>] [--only all|preview|install]
生成端原始数据是 gitignored 的本地产物（只在主工作区）：worktree 里跑时用 --data-root 指过去，只读。
"""

import argparse
import json
import os
import shutil
import sys
import time
from collections import Counter

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from style_fields import (DESERT, FOREST, ICE, PLAINS, WorldFields, fbm, hex_rgb,
                          load_params, smoothstep, value_noise)

HERE = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
DEFAULT_ROOT = os.path.join(REPO_ROOT, "tools", "worldgen", "output")
WHITE = np.array([1.0, 1.0, 1.0], np.float32)
BLACK = np.array([0.0, 0.0, 0.0], np.float32)
# 预览特写地区（覆盖全部气候风格；坐标取 L2 地区质心，由 l3_world.json 现算）
PREVIEW_REGIONS = [1, 7, 8, 4, 10, 11, 13]


def mix(col, color, a):
    """col = col·(1-a) + color·a；color 为 (3,) 或 (H,W,3)，a 为 (H,W)"""
    return col * (1.0 - a[..., None]) + color * a[..., None]


def saturate(col, s):
    """饱和度缩放（绕每像元亮度旋转；s > 1 更艳）"""
    lum = (col * np.array([0.299, 0.587, 0.114], np.float32)).sum(axis=-1, keepdims=True)
    return lum + (col - lum) * s


def band(d, a, b):
    """a..b 的平滑过渡带（两侧都是 0..1 的 smoothstep）"""
    return smoothstep(d, a, b)


def line_profile(d, center, width):
    """等值线截面（高斯）：d 距 center 越近越亮，width = 半宽"""
    return np.exp(-((d - center) / width) ** 2)


class Layer:
    """RGBA 叠加合成器：自下而上 over，输出给普通 alpha 混合采样（非预乘）"""

    def __init__(self, n):
        self.rgb = np.zeros((n, n, 3), np.float32)
        self.a = np.zeros((n, n), np.float32)

    def over(self, color, a):
        self.rgb = color * a[..., None] + self.rgb * (1.0 - a[..., None])
        self.a = a + self.a * (1.0 - a)


# ══════════════════════════ 水体（海 + 湖）：整幅图的底 ══════════════════════════

def paint_water(F, P, open_sea=False):
    """open_sea = 按离岸极远处求值的外海色（给底图外圈用）：浅滩 / 浪线 / 白沫 / 近岸海冰
    随离岸距离消失，纬度色与海面微波照常——同一份公式，不另写一套外海色。"""
    n = F.n
    S, L, C = P["sea"], P["lake"], P["coast"]
    d = np.full((n, n), OPEN_SEA_D, np.float32) if open_sea else F.sea_d
    fw = S["feather"]
    # 近岸浅滩一环（清晰分层）+ 外海连续加深（sqrt 缓动的宽渐变——分段硬带会读作等高线环）
    col = np.broadcast_to(hex_rgb(S["shallow"]), (n, n, 3)).copy()
    for key in ("near", "mid"):
        d0 = S["d_" + key]
        col = mix(col, hex_rgb(S[key]), band(d, d0 - fw, d0 + fw))
    far_t = np.sqrt(np.clip((d - S["d_mid"]) / (S["d_deep"] - S["d_mid"]), 0.0, 1.0))
    col = mix(col, hex_rgb(S["deep"]), far_t)
    # 炎热大陆近岸：热带浅海偏青绿（hot = falloff 蒙版，出界自然衰减）
    col = mix(col, hex_rgb(S["tropic_tint"]), (1.0 - band(d, 6.0, 34.0)) * F.hot * 0.75)
    # 浪线：离岸等距线 × 断续门（水平拉伸噪声）= 手绘碎浪；近岸另有一道较连续的白沫线
    brk = fbm((n, n), 40, 7, stretch=(3.6, 0.5))
    gate = band(brk, S["wave_break"], S["wave_break"] + 0.14)
    for w in S["wave_lines"]:
        col = mix(col, WHITE, line_profile(d, w["d"], w["w"]) * gate * w["a"])
    foam = band(fbm((n, n), 26, 9, stretch=(3.0, 0.6)), 0.30, 0.52)
    col = mix(col, WHITE, line_profile(d, S["foam_d"], S["foam_w"]) * foam * S["foam_a"])
    # 海面微波（极低对比，避免大面积死平）
    col *= (1.0 + (fbm((n, n), 22, 11, stretch=(4.0, 1.0)) - 0.5) * 0.035)[..., None]
    # 极北海冰：纬度 × 近岸双因子，边界带噪声；冰面带裂纹
    y = (np.arange(n, dtype=np.float32) / n)[:, None]
    yn = y + (fbm((n, n), 12, 21) - 0.5) * 0.10
    polar = 1.0 - band(yn, S["ice_y_full"], S["ice_y_none"])
    # 极地海水冷灰蓝调（海冰之下 / 之外的水色也偏冷，冰缘才不显得一圈圈晕开）
    col = mix(col, hex_rgb(S["polar_tint"]), polar * S["polar_mix"])
    ice = gaussian_filter(polar * (1.0 - band(d, 6.0, S["ice_reach"])), S["ice_soft"])
    col = mix(col, hex_rgb(S["ice"]), ice)
    z = fbm((n, n), 26, 33, stretch=(2.2, 0.8)) - 0.5
    col = mix(col, hex_rgb(S["ice_crack"]), (1.0 - band(np.abs(z), 0.0, 0.016)) * ice * 0.8)
    # 海岸墨线（海侧）：紧贴岸线的暗青边，与陆侧墨线合成一道粗描边
    sea_ink = (1.0 - band(-F.sdf_land, 0.0, C["ink_sea_w"])) * C["ink_sea_a"]
    col = mix(col, hex_rgb(C["ink_sea"]), sea_ink)
    # 湖：近岸浅、中心深，一道碎浪，湖内贴岸暗边
    lk, ld = F.lake, F.lake_d
    lcol = mix(np.broadcast_to(hex_rgb(L["near"]), (n, n, 3)).copy(), hex_rgb(L["far"]), band(ld, 1.5, 12.0))
    lcol = mix(lcol, WHITE, line_profile(ld, L["wave_d"], 0.9) * gate * L["wave_a"])
    lcol = mix(lcol, hex_rgb(C["ink_sea"]), (1.0 - band(F.sdf_lake, 0.0, C["ink_sea_w"])) * C["ink_sea_a"])
    col[lk] = lcol[lk]
    del lcol
    return col


# ══════════════════════════ 陆地 ══════════════════════════

def paint_land(F, P):
    """返回 (陆地色, 中间量 dict——浮雕叠层复用)"""
    n = F.n
    B, Sh = P["bands"], P["shade"]
    R, C = P["river"], P["coast"]
    e = F.elev_land
    b = F.biome
    sdf = F.sdf_land
    mid = {}

    # 1. 群系基色（冰原群系直接走雪色）
    base = F.style_rgb("plains") * (b == PLAINS)[..., None] \
        + F.style_rgb("forest") * (b == FOREST)[..., None] \
        + F.style_rgb("desert") * (b == DESERT)[..., None]
    snow = F.style_rgb("snow")
    ice_w = (b == ICE).astype(np.float32)

    # 2. 海拔五阶色块（窄过渡 = 分层等高色带）
    fw = B["feather"]
    lo = band(e, B["lo"] - fw, B["lo"] + fw)
    hi = band(e, B["hill"] - fw, B["hill"] + fw)
    rk = band(e, B["rock"] - fw, B["rock"] + fw)
    snowline = F.style_scalar("snowline")
    sn = band(e, snowline - fw, snowline + fw)
    col = mix(base, F.style_rgb("tint"), np.full((n, n), B["low_tint"], np.float32) * (1.0 - lo))
    col = mix(col, F.style_rgb("hill"), hi * B["hill_mix"])
    col = mix(col, F.style_rgb("rock"), rk)
    col = mix(col, snow, sn)
    col = mix(col, snow, ice_w)
    del base
    col = saturate(col, P["output"]["saturation"])

    # 3. 量化光照：西北光，只在丘陵以上的陡坡施加，暗 / 中 / 亮三阶
    landf = F.land.astype(np.float32)
    gy, gx = np.gradient(gaussian_filter(e, Sh["smooth"]))
    g = np.sqrt(gx * gx + gy * gy)
    k = 0.9 / max(float(np.quantile(g[F.land], 0.985)), 1e-9)
    nx, ny = gx * k, gy * k
    hs = (-nx - ny) / np.sqrt(1.0 + nx * nx + ny * ny)
    steep = (g > float(np.quantile(g[F.land], Sh["steep_q"]))).astype(np.float32)
    upland = band(e, B["lo"] - 0.04, B["lo"] + 0.10)
    dark = gaussian_filter(((hs < Sh["dark_th"]) & (steep > 0)).astype(np.float32) * upland, 0.7)
    light = gaussian_filter(((hs > Sh["light_th"]) & (steep > 0)).astype(np.float32) * upland, 0.7)
    col *= (1.0 - dark * (1.0 - Sh["dark_mul"]))[..., None]
    col *= (1.0 + light * (Sh["light_mul"] - 1.0))[..., None]

    # 4. 等高线（山地以上才画：低地带界过密显脏）
    band_idx = ((e > B["lo"]).astype(np.int8) + (e > B["hill"]) + (e > B["rock"]) + (e > snowline))
    edges = np.zeros((n, n), bool)
    for sy, sx in ((1, 0), (0, 1)):
        # 带索引与下 / 右邻不同 = 带界（显式切片：sx / sy 为 0 时 [:-0] 是空切片）
        edges[:n - sy, :n - sx] |= band_idx[:n - sy, :n - sx] != band_idx[sy:, sx:]
    contour = gaussian_filter((edges & (band_idx >= 2)).astype(np.float32), 0.5) * landf
    # 雪地上的等高线压淡（白底上的灰线最显脏）
    contour *= (1.0 - np.maximum(sn, ice_w) * Sh["contour_fade_on_snow"])
    col *= (1.0 - contour[..., None] * P["relief"]["contour_a"])

    # 5. 源流带（河湖沿岸翠绿带 = 清源议会源流带）与火山蚀变区
    SB, V = P["source_band"], P["volcanic"]
    col = mix(col, hex_rgb(SB["color"]), F.source * SB["mix"] * (1.0 - sn * 0.6) * (1.0 - ice_w))
    v = F.volcanic
    col = mix(col, hex_rgb(V["rock"]), band(v, 0.14, 0.52) * V["rock_a"])
    col = mix(col, hex_rgb(V["rim"]), band(v, 0.50, 0.74) * (1.0 - band(v, 0.82, 0.94)))
    col = mix(col, hex_rgb(V["core"]), band(v, 0.86, 0.97))

    # 6. 海岸沙滩带（高山无滩）
    sw = (1.0 - band(sdf, C["sand_w"] * 0.3, C["sand_w"])) * (1.0 - band(e, 0.25, 0.40))
    col = mix(col, F.style_rgb("sand"), sw * C["sand_a"])

    # 7. 河网：按到出水口的测地长度分级——主干粗而亮带高光，上游细而淡
    length = F.river_len[F.river_idx]
    half = np.interp(length, R["length_knots"], R["half_knots"]).astype(np.float32)
    alpha = np.interp(length, R["length_knots"], R["alpha_knots"]).astype(np.float32)
    del length
    wa = np.clip(half + 0.5 - F.to_river, 0.0, 1.0) * alpha * landf
    # 冰雪上的河压淡：亮蓝发丝压在雪白上最刺眼
    cold = np.maximum(sn, ice_w)
    wa *= (1.0 - cold * R["pale_on_snow"])
    trunk = np.clip((half - R["trunk_half"]) / 0.6, 0.0, 1.0)
    bank = np.clip(half + R["bank_extra"] - F.to_river, 0.0, 1.0) * trunk * R["bank_a"] * landf
    sheen = np.clip(half - 0.9 - F.to_river, 0.0, 1.0) * np.clip((half - 1.5) / 0.9, 0.0, 1.0)
    col = mix(col, hex_rgb(R["bank"]), bank * (1.0 - wa))
    col = mix(col, hex_rgb(R["water"]), wa)
    col = mix(col, hex_rgb(R["main"]), sheen * wa * 0.85)

    # 8. 纸纹：云影斑（大尺度明暗，破大面积死平）+ 交叉笔触 + 细颗粒
    Pp = P["paper"]
    cx, cy = Pp["stroke_cells_x"], Pp["stroke_cells_y"]
    stroke = (fbm((n, n), cx, 43, stretch=(1.0, cy / cx))
              + fbm((n, n), cx, 44, stretch=(cy / cx, 1.0)) - 1.0)
    paper = (fbm((n, n), Pp["cloud_cells"], 41) - 0.5) * 2.0 * Pp["cloud"] \
        + stroke * Pp["stroke"] + (value_noise((n, n), 900, 45) - 0.5) * Pp["grain"]
    col *= (1.0 + paper * landf)[..., None]
    # 纸纹强度归一化到 0..1（浮雕叠层复用：各倍频幅度之和 = 满强度）
    paper_w = np.clip(np.abs(paper) / (Pp["cloud"] + 2.0 * Pp["stroke"] + Pp["grain"]), 0.0, 1.0)

    # 9. 海岸 / 湖岸墨线（陆侧，最后画压住沙滩与河口的岸带）
    ink = (1.0 - band(sdf, C["ink_land_inner"], C["ink_land_w"])) * C["ink_land_a"]
    lake_ink = (1.0 - band(-F.sdf_lake, C["ink_land_inner"], C["ink_land_w"])) * landf * C["lake_ink_a"]
    ink = np.maximum(ink, lake_ink)
    col = mix(col, hex_rgb(C["ink"]), ink)
    mid.update(dark=dark, light=light, contour=contour, paper_w=paper_w, water_a=wa,
               sheen=sheen * wa, ink=ink)
    return col, mid


def paint_relief(F, P, mid):
    """浮雕叠层：政治模式叠在不透明政权色上。海 / 湖不被政权色覆盖（透出底图），
    故只做陆地范围内的效果；各项强度见 style_params.json#relief"""
    n = F.n
    R, C, Rp = P["river"], P["coast"], P["relief"]
    L = Layer(n)
    b = F.biome
    mottle = fbm((n, n), 90, 51)
    # 纸纹（极弱）与林斑 / 沙斑（让政权色下透出"这里是林 / 是沙"）
    paper_w = mid["paper_w"] * Rp["paper_a"]
    L.over(WHITE, paper_w * 0.5)
    L.over(BLACK, paper_w)
    L.over(BLACK, (b == FOREST).astype(np.float32) * band(mottle, 0.35, 0.70) * Rp["forest_a"])
    L.over(WHITE, (b == DESERT).astype(np.float32) * band(mottle, 0.40, 0.75) * Rp["desert_a"])
    L.over(BLACK, mid["contour"] * Rp["contour_a"])
    L.over(WHITE, mid["light"] * Rp["shade_light_a"])
    L.over(BLACK, mid["dark"] * Rp["shade_dark_a"])
    # 河流（政权色盖住底图的河，这里重画）与海岸 / 湖岸墨线
    L.over(hex_rgb(R["water"]), mid["water_a"] * Rp["river_a"])
    L.over(hex_rgb(R["main"]), mid["sheen"])
    L.over(hex_rgb(C["ink"]), mid["ink"] / C["ink_land_a"] * Rp["coast_a"])
    a = L.a * F.aa
    out = np.zeros((n, n, 4), np.float32)
    out[..., :3] = L.rgb
    out[..., 3] = a
    return out


# ══════════════════════════ 元数据：各视图包 → 世界坐标 ══════════════════════════

def l2_world_origins(sm_dir):
    """L2 各地区 context 原点的世界坐标（8192 域 [x, y]）。
    L2 视图包只存 context 局部坐标，没有世界原点字段。同一座城在两处各有一份坐标：
      l3_city.json  tiles[].anchor      世界坐标 **[x, y]**（与同文件的城块多边形 [y, x] 相反）
      l2_world.json cities[].pos        context 坐标 **[y, x]**（运行时 l2_world_data.gd
                                        归一化为 Vector2(pos[1], pos[0])）
    所以 世界 x = 原点 x + pos[1]、世界 y = 原点 y + pos[0]，对包内全部城取众数（城块 label =
    settlement_city_NNN 的 NNN）。两道闸门，任一不过即报错不写脏值：
      ① 众数占比 ≥ 九成（城块 label 与城 id 错位时各城差值发散）；
      ② 独立旁证——地区质心（l3_world.json，2048 级 [x, y]）须落在推出的 context 窗口内
         （轴序写反时窗口会落到对角镜像的位置，仅靠 ① 拦不住）。"""
    with open(os.path.join(sm_dir, "l3_city.json"), encoding="utf-8") as f:
        anchor_of = {int(t["label"]): t["anchor"] for t in json.load(f)["tiles"] if "anchor" in t}
    with open(os.path.join(sm_dir, "l3_world.json"), encoding="utf-8") as f:
        centroid_of = {int(r["label"]): r["centroid"] for r in json.load(f)["regions"]}
    out = {}
    for r in range(1, 14):
        rid = "region_%03d" % r
        with open(os.path.join(sm_dir, "l2_packs", rid, "l2_world.json"), encoding="utf-8") as f:
            doc = json.load(f)
        diffs = Counter()
        for c in doc["cities"]:
            num = int(c["id"].rsplit("_", 1)[1])
            if num in anchor_of:
                ax, ay = anchor_of[num]
                diffs[(int(round(ax - c["pos"][1])), int(round(ay - c["pos"][0])))] += 1
        if not diffs:
            raise SystemExit("L2 %s 无可匹配的城锚点，算不出 context 世界原点" % rid)
        (dx, dy), n = diffs.most_common(1)[0]
        agree = n / float(sum(diffs.values()))
        if agree < 0.9:
            raise SystemExit("L2 %s context 世界原点众数占比仅 %.2f（%s）——城块 label 与城 id 错位？"
                             % (rid, agree, diffs.most_common(3)))
        cx, cy = (int(v) * 8192 // 2048 for v in centroid_of[r])
        w, h = doc["context_size"]
        if not (dx <= cx < dx + w and dy <= cy < dy + h):
            raise SystemExit("L2 %s 地区质心 (%d, %d) 落在推出的 context 窗口 (%d, %d)+(%d, %d) 之外——轴序写反？"
                             % (rid, cx, cy, dx, dy, w, h))
        out[rid] = [dx, dy]
    return out


def write_meta(out_dir, sm_dir):
    meta = {
        "_comment": "风格化底图的坐标口径：world_size = 世界边长；底图世界域 1 纹素 = world_size / 世界域边长 世界像素，"
                    "世界域外再各向外加 margin 纹素外圈（世界外海洋色，世界纹素 (i, j) = 贴图纹素 (i + margin, j + margin)）；"
                    "l2_world_origin = L2 各地区 context 原点的世界坐标 [x, y]（世界 = context + 原点）",
        "world_size": 8192,
        "margin": RING,
        "base_file": "world_style_4096.png",
        "relief_file": "world_relief_4096.png",
        "l2_world_origin": l2_world_origins(sm_dir),
    }
    with open(os.path.join(out_dir, "style_meta.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(meta, f, ensure_ascii=False, indent=2)
        f.write("\n")


def write_meta_or_warn(out_dir):
    """元数据只在 submodule 数据在位时可算（worktree 须先初始化 submodule）；缺数据不算烘焙失败"""
    sm_dir = os.path.join(REPO_ROOT, "stick-world", "config", "strategic_map")
    if os.path.isfile(os.path.join(sm_dir, "l3_city.json")):
        write_meta(out_dir, sm_dir)
        print("元数据 →", out_dir)
    else:
        print("警告：缺 config/strategic_map/l3_city.json，未写 style_meta.json", flush=True)


def save_png(arr, path):
    Image.fromarray((np.clip(arr, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)).save(path, optimize=True)


# ══════════════════════════ 外圈：世界外海洋色 ══════════════════════════

## 底图外圈的纹素数（元数据 margin 与运行时 WorldStyle.margin 同值）
RING = 1
## "离岸极远处"的离岸距离（远超 d_deep 与全部浪线 / 海冰的作用范围）
OPEN_SEA_D = 1.0e4


def ocean_ring(img, fringe):
    """img（n×n）外扩 RING 纹素：外圈取 fringe（同幅的外海色图）的对应边缘。
    地区 context 窗口越出世界域的部分沿世界边缘采样——边缘若是浅滩 / 陆地（贴边或近边的岛），
    字面边缘纹素会被拉成横贯外海的色条；外圈只放外海色，世界外即外海。"""
    n = img.shape[0]
    out = np.zeros((n + 2 * RING, n + 2 * RING) + img.shape[2:], np.float32)
    out[RING:-RING, RING:-RING] = img
    out[:RING, RING:-RING] = fringe[0]
    out[-RING:, RING:-RING] = fringe[-1]
    out[RING:-RING, :RING] = fringe[:, 0][:, None, :]
    out[RING:-RING, -RING:] = fringe[:, -1][:, None, :]
    out[:RING, :RING] = fringe[0, 0]
    out[:RING, -RING:] = fringe[0, -1]
    out[-RING:, :RING] = fringe[-1, 0]
    out[-RING:, -RING:] = fringe[-1, -1]
    return out


# ══════════════════════════ 预览 ══════════════════════════

def write_previews(F, base, relief, out_dir):
    os.makedirs(out_dir, exist_ok=True)

    def to_img(a):
        return Image.fromarray((np.clip(a, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8))

    full = to_img(base)
    full.resize((1600, 1600), Image.LANCZOS).save(os.path.join(out_dir, "preview_full.png"))
    # 浮雕叠层观感：叠在中性灰上（模拟政权色块之上）
    grey = np.full(base.shape, 0.55, np.float32)
    comp = grey * (1.0 - relief[..., 3:4]) + relief[..., :3] * relief[..., 3:4]
    comp = comp * F.aa[..., None] + base * (1.0 - F.aa[..., None])
    rel = to_img(comp)
    rel.resize((1600, 1600), Image.LANCZOS).save(os.path.join(out_dir, "preview_relief.png"))
    # 特写：各地区质心 760px 原尺寸窗
    half = 380
    with open(os.path.join(REPO_ROOT, "stick-world", "config", "strategic_map", "l3_world.json"),
              encoding="utf-8") as f:
        regions = json.load(f)["regions"]
    for r in regions:
        label = int(r["label"])
        if label not in PREVIEW_REGIONS:
            continue
        # 地区质心 = 2048 级 [x, y]（l3_world.json；运行时 l3_map_renderer 同序）
        cx, cy = (int(v) * F.n // 2048 for v in r["centroid"])
        y0, x0 = max(0, min(F.n - 2 * half, cy - half)), max(0, min(F.n - 2 * half, cx - half))
        box = (x0, y0, x0 + 2 * half, y0 + 2 * half)
        full.crop(box).save(os.path.join(out_dir, "preview_r%03d.png" % label))
        rel.crop(box).save(os.path.join(out_dir, "preview_r%03d_relief.png" % label))


# ══════════════════════════ 主流程 ══════════════════════════

def main():
    ap = argparse.ArgumentParser(description="风格化世界底图烘焙器")
    ap.add_argument("--data-root", default=DEFAULT_ROOT, help="worldgen/output 目录（只读）")
    ap.add_argument("--out", default=None, help="安装目录（默认 style_params.json#output.install_dir）")
    ap.add_argument("--preview", default=os.path.join(DEFAULT_ROOT, "style"), help="预览输出目录")
    ap.add_argument("--only", choices=("all", "preview", "install", "meta"), default="all",
                    help="meta = 只重写 style_meta.json（视图包 → 世界坐标口径）")
    args = ap.parse_args()

    t0 = time.time()
    P = load_params()
    out_dir = args.out or os.path.join(REPO_ROOT, P["output"]["install_dir"])
    if args.only == "meta":
        write_meta_or_warn(out_dir)
        return
    F = WorldFields(args.data_root, P)
    print("场就绪 %.1fs" % (time.time() - t0), flush=True)

    water = paint_water(F, P)
    land, mid = paint_land(F, P)
    aa = F.aa[..., None]
    base = water * (1.0 - aa) + land * aa
    del water, land
    relief = paint_relief(F, P, mid)
    print("着色完成 %.1fs" % (time.time() - t0), flush=True)

    if args.only in ("all", "preview"):
        write_previews(F, base, relief, args.preview)
        print("预览 →", args.preview)
    if args.only in ("all", "install"):
        os.makedirs(out_dir, exist_ok=True)
        n = F.n   # 文件名里的边长 = 世界域纹素数；图幅再各向外加 RING 纹素外圈
        save_png(ocean_ring(base, paint_water(F, P, open_sea=True)),
                 os.path.join(out_dir, "world_style_%d.png" % n))
        save_png(np.pad(relief, ((RING, RING), (RING, RING), (0, 0))),
                 os.path.join(out_dir, "world_relief_%d.png" % n))
        shutil.copyfile(os.path.join(HERE, "style_params.json"), os.path.join(out_dir, "style_params.json"))
        print("安装 →", out_dir)
    if args.only in ("all", "install", "meta"):
        write_meta_or_warn(out_dir)
    print("STYLE_BAKE_DONE %.1fs" % (time.time() - t0))


if __name__ == "__main__":
    main()
