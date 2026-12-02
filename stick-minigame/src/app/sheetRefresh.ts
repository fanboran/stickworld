/* 面板的模型刷新——抽屉开着时内容跟着状态走：派了人、装了设备、街面变了，面板上立刻变。
   建造菜单的组装也在这里（选哪一翼、街面余量、运力折耗），外壳只管把结果挂上去。 */

import { armyView, pickBuildSide, worldView, type BuildingId, type GameState } from '../core';
import { buildCrew, buildMenu, buildStreets, buildingSheet, orgCards, personnelRows, warehouseRows } from '../view/hud';
import { ruleSheet } from '../view/rules';
import { wireSheet } from '../view/wires';
import type { SheetModel } from './ports';

export type BuildMenuSheet = Extract<SheetModel, { kind: 'buildMenu' }>;

/** 组装建造菜单：side 缺省按当前城形推荐一翼；prefer 把某张卡排到第一张 */
export function buildMenuSheet(s: GameState, prefer?: BuildingId, side?: 'left' | 'right' | 'sat'): BuildMenuSheet {
  const at = side ?? (pickBuildSide(s) === 'left' ? 'left' : 'right');
  return {
    kind: 'buildMenu',
    cards: buildMenu(s, prefer, at),
    crew: buildCrew(s),
    prefer,
    side: at,
    streets: buildStreets(s),
  };
}

/** 抽屉开着时按当前状态重新出模型；关着或不需要刷新的页原样返回 */
export function refreshSheet(s: GameState, cur: SheetModel | null): SheetModel | null {
  if (!cur) return null;
  if (cur.kind === 'building') {
    return { kind: 'building', sheet: buildingSheet(s, cur.sheet.key) ?? { ...cur.sheet, note: '这座建筑已经不在了' } };
  }
  if (cur.kind === 'buildMenu') return buildMenuSheet(s, cur.prefer, cur.side);
  if (cur.kind === 'org') return { kind: 'org', orgs: orgCards(s, cur.prefer), prefer: cur.prefer };
  if (cur.kind === 'warehouse') return { kind: 'warehouse', rows: warehouseRows(s) };
  if (cur.kind === 'personnel') return { kind: 'personnel', rows: personnelRows(s) };
  if (cur.kind === 'army') return { kind: 'army', sheet: armyView(s) };
  if (cur.kind === 'map') return { kind: 'map', world: worldView(s) };
  if (cur.kind === 'rule') {
    // 规则一改，摘要与选中态立刻变；kindSel 是玩家正在挑的动作类型，保留
    const sheet = ruleSheet(s, cur.sheet.org, cur.sheet.index);
    return sheet ? { ...cur, sheet } : null;
  }
  if (cur.kind === 'wire') {
    // 接线一改，预留档与选中态立刻变；itemSel 是玩家正在看的料，保留
    const sheet = wireSheet(s, cur.sheet.org, cur.itemSel);
    return sheet ? { ...cur, sheet } : null;
  }
  return cur;
}
