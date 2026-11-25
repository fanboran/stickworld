/* 开发用：把一局照着引导跑到第 hours 时，交出那一刻的状态、布局与生活——演示页与截图工位用，
   让画面永远是"真实经济跑出来的城镇"，不是手摆的假数据。正式游戏不走这里。 */

import { advise, advisorSpare, applyAct, newGame, tips, advance, type GameState } from '../core';
import { layoutTown, type Layout } from './layout';
import { TownLife } from './townLife';
import { buildTownView } from './townView';
import type { TownView } from './contracts';

export interface DemoTown {
  s: GameState;
  layout: Layout;
  life: TownLife;
  /** 再走 dt 秒（只动生活、不动账）并出这一帧的视图 */
  frame(dt: number): TownView;
  dispose(): void;
}

export function demoTown(hours: number, seed = 7): DemoTown {
  const s = newGame(seed);
  const life = new TownLife(s.seed);
  let layout = layoutTown(s);
  for (let h = 0; h < hours; h++) {
    const step = advise(s);
    if (step?.act) applyAct(s, step.act);
    for (const tip of tips(s)) if (tip.act) applyAct(s, tip.act, advisorSpare(s));
    for (let f = 0; f < 10; f++) {
      advance(s, 0.1);
      life.update(s, 0.1, 1, layout);
    }
    layout = layoutTown(s);
  }
  return {
    s,
    get layout() {
      return layout;
    },
    life,
    frame(dt) {
      life.update(s, dt, 1, layout);
      return buildTownView(s, layout, life);
    },
    dispose: () => life.dispose(),
  };
}
