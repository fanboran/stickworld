/* 每日任务指令——领奖是玩家的一下点击；做完自动标记，领不领由玩家。 */

import { claimDaily } from '../sim/daily';
import type { GameState } from '../state/types';
import type { Command } from './types';
import type { Result } from '../util/result';

export type DailyCmd = Extract<Command, { type: 'daily.claim' }>;

export const dailyCmd = (s: GameState, c: DailyCmd): Result => claimDaily(s, c.id);
