/* 总览页——城里的"一天"压在一张板上：商会委托（接单/交货/撤单）、下一枚图章、最近呈报。
   它不复制别页的操作，只把需要玩家拍板的事摆到一张桌上：接哪单、先赶哪条产线、下一步奔哪枚图章。
   情报岗有人才开这一页——这些正是情报岗汇总上来的东西。 */

import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import type { Rect } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { vflow } from '@/ui/layout/flow';
import type { HudModel } from '@/view/contracts';
import type { Bridge } from '../shell';
import { itemIcon } from './icons';
import { section } from './sheetParts';

/** 一张委托：要的货、回礼、还剩几时；接过的才能交 */
function contractCard(ui: Ui, m: HudModel, id: number, r: Rect, br: Bridge): void {
  const c = m.market.rows.find(x => x.id === id);
  if (!c) return;
  const head = { x: r.x, y: r.y, w: r.w, h: 50 };
  ui.row(`ov.c.${c.id}`, head, {
    title: `${c.wantName} ×${c.need}`,
    sub: `仓库 ${Math.floor(c.have)} · 剩 ${c.left} 时${c.taken ? ' · 已接' : ''}`,
    icon: itemIcon(c.want),
    value: `换 ${c.getName}×${c.amount}`,
    tone: c.taken ? (c.canDeliver ? 'success' : 'warn') : 'plain',
    static: true,
  });
  // 接单 / 交货 与 撤单：两个动作并排，按承接位与库存给禁用原因
  const by = r.y + 54;
  const bw = (r.w - 6) / 2;
  if (c.taken) {
    if (
      ui.button(`ov.deliver.${c.id}`, { x: r.x, y: by, w: bw, h: 40 }, '交货', {
        kind: 'primary',
        glyph: 'check',
        size: 14,
        disabled: !c.canDeliver,
        reason: c.why || '仓库不够',
        hint: `交出 ${c.wantName}×${c.need}，换回 ${c.getName}×${c.amount}`,
      })
    ) {
      br.command({ type: 'market.deliver', id: c.id });
    }
  } else if (
    ui.button(`ov.take.${c.id}`, { x: r.x, y: by, w: bw, h: 40 }, '接单', {
      kind: 'accent',
      size: 14,
      disabled: !c.canTake,
      reason: '手上已接两单',
      hint: `接这单，占一个承接位；到期前从仓库交 ${c.need} 件`,
    })
  ) {
    br.command({ type: 'market.take', id: c.id });
  }
  if (
    ui.button(`ov.drop.${c.id}`, { x: r.x + bw + 6, y: by, w: bw, h: 40 }, '撤单', {
      kind: 'normal',
      size: 13,
      hint: c.taken ? '放弃已接的单，记一次错过' : '把这张单从板上撤掉',
    })
  ) {
    br.command({ type: 'market.drop', id: c.id });
  }
}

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

  // 〇、议事厅——案上待决的事优先摆在最上面：这些是等玩家定方向的事，不是后台能办的活
  section(ui, f, '待决', m.court.cards.length ? `${m.court.cards.length} 件 · 已决 ${m.court.decided}` : `已决 ${m.court.decided}${m.court.ignored ? ` · 搁置 ${m.court.ignored}` : ''}`, true);
  if (!m.court.cards.length) {
    const r = f.row(34);
    ui.label(r, m.court.next > 0 ? `案上暂无待决——约 ${m.court.next} 时后再递` : '案上暂无待决', { size: 13, color: COLOR.textDim });
  }
  for (const p of m.court.cards) {
    const head = f.row(30);
    ui.label(head, p.title, { size: 15, color: COLOR.text, bold: true, maxLines: 1 });
    drawText(ui.ctx, `剩 ${p.left} 时`, head.x + head.w, head.y + head.h / 2, { size: 12, color: p.left < 8 ? COLOR.warn : COLOR.textDim, align: 'right' }, ui.dpr);
    const text = f.row(38);
    ui.label(text, p.text, { size: 12, color: COLOR.textDim, maxLines: 2 });
    for (const ch of p.choices) {
      const r = f.row(44);
      const clicked = ui.row(`ct.${p.id}.${ch.id}`, r, {
        title: ch.label,
        sub: ch.hint,
        value: ch.can ? ch.cost.map(c => `${c.name}×${c.need}`).join('·') : '料不够',
        tone: ch.can ? 'plain' : 'dim',
        chevron: ch.can,
        hint: ch.hint,
      });
      if (clicked) {
        if (ch.can) br.command({ type: 'court.choose', id: p.id, choice: ch.id });
        else ui.toast('仓库里的料不够', 'warn');
      }
    }
    f.space(4);
  }
  f.space(2);

  // 章程：议事厅定下的长期口径。这里只回顾，改在议事厅的提案里拍板
  section(ui, f, '章程', '议事厅拍板可改', true);
  for (const [id, title, value, hint] of [
    ['shift', '工班', m.charter.shift, '长班全城多出活、伤号好得慢；短班反过来。议事厅会再递班次的事。'],
    ['creed', '移民', m.charter.creed, '广纳人口长得快；精选人少一半但底子高一档。议事厅会再递移民章程。'],
  ] as const) {
    const r = f.row(40);
    ui.row(`charter.${id}`, r, { title, sub: value, static: true, hint });
  }
  f.space(2);

  // 一、商会委托——总览页上另一块要动手的板
  const mk = m.market;
  section(ui, f, '商会委托', `${mk.taken}/${mk.max} 已接 · 已交 ${mk.done}${mk.missed ? ` · 错过 ${mk.missed}` : ''}`, true);
  if (!mk.rows.length) {
    const r = f.row(44);
    ui.label(r, mk.next > 0 ? `商队还在路上——约 ${mk.next} 时后递单` : '板上空着，等下一支商队', { size: 13, color: COLOR.textDim });
  }
  for (const c of mk.rows) {
    const r = f.row(100);
    contractCard(ui, m, c.id, r, br);
    f.space(4);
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
