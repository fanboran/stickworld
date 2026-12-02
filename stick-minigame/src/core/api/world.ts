/* 世界层指令——城邦攻取。规则都在 sim/world，这里只做指令分发。 */

import type { GameState } from '../state/types';
import { fail, type Result } from '../util/result';
import { assaultCity } from '../sim/world';
import type { Command } from './types';

export function worldCmd(s: GameState, cmd: Command): Result {
  switch (cmd.type) {
    case 'world.assault':
      return assaultCity(s, cmd.city);
    default:
      return fail(`不是世界层指令：${String((cmd as Command).type)}`);
  }
}
