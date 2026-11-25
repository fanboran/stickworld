/* 无状态伪随机：几个整数混成一发 [0,1)。同输入同输出——
   战斗里的判定（暴击、伤害浮动、个体相位）不依赖调用先后顺序，改处理顺序不会改变结果。
   需要独立随机流的场合（个体档案）仍用 rng.ts 的派生流。 */

export function u01(a: number, b = 0, c = 0): number {
  let h = Math.imul(a | 0, 0x9e3779b1) ^ Math.imul(b | 0, 0x85ebca77) ^ Math.imul(c | 0, 0xc2b2ae3d);
  h ^= h >>> 16;
  h = Math.imul(h, 0x7feb352d);
  h ^= h >>> 15;
  h = Math.imul(h, 0x846ca68b);
  h ^= h >>> 16;
  return (h >>> 0) / 4294967296;
}

/** [lo, hi] 区间 */
export function range01(a: number, b: number, c: number, lo: number, hi: number): number {
  return lo + (hi - lo) * u01(a, b, c);
}
