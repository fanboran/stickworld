/* 组织卡的吞吐行——把只读吞吐模型接到组织页的卡上：
   有采制岗的组织要报每时进/出与卡点，没有采制岗的机构不铺这一行。 */

import { describe, expect, it } from 'vitest';
import { addOrgRaw, newGame, newPerson, putPerson } from '@/core';
import { orgCards } from '@/view/hud';

describe('组织卡吞吐行', () => {
  it('锯木坊：卡上写进原木、出木材；缺人时把卡点写在右边', () => {
    const s = newGame(7);
    s.buildings.sawmill.push({ interior: { saw_horse: true }, org: 0, storeys: 1 });
    const saw = addOrgRaw(s, 'sawmill');
    const p = newPerson(s, '木匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, saw, 'saw', p.id, true);
    s.res.log = 10;
    s.res.lumber = 0;
    const ok = orgCards(s).find(c => c.tpl === 'sawmill')!;
    expect(ok.flow?.input).toContain('原木');
    expect(ok.flow?.output).toContain('木材');
    expect(ok.flow?.bind).toBe('');

    // 把人撤走：卡点变缺人，吞吐归零
    s.orgs[saw.id].slots.saw.persons = [];
    p.org = 0;
    p.slot = '';
    const idle = orgCards(s).find(c => c.tpl === 'sawmill')!;
    expect(idle.flow?.bind).toContain('缺人');
  });

  it('没有采制岗的机构（市政厅）不铺吞吐行', () => {
    const s = newGame(9);
    const hall = orgCards(s).find(c => c.tpl === 'hall')!;
    expect(hall.flow).toBeNull();
  });
});
