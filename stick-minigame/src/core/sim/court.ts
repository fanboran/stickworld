/* 议事厅——城里每隔一阵递上来一件事，等玩家拍板：收流民、卖粮、给匪帮交买路钱、办集市……
   每件都带两三个选项，选项的代价与回礼在生成时就按人口定好；拖着不办就自动搁置（ignored），
   不替玩家自动扣料。案上最多压两件——再多就成刷屏，不是决策。
   这是"大部分时间都在做决定"的主循环：建筑与产线在后台转，玩家在这里定方向。 */

import { ITEMS, type ItemId } from '../catalog/items';
import type { GameState } from '../state/types';
import { canPay, pay, resOf } from '../org/base';
import { addImmigrant } from '../org/people';
import { report } from '../org/ops';
import { fail, ok, type Result } from '../util/result';
import { u01 } from '../util/hash';
import { addCappedRes } from './deposit';

/** 案上同时压几件 */
export const PENDING_MAX = 2;
/** 至少隔多少时递一件 */
export const PETITION_GAP = 16;
/** 一件在案上放多久 */
export const PETITION_LIFE = 40;
/** 开局多久递第一件 */
export const FIRST_AT = 14;

type Bill = Partial<Record<ItemId, number>>;

interface DraftChoice {
  id: string;
  label: string;
  hint: string;
  cost?: Bill;
  gain?: Bill;
  pop?: number;
  /** 定章程：选中后写进 GameState.charter，长期改全城怎么转 */
  charter?: { shift?: 'normal' | 'long' | 'short'; creed?: 'open' | 'selective' };
}

interface Draft {
  title: string;
  text: string;
  choices: DraftChoice[];
}

interface PetitionDef {
  id: string;
  minPop?: number;
  weight: number;
  draft: (s: GameState) => Draft;
}

/** 数量随人口涨：同一个模板在 50 人与 500 人的城里不是同一个量级 */
const amt = (s: GameState, base: number): number => Math.max(1, Math.round(base * (1 + Object.keys(s.people).length / 120)));

const DEFS: readonly PetitionDef[] = [
  {
    id: 'shift', weight: 3,
    draft: s => {
      const now = s.charter?.shift ?? 'normal';
      return {
        title: '工头们来谈班次',
        text: `眼下行的是${now === 'long' ? '长班' : now === 'short' ? '短班' : '常班'}。工头说，班次一改，全城的产出与伤号都跟着变。`,
        choices: [
          { id: 'normal', label: '常班', hint: '照旧：产出与养伤都不加不减', charter: { shift: 'normal' } },
          { id: 'long', label: '长班', hint: '全城产出 +12%，但伤号好得慢（恢复 −40%）', charter: { shift: 'long' } },
          { id: 'short', label: '短班', hint: '全城产出 −10%，伤号好得快（恢复 +40%）', charter: { shift: 'short' } },
        ],
      };
    },
  },
  {
    id: 'creed', weight: 2, minPop: 12,
    draft: s => {
      const now = s.charter?.creed ?? 'open';
      return {
        title: '乡老议移民章程',
        text: `眼下行的是${now === 'selective' ? '精选' : '广纳'}。桥头等着的流民越来越多，收谁不收谁，得有个准话。`,
        choices: [
          { id: 'open', label: '广纳', hint: '来的人都收：人口长得快，底子随缘', charter: { creed: 'open' } },
          { id: 'selective', label: '精选', hint: '只收一半人，但每人多一档底子：人口慢、成色好', charter: { creed: 'selective' } },
        ],
      };
    },
  },
  {
    id: 'migrants', weight: 3,
    draft: s => {
      const n = 2 + Math.floor(u01(s.seed, s.court.nextId, 11) * 2);
      return {
        title: '城外来了逃难的人',
        text: `${n} 口人拖着行李站在桥头，想进城讨口活路。收下要管饭，送走也就送走了。`,
        choices: [
          { id: 'take', label: `收留 ${n} 人`, hint: `管一顿粮，城里多 ${n} 个人`, cost: { crop: amt(s, 10) }, pop: n },
          { id: 'feed', label: '只给一顿', hint: '给粮不留人，落个仁义的名声', cost: { crop: amt(s, 5) } },
          { id: 'no', label: '送走', hint: '不添人也不添粮' },
        ],
      };
    },
  },
  {
    id: 'grain', weight: 3,
    draft: s => {
      const n = amt(s, 30);
      return {
        title: '商队来收粮',
        text: `路过的商队要收 ${n} 农作物，愿拿铁矿和木料换。粮仓够不够，得看今年剩下的日子。`,
        choices: [
          { id: 'ore', label: `卖粮换铁矿`, hint: `交出 ${n} 农作物，换回铁矿`, cost: { crop: n }, gain: { iron_ore: amt(s, 22) } },
          { id: 'wood', label: `卖粮换木料`, hint: `交出 ${n} 农作物，换回木板`, cost: { crop: n }, gain: { plank: amt(s, 8) } },
          { id: 'no', label: '不卖', hint: '粮留在仓里' },
        ],
      };
    },
  },
  {
    id: 'smith', weight: 2,
    draft: s => ({
      title: '游方匠人求收留',
      text: '一个会打铁也会做木工的匠人愿意留下，条件是给他一間作坊和一份口粮。',
      choices: [
        { id: 'take', label: '留下他', hint: '多一个劳力，出点安置料', cost: { log: amt(s, 8), crop: amt(s, 6) }, pop: 1 },
        { id: 'gift', label: '送份盘缠', hint: '不留人，换他留下一把好刀', cost: { crop: amt(s, 4) }, gain: { sword: 1 } },
        { id: 'no', label: '让他走', hint: '不添人也不添料' },
      ],
    }),
  },
  {
    id: 'toll', weight: 2,
    draft: s => ({
      title: '匪帮派人来索贡',
      text: '山里的匪帮放话：交一笔买路钱，秋收前不来骚扰。交不交，城里人都在看。',
      choices: [
        { id: 'pay', label: '破财免灾', hint: '交粮交铁，换一季安生', cost: { crop: amt(s, 20), iron_ore: amt(s, 8) } },
        { id: 'no', label: '一个子儿不给', hint: '省下粮铁，赌他们不来' },
      ],
    }),
  },
  {
    id: 'harvest', weight: 2,
    draft: s => ({
      title: '今年收成不错',
      text: '田里多打了一批粮。是全部入库，还是分给各户添些人口？',
      choices: [
        { id: 'store', label: '全部入库', hint: '粮仓多一批农作物', gain: { crop: amt(s, 40) } },
        { id: 'share', label: '分给各户', hint: '添几个人口，粮少进一些', gain: { crop: amt(s, 12) }, pop: 3 },
      ],
    }),
  },
  {
    id: 'cellar', weight: 2,
    draft: s => ({
      title: '旧窖里像是有货',
      text: '老人说后山有个塌了半边的旧窖，底下埋着早年存下的铁器。挖不挖？',
      choices: [
        { id: 'dig', label: '整窖挖开', hint: '费一批木料，底下东西不少', cost: { log: amt(s, 18) }, gain: { iron_ore: amt(s, 45) } },
        { id: 'probe', label: '先探一探', hint: '少费点料，拿多少算多少', cost: { log: amt(s, 6) }, gain: { iron_ore: amt(s, 12) } },
        { id: 'no', label: '不动', hint: '不费料也不冒险' },
      ],
    }),
  },
  {
    id: 'market', weight: 2,
    draft: s => ({
      title: '要不要办一场集市',
      text: '几支商队想凑个集市，让城里热闹一天。办要搭棚备货，但来的人会在城里落脚。',
      choices: [
        { id: 'hold', label: '办', hint: '出粮出木，添几个人口', cost: { crop: amt(s, 15), log: amt(s, 5) }, pop: 4 },
        { id: 'no', label: '不办', hint: '省下粮木，城里照旧' },
      ],
    }),
  },
  {
    id: 'armorer', weight: 2,
    draft: s => ({
      title: '军械匠想接活',
      text: '一个军械匠说能把手头的铁料打成兵器，只要给他木料搭个架子。',
      choices: [
        { id: 'hire', label: '给他料', hint: '出木料与铁矿，换两把铁剑', cost: { log: amt(s, 10), iron_ore: amt(s, 4) }, gain: { sword: 2 } },
        { id: 'no', label: '不接', hint: '料留着' },
      ],
    }),
  },
];

/** 来一件：按权重抽模板，避开案上已有的同模板 */
function spawn(s: GameState): void {
  const c = s.court;
  const pop = Object.keys(s.people).length;
  const pool = DEFS.filter(d => (d.minPop ?? 0) <= pop && !c.pending.some(p => p.def === d.id));
  if (!pool.length) return;
  const total = pool.reduce((n, d) => n + d.weight, 0);
  let roll = u01(s.seed, c.nextId, 21) * total;
  let def = pool[pool.length - 1];
  for (const d of pool) {
    roll -= d.weight;
    if (roll <= 0) {
      def = d;
      break;
    }
  }
  const draft = def.draft(s);
  c.pending.push({ id: c.nextId++, def: def.id, title: draft.title, text: draft.text, choices: draft.choices, until: s.hours + PETITION_LIFE });
}

/** 一拍：撤过期的事、到点递新事 */
export function runCourt(s: GameState): void {
  const c = s.court;
  if (!c || !Array.isArray(c.pending)) return;
  for (const p of [...c.pending]) {
    if (p.until > s.hours) continue;
    c.ignored = (c.ignored ?? 0) + 1;
    c.pending = c.pending.filter(x => x.id !== p.id);
    report(s, `搁置·${p.title}`, 'warn');
  }
  if (c.pending.length < PENDING_MAX && s.hours >= (c.nextAt ?? 0)) {
    spawn(s);
    c.nextAt = s.hours + PETITION_GAP + Math.floor(u01(s.seed, c.nextId, 22) * 10);
  }
}

/** 拍板：按选项扣料/添人/入库，然后把这件事从案上拿走 */
export function decidePetition(s: GameState, id: number, choiceId: string): Result {
  const p = s.court.pending.find(x => x.id === id);
  if (!p) return fail('这件事已经了结');
  const ch = p.choices.find(x => x.id === choiceId);
  if (!ch) return fail('没有这个选项');
  if (ch.cost && !canPay(s, ch.cost)) return fail('仓库里的料不够');
  if (ch.cost) pay(s, ch.cost);
  if (ch.gain) for (const [k, n] of Object.entries(ch.gain)) addCappedRes(s, k as ItemId, n ?? 0);
  if (ch.pop) {
    // 有床就住床，没床也先挤下——人来了总得安置，玩家回头再补房
    for (let i = 0; i < ch.pop; i++) addImmigrant(s);
  }
  if (ch.charter) {
    if (!s.charter) s.charter = { shift: 'normal', creed: 'open' };
    if (ch.charter.shift) s.charter.shift = ch.charter.shift;
    if (ch.charter.creed) s.charter.creed = ch.charter.creed;
  }
  s.court.pending = s.court.pending.filter(x => x.id !== id);
  s.court.decided = (s.court.decided ?? 0) + 1;
  report(s, `决·${p.title}`, 'good');
  return ok;
}

export interface CourtChoiceView {
  id: string;
  label: string;
  hint: string;
  cost: { id: ItemId; name: string; need: number; have: number }[];
  can: boolean;
  why: string;
}

export interface CourtCard {
  id: number;
  title: string;
  text: string;
  left: number;
  choices: CourtChoiceView[];
}

export interface CourtView {
  cards: CourtCard[];
  decided: number;
  ignored: number;
  next: number;
}

export function courtView(s: GameState): CourtView {
  const c = s.court;
  return {
    cards: (c?.pending ?? []).map(p => ({
      id: p.id,
      title: p.title,
      text: p.text,
      left: Math.max(0, Math.ceil(p.until - s.hours)),
      choices: p.choices.map(ch => ({
        id: ch.id,
        label: ch.label,
        hint: ch.hint,
        cost: Object.entries(ch.cost ?? {}).map(([id, need]) => ({
          id: id as ItemId,
          name: ITEMS[id as ItemId].name,
          need: need ?? 0,
          have: Math.floor(resOf(s, id as ItemId)),
        })),
        can: !ch.cost || canPay(s, ch.cost),
        why: ch.cost && !canPay(s, ch.cost) ? '料不够' : '',
      })),
    })),
    decided: c?.decided ?? 0,
    ignored: c?.ignored ?? 0,
    next: (c?.pending.length ?? 0) >= PENDING_MAX ? 0 : Math.max(0, Math.ceil((c?.nextAt ?? 0) - s.hours)),
  };
}

/** 议事厅档案（测试/图鉴用）：模板表与件数 */
export const PETITIONS = DEFS;
