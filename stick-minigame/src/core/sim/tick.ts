/* 固定步长主循环——一拍 0.1 时（×1 速下 10 拍/秒）。
   各系统的先后是有讲究的：先通报（借走信使）→ 采集（场地堆进账）→ 搬运（场地堆出账）→ 制造（仓库进出）
   → 施工与筹建 → 人事 → 训练与科研。
   离线补算与快进走同一条 advance：同一存档、同一步数，结果逐位相同。 */

import type { GameState } from '../state/types';
import { orgsOfTpl } from '../org/base';
import { beginTick, commitRates, type TickCtx } from './ctx';
import { runNotify } from './notify';
import { runGather } from './gather';
import { runHaul } from './haul';
import { runCraft } from './craft';
import { runConstruct, runOrgTasks } from './construct';
import { runHr } from './hr';
import { runAutonomy } from './autonomy';
import { runResearch, runTraining } from './learning';
import { runMarket } from './market';
import { runCourt } from './court';
import { runDaily } from './daily';
import { runWorld } from './world';

/** 一拍的时长（时） */
export const TICK_H = 0.1;

/** 跑一拍。返回本拍上下文（表现层取流速与借调画动效） */
export function tick(s: GameState, dt: number): TickCtx {
  s.hours += dt;
  // 改过室内布局的坊要乱一阵：返工按时扣，空建筑也照扣（组织不在时也不会永远挂着）
  for (const list of Object.values(s.buildings)) {
    for (const inst of list) if (inst.rework) inst.rework = Math.max(0, inst.rework - dt);
  }
  // 动员兵役下，动员期间全城产率减半；常备兵役不动产率。
  // 议事厅的工班章程再乘一道：长班多出活、短班少出活（伤好得快，见 hr.recover）
  const standing = orgsOfTpl(s, 'army').some(a => a.settings.conscription === '常备兵役');
  const shift = s.charter?.shift === 'long' ? 1.12 : s.charter?.shift === 'short' ? 0.9 : 1;
  const mult = (s.army.mobilized.length > 0 && !standing ? 0.5 : 1) * shift;
  const ctx = beginTick(s, dt, mult);
  runNotify(ctx);
  runGather(ctx);
  runHaul(ctx);
  runCraft(ctx);
  runMarket(s);
  runCourt(s);
  runConstruct(ctx);
  runOrgTasks(ctx);
  runHr(ctx);
  runAutonomy(ctx);
  runTraining(ctx);
  runResearch(ctx);
  runWorld(ctx);
  // 每日任务放最后：读取本拍结束时的账（新落成的建筑、新上岗的人都在内）
  runDaily(s);
  commitRates(ctx);
  return ctx;
}

/** 推进 hours 时（按 step 分拍，四舍五入到整拍）。返回跑了几拍 */
export function advance(s: GameState, hours: number, step = TICK_H): number {
  const n = Math.max(0, Math.round(hours / step));
  for (let i = 0; i < n; i++) tick(s, step);
  return n;
}
