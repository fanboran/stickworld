/* 商会委托指令——接单、撤单、交货。规则都在 sim/market，这里只做指令分发。 */

import type { GameState } from '../state/types';
import { fail, type Result } from '../util/result';
import type { Command } from './types';
import { deliverOffer, dropOffer, takeOffer } from '../sim/market';

export type MarketCmd = Extract<Command, { type: 'market.take' | 'market.drop' | 'market.deliver' }>;

export function marketCmd(s: GameState, cmd: MarketCmd): Result {
  switch (cmd.type) {
    case 'market.take':
      return takeOffer(s, cmd.id);
    case 'market.drop':
      return dropOffer(s, cmd.id);
    case 'market.deliver':
      return deliverOffer(s, cmd.id);
    default:
      return fail(`不是委托指令：${String((cmd as Command).type)}`);
  }
}
