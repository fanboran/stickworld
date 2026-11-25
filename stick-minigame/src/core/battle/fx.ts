/* 表现层事件——命中、格挡、阵亡、溃逃、号令这类"发生了什么"的瞬时事件。
   核心层只管往里记；表现层每帧取走新增的（按 seq 增量）去放特效。环形缓冲，只留最近一批。 */

import type { BattleState, FxKind, Side } from './types';

export const FX_MAX = 240;

export function addFx(
  s: BattleState,
  kind: FxKind,
  x: number,
  y: number,
  z: number,
  extra: { side?: Side; text?: string; amount?: number } = {},
): void {
  s.fx.push({ seq: ++s.fxSeq, kind, x, y, z, t: s.t, ...extra });
  if (s.fx.length > FX_MAX) s.fx.splice(0, s.fx.length - FX_MAX);
}
