/* 军备与一场试炼——常备军的编班、配装、复员与出征回账。
   战斗本身在 core/battle（冻结）；这里只做两头的活：把城里的人与装备编成 SideSpec 送进去，
   把 BattleResult 的伤亡、装备损耗与战利品落回城里。地图还没有，出征先打一处固定的山贼营地。 */

import { ITEMS, type ItemId } from '../catalog/items';
import { WEAPONS, ARMORS, type FighterSpec, type SquadSpec, type BattleSpec } from '../battle';
import { runBattle } from '../battle';
import type { ArmyLast, GameState, Org, Person } from '../state/types';
import { fail, ok, type Result } from '../util/result';
import { orgsOfTpl } from '../org/base';
import { idlePeople, removePerson } from '../org/people';
import { createOrgAt, putPerson, removeMember, report } from '../org/ops';

/** 一顿饭的军粮：配装与战利品都从仓库现取现付 */
const LOOT: { id: ItemId; amount: number }[] = [
  { id: 'iron_ore', amount: 10 },
  { id: 'crop', amount: 25 },
  { id: 'sword', amount: 1 },
];

/** 一位兵在界面上要看的四样 */
export interface SoldierView {
  pid: number;
  name: string;
  weapon: string;
  shield: boolean;
  armor: string;
  helm: boolean;
  injured: number;
}

export interface SquadView {
  id: number;
  name: string;
  leader: string;
  soldiers: SoldierView[];
}

export interface ArmyView {
  has: boolean;
  /** 兵营里有没有常备军；没有时说清怎么来 */
  why: string;
  squads: SquadView[];
  total: number;
  armed: number;
  injured: number;
  /** 训练营进度（挂在常备军训练槽里的那支） */
  train: { lv: number; prog: number } | null;
  last: ArmyLast | null;
  /** 还要休整多少游戏时；0＝随时能出征 */
  rest: number;
  canMuster: boolean;
  canEquip: boolean;
  canTrial: boolean;
}

export const armyOf = (s: GameState): Org | undefined => orgsOfTpl(s, 'army')[0];

/** 常备军下辖的班（入驻在 squad1..3 里的小组织） */
export function squadsOf(s: GameState): Org[] {
  const army = armyOf(s);
  if (!army) return [];
  return Object.entries(army.slots)
    .filter(([id, sl]) => id.startsWith('squad') && sl.inst !== 0)
    .map(([, sl]) => s.orgs[sl.inst])
    .filter((o): o is Org => !!o);
}

/** 直接按组织树取人：班里的班长与兵 */
const peopleOf = (s: GameState, squad: Org): Person[] => {
  const out: Person[] = [];
  for (const sl of Object.values(squad.slots)) {
    for (const pid of sl.persons) {
      const p = s.people[pid];
      if (p) out.push(p);
    }
  }
  return out;
};

const gearName = (p: Person): string => {
  const w = p.gear.weapon;
  if (w === 'sword' || w === 'spear' || w === 'bow') return WEAPONS[w].name;
  return '徒手';
};

export function armyView(s: GameState): ArmyView {
  const army = armyOf(s);
  const squads = squadsOf(s);
  const views: SquadView[] = squads.map(org => {
    const leader = s.people[org.slots.leader?.persons[0] ?? -1]?.name ?? '（缺班长）';
    const soldiers = peopleOf(s, org)
      .filter(p => p.id !== org.slots.leader?.persons[0])
      .map(p => ({
        pid: p.id,
        name: p.name,
        weapon: gearName(p),
        shield: p.gear.shield,
        armor: p.gear.armor ? (ARMORS[p.gear.armor as 'padded_armor' | 'lamellar']?.name ?? '') : '',
        helm: p.gear.helm,
        injured: p.injured,
      }));
    return { id: org.id, name: org.name, leader, soldiers };
  });
  const all = squads.flatMap(sq => peopleOf(s, sq));
  const soldierRoom = squads.reduce((n, q) => n + (q.slots.soldier?.persons.length ?? 0), 0) < (squads.length ? squads.length * 7 : 1) || squads.length < 3;
  const trainOrg = army ? Object.values(army.slots).map(sl => (sl.inst ? s.orgs[sl.inst] : undefined)).find(o => o?.tpl === 'training_camp') : undefined;
  return {
    has: !!army,
    why: army ? '' : '先在兵营里成立常备军（市政厅的军事岗有人后，引导会带你建）',
    squads: views,
    total: all.length,
    armed: all.filter(p => !!p.gear.weapon).length,
    injured: all.filter(p => p.injured > 0).length,
    train: trainOrg ? { lv: trainOrg.trainLv, prog: trainOrg.trainProg } : null,
    last: s.army.last ?? null,
    rest: Math.max(0, Math.ceil((s.army.readyAt ?? 0) - s.hours)),
    canMuster: !!army && idlePeople(s).length > 0 && soldierRoom,
    canEquip: (['sword', 'spear', 'bow'] as ItemId[]).some(id => (s.res[id] ?? 0) >= 1),
    canTrial: all.some(p => p.injured <= 0) && (s.army.readyAt ?? 0) <= s.hours,
  };
}

/** 编班：没有班就先立一班（拉一个待业者当班长），再拿待业者把各班的兵位补满。 */
export function muster(s: GameState): Result {
  const army = armyOf(s);
  if (!army) return fail('还没有常备军');
  let squads = squadsOf(s);
  let added = 0;
  const idle = () => idlePeople(s);
  if (!squads.length) {
    const slot = ['squad1', 'squad2', 'squad3'].find(id => army.slots[id] && army.slots[id].inst === 0);
    if (!slot) return fail('常备军没有空着的班位');
    const pid = idle()[0];
    if (pid === undefined) return fail('无待业者可派——先从岗位上撤人，或等移民');
    const squad = createOrgAt(s, army, slot, 'squad', pid);
    report(s, `常备军立了${squad.name}`, 'good');
    squads = squadsOf(s);
    added++;
  }
  for (const squad of squads) {
    const room = 7 - (squad.slots.soldier?.persons.length ?? 0);
    for (let i = 0; i < room; i++) {
      const pid = idle()[0];
      if (pid === undefined) break;
      if (putPerson(s, squad, 'soldier', pid, true).ok) added++;
    }
  }
  if (!added) return fail('没有待业者可编进班——先从岗位上撤人，或等移民');
  report(s, `${added} 人编进常备军`, 'good');
  return ok;
}

/** 配装：按剑→矛→弓的顺序从仓库现取，副手盾、甲、盔也一并发；箭给一壶。 */
export function equipArmy(s: GameState): Result {
  const squads = squadsOf(s);
  if (!squads.length) return fail('还没有班');
  let armed = 0;
  let gear = 0;
  const take = (id: ItemId, n = 1): boolean => {
    if ((s.res[id] ?? 0) < n) return false;
    s.res[id] = (s.res[id] ?? 0) - n;
    return true;
  };
  for (const squad of squads) {
    for (const p of peopleOf(s, squad)) {
      if (p.injured > 0) continue;
      if (!p.gear.weapon) {
        if (take('sword')) p.gear.weapon = 'sword';
        else if (take('spear')) p.gear.weapon = 'spear';
        else if (take('bow') && take('arrow', 10)) {
          p.gear.weapon = 'bow';
          p.gear.ammo = 10;
        }
        if (p.gear.weapon) armed++;
      }
      if (!p.gear.shield && take('shield')) {
        p.gear.shield = true;
        gear++;
      }
      if (!p.gear.armor) {
        if (take('lamellar')) {
          p.gear.armor = 'lamellar';
          gear++;
        } else if (take('padded_armor')) {
          p.gear.armor = 'padded_armor';
          gear++;
        }
      }
      if (!p.gear.helm && take('helm')) {
        p.gear.helm = true;
        gear++;
      }
    }
  }
  if (!armed && !gear) return fail('仓库里没有可发的兵器与护具——先让锻造坊打些剑、矛、箭头');
  report(s, `配装：${armed} 人领了兵器${gear ? `，${gear} 件护具` : ''}`, 'good');
  return ok;
}

/** 复员：班里的兵回待业，编制与班号留着 */
export function releaseArmy(s: GameState): Result {
  const squads = squadsOf(s);
  if (!squads.length) return fail('还没有班');
  let n = 0;
  for (const squad of squads) {
    for (const [slot, seat] of Object.entries(squad.slots)) {
      for (const pid of [...seat.persons]) {
        removeMember(s, squad, slot, pid);
        n++;
      }
    }
  }
  if (!n) return fail('班里本来就没人');
  report(s, `${n} 人复员回城`, 'good');
  return ok;
}

const fighter = (p: Person): FighterSpec => ({
  pid: p.id,
  name: p.name || '村民',
  attr: { ...p.attr },
  gear: { ...p.gear },
  hpRatio: p.injured > 0 ? 0.7 : 1,
});

/** 把城里的人编成一方的编队；缺班长时第一个兵顶上 */
function sideOf(s: GameState): { side: BattleSpec['attacker']; names: Map<number, Person> } | null {
  const army = armyOf(s);
  const names = new Map<number, Person>();
  const squads: SquadSpec[] = [];
  for (const squad of squadsOf(s)) {
    const ps = peopleOf(s, squad).filter(p => p.injured <= 0);
    if (!ps.length) continue;
    const leaderPid = squad.slots.leader?.persons[0] ?? -1;
    const members = ps.map(fighter);
    const leader = Math.max(0, ps.findIndex(p => p.id === leaderPid));
    for (const p of ps) names.set(p.id, p);
    squads.push({ name: squad.name, members, leader });
  }
  if (!squads.length) return null;
  const command = army ? army.slots.command?.persons[0] : undefined;
  const cp = command ? s.people[command] : undefined;
  return { side: { squads, commander: cp ? fighter(cp) : undefined }, names };
}

/** 山贼营地：四个拿农具的匪兵，头目壮一点。地图做出来之前的固定试炼 */
function bandits(): BattleSpec['defender'] {
  const base = { str: 4, int: 3, agi: 4, cft: 3, cmd: 2 };
  const members: FighterSpec[] = [
    { pid: 0, name: '山贼头目', attr: { ...base, str: 6, cmd: 5 }, militia: true },
    { pid: 0, name: '山贼甲', attr: { ...base }, militia: true },
    { pid: 0, name: '山贼乙', attr: { ...base }, militia: true },
    { pid: 0, name: '山贼丙', attr: { ...base, str: 3, agi: 5 }, militia: true },
  ];
  return { squads: [{ name: '山贼', members, leader: 0 }], personality: 'aggressive', defaultOrder: 'hold' };
}

export type TrialOutcome = Result & { report?: ArmyLast };

/** 出征试炼：无头打完，把伤亡、装备损耗与战利品落回城里，返回战报 */
export function runTrial(s: GameState): TrialOutcome {
  const rest = (s.army.readyAt ?? 0) - s.hours;
  if (rest > 0.5) return fail(`队伍在休整——还要约 ${Math.ceil(rest)} 时`);
  const ours = sideOf(s);
  if (!ours) return fail('没有能上阵的兵——先编班');
  const seed = (Math.floor(s.hours * 131) + s.seed * 17) | 0;
  const spec: BattleSpec = { seed, form: 'camp', attacker: ours.side, defender: bandits(), timeLimit: 120, auto: [true, true] };
  const result = runBattle(spec);
  const won = result.winner === 0;
  const loot: ArmyLast['loot'] = [];
  if (won) {
    for (const l of LOOT) {
      s.res[l.id] = (s.res[l.id] ?? 0) + l.amount;
      loot.push({ id: l.id, name: ITEMS[l.id].name, amount: l.amount });
    }
  }
  // 回账：阵亡的从城里删掉；活下来的带伤，打没的盾/甲跟着掉
  for (const o of result.outcomes) {
    if (o.side !== 0 || o.pid <= 0) continue;
    const p = s.people[o.pid];
    if (!p) continue;
    if (o.outcome === 'dead') {
      removePerson(s, o.pid, 'died');
      continue;
    }
    if (!o.shield) p.gear.shield = false;
    if (!o.armor) p.gear.armor = null;
    if (p.gear.weapon === 'bow') p.gear.ammo = o.ammo;
    if (o.outcome === 'departed' || o.hp < o.hpMax * 0.55) p.injured = Math.max(p.injured, 18 + Math.round((1 - o.hp / Math.max(1, o.hpMax)) * 36));
  }
  const mine = result.outcomes.filter(o => o.side === 0).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const theirs = result.outcomes.filter(o => o.side === 1).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const notes = result.log.filter(e => e.kind !== 'start' && e.kind !== 'order').slice(-6).map(e => e.text);
  const last: ArmyLast = { won, title: '山贼营地', at: s.hours, duration: result.duration, commander: ours.side.commander?.name, ours: mine, theirs, loot, notes };
  s.army.last = last;
  s.army.readyAt = s.hours + 12;
  const lost = mine.filter(o => o.outcome === 'dead').length;
  report(s, won ? `打赢了山贼营地：歼敌 ${theirs.filter(o => o.outcome === 'dead').length} 人${lost ? `，折了 ${lost} 人` : '，没折人'}` : `山贼营地没打下来${lost ? `，折了 ${lost} 人` : ''}`, won ? 'good' : 'bad');
  return { ok: true, report: last };
}
