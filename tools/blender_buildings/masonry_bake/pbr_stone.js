// -*- coding: utf-8 -*-
/**
 * pbr_stone.js —— 砖石 PBR 生成器（从创始人给的材质样例逐字抽出）。
 *
 * 来源：F:/Downloads/pbr.html（程序化写实砖石 PBR 材质实验室）的 `<script type="module">` 生成部分：
 *   噪声与哈希函数（mulberry32 / clamp / lerp / smoothstep / wrap01 / hexToRGB / hash4 /
 *   valueNoise4D / buildPeriodic4DField / sampleFieldToroidal / hash2 / tileNoise2D）、
 *   DEFAULT_MATS（材质 A 暖米白石灰岩 = 主墙、材质 B 蓝灰挑檐扁石 = 腰线的全部参数与调色板）、
 *   buildHorizontalAshlarLayout、generateStonePBR(params, size) → 五通道（albedo / normal /
 *   height / roughness / ao）。
 *
 * 规矩：算法、参数、调色板**不许改**；要换样子改 HTML 再重抽
 *   （python tools/blender_buildings/masonry_bake/extract.py <HTML 路径>，--check 只核对）。
 *   本头注与文件尾的 module.exports 之外，正文与 HTML 逐字相同——别在这里手改数值或调色。
 *
 * 运行环境：Node（同目录 bake.js 调用）。生成器用到的浏览器 API 只有
 *   document.createElement('canvas') → getContext('2d') → createImageData / putImageData，
 *   以及 performance.now()；canvas 由 bake.js 的最小垫片提供。
 *   坐标约定：行 0（图顶）对应 v≈1、行末（图底）v≈0——即 V 向上的标准 UV（Blender / Three.js
 *   的 Image Texture 都按 V=0 在图底读）；法线贴图是 OpenGL 约定（+Y = +V），Blender 同约定。
 */

    // =========================================================================
    // 1. DETERMINISTIC PRNG & 100% SEAMLESS 4D PERIODIC TOROIDAL NOISE
    // =========================================================================

    function mulberry32(seed) {
      let a = (seed >>> 0) || 1;
      return function () {
        a |= 0;
        a = (a + 0x6D2B79F5) | 0;
        let t = Math.imul(a ^ (a >>> 15), 1 | a);
        t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
      };
    }

    function clamp(v, lo, hi) {
      return v < lo ? lo : (v > hi ? hi : v);
    }

    function lerp(a, b, t) {
      return a + (b - a) * t;
    }

    function smoothstep(e0, e1, x) {
      const t = clamp((x - e0) / (e1 - e0), 0, 1);
      return t * t * (3 - 2 * t);
    }

    function wrap01(v) {
      v = v - Math.floor(v);
      return v < 0 ? v + 1 : v;
    }

    function hexToRGB(hex) {
      const n = parseInt(hex.replace('#', ''), 16);
      return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
    }

    /** Fast 4D integer lattice hash returning [0, 1). */
    function hash4(ix, iy, iz, iw, seed) {
      let h = Math.imul(ix, 374761393)
            ^ Math.imul(iy, 668265263)
            ^ Math.imul(iz, 2147483647)
            ^ Math.imul(iw, 1274126177)
            ^ Math.imul(seed, 1442695041);
      h = Math.imul(h ^ (h >>> 13), 1274126177);
      return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
    }

    /** True 4D Value Noise in Euclidean 4-space (used on Clifford Torus for 100% seamless 2D fields). */
    function valueNoise4D(x, y, z, w, seed) {
      const x0 = Math.floor(x), y0 = Math.floor(y), z0 = Math.floor(z), w0 = Math.floor(w);
      const fx = x - x0, fy = y - y0, fz = z - z0, fw = w - w0;
      const sx = fx * fx * (3 - 2 * fx);
      const sy = fy * fy * (3 - 2 * fy);
      const sz = fz * fz * (3 - 2 * fz);
      const sw = fw * fw * (3 - 2 * fw);

      const x1 = x0 + 1, y1 = y0 + 1, z1 = z0 + 1, w1 = w0 + 1;

      const c0000 = hash4(x0, y0, z0, w0, seed), c1000 = hash4(x1, y0, z0, w0, seed);
      const c0100 = hash4(x0, y1, z0, w0, seed), c1100 = hash4(x1, y1, z0, w0, seed);
      const c0010 = hash4(x0, y0, z1, w0, seed), c1010 = hash4(x1, y0, z1, w0, seed);
      const c0110 = hash4(x0, y1, z1, w0, seed), c1110 = hash4(x1, y1, z1, w0, seed);

      const c0001 = hash4(x0, y0, z0, w1, seed), c1001 = hash4(x1, y0, z0, w1, seed);
      const c0101 = hash4(x0, y1, z0, w1, seed), c1101 = hash4(x1, y1, z0, w1, seed);
      const c0011 = hash4(x0, y0, z1, w1, seed), c1011 = hash4(x1, y0, z1, w1, seed);
      const c0111 = hash4(x0, y1, z1, w1, seed), c1111 = hash4(x1, y1, z1, w1, seed);

      const x000 = c0000 + (c1000 - c0000) * sx, x100 = c0100 + (c1100 - c0100) * sx;
      const x010 = c0010 + (c1010 - c0010) * sx, x110 = c0110 + (c1110 - c0110) * sx;
      const x001 = c0001 + (c1001 - c0001) * sx, x101 = c0101 + (c1101 - c0101) * sx;
      const x011 = c0011 + (c1011 - c0011) * sx, x111 = c0111 + (c1111 - c0111) * sx;

      const y00 = x000 + (x100 - x000) * sy, y10 = x010 + (x110 - x010) * sy;
      const y01 = x001 + (x101 - x001) * sy, y11 = x011 + (x111 - x011) * sy;

      const z0v = y00 + (y10 - y00) * sz;
      const z1v = y01 + (y11 - y01) * sz;
      return z0v + (z1v - z0v) * sw;
    }

    /**
     * Precomputes a 100% seamlessly tileable 2D grid from 4D Periodic Clifford-Torus FBM Noise:
     * (u, v) -> (r * cos(2πu), r * sin(2πu), r * cos(2πv), r * sin(2πv)).
     * Evaluating on a 128² grid and toroidally bilinear-sampling gives true isotropic 4D FBM at <4ms!
     */
    function buildPeriodic4DField(gridSize, baseRadius, octaves, seed, ridged = false) {
      const field = new Float32Array(gridSize * gridSize);
      const cosT = new Float32Array(gridSize);
      const sinT = new Float32Array(gridSize);
      const twoPi = Math.PI * 2;
      for (let i = 0; i < gridSize; i++) {
        const ang = (i / gridSize) * twoPi;
        cosT[i] = Math.cos(ang);
        sinT[i] = Math.sin(ang);
      }

      for (let y = 0; y < gridSize; y++) {
        const cv = cosT[y], sv = sinT[y];
        const rowOff = y * gridSize;
        for (let x = 0; x < gridSize; x++) {
          const cu = cosT[x], su = sinT[x];
          let sum = 0, amp = 1.0, norm = 0, rad = baseRadius;
          for (let o = 0; o < octaves; o++) {
            const n = valueNoise4D(cu * rad, su * rad, cv * rad, sv * rad, seed + o * 137);
            const val = ridged ? Math.pow(1.0 - Math.abs(n * 2.0 - 1.0), 2.0) : n;
            sum += val * amp;
            norm += amp;
            amp *= 0.52;
            rad *= 2.0;
          }
          field[rowOff + x] = sum / norm;
        }
      }
      return field;
    }

    /** Fast toroidal bilinear sampler for precomputed periodic 4D fields (power-of-2 gridSize). */
    function sampleFieldToroidal(field, gridSize, u, v) {
      const mask = gridSize - 1;
      const gx = wrap01(u) * gridSize;
      const gy = wrap01(v) * gridSize;
      const x0 = Math.floor(gx);
      const y0 = Math.floor(gy);
      const fx = gx - x0;
      const fy = gy - y0;
      const ix0 = x0 & mask, ix1 = (x0 + 1) & mask;
      const iy0 = (y0 & mask) * gridSize, iy1 = ((y0 + 1) & mask) * gridSize;

      const n00 = field[iy0 + ix0], n10 = field[iy0 + ix1];
      const n01 = field[iy1 + ix0], n11 = field[iy1 + ix1];
      const nx0 = n00 + (n10 - n00) * fx;
      const nx1 = n01 + (n11 - n01) * fx;
      return nx0 + (nx1 - nx0) * fy;
    }

    /** High-frequency 2D toroidal periodic hash noise for crisp pores, strata, & fine mineral grain. */
    function hash2(ix, iy, seed) {
      let h = Math.imul(ix, 374761393) ^ Math.imul(iy, 668265263) ^ Math.imul(seed, 1442695041);
      h = Math.imul(h ^ (h >>> 13), 1274126177);
      return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
    }

    function tileNoise2D(u, v, perU, perV, seed) {
      const x = wrap01(u) * perU;
      const y = wrap01(v) * perV;
      const x0 = Math.floor(x), y0 = Math.floor(y);
      const fx = x - x0, fy = y - y0;
      const maskU = perU - 1, maskV = perV - 1;
      const ix0 = x0 & maskU, ix1 = (ix0 + 1) & maskU;
      const iy0 = y0 & maskV, iy1 = (iy0 + 1) & maskV;
      const sx = fx * fx * (3 - 2 * fx);
      const sy = fy * fy * (3 - 2 * fy);
      const n00 = hash2(ix0, iy0, seed), n10 = hash2(ix1, iy0, seed);
      const n01 = hash2(ix0, iy1, seed), n11 = hash2(ix1, iy1, seed);
      return (n00 + (n10 - n00) * sx) + ((n01 + (n11 - n01) * sx) - (n00 + (n10 - n00) * sx)) * sy;
    }

    // =========================================================================
    // 2. UNIFIED MATERIAL CONFIGURATIONS (SAME ALGORITHM FOR A & B!)
    // =========================================================================

    const DEFAULT_MATS = {
      A: {
        name: '暖米白石灰岩',
        shortTitle: '材质 A · 米白',
        filePrefix: 'limestone_A',
        seed: 1024,
        rows: 5,                   // Bold dressed Cotswold / Bath limestone courses
        depthVariance: 0.75,       // Pronounced per-stone protrusion & recession!
        displacementScale: 0.13,   // Real 3D GPU vertex displacement
        normalStrength: 2.30,      // Crisp normal bevel cliffs & micro-surface
        seamHalfWidth: 0.0028,     // Razor-thin dry-laid V-groove seam (NO concrete!)
        irregularity: 0.62,        // Interlocking 4D domain warp + corner chips
        bevelRoundness: 0.55,      // Natural rounded/chiseled stone shoulders
        chipBoost: 1.0,
        // Cotswold / Bath Warm Limestone palette
        palette: ['#dfd3be', '#d2c3aa', '#c7b59a', '#e6dcc8', '#d7c8b0', '#ccbc9f'],
        warmStainRGB: [188, 154, 112],
        creviceRGB: [26, 21, 18],     // Deep dark umber-charcoal dry-laid V-crevice
        wearRGB: [244, 238, 224],     // Warm sun-worn pale limestone highlights
        recessDustRGB: [152, 139, 122]
      },
      B: {
        name: '蓝灰挑檐扁石',
        shortTitle: '材质 B · 蓝灰',
        filePrefix: 'bluestone_B',
        seed: 2048,
        rows: 9,                   // Flatter vertically, horizontal length UNCHOPPED (0.14–0.34)!
        depthVariance: 0.75,       // Matching strong protruding/recessed stone relief
        displacementScale: 0.13,
        normalStrength: 2.30,
        seamHalfWidth: 0.0028,
        irregularity: 0.66,        // Slightly stronger chiseled bluestone chips
        bevelRoundness: 0.55,
        chipBoost: 1.18,
        // Blue Lias / Weathered Bluestone palette
        palette: ['#677282', '#555e6d', '#798494', '#5d6776', '#6e7989', '#4f5866'],
        warmStainRGB: [96, 108, 124],
        creviceRGB: [20, 23, 30],     // Deep cool slate-charcoal crevice
        wearRGB: [182, 191, 204],     // Pale chalky edge wear on protruding bluestone
        recessDustRGB: [66, 73, 84]
      }
    };

    // =========================================================================
    // 3. CORE PROCEDURAL SEAMLESS PBR ENGINE: `generateStonePBR(params, size)`
    //    - Pure Horizontal Courses (STRICTLY 1 stone tall per row, NO vertical splitting!)
    //    - Bold Un-Chopped Widths (0.14–0.34 UV) + Toroidal Seam-Avoidance
    //    - Pronounced Per-Stone Protrusion & Recession (~22% proud, ~56% mid, ~22% recessed)
    //    - 4D Periodic Toroidal Interlocking Warp + Neighbor-Aware Horizon Cavity AO
    // =========================================================================

    function buildHorizontalAshlarLayout(params) {
      const rng = mulberry32(params.seed);
      const numRows = clamp(Math.round(params.rows), 3, 14);
      const paletteRGB = params.palette.map(hexToRGB);

      // 1. Stratified horizontal courses with seeded height variation (±18%), normalized to 1.0
      const rawH = new Float32Array(numRows);
      let sumH = 0;
      for (let r = 0; r < numRows; r++) {
        const h = 1.0 + (rng() - 0.5) * 0.36; // ±18%
        rawH[r] = h;
        sumH += h;
      }

      const courses = [];
      let vCursor = 0;
      for (let r = 0; r < numRows; r++) {
        const vh = rawH[r] / sumH;
        courses.push({ v0: vCursor, v1: vCursor + vh, h: vh, joints: [], stones: [] });
        vCursor += vh;
      }
      courses[numRows - 1].v1 = 1.0;

      const torusDist = (a, b) => {
        const d = Math.abs(wrap01(a) - wrap01(b));
        return Math.min(d, 1.0 - d);
      };

      // 2. Variable-width stones per row (strictly 1 stone tall, 0.14–0.34 UV horizontal widths)
      //    Zero vertical sub-splitting, zero narrow skinny slivers!
      const flatStones = [];

      for (let r = 0; r < numRows; r++) {
        const course = courses[r];
        const prevJoints = r > 0 ? courses[r - 1].joints : [];
        const firstJoints = (r === numRows - 1 && numRows > 2) ? courses[0].joints : [];

        // Choose 4 or 5 full-length stones across UV [0, 1) -> natural widths in [0.14, 0.34]
        const nStones = rng() < 0.48 ? 4 : 5;
        const widths = new Float32Array(nStones);
        let wSum = 0;
        for (let b = 0; b < nStones; b++) {
          const w = lerp(0.15, 0.33, rng());
          widths[b] = w;
          wSum += w;
        }
        // Normalize & enforce healthy [0.14, 0.34] un-chopped bounds
        for (let pass = 0; pass < 3; pass++) {
          let s = 0;
          for (let b = 0; b < nStones; b++) {
            widths[b] = clamp(widths[b] / wSum, 0.14, 0.34);
            s += widths[b];
          }
          wSum = s;
        }
        for (let b = 0; b < nStones; b++) widths[b] /= wSum;

        // Staggered horizontal row origin
        const startOffset = wrap01((r % 2 === 0 ? 0.03 : 0.15) + (rng() - 0.5) * 0.16);
        const joints = [];
        let uCur = startOffset;
        for (let b = 0; b < nStones; b++) {
          joints.push(wrap01(uCur));
          uCur += widths[b];
        }
        joints.sort((a, b) => a - b);

        // Toroidal seam-avoidance against row above (and row 0 for seamless vertical wrap)
        const minSeamGap = 0.055;
        const minStoneWidth = 0.132;
        const clashes = (pos) =>
          prevJoints.some(p => torusDist(p, pos) < minSeamGap) ||
          firstJoints.some(p => torusDist(p, pos) < minSeamGap);

        for (let iter = 0; iter < 5; iter++) {
          for (let j = 0; j < nStones; j++) {
            const jp = joints[j];
            if (!clashes(jp)) continue;
            const jPrev = joints[(j - 1 + nStones) % nStones];
            const jNext = joints[(j + 1) % nStones];
            const spanL = wrap01(jp - jPrev);
            const spanR = wrap01(jNext - jp);
            const step = minSeamGap * 1.08;
            if (spanR - step >= minStoneWidth && !clashes(wrap01(jp + step))) {
              joints[j] = wrap01(jp + step);
            } else if (spanL - step >= minStoneWidth && !clashes(wrap01(jp - step))) {
              joints[j] = wrap01(jp - step);
            }
          }
          joints.sort((a, b) => a - b);
        }

        course.joints = joints;

        // Create pure 1-stone-tall blocks with deliberate Protrusion / Mid / Recession depth tiers!
        let prevTier = 0; // -1 = recessed, 0 = mid, +1 = proud
        for (let b = 0; b < nStones; b++) {
          const u0 = joints[b];
          const u1 = (b < nStones - 1) ? joints[b + 1] : joints[0] + 1.0;
          const bw = u1 - u0;

          // Shaped depth distribution: ~22% proud protruding, ~56% mid-level, ~22% clearly recessed
          // Slightly reduce back-to-back identical extremes so neighboring blocks show rich depth steps!
          let roll = rng();
          let tier = 0;
          if (roll < 0.23) tier = 1;
          else if (roll < 0.46) tier = -1;
          else tier = 0;
          if (tier !== 0 && tier === prevTier && rng() < 0.55) {
            tier = rng() < 0.45 ? -tier : 0;
          }
          prevTier = tier;

          let rawDepth;
          if (tier === 1) {
            rawDepth = lerp(0.16, 0.28, rng());   // Proud protruding stone!
          } else if (tier === -1) {
            rawDepth = lerp(-0.26, -0.13, rng()); // Clearly recessed / inset stone!
          } else {
            rawDepth = lerp(-0.05, 0.07, rng());  // Balanced mid-plane stone
          }

          const stone = {
            id: flatStones.length,
            u0, u1, w: bw,
            v0: course.v0, v1: course.v1, h: course.h,
            tier,
            rawDepth,
            // Subtle independent 3D face tilt so grazing light catches distinct plane angles
            tiltX: (rng() - 0.5) * 0.13,
            tiltY: (rng() - 0.5) * 0.11,
            color: paletteRGB[Math.floor(rng() * paletteRGB.length)],
            valShift: (rng() - 0.5) * 20,
            warmShift: (rng() - 0.5) * 12,
            stainMix: rng() * 0.24,
            roughBase: lerp(0.76, 0.87, rng()),
            chipScale: lerp(0.72, 1.35, rng()),
            strataPhase: rng() * 12.0,
            // Faint oblique mason chisel striations
            chiselAng: (rng() < 0.5 ? 1 : -1) * lerp(0.50, 1.05, rng()),
            chiselAmp: lerp(0.004, 0.010, rng())
          };
          course.stones.push(stone);
          flatStones.push(stone);
        }
      }

      return { courses, flatStones };
    }

    /**
     * Generates all 5 synchronized, 100% seamless toroidal PBR channels using typed arrays.
     */
    function generateStonePBR(params, size) {
      const t0 = performance.now();
      const N = size * size;
      const { courses, flatStones } = buildHorizontalAshlarLayout(params);
      const numRows = courses.length;

      // Precompute fast 4D Clifford-torus periodic noise fields (zero grid bias, 100% seamless)
      const seed = params.seed;
      const warpFieldU = buildPeriodic4DField(128, 1.75, 2, seed + 17, false);
      const warpFieldV = buildPeriodic4DField(128, 1.75, 2, seed + 73, false);
      const chipField = buildPeriodic4DField(128, 4.2, 2, seed + 193, true);
      const undulField = buildPeriodic4DField(128, 2.8, 2, seed + 311, false);
      const mottleField = buildPeriodic4DField(128, 1.9, 2, seed + 467, false);

      // Typed array buffers
      const heightBuf = new Float32Array(N);
      const creviceBuf = new Float32Array(N);
      const shoulderBuf = new Float32Array(N);
      const pitBuf = new Float32Array(N);
      const stoneIdBuf = new Int32Array(N);

      const invSize = 1.0 / size;
      const irreg = params.irregularity;
      const seamHalf = params.seamHalfWidth;
      // Map bevelRoundness [0.15..0.95] to physical UV bevel width [0.009..0.032]
      const bevelW = lerp(0.009, 0.032, clamp((params.bevelRoundness - 0.15) / 0.80, 0, 1));
      const cornerFactor = lerp(0.14, 0.48, params.bevelRoundness);
      // Scale protrusion/recession depth around default 0.75 reference
      const depthScale = params.depthVariance / 0.75;
      const chipBoost = params.chipBoost || 1.0;

      // Zero-gap interlocking domain-warp amplitudes
      const warpAmpU = 0.0018 + irreg * 0.0125;
      const warpAmpV = 0.0014 + irreg * 0.0095;

      // -----------------------------------------------------------------------
      // PASS 1: Continuous Heightfield with Protrusion/Recession & Tight V-Seam
      // -----------------------------------------------------------------------
      for (let y = 0; y < size; y++) {
        const vRaw = 1.0 - (y + 0.5) * invSize;
        const rowOff = y * size;

        for (let x = 0; x < size; x++) {
          const uRaw = (x + 0.5) * invSize;
          const idx = rowOff + x;

          // 1. Interlocking 4D periodic domain warp -> adjacent blocks share exact wavy seam!
          const wu = (sampleFieldToroidal(warpFieldU, 128, uRaw, vRaw) - 0.5) * 2.0 * warpAmpU
                   + (tileNoise2D(uRaw, vRaw, 32, 32, seed + 41) - 0.5) * 0.0028 * irreg;
          const wv = (sampleFieldToroidal(warpFieldV, 128, uRaw, vRaw) - 0.5) * 2.0 * warpAmpV
                   + (tileNoise2D(uRaw, vRaw, 32, 32, seed + 89) - 0.5) * 0.0024 * irreg;

          const u = wrap01(uRaw + wu);
          const v = wrap01(vRaw + wv);

          // 2. Locate owning horizontal course (strictly 1 stone tall!)
          let rIdx = numRows - 1;
          for (let r = 0; r < numRows; r++) {
            if (v >= courses[r].v0 && v < courses[r].v1) {
              rIdx = r;
              break;
            }
          }
          const course = courses[rIdx];

          // 3. Locate owning stone in course (toroidal U wrap)
          const stones = course.stones;
          let st = stones[stones.length - 1];
          let uIn = u;
          for (let b = 0; b < stones.length; b++) {
            const cand = stones[b];
            if (u >= cand.u0 && u < cand.u1) {
              st = cand;
              uIn = u;
              break;
            }
            if (cand.u1 > 1.0 && (u + 1.0) >= cand.u0 && (u + 1.0) < cand.u1) {
              st = cand;
              uIn = u + 1.0;
              break;
            }
          }
          stoneIdBuf[idx] = st.id;

          // 4. Rounded super-ellipse signed distance to stone perimeter
          const cx = (st.u0 + st.u1) * 0.5;
          const cy = (st.v0 + st.v1) * 0.5;
          const halfW = st.w * 0.5;
          const halfH = st.h * 0.5;
          const minHalf = Math.min(halfW, halfH);

          const cornerR = clamp(minHalf * (cornerFactor + irreg * 0.14), 0.004, minHalf * 0.56);
          const qx = Math.abs(uIn - cx) - Math.max(0.0005, halfW - cornerR);
          const qy = Math.abs(v - cy) - Math.max(0.0005, halfH - cornerR);
          const outCorner = Math.hypot(Math.max(qx, 0), Math.max(qy, 0));
          const inBox = Math.min(Math.max(qx, qy), 0);
          const distInward = -(outCorner + inBox - cornerR);
          const isCorner = (qx > 0 && qy > 0) ? 1.0 : 0.0;

          // 5. Hand-chiseled rock chipping notches along edges & corners
          const chipVal = sampleFieldToroidal(chipField, 128, uRaw, vRaw);
          const chipMask = smoothstep(0.40, 0.86, chipVal);
          const chipEat = chipMask * irreg * chipBoost * st.chipScale * bevelW * 0.58 * (1.0 + isCorner * 0.55);

          // 6. Ultra-tight V-groove dark crevice (ZERO flat concrete!)
          const dFromSeam = distInward - seamHalf;
          const dEff = dFromSeam - chipEat * smoothstep(0.0, bevelW * 1.45, Math.max(0, distInward));

          const creviceFactor = 1.0 - smoothstep(-seamHalf * 0.45, seamHalf * 1.25 + chipEat * 0.22, distInward);
          creviceBuf[idx] = creviceFactor;

          const microGrit = tileNoise2D(uRaw, vRaw, 128, 128, seed + 229);
          const creviceH = 0.012 + microGrit * 0.028; // Deep V-bottom [0.012..0.040]

          if (dFromSeam <= -seamHalf * 0.40) {
            heightBuf[idx] = creviceH;
            shoulderBuf[idx] = 0.0;
            continue;
          }

          // Smooth rounded convex bevel rising from V-seam up to this stone's unique face height
          const rawBevel = clamp(dEff / Math.max(0.004, bevelW), 0.0, 1.0);
          const bevelPower = lerp(0.42, 0.72, params.bevelRoundness);
          const bevelProfile = rawBevel > 0 ? Math.pow(smoothstep(0.0, 1.0, rawBevel), bevelPower) : 0.0;
          const shoulder = 4.0 * bevelProfile * (1.0 - bevelProfile);
          shoulderBuf[idx] = shoulder;

          // 7. Stone Face Height: Pronounced Protrusion / Recession + Tilt + Sedimentary Bedding + Pits + Chisel
          const lx = clamp((uIn - cx) / Math.max(0.005, halfW), -1, 1);
          const ly = clamp((v - cy) / Math.max(0.005, halfH), -1, 1);

          const stoneDepth = st.rawDepth * depthScale;
          const planeTilt = (lx * st.tiltX + ly * st.tiltY) * 0.48;
          const dome = 1.0 - 0.08 * (lx * lx + ly * ly);
          const broadUndul = (sampleFieldToroidal(undulField, 128, uRaw, vRaw) - 0.5) * 0.068;

          // Sedimentary horizontal bedding strata (wide U period, fine V period)
          const strata = (tileNoise2D(uRaw, vRaw + st.strataPhase * 0.06, 8, 64, seed + 373) - 0.5) * 0.030;

          // Fine oolitic limestone micro-pits & pores
          const pFine = tileNoise2D(uRaw, vRaw, 128, 128, seed + 419);
          const pMed = tileNoise2D(uRaw, vRaw, 64, 64, seed + 457);
          const pitDepth = (pFine < 0.12 && pMed < 0.44) ? (0.12 - pFine) * 0.28 : 0.0;
          pitBuf[idx] = clamp(pitDepth * 22.0, 0.0, 1.0);

          // Faint oblique mason chisel striations
          const ca = Math.cos(st.chiselAng), sa = Math.sin(st.chiselAng);
          const chiselWave = (Math.sin((uIn * ca + v * sa) * 205.0 + broadUndul * 15.0) * 0.5 + 0.5)
                           * st.chiselAmp * bevelProfile;

          // Fine mineral rock surface grain
          const fineGrain = (tileNoise2D(uRaw, vRaw, 128, 128, seed + 509) - 0.5) * 0.022;

          // Fracture chip cut on bevel shoulder
          const shoulderChipCut = chipMask * shoulder * irreg * chipBoost * 0.12 * st.chipScale;

          // Generous dynamic range: proud 0.86-0.99, mid 0.58-0.74, recessed 0.30-0.46, crevice 0.01-0.04
          const faceH = clamp(
            (0.655 + stoneDepth + planeTilt + broadUndul) * dome
              + strata + fineGrain + chiselWave - pitDepth - shoulderChipCut,
            0.16,
            0.992
          );

          heightBuf[idx] = lerp(creviceH, faceH, bevelProfile);
        }
      }

      // -----------------------------------------------------------------------
      // PASS 2: Neighbor-Aware Multi-Direction Horizon / Cavity AO + All 5 Maps
      // -----------------------------------------------------------------------
      const makeOut = () => {
        const c = document.createElement('canvas');
        c.width = size;
        c.height = size;
        const ctx = c.getContext('2d');
        return { canvas: c, ctx, img: ctx.createImageData(size, size) };
      };

      const outAlbedo = makeOut();
      const outNormal = makeOut();
      const outHeight = makeOut();
      const outRough = makeOut();
      const outAO = makeOut();

      const dAlb = outAlbedo.img.data;
      const dNor = outNormal.img.data;
      const dHei = outHeight.img.data;
      const dRou = outRough.img.data;
      const dAO = outAO.img.data;

      // 8-direction toroidal horizon offsets at 2 radii so protruding stones cast realistic AO onto recessed neighbors!
      const r1 = Math.max(3, Math.round(size * 0.011)); // Tight perimeter cavity (~6px @ 512)
      const r2 = Math.max(8, Math.round(size * 0.030)); // Broad step-cliff occlusion (~15px @ 512)
      const d1 = Math.max(2, Math.round(r1 * 0.707));
      const d2 = Math.max(6, Math.round(r2 * 0.707));

      const offR1X = [ r1, -r1,  0,   0,  d1, -d1,  d1, -d1];
      const offR1Y = [  0,   0, r1, -r1,  d1,  d1, -d1, -d1];
      const offR2X = [ r2, -r2,  0,   0,  d2, -d2,  d2, -d2];
      const offR2Y = [  0,   0, r2, -r2,  d2,  d2, -d2, -d2];

      const sizeMask = size - 1; // Works cleanly for power-of-2 sizes (512, 1024)
      // Calibrated Scharr normal intensity (responsive to normalStrength without hard clipping)
      const bakedNormalGrad = (6.8 + params.normalStrength * 2.15) * (size / 512);

      const crevRGB = params.creviceRGB;
      const wearRGB = params.wearRGB;
      const stainRGB = params.warmStainRGB;
      const recessRGB = params.recessDustRGB;

      for (let y = 0; y < size; y++) {
        const ym = (y - 1) & sizeMask;
        const yp = (y + 1) & sizeMask;
        const rowOff = y * size;
        const rowM = ym * size;
        const rowP = yp * size;
        const vRaw = 1.0 - (y + 0.5) * invSize;

        for (let x = 0; x < size; x++) {
          const xm = (x - 1) & sizeMask;
          const xp = (x + 1) & sizeMask;
          const idx = rowOff + x;
          const p4 = idx * 4;
          const uRaw = (x + 0.5) * invSize;

          const h = heightBuf[idx];
          const crev = creviceBuf[idx];
          const shoulder = shoulderBuf[idx];
          const pit = pitBuf[idx];
          const st = flatStones[stoneIdBuf[idx]];

          // 1. HEIGHT / DISPLACEMENT MAP (Linear, generous dynamic range)
          const hByte = clamp(Math.round(h * 255), 0, 255);
          dHei[p4] = hByte;
          dHei[p4 + 1] = hByte;
          dHei[p4 + 2] = hByte;
          dHei[p4 + 3] = 255;

          // 2. TANGENT-SPACE NORMAL MAP (Toroidal 3x3 Scharr, OpenGL +Y)
          const hTL = heightBuf[rowM + xm], hT = heightBuf[rowM + x], hTR = heightBuf[rowM + xp];
          const hL  = heightBuf[rowOff + xm],                         hR  = heightBuf[rowOff + xp];
          const hBL = heightBuf[rowP + xm], hB = heightBuf[rowP + x], hBR = heightBuf[rowP + xp];

          const dHdu = ((hTR * 3 + hR * 10 + hBR * 3) - (hTL * 3 + hL * 10 + hBL * 3)) / 32.0;
          const dHdy = ((hBL * 3 + hB * 10 + hBR * 3) - (hTL * 3 + hT * 10 + hTR * 3)) / 32.0;

          let nx = -dHdu * bakedNormalGrad;
          let ny =  dHdy * bakedNormalGrad;
          let nz = 1.0;
          const invLen = 1.0 / Math.hypot(nx, ny, nz);
          nx *= invLen; ny *= invLen; nz *= invLen;

          dNor[p4]     = clamp(Math.round((nx * 0.5 + 0.5) * 255), 0, 255);
          dNor[p4 + 1] = clamp(Math.round((ny * 0.5 + 0.5) * 255), 0, 255);
          dNor[p4 + 2] = clamp(Math.round((nz * 0.5 + 0.5) * 255), 0, 255);
          dNor[p4 + 3] = 255;

          // 3. NEIGHBOR-AWARE 8-DIRECTION 2-RADIUS HORIZON CAVITY AO
          let occNear = 0.0;
          let occFar = 0.0;
          let avgNear = 0.0;
          for (let k = 0; k < 8; k++) {
            const h1 = heightBuf[((y + offR1Y[k]) & sizeMask) * size + ((x + offR1X[k]) & sizeMask)];
            const h2 = heightBuf[((y + offR2Y[k]) & sizeMask) * size + ((x + offR2X[k]) & sizeMask)];
            avgNear += h1;
            if (h1 > h) occNear += (h1 - h);
            if (h2 > h) occFar += (h2 - h);
          }
          avgNear *= 0.125;
          occNear *= 0.125;
          occFar *= 0.125;

          // Protruding neighbors cast unmistakable soft occlusion onto recessed stones;
          // Deep V-groove crevices drop down to 0.08!
          const recessedSelfDark = st.rawDepth < -0.08 ? (-st.rawDepth - 0.08) * depthScale * 0.55 : 0.0;
          let ao = 1.0 - occNear * 2.95 - occFar * 2.15 - crev * 0.88 - pit * 0.25 - recessedSelfDark;
          ao = clamp(ao, 0.08, 1.0);
          const aoByte = Math.round(ao * 255);
          dAO[p4] = aoByte;
          dAO[p4 + 1] = aoByte;
          dAO[p4 + 2] = aoByte;
          dAO[p4 + 3] = 255;

          // 4. ALBEDO MAP (Authentic Limestone / Bluestone with Depth-Driven Wear & Dark V-Seam)
          const mottle = (sampleFieldToroidal(mottleField, 128, uRaw, vRaw) - 0.5) * 24.0;
          const strataCol = (tileNoise2D(uRaw, vRaw + st.strataPhase * 0.06, 8, 64, seed + 653) - 0.5) * 14.0;
          const fleckN = tileNoise2D(uRaw, vRaw, 128, 128, seed + 701);
          const speckle = (fleckN - 0.5) * 14.0 - (fleckN < 0.05 ? 24.0 : 0.0); // Tiny darker mineral flecks!

          const stainW = smoothstep(0.42, 0.82, sampleFieldToroidal(mottleField, 128, uRaw + 0.37, vRaw + 0.19)) * st.stainMix;

          let sr = lerp(st.color[0], stainRGB[0], stainW) + st.valShift + st.warmShift * 0.52 + mottle + strataCol + speckle;
          let sg = lerp(st.color[1], stainRGB[1], stainW) + st.valShift + st.warmShift * 0.18 + mottle + strataCol + speckle;
          let sb = lerp(st.color[2], stainRGB[2], stainW) + st.valShift - st.warmShift * 0.42 + mottle + strataCol + speckle;

          // Depth-driven tonal response: proudest stones catch subtle warm sun-wear, recessed stones sit slightly dusty/darker
          const normDepth = st.rawDepth * depthScale;
          if (normDepth > 0.06) {
            const sunWear = clamp((normDepth - 0.06) * 0.65, 0, 0.18);
            sr = lerp(sr, wearRGB[0], sunWear);
            sg = lerp(sg, wearRGB[1], sunWear);
            sb = lerp(sb, wearRGB[2], sunWear);
          } else if (normDepth < -0.06) {
            const dustMix = clamp((-normDepth - 0.06) * 0.72, 0, 0.24);
            sr = lerp(sr, recessRGB[0], dustMix);
            sg = lerp(sg, recessRGB[1], dustMix);
            sb = lerp(sb, recessRGB[2], dustMix);
          }

          // Pale chalky edge wear on convex protruding bevel shoulders
          const convexCrest = clamp((h - avgNear) * 5.2, 0.0, 1.0);
          const edgeWear = clamp(convexCrest * (0.32 + shoulder * 0.75) * 0.38, 0.0, 0.42);
          sr = lerp(sr, wearRGB[0], edgeWear);
          sg = lerp(sg, wearRGB[1], edgeWear);
          sb = lerp(sb, wearRGB[2], edgeWear);

          // Subtle micro-pit darkening
          const pitDark = 1.0 - pit * 0.18;
          sr *= pitDark; sg *= pitDark; sb *= pitDark;

          // Direct transition into ultra-thin deep dark umber/charcoal V-seam (ZERO grey concrete!)
          const crevBlend = smoothstep(0.05, 0.85, crev);
          dAlb[p4]     = clamp(Math.round(lerp(sr, crevRGB[0], crevBlend)), 0, 255);
          dAlb[p4 + 1] = clamp(Math.round(lerp(sg, crevRGB[1], crevBlend)), 0, 255);
          dAlb[p4 + 2] = clamp(Math.round(lerp(sb, crevRGB[2], crevBlend)), 0, 255);
          dAlb[p4 + 3] = 255;

          // 5. MATTE NATURAL STONE ROUGHNESS MAP (0.70–0.98, ZERO plastic sheen!)
          const rNoise = (sampleFieldToroidal(undulField, 128, uRaw + 0.13, vRaw + 0.41) - 0.5) * 0.10;
          // Proud worn faces slightly smoother (~0.70–0.78), raw surface (~0.82–0.88), recessed/pits/crevices (~0.94–0.98)
          const depthRoughShift = clamp(-normDepth * 0.26, -0.08, 0.08);
          let rough = st.roughBase + depthRoughShift + rNoise + shoulder * 0.07 + pit * 0.14 - convexCrest * 0.05;
          rough = lerp(clamp(rough, 0.70, 0.96), 0.98, crevBlend);
          const rByte = clamp(Math.round(rough * 255), 0, 255);
          dRou[p4] = rByte;
          dRou[p4 + 1] = rByte;
          dRou[p4 + 2] = rByte;
          dRou[p4 + 3] = 255;
        }
      }

      outAlbedo.ctx.putImageData(outAlbedo.img, 0, 0);
      outNormal.ctx.putImageData(outNormal.img, 0, 0);
      outHeight.ctx.putImageData(outHeight.img, 0, 0);
      outRough.ctx.putImageData(outRough.img, 0, 0);
      outAO.ctx.putImageData(outAO.img, 0, 0);

      return {
        canvases: {
          albedo: outAlbedo.canvas,
          normal: outNormal.canvas,
          height: outHeight.canvas,
          roughness: outRough.canvas,
          ao: outAO.canvas
        },
        elapsedMs: Math.round(performance.now() - t0)
      };
    }

// ---- 文件尾（非 HTML 内容）：CommonJS 导出，给 bake.js 用 ----
module.exports = {
  mulberry32, clamp, lerp, smoothstep, wrap01, hexToRGB, hash4, valueNoise4D,
  buildPeriodic4DField, sampleFieldToroidal, hash2, tileNoise2D, DEFAULT_MATS,
  buildHorizontalAshlarLayout, generateStonePBR,
};
