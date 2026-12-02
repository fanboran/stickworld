/* 剧本的"战果"——按出手节拍推演出某一刻的血量、飘字与飞在半空的箭。
   与 script.ts 的分工：那边管"人在哪、做什么动作"，这边管"打掉了多少血、谁挨了第几击"。
   同样是闭式推演：从出手起点数到 T 为止落下的每一击，不积分、不留状态，定格逐次一致。 */

import type { ViewArrow, ViewFx } from "../battleView";
import { hash2 } from "../sketch";
import { DMG, HIT, PERIOD } from "./rules";
import type { FakeBattle, Spec } from "./script";

/** 箭对象池：同屏的箭就那么几支，复用不新造 */
const ARROWS: ViewArrow[] = [];

/** 到 T 为止挨掉的血 */
export function hpAt(b: FakeBattle, s: Spec, T: number): number {
  if (s.dieAt !== undefined && T >= s.dieAt) return 0;
  let lost = 0;
  for (const a of b.threat[s.id]) {
    if (a.reach === undefined) continue;
    const cs = b.cycleStart(a, T);
    const n = Math.floor((T - cs) / a.atk - HIT) + 1;
    for (let k = 0; k < n; k++) {
      const h = cs + a.atk * (k + HIT);
      if (h > T || h < a.reach || (a.dieAt !== undefined && h >= a.dieAt)) continue;
      lost += b.hit(a, s, k)[1];
    }
  }
  return Math.max(1, s.hpMax - lost);
}

/** T 时刻还看得见的飘字与特效（寿命 0~1） */
export function collectFx(b: FakeBattle, T: number): void {
  const fx = b.fx;
  let n = 0;
  for (const s of b.list) {
    const u = b.all[s.id];
    if (T < s.enter) continue;
    if (s.dieAt !== undefined && T >= s.dieAt && T - s.dieAt < 1.5) put(fx, n++, "death", u.x, u.y, 0.5, (T - s.dieAt) / 1.5, s.side);
    if (s.routAt !== undefined && T >= s.routAt && T - s.routAt < 2.4 && s.role === "leader") {
      put(fx, n++, "rout", u.x, u.y, 1.1, (T - s.routAt) / 2.4, s.side);
    }
    // 挨的每一击都冒字：同一时刻最多两条还活着
    for (const a of b.threat[s.id]) {
      if (a.reach === undefined) continue;
      const cs = b.cycleStart(a, T);
      const kMax = Math.floor((T - cs) / a.atk - HIT);
      for (let k = Math.max(0, kMax - 1); k <= kMax; k++) {
        const age = T - (cs + a.atk * (k + HIT));
        if (age < 0 || age >= 0.8 || cs + a.atk * (k + HIT) < a.reach) continue;
        const [kind, dmg] = b.hit(a, s, k);
        if (kind === 0) put(fx, n++, "block", u.x + 0.12, u.y, 0.85, age / 0.8, s.side);
        else put(fx, n++, kind === 2 ? "crit" : "hit", u.x, u.y, kind === 2 ? 1.08 : 0.78, age / 0.8, s.side, String(dmg));
      }
    }
    // 砸城门的每一击
    if (s.gate && s.reach !== undefined && T >= s.reach && T < b.brokenAt) {
      const cs = b.cycleStart(s, T);
      const kMax = Math.floor((T - cs) / s.atk - HIT);
      for (let k = Math.max(0, kMax - 1); k <= kMax; k++) {
        const age = T - (cs + s.atk * (k + HIT));
        if (age >= 0 && age < 0.8) {
          const dmg = Math.round(DMG[s.weapon] * (0.85 + 0.3 * hash2(k, s.id)));
          put(fx, n++, "hit", b.gateX + 0.04, s.y, 1.05, age / 0.8, 1, String(dmg));
        }
      }
    }
  }
  for (const o of b.orders) {
    const age = T - o.t;
    if (age >= 0 && age < 2.2) put(fx, n++, "order", o.x, o.y, 1.9, age / 2.2, o.side, o.text);
  }
  if (b.gateX < 90 && T >= b.brokenAt && T - b.brokenAt < 1.3) put(fx, n++, "break", b.gateX, 3, 1.1, (T - b.brokenAt) / 1.3, 0);
  fx.length = n;
}

/** 往第 i 个槽位写一条特效（槽位不够就新造一个） */
function put(fx: ViewFx[], i: number, kind: ViewFx["kind"], x: number, y: number, z: number, t: number, side: 0 | 1, text?: string): void {
  const f = fx[i];
  if (!f) {
    fx[i] = { kind, x, y, z, t, side, text };
    return;
  }
  f.kind = kind;
  f.x = x;
  f.y = y;
  f.z = z;
  f.t = t;
  f.side = side;
  f.text = text;
}

/** T 时刻还在飞的箭：抛体，从弓手手边飞到靶区里随机一点 */
export function collectArrows(b: FakeBattle, T: number): void {
  const list = b.view.arrows;
  list.length = 0;
  const g = 6.5;
  for (const s of b.list) {
    if (!s.shoot) continue;
    const start = s.shootFrom ?? 1;
    const kMax = Math.floor((T - start) / PERIOD.bow);
    const u = b.all[s.id];
    const dir = s.side === 0 ? 1 : -1;
    for (let k = Math.max(0, kMax - 1); k <= kMax; k++) {
      const age = T - (start + k * PERIOD.bow);
      const [tx, ty0, ty1, tz] = s.shoot;
      const x0 = u.x + dir * 0.45;
      const z0 = u.z + 0.95;
      const dx = Math.abs(tx + (hash2(k, s.id * 3) - 0.5) * 1.6 - x0);
      const tf = 0.72 + dx * 0.028;
      const y0 = u.y;
      const ty = ty0 + hash2(k + 91, s.id) * (ty1 - ty0);
      if (age < 0 || age >= tf) continue;
      const vz = (tz - z0 + 0.5 * g * tf * tf) / tf;
      let a = ARROWS[list.length];
      if (!a) {
        a = { x: 0, y: 0, z: 0, vx: 0, vz: 0 };
        ARROWS[list.length] = a;
      }
      a.x = x0 + dir * (dx / tf) * age;
      a.y = y0 + (ty - y0) * (age / tf);
      a.z = z0 + vz * age - 0.5 * g * age * age;
      a.vx = dir * (dx / tf);
      a.vz = vz - g * age;
      list.push(a);
    }
  }
}
