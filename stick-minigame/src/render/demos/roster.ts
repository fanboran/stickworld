/* 假战场的角色表与布景——四种战形各摆一桌。
   野战与营地同一套阵：守方三排在阵地上，攻方前排逐列对上、二排在后面等位、弓手在后方抛箭、
   传令兵在指挥官与班长之间来回跑；营地多一道拒马，攻方从口子里穿过去再散开。
   要塞：攻方先砸城门，墙上的弓手朝下放箭；破门后冲进院里接战。
   城镇：守方且战且退，从第一道街口退到第二道，最后退守指挥所；攻方一路追过去占点。
   谁几时倒地、谁溃逃、谁后撤都写在这里，为的是让 ?t=12 那一帧里该有的都有。 */

import type { ArmorId, ViewObstacle, ViewSquad, WeaponId } from "../battleView";
import { hash2 } from "../sketch";
import { PERIOD } from "./rules";
import type { BattleForm, Roster, Spec } from "./script";

interface Kit {
  weapon: WeaponId;
  shield?: boolean;
  armor?: ArmorId | null;
  helm?: boolean;
}

/** 近战的几种行头 */
const M: Kit[] = [
  { weapon: "sword", shield: true, armor: "lamellar", helm: true },
  { weapon: "sword", armor: "padded_armor" },
  { weapon: "spear", shield: true, armor: "lamellar" },
  { weapon: "spear" },
  { weapon: "tool" },
  { weapon: "fist" },
  { weapon: "tool", armor: "padded_armor", helm: true },
  { weapon: "sword" },
];
const BOW: Kit = { weapon: "bow", armor: "padded_armor" };
const CLUB: Kit = { weapon: "giant_club" };

function make(id: number, side: 0 | 1, kit: Kit, o: Partial<Spec>): Spec {
  return {
    id, side, weapon: kit.weapon, shield: !!kit.shield, armor: kit.armor ?? null, helm: !!kit.helm, giant: false, role: "soldier",
    y: 3, enter: 0, from: o.home ?? 0, home: 0, atk: PERIOD[kit.weapon], phase: hash2(id, 77), hpMax: 84 + Math.round(hash2(id, 78) * 30),
    ...o,
  };
}

const SQUADS = (l0: number, l1: number, e0: number, e1: number): ViewSquad[] => [
  { id: 0, side: 0, leader: l0, state: "fighting", morale: 100, order: "进攻" },
  { id: 1, side: 0, leader: l1, state: "fighting", morale: 100, order: "坚守" },
  { id: 2, side: 1, leader: e0, state: "fighting", morale: 100, order: "固守" },
  { id: 3, side: 1, leader: e1, state: "fighting", morale: 100, order: "撤退" },
];

/** 野战 / 营地 / 城镇共用的列阵 */
function lineup(form: "field" | "camp" | "town"): Roster {
  const town = form === "town";
  const L = town ? [2.2, 2.5, 2.85, 3.15, 3.45, 3.8, 4.0] : [0.8, 1.6, 2.4, 3.0, 3.6, 4.4, 5.2];
  const H0 = town ? 30.0 : form === "camp" ? 45.9 : 45.6;
  const from0 = town ? 22.6 : 30;
  // 守方的退守：城镇两道街口，其余只在被打退时挪一小步
  const phases: [number, number][] = town ? [[15, 42.0], [31, 54.3]] : [[13.5, H0 + 0.6]];
  const passes = [2.0, 4.0, 5.85, 0.15];
  const pass = (id: number): number | undefined => (form === "camp" ? passes[id % 4] : undefined);
  const s: Spec[] = [];

  // ── 守方 ──
  for (let i = 0; i < 7; i++) {
    s.push(make(30 + i, 1, M[(i * 3 + 2) % 8], {
      y: L[i], home: H0, phases,
      dieAt: i === 0 ? 9.3 : i === 3 ? 10.2 : i === 5 ? 11.4 : i === 6 ? 10.5 : undefined,
      routAt: i === 1 ? 11.3 : i === 6 ? 12.7 : undefined,
    }));
  }
  for (let i = 0; i < 6; i++) s.push(make(37 + i, 1, M[(i * 5 + 1) % 8], { y: L[i] + 0.02, home: H0 + 0.95, phases, dieAt: i === 2 ? 12.9 : undefined }));
  for (let i = 0; i < 4; i++) s.push(make(50 + i, 1, M[(i * 3 + 5) % 8], { y: L[i] + 0.03, home: H0 + 1.9, phases }));
  s.push(make(43, 1, CLUB, { y: town ? 3.3 : 0.42, home: H0 + 0.1, phases, giant: true, hpMax: 420, victim: undefined, dieAt: 15.5 }));
  s.push(make(44, 1, M[0], { y: L[1], home: H0 + 0.95, phases, role: "leader" }));
  s.push(make(45, 1, M[4], { y: L[5], home: H0 + 0.95, phases, role: "leader", routAt: 11.0 }));
  s.push(make(46, 1, M[0], { y: L[3], home: H0 + 3.4, phases, role: "commander", hpMax: 150 }));
  const ty: [number, number, number, number] = [H0 - 2.4, 0.6, 5.6, 0.9];
  [1.2, 3.0, 4.8].forEach((y, k) => s.push(make(47 + k, 1, BOW, { y, home: H0 + 2.5, phases, shoot: ty, shootFrom: 6.5 + k * 0.6, aim: 0.12 })));

  // ── 攻方 ──
  const FRONT = [M[0], M[3], M[4], M[0], M[5], M[2], M[7]];
  for (let i = 0; i < 7; i++) {
    s.push(make(i, 0, FRONT[i], {
      y: L[i], victim: 30 + i, from: from0 - i * 0.5, enter: 0.3 + i * 0.45, passY: pass(i),
      dieAt: i === 2 ? 10.7 : i === 4 ? 11.55 : undefined, leaveAt: i === 6 ? 11.6 : undefined,
      controlled: i === 3, role: i === 5 ? "leader" : i === 0 ? "leader" : "soldier",
    }));
  }
  for (let i = 0; i < 6; i++) {
    s.push(make(7 + i, 0, M[(i * 3 + 1) % 8], { y: L[i] + 0.02, victim: 37 + i, queue: i, from: from0 - i * 0.4, enter: 1.9 + i * 0.4, passY: pass(7 + i) }));
  }
  const ay = [1.3, 2.7, 3.5, 4.7];
  [0, 1, 2, 3].forEach(k => {
    s.push(make(13 + k, 0, BOW, {
      y: town ? [2.35, 2.9, 3.3, 3.9][k] : ay[k], home: (town ? 23.6 : 38.4) + k * 0.6, from: from0 - 1, enter: 0.2 + k * 0.4,
      shoot: [H0 - 0.4, 0.6, 5.6, 0.9], shootFrom: 4.6 + k * 0.5, aim: 0.2,
    }));
  });
  s.push(make(18, 0, M[7], { y: L[3] + 0.6, home: from0 + 5.4, from: from0 - 1.5, enter: 0.1, role: "commander", hpMax: 150 }));
  s.push(make(19, 0, M[7], { y: L[3] + 0.7, home: 0, from: 0, enter: 1.6, errand: [from0 + 6.0, H0 - 2.0, 5.4] }));
  s.push(make(20, 0, CLUB, { y: town ? 3.3 : 0.45, victim: 43, from: from0 - 2.4, enter: 1.2, giant: true, hpMax: 420, passY: pass(20), dieAt: 16.8 }));
  const LATE = [M[4], M[1], M[6]];
  for (let k = 0; k < 3; k++) {
    s.push(make(21 + k, 0, LATE[k], { y: L[1 + k * 2] + 0.04, victim: 50 + k, from: (town ? 25 : 33) - k * 0.7, enter: 10.4 + k * 0.5, passY: pass(21 + k) }));
  }
  for (let k = 0; k < 4; k++) {
    s.push(make(24 + k, 0, M[(k * 5 + 6) % 8], { y: L[k + 1] + 0.03, victim: 40 + k, queue: 7 + k, from: from0 - 1 - k * 0.4, enter: 4.2 + k * 0.5, passY: pass(24 + k) }));
  }

  let obstacles: ViewObstacle[] = [];
  if (form === "camp") {
    obstacles = [0.3, 2.3, 4.3].map(y => ({ kind: "chevaux" as const, x: 43, y, w: 1.2, h: 1.4, tall: 1 }));
  } else if (town) {
    const houses: [number, number, number, number][] = [[16, 0, 5, 1.9], [16, 4.3, 5, 1.7], [33, 0, 5, 1.7], [33, 4.2, 5, 1.8], [46, 0, 4, 2.2], [46, 4.3, 4, 1.7]];
    obstacles = houses.map(([x, y, w, h]) => ({ kind: "house" as const, x, y, w, h, tall: 2.4 }));
    obstacles.push({ kind: "post", x: 56, y: 3, w: 0, h: 0, tall: 2, r: 2.5 });
  }
  const cmd = from0 + 5.4;
  return {
    specs: s, obstacles, gateX: NaN, squads: SQUADS(5, 0, 44, 45),
    orders: [{ t: 2.2, side: 0, text: "进攻", x: cmd, y: L[3] + 0.6 }, { t: 9.6, side: 1, text: "压上", x: H0 + 3.4, y: L[3] }, { t: 14.4, side: 0, text: "冲锋", x: cmd, y: L[3] + 0.6 }],
  };
}

/** 要塞：城墙＋城门＋箭塔；攻方砸门，墙头守军放箭，破门后进院接战 */
function fortress(): Roster {
  const G = 51.7;
  const s: Spec[] = [];
  const wl = [0.9, 1.6, 4.4, 5.1];
  wl.forEach((y, k) => s.push(make(30 + k, 1, BOW, { y, home: 52, onWall: 3.2, shoot: [G - 1.3, 2.35, 3.75, 0.9], shootFrom: 2.6 + k * 0.6, aim: -1.1 })));
  const cy = [2.7, 3.3, 2.7, 3.3];
  for (let i = 0; i < 4; i++) s.push(make(34 + i, 1, M[(i * 3 + 2) % 8], { y: cy[i], home: 55.7, dieAt: i === 1 ? 23.5 : undefined }));
  for (let i = 0; i < 4; i++) s.push(make(38 + i, 1, M[(i * 5 + 4) % 8], { y: i % 2 ? 2.95 : 3.1, home: 56.7 }));
  for (let k = 0; k < 2; k++) s.push(make(42 + k, 1, BOW, { y: k ? 3.4 : 2.6, home: 58, shoot: [G - 1.2, 2.4, 3.7, 0.9], shootFrom: 21, aim: 0.1 }));
  s.push(make(44, 1, M[0], { y: 3.0, home: 56.2, role: "leader", routAt: 24.5 }));
  s.push(make(45, 1, M[4], { y: 2.75, home: 57.6, role: "leader", routAt: 22.6 }));
  s.push(make(46, 1, M[0], { y: 3.05, home: 58.6, role: "commander", hpMax: 150 }));

  const HIT_KITS = [M[0], M[4], M[7], M[2]];
  const hy = [2.5, 2.85, 3.2, 3.5];
  for (let i = 0; i < 4; i++) {
    s.push(make(i, 0, HIT_KITS[i], { y: hy[i], gate: true, victim: 34 + i, from: 48.6 - i * 0.4, enter: 0.3 + i * 0.3, controlled: i === 0, role: i === 2 ? "leader" : "soldier", dieAt: i === 3 ? 11.4 : undefined }));
  }
  const qy = [2.4, 2.7, 3.05, 3.4];
  for (let i = 0; i < 4; i++) {
    s.push(make(4 + i, 0, M[(i * 3 + 1) % 8], { y: qy[i], gate: true, victim: 38 + i, queue: i, from: 48.0 - i * 0.3, enter: 1.2 + i * 0.35, role: i === 1 ? "leader" : "soldier" }));
  }
  for (let i = 0; i < 4; i++) s.push(make(8 + i, 0, M[(i * 5 + 6) % 8], { y: qy[i] + 0.02, gate: true, victim: 42 + i, queue: 4 + i, from: 47.4 - i * 0.3, enter: 3.0 + i * 0.4 }));
  s.push(make(20, 0, CLUB, { y: 3.05, gate: true, victim: 35, from: 46.6, enter: 1.0, giant: true, hpMax: 420 }));
  [1.3, 4.9, 5.4].forEach((y, k) => s.push(make(13 + k, 0, BOW, { y, home: 47.5 + k * 0.5, from: 45, enter: 0.2 + k * 0.4, shoot: [G + 0.2, 0.7, 5.3, 4.0], shootFrom: 4.0 + k * 0.5, aim: 0.55 })));
  s.push(make(18, 0, M[7], { y: 3.0, home: 45.6, from: 44.2, enter: 0.1, role: "commander", hpMax: 150 }));
  s.push(make(19, 0, M[7], { y: 3.1, home: 0, from: 0, enter: 1.6, errand: [46.2, 49.5, 4.6] }));
  const obstacles: ViewObstacle[] = [
    { kind: "wall", x: G, y: 0, w: 0.6, h: 2.1, tall: 3.2 },
    { kind: "wall", x: G, y: 3.9, w: 0.6, h: 2.1, tall: 3.2 },
    { kind: "gate", x: G, y: 2.1, w: 0.6, h: 1.8, tall: 3.2, hp: 360, hpMax: 360 },
    { kind: "tower", x: 51.5, y: 0.5, w: 1, h: 1, tall: 4.4 },
  ];
  return {
    specs: s, obstacles, gateX: G, squads: SQUADS(2, 5, 44, 45),
    orders: [{ t: 2.4, side: 0, text: "砸门", x: 45.6, y: 3.0 }, { t: 20.2, side: 0, text: "冲锋", x: 45.6, y: 3.0 }, { t: 21.6, side: 1, text: "固守", x: 58.6, y: 3.05 }],
  };
}

/** 默认破门时刻（秒）：演示页可用 ?gate= 秒数 改写，提前看破门后的样子 */
export const DEFAULT_BREAK = 19;

export function buildRoster(form: BattleForm): Roster {
  return form === "fortress" ? fortress() : lineup(form);
}
