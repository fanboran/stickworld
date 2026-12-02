/* 收束——一场仗怎么算完。
   全灭／全军溃逃／一方撤走／攻方占住指挥所／到点按兵力判／同归于尽。
   指挥官阵亡不判负：指挥链降级运转，见 morale 与 command。 */

import type { BattleState, EndReason, Side } from './types';

export const END_TEXT: Record<EndReason, string> = {
  annihilation: '对方全灭',
  rout: '对方全军溃逃',
  withdraw: '对方撤走',
  capture: '占领指挥所',
  timeout: '到点按剩余兵力判',
  mutual: '同归于尽',
};

export function endBattle(s: BattleState, winner: Side | -1, reason: EndReason): void {
  if (s.over) return;
  s.over = { winner, reason };
  const text = winner < 0 ? `双方${END_TEXT[reason]}` : `${winner === 0 ? '攻方' : '守方'}胜（${END_TEXT[reason]}）`;
  const side: Side | undefined = winner === 0 ? 0 : winner === 1 ? 1 : undefined;
  s.log.push({ t: s.t, kind: 'end', side, text });
}
