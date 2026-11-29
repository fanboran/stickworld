/* 视图层冒烟——城镇视图、生活模拟与界面模型都只读核心状态：照着引导玩一段，每一帧都要摆得出街景、
   每个人都站在街上（没有坏坐标、没有跑出地图）、产出会变成跳字、面板都点得开。 */

import { describe, expect, it } from 'vitest';
import { advise, advisorSpare, applyAct, buildBlocked, newGame, tabUnlocked, tips, advance } from '@/core';
import { layoutTown } from '@/view/layout';
import { TownLife } from '@/view/townLife';
import { buildTownView } from '@/view/townView';
import { buildCrew, buildHud, buildMenu, buildingSheet, newTracker, orgCards, personnelRows, warehouseRows } from '@/view/hud';

describe('视图层：跟着真实状态走', () => {
  it('照着引导玩 120 时，街景摆得出、人都在街上、产出会跳字、面板点得开', () => {
    const s = newGame(2);
    const life = new TownLife(s.seed);
    const tr = newTracker();
    let texts = 0;
    let poses = new Set<string>();
    let view = buildTownView(s, layoutTown(s), life);
    for (let h = 0; h < 120; h++) {
      const step = advise(s);
      if (step?.act) applyAct(s, step.act);
      for (const tip of tips(s)) if (tip.act) applyAct(s, tip.act, advisorSpare(s));
      // 核心按固定步长 0.1 时走，一时十拍：每拍推核心、推生活；街景每时重摆一次
      for (let f = 0; f < 10; f++) {
        advance(s, 0.1);
        life.update(s, 0.1, 1, layoutTown(s));
      }
      const layout = layoutTown(s);
      view = buildTownView(s, layout, life);
      const hud = buildHud(s, tr, h);
      expect(hud.pop.now).toBe(view.agents.length);
      for (const a of view.agents) {
        expect(Number.isFinite(a.x) && Number.isFinite(a.y)).toBe(true);
        expect(a.x).toBeGreaterThan(layout.bounds.x0 - 8);
        expect(a.x).toBeLessThan(layout.bounds.x1 + 8);
        poses.add(a.pose);
      }
      for (const b of view.buildings) expect(Number.isFinite(b.x) && b.w > 0).toBe(true);
      texts += view.fx.filter(f => f.kind === 'text').length;
      if (h % 15 !== 0) continue;
      for (const b of view.buildings) {
        const sheet = buildingSheet(s, b.key);
        expect(sheet?.key).toBe(b.key);
      }
      expect(buildMenu(s).length).toBeGreaterThan(5);
      orgCards(s);
      warehouseRows(s);
    }
    const names = view.buildings.filter(b => b.kind !== 'plot').map(b => b.name).join(' ');
    console.log(`120 时：人口 ${view.agents.length}  建筑 ${names}  跳字 ${texts} 条  姿态 ${[...poses].sort().join('/')}`);
    // 引导先立伐木队再盖房：第一座自建的是民居
    expect(s.buildings.house.length).toBeGreaterThanOrEqual(1);
    expect(texts).toBeGreaterThan(3);
    expect(poses.has('walk')).toBe(true);
    life.dispose();
  });

  it('人员页与建造门控：六槽开局有人；生产岗一空，建造菜单就没有主人', () => {
    const s = newGame(11);
    const hall = Object.values(s.orgs).find(o => o.tpl === 'hall')!;
    // 人员页：六槽在岗＋四个待业；市长是聚落的长官
    const rows = personnelRows(s);
    expect(rows.length).toBe(10);
    expect(rows.filter(r => r.idle).length).toBe(4);
    const mayor = rows.find(r => r.slotName === '市长');
    expect(mayor?.leader).toBe(true);
    expect(mayor?.orgName).toBe('聚落');
    expect(mayor?.idle).toBe(false);
    // 组织页与人员页归行政岗：开局有人所以开；总览归情报岗
    expect(tabUnlocked(s, 'personnel')).toBe(true);
    expect(tabUnlocked(s, 'overview')).toBe(true);
    // 生产岗有人、但工程队还没立：建造卡锁着，原因还是编制门槛
    expect(buildCrew(s).gate).toBe('crew');
    expect(buildCrew(s).ok).toBe(false);
    // 建筑面板的归属：生产岗上的人就是这张汇报的主人
    expect(buildingSheet(s, 'hall#0')?.steward).toMatchObject({ kind: 'person' });
    // 生产岗空出来：建造菜单的汇报没有主人——短因"生产岗空岗"，所有卡都锁
    hall.slots.prod.persons.length = 0;
    expect(buildCrew(s).gate).toBe('prod');
    expect(buildCrew(s).why).toBe('生产岗空岗');
    expect(buildMenu(s).every(c => !c.canBuild)).toBe(true);
    // 建造单与建筑面板同一条门槛：生产岗空着，单子排不进去、建筑也无人接手
    expect(buildBlocked(s, 'shell', 'house')).toBe('生产岗空岗');
    expect(buildingSheet(s, 'hall#0')?.steward).toBeNull();
    // 情报岗空出来：总览页跟着锁
    hall.slots.intel.persons.length = 0;
    expect(tabUnlocked(s, 'overview')).toBe(false);
    // 行政岗空出来：组织页与人员页一起锁（空槽只给派人，不给功能面板）
    hall.slots.admin.persons.length = 0;
    expect(tabUnlocked(s, 'org')).toBe(false);
    expect(tabUnlocked(s, 'personnel')).toBe(false);
  });
});
