/* 议事厅——案上会来事、选项扣料见效、拖过期只搁置不替玩家扣料。 */

import { describe, expect, it } from 'vitest';
import { advance, courtView, decidePetition, newGame, runCourt, type GameState } from '@/core';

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
});
