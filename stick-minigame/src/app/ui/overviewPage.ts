/* 总览页——城里的"一天"压在一张板上：例外、今日事、产线、下一枚图章、最近呈报。
   它不复制别页的操作，只把需要玩家拍板或领取的事摆到一张桌上：先处理哪条线、今天补哪个缺口。
   情报岗有人才开这一页——这些正是情报岗汇总上来的东西。 */

import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import type { Rect } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { vflow } from '@/ui/layout/flow';
import type { HudModel } from '@/view/contracts';
import type { Bridge } from '../shell';
import { section } from './sheetParts';

export function drawOverviewPage(ui: Ui, m: HudModel, br: Bridge, area: Rect): void {
  const stamps = m.stamps.filter(s => s.at !== null).length;
  const page = { x: area.x, y: area.y, w: area.w, h: Math.max(0, area.h - 10) };
  const body = ui.panel(page, {
    id: 'overview',
    title: '总览',
    icon: '奖章',
    meta: `第 ${m.clock.day} 天 · ${m.pop.now} 人`,
    hint: '情报岗汇总上来的城市日报：商会委托要拍板，图章指下一处长进，呈报记着城里刚发生的事',
  });
  ui.beginScroll('page.overview', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 8);

  // 例外摆在最上面：这是机器自己冒出来的待办，比议事更急（不处理产线就停着）
  section(ui, f, '例外', m.exceptions.length ? `${m.exceptions.length} 件` : '没有卡住的线', true);
  if (!m.exceptions.length) {
    const r = f.row(34);
    ui.label(r, '产线都在转；卡住时会自己冒到这里', { size: 13, color: COLOR.textDim });
  }
  for (const ex of m.exceptions) {
    const head = f.row(30);
    ui.row(`ex.${ex.org}`, head, { title: ex.title, value: '卡住', tone: 'warn', static: true, hint: ex.text });
    const text = f.row(34);
    ui.label(text, ex.text, { size: 12, color: COLOR.textDim, maxLines: 2 });
    for (const ch of ex.choices) {
      const r = f.row(44);
      const clicked = ui.row(`exf.${ex.org}.${ch.id}`, r, {
        title: ch.label,
        sub: ch.hint,
        value: ch.cost,
        tone: 'plain',
        chevron: true,
        hint: ch.hint,
      });
      if (clicked) br.command(ch.cmd);
    }
    f.space(4);
  }
  f.space(2);

  // 签到：七天一轮的物资补给；按真实日期，一天一次
  section(ui, f, '签到', `连续 ${m.checkin.streak} 天 · 已签 ${m.checkin.total} 次`, true);
  {
    const r = f.row(44);
    const clicked = ui.row('checkin.claim', r, {
      title: `第 ${m.checkin.index + 1}/7 天`,
      sub: m.checkin.doneToday ? '今天已签 · 明天再来' : `领 ${m.checkin.reward.name}×${m.checkin.reward.n}`,
      value: m.checkin.doneToday ? '✓' : '签',
      tone: m.checkin.doneToday ? 'success' : 'accent',
      chevron: !m.checkin.doneToday,
      hint: '七天一轮，奖励是现有物资；连续签不额外加倍数',
    });
    if (clicked && !m.checkin.doneToday) br.checkin();
  }
  f.space(2);

  // 今日：三个活口，按当天的增量算；办成后点一下领取，奖励进库
  section(ui, f, '今日', `第 ${m.daily.day} 天 · 已办 ${m.daily.done}`, true);
  for (const g of m.daily.goals) {
    const r = f.row(38);
    const canClaim = g.done && !g.claimed;
    const clicked = ui.row(`daily.${g.id}`, r, {
      title: g.name,
      sub: g.claimed ? '已领' : canClaim ? `领 ${g.reward.name}×${g.reward.n}` : `${g.progress}/${g.target}`,
      value: g.claimed ? '✓' : canClaim ? '领' : '',
      tone: g.claimed ? 'success' : canClaim ? 'accent' : 'plain',
      chevron: canClaim,
      hint: canClaim
        ? `领 ${g.reward.name}×${g.reward.n}：进仓受仓储上限约束`
        : g.claimed ? '这项今天已经领过' : '按当天的增量算：建成的房、派上工的人、写好的规则、接好的供料线、打赢的仗都算',
    });
    if (clicked && canClaim) br.command({ type: 'daily.claim', id: g.id });
  }
  f.space(2);

  // 产线：组织这台机器每时吃什么、出什么、卡在哪；点一行钻到那一株组织
  section(ui, f, '产线', m.flows.length ? `${m.flows.length} 条在转` : '还没有开工的采制线', true);
  if (!m.flows.length) {
    const r = f.row(32);
    ui.label(r, '成立采集或制造组织，这里就会列出每时的进出与卡点', { size: 12, color: COLOR.textFaint, maxLines: 1 });
  }
  for (const x of m.flows) {
    const r = f.row(46);
    const clicked = ui.row(`flow.${x.id}`, r, {
      title: x.name,
      sub: `进 ${x.input || '—'} → 出 ${x.output || '—'}`,
      value: x.bind || '顺',
      tone: x.quiet ? (x.bind ? 'dim' : 'success') : x.bind ? 'warn' : 'success',
      chevron: true,
      hint: x.bind
        ? `${x.name} ${x.quiet ? '此刻歇着' : '此刻卡在'}：${x.bind}。点一下看它的岗位与设备`
        : `${x.name} 按现在的岗位、设备与属性，每时能进能出这么多。点一下看它的编制`,
    });
    if (clicked) br.focus({ kind: 'org', id: x.id, first: true });
  }
  f.space(2);

  // 二、下一枚图章：把长线目标摆出来，不必翻设置里的图章墙
  section(ui, f, '下一枚图章', `${stamps}/${m.stamps.length}`, true);
  const next = m.stamps.filter(s => s.at === null).slice(0, 3);
  if (!next.length) {
    const r = f.row(34);
    ui.label(r, '图章墙已经集满——城里的事还在转。', { size: 13, color: COLOR.success });
  }
  for (const s of next) {
    const r = f.row(48);
    ui.row(`ov.stamp.${s.id}`, r, {
      title: s.title,
      sub: s.how,
      value: s.progress !== null ? `${Math.round(s.progress * 100)}%` : '',
      tone: s.progress !== null && s.progress >= 1 ? 'success' : 'dim',
      static: true,
    });
  }
  f.space(2);

  // 三、呈报：最近发生的事，新的在上
  section(ui, f, '最近呈报', '', true);
  for (const t of m.feed.slice(0, 8)) {
    const r = f.row(24);
    const color = t.cls === 'good' ? COLOR.success : t.cls === 'bad' ? COLOR.danger : t.cls === 'warn' ? COLOR.warn : COLOR.textDim;
    drawText(ui.ctx, `第 ${Math.floor(t.t / 24) + 1} 天 · ${t.text}`, r.x, r.y + 12, { size: 12, color, maxWidth: r.w }, ui.dpr);
  }
  if (!m.feed.length) {
    const r = f.row(26);
    ui.label(r, '还没有呈报', { size: 12, color: COLOR.textFaint });
  }
  f.space(6);
  ui.endScroll(f.cursor);
}
