# -*- coding: utf-8 -*-
"""masonry_bake（砖石 PBR 贴图烘焙）的输出校验：纯 Python（标准库 + 有则用的 numpy），不进 Blender。

覆盖 PB-11m「做什么」第 1、5 条对 bake.js 的要求：
1. 确定性——连烘两次逐字节相同；`--size` 不是 2 的幂要报错退出；
2. 四边无缝——环回边（末列→首列、末行→首行）的不连续量不大于图内最陡的一对相邻列 / 行，
   且不比图内典型（中位）的相邻列对更陡；图顶 / 图底恰好压在一条层缝上，所以「顶行对底行」
   只要求和图内的层缝行对同级。另设错位对照（把边缘那一列 / 行错开几种距离再比）：必须明显更大，
   证明这条用例有牙；
3. 解码出来是二维图像（行间、列间都有变化）——防 PNG 编码把每行写成同一行的回归
   （bake.js 第一版的 Up 滤波就踩过：prev 与 cur 共用缓冲，整张图只剩第一行）；
4. 管线实际读的 out/ 贴图（1024²）：存在、尺寸 1024、材质 A 的 albedo 中心像素是米黄、B 是蓝灰；
5. materials.py 里的贴图前缀与生成器 DEFAULT_MATS 的 filePrefix 一致（两处各写了一遍，谁改了都报红）；
6. （可选）pbr_stone.js 的正文与样例 HTML 逐字一致——环境变量 PBR_SAMPLE_HTML 指到样例 HTML 才跑。

无缝用例跑在 out/ 的 1024 贴图上而不是小尺寸试烘上：生成器的缝宽 / 咬缺 / 圆角都是按像素定的，
缩到 128 时层缝比石块还宽、边上一圈的环绕位移只剩不到一个像素，量出来的比值不说明问题。
out/ 是 gitignored 的可再生产物：没烘过就跳过第 2、4 条并提示先跑 bake.js。
烘焙类用例需要本机有 node；没有 node 的机器跳过。

跑法：python -m unittest discover -s tools/blender_buildings/tests
"""

import hashlib
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib

try:
    import numpy as _np          # 只用来加速：没有也能跑，只是 1024² 的贴图读得慢
except ImportError:              # pragma: no cover
    _np = None

HERE = os.path.dirname(os.path.abspath(__file__))
PIPE = os.path.dirname(HERE)                              # tools/blender_buildings
BAKE_DIR = os.path.join(PIPE, "masonry_bake")
BAKE_JS = os.path.join(BAKE_DIR, "bake.js")
EXTRACT_PY = os.path.join(BAKE_DIR, "extract.py")
STONE_JS = os.path.join(BAKE_DIR, "pbr_stone.js")
HAND_STONE_PY = os.path.join(BAKE_DIR, "hand_stone.py")
OUT_DIR = os.path.join(BAKE_DIR, "out")
MATERIALS_PY = os.path.join(PIPE, "materials.py")

CHANNELS = ("albedo", "normal", "height", "roughness", "ao")
PREFIXES = ("limestone_A", "bluestone_B")              # = DEFAULT_MATS[*].filePrefix（下面有用例核对）
#: 错位对照错开的像素数（几种都量，取最大）
CONTROL_SHIFTS = (2, 3, 5, 7)


# ------------------------------------------------------------------ PNG 解码（标准库）
def read_png(path):
    """8 位真彩 / 带 alpha、不隔行的 PNG → (宽, 高, 每像素字节数, 行字节表)。行 0 在图顶。

    自己解码而不引 Pillow：这条校验要能在只有标准库的机器上跑，而且要独立于 bake.js 的编码器
    （编码器写错了，这里读出来的就是错的——用同一个库写、同一个库读，错不了才怪）。
    IHDR / IDAT 长度 / 滤波器号有一处不合规范都直接抛。"""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("%s 不是 PNG（签名不对）" % path)
    pos, idat, ihdr = 8, [], None
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            ihdr = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
    if ihdr is None or not idat:
        raise ValueError("%s 缺 IHDR / IDAT" % path)
    w, h, depth, ctype, _comp, filt, lace = ihdr
    if depth != 8 or ctype not in (2, 6) or filt != 0 or lace != 0:
        raise ValueError("%s 不是 8 位真彩 / 带 alpha、不隔行的 PNG：%r" % (path, ihdr))
    bpp = 3 if ctype == 2 else 4
    raw = zlib.decompress(b"".join(idat))
    stride = w * bpp
    if len(raw) != (stride + 1) * h:
        raise ValueError("%s 的像素数据长度 %d ≠ (stride+1)×h" % (path, len(raw)))
    return w, h, bpp, _unfilter(raw, stride, h, bpp, path)


def _unfilter(raw, stride, h, bpp, path):
    """IDAT 解压后的字节 → 逐行还原（滤波器 0 None / 1 Sub / 2 Up / 3 Average / 4 Paeth）。"""
    rows, prev, pos = [], bytes(stride), 0
    for y in range(h):
        ft = raw[pos]
        line = bytearray(raw[pos + 1:pos + 1 + stride])
        pos += 1 + stride
        if ft == 0:
            pass
        elif ft == 1:                                   # Sub：本字节 + 左边同通道字节
            if _np is not None:
                px = _np.frombuffer(bytes(line), dtype=_np.uint8).reshape(-1, bpp)
                line = bytearray((_np.cumsum(px, axis=0, dtype=_np.int64) % 256)
                                 .astype(_np.uint8).reshape(-1).tobytes())
            else:
                for i in range(bpp, stride):
                    line[i] = (line[i] + line[i - bpp]) & 255
        elif ft == 2:                                   # Up：本字节 + 上一行同位字节
            if _np is not None:
                line = bytearray((_np.frombuffer(bytes(line), dtype=_np.uint8)
                                  + _np.frombuffer(prev, dtype=_np.uint8)).tobytes())
            else:
                for i in range(stride):
                    line[i] = (line[i] + prev[i]) & 255
        elif ft == 3:                                   # Average：本字节 + floor((左 + 上) / 2)
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 255
        elif ft == 4:                                   # Paeth
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if (pa <= pb and pa <= pc) else (b if pb <= pc else c))) & 255
        else:
            raise ValueError("%s 第 %d 行的滤波器号 %d 不合法" % (path, y, ft))
        rows.append(bytes(line))
        prev = rows[-1]
    return rows


# ------------------------------------------------------------------ 差值度量（numpy 在就用向量化）
def _diff(a, b):
    """两个等长字节串的平均绝对差。"""
    if _np is not None:
        x = _np.frombuffer(a, dtype=_np.uint8).astype(_np.int16)
        y = _np.frombuffer(b, dtype=_np.uint8).astype(_np.int16)
        return float(_np.abs(x - y).mean())
    return sum(abs(x - y) for x, y in zip(a, b)) / float(len(a))


def _neighbour_diffs(seq):
    """seq 相邻两项的平均绝对差（长度 = len(seq) - 1）。"""
    if _np is not None:
        a = _np.frombuffer(b"".join(seq), dtype=_np.uint8).reshape(len(seq), -1).astype(_np.int16)
        return [float(v) for v in _np.abs(a[1:] - a[:-1]).mean(axis=1)]
    return [_diff(x, y) for x, y in zip(seq, seq[1:])]


def _columns(rows, w, h, bpp):
    """行字节表 → 列字节表（每列 = 自上而下 h 个像素）。"""
    if _np is not None:
        a = _np.frombuffer(b"".join(rows), dtype=_np.uint8).reshape(h, w, bpp)
        data = a.transpose(1, 0, 2).reshape(w, h * bpp).tobytes()
        return [data[i * h * bpp:(i + 1) * h * bpp] for i in range(w)]
    return [b"".join(rows[y][x * bpp:(x + 1) * bpp] for y in range(h)) for x in range(w)]


def _roll(seq, k_px, bpp):
    """字节串循环错开 k_px 个像素。"""
    k = (k_px * bpp) % len(seq)
    return seq[k:] + seq[:k]


def seam_metrics(path):
    """读一张 PNG 量它的环回边（见 image_metrics）。"""
    w, h, bpp, rows = read_png(path)
    return image_metrics(w, h, bpp, rows)


def image_metrics(w, h, bpp, rows):
    """环回边的不连续量 vs 图内相邻行 / 列的不连续量（都是逐字节平均绝对差）。"""
    cols = _columns(rows, w, h, bpp)
    col_pairs, row_pairs = _neighbour_diffs(cols), _neighbour_diffs(rows)
    return dict(
        col_wrap=_diff(cols[-1], cols[0]),
        col_inner_max=max(col_pairs),
        col_inner_mid=sorted(col_pairs)[len(col_pairs) // 2],
        col_ctrl=max(_diff(cols[-1], _roll(cols[0], h * k // 8, bpp)) for k in CONTROL_SHIFTS),
        row_wrap=_diff(rows[0], rows[-1]),
        row_inner_max=max(row_pairs),
        row_ctrl=max(_diff(rows[0], _roll(rows[-1], w * k // 8, bpp)) for k in CONTROL_SHIFTS),
        dx=sum(col_pairs) / len(col_pairs),
        dy=sum(row_pairs) / len(row_pairs),
    )


def _file_sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def _bake(size, out):
    """跑一次 bake.js 到 out；返回 stdout。node 缺席 / 退出码非 0 都抛。"""
    exe = shutil.which("node")
    if exe is None:
        raise unittest.SkipTest("本机没有 node：bake.js 的烘焙类用例跳过")
    p = subprocess.run([exe, BAKE_JS, "--size", str(size), "--out", out],
                       capture_output=True, text=True, timeout=600)
    if p.returncode != 0:
        raise RuntimeError("bake.js 退出码 %d：\n%s\n%s" % (p.returncode, p.stdout, p.stderr))
    return p.stdout


def _names():
    return ["%s_%s.png" % (pre, ch) for pre in PREFIXES for ch in CHANNELS]


def _assert_seamless(case, name, m):
    """四边无缝的判据（见模块头注第 2 条）；m 是 image_metrics 的结果。"""
    case.assertLessEqual(m["col_wrap"], m["col_inner_max"] + 1e-9, "%s 末列→首列比图内最陡的列对还陡" % name)
    case.assertLessEqual(m["col_wrap"], 2.0 * m["col_inner_mid"] + 0.25,
                         "%s 末列→首列（%.2f）比图内典型的列对（中位 %.2f）陡一倍以上"
                         % (name, m["col_wrap"], m["col_inner_mid"]))
    case.assertGreaterEqual(m["col_ctrl"], 5.0 * max(m["col_wrap"], 0.5),
                            "%s 列错位对照（%.2f）没比环回边（%.2f）大出量级——这条用例没牙"
                            % (name, m["col_ctrl"], m["col_wrap"]))
    case.assertLessEqual(m["row_wrap"], m["row_inner_max"] + 1e-9, "%s 末行→首行比图内最陡的行对还陡" % name)
    if m["row_wrap"] >= 1.0:          # 边缘行近乎纯色（AO 的层缝带）时错位对照没有意义
        case.assertGreater(m["row_ctrl"], 1.15 * m["row_wrap"],
                           "%s 行错位对照（%.2f）没比环回边（%.2f）大出量级——这条用例没牙"
                           % (name, m["row_ctrl"], m["row_wrap"]))


# ------------------------------------------------------------------ 用例
@unittest.skipIf(shutil.which("node") is None, "本机没有 node：烘焙类用例跳过")
class BakeTests(unittest.TestCase):
    """小尺寸（128²）试烘：确定性、文件齐、PNG 合规范、解得开、二维结构、参数校验。"""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp(prefix="masonry_bake_")
        cls.a = os.path.join(cls.tmp, "a")
        cls.b = os.path.join(cls.tmp, "b")
        _bake(128, cls.a)
        _bake(128, cls.b)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_deterministic_bytes(self):
        """同一 seed 连烘两次逐字节相同。"""
        names = sorted(os.listdir(self.a))
        self.assertEqual(names, sorted(_names()), "产物文件名 = <filePrefix>_<channel>.png × 10")
        self.assertEqual(names, sorted(os.listdir(self.b)))
        for n in names:
            self.assertEqual(_file_sha(os.path.join(self.a, n)), _file_sha(os.path.join(self.b, n)), n)

    def test_png_decodes_to_2d_image(self):
        """每张都按规范解得开、尺寸对；行间与列间都有变化（防「每行都写成同一行」的编码回归）。"""
        for n in _names():
            w, h, bpp, rows = read_png(os.path.join(self.a, n))
            self.assertEqual((w, h), (128, 128), n)
            self.assertEqual(bpp, 3, "%s 应为不带 alpha 的真彩（bake.js 把 alpha 写成全不透明后丢掉）" % n)
            self.assertTrue(any(r != rows[0] for r in rows[1:]), "%s 每一行都一样" % n)
            m = seam_metrics(os.path.join(self.a, n))
            self.assertTrue(0.25 * m["dx"] <= m["dy"] <= 4.0 * m["dx"],
                            "%s 行间变化 / 列间变化 = %.2f（二维图像应在 0.25~4 之间）" % (n, m["dy"] / m["dx"]))

    def test_size_must_be_power_of_two(self):
        """--size 不是 2 的幂：报错退出（生成器的环绕采样靠 size-1 当掩码）。"""
        exe = shutil.which("node")
        out = os.path.join(self.tmp, "bad")
        p = subprocess.run([exe, BAKE_JS, "--size", "100", "--out", out],
                           capture_output=True, text=True, timeout=120)
        self.assertEqual(p.returncode, 1)
        self.assertIn("2 的幂", p.stderr)


class PipelineTexturesTests(unittest.TestCase):
    """管线实际读的 out/（1024²）：存在、尺寸、无缝、中心像素色相。没烘过就跳过。"""

    def _path(self, name):
        p = os.path.join(OUT_DIR, name)
        if not os.path.isfile(p):
            self.skipTest("out/ 没有 %s——先跑 node tools/blender_buildings/masonry_bake/bake.js" % name)
        return p

    def test_ten_textures_exist_at_1024(self):
        """十张都在、都是 1024×1024。"""
        for n in _names():
            w, h, _bpp, _rows = read_png(self._path(n))
            self.assertEqual((w, h), (1024, 1024), n)

    def test_seamless(self):
        """十张都四边无缝（判据见 _assert_seamless）。"""
        for n in _names():
            _assert_seamless(self, n, seam_metrics(self._path(n)))

    def test_detector_catches_a_broken_seam(self):
        """这条用例有牙：把末列 / 末行换成图中间的一列 / 一行（环回边就此断开），判据必须报红。"""
        w, h, bpp, rows = read_png(self._path("limestone_A_albedo.png"))
        cols = _columns(rows, w, h, bpp)
        cols = cols[:-1] + [cols[w // 3]]                      # 末列换成图中间的一列
        patched = [b"".join(cols[x][y * bpp:(y + 1) * bpp] for x in range(w)) for y in range(h)]
        with self.assertRaises(AssertionError):
            _assert_seamless(self, "断开的竖缝", image_metrics(w, h, bpp, patched))
        with self.assertRaises(AssertionError):
            _assert_seamless(self, "断开的横缝", image_metrics(w, h, bpp, rows[:-1] + [rows[h // 3]]))

    def _center_rgb(self, name):
        w, h, bpp, rows = read_png(self._path(name))
        cx, cy = w // 2, h // 2
        patch = sorted(tuple(rows[y][x * bpp:x * bpp + 3]) for y in range(cy - 2, cy + 3)
                       for x in range(cx - 2, cx + 3))
        return patch[len(patch) // 2]                     # 5×5 的中位（抗一个像素的噪点）

    def test_limestone_center_is_beige(self):
        """材质 A 的 albedo 中心像素是米黄（R > G > B，R 比 B 高 30 以上）。"""
        r, g, b = self._center_rgb("limestone_A_albedo.png")
        self.assertGreater(r, 170)
        self.assertGreater(g, b)
        self.assertGreater(r - b, 30, (r, g, b))

    def test_bluestone_center_is_blue_grey(self):
        """材质 B 的 albedo 中心像素是蓝灰（B > G > R，B 比 R 高 20 以上）。"""
        r, g, b = self._center_rgb("bluestone_B_albedo.png")
        self.assertGreater(b, 110)
        self.assertGreater(b, g)
        self.assertGreater(b - r, 20, (r, g, b))


class HandStoneTests(unittest.TestCase):
    """手绘乱石生成器（`hand_stone.py`）的量化口径：尺寸 / 层缝位置 / 明度差 / 确定性。"""

    @classmethod
    def setUpClass(cls):
        try:
            from PIL import Image  # noqa: F401
            if BAKE_DIR not in sys.path:
                sys.path.insert(0, BAKE_DIR)
            import hand_stone as hs
        except ImportError as e:                       # pragma: no cover
            raise unittest.SkipTest("没有 Pillow / numpy，跳过手绘贴图用例（%s）" % e)
        cls.hs = hs
        cls.tmp = tempfile.mkdtemp(prefix="handstone_")
        cls._old = hs.OUT
        hs.OUT = cls.tmp
        os.makedirs(cls.tmp, exist_ok=True)

    @classmethod
    def tearDownClass(cls):
        if hasattr(cls, "hs"):
            cls.hs.OUT = cls._old
            shutil.rmtree(cls.tmp, ignore_errors=True)

    def _img(self, name):
        from PIL import Image
        return Image.open(os.path.join(self.tmp, name)).convert("RGB")

    def test_size_and_rows(self):
        """宽度档 × 300 px/m 宽；纵向 2.45 m → 735 px；5 层 / 9 层。"""
        self.hs.build("limestone", 7)
        self.hs.build("bluestone", 7)
        self.assertEqual(self._img("limestone_w7_albedo.png").size, (2100, 735))
        self.assertEqual(self._img("bluestone_w7_albedo.png").size, (2100, 735))

    def test_row_joints_at_uniform_boundaries(self):
        """层缝落在 k·H/rows：缝行是暗的、层中是亮的——`course_fit` 按 49 cm 整数层拟合的前提。"""
        self.hs.build("limestone", 7)
        im = self._img("limestone_w7_albedo.png")
        px = im.load()
        W, H = im.size
        rows = self.hs.MATS["limestone"]["rows"]
        for k in range(1, rows):
            y = int(round(H * k / float(rows)))
            seam = [sum(px[x, y]) for x in range(0, W, 7)]
            seam.sort()
            self.assertLess(seam[len(seam) // 2], 260,
                            "第 %d 条层缝（y=%d）不是暗缝" % (k, y))
        # 每条缝的中点（层中）必须亮：取第一层 1/4 高度处
        for k in range(rows):
            y = int(round(H * (k + 0.5) / float(rows)))
            face = [sum(px[x, y]) for x in range(0, W, 7)]
            face.sort()
            self.assertGreater(face[len(face) // 2], 380,
                               "第 %d 层中（y=%d）没有被石头填充" % (k + 1, y))

    def test_u_edges_are_joints(self):
        """贴图左右边界是半条石缝：两列都暗，块与块相接时合成一条整缝。"""
        self.hs.build("limestone", 7)
        im = self._img("limestone_w7_albedo.png")
        px = im.load()
        W, H = im.size
        for x in (0, W - 1):
            col = [sum(px[x, y]) for y in range(0, H, 5)]
            col.sort()
            self.assertLess(col[len(col) // 2], 300, "边界列 x=%d 不是石缝" % x)

    def test_luminance_spread(self):
        """逐石明度差：石面 p5~p95 的明度差 ≥ 0.12（手绘平涂口径，浅米黄不压黑）。"""
        self.hs.build("limestone", 7)
        im = self._img("limestone_w7_albedo.png")
        if _np is None:
            self.skipTest("没有 numpy")
        a = _np.asarray(im, dtype=float) / 255.0
        lum = 0.2126 * a[:, :, 0] + 0.7152 * a[:, :, 1] + 0.0722 * a[:, :, 2]
        m = lum > 0.30
        spread = float(_np.percentile(lum[m], 95) - _np.percentile(lum[m], 5))
        self.assertGreaterEqual(spread, 0.12, "石面明度差 %.3f < 0.12" % spread)

    def test_ao_is_dark_in_joints_not_on_faces(self):
        """AO 方向：缝暗、石面亮（反过来会把缝提亮、整墙压灰）。"""
        self.hs.build("limestone", 7)
        im = self._img("limestone_w7_albedo.png")
        ao = self._img("limestone_w7_ao.png").convert("L")
        px, ap = im.load(), ao.load()
        W, H = im.size
        rows = self.hs.MATS["limestone"]["rows"]
        seam_ao, face_ao = [], []
        for k in range(1, rows):
            y = int(round(H * k / float(rows)))
            for x in range(0, W, 11):
                if sum(px[x, y]) < 260:                 # 只取确实是缝的像素
                    seam_ao.append(ap[x, y])
        for k in range(rows):
            y = int(round(H * (k + 0.5) / float(rows)))
            for x in range(0, W, 11):
                if sum(px[x, y]) > 380:
                    face_ao.append(ap[x, y])
        self.assertTrue(seam_ao and face_ao)
        self.assertLess(sum(seam_ao) / float(len(seam_ao)),
                        sum(face_ao) / float(len(face_ao)) - 40)

    def test_deterministic_bytes(self):
        """同 key / 同宽档连烘两次逐字节相同（种子确定，无进程随机）。"""
        def _read(p):
            with open(p, "rb") as f:
                return f.read()
        self.hs.build("limestone", 7)
        a = _read(os.path.join(self.tmp, "limestone_w7_albedo.png"))
        b = _read(os.path.join(self.tmp, "limestone_w7_ao.png"))
        self.hs.build("limestone", 7)
        self.assertEqual(a, _read(os.path.join(self.tmp, "limestone_w7_albedo.png")))
        self.assertEqual(b, _read(os.path.join(self.tmp, "limestone_w7_ao.png")))


class GeneratorSourceTests(unittest.TestCase):
    """pbr_stone.js 是从样例 HTML 逐字抽出的：不许被手改；materials.py 的贴图前缀与它对得上。"""

    def test_prefixes_match_generator(self):
        """乱石族贴图已换手绘平涂（hand_stone.py）：materials 的块宽档表 = 生成器的 WIDTH_CLASSES。
        pbr_stone.js 仅作样例留档（逐字核对由 test_verbatim_against_sample_html 守着）。"""
        with open(HAND_STONE_PY, "r", encoding="utf-8") as f:
            gen = f.read()
        with open(MATERIALS_PY, "r", encoding="utf-8") as f:
            py = f.read()

        def classes(text, var):
            m = re.search(var + r"\s*=\s*\(([^)]*)\)", text)
            self.assertIsNotNone(m, var)
            return [int(x) for x in re.findall(r"\d+", m.group(1))]

        self.assertEqual(classes(py, "MASONRY_WIDTH_CLASSES"),
                         classes(gen, "WIDTH_CLASSES"),
                         "materials.py 的块宽档表与 hand_stone.py 的 WIDTH_CLASSES 不一致")
        self.assertIn("for _cls in MASONRY_WIDTH_CLASSES", py)

    def test_generator_exports_engine(self):
        with open(STONE_JS, "r", encoding="utf-8") as f:
            js = f.read()
        for name in ("generateStonePBR", "buildHorizontalAshlarLayout", "DEFAULT_MATS",
                     "buildPeriodic4DField", "tileNoise2D"):
            self.assertIn(name, js)

    def test_verbatim_against_sample_html(self):
        """样例 HTML 在本机（环境变量 PBR_SAMPLE_HTML 指路）时，正文逐字一致（extract.py --check）。"""
        html = os.environ.get("PBR_SAMPLE_HTML")
        if not html or not os.path.isfile(html):
            self.skipTest("没设 PBR_SAMPLE_HTML（样例 HTML 的路径）：逐字核对跳过")
        p = subprocess.run([sys.executable, EXTRACT_PY, html, "--check"],
                           capture_output=True, text=True, timeout=120)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)


if __name__ == "__main__":
    unittest.main()
