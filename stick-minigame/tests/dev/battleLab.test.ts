import { it } from "vitest";
import { SCENARIOS } from "./battleScenarios";
import { runBattle, type BattleSpec } from "@/core/battle";

/** 跑 n 场，打印攻方胜率、均时与时长区间、收束方式分布 */
function rate(name: string, make: (seed: number) => BattleSpec, n = 40) {
  let win = 0;
  let dur = 0;
  const reasons: Record<string, number> = {};
  const ds: number[] = [];
  for (let seed = 1; seed <= n; seed++) {
    const r = runBattle(make(seed));
    if (r.winner === 0) win++;
    dur += r.duration;
    ds.push(r.duration);
    reasons[r.reason] = (reasons[r.reason] ?? 0) + 1;
  }
  ds.sort((a, b) => a - b);
  console.log(
    `${name.padEnd(14)} 攻方胜 ${(win / n * 100).toFixed(0)}%  均时 ${(dur / n).toFixed(1)}s [${ds[0].toFixed(0)}~${ds[ds.length - 1].toFixed(0)}]  ${JSON.stringify(reasons)}`,
  );
}

const N: Record<string, number> = { "16v16": 24, "12v12": 24, "弓对农具": 10, "弓对剑": 10, "剑弓攻-剑守": 20, "剑攻-剑弓守": 20, "要塞-重兵": 10, 城镇: 6 };

it("battleLab", () => {
  for (const [name, make] of Object.entries(SCENARIOS)) rate(name, make, N[name] ?? 40);
});
