/* 远征据点表——城外的匪患从林边窝棚一路到铁矿山口：每处只要求先清剿过若干处不同的据点，
   难度靠敌人数、装备与属性逐级抬，缴获也逐级抬。战斗本身在 core/battle（冻结），
   这里只给"这处是什么地方、守军怎么编、打赢带回什么"。 */

import type { BattleForm, BattleSpec, FighterSpec, SquadSpec } from '../battle';
import type { ItemId } from '../catalog/items';
import { ATTR_KEYS, type AttrKey } from '../state/types';

export interface SiteDef {
  id: string;
  name: string;
  /** 一句话：这是什么地方、守军什么样 */
  desc: string;
  form: BattleForm;
  /** 已清剿过几处不同据点后才开（0＝开局就能打） */
  unlock: number;
  /** 打完后队伍要休整多少游戏时 */
  rest: number;
  /** 守军人数（含头目） */
  enemies: number;
  /** 匪兵底子属性 */
  base: Record<AttrKey, number>;
  /** 头目覆盖的属性（不写的随底子） */
  chief?: Partial<Record<AttrKey, number>>;
  /** 装备档次：农具／长矛／刀盾／老卒 */
  arm: 'tool' | 'spear' | 'sword' | 'veteran';
  /** 每次打赢的缴获 */
  loot: readonly { id: ItemId; amount: number }[];
  /** 第一次打下这处的额外缴获（图章与收藏的实物面） */
  first?: readonly { id: ItemId; amount: number }[];
}

/** 远征据点表：表序即推进顺序，unlock 是"已清剿几处"的门槛 */
export const SITES: readonly SiteDef[] = [
  {
    id: 'camp', name: '山贼营地', desc: '林边一处山贼窝棚，四个拿农具的匪兵', form: 'camp',
    unlock: 0, rest: 12, enemies: 4,
    base: { str: 4, int: 3, agi: 4, cft: 3, cmd: 2 }, chief: { str: 6, cmd: 5 }, arm: 'tool',
    loot: [{ id: 'iron_ore', amount: 10 }, { id: 'crop', amount: 25 }, { id: 'sword', amount: 1 }],
    first: [{ id: 'cloth', amount: 3 }],
  },
  {
    id: 'toll', name: '官道税卡', desc: '一伙人拦在官道上收买路钱，六个持矛的', form: 'camp',
    unlock: 1, rest: 14, enemies: 6,
    base: { str: 5, int: 4, agi: 5, cft: 4, cmd: 3 }, chief: { str: 7, cmd: 5 }, arm: 'spear',
    loot: [{ id: 'iron_ore', amount: 18 }, { id: 'crop', amount: 30 }, { id: 'plank', amount: 3 }],
    first: [{ id: 'helm', amount: 1 }, { id: 'ingot', amount: 2 }],
  },
  {
    id: 'ferry', name: '河渡匪寨', desc: '扼着渡口的九人匪寨，刀盾齐备', form: 'camp',
    unlock: 2, rest: 16, enemies: 9,
    base: { str: 5, int: 4, agi: 6, cft: 4, cmd: 3 }, chief: { str: 8, agi: 7, cmd: 5 }, arm: 'sword',
    loot: [{ id: 'iron_ore', amount: 25 }, { id: 'charcoal', amount: 10 }, { id: 'arrow', amount: 20 }],
    first: [{ id: 'padded_armor', amount: 2 }, { id: 'spear', amount: 2 }],
  },
  {
    id: 'keep', name: '山腰寨堡', desc: '石墙围着的寨堡，十二个披甲老卒据守', form: 'fortress',
    unlock: 3, rest: 20, enemies: 12,
    base: { str: 6, int: 5, agi: 6, cft: 5, cmd: 4 }, chief: { str: 9, cmd: 7 }, arm: 'veteran',
    loot: [{ id: 'iron_ore', amount: 40 }, { id: 'ingot', amount: 4 }, { id: 'nail', amount: 12 }],
    first: [{ id: 'lamellar', amount: 2 }, { id: 'shield', amount: 3 }],
  },
  {
    id: 'ruintown', name: '废镇', desc: '被匪帮占了的废镇，十六人分街把守', form: 'town',
    unlock: 4, rest: 24, enemies: 16,
    base: { str: 7, int: 5, agi: 7, cft: 5, cmd: 4 }, chief: { str: 10, cmd: 8 }, arm: 'veteran',
    loot: [{ id: 'ingot', amount: 8 }, { id: 'plate', amount: 6 }, { id: 'charcoal', amount: 20 }],
    first: [{ id: 'helm', amount: 3 }, { id: 'lamellar', amount: 2 }],
  },
  {
    id: 'mine', name: '铁矿山口', desc: '霸着矿脉的二十人悍匪，退无可退', form: 'field',
    unlock: 5, rest: 28, enemies: 20,
    base: { str: 7, int: 6, agi: 7, cft: 6, cmd: 5 }, chief: { str: 10, cmd: 9 }, arm: 'veteran',
    loot: [{ id: 'iron_ore', amount: 80 }, { id: 'ingot', amount: 10 }, { id: 'nail', amount: 20 }],
    first: [{ id: 'plate', amount: 10 }, { id: 'lamellar', amount: 3 }],
  },
];

export const siteOf = (id: string | undefined): SiteDef => SITES.find(d => d.id === id) ?? SITES[0];

/** 装备档次序：复起轮次越高，守军换装越齐 */
const ARM_RANK = ['tool', 'spear', 'sword', 'veteran'] as const;

/** 第 round 轮复起的守军：人更多、底子更硬、装备更齐、缴获更厚。
    六处全平后匪患按轮复起——难度在几轮后封顶，缴获继续涨，远征才不会打完一次就断线。
    round 从 1 起；0 即初次清剿，直接用原表。 */
export function waveSite(site: SiteDef, round: number): SiteDef {
  if (round <= 0) return site;
  const r = Math.floor(round);
  const bump = Math.min(r, 4);
  const cap = (v: number): number => Math.min(10, v + bump);
  const base = { ...site.base };
  for (const k of ATTR_KEYS) base[k] = cap(base[k]);
  const chief = site.chief ? { ...site.chief } : undefined;
  if (chief) for (const k of ATTR_KEYS) chief[k] = cap(chief[k] ?? base[k]);
  const arm = ARM_RANK[Math.min(ARM_RANK.length - 1, ARM_RANK.indexOf(site.arm) + Math.floor(r / 3))];
  const grow = 1 + Math.min(r, 8) * 0.5;
  const loot = site.loot.map(l => ({ id: l.id, amount: Math.max(1, Math.round(l.amount * grow)) }));
  return {
    ...site,
    desc: `匪患复起·第 ${r} 轮：${site.enemies + Math.min(r * 2, 14)} 人据守`,
    enemies: site.enemies + Math.min(r * 2, 14),
    base,
    chief,
    arm,
    loot,
    // 首胜额外缴获只在第一次清剿时给，复起轮次不再重复
    first: undefined,
  };
}

/** 一处据点的守军：按档次发装备，头目带头。人数多了就按七人一班分队 */
export function defenders(site: SiteDef): BattleSpec['defender'] {
  const gear = (chief: boolean, i: number): FighterSpec['gear'] => {
    switch (site.arm) {
      case 'tool':
        // 农具是 militia 的默认武器；头目手里有一把刀
        return chief ? { weapon: 'sword', shield: false, armor: null, helm: false, ammo: 0 } : undefined;
      case 'spear':
        return chief
          ? { weapon: 'sword', shield: true, armor: null, helm: false, ammo: 0 }
          : { weapon: 'spear', shield: false, armor: null, helm: false, ammo: 0 };
      case 'sword':
        return { weapon: 'sword', shield: chief || i % 2 === 1, armor: null, helm: chief, ammo: 0 };
      case 'veteran':
        return {
          weapon: 'sword',
          shield: true,
          armor: chief ? 'lamellar' : 'padded_armor',
          helm: chief,
          ammo: 0,
        };
    }
  };
  const squads: SquadSpec[] = [];
  for (let made = 0; made < site.enemies; made += 7) {
    const size = Math.min(7, site.enemies - made);
    const members: FighterSpec[] = [];
    for (let i = 0; i < size; i++) {
      const chief = made === 0 && i === 0;
      const attr = { ...site.base };
      if (chief && site.chief) for (const k of ATTR_KEYS) attr[k] = site.chief[k] ?? attr[k];
      members.push({
        pid: 0,
        name: chief ? `${site.name}头目` : `${site.name}匪兵`,
        attr,
        gear: gear(chief, i),
        militia: site.arm === 'tool' && !chief,
      });
    }
    squads.push({ name: `${site.name}${squads.length + 1}队`, members, leader: 0 });
  }
  return { squads, personality: 'aggressive', defaultOrder: 'hold' };
}
