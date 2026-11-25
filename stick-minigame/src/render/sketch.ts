/* 手绘涂鸦的数学底子——渲染层内部的工具箱：钳制/插值、确定性哈希、手绘线条。
   手绘感的来源只有两样：①线条不是直的——端点与中点做确定性小幅抖动；②抖动每 SKETCH.boil 秒重掷一次（"沸腾"）。
   哈希必须是确定性的：同一帧里同一条线的两层描边（外轮廓与填充）要落在同一串抖动点上才对得上，
   截图定格也要逐次一致。所以这里不用 Math.random。 */

export const clamp = (v: number, a: number, b: number): number => (v < a ? a : v > b ? b : v);
export const lerp = (a: number, b: number, t: number): number => a + (b - a) * t;
export const smoothstep = (u: number): number => u * u * (3 - 2 * u);
export const TAU = Math.PI * 2;

/** 指数趋近的一拍系数（帧率无关的平滑）：rate 越大追得越快 */
export const approach = (dt: number, rate: number): number => 1 - Math.exp(-dt * rate);

/** 确定性哈希 → [0,1)。两个整数进一个数出；同输入必同输出 */
export function hash2(a: number, b: number): number {
  let h = Math.imul(a | 0, 374761393) ^ Math.imul(b | 0, 668265263);
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  h ^= h >>> 16;
  return (h >>> 0) / 4294967296;
}

/** 三元哈希 → [0,1) */
export function hash3(a: number, b: number, c: number): number {
  return hash2(Math.imul(a | 0, 73856093) ^ (b | 0), (c | 0) + 0x9e3779b9);
}

/** 把任意浮点（如世界坐标）折成哈希输入：按 step 量化后取整 */
export const quant = (v: number, step: number): number => Math.floor(v / step);

/** 居中抖动：hash 减 0.5 再乘幅度，落在 [-amp, amp] */
export const jitter = (h: number, amp: number): number => (h - 0.5) * 2 * amp;

/** 颜色工具：#rrggbb → {r,g,b}（0~255）。只认本工程 tokens 里的六位十六进制写法 */
export function rgb(hex: string): [number, number, number] {
  return [parseInt(hex.slice(1, 3), 16), parseInt(hex.slice(3, 5), 16), parseInt(hex.slice(5, 7), 16)];
}

/** 六位十六进制色 + 透明度 → rgba() 串 */
export function rgba(hex: string, a: number): string {
  const [r, g, b] = rgb(hex);
  return `rgba(${r},${g},${b},${a < 0 ? 0 : a > 1 ? 1 : a})`;
}

/** 两色线性混合 → #rrggbb */
export function mix(hexA: string, hexB: string, t: number): string {
  const a = rgb(hexA);
  const b = rgb(hexB);
  const k = clamp(t, 0, 1);
  const c = (i: number): number => Math.round(a[i] + (b[i] - a[i]) * k);
  return `#${((1 << 24) | (c(0) << 16) | (c(1) << 8) | c(2)).toString(16).slice(1)}`;
}

/** 往当前路径加一条手绘线段：a→b 细分成 n 段，中间点沿法线做确定性摆动（端点不动，保证相邻线段的接缝对得上）。
   用在场景静物上：seed 固定，线形每帧不变——背景不沸腾，人物才沸腾。 */
export function wobblyLine(
  ctx: CanvasRenderingContext2D, x0: number, y0: number, x1: number, y1: number,
  amp: number, seed: number, n = 3,
): void {
  const dx = x1 - x0;
  const dy = y1 - y0;
  const len = Math.hypot(dx, dy) || 1;
  const nx = -dy / len;
  const ny = dx / len;
  const segs = Math.max(1, Math.min(8, n + Math.floor(len / 60)));
  for (let i = 1; i < segs; i++) {
    const u = i / segs;
    // 摆动量随靠近端点收敛到 0，避免线段拼接处出现折角
    const a = jitter(hash2(seed, i * 31 + 7), amp) * Math.sin(Math.PI * u);
    ctx.lineTo(x0 + dx * u + nx * a, y0 + dy * u + ny * a);
  }
  ctx.lineTo(x1, y1);
}

/** 手绘多边形：顶点与各边中点都做确定性抖动后闭合。pts 为扁平数组 [x0,y0,x1,y1,...] */
export function wobblyPoly(
  ctx: CanvasRenderingContext2D, pts: ArrayLike<number>, amp: number, seed: number, close = true,
): void {
  const n = pts.length >> 1;
  ctx.moveTo(pts[0] + jitter(hash2(seed, 1), amp), pts[1] + jitter(hash2(seed, 2), amp));
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    const x0 = pts[i * 2];
    const y0 = pts[i * 2 + 1];
    const x1 = pts[j * 2];
    const y1 = pts[j * 2 + 1];
    const ex = i + 1 === n && !close ? 0 : jitter(hash2(seed, j * 5 + 3), amp);
    const ey = i + 1 === n && !close ? 0 : jitter(hash2(seed, j * 5 + 4), amp);
    const mx = (x0 + x1) / 2 + jitter(hash2(seed, i * 7 + 5), amp * 0.7);
    const my = (y0 + y1) / 2 + jitter(hash2(seed, i * 7 + 6), amp * 0.7);
    ctx.quadraticCurveTo(mx, my, x1 + ex, y1 + ey);
  }
  if (close) ctx.closePath();
}

/** 手绘圆：用 12 段折线逼近，半径带确定性起伏（画在以 (cx,cy) 为圆心、当前变换下的局部坐标里） */
export function wobblyCircle(ctx: CanvasRenderingContext2D, cx: number, cy: number, r: number, amp: number, seed: number): void {
  const N = 12;
  for (let i = 0; i < N; i++) {
    const a = (i / N) * TAU;
    const rr = r + jitter(hash2(seed, i), amp);
    const x = cx + Math.cos(a) * rr;
    const y = cy + Math.sin(a) * rr;
    if (i === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  ctx.closePath();
}
