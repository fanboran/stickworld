/* 战斗测试的夹具——搭编制、摆装备、批量跑对局并统计胜率。
   只用对外出口（@/core/battle），不碰内部文件。 */

import {
  runBattle,
  type BattleResult, type BattleSpec, type FighterSpec, type OrderId, type Personality, type SideSpec, type SquadSpec,
} from '@/core/battle';
import type { AttrKey, Gear } from '@/core';

export type Make = (name: string) => FighterSpec;

export const attr = (v = 5): Record<AttrKey, number> => ({ str: v, int: v, agi: v, cft: v, cmd: v });

export function fighter(name: string, gear: Partial<Gear> = {}, extra: Partial<FighterSpec> = {}): FighterSpec {
  return {
    pid: 0,
    name,
    attr: attr(),
    gear: { weapon: null, shield: false, armor: null, helm: false, ammo: 0, ...gear },
    ...extra,
  };
}

export const swordsman: Make = name => fighter(name, { weapon: 'sword' });
export const spearman: Make = name => fighter(name, { weapon: 'spear' });
export const archer: Make = name => fighter(name, { weapon: 'bow', ammo: 20 });
export const militia: Make = name => fighter(name, {}, { militia: true });

export function squad(members: FighterSpec[], leader = 0): SquadSpec {
  return { members, leader };
}

/** 一队同种兵的班 */
export const troop = (n: number, make: Make, name: string): SquadSpec =>
  squad(Array.from({ length: n }, (_, i) => make(`${name}${i + 1}`)));

/** 一方：默认带一名专职指挥官（指挥 7，拿剑）；要班长兼任就传 commander: undefined */
export function side(squads: SquadSpec[], extra: Partial<SideSpec> = {}): SideSpec {
  return { squads, commander: fighter('指挥官', { weapon: 'sword' }, { attr: { ...attr(), cmd: 7 } }), ...extra };
}

export interface FieldSpec {
  attacker: SquadSpec[];
  defender: SquadSpec[];
  form?: BattleSpec['form'];
  personality?: Personality;
  order?: OrderId;
  /** 攻方不带专职指挥官（由指挥最高的班长兼任） */
  noCommander?: boolean;
}

/** 野战对局：双方都由 AI 指挥 */
export function field(f: FieldSpec): (seed: number) => BattleSpec {
  return seed => ({
    seed,
    auto: [true, true],
    form: f.form ?? 'field',
    attacker: side(f.attacker, f.noCommander ? { commander: undefined, defaultOrder: f.order } : { defaultOrder: f.order }),
    defender: side(f.defender, { personality: f.personality ?? 'balanced' }),
  });
}

export interface Batch {
  results: BattleResult[];
  /** 攻方胜率 */
  winRate: number;
  avgDuration: number;
  reasons: Record<string, number>;
}

/** 批量跑：每个 seed 一局，返回全部结算与统计 */
export function batch(make: (seed: number) => BattleSpec, seeds = 30): Batch {
  const results: BattleResult[] = [];
  const reasons: Record<string, number> = {};
  let duration = 0;
  let wins = 0;
  for (let seed = 1; seed <= seeds; seed++) {
    const r = runBattle(make(seed));
    results.push(r);
    if (r.winner === 0) wins++;
    duration += r.duration;
    reasons[r.reason] = (reasons[r.reason] ?? 0) + 1;
  }
  return { results, winRate: wins / seeds, avgDuration: duration / seeds, reasons };
}

/** 一局里某方还活着的兵数（不含指挥官） */
export const survivors = (r: BattleResult, s: 0 | 1): number =>
  r.outcomes.filter((o, i) => o.side === s && o.outcome === 'alive' && o.name !== '指挥官').length;

/** 把批量结果压成一行（测试输出用） */
export function brief(b: Batch): string {
  return `攻方胜率 ${(b.winRate * 100).toFixed(0)}%  均时 ${b.avgDuration.toFixed(1)}s  收束 ${JSON.stringify(b.reasons)}`;
}
