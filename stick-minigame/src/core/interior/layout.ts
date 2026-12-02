/* 室内布局与动线——建筑内部不是一张产出卡：设备占室内格，通道从门口连到各层。
   本档只算「设备落在哪、离门口多远、折算多少产能」；表现层据此画剖面与走动的成员。
   布局缺省由目录顺序生成（旧档没有 layout 字段也照此）；玩家改过的落位存 inst.layout。
   动线系数是相对默认布局的比值：默认＝1，挪近门口最多 1.1，挪远最低 0.85——
   老存档不动布局时口径不变，布局才成为可优化的第二层。
   口径见 docs/设计/系统/03-聚落与建筑.md §一/§4.2/§4.3。 */

import { BUILDINGS, CITY_W, type BuildingId } from '../catalog/buildings';
import type { BuildingInst, GameState, Org } from '../state/types';

/** 每层室内格数：街面一格＝室内两半格（与 interiorCap 同源） */
export const interiorCols = (b: BuildingId): number => CITY_W[b] * 2;
/** 上一层折算多走几格 */
export const FLOOR_TRAVEL = 3;
/** 动线系数上下限：默认布局＝1，最优最多 +10%，最差 −15% */
export const TRAVEL_MAX = 1.1;
export const TRAVEL_MIN = 0.85;
/** 改一处布局的返工时长（游戏时）与期间的产出折减 */
export const LAYOUT_REWORK_H = 2;
export const LAYOUT_REWORK_MULT = 0.7;

export interface Slot { f: number; c: number; w: number }
export type Layout = Record<string, Slot>;

const floorsOf = (inst: BuildingInst): number => Math.max(1, Math.floor(inst.storeys));
/** 门口/楼梯占中间两格，设备不能堵住上下楼的路 */
const AISLE_W = 2;
const doorStart = (b: BuildingId): number => interiorCols(b) / 2 - AISLE_W / 2;
const doorCol = (b: BuildingId): number => interiorCols(b) / 2;
const blocksAisle = (b: BuildingId, c: number, w: number): boolean => {
  const d = doorStart(b);
  return c < d + AISLE_W && d < c + w;
};

/** 这一格放 width 宽会不会压到已占的设备 */
function overlaps(layout: Layout, f: number, c: number, w: number): boolean {
  for (const s of Object.values(layout)) {
    if (s.f !== f) continue;
    if (c < s.c + s.w && s.c < c + w) return true;
  }
  return false;
}

/** 从给定落位表补默认位：按目录顺序先底层后上层、从左往右 */
function fill(b: BuildingId, inst: BuildingInst, stored: Record<string, [number, number]>): Layout {
  const out: Layout = {};
  const cols = interiorCols(b);
  const floors = floorsOf(inst);
  for (const d of BUILDINGS[b].interior) {
    if (!inst.interior[d.id]) continue;
    const p = stored[d.id];
    if (Array.isArray(p) && Number.isFinite(p[0]) && Number.isFinite(p[1])
      && p[0] >= 0 && p[0] < floors && p[1] >= 0 && p[1] + d.w <= cols && !blocksAisle(b, p[1], d.w)
      && !overlaps(out, p[0], p[1], d.w)) {
      out[d.id] = { f: p[0], c: p[1], w: d.w };
      continue;
    }
    let put = false;
    for (let f = 0; f < floors && !put; f++) {
      for (let c = 0; c + d.w <= cols && !put; c++) {
        if (blocksAisle(b, c, d.w) || overlaps(out, f, c, d.w)) continue;
        out[d.id] = { f, c, w: d.w };
        put = true;
      }
    }
    // 目录容量已由 interiorCap 卡过；走到这里说明存档越界，先塞在 0 层 0 格，布局函数不抛
    if (!put) out[d.id] = { f: 0, c: 0, w: d.w };
  }
  return out;
}

/** 当前布局：存过的落位优先，缺的按目录顺序补齐；越界/重叠的落位退回默认 */
export const layoutOf = (b: BuildingId, inst: BuildingInst): Layout =>
  fill(b, inst, inst.layout ?? {});

/** 默认布局：同样按目录顺序，但忽略玩家改过的落位（动线系数的分母） */
export const defaultLayoutOf = (b: BuildingId, inst: BuildingInst): Layout => fill(b, inst, {});

/** 平均动线：设备中心到门口的水平格数＋楼层折算 */
export function travelOf(layout: Layout, b: BuildingId): number {
  const vals = Object.values(layout);
  if (!vals.length) return 0;
  const door = doorCol(b);
  const sum = vals.reduce((a, s) => a + s.f * FLOOR_TRAVEL + Math.abs(s.c + s.w / 2 - door), 0);
  return sum / vals.length;
}

/** 动线系数：当前平均路程相对默认布局的比值，夹在 [0.85, 1.1]；没装设备＝1 */
export function layoutFactor(b: BuildingId, inst: BuildingInst): number {
  if (!Object.keys(inst.interior).length) return 1;
  const base = travelOf(defaultLayoutOf(b, inst), b);
  if (base <= 0.01) return 1;
  const cur = travelOf(layoutOf(b, inst), b);
  return Math.max(TRAVEL_MIN, Math.min(TRAVEL_MAX, base / Math.max(0.5, cur)));
}

/** 组织所在建筑的动线系数（含改布局后的返工折减）；无建筑＝1 */
export function orgInteriorFactor(s: GameState, org: Org): number {
  const at = org.bldg;
  if (!at) return 1;
  const inst = s.buildings[at.b]?.[at.idx];
  if (!inst) return 1;
  const f = layoutFactor(at.b, inst);
  return inst.rework && inst.rework > 0 ? f * LAYOUT_REWORK_MULT : f;
}

/** 落位校验：不能越层、越界、压别的设备，也不能挪还没装的设备 */
export function moveBlocked(s: GameState, b: BuildingId, idx: number, item: string, f: number, c: number): string | null {
  const inst = s.buildings[b]?.[idx];
  if (!inst) return '没有这座建筑';
  const d = BUILDINGS[b].interior.find(i => i.id === item);
  if (!d) return '没有这件设备';
  if (!inst.interior[item]) return '这件设备还没装';
  if (!Number.isInteger(f) || f < 0 || f >= floorsOf(inst)) return '那一层还没盖';
  const cols = interiorCols(b);
  if (!Number.isInteger(c) || c < 0 || c + d.w > cols) return '这一格放不下';
  if (blocksAisle(b, c, d.w)) return '门口要留通道';
  const layout = layoutOf(b, inst);
  delete layout[item];
  if (overlaps(layout, f, c, d.w)) return '这一格被别的设备占着';
  return null;
}

/** 落位并记返工：改布局不是免费瞬移，坊里要乱两个时。
    一次把整座布局写全——只存挪过的那件会让没挪的设备在默认填充里跟着漂。 */
export function moveDevice(b: BuildingId, inst: BuildingInst, item: string, f: number, c: number): void {
  const cur = layoutOf(b, inst);
  const target = cur[item];
  if (!target) return;
  cur[item] = { ...target, f, c };
  inst.layout = Object.fromEntries(Object.entries(cur).map(([id, s]) => [id, [s.f, s.c] as [number, number]]));
  inst.rework = LAYOUT_REWORK_H;
}
