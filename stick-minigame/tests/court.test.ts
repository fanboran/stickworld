/* 议事厅——案上会来事、选项扣料见效、拖过期只搁置不替玩家扣料；
   章程提案拍板后写成长期口径，真的改产率与养伤。 */

import { describe, expect, it } from 'vitest';
import { advance, courtView, decidePetition, newGame, PETITIONS, runCourt, TICK_H, tick, type GameState } from '@/core';

function caseOf(): GameState {
  const s = newGame(51);
  s.court = {
    pending: [{
      id: 1, def: 'test', title: '试一件', text: '',
      choices: [
        { id: 'pay', label: '出粮换铁', hint: '', cost: { crop: 5 }, gain: { iron_ore: 2 }, pop: 2 },
        { id: 'no', label: '不办', hint: '' },
      ],
      until: 100,
    }],
    nextAt: 1e9, nextId: 2, decided: 0, ignored: 0,
  };
  return s;
}

describe('议事厅', () => {
  it('到点来事、案上最多两件', () => {
    const s = newGame(7);
    expect(courtView(s).cards.length).toBe(0);
    advance(s, 15);
    expect(s.court.pending.length).toBe(1);
    advance(s, 200);
    expect(s.court.pending.length).toBeLessThanOrEqual(2);
  });

  it('拍板：扣料、回礼、添人，件数记账', () => {
    const s = caseOf();
    s.res.crop = 10;
    s.res.iron_ore = 0;
    const pop = Object.keys(s.people).length;
    const r = decidePetition(s, 1, 'pay');
    expect(r.ok).toBe(true);
    expect(s.res.crop).toBe(5);
    expect(s.res.iron_ore).toBe(2);
    expect(Object.keys(s.people).length).toBe(pop + 2);
    expect(s.court.pending.length).toBe(0);
    expect(s.court.decided).toBe(1);
  });

  it('料不够就不让办；拖着过期只算搁置，不自动扣料', () => {
    const s = caseOf();
    s.res.crop = 0;
    expect(decidePetition(s, 1, 'pay').ok).toBe(false);
    expect(s.court.pending.length).toBe(1);
    s.hours = 101;
    runCourt(s);
    expect(s.court.pending.length).toBe(0);
    expect(s.court.ignored).toBe(1);
    expect(s.res.crop).toBe(0);
  });

  it('章程提案：拍板后写成长期口径，长班真的抬产率、拖慢养伤', () => {
    const def = PETITIONS.find(p => p.id === 'shift')!;
    const a = newGame(52);
    const d = def.draft(a);
    a.court.pending = [{ id: 1, def: 'shift', title: d.title, text: d.text, choices: d.choices, until: 100 }];
    expect(decidePetition(a, 1, 'long').ok).toBe(true);
    expect(a.charter.shift).toBe('long');
    const b = newGame(52);
    expect(tick(a, TICK_H).mult).toBeCloseTo(1.12, 6);
    expect(tick(b, TICK_H).mult).toBe(1);
    const pa = Object.values(a.people)[0];
    const pb = Object.values(b.people)[0];
    pa.injured = 10;
    pb.injured = 10;
    advance(a, 1);
    advance(b, 1);
    expect(pa.injured).toBeCloseTo(9.4, 6);
    expect(pb.injured).toBeCloseTo(9, 6);
  });

  it('移民章程：精选口径写进状态，案上撤掉', () => {
    const def = PETITIONS.find(p => p.id === 'creed')!;
    const s = newGame(53);
    const d = def.draft(s);
    s.court.pending = [{ id: 2, def: 'creed', title: d.title, text: d.text, choices: d.choices, until: 100 }];
    expect(decidePetition(s, 2, 'selective').ok).toBe(true);
    expect(s.charter.creed).toBe('selective');
    expect(s.court.pending.length).toBe(0);
  });
});
