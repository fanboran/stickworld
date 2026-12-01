/* 引导里反复要写的几句"施工单怎么说"：进度、当前工序、卡没卡、镜头落点、还要多久。
   阶段表、管家与提示行共用，避免同一句文案各写一份。 */

import type { Side } from '../api/types';
import type { ItemId } from '../catalog/items';
import { ORGS } from '../catalog/orgs';
import { aboutHours, etaText, orderEta } from '../sim/eta';
import type { BuildOrder, GameState } from '../state/types';
import { pickBuildSide } from '../street';
import type { Focus } from './advisor';
import type { Link } from './links';

/** 各料近期每时的库存涨落（界面从采样里量出来传进来）：估计等料时用它 */
export type Drift = Partial<Record<ItemId, number>>;

export const orderProgress = (o: BuildOrder): number => {
  const vol = o.phases.reduce((a, p) => a + p.vol, 0);
  return vol > 0 ? o.phases.reduce((a, p) => a + Math.min(p.done, p.vol), 0) / vol : 0;
};

export const currentPhase = (o: BuildOrder): string => o.phases.find(p => !p.finished)?.name ?? '收尾';

export const orderWaiting = (o: BuildOrder): boolean => o.phases.some(p => p.waiting && !p.finished);

export const orderFocus = (o: BuildOrder): Focus =>
  o.idx >= 0 ? { kind: 'building', b: o.b, idx: o.idx } : { kind: 'plot', side: o.side };

/** 一张施工单还要等多久，写成一句话；不在队列里为空串 */
export const orderEtaText = (s: GameState, o: BuildOrder | undefined, drift: Drift): string => {
  if (!o) return '';
  const e = orderEta(s, x => x === o, drift);
  return e ? etaText(e) : '';
};

/** 筹建跑腿还要多久：经办人的筹建单按固定时限走 */
export const foundingEta = (s: GameState, link: Link): string => {
  const host = link.host;
  const task = host ? s.orgTasks.find(k => k.hostOrg === host.id && k.slot === ORGS[link.tpl].host) : undefined;
  return task ? aboutHours(task.need - task.prog) : '';
};

/** 盖在街的短的那一翼，城两头匀着长；放不下就换另一翼 */
export const pickSide = (s: GameState, w = 8): Side => pickBuildSide(s, w);
