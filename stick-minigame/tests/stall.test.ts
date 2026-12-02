/* 停工提示给杆——把"为什么停工"翻成能点的地方：加人去组织页（该组织置顶）、
   补设备去建筑详情（缺的那件标红）、缺料去产房或建造菜单（该盖的排第一张）。 */

import { describe, expect, it } from 'vitest';
import { ITEM_IDS } from '@/core/catalog/items';
import { ORGS } from '@/core/catalog/orgs';
import { liveOrgs, producerOf, rawOrgOf, stallFix, stallFocus, stallInfo, tips, type GameState, type Org } from '@/core';
import { bootstrap } from './helpers/bootstrap';

const sawmillOf = (s: GameState): Org => liveOrgs(s).find(o => o.tpl === 'sawmill')!;
const sawmillInst = (s: GameState) => s.buildings.sawmill[0];

/** 把一支组织的工序岗全部撤空（人还挂在上面也能被看见，直接清座位最快） */
function clearStaff(org: Org): void {
  for (const sl of ORGS[org.tpl].slots) {
    const seat = org.slots[sl.id];
    if (seat) seat.persons = [];
  }
}

describe('停工给杆', () => {
  it('没人上工：去组织页，把这支组织排最前', () => {
    const s = bootstrap(3).s;
    const org = sawmillOf(s);
    clearStaff(org);
    expect(stallInfo(s, org)).toContain('没人上工');
    expect(stallFix(s, org)).toEqual({ kind: 'staff' });
    expect(stallFocus(s, org)).toMatchObject({ kind: 'org', id: org.id, first: true });
  });

  it('缺设备：去建筑详情，缺的软装 id 交给面板标红', () => {
    const s = bootstrap(3).s;
    const org = sawmillOf(s);
    sawmillInst(s).interior = {};
    const fix = stallFix(s, org)!;
    expect(fix.kind).toBe('equip');
    expect(fix.interior).toContain('saw_horse');
    expect(stallInfo(s, org).join('')).toContain('缺设备');
    const tip = tips(s).find(t => t.id === `stall:${org.id}`)!;
    expect(tip.focus).toMatchObject({ kind: 'building', b: 'sawmill' });
  });

  it('缺料：说出缺哪样、该找谁产——加工料找厂房，采集料找队伍', () => {
    const s = bootstrap(3).s;
    const org = sawmillOf(s);
    for (const id of ITEM_IDS) s.res[id] = 0;
    expect(stallInfo(s, org).join('')).toContain('缺原料');
    expect(stallFix(s, org)).toEqual({ kind: 'produce', item: 'log' });
    // 加工料反查产房；采集料反查队伍
    expect(producerOf('lumber')).toBe('sawmill');
    expect(producerOf('ingot')).toBe('smelter');
    expect(producerOf('log')).toBeUndefined();
    expect(rawOrgOf('log')).toBe('logging_crew');
    // 缺原木 → 去看伐木队（它在编，排最前）
    const tip = tips(s).find(t => t.id === `stall:${org.id}`)!;
    expect(tip.focus).toMatchObject({ kind: 'org', first: true });
  });
});
