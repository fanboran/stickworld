/* 军备指令——编班、配装、复员、出征试炼。规则都在 sim/army，这里只做指令分发。 */

import type { GameState } from '../state/types';
import { fail, type Result } from '../util/result';
import type { Command } from './types';
import { equipArmy, muster, releaseArmy } from '../sim/army';
import { runTrial } from '../sim/expedition';

export function armyCmd(s: GameState, cmd: Command): Result {
  switch (cmd.type) {
    case 'army.muster':
      return muster(s);
    case 'army.equip':
      return equipArmy(s);
    case 'army.release':
      return releaseArmy(s);
    case 'army.trial':
      return runTrial(s, cmd.site);
    default:
      return fail(`不是军备指令：${String((cmd as Command).type)}`);
  }
}
