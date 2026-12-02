export const clamp = (v: number, lo: number, hi: number): number => (v < lo ? lo : v > hi ? hi : v);
export const lerp = (a: number, b: number, t: number): number => a + (b - a) * t;

/** 浮点累加边界容差：进度条/阈值判定统一走它，防 99.99999999 < 100 一类假失败 */
export const EPS = 1e-6;
export const gte = (a: number, b: number): boolean => a >= b - EPS;

export function round1(v: number): number {
  return Math.round(v * 10) / 10;
}

/** 显示用：库存/速率取一位小数并去掉多余的 0 */
export function fmtNum(v: number): string {
  if (!Number.isFinite(v)) return '—';
  const r = Math.round(v * 10) / 10;
  return Number.isInteger(r) ? String(r) : r.toFixed(1);
}

/** 显示用：速率带符号 */
export function fmtRate(v: number): string {
  if (Math.abs(v) < 0.05) return '0';
  const s = fmtNum(Math.abs(v));
  return v > 0 ? `+${s}` : `-${s}`;
}

/** 游戏时长（时）→ "3天 4时"；不满一天只显示时 */
export function fmtHours(hours: number): string {
  const h = Math.max(0, Math.floor(hours));
  const d = Math.floor(h / 24);
  return d > 0 ? `${d}天${h % 24}时` : `${h}时`;
}
