/* 追一场仗（开发工装，不进正式测试集）——把指定场景的某一场逐拍打印出来，看每个人在干什么。
   用法：
     npx vitest run --config vitest.dev.config.ts tests/dev/battleTrace.test.ts
   用环境变量选场景与粒度（见 SCENARIOS 的键）：
     TRACE=弓对剑 SEED=4 EVERY=2 UNITS=1     每 2 秒一行战局摘要，并逐人打印
     TRACE=16v16 SEED=7 EVERY=5              只看战局摘要与事件
   */
import { it } from "vitest";
import { createBattle, step, type BattleState } from "@/core/battle";
import { SCENARIOS } from "./battleScenarios";

const env = process.env;
const name = env.TRACE ?? "8v8";
const seed = Number(env.SEED ?? 1);
const every = Number(env.EVERY ?? 2);
const units = env.UNITS === "1";

it(`追踪：${name} seed=${seed}`, () => {
  const make = SCENARIOS[name];
  if (!make) throw new Error(`没有这个场景：${name}。可用：${Object.keys(SCENARIOS).join(" ")}`);
  const s: BattleState = createBattle(make(seed));
  let next = 0;
  let lastFx = 0;
  const tag = (u: BattleState["units"][number]): string => `${u.side === 0 ? "攻" : "守"}${u.role === "commander" ? "帅" : u.name}`;
  for (let t = 0; t < 3000 && !s.over; t++) {
    step(s);
    for (; lastFx < s.fx.length; lastFx++) {
      const f = s.fx[lastFx];
      if (f.kind === "hit" || f.kind === "crit") {
        const v = s.units.find(u => Math.abs(u.x - f.x) < 1e-6 && Math.abs(u.y - f.y) < 1e-6 && u.side === f.side && u.state !== "dead");
        console.log(`    t=${s.t.toFixed(2)} ${f.kind === "crit" ? "重击" : "命中"} ${v ? tag(v) : "?"} -${f.text}`);
      }
      if (f.kind === "death") {
        const v = s.units.find(u => Math.abs(u.x - f.x) < 1e-6 && Math.abs(u.y - f.y) < 1e-6 && u.side === f.side && u.state === "dead");
        console.log(`    t=${s.t.toFixed(2)} 阵亡 ${v ? tag(v) : "?"}`);
      }
    }
    if (s.t < next) continue;
    next += every;
    const count = (side: 0 | 1, states: string) => {
      const c: Record<string, number> = {};
      for (const u of s.units) {
        if (u.side !== side || u.squad < 0) continue;
        if (u.state === "dead") continue;
        c[u.state] = (c[u.state] ?? 0) + 1;
      }
      return states.split(",").map(k => `${k}${c[k] ?? 0}`).join(" ");
    };
    const live = (side: 0 | 1) => s.units.filter(u => u.side === side && u.squad >= 0 && u.state !== "dead" && u.state !== "departed");
    const span = (side: 0 | 1) => {
      const xs = live(side).map(u => u.x).sort((a, b) => a - b);
      return xs.length ? `${xs[0].toFixed(0)}~${xs[xs.length - 1].toFixed(0)}` : "-";
    };
    const hp = (side: 0 | 1) => (live(side).length ? Math.round(live(side).reduce((a, u) => a + u.hp, 0) / live(side).length) : 0);
    console.log(
      `t=${s.t.toFixed(1)} 攻[${count(0, "enter,ready,fight,runner,routing")} 均${hp(0)} x${span(0)}] 守[${count(1, "ready,fight,runner,routing")} 均${hp(1)} x${span(1)}] 令 攻${s.sides[0].order}/守${s.sides[1].order}${s.sides[1].pinned ? "(压)" : ""} 班 ${s.squads.map(q => `${q.side}${q.state.slice(0, 4)}/${q.order[0]}/${Math.round(q.morale + q.shock)}`).join(" ")}`,
    );
    if (!units) continue;
    for (const u of s.units) {
      if (u.state === "dead" || u.state === "departed") continue;
      const tg = u.target === -2 ? "门" : u.target >= 0 ? tag(s.units[u.target]) : "-";
      console.log(
        `    ${tag(u)} ${u.state} 令=${u.order} 目标=${tg} x=${u.x.toFixed(2)} y=${u.y.toFixed(2)} v=${u.vx.toFixed(1)},${u.vy.toFixed(1)} hp=${u.hp.toFixed(0)} 箭=${u.ammo} atk=${u.atk.phase} cd=${u.cooldown.toFixed(2)} 目标点=${u.goalX.toFixed(2)},${u.goalY.toFixed(2)}${u.braced < 1 ? ` 站定${u.braced.toFixed(2)}` : ""}${u.thrust > 0 ? ` 突刺×${(1 + 1.0 * u.thrust).toFixed(1)}` : ""}${u.task ? ` 任务=${u.task.order}` : ""}`,
      );
    }
  }
  console.log(`结束 ${JSON.stringify(s.over)} t=${s.t.toFixed(1)}`);
  for (const l of s.log) if (l.kind !== "leader_down") console.log(`    log ${l.t.toFixed(1)} ${l.kind} ${l.side} ${l.text}`);
});
