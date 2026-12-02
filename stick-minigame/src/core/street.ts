/* 街面——城镇是一条沿街展开的线：市政厅居中，两翼向外接建筑，街尾是扩建位，再往外是产地。
   这里只算"在街上占哪一段、离谁多远"，单位是格（民居 4／设施 8／市政厅 16），
   是模拟与场景共用的唯一布局真相源；场景只把格乘上 CELL 画出来。
   运距、街面容量、仓库覆盖都从这里取——不要在各处再写一套排序。 */

import { CITY_W, type BuildingId } from './catalog/buildings';
import type { TerrainId } from './catalog/terrain';
import type { GameState } from './state/types';

/** 两座建筑之间的缝（格）——与场景的 GAP 同口径 */
export const STREET_GAP = 1;
/** 街尾扩建位的宽（格） */
export const PLOT_W = 5;
/** 扩建位／产地之间的空（格） */
export const SITE_GAP = 2;
/** 田地与矿洞的占宽（格） */
export const SITE_W = 7.5;
/** 树林的占宽（格） */
export const FOREST_W = 17.5;

/** 每翼初始街面（格）：七座设施或十四座民居的进深。
    够走到第一把铁剑与常备军，再往后就要拓街或拆旧——布局的取舍从这里开始 */
export const STREET_BASE = 56;
/** 每次拓街新增的街面（格） */
export const STREET_EXTEND = 16;
/** 每翼最多拓几次 */
export const STREET_MAX_LV = 5;

export type Wing = 'left' | 'right' | 'sat';

export interface StreetSpan {
  /** 建筑实例键或 `plot:想`；与场景的 Spot.key 同口径 */
  key: string;
  b: BuildingId | 'plot';
  idx: number;
  side: Wing | 'hall';
  /** 左边缘（格，市政厅中心为 0） */
  x: number;
  /** 占宽（格） */
  w: number;
}

export interface Street {
  /** 从左到右 */
  spans: StreetSpan[];
  byKey: Map<string, StreetSpan>;
  plots: Record<'left' | 'right', StreetSpan>;
  sites: Record<TerrainId, { x: number; w: number }>;
}

const spanOf = (cells: readonly { b: BuildingId; idx: number }[], side: Wing, start: number, dir: 1 | -1): { spans: StreetSpan[]; end: number } => {
  const spans: StreetSpan[] = [];
  let at = start;
  for (const c of cells) {
    const w = CITY_W[c.b];
    // 左翼向外长：先退一格宽，再记左边缘；右翼顺序相反
    if (dir < 0) at -= w;
    spans.push({ key: `${c.b}#${c.idx}`, b: c.b, idx: c.idx, side, x: at, w });
    at += dir * (w + STREET_GAP);
  }
  return { spans, end: at };
};

/** 当前街面：每一段是谁、在哪，街尾扩建位与两端产地的位置 */
export function streetOf(s: GameState): Street {
  const spans: StreetSpan[] = [];
  const hallW = CITY_W.hall;
  spans.push({ key: 'hall#0', b: 'hall', idx: 0, side: 'hall', x: -hallW / 2, w: hallW });

  // 右翼：市政厅右缘 + 缝，向外一座接一座
  const right = spanOf(s.cityRight, 'right', hallW / 2 + STREET_GAP, 1);
  spans.push(...right.spans);
  const rightPlot: StreetSpan = { key: 'plot:right', b: 'plot', idx: -1, side: 'right', x: right.end, w: PLOT_W };
  // 田地在扩建位外，矿洞再外——产地跟着街尾走，街越长，原料到仓越远
  const field = { x: rightPlot.x + PLOT_W + SITE_GAP, w: SITE_W };
  const mine = { x: field.x + field.w + SITE_GAP, w: SITE_W };
  const satStart = mine.x + mine.w + STREET_GAP;
  const sat = spanOf(s.citySat, 'sat', satStart, 1);
  spans.push(...sat.spans, rightPlot);

  // 左翼：市政厅左缘 - 缝，向外一座接一座（向左）
  const left = spanOf(s.cityLeft, 'left', -hallW / 2 - STREET_GAP, -1);
  spans.push(...left.spans);
  const leftPlot: StreetSpan = { key: 'plot:left', b: 'plot', idx: -1, side: 'left', x: left.end - PLOT_W, w: PLOT_W };
  spans.push(leftPlot);
  // 树林在左街尾扩建位之外
  const forest = { x: leftPlot.x - SITE_GAP - FOREST_W, w: FOREST_W };

  spans.sort((a, b) => a.x - b.x);
  const byKey = new Map(spans.map(sp => [sp.key, sp]));
  return {
    spans,
    byKey,
    plots: { left: leftPlot, right: rightPlot },
    sites: { forest, field, mine },
  };
}

export const spanCenter = (sp: StreetSpan): number => sp.x + sp.w / 2;

/** 到最近仓库的距离（格）；没有仓库时为 Infinity */
export function nearestWarehouseCells(st: Street, x: number): number {
  let best = Number.POSITIVE_INFINITY;
  for (const sp of st.spans) {
    if (sp.b !== 'warehouse') continue;
    const d = Math.abs(spanCenter(sp) - x);
    if (d < best) best = d;
  }
  return best;
}

/** 运距折算：仓库贴着建筑时接近 1，离得越远越低——与搬运的"一趟多久"同口径。
    120 格约等于一条长街的两翼；这是布局施压的主旋钮，别在别处再乘一遍。 */
export const haulFactor = (cells: number): number => 1 / (1 + Math.max(0, cells) / 120);

/** 某座建筑或产地到最近仓库的折算系数；没有仓库按 1 算（开局自带仓，正常走不到） */
export function siteHaulFactor(st: Street, x: number): number {
  const d = nearestWarehouseCells(st, x);
  return Number.isFinite(d) ? haulFactor(d) : 1;
}

/* ── 街面容量 ── */

export const streetUsed = (s: GameState, side: 'left' | 'right'): number =>
  (side === 'left' ? s.cityLeft : s.cityRight).reduce((n, c) => n + CITY_W[c.b], 0);

/** 排队中的同翼新建单也占着街面——不然两张单都以为放得下，第二座落成时街就爆了 */
export const streetReserved = (s: GameState, side: 'left' | 'right'): number =>
  s.buildOrders.reduce((n, o) => n + (o.kind === 'shell' && o.side === side ? CITY_W[o.b] : 0), 0);

export const streetCap = (s: GameState, side: 'left' | 'right'): number => s.street[side];

/** 这一翼还能接多宽（格）：实占与在排的都扣掉 */
export const streetRoom = (s: GameState, side: 'left' | 'right'): number =>
  Math.max(0, streetCap(s, side) - streetUsed(s, side) - streetReserved(s, side));

/** 默认落位：先看哪一翼真的放得下，再按"短的那一翼"匀着长。
    两翼都放不下时仍返回较短的一翼——调用方用 buildBlocked 把"街面满了"说清楚。 */
export function pickBuildSide(s: GameState, w = 8): 'left' | 'right' {
  const leftFits = streetRoom(s, 'left') + 1e-6 >= w;
  const rightFits = streetRoom(s, 'right') + 1e-6 >= w;
  if (leftFits !== rightFits) return leftFits ? 'left' : 'right';
  return s.cityLeft.length <= s.cityRight.length ? 'left' : 'right';
}

/** 拓街要的料：每拓一次都涨，越到后面越贵 */
export const extendCost = (lv: number): { log: number; plank: number } => ({
  log: 8 + 4 * lv,
  plank: 2 + 2 * lv,
});

/** 拓街卡在哪：0 表示现在就能拓；'满' 表示到顶 */
export function extendBlocked(s: GameState, side: 'left' | 'right'): { ok: boolean; why: string; cost: { log: number; plank: number } } {
  const lv = s.street.lv[side];
  const cost = extendCost(lv);
  if (lv >= STREET_MAX_LV) return { ok: false, why: '这一翼已到拓街上限', cost };
  return { ok: true, why: '', cost };
}

/** 该拓哪一翼：先看哪一翼还能拓，再看余量；两翼都到顶时返回余量多的那翼（调用方会把失败原因说出来） */
export function pickExtendSide(s: GameState): 'left' | 'right' {
  const leftOk = extendBlocked(s, 'left').ok;
  const rightOk = extendBlocked(s, 'right').ok;
  if (leftOk !== rightOk) return leftOk ? 'left' : 'right';
  return streetRoom(s, 'left') >= streetRoom(s, 'right') ? 'left' : 'right';
}
