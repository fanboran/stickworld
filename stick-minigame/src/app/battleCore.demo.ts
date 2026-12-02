/* 战斗渲染 × 核心模拟的对接口演示（?demo=battleCore）——不接军备，只验
   battleFromCore 把无头战斗翻成画得出来的视图：真打一场 8 对 4，画到屏幕上。
   node scripts/probe.mjs --demo battleCore --script "return true" --shot temp/dbg/battlecore.png */

import { createBattle, step, type BattleSpec } from '@/core/battle';
import { createBattleScene } from '@/render/battleScene';
import type { DemoModule } from './devApp';
import { battleViewOf, type DeadSince } from './scene/battleFromCore';

const squad = (n: number, name: string, weapon: 'sword' | 'tool') => ({
  name,
  leader: 0,
  members: Array.from({ length: n }, (_, i) => ({
    pid: i + 1,
    name: `${name}${i + 1}`,
    attr: { str: 6, int: 4, agi: 5, cft: 4, cmd: 3 },
    gear: weapon === 'sword' ? { weapon: 'sword' as const, shield: i < 2, armor: i < 2 ? ('padded_armor' as const) : null, helm: false, ammo: 0 } : undefined,
    militia: weapon === 'tool',
  })),
});

const SPEC: BattleSpec = {
  seed: 20261129,
  form: 'camp',
  timeLimit: 120,
  auto: [true, true],
  attacker: { squads: [squad(8, '常备军', 'sword')], defaultOrder: 'attack' },
  defender: { squads: [squad(4, '山贼', 'tool')], personality: 'aggressive', defaultOrder: 'hold' },
};

const mod: DemoModule = {
  mount(root, opts) {
    const scene = createBattleScene(root, { w: opts.w, h: opts.h });
    let state = createBattle(SPEC);
    let dead: DeadSince = new Map();
    let acc = 0;
    let wait = 0;
    opts.onFrame(dt => {
      if (!state.over) {
        acc += Math.min(dt, 0.1);
        while (acc >= state.dt && !state.over) {
          step(state);
          acc -= state.dt;
        }
        // 镜头手动对准战线：自动跟随在窄屏上偶发失准， dimostration 里先固定看人堆
        const alive = state.units.filter(u => u.state !== 'dead' && u.state !== 'departed' && u.state !== 'routing' && u.state !== 'retreating');
        scene.setCamera(alive.length ? alive.reduce((a, u) => a + u.x, 0) / alive.length : 30, Number.NaN);
        scene.setView(battleViewOf(state, dead));
        scene.render(dt);
        return;
      }
      // 打完停两秒再重开，方便截图与观察
      wait += dt;
      if (wait > 2) {
        state = createBattle(SPEC);
        dead = new Map();
        wait = 0;
        acc = 0;
      }
      scene.setView(battleViewOf(state, dead));
      scene.render(dt);
    });
  },
};

export default mod;
