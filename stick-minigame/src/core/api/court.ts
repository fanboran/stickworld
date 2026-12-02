/* 议事厅指令——对一件待决的事选一个选项。规则都在 sim/court，这里只做指令分发。 */

import type { GameState } from '../state/types';
import { fail, type Result } from '../util/result';
import type { Command } from './types';
import { decidePetition } from '../sim/court';

export type CourtCmd = Extract<Command, { type: 'court.choose' }>;

export function courtCmd(s: GameState, cmd: CourtCmd): Result {
  switch (cmd.type) {
    case 'court.choose':
      return decidePetition(s, cmd.id, cmd.choice);
    default:
      return fail(`不是议事厅指令：${String((cmd as Command).type)}`);
  }
}
