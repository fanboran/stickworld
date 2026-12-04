/* 签到指令——日期由外壳从平台时钟取，core 只校验收到的日期。 */

import { claimCheckin } from '../sim/checkin';
import type { GameState } from '../state/types';
import type { Command } from './types';
import type { Result } from '../util/result';

export type CheckinCmd = Extract<Command, { type: 'checkin.claim' }>;

export const checkinCmd = (s: GameState, c: CheckinCmd): Result => claimCheckin(s, c.day);
