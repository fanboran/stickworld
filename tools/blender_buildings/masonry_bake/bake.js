#!/usr/bin/env node
// -*- coding: utf-8 -*-
/**
 * bake.js —— 砖石 PBR 贴图烘焙入口（Node，零依赖）。
 *
 * 用同目录 `pbr_stone.js`（从创始人给的材质样例逐字抽出的生成器）烘出材质 A / B 的五通道贴图，
 * 给 `materials.py` 的贴图材质 `limestone` / `bluestone` 用。算法、参数、调色板全在生成器里，
 * 这里只做三件事：给生成器垫一个最小的 canvas、把像素写成 PNG、按命令行落盘。
 *
 * 用法（仓库根下执行）：
 *   node tools/blender_buildings/masonry_bake/bake.js                      # 1024²，两种材质，全套
 *   node tools/blender_buildings/masonry_bake/bake.js --size 512 --only A   # 只要材质 A
 *   node tools/blender_buildings/masonry_bake/bake.js --out <目录>
 *
 * 产物：<out>/<filePrefix>_<channel>.png（filePrefix 取 DEFAULT_MATS：limestone_A / bluestone_B）
 *   limestone_A_{albedo,normal,height,roughness,ao}.png、bluestone_B_{…}.png，共 10 张。
 *   缺省输出到本目录的 out/（gitignored——贴图可再生，不入库；新克隆先跑一遍本脚本再烘卡）。
 *
 * 确定性：生成器是纯函数（种子在 DEFAULT_MATS 里），PNG 编码的每一步也都是确定的——同一台机器、
 *   同一 Node 版本连烘两次逐字节相同（单测 tests/test_masonry_bake.py 钉着这条）。
 *
 * 坐标：像素行 0 = 图顶 = v≈1，与 Blender / Three.js 的 Image Texture 读法一致（V 向上）；
 *   albedo 是 sRGB，其余四张是线性数据（Non-Color）。
 *
 * --size 必须是 2 的幂：生成器的环绕采样（法线差分、AO 邻域）用 `size - 1` 当掩码，非 2 的幂
 *   会在图边出硬缝。
 */
'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const CHANNELS = ['albedo', 'normal', 'height', 'roughness', 'ao'];
const DEFAULT_SIZE = 1024;

// ------------------------------------------------------------------ canvas 垫片
/**
 * 给 `document.createElement('canvas')` 垫一个刚好够生成器用的假 canvas。
 * 生成器只走四步：设 width / height、getContext('2d')、createImageData(w, h)、putImageData(img, 0, 0)。
 * `putImageData` 按 Canvas 规范整幅拷到 (dx, dy)（没有脏矩形就是全图），像素从画布的
 * `_pixels`（Uint8ClampedArray，行 0 在上）读回。
 */
function shimDocument() {
  globalThis.document = {
    createElement(tag) {
      if (tag !== 'canvas') {
        throw new Error('bake.js 的垫片只会造 canvas，收到 <' + tag + '>');
      }
      const canvas = { width: 0, height: 0, _pixels: null };
      canvas.getContext = (kind) => {
        if (kind !== '2d') return null;
        return {
          createImageData(w, h) {
            return { width: w, height: h, data: new Uint8ClampedArray(w * h * 4) };
          },
          putImageData(img, dx = 0, dy = 0) {
            const n = canvas.width * canvas.height * 4;
            if (canvas._pixels === null || canvas._pixels.length !== n) {
              canvas._pixels = new Uint8ClampedArray(n);
            }
            const rowBytes = img.width * 4;
            for (let y = 0; y < img.height; y++) {
              const ty = y + dy;
              if (ty < 0 || ty >= canvas.height) continue;
              canvas._pixels.set(img.data.subarray(y * rowBytes, (y + 1) * rowBytes),
                (ty * canvas.width + dx) * 4);
            }
          },
        };
      };
      return canvas;
    },
  };
}

// ------------------------------------------------------------------ PNG 编码
// PNG = 签名 + IHDR + IDAT(zlib) + IEND；每块 = 长度 + 类型 + 数据 + CRC32。
// 不引第三方库：十来行 CRC 表 + zlib.deflateSync 就够，编码结果只由像素决定。

const CRC_TABLE = (() => {
  const t = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    t[n] = c;
  }
  return t;
})();

function crc32(buf) {
  let c = -1;
  for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xFF] ^ (c >>> 8);
  return (c ^ -1) >>> 0;
}

function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body), 0);
  return Buffer.concat([len, body, crc]);
}

/** 逐行字节和（按有符号绝对值）；给滤波器择优用——和最小的那行最省字节。 */
function rowCost(row) {
  let s = 0;
  for (let i = 0; i < row.length; i++) {
    const v = row[i];
    s += (v < 128) ? v : (256 - v);
  }
  return s;
}

/**
 * RGBA（行 0 在上）→ PNG（8 位真彩）。alpha 全 255 就写 RGB（省四分之一字节），否则写 RGBA。
 * 滤波器逐行在 None / Sub / Up 里择优：石面这种整块同色的行用 Sub 最省，噪点多的行用 None——
 * 三个候选都算一遍字节和取最小，结果只由像素决定。
 */
function encodePNG(width, height, rgba) {
  let opaque = true;
  for (let i = 3; i < rgba.length; i += 4) {
    if (rgba[i] !== 255) { opaque = false; break; }
  }
  const bpp = opaque ? 3 : 4;
  const stride = width * bpp;
  const raw = Buffer.alloc((stride + 1) * height);
  const cur = Buffer.alloc(stride);
  const prev = Buffer.alloc(stride);                   // 上一行（第一行的「上一行」按规范全 0）
  const cand = Buffer.alloc(stride);
  for (let y = 0; y < height; y++) {
    if (opaque) {
      for (let x = 0; x < width; x++) {
        cur[x * 3] = rgba[(y * width + x) * 4];
        cur[x * 3 + 1] = rgba[(y * width + x) * 4 + 1];
        cur[x * 3 + 2] = rgba[(y * width + x) * 4 + 2];
      }
    } else {
      cur.set(rgba.subarray(y * stride, (y + 1) * stride));
    }
    let best = 0, bestCost = rowCost(cur), bestRow = null;
    for (const type of [1, 2]) {                       // 1 = Sub（减左邻），2 = Up（减上行）
      for (let i = 0; i < stride; i++) {
        const left = (i >= bpp) ? cur[i - bpp] : 0;
        cand[i] = (cur[i] - (type === 1 ? left : prev[i])) & 0xFF;
      }
      const cost = rowCost(cand);
      if (cost < bestCost) { bestCost = cost; best = type; bestRow = Buffer.from(cand); }
    }
    const out = raw.subarray(y * (stride + 1), (y + 1) * (stride + 1));
    out[0] = best;
    if (bestRow) out.set(bestRow, 1); else out.set(cur, 1);
    prev.set(cur);                                     // 单独一块缓冲：不能写 prev = cur（下一行会原地改掉它）
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;                                         // 位深
  ihdr[9] = opaque ? 2 : 6;                            // 颜色类型：2 = RGB，6 = RGBA
  ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;            // 压缩 / 滤波 / 隔行：都是标准值
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// ------------------------------------------------------------------ 命令行与主流程
function parseArgs(argv) {
  const opt = { size: DEFAULT_SIZE, out: path.join(__dirname, 'out'), only: null };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--size' || a === '--out' || a === '--only') {
      if (i + 1 >= argv.length) throw new Error(a + ' 后面要跟一个值');
      const v = argv[++i];
      if (a === '--size') opt.size = Number(v);
      else if (a === '--out') opt.out = path.resolve(v);
      else opt.only = v.split(',').map((s) => s.trim()).filter(Boolean);
    } else if (a === '-h' || a === '--help') {
      opt.help = true;
    } else {
      throw new Error('不认识的参数：' + a + '（可用：--size <2 的幂> --out <目录> --only A,B）');
    }
  }
  return opt;
}

function main() {
  const opt = parseArgs(process.argv.slice(2));
  if (opt.help) {
    console.log('用法：node bake.js [--size 1024] [--out <目录>] [--only A,B]');
    return 0;
  }
  const size = opt.size;
  if (!Number.isInteger(size) || size < 32 || size > 4096 || (size & (size - 1)) !== 0) {
    throw new Error('--size 必须是 32~4096 之间 2 的幂，收到 ' + size);
  }
  shimDocument();                                      // 生成器运行时才找 document：调用前把垫片装好
  const { DEFAULT_MATS, generateStonePBR } = require('./pbr_stone.js');
  const keys = opt.only || Object.keys(DEFAULT_MATS);
  for (const k of keys) {
    if (!(k in DEFAULT_MATS)) throw new Error('--only 里没有材质 ' + k + '（只有 ' + Object.keys(DEFAULT_MATS) + '）');
  }
  fs.mkdirSync(opt.out, { recursive: true });
  let n = 0;
  const t0 = Date.now();
  for (const k of keys) {
    const cfg = DEFAULT_MATS[k];
    const t1 = Date.now();
    const result = generateStonePBR(cfg, size);
    for (const ch of CHANNELS) {
      const canvas = result.canvases[ch];
      const png = encodePNG(canvas.width, canvas.height, canvas._pixels);
      const file = path.join(opt.out, cfg.filePrefix + '_' + ch + '.png');
      fs.writeFileSync(file, png);
      const sha = crypto.createHash('sha256').update(png).digest('hex').slice(0, 16);
      console.log('[bake] %s  %dx%d  %d B  sha256=%s',
        path.basename(file), canvas.width, canvas.height, png.length, sha);
      n++;
    }
    console.log('[bake]   ↑ 材质 %s「%s」种子 %d  生成 %d ms', k, cfg.name, cfg.seed, Date.now() - t1);
  }
  console.log('[bake] DONE %d 张 -> %s（%d ms）', n, opt.out.replace(/\\/g, '/'), Date.now() - t0);
  return 0;
}

if (require.main === module) {
  try {
    process.exitCode = main();
  } catch (err) {
    console.error('[bake] FAIL ' + (err && err.message ? err.message : err));
    process.exitCode = 1;
  }
}
