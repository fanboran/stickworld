/* 建筑面板里的室内两行字：设备列表带落位，动线一栏带折算。
   把视图拼装从 hud.ts 分出来，建筑面板只取现成的行与数值。 */

import { BUILDINGS, buildBlocked, defaultLayoutOf, layoutFactor, layoutOf, travelOf } from '@/core';
import type { BuildingId, GameState } from '@/core';
import type { InteriorRow, TravelView } from './contracts';
import { bill } from './bill';

/** 设备行：装没装、缺不缺、装了的落在第几层第几格 */
export function interiorRows(s: GameState, b: BuildingId, idx: number, missing: Set<string>): InteriorRow[] {
  const inst = s.buildings[b][idx];
  const layout = layoutOf(b, inst);
  return BUILDINGS[b].interior.map(d => {
    const why = buildBlocked(s, 'interior', b, d.id, idx);
    const at = layout[d.id];
    return {
      id: d.id, name: d.name, installed: !!inst.interior[d.id], w: d.w, f: at?.f, c: at?.c,
      cost: bill(s, d.cost), canInstall: !why, why: why ?? '', effect: d.effect, unlock: d.unlock,
      needFix: missing.has(d.id),
    };
  });
}

/** 动线一栏：当前系数、当前平均路程、默认布局的路程、返工剩余 */
export function travelView(s: GameState, b: BuildingId, idx: number): TravelView {
  const inst = s.buildings[b][idx];
  return {
    factor: layoutFactor(b, inst),
    avg: travelOf(layoutOf(b, inst), b),
    base: travelOf(defaultLayoutOf(b, inst), b),
    rework: inst.rework ?? 0,
  };
}
