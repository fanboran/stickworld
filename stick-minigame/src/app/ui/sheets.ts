/* 抽屉——建造菜单、建筑面板、占位页。都从屏幕底下升起：点遮罩、点叉、往下拽都关得掉。
   开合动画由适配器记账（外壳把面板收走后，这里还要照旧画到滑下去的动画走完）。
   高度按内容算、封顶屏高的七成，超出的部分在抽屉里滚——小屏上不删内容，只多滚两下。 */

import type { Act, BuildingId, OrgTplId, Side } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { Rect } from '@/ui/core/types';
import { drawIcon } from '@/ui/draw/icons';
import { drawText, measure } from '@/ui/draw/text';
import { KIT } from '@/ui/draw/theme';
import { sketchBox } from '@/ui/draw/sketch';
import { vflow, type VFlow } from '@/ui/layout/flow';
import type { BuildCard, BuildCrew, BuildingSheet } from '@/view/contracts';
import type { ArmyView } from '@/core/sim/army';
import type { ArmyLast } from '@/core/state/types';
import type { SheetModel } from '../ports';
import type { Bridge } from '../shell';
import { BUILDING_ICON, itemIcon, orgIcon } from './icons';
import { billText, slotRow } from './pages';

interface ShellOpts {
  open: boolean;
  close: () => void;
  /** 滑下去的动画走完了：适配器据此把面板丢掉 */
  closed: () => void;
  /** 正文最高多少（像素）；缺省屏高的七成 */
  cap?: number;
}

/** 抽屉正文：paint=false 时只推进排版、返回内容总高；paint=true 时才画控件 */
export type Content = (body: Rect, paint: boolean) => number;

/** 抽屉壳：先量内容多高，再按内容高开；放不下的进滚动视图。
    游戏面板共用 id "sheet"——换面板时原地换内容，不重新升起；要叠在它上面的（设置）另给 id */
export function shell(ui: Ui, o: ShellOpts, title: string, icon: string | undefined, content: Content, id = 'sheet'): void {
  // 与控件库的抽屉同一个算法：抽屉横贯屏宽，正文宽＝屏宽减两侧内边距
  const side = Math.max(0, ui.safe.x - 12);
  const probe: Rect = { x: 0, y: 0, w: ui.w - side * 2 - KIT.padPanel * 2, h: 0 };
  const height = Math.min(content(probe, false) + 8, o.cap ?? ui.safe.h * 0.7);
  const body = ui.beginSheet(id, { open: o.open, height, title, icon, onRequestClose: o.close, onClosed: o.closed });
  if (!body) return;
  ui.beginScroll(id, body);
  content(body, true);
  ui.endScroll(height);
  ui.endSheet();
}

/** 小节标题＋右端一句补充 */
function section(ui: Ui, f: VFlow, title: string, note: string, paint: boolean): void {
  const r = f.row(28);
  if (!paint) return;
  ui.label(r, title, { size: KIT.text.section, color: COLOR.textDim, bold: true });
  if (note) drawText(ui.ctx, note, r.x + r.w, r.y + r.h / 2, { size: 12, color: COLOR.textDim, align: 'right', maxWidth: r.w * 0.55 }, ui.dpr);
}

const CARD_H = 150;

/** 建造菜单里的一张卡：盖好能干什么、要什么料、现在能不能点。料齐的卡描琥珀边——"现在就能开工" */
function buildCard(ui: Ui, c: BuildCard, r: Rect, br: Bridge): void {
  const ctx = ui.ctx;
  const id = `bc.${c.b}`;
  const seed = ui.seedOf(id);
  const ready = c.canBuild && c.side !== null && !c.cost.some(k => k.have < k.need);
  const off = !c.canBuild || c.side === null;
  const down = !off && ui.isDown(id);
  sketchBox(ui, r, seed, {
    fill: down ? COLOR.btnHover : ready ? COLOR.accentBg : off ? COLOR.btnDisabled : COLOR.btnBg,
    outline: ready ? COLOR.accent : off ? 'rgba(255, 255, 255, 0.08)' : down ? COLOR.accent : COLOR.border,
    lineWidth: ready ? 1.7 : 1.2,
    radius: KIT.radiusPanel,
  });
  ui.hit(id, r, {
    hint: `${c.desc}。${c.unlocks}`,
    onTap: () => {
      if (c.canBuild && c.side) br.act({ kind: 'build', b: c.b, side: c.side });
      else if (c.why) ui.toast(c.why, 'warn');
    },
  });
  const p = 10;
  const dim = off ? COLOR.textDisabled : COLOR.text;
  drawIcon(ctx, BUILDING_ICON[c.b], { x: r.x + p, y: r.y + p, w: 30, h: 30 }, ui.seedOf(`${id}.icon`), off ? 0.45 : 1);
  drawText(ctx, c.name, r.x + p + 36, r.y + p + 15, { size: 17, color: dim, bold: true, maxWidth: r.w - p * 2 - 36 - 40 }, ui.dpr);
  if (c.owned) drawText(ctx, `有 ${c.owned} 座`, r.x + r.w - p, r.y + p + 15, { size: 12, color: COLOR.textDim, align: 'right' }, ui.dpr);
  ui.label({ x: r.x + p, y: r.y + p + 34, w: r.w - p * 2, h: 40 }, c.unlocks, { size: 12, color: off ? COLOR.textDisabled : COLOR.textDim, maxLines: 2 });
  // 料单：图标＋数量；库里不够的那一项标红
  let x = r.x + p;
  const ly = r.y + r.h - 46;
  const shown = c.cost.slice(0, 4);
  for (const k of shown) {
    const lack = k.have < k.need;
    drawIcon(ctx, itemIcon(k.id), { x, y: ly, w: 22, h: 22 }, ui.seedOf(`${id}.${k.id}`), off ? 0.45 : 1);
    const num = String(k.need);
    drawText(ctx, num, x + 25, ly + 11, { size: 14, color: off ? COLOR.textDisabled : lack ? COLOR.danger : COLOR.text, bold: true }, ui.dpr);
    x += 30 + measure(ctx, num, 14, true) + 10;
  }
  if (c.cost.length > shown.length) drawText(ctx, '…', x, ly + 9, { size: 14, color: COLOR.textDim }, ui.dpr);
  // 队列里前面还有单：新单要等；别让"料不齐"盖住真正的原因，点了会排、只是排在后面
  const status = (c.rec ? '推荐 · ' : '') + (c.queued ? `已排 ${c.queued}` : off ? c.why : c.ahead ? `等队 ${c.ahead}` : ready ? '开工' : '料不齐');
  drawText(ctx, status, r.x + p, r.y + r.h - 14, {
    size: 12,
    color: c.queued || (ready && !c.ahead) ? COLOR.accent : off ? COLOR.warn : COLOR.textDim,
    maxWidth: r.w - p * 2,
  }, ui.dpr);
}

function buildMenu(ui: Ui, cards: BuildCard[], crew: BuildCrew, br: Bridge, body: Rect, paint: boolean): number {
  const f = vflow({ x: 0, y: 4, w: body.w, h: 1e5 }, 10);
  const lead = f.row(crew.ok ? (crew.head ? 40 : 22) : 42);
  if (paint) {
    if (crew.ok) {
      ui.label({ x: lead.x, y: lead.y + 1, w: lead.w, h: 18 }, `工程队 · ${crew.leader} · ${crew.total}人`, { size: 13, color: COLOR.textDim, maxLines: 1 });
      if (crew.head) ui.label({ x: lead.x, y: lead.y + 20, w: lead.w, h: 16 }, `队头 ${crew.head}`, { size: 12, color: COLOR.textDim, maxLines: 1 });
    } else {
      const bw = 64;
      ui.label({ x: lead.x, y: lead.y + 2, w: lead.w - bw - 10, h: lead.h - 4 }, crew.why, {
        size: 13,
        color: COLOR.warn,
        maxLines: 1,
      });
      if (crew.target !== null && ui.button('bm.crew', { x: lead.x + lead.w - bw, y: lead.y + 4, w: bw, h: 34 }, '组织', { kind: 'accent', size: 13 })) {
        br.focus({ kind: 'org', id: crew.target });
      }
    }
  }
  f.space(4);
  for (let i = 0; i < cards.length; i += 2) {
    const [a, b] = f.pair(CARD_H);
    if (paint) {
      buildCard(ui, cards[i], a, br);
      if (cards[i + 1]) buildCard(ui, cards[i + 1], b, br);
    }
  }
  return f.cursor;
}

/** 建筑面板：这座是什么、谁在这儿、卡没卡、能装什么、空着时能成立什么 */
function buildingBody(ui: Ui, sh: BuildingSheet, br: Bridge, body: Rect, paint: boolean): number {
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
      if (paint) ui.label(rw, w, { size: 13, color: COLOR.warn, maxLines: 1 });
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

function placeholder(ui: Ui, p: Extract<SheetModel, { kind: 'placeholder' }>, br: Bridge, body: Rect, paint: boolean): number {
  const f = vflow({ x: 0, y: 10, w: body.w, h: 1e5 }, 12);
  const rl = f.row(76);
  if (paint) ui.label(rl, p.text, { size: KIT.text.body, color: COLOR.textDim, maxLines: 3 });
  const rb = f.row(48);
  if (paint && ui.button('ph.back', rb, '回到城镇', { kind: 'primary' })) br.tab('town');
  return f.cursor;
}

/** 军备页：编制、编班/配装/复员、出征试炼与各班名单 */
function armyBody(ui: Ui, a: ArmyView, br: Bridge, body: Rect, paint: boolean): number {
  const ctx = ui.ctx;
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 8);
  const r0 = f.row(30);
  if (paint) {
    drawText(ctx, `${a.squads.length} 个班 · ${a.total} 人 · 有兵器 ${a.armed}${a.injured ? ` · 伤 ${a.injured}` : ''}${a.rest ? ` · 休整 ${a.rest} 时` : ''}`, 0, r0.y + 15, { size: 15, color: COLOR.text, bold: true }, ui.dpr);
    if (a.train) drawText(ctx, `训练 Lv.${a.train.lv}`, r0.w, r0.y + 15, { size: 12, color: COLOR.textDim, align: 'right' }, ui.dpr);
  }
  if (!a.has) {
    const rw = f.row(66);
    if (paint) ui.label(rw, a.why, { size: 13, color: COLOR.warn, maxLines: 3 });
    return f.cursor;
  }
  const rb = f.row(46);
  if (paint) {
    const w = (rb.w - 12) / 3;
    if (ui.button('army.muster', { x: rb.x, y: rb.y, w, h: rb.h }, '编班', { kind: 'accent', glyph: 'plus', size: 14, disabled: !a.canMuster, reason: '缺人' })) br.command({ type: 'army.muster' });
    if (ui.button('army.equip', { x: rb.x + w + 6, y: rb.y, w, h: rb.h }, '配装', { kind: 'normal', glyph: 'check', size: 14, disabled: !a.canEquip, reason: '没兵器' })) br.command({ type: 'army.equip' });
    if (ui.button('army.release', { x: rb.x + (w + 6) * 2, y: rb.y, w, h: rb.h }, '复员', { kind: 'danger', size: 14, disabled: !a.total, reason: '班里没人' })) br.command({ type: 'army.release' });
  }
  const re = f.row(58);
  if (paint) {
    if (ui.button('army.trial', re, '出征试炼 · 山贼营地（4 人）', { kind: 'primary', glyph: 'flag', size: 15, disabled: !a.canTrial, reason: a.rest > 0 ? `休整 ${a.rest} 时` : '没人能上阵' })) br.armyTrial();
  }
  const rn = f.row(20);
  if (paint) ui.label(rn, '山贼：四个拿农具的匪兵；打赢有铁、粮与一把剑', { size: 12, color: COLOR.textDim, maxLines: 1 });
  for (const q of a.squads) {
    section(ui, f, q.name, `班长 ${q.leader}`, paint);
    for (const p of q.soldiers) {
      const r = f.row(42);
      if (paint) {
        const gear = [p.weapon, p.shield ? '盾' : '', p.armor, p.helm ? '盔' : ''].filter(Boolean).join(' · ');
        ui.row(`army.s.${p.pid}`, r, {
          title: p.name,
          sub: gear,
          value: p.injured ? `伤 ${p.injured} 时` : '',
          tone: p.injured ? 'warn' : 'dim',
          static: true,
        });
      }
    }
  }
  if (a.last) {
    section(ui, f, '上次战报', a.last.won ? '打赢了' : '没打下来', paint);
    const r = f.row(44);
    if (paint) ui.label(r, `${a.last.title} · ${a.last.ours.filter(o => o.outcome === 'dead').length} 人阵亡 · ${a.last.duration.toFixed(1)} 秒`, { size: 13, color: a.last.won ? COLOR.success : COLOR.danger, maxLines: 2 });
  }
  return f.cursor;
}

/** 战报：一眼看懂输赢、折了谁、带回什么 */
function battleBody(ui: Ui, rep: ArmyLast, br: Bridge, body: Rect, paint: boolean): number {
  const ctx = ui.ctx;
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 8);
  const r0 = f.row(92);
  if (paint) {
    drawText(ctx, rep.won ? '胜' : '败', body.w / 2, r0.y + 38, { size: 46, color: rep.won ? COLOR.success : COLOR.danger, bold: true, align: 'center' }, ui.dpr);
    drawText(ctx, `${rep.title} · 用了 ${rep.duration.toFixed(1)} 秒`, body.w / 2, r0.y + 76, { size: 13, color: COLOR.textDim, align: 'center' }, ui.dpr);
  }
  const dead = rep.ours.filter(o => o.outcome === 'dead');
  const hurt = rep.ours.filter(o => o.outcome === 'departed');
  const enemyDead = rep.theirs.filter(o => o.outcome === 'dead');
  section(ui, f, '我方', `${rep.ours.length - dead.length - hurt.length}/${rep.ours.length} 人还在${rep.commander ? `（含指挥官${rep.commander}）` : ''}`, paint);
  if (dead.length) {
    const r = f.row(34);
    if (paint) ui.label(r, `阵亡：${dead.map(o => o.name).join('、')}`, { size: 13, color: COLOR.danger, maxLines: 2 });
  }
  if (hurt.length) {
    const r = f.row(30);
    if (paint) ui.label(r, `挂彩离场：${hurt.map(o => o.name).join('、')}`, { size: 12, color: COLOR.warn, maxLines: 2 });
  }
  if (!dead.length && !hurt.length) {
    const r = f.row(28);
    if (paint) ui.label(r, '一个没折，全须全尾回来了', { size: 13, color: COLOR.success });
  }
  const enemyFled = rep.theirs.filter(o => o.outcome !== 'dead').length;
  section(ui, f, '敌方', `歼敌 ${enemyDead.length} 人${enemyFled ? ` · 逃 ${enemyFled}` : ''}`, paint);
  if (rep.loot.length) {
    section(ui, f, '战利品', '已入库', paint);
    for (const l of rep.loot) {
      const r = f.row(40);
      if (paint) {
        drawIcon(ctx, itemIcon(l.id), { x: r.x, y: r.y + 9, w: 22, h: 22 }, ui.seedOf(`loot.${l.id}`));
        drawText(ctx, l.name, r.x + 30, r.y + 20, { size: 14, color: COLOR.text }, ui.dpr);
        drawText(ctx, `+${l.amount}`, r.x + r.w, r.y + 20, { size: 15, color: COLOR.success, bold: true, align: 'right' }, ui.dpr);
      }
    }
  }
  if (rep.notes.length) {
    section(ui, f, '战报', '', paint);
    for (const n of rep.notes) {
      const r = f.row(30);
      if (paint) ui.label(r, n, { size: 12, color: COLOR.textDim, maxLines: 2 });
    }
  }
  const rb = f.row(48);
  if (paint && ui.button('army.back', rb, '继续', { kind: 'primary' })) br.closeSheet();
  return f.cursor;
}

/** 画抽屉。组织页与仓库页是整页面板（见 pages.ts），不从这里走 */
export function drawSheet(ui: Ui, sheet: SheetModel, o: ShellOpts, br: Bridge): void {
  if (sheet.kind === 'buildMenu') shell(ui, o, '建造', '房屋', (body, paint) => buildMenu(ui, sheet.cards, sheet.crew, br, body, paint));
  else if (sheet.kind === 'building') {
    const sh = sheet.sheet;
    const at = sh.key.indexOf('#');
    shell(ui, o, sh.name, at > 0 ? BUILDING_ICON[sh.key.slice(0, at) as BuildingId] : 'plus', (body, paint) => buildingBody(ui, sh, br, body, paint));
  } else if (sheet.kind === 'placeholder') shell(ui, o, sheet.title, '旗帜', (body, paint) => placeholder(ui, sheet, br, body, paint));
  else if (sheet.kind === 'army') shell(ui, o, '军备', '战鼓', (body, paint) => armyBody(ui, sheet.sheet, br, body, paint));
  else if (sheet.kind === 'battle') shell(ui, o, '战报', '旗帜', (body, paint) => battleBody(ui, sheet.report, br, body, paint));
}
