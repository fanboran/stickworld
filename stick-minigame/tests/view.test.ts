/* 视图层冒烟——城镇视图、生活模拟与界面模型都只读核心状态：照着引导玩一段，每一帧都要摆得出街景、
   每个人都站在街上（没有坏坐标、没有跑出地图）、产出会变成跳字、面板都点得开。 */

import { describe, expect, it } from 'vitest';
import { advise, advisorSpare, applyAct, newGame, tips, advance } from '@/core';
import { layoutTown } from '@/view/layout';
import { TownLife } from '@/view/townLife';
import { buildTownView } from '@/view/townView';
import { buildHud, buildMenu, buildingSheet, newTracker, orgCards, warehouseRows } from '@/view/hud';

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
    expect(s.buildings.lumber_camp.length).toBe(1);
    // 住满后引导会为移民再盖民居
    expect(s.buildings.house.length).toBeGreaterThanOrEqual(1);
    expect(texts).toBeGreaterThan(3);
    expect(poses.has('walk')).toBe(true);
    life.dispose();
  });
});
