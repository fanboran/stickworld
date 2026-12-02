/* 规则编辑器（从组织卡的规则位点进来的抽屉）的视图契约。
   面板只负责把"当什么→做什么"摆成可点的行；规则怎么求值、怎么落进模拟全在 core/org/rules.ts。 */

import type { OrgTplId } from '../../core/catalog/orgs';
import type { RuleAct, RuleWhen } from '../../core/state/types';

export type RuleKind = 'stop' | 'boost' | 'quota';

export interface RuleSheet {
  org: number;
  /** 规则位下标 */
  index: number;
  tpl: OrgTplId;
  /** 抽屉标题："锯木坊 · 规则 1" */
  title: string;
  /** 当前一句话；空位时为空串 */
  summary: string;
  when: RuleWhen | null;
  act: RuleAct | null;
  /** 条件候选：始终与"仓里某料低于 N"；当前条件不在候选里时也保留一行 */
  conds: { label: string; when: RuleWhen }[];
  /** 动作候选的工序（停线／增产／配额都落在这里）；out＝产出入仓，配额只对这类工序有意义 */
  steps: { id: string; name: string; out: boolean }[];
  kinds: readonly { id: RuleKind; label: string }[];
  quotaLevels: readonly number[];
}
