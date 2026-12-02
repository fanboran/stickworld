/* 确定性伪随机：同 seed 同序列。离线补跑、读档、测试复现、无头战斗全靠它。
   注意：Math.random() 在 core/ 下禁用——任何随机都必须走这里。 */

export type Rng = () => number;

/** mulberry32：轻量 32 位 PRNG */
export function mulberry32(seed: number): Rng {
  let a = seed | 0;
  return function () {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** 由主 seed + 序号派生一条独立随机流——个体出生档案用：与调用先后顺序无关，
    同一个人无论何时生成、离线补跑多少次，档案都一样。 */
export function deriveRng(seed: number, n: number, salt = 0): Rng {
  return mulberry32(((seed || 1) * 7919 + n * 104729 + salt * 7907) | 0);
}

/** [lo, hi] 闭区间整数 */
export function randInt(r: Rng, lo: number, hi: number): number {
  return lo + Math.floor(r() * (hi - lo + 1));
}

export function pick<T>(r: Rng, arr: readonly T[]): T {
  return arr[Math.floor(r() * arr.length)];
}

export function chance(r: Rng, p: number): boolean {
  return r() < p;
}
