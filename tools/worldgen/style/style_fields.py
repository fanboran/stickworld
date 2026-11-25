"""风格化底图的输入装载与场准备（style_bake 的数据层，纯 numpy/scipy/PIL，零贴图素材）。

把生成端原始数据（8192 高度场 / 掩码 / 2048 群系与地区标签）整理成统一的 4096 级场，
供 style_bake 着色。坐标约定：数组 (row=y, col=x)，左上原点，与世界像素同向；
4096 级像素 × 2 = 8192 世界坐标（l3_city.json 的 [y, x] 口径）。

输入（均在世界生成输出目录 output/ 下，gitignored，--data-root 可改）：
  fractal_heightmap_8192.npy            高度场 float32（海洋 = -0.1）
  locked/locked_continent_8192.png      大陆掩码（不含湖）
  refined_lake_mask_8192.npy             净化湖掩码（与运行时湖多边形同一代，水陆同源纪律）
  fractal_river_mask_8192.png            河流掩码
  biome_labels_2048.npy                  七群系标签（1 平原 / 2 森林 / 3 荒漠 / 4 冰原 / 5 源流 / 6 火山）
  biome_hot_zone_2048.png                炎热大陆 falloff
  regions/region_labels.npy              L2 地区标签 1..13
"""

import json
import os

import numpy as np
from PIL import Image
from scipy.ndimage import binary_dilation, distance_transform_edt, gaussian_filter
from skimage.graph import MCP_Geometric

# 群系标签（与 biome_generate.py 同编码）
OCEAN, PLAINS, FOREST, DESERT, ICE, SOURCE, VOLCANIC = range(7)
BASE_BIOMES = (PLAINS, FOREST, DESERT, ICE)

SIZE_FULL = 8192
SIZE_BIOME = 2048
N_REGIONS = 13
HERE = os.path.dirname(os.path.abspath(__file__))


def load_params():
    with open(os.path.join(HERE, "style_params.json"), encoding="utf-8") as f:
        return json.load(f)


def hex_rgb(h):
    """'#RRGGBB' → float32 RGB（0..1）"""
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], dtype=np.float32) / 255.0


def smoothstep(x, a, b):
    t = np.clip((x - a) / (b - a + 1e-9), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def down2_mean(a):
    """2× 块平均下采样（面积覆盖度 0..1，给抗锯齿边用）。
    先转 float32 再相加：bool 直接相加是逻辑或，覆盖度会恒 ≤ 0.25（曾致陆地掩码全空）"""
    a = a.astype(np.float32)
    return (a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2]) * 0.25


def resize_f(a, size, interp=Image.BILINEAR):
    """float32 单通道重采样（PIL 'F' 模式，C 实现）；size = (W, H)"""
    img = Image.fromarray(np.ascontiguousarray(a, dtype=np.float32), "F").resize(size, interp)
    return np.asarray(img, dtype=np.float32)


def value_noise(shape, cells, seed, stretch=(1.0, 1.0)):
    """值噪声（0..1）。cells = 短边基准格子数（越小越低频）；stretch=(sx, sy) 做各向异性——
    某轴格子少 = 沿该轴拉伸，用来造笔触感。双三次插值会过冲，clip 回 0..1。"""
    rng = np.random.default_rng(seed)
    cw = max(2, int(round(cells * stretch[0])))
    ch = max(2, int(round(cells * stretch[1])))
    small = (rng.random((ch + 2, cw + 2)) * 255.0).astype(np.uint8)
    img = Image.fromarray(small).resize((shape[1], shape[0]), Image.BICUBIC)
    return np.clip(np.asarray(img, dtype=np.float32) / 255.0, 0.0, 1.0)


def fbm(shape, cells, seed, octaves=3, gain=0.5, stretch=(1.0, 1.0)):
    """分形值噪声（0..1，各倍频归一）"""
    out = np.zeros(shape, np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        out += amp * value_noise(shape, cells * (2 ** o), seed + o * 1013, stretch)
        tot += amp
        amp *= gain
    return out / tot


def block_mean_k(a, k):
    """k× 块平均下采样（k 为 2 的幂；float32，不升 float64）"""
    out = a.astype(np.float32)
    while k > 1:
        out = down2_mean(out)
        k //= 2
    return out


def edge_sdf(mask8, k):
    """8192 级二值掩码的边缘有符号距离场，块平均下采样到目标边长（单位 = 目标级 px；掩码内为正）。
    2×2 块覆盖只有 5 级灰度，海岸 / 湖岸抗锯齿边会呈台阶；在 8192 级算 EDT 再平均下采样，
    得到亚像素平滑的等值线——描边线宽与抗锯齿都挂在这个场上。k = 8192 / 目标边长"""
    sdf = (distance_transform_edt(mask8).astype(np.float32)
           - distance_transform_edt(~mask8).astype(np.float32))
    return block_mean_k(sdf, k) / float(k)


def river_geo_length(river, water):
    """河网每个像元到下游出水口（河 / 水 交接处）的测地路径长度（单位 = 像素）。
    河宽九成以上是单像元线，按宽度分级没有信息量；下游长度才是"主干 / 支流"的真实语义——
    主干 = 离出水口远的长链。不可达的孤立河段（内陆河）返回 0，按最上游处理。
    cost 图只在河网内有限，MCP 只在河网 ~30 万像元内传播，秒级。"""
    starts = np.argwhere(river & binary_dilation(water, iterations=2))
    if len(starts) == 0:
        return np.zeros(river.shape, np.float32)
    cost = np.where(river, 1.0, np.inf)
    length, _ = MCP_Geometric(cost, fully_connected=True).find_costs(starts)
    length = np.asarray(length, dtype=np.float32)
    length[~np.isfinite(length)] = 0.0
    return length


def fill_nearest(mask_hole, values):
    """把 mask_hole 处的 values 用最近非洞像元的值填充（分类图专用：海洋像元继承最近陆地标签，
    这样后续高斯平滑/重采样不会把海岸带当成"无类别"稀释出脏边）"""
    _, idx = distance_transform_edt(mask_hole, return_indices=True)
    out = values.copy()
    out[mask_hole] = values[idx[0][mask_hole], idx[1][mask_hole]]
    return out


class WorldFields:
    """4096 级场集合（着色管线唯一输入）"""

    def __init__(self, root, P):
        n = int(P["output"]["size"])
        self.n = n
        self.P = P
        self._load(root)
        self._prepare()

    # ───────────── 装载 ─────────────
    def _load(self, root):
        n = self.n
        k = SIZE_FULL // n
        print("装载原始数据...", flush=True)
        elev = np.load(os.path.join(root, "fractal_heightmap_8192.npy"))
        land8 = np.array(Image.open(os.path.join(root, "locked", "locked_continent_8192.png")).convert("L")) > 127
        lake8 = np.load(os.path.join(root, "refined_lake_mask_8192.npy"))
        river8 = np.array(Image.open(os.path.join(root, "fractal_river_mask_8192.png")).convert("L")) > 127
        self.elev = block_mean_k(elev, k)
        del elev
        # 海岸 / 湖岸亚像素有符号距离场（抗锯齿与描边挂它；8192 级算完再降，掩码随即释放）
        print("  海岸 / 湖岸距离场...", flush=True)
        self.sdf_land = edge_sdf(land8, k)
        self.sdf_lake = edge_sdf(lake8, k)
        self.land_cov = block_mean_k(land8, k)
        self.lake_cov = block_mean_k(lake8, k)
        # 河流：块内任一命中保连续（细河不因降采样断线）
        self.river_any = river8.reshape(n, k, n, k).any(axis=(1, 3))
        del land8, lake8, river8
        labels = np.load(os.path.join(root, "biome_labels_2048.npy")).astype(np.uint8)
        hot = np.array(Image.open(os.path.join(root, "biome_hot_zone_2048.png")).convert("L"))
        region = np.load(os.path.join(root, "regions", "region_labels.npy")).astype(np.int32)

        self.land = self.sdf_land > 0.0
        self.lake = self.sdf_lake > 0.0
        self.sea = ~self.land & ~self.lake

        # 群系：海洋像元继承最近陆地标签 → 各群系 soft 场（高斯 = 概率域多数票，消碎斑又平滑边界）
        labels = fill_nearest(labels == OCEAN, labels)
        soft = np.stack([
            resize_f(gaussian_filter((labels == b).astype(np.float32), 1.4), (n, n))
            for b in BASE_BIOMES])
        self.biome = (np.argmax(soft, axis=0) + 1).astype(np.int8)
        del soft
        # 源流带 / 火山蚀变区：细小图斑，走"强度场"而非硬分类（soft argmax 会把它们冲掉）
        self.source = smoothstep(resize_f(gaussian_filter((labels == SOURCE).astype(np.float32), 0.7), (n, n)), 0.22, 0.60)
        self.volcanic = smoothstep(resize_f(gaussian_filter((labels == VOLCANIC).astype(np.float32), 0.9), (n, n)), 0.18, 0.55)
        self.hot = resize_f(hot, (n, n)) / 255.0

        # 地区：海洋像元继承最近陆地地区 → soft 权重（1/4 边长足够：风格只做低频色调混合）
        region = fill_nearest(region == 0, region)
        m = n // 4
        ws = [resize_f(gaussian_filter((region == r).astype(np.float32), 5.0), (m, m)) for r in range(1, N_REGIONS + 1)]
        self.region_w = np.stack(ws)
        self.region_w /= self.region_w.sum(axis=0, keepdims=True) + 1e-6
        self.region_m = m

    # ───────────── 派生场 ─────────────
    def _prepare(self):
        # 健全性守门：掩码/标签一旦错位或读空，着色结果就是整幅错图且无报错——这里直接拦下
        checks = (
            ("陆地占比异常", 0.15 < float(self.land.mean()) < 0.70),
            ("湖泊为空", int(self.lake.sum()) > 1000),
            ("群系标签越界", int(self.biome.min()) >= 1 and int(self.biome.max()) <= 4),
            ("地区权重未归一", bool(np.isfinite(self.region_w).all())),
            ("河流为空", int(self.river_any.sum()) > 1000),
        )
        bad = [name for name, ok in checks if not ok]
        if bad:
            raise SystemExit("style_fields 输入守门失败: " + "; ".join(bad)
                             + "（陆地 %.3f / 湖 %d / 河 %d）" % (float(self.land.mean()), int(self.lake.sum()), int(self.river_any.sum())))
        print("派生场...", flush=True)
        # 陆地抗锯齿覆盖（海岸等值线亚像素平滑）
        self.aa = smoothstep(self.sdf_land, -0.5, 0.5)
        # 陆地内到水（海/湖）的距离：沙滩带
        self.coast_d = distance_transform_edt(self.land).astype(np.float32)
        # 海洋到陆地/湖的距离：分层色带 / 浪线
        self.sea_d = distance_transform_edt(self.sea).astype(np.float32)
        # 湖内到岸距离：湖水分层
        self.lake_d = distance_transform_edt(self.lake).astype(np.float32)
        # 全图到河的距离 + 最近河像元下标（河宽分级沿最近河段取值，河岸两侧对称）
        self.to_river, river_idx = distance_transform_edt(~self.river_any, return_indices=True)
        self.to_river = self.to_river.astype(np.float32)
        self.river_idx = (river_idx[0].astype(np.int32), river_idx[1].astype(np.int32))
        del river_idx
        # 河网到下游出水口的测地长度（主干 / 支流分级依据）
        print("  河网测地长度...", flush=True)
        self.river_len = river_geo_length(self.river_any, ~self.land | self.lake)
        # 高度场：海洋像元继承最近陆地高度（山地滤波/光照不在海陆跳变处出假边）
        elev = fill_nearest(~self.land, self.elev)
        self.elev_land = gaussian_filter(elev, 2.0)
        del elev

    # ───────────── 风格场 ─────────────
    def style_of_region(self, r):
        return self.P["styles"][self.P["region_style"][str(r)]]

    def style_rgb(self, key):
        """风格色场 (n, n, 3)：各地区风格的 key 色，按地区 soft 权重混合后上采样——
        地区间色调连续过渡，不出硬边色线"""
        m = self.region_m
        out = np.zeros((m, m, 3), np.float32)
        for i, r in enumerate(range(1, N_REGIONS + 1)):
            out += self.region_w[i][..., None] * hex_rgb(self.style_of_region(r)[key])
        return np.stack([resize_f(out[..., c], (self.n, self.n)) for c in range(3)], axis=-1)

    def style_scalar(self, key):
        m = self.region_m
        out = np.zeros((m, m), np.float32)
        for i, r in enumerate(range(1, N_REGIONS + 1)):
            out += self.region_w[i] * float(self.style_of_region(r)[key])
        return resize_f(out, (self.n, self.n))
