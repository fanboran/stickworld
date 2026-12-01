/* 规则的表现层模型——组织卡上的规则位一行，以及规则编辑器的候选。
   求值与生效全在 core/org/rules.ts；这里只把"当…则…"翻成可点的行。 */

import { ORGS } from '../core/catalog/orgs';
import {
  ORG_RULE_SLOTS, QUOTA_LEVELS, condOptions, condText, ruleActive, rulesOf, ruleSteps, ruleText, stepDefOf,
} from '../core/org/rules';
import type { GameState, Org, RuleWhen } from '../core/state/types';
import type { RuleRow, RuleSheet } from './contracts';

/** 这株组织的规则位（没有工序的组织不给规则区） */
export function ruleRows(org: Org): RuleRow[] {
  if (!ORGS[org.tpl].steps?.length) return [];
  const rules = rulesOf(org);
  return Array.from({ length: ORG_RULE_SLOTS }, (_, index) => {
    const r = rules[index] ?? null;
    return {
      index,
      summary: r ? ruleText(org, r) : '',
      done: ruleActive(r),
    };
  });
}

/** 规则编辑器抽屉的数据；组织不在/没有工序返回 null */
export function ruleSheet(s: GameState, orgId: number, index: number): RuleSheet | null {
  const org = s.orgs[orgId];
  if (!org || !ORGS[org.tpl].steps?.length) return null;
  if (!Number.isInteger(index) || index < 0 || index >= ORG_RULE_SLOTS) return null;
  const rule = rulesOf(org)[index] ?? null;
  // 条件只列选中那道工序吃得到的料：挑完动作再挑条件，短名单才点得动。
  // 当前条件即使不在名单里也保留一行，否则玩家看不到自己在哪条规则上。
  const all = condOptions(org);
  const st = rule?.act ? stepDefOf(org, rule.act.step) : undefined;
  const items = new Set<string>([...Object.keys(st?.inCity ?? {}), ...Object.keys(st?.altCity ?? {})]);
  const cur = rule?.when && rule.when !== 'always' ? rule.when : null;
  const same = (w: RuleWhen, c: typeof cur): boolean =>
    !!c && typeof w === 'object' && w.item === c.item && w.below === c.below;
  const conds = st ? all.filter(w => w === 'always' || items.has(w.item) || same(w, cur)) : [...all];
  // 当前条件不一定在候选里（阈值是旧档/手改档的自定义数，或这样料全株都不吃）：
  // 补进候选，玩家才看得到自己这条规则挂在什么条件上，而不是一片全未选中。
  // 同一样料按档位大小插进那组里（10/15/20/40），不把自定义档甩到列表末尾
  if (cur && !conds.some(w => same(w, cur))) {
    const at = conds.findIndex(w => w !== 'always' && w.item === cur.item && w.below > cur.below);
    if (at >= 0) conds.splice(at, 0, cur);
    else {
      let last = -1;
      for (let i = 0; i < conds.length; i++) {
        const w = conds[i];
        if (w !== 'always' && w.item === cur.item) last = i;
      }
      if (last >= 0) conds.splice(last + 1, 0, cur);
      else conds.push(cur);
    }
  }
  // 配额档同理：自定义档位不在 10/20/40/80 里时补进候选并按大小排好，
  // 否则选中态会落到第一档，看起来像规则被改了
  const quotaLevels = rule?.act?.kind === 'quota' && Number.isFinite(rule.act.n) && !QUOTA_LEVELS.includes(rule.act.n)
    ? [...QUOTA_LEVELS, rule.act.n].sort((a, b) => a - b)
    : QUOTA_LEVELS;
  return {
    org: orgId,
    index,
    tpl: org.tpl,
    title: `${org.name} · 规则 ${index + 1}`,
    summary: rule ? ruleText(org, rule) : '',
    when: rule?.when ?? null,
    act: rule?.act ?? null,
    conds: conds.map(w => ({
      label: w === 'always' ? '始终（无条件）' : `仓里 ${condText(w)}`,
      when: w,
    })),
    steps: ruleSteps(org).map(st => ({ id: st.id, name: st.name, out: !!st.outCity })),
    kinds: [
      { id: 'stop', label: '停线' },
      { id: 'boost', label: '增产' },
      { id: 'quota', label: '配额' },
    ],
    quotaLevels,
  };
}
