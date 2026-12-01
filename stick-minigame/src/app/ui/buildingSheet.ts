/* 建筑面板的正文——这座是什么、归谁汇报、谁在这儿、卡没卡、能装什么、空着时能成立什么。
   布局只走 vflow 与控件库；料单、槽位行从 pages 共用，面板自己不读核心状态。 */

import { QUIET, type Act, type BuildingId, type OrgTplId, type Side } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import type { Rect } from '@/ui/core/types';
import { drawText, measure } from '@/ui/draw/text';
import { KIT } from '@/ui/draw/theme';
import { vflow } from '@/ui/layout/flow';
import type { BuildingSheet } from '@/view/contracts';
import type { Bridge } from '../shell';
import { orgIcon } from './icons';
import { billText, slotRow } from './pages';
import { section } from './sheetParts';

/** 建筑剖面：几层楼、楼上装着什么设备、底层坐着几个人——不是一行行设置，是这座房子的截面 */
function crossSection(ui: Ui, sh: BuildingSheet, b: BuildingId | null, r: Rect): void {
  const ctx = ui.ctx;
  const floors = Math.max(1, sh.maxStoreys);
  const fh = 22;
  const w = Math.min(232, r.w - 12);
  const x = r.x + (r.w - w) / 2;
  const base = r.y + r.h - 4;
  const top = base - floors * fh;
  // 墙：深色木构，立柱与斜撑压出骨架
  ctx.fillStyle = 'rgba(20, 16, 11, 0.92)';
  ctx.fillRect(x, top, w, floors * fh);
  ctx.strokeStyle = 'rgba(232, 222, 200, 0.22)';
  ctx.lineWidth = 1;
  for (const k of [0.25, 0.5, 0.75]) {
    const px = x + w * k;
    ctx.beginPath();
    ctx.moveTo(px, top);
    ctx.lineTo(px, base);
    ctx.stroke();
  }
  ctx.beginPath();
  ctx.moveTo(x + 2, base - 2);
  ctx.lineTo(x + w * 0.25, top + floors * fh - fh + 3);
  ctx.moveTo(x + w - 2, base - 2);
  ctx.lineTo(x + w * 0.75, top + floors * fh - fh + 3);
  ctx.stroke();
  // 楼板与窗：已建的垫暖色、开窗；没建的虚线等在那儿
  for (let i = 0; i < floors; i++) {
    const fy = base - i * fh;
    if (i < sh.storeys) {
      ctx.fillStyle = 'rgba(242, 173, 64, 0.05)';
      ctx.fillRect(x + 1, fy - fh + 1, w - 2, fh - 1);
      ctx.strokeStyle = 'rgba(232, 222, 200, 0.35)';
      ctx.lineWidth = 1.6;
      ctx.beginPath();
      ctx.moveTo(x, fy);
      ctx.lineTo(x + w, fy);
      ctx.stroke();
      const lit = (sh.org?.slots.some(sl => sl.on > 0) ?? false) || sh.interior.some(it => it.installed);
      for (const wk of [0.14, 0.64]) {
        const wx = x + w * wk;
        const wy = fy - fh + 6;
        ctx.fillStyle = lit ? 'rgba(242, 173, 64, 0.55)' : 'rgba(232, 222, 200, 0.06)';
        ctx.fillRect(wx, wy, 16, 9);
        ctx.strokeStyle = 'rgba(232, 222, 200, 0.3)';
        ctx.lineWidth = 1;
        ctx.strokeRect(wx + 0.5, wy + 0.5, 15, 8);
      }
    } else {
      ctx.setLineDash([3, 3]);
      ctx.strokeStyle = 'rgba(232, 222, 200, 0.12)';
      ctx.beginPath();
      ctx.moveTo(x + 1, fy);
      ctx.lineTo(x + w - 1, fy);
      ctx.stroke();
      ctx.setLineDash([]);
    }
  }
  // 家具：民居是床，仓库是货箱，其余是工作台——空房子也看得出是干什么的
  for (let i = 0; i < Math.min(sh.storeys, floors); i++) {
    const fy = base - i * fh;
    if (b === 'house') {
      // 床分在门两边：中间留给门洞
      for (const bx of [x + 10, x + 56, x + w - 100, x + w - 54]) {
        const by = fy - 12;
        ctx.strokeStyle = 'rgba(232, 222, 200, 0.35)';
        ctx.lineWidth = 1;
        ctx.strokeRect(bx, by, 38, 10);
        ctx.beginPath();
        ctx.moveTo(bx, by + 4);
        ctx.lineTo(bx + 38, by + 4);
        ctx.stroke();
      }
    } else if (b === 'warehouse') {
      for (let k = 0; k < 4; k++) {
        const cx = x + 12 + k * 52;
        ctx.strokeStyle = 'rgba(232, 222, 200, 0.32)';
        ctx.strokeRect(cx, fy - 13, 22, 12);
        ctx.beginPath();
        ctx.moveTo(cx, fy - 8);
        ctx.lineTo(cx + 22, fy - 8);
        ctx.stroke();
      }
    } else {
      ctx.strokeStyle = 'rgba(232, 222, 200, 0.32)';
      ctx.strokeRect(x + 14, fy - 10, w - 28, 5);
    }
  }
  // 设备：已装琥珀实块、未装虚框；按层摆开
  sh.interior.slice(0, 8).forEach((it, i) => {
    const fl = sh.storeys > 1 ? 1 + (i % (sh.storeys - 1)) : 0;
    const ex = x + 42 + (i % 4) * 34;
    const ey = base - fl * fh - 18;
    if (ex > x + w - 18) return;
    if (it.installed) {
      ctx.fillStyle = COLOR.accent;
      ctx.fillRect(ex, ey, 7, 7);
    } else {
      ctx.strokeStyle = 'rgba(232, 222, 200, 0.25)';
      ctx.strokeRect(ex + 0.5, ey + 0.5, 6, 6);
    }
  });
  // 门与台阶
  const dw = 16;
  ctx.strokeStyle = 'rgba(232, 222, 200, 0.4)';
  ctx.beginPath();
  ctx.moveTo(x + w / 2 - dw / 2, base);
  ctx.lineTo(x + w / 2 - dw / 2, base - 12);
  ctx.quadraticCurveTo(x + w / 2, base - 21, x + w / 2 + dw / 2, base - 12);
  ctx.lineTo(x + w / 2 + dw / 2, base);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(x + w / 2 - dw / 2 - 4, base + 2);
  ctx.lineTo(x + w / 2 + dw / 2 + 4, base + 2);
  ctx.stroke();
  // 人：底层圆点，空岗空心
  let px = x + 10;
  const yy = base - 4;
  for (const s of sh.org?.slots ?? []) {
    for (let k = 0; k < s.cap; k++) {
      if (px > x + w - 12) break;
      ctx.beginPath();
      ctx.arc(px, yy, 2.4, 0, Math.PI * 2);
      if (k < s.on) {
        ctx.fillStyle = '#e8dfc8';
        ctx.fill();
      } else {
        ctx.strokeStyle = 'rgba(232, 222, 200, 0.3)';
        ctx.stroke();
      }
      px += 7;
    }
  }
  // 屋顶：出檐的坡顶压在墙上
  ctx.fillStyle = 'rgba(30, 24, 17, 0.96)';
  ctx.beginPath();
  ctx.moveTo(x - 8, top + 1);
  ctx.lineTo(x + w / 2, top - 17);
  ctx.lineTo(x + w + 8, top + 1);
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = COLOR.borderPanel;
  ctx.lineWidth = 1.2;
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(x + w / 2, top - 17);
  ctx.lineTo(x + w / 2, top - 23);
  ctx.stroke();
}

/** 建筑面板正文；/** 建筑面板正文；返回内容总高（抽屉先量后排） */
export function buildingBody(ui: Ui, sh: BuildingSheet, br: Bridge, body: Rect, paint: boolean): number {
  const ctx = ui.ctx;
  const f = vflow({ x: 0, y: 4, w: body.w, h: 1e5 }, 4);
  const plot = sh.key.startsWith('plot:');
  const at = sh.key.indexOf('#');
  const b: BuildingId | null = plot ? null : (sh.key.slice(0, at) as BuildingId);
  const idx = plot ? -1 : Number(sh.key.slice(at + 1));

  const tone = sh.status === 'ok' ? COLOR.success : sh.status === 'stalled' ? COLOR.danger : sh.status === 'building' ? COLOR.accent : COLOR.textDim;
  const word = { ok: '运转中', stalled: '卡住了', building: '施工中', empty: '空着' }[sh.status];
  const r0 = f.row(30);
  if (paint) {
    const ww = measure(ctx, word, 16, true);
    const floors = !plot && sh.maxStoreys > 1 ? 70 : 0;
    drawText(ctx, word, 0, r0.y + 15, { size: 16, color: tone, bold: true }, ui.dpr);
    drawText(ctx, sh.note, ww + 10, r0.y + 15, { size: 13, color: sh.status === 'stalled' ? COLOR.warn : COLOR.textDim, maxWidth: r0.w - ww - 10 - floors }, ui.dpr);
    if (floors) drawText(ctx, `${sh.storeys}/${sh.maxStoreys} 层`, r0.w, r0.y + 15, { size: 13, color: COLOR.textDim, align: 'right' }, ui.dpr);
  }
  const rd = f.row(ui.wrap(sh.desc, 13, body.w, false, 2).length * 18 + 4);
  if (paint) ui.label(rd, sh.desc, { size: 13, color: COLOR.textDim, maxLines: 2 });

  // 剖面：层数、设备、在岗的人，先让人看见这座房子本身
  if (!plot) {
    const rsec = f.row(20 + Math.max(1, sh.maxStoreys) * 20 + 8);
    if (paint) crossSection(ui, sh, b, rsec);
    f.space(4);
  }
  // 这条线的稳态吞吐：进什么、出什么、卡在哪（只在驻了采制组织时）
  if (sh.org?.flow && (sh.org.flow.input || sh.org.flow.output)) {
    const rf = f.row(20);
    if (paint) {
      const bind = sh.org.flow.bind;
      drawText(ctx, `进 ${sh.org.flow.input || '—'} → 出 ${sh.org.flow.output || '—'}`, 0, rf.y + 12, { size: 12, color: COLOR.textDim, maxWidth: rf.w - (bind ? 110 : 0) }, ui.dpr);
      if (bind) drawText(ctx, bind, rf.w, rf.y + 12, { size: 12, color: COLOR.warn, align: 'right', maxWidth: 108 }, ui.dpr);
    }
  }
  // 门口货堆与运距：产出先堆门口，运输队来收才进仓；离仓越远，一趟越久
  if (!plot && (sh.haul.out > 0 || sh.org)) {
    const rh = f.row(20);
    if (paint) {
      const full = sh.haul.out >= sh.haul.cap - 0.01;
      const stack = sh.haul.items.map(i => `${i.name}×${Math.round(i.amount)}`).join('、');
      const text = full
        ? `门口货堆满了 ${Math.round(sh.haul.out)}/${sh.haul.cap} · 到仓 ${Math.round(sh.haul.distance)}格`
        : `门口 ${sh.haul.out > 0 ? `${Math.round(sh.haul.out)}/${sh.haul.cap}` : '空'} · 到仓 ${Math.round(sh.haul.distance)}格 · 运 ${sh.haul.factor.toFixed(2)}×`;
      drawText(ctx, text, 0, rh.y + 12, { size: 12, color: full ? COLOR.danger : COLOR.textDim, maxWidth: rh.w }, ui.dpr);
      ui.hit('bs.haul', rh, {
        hint: `坊里的产出先堆在门口，运输队来收才进仓；离仓越远，一趟越久。货堆满了产线就停。${stack ? `门口：${stack}` : ''}`,
        pass: true,
      });
    }
  }

  // 建筑归市政厅生产槽的占用者汇报：人顶岗时点回市政厅，机构入驻时点开那支组织
  if (!plot) {
    const rs = f.row(34);
    if (paint) {
      const st = sh.steward;
      const clicked = ui.row('bs.steward', rs, {
        title: st ? `生产岗 · ${st.name}` : '生产岗空着',
        sub: '',
        value: st ? '' : '去派人',
        tone: st ? 'plain' : 'warn',
        chevron: true,
        hint: st ? '建造与设备归这个岗汇报：点一下看它在哪' : '这座建筑还没人接手：先去市政厅生产岗派人',
      });
      if (clicked) {
        if (st?.kind === 'org') br.focus({ kind: 'org', id: st.orgId });
        else br.focus({ kind: 'building', b: 'hall', idx: 0 });
      }
    }
  }

  if (sh.build) {
    const rb = f.row(50);
    if (paint) {
      ui.progressBar({ x: 0, y: rb.y + 24, w: rb.w, h: KIT.barH }, sh.build.progress, { id: `bs.${sh.key}`, color: sh.build.waiting ? COLOR.warn : undefined });
      drawText(ctx, sh.build.phase, 0, rb.y + 10, { size: 14, color: COLOR.text, bold: true }, ui.dpr);
      drawText(ctx, sh.build.waiting ? '等料' : `${Math.round(sh.build.progress * 100)}%`, rb.w, rb.y + 10, { size: 13, color: sh.build.waiting ? COLOR.warn : COLOR.textDim, align: 'right' }, ui.dpr);
    }
    f.space(8);
  }
  if (plot && !sh.build) {
    const rp = f.row(48);
    const side = sh.key.slice(5) as Side;
    if (paint && ui.button('bs.pick', rp, '选一座盖在这里', { kind: 'accent', glyph: 'plus', hint: '打开建造菜单：盖在这头的扩建位上' })) br.focus({ kind: 'plot', side });
    f.space(8);
  }

  const o = sh.org;
  if (o) {
    section(ui, f, `驻在这里：${o.name}`, o.tplName, paint);
    for (const s of o.slots) {
      const rs = f.row(46);
      if (paint) slotRow(ui, o, s, rs, br, false);
    }
    for (const w of o.stalls) {
      const rw = f.row(20);
      // 歇线（库存达标/规则停线/配额到线）灰字，真卡住才黄字
      if (paint) ui.label(rw, w, { size: 13, color: QUIET.includes(w) ? COLOR.textDim : COLOR.warn, maxLines: 1 });
    }
    if (o.slots.some(s => s.on < s.cap && s.cap > 0)) {
      const rf = f.row(46);
      if (paint && ui.button('bs.staff', rf, '补齐人手', { kind: 'accent', icon: '火柴人', hint: '每个空着的岗位都放上最合适的人' })) {
        for (const s of o.slots) if (s.on < s.cap && s.cap > 0) br.command({ type: 'slot.putBest', org: o.id, slot: s.id });
      }
    }
    f.space(8);
  }

  if (sh.foundable.length) {
    const ready = sh.foundable.filter(x => !x.blocked).length;
    section(ui, f, '在这里成立', ready ? `${ready} 个现在就能成立` : '暂时都成立不了', paint);
    for (const x of sh.foundable) {
      const rx = f.row(58);
      const tpl = x.tpl as OrgTplId;
      const clicked = paint && ui.row(`bs.found.${x.tpl}`, rx, {
        title: x.name,
        icon: orgIcon(tpl),
        sub: x.desc,
        value: x.blocked || '可成立',
        tone: x.blocked ? 'warn' : 'accent',
        chevron: !x.blocked,
        hint: x.blocked ? `现在成立不了：${x.blocked}` : '点一下开始筹建：先要有待业的经办人，读条建出组织后他转任主管',
      });
      if (clicked) {
        if (x.blocked) ui.toast(x.blocked, 'warn');
        else br.act({ kind: 'ensureOrg', tpl } satisfies Act);
      }
    }
    f.space(8);
  }

  if (sh.interior.length) {
    section(ui, f, `室内设备 ${sh.interior.filter(i => i.installed).length}/${sh.interior.length}`, '装了设备才解锁对应工序', paint);
    for (const it of sh.interior) {
      const bill = billText(it.cost);
      const sub = it.installed ? (it.effect ?? it.unlock ?? '已装好') : it.why || `${it.unlock ? `解锁${it.unlock} · ` : ''}${bill.text}${it.effect ? `　${it.effect}` : ''}`;
      const lack = it.needFix && !it.installed;
      const rr = f.row(it.installed ? 46 : 52);
      const clicked =
        paint &&
        ui.row(`bs.fit.${it.id}`, rr, {
          title: it.name,
          glyph: it.installed ? 'check' : 'plus',
          sub,
          value: it.installed ? '已装' : lack ? '缺' : it.canInstall ? '安装' : '',
          tone: it.installed ? 'success' : lack ? 'warn' : it.canInstall ? 'accent' : it.why ? 'warn' : bill.lacking ? 'warn' : 'dim',
          chevron: !it.installed && it.canInstall,
          hint: it.installed ? (it.effect ?? '已经装好了') : lack ? `产线缺这件设备：${bill.text}。点一下排进施工队列` : it.why || `要料：${bill.text}。点一下排进施工队列`,
        });
      if (clicked) {
        if (it.installed) ui.toast(it.effect ?? '已经装好了', 'info');
        else if (it.canInstall && b) br.act({ kind: 'install', b, idx, item: it.id });
        else ui.toast(it.why || '料还不齐', 'warn');
      }
    }
    f.space(8);
  }

  if (b && !plot && sh.maxStoreys > 1) {
    const rf = f.row(48);
    if (paint) {
      ui.label(
        { x: 0, y: rf.y, w: rf.w - 112, h: rf.h },
        sh.floor.can ? `加一层：现在 ${sh.storeys} 层，最多 ${sh.maxStoreys} 层` : `加不了：${sh.floor.why}`,
        { size: KIT.text.value, maxLines: 2 },
      );
      if (ui.button('bs.floor', { x: rf.w - 104, y: rf.y, w: 104, h: 46 }, '加层', { glyph: 'plus', disabled: !sh.floor.can, reason: sh.floor.why, hint: '往上加一层：拆旧顶、接柱、架楼板、砌墙、盖新顶。层多了室内容量跟着涨' })) {
        br.command({ type: 'build.queue', kind: 'floor', b, idx });
      }
    }
  }
  return f.cursor;
}
