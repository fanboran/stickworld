/* 布局类提示——仓库快满与街面满了。从 advisor.tips 分出来的子域：
   这两条都跟"城市长到什么形状"有关，判据与建造菜单同源（buildBlocked / streetRoom / pickExtendSide）。
   返回 Tip，由 advisor.tips 并进提示行；不在本文件里决定提示行的排序。 */

import type { GameState } from '../state/types';
import { catRoom } from '../org/base';
import { buildBlocked } from '../sim/plan';
import { pickExtendSide, streetRoom } from '../street';
import type { Tip } from './advisor';
import { pickSide } from './format';

export function layoutTips(s: GameState): Tip[] {
  const out: Tip[] = [];
  // 仓库哪一类快满了就提示再盖一座（料装不进仓，全线停产）
  if ((['basic', 'mat', 'prod'] as const).some(c => catRoom(s, c) < 60) && !buildBlocked(s, 'shell', 'warehouse')) {
    out.push({ id: 'warehouse', cls: 'warn', text: '仓库快满', act: { kind: 'build', b: 'warehouse', side: pickSide(s) }, focus: null });
  }
  // 两翼街面都接不下 8 宽的新建筑：提示去拓街，不然"下一步"的建造会反复排不上
  if (streetRoom(s, 'left') < 8 && streetRoom(s, 'right') < 8) {
    out.push({ id: 'street', cls: 'warn', text: '街面满了', act: { kind: 'streetExtend', side: pickExtendSide(s) }, focus: { kind: 'build' } });
  }
  return out;
}
