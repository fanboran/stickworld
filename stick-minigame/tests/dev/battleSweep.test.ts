/* 参数扫掠（开发工装，不进正式测试集）——在网格上批量改手感参数跑同一组对照场景，出一张表，找同时满足各项口径的参数。
   手感参数之间有强耦合（比如箭伤经士气溃逃这条非线性放大），手调容易按下葫芦浮起瓢，用表说话。
   用法：npm run test:dev（全跑）
         SWEEP=矛 N=40 npx vitest run --config vitest.dev.config.ts tests/dev/battleSweep.test.ts   只跑"矛"这组，每格 40 场
   改扫掠的参数、网格与口径：改下面的 SWEEPS（场景在 battleScenarios.ts）。 */
import { it } from "vitest";
import { KNOBS, WEAPONS, type WeaponDef } from "@/core/battle/catalog";
import { runBattle } from "@/core/battle";
import { SCENARIOS } from "./battleScenarios";

const knobs = KNOBS as unknown as { bow: { spread0: number; spreadPer: number; stand: number } };

const N = Number(process.env.N ?? 12);

/** 一次扫掠：改哪几个参数（getter/setter）、各取哪些值、回答哪几个问题 */
interface Sweep {
  title: string;
  params: { name: string; values: number[]; set: (v: number) => void; get: () => number }[];
  questions: [string, [number, number]][];
  n: number;
}

const bowSet = (k: "dmg" | "draw") => (v: number) => {
  if (WEAPONS.bow.ranged) WEAPONS.bow.ranged[k] = v;
};
const bowGet = (k: "dmg" | "draw") => () => WEAPONS.bow.ranged![k];
const spear = WEAPONS.spear as unknown as WeaponDef;

const SWEEPS: Sweep[] = [
  {
    title: "弓",
    params: [
      { name: "箭伤", values: [18], set: bowSet("dmg"), get: bowGet("dmg") },
      { name: "拉弓", values: [1.9, 2.0, 2.1], set: bowSet("draw"), get: bowGet("draw") },
      { name: "散布", values: [0.035], set: v => (knobs.bow.spreadPer = v), get: () => knobs.bow.spreadPer },
    ],
    questions: [
      ["弓对剑", [0, 0.2]],
      ["弓对农具", [0.65, 1]],
      ["剑攻-剑弓守", [0.35, 0.6]],
      ["剑弓攻-剑守", [0.5, 0.85]],
      ["8v8", [0.3, 0.7]],
    ],
    n: N,
  },
  {
    title: "矛",
    params: [
      { name: "矛间隔", values: [1.6, 1.75, 1.9], set: v => (spear.cooldown = v), get: () => spear.cooldown },
      { name: "矛触及", values: [1.5, 1.8], set: v => (spear.reach = v), get: () => spear.reach },
      { name: "突刺系数", values: [0.9, 1.3], set: v => ((KNOBS as unknown as { spear: { thrustPer: number } }).spear.thrustPer = v), get: () => (KNOBS as unknown as { spear: { thrustPer: number } }).spear.thrustPer },
    ],
    questions: [
      ["进矛守-无将", [0.55, 0.75]],
      ["冲矛守-无将", [0, 0.15]],
      ["剑对矛", [0.5, 0.7]],
      ["矛对剑", [0.3, 0.5]],
      ["8v8", [0.3, 0.7]],
    ],
    n: N,
  },
];

function runSweep(sw: Sweep): void {
  const restore = sw.params.map(p => p.get());
  console.log(`【${sw.title}】期望：${sw.questions.map(([k, [lo, hi]]) => `${k} ${lo * 100}~${hi * 100}%`).join("； ")}   每格 ${sw.n} 场`);
  console.log(sw.params.map(p => p.name.padEnd(6)).join(" ") + " | " + sw.questions.map(([k]) => k.padEnd(8)).join("| ") + "命中");
  let hits = 0;
  const combos = sw.params.reduce((acc, p) => acc.flatMap(a => p.values.map(v => [...a, v])), [ [] as number[]]);
  for (const combo of combos) {
    sw.params.forEach((p, i) => p.set(combo[i]));
    const cells: string[] = [];
    let ok = true;
    for (const [name, [lo, hi]] of sw.questions) {
      let win = 0;
      for (let seed = 1; seed <= sw.n; seed++) if (runBattle(SCENARIOS[name](seed)).winner === 0) win++;
      const r = win / sw.n;
      if (r < lo || r > hi) ok = false;
      cells.push(`${(r * 100).toFixed(0).padStart(3)}%   `.slice(0, 8));
    }
    if (ok) hits++;
    console.log(combo.map(v => v.toFixed(2).padStart(6)).join(" ") + " | " + cells.join("| ") + (ok ? " ✔" : ""));
  }
  sw.params.forEach((p, i) => p.set(restore[i]));
  console.log(`共 ${combos.length} 组，命中的 ${hits} 组`);
}

it("sweep", () => {
  const only = process.env.SWEEP;
  for (const sw of SWEEPS) if (!only || sw.title === only) runSweep(sw);
});
