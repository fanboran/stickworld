/* 指令分发——一个入口收全部 Command，按类转给各指令模块。 */

import type { GameState } from '../state/types';
import { fail, type Result } from '../util/result';
import type { Command } from './types';
import { orgCmd } from './org';
import { dailyCmd } from './daily';
import { checkinCmd } from './checkin';
import { buildCmd } from './build';
import { policyCmd } from './policy';
import { armyCmd } from './army';
import { marketCmd } from './market';
import { courtCmd } from './court';
import { worldCmd } from './world';

export function dispatch(s: GameState, cmd: Command): Result {
  switch (cmd.type) {
    case 'slot.putBest':
    case 'slot.put':
    case 'slot.pull':
    case 'person.pull':
    case 'org.found':
    case 'org.foundNow':
    case 'org.cancelTask':
    case 'org.dissolve':
    case 'org.upgrade':
    case 'org.expand':
    case 'org.auto':
    case 'org.setting':
    case 'org.rule':
    case 'org.wire':
      return orgCmd(s, cmd);
    case 'daily.claim':
      return dailyCmd(s, cmd);
    case 'checkin.claim':
      return checkinCmd(s, cmd);
    case 'build.queue':
    case 'build.cancel':
    case 'build.dismantle':
    case 'building.layout':
    case 'street.extend':
      return buildCmd(s, cmd);
    case 'policy.intake':
    case 'policy.accepts':
    case 'train.set':
      return policyCmd(s, cmd);
    case 'army.muster':
    case 'army.equip':
    case 'army.release':
    case 'army.trial':
      return armyCmd(s, cmd);
    case 'market.take':
    case 'market.drop':
    case 'market.deliver':
      return marketCmd(s, cmd);
    case 'court.choose':
      return courtCmd(s, cmd);
    case 'world.assault':
      return worldCmd(s, cmd);
    default:
      return fail(`未知指令：${String((cmd as Command).type)}`);
  }
}
