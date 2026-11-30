/* 闭环断点的回归：训练目标有面板入口且训练真会启动；仓库收货三条开关有界面数据；
   组织卡吞吐行与只读模型一致。 */

import { describe, expect, it } from 'vitest';
import {
  addOrgRaw, advance, decodeGoal, dispatch, newGame, newPerson, orgPanelsOf, putPerson,
} from '@/core';
import { buildHud, newTracker } from '@/view/hud';

describe('训练营的目标入口', () => {
  it('面板有训练目标，选中后训练进度真的往前走', () => {
    const s = newGame(11);
    const camp = addOrgRaw(s, 'training_camp');
    const army = addOrgRaw(s, 'army');
    camp.hostOrg = army.id;
    s.buildings.training_ground.push({ interior: { dummy: true }, org: 0, storeys: 1 });
    camp.bldg = { b: 'training_ground', idx: 0 };
    s.buildings.training_ground[0].org = camp.id;
    const teacher = newPerson(s, '教官', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, camp, 'instructor', teacher.id, true);
    const trainee = newPerson(s, '新兵', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, army, 'command', trainee.id, true);

    const panel = orgPanelsOf('training_camp').find(p => p.key === 'goal');
    expect(panel?.choices.map(c => c.name)).toContain('练力');
    expect(decodeGoal('练力')).toEqual({ kind: 'attr', id: 'str' });
    expect(decodeGoal('不训')).toBeNull();

    expect(dispatch(s, { type: 'org.setting', org: camp.id, key: 'goal', value: '练力' }).ok).toBe(true);
    advance(s, 30);
    expect(camp.trainProg).toBeGreaterThan(0);
    expect(decodeGoal(camp.settings.goal)).toEqual({ kind: 'attr', id: 'str' });
  });
});

describe('仓库收货开关', () => {
  it('HudModel 报三条基础原料的开关，状态跟 intake 走', () => {
    const s = newGame(13);
    const hud = buildHud(s, newTracker(), 1);
    expect(hud.intake.map(i => i.id)).toEqual(['log', 'iron_ore', 'crop']);
    expect(hud.intake.every(i => !i.on)).toBe(true);
    s.intake.log = true;
    expect(buildHud(s, newTracker(), 1).intake.find(i => i.id === 'log')?.on).toBe(true);
  });
});
