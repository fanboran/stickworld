/* 常驻界面——顶部资源条、下一步、提示行、施工浮条、页签栏、建造钮。
   只认界面模型（HudModel）与桥（Bridge），自己不碰游戏状态；跨帧的零碎记在 UiState 里。
   自上而下只留一条主线：看下一步 → 点照做 → 看街上的变化。其余信息（人口流速、施工进度）都缩成一眼能扫的小件。 */

import type { Act, BuildingId, Focus, Side, TabId } from '@/core';
import { COLOR } from '@/render/tokens';
import { rgba } from '@/render/sketch';
import type { Ui } from '@/ui/core/ui';
import { Rect, centerX, centerY, inset } from '@/ui/core/types';
import { drawIcon } from '@/ui/draw/icons';
import { drawText, measure } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { sketchBox } from '@/ui/draw/sketch';
import { chipWidth } from '@/ui/widgets/misc';
import type { QueueChip } from '@/view/contracts';
import type { HudModel } from '@/view/contracts';
import type { Bridge } from '../shell';
import { TAB_ICON } from './icons';
import type { UiState } from './state';

export const GAP = 8;
/** 镜头提示亮多久（游戏时）：够新玩家读完并试着拖一下 */
const HINT_HOURS = 45;

const mmss = (sec: number): string => `${Math.floor(sec / 60)}:${String(Math.floor(sec % 60)).padStart(2, '0')}`;

/** 开局的镜头提示此刻亮不亮（亮着的时候它占着街景顶上的一行，横幅得排在它下面） */
export const hintShowing = (m: HudModel, st: UiState, time: number): boolean => m.hours < HINT_HOURS && time < st.hintUntil;

/** 把"建筑#下标"或"plot:侧"还原成镜头焦点 */
export const focusOf = (key: string): Focus | null => {
  if (key.startsWith('plot:')) return { kind: 'plot', side: key.slice(5) as Side };
  const at = key.indexOf('#');
  return at > 0 ? { kind: 'building', b: key.slice(0, at) as BuildingId, idx: Number(key.slice(at + 1)) } : null;
};

interface Cell {
  id: string;
  icon: string;
  main: string;
  /** 这一格的库存整数（进账跳字用；人口格为 0） */
  amount: number;
  /** 图标右上角的角标（待业人数）；0＝不画 */
  badge: number;
  sub: string;
  tone: string;
  hint: string;
}

/** 顶部资源条：人口与原料（存量＋每时流速的小字），右端是设置。倍速不在这儿——它在右下角建造钮上方。
    人口格最先占位、永不丢；放不下的资源格从最后一种起不画（仓库页里全有） */
function topBar(ui: Ui, m: HudModel, st: UiState): void {
  const r: Rect = { x: ui.safe.x, y: ui.safe.y, w: ui.safe.w, h: KIT.topBar };
  ui.panel(r, { tone: 'light' });
  const ctx = ui.ctx;
  const cy = centerY(r);
  if (ui.iconButton('hud.gear', { x: r.x + r.w - 46, y: cy - 22, w: 44, h: 44 }, '齿轮', { size: 0.56, hint: '设置、里程碑图章、重新开局' })) {
    st.settings = true;
  }
  const flow = (v: number): string => (Math.abs(v) < 0.05 ? '收支持平' : `每时${v > 0 ? '进' : '出'} ${Math.abs(v).toFixed(1)}`);
  const mk = (unit: boolean): Cell[] => [
    {
      id: 'pop',
      icon: '人口',
      main: `${m.pop.now}/${m.pop.cap}`,
      amount: 0,
      // 有空岗位才亮红灯：点了就能派。岗位都满时闲着几个人是常事，亮红灯却不给杆，玩家只会学会无视它
      badge: m.canStaff ? m.pop.idle : 0,
      sub: m.pop.idle ? `${m.pop.idle} 闲` : '都有活',
      tone: m.canStaff ? COLOR.warn : COLOR.textDim,
      hint: `人口：城里的人／床位，现在 ${m.pop.now} 人、${m.pop.cap} 个床位。${
        m.pop.idle ? (m.canStaff ? `${m.pop.idle} 闲 · 点一下派工` : `${m.pop.idle} 闲 · 岗位满`) : ''
      }有空床位才有移民来投。`,
    },
    ...m.resources.map(c => ({
      id: `res.${c.id}`,
      icon: c.icon,
      main: `${Math.floor(c.amount)}${c.full && c.cap !== null ? `/${c.cap}` : ''}`,
      amount: c.amount,
      badge: 0,
      sub: Math.abs(c.rate) < 0.05 ? '持平' : `${c.rate > 0 ? '+' : ''}${c.rate.toFixed(1)}${unit ? '/时' : ''}`,
      tone: c.full ? COLOR.warn : c.rate > 0.05 ? COLOR.success : c.rate < -0.05 ? COLOR.danger : COLOR.textDim,
      hint: `${c.name}：${c.src}。现存 ${Math.floor(c.amount)}${c.cap !== null ? `，堆放到 ${c.cap} 为止` : ''}，${flow(c.rate)}。${
        c.full ? '已经堆满——产线会停下，再盖一座仓库。' : ''
      }`,
    })),
  ];
  const left = r.x + 8;
  const room = r.x + r.w - 46 - 6 - left;
  const gap = 6;
  let icon = 20;
  let size = 16;
  let cells = mk(true);
  const width = (c: Cell): number => icon + 5 + Math.max(measure(ctx, c.main, size, true), measure(ctx, c.sub, 11)) + 7;
  const total = (): number => cells.reduce((a, c) => a + width(c), 0) + gap * (cells.length - 1);
  if (total() > room) cells = mk(false);
  if (total() > room) {
    icon = 18;
    size = 15;
  }
  // 还是放不下：从最后一种原料起不画（人口排第一，永远不会被挤掉）
  while (cells.length > 2 && total() > room) cells.pop();
  let x = left;
  for (const c of cells) {
    const w = width(c);
    const box: Rect = { x, y: cy - icon / 2, w: icon, h: icon };
    drawIcon(ctx, c.icon, box, ui.seedOf(c.id));
    drawText(ctx, c.main, x + icon + 5, cy - 8, { size, color: COLOR.text, bold: true, maxWidth: w - icon - 7 }, ui.dpr);
    const id = c.id.startsWith('res.') ? c.id.slice(4) : '';
    const pop = id ? st.resPop[id] : undefined;
    const age = pop ? (ui.time - pop.at) / 0.9 : 2;
    if (pop && age < 1) {
      ctx.globalAlpha = 1 - age;
      drawText(ctx, `+${pop.n}`, x + icon + 5, cy + 10 - age * 4, { size: 12, color: COLOR.success, bold: true, maxWidth: w - icon - 7 }, ui.dpr);
      ctx.globalAlpha = 1;
    } else {
      drawText(ctx, c.sub, x + icon + 5, cy + 10, { size: 11, color: c.tone, maxWidth: w - icon - 7 }, ui.dpr);
    }
    if (c.badge > 0) ui.badge(box, c.badge);
    const anchor: Rect = { x, y: r.y, w, h: r.h };
    ui.hit(c.id, hitRect({ x, y: r.y + 2, w, h: r.h - 4 }), { hint: c.hint, onTap: () => ui.toggleBubble(c.id, c.hint, anchor) });
    // 顶上进账跳字：整数涨了就飘一个 +N（盖房子/买料跌了只更新底账，不飘负字）
    if (c.id.startsWith('res.')) {
      const id = c.id.slice(4);
      const now = Math.floor(c.amount);
      const prev = st.resWas[id];
      if (prev !== undefined && now > prev) st.resPop[id] = { n: now - prev, at: ui.time };
      st.resWas[id] = now;
    }
    x += w + gap;
  }
}

/** 倍速：钉在右下角、建造钮上方的深色胶囊。加速期间变琥珀、数字翻倍——一眼看得出"现在是加倍在跑" */
function speedPill(ui: Ui, m: HudModel, br: Bridge, bottom: number): void {
  const boost = m.boost.active;
  const r: Rect = { x: ui.safe.x + ui.safe.w - 68, y: bottom - 40, w: 68, h: 40 };
  if (ui.button('hud.speed', r, `×${m.speed * (boost ? 2 : 1)}`, { kind: boost ? 'accent' : 'normal', glyph: 'fast', size: 16, hint: '倍速是时间流速，不是产量乘数。点一下换挡：×1 → ×2 → ×3 → ×1。' })) {
    br.setSpeed(m.speeds[(m.speeds.indexOf(m.speed) + 1) % m.speeds.length] ?? 1);
  }
}

/** 下一步：整卡可点（把镜头带到该去的地方）；能照做时右上角是一颗带呼吸光的"照做"。
    引导走完后改推"下一枚图章"，让玩家一直知道下一个目标是什么 */
function nextStep(ui: Ui, m: HudModel, st: UiState, br: Bridge, top: number): number {
  const step = m.step;
  // 引导走完：拿下一枚没拿的图章当目标——它自带"怎么拿"，数得出来的画进度
  const stamp = m.stamps.find(s => s.at === null) ?? null;
  // 图章也拿齐了：有卡住的地方就直说，别写着"都在转"
  const settled = m.tips.some(t => t.cls === 'warn') ? '有卡住' : '都在转';
  const ratio = Math.max(0, Math.min(1, step?.progress ?? stamp?.progress ?? 0));
  const hasBar = step !== null ? step.progress !== null : stamp !== null && stamp.progress !== null;
  const ctx = ui.ctx;
  const seed = ui.seedOf('next');
  const act: Act | null = step?.act ?? null;
  const blocked = step?.blocked ?? '';
  const live = act !== null;
  const r: Rect = { x: ui.safe.x, y: top, w: ui.safe.w, h: hasBar ? 92 : 72 };
  // 先铺深底压住街景——白字才立得住；能照做时再罩一层琥珀
  sketchBox(ui, r, seed, { fill: COLOR.windowBg, radius: KIT.radiusPanel, grain: true });
  if (live) sketchBox(ui, r, seed, { fill: COLOR.accentBg, radius: KIT.radiusPanel });
  sketchBox(ui, r, seed, {
    outline: live ? COLOR.accent : blocked ? COLOR.warn : COLOR.borderPanel,
    lineWidth: live || blocked ? 1.8 : 1.2,
    radius: KIT.radiusPanel,
  });
  const go = step?.focus ?? null;
  const btn: Rect = { x: r.x + r.w - 12 - 92, y: centerY(r) - 22, w: 92, h: 44 };
  const hasBtn = live || go !== null;
  const textW = r.w - 24 - (hasBtn ? 100 : 0);
  drawText(
    ctx,
    `${step ? '下一步' : stamp ? '下一枚图章' : '小城上了正轨'} · 第 ${m.clock.day} 天 ${String(m.clock.hour).padStart(2, '0')} 时`,
    r.x + 12,
    r.y + 16,
    { size: 12, color: live ? COLOR.accent : COLOR.textDim, bold: true, maxWidth: r.w - 24 },
    ui.dpr,
  );
  // 主行只放"要做的那件事"（短语），长目标不进横幅；卡住时才补一行
  const main = step?.text ?? stamp?.title ?? '上了正轨';
  const sub = step ? (blocked ? `卡：${blocked}` : '') : stamp ? `${stamp.how}${stamp.progress !== null ? `（${Math.round(ratio * 100)}%）` : ''}` : settled;
  drawText(ctx, main, r.x + 12, r.y + 38, { size: 17, color: COLOR.text, bold: true, maxWidth: textW }, ui.dpr);
  if (sub) drawText(ctx, sub, r.x + 12, r.y + 58, { size: 13, color: blocked ? COLOR.warn : COLOR.textDim, maxWidth: textW }, ui.dpr);
  if (hasBar) {
    const pct = Math.round(ratio * 100);
    // 百分比后面跟一句"还要约 N 时"；进度条让出写这句的地方
    const eta = step?.eta ?? '';
    const etaW = eta ? measure(ctx, eta, 13) + 10 : 0;
    ui.progressBar({ x: r.x + 12, y: r.y + 71, w: r.w - 24 - 46 - etaW, h: 10 }, ratio, { id: 'next', color: blocked ? COLOR.warn : undefined });
    drawText(ctx, `${pct}%`, r.x + r.w - 12, r.y + 76, { size: 13, color: COLOR.text, bold: true, align: 'right' }, ui.dpr);
    if (eta) drawText(ctx, eta, r.x + r.w - 12 - 44, r.y + 76, { size: 13, color: blocked ? COLOR.warn : COLOR.textDim, align: 'right' }, ui.dpr);
  }
  if (step) {
    const hint = `目标：${step.goal}。${blocked ? `卡在：${blocked}。` : ''}${go ? '点卡片把镜头带过去。' : act ? '点"照做"一步办完。' : '等着就行。'}`;
    ui.hit('next.card', r, {
      hint,
      onTap: () => {
        if (go) br.focus(go);
        else ui.toggleBubble('next.card', hint, r);
      },
    });
    if (step.act) {
      // 呼吸的一圈琥珀光：这是全屏唯一催你点的东西
      const pulse = 0.5 + 0.5 * Math.sin(ui.time * 3.4);
      sketchBox(ui, inset(btn, -4 - pulse * 2), seed + 3, { outline: rgba(COLOR.accent, 0.18 + 0.4 * pulse), lineWidth: 2, radius: KIT.radius + 5 });
      if (ui.button('next.act', btn, '照做', { kind: 'accent', glyph: 'check', hint: '一键把这一步办了：该筹建的、该排队的、该派的人，一次点清' })) {
        br.act(step.act);
        st.flash = 1;
      }
    } else if (go && ui.button('next.go', btn, '去看', { kind: 'normal', glyph: 'chevron', hint: '把镜头和面板带到该去的地方' })) {
      br.focus(go);
    }
  } else {
    ui.hit('next.card', r, { hint: stamp ? `${stamp.blurb}。${stamp.how}` : settled, onTap: () => ui.toggleBubble('next.card', stamp ? `${stamp.blurb}。${stamp.how}` : settled, r) });
  }
  if (st.flash > 0.01) {
    ctx.fillStyle = `rgba(255, 252, 240, ${0.4 * st.flash})`;
    ctx.fillRect(r.x, r.y, r.w, r.h);
    st.flash = Math.max(0, st.flash - ui.dt * 4);
  }
  return r.y + r.h;
}

/** 提示行：待办芯片从左排开（信息类点了就照做，警告类点了带过去看），右端钉着加速胶囊 */
function tipRow(ui: Ui, m: HudModel, br: Bridge, top: number): number {
  const ctx = ui.ctx;
  const h = 44;
  const right = ui.safe.x + ui.safe.w;
  // 文案短一些：这一行先紧着左边的待办芯片，加速胶囊只占右边一小块
  const boostText = m.boost.active ? `加速 ${mmss(m.boost.left)}` : '广告加速';
  const bw = Math.min(right - ui.safe.x, chipWidth(ui, boostText, true));
  const boostRect: Rect = { x: right - bw, y: top, w: bw, h };
  if (ui.chip('boost', boostRect, { text: boostText, glyph: 'fast', hint: '看完一段激励视频，接下来 5 分钟城镇运转加倍（叠在倍速上）。' })) {
    if (!m.boost.active) void br.boost();
  }
  let x = ui.safe.x;
  for (const t of m.tips) {
    // 放不下整条就截短，别整条不画——"一键派工"这种芯片不见了，玩家就卡死在没人上工上
    const w = Math.min(chipWidth(ui, t.text, t.cls === 'warn'), boostRect.x - GAP - x);
    if (w < 72) break;
    const r: Rect = { x, y: top, w, h };
    if (ui.chip(`tip.${t.id}`, r, { text: t.text, glyph: t.cls === 'warn' ? 'warn' : undefined, hint: t.cls === 'warn' ? '点一下把镜头和面板带过去' : '点一下照做' })) {
      if (t.act) br.act(t.act);
      else if (t.focus) br.focus(t.focus);
      else br.toast(t.text, 'bad');
    }
    x += w + GAP;
  }
  // 没有待办时这一行放最近一条城镇动态：街上发生了什么，一眼有个着落（长按看全文）
  const latest = m.feed[0];
  if (!m.tips.length && latest) {
    const tw = Math.max(40, Math.min(boostRect.x - GAP - ui.safe.x - 24, measure(ctx, latest.text, 13)));
    const pr: Rect = { x: ui.safe.x, y: top + 7, w: tw + 24, h: 30 };
    ui.panel(pr, { tone: 'dark' });
    const tone = latest.cls === 'warn' ? COLOR.warn : latest.cls === 'good' ? COLOR.success : COLOR.textDim;
    drawText(ctx, latest.text, pr.x + 12, centerY(pr) + 0.5, { size: 13, color: tone, maxWidth: tw }, ui.dpr);
    ui.hit('feed.latest', hitRect(pr), { hint: `第 ${Math.floor(latest.t / 24) + 1} 天 ${String(Math.floor((7 + latest.t) % 24)).padStart(2, '0')} 时：${latest.text}` });
  }
  return top + h;
}

/** 施工浮条：当前这张单在哪个环节、进度多少、还要多久、是不是在等料。
    右端是「搭把手」——点一下给这张单垫一小段，连点更快，每处工地有上限。
    点卡片其余地方开那座建筑的面板 */
function queueChip(ui: Ui, q: QueueChip, st: UiState, br: Bridge, bottom: number): void {
  const ctx = ui.ctx;
  // 还要多久单独一行：右边留着搭把手按钮，第一行只放"名字 · 环节"与百分比
  const eta = q.eta ?? '';
  const w = Math.min(ui.safe.w - 76, 300);
  const btnW = 78;
  const leftW = w - 20 - btnW - 8;
  const r: Rect = { x: ui.safe.x, y: 0, w, h: 56 + (q.queued > 0 ? 18 : 0) + (eta ? 18 : 0) };
  r.y = bottom - r.h;
  ui.panel(r, { tone: 'light' });
  const body = inset(r, 10, 8);
  drawText(ctx, `${q.name} · ${q.phase}`, body.x, body.y + 10, { size: 14, color: COLOR.text, bold: true, maxWidth: leftW - 46 }, ui.dpr);
  const rx = body.x + leftW;
  if (q.waiting) drawText(ctx, '等料', rx, body.y + 10, { size: 13, color: COLOR.warn, bold: true, align: 'right' }, ui.dpr);
  else drawText(ctx, `${Math.round(q.progress * 100)}%`, rx, body.y + 10, { size: 13, color: COLOR.textDim, align: 'right' }, ui.dpr);
  ui.progressBar({ x: body.x, y: body.y + 24, w: leftW, h: KIT.barH }, q.progress, { id: 'queue', color: q.waiting ? COLOR.warn : undefined });
  let y = body.y + 50;
  if (q.queued > 0) {
    drawText(ctx, `后面还排着 ${q.queued} 张单`, body.x, y, { size: 12, color: COLOR.textDim }, ui.dpr);
    y += 18;
  }
  if (eta) drawText(ctx, eta, body.x, y, { size: 12, color: q.waiting ? COLOR.warn : COLOR.textDim }, ui.dpr);
  // 整卡可点开面板；先登记，右端的搭把手按钮再压上来
  ui.hit('queue', r, {
    hint: '施工是结构工作量制：每个环节有自己的料单与工作量，时长＝工作量÷施工队出力。缺料就停工等料；点工地头顶的进度条也能搭把手。',
    onTap: () => {
      const f = focusOf(q.key);
      if (f) br.focus(f);
    },
  });
  const btn: Rect = { x: body.x + leftW + 8, y: body.y, w: btnW, h: r.h - 16 };
  const label = q.help.ready ? `搭把手 ×${q.help.left}` : shortHelp(q.help.why);
  if (ui.button('queue.help', btn, label, {
    kind: q.help.ready ? 'accent' : 'normal',
    disabled: !q.help.ready,
    reason: q.help.why,
    size: 13,
    hint: '给这张单垫一小段：连点明显更快，不点也不耽误。每处工地有上限，帮完就交给施工队。',
  })) {
    const got = br.help();
    if (got.ok) {
      st.helpAt = ui.time;
      st.helpGain = got.amount;
      st.helpVol = got.vol;
    }
  }
  // 跳字：进度 +N%，从按钮上方升起、淡出。垫一块深底，压在草地与卡片边上也读得清
  const age = ui.time - st.helpAt;
  if (st.helpAt > 0 && age >= 0 && age < 0.8 && st.helpVol > 0) {
    const k = age / 0.8;
    const pct = Math.max(1, Math.round((100 * st.helpGain) / st.helpVol));
    const text = `进度 +${pct}%`;
    const tw = measure(ctx, text, 14, true);
    const pop: Rect = { x: centerX(btn) - tw / 2 - 9, y: btn.y - 8 - k * 20, w: tw + 18, h: 24 };
    ctx.globalAlpha = 1 - k;
    sketchBox(ui, pop, ui.seedOf('help.pop'), { fill: COLOR.windowBg, outline: rgba(COLOR.accent, 0.8), lineWidth: 1.3, radius: 12 });
    drawText(ctx, text, centerX(pop), centerY(pop) + 0.5, { size: 14, color: COLOR.accent, bold: true, align: 'center' }, ui.dpr);
    ctx.globalAlpha = 1;
  }
}

/** 搭不上手时按钮上写两三个字，完整原因点一下弹提示 */
function shortHelp(why: string): string {
  if (!why) return '搭把手';
  if (why.includes('帮得差不多')) return '帮够了';
  if (why.includes('没人在施工')) return '没人';
  if (why.includes('缺料')) return '缺料';
  if (why.includes('工种')) return '缺人';
  if (why.includes('备料')) return '备料';
  if (why.includes('等下一道') || why.includes('刚做完')) return '换工序';
  return '等着';
}

/** 开局头几十秒亮着的操作提示：浮在街景顶上，不挡东西 */
function hintPill(ui: Ui, m: HudModel, st: UiState, y: number): void {
  if (!hintShowing(m, st, ui.time)) return;
  const text = '点建筑看详情 · 拖动看街 · 双指缩放';
  const hw = measure(ui.ctx, text, 13) + 28;
  const pill: Rect = { x: centerX(ui.safe) - hw / 2, y, w: hw, h: 32 };
  ui.panel(pill, { tone: 'dark' });
  drawText(ui.ctx, text, centerX(pill), centerY(pill) + 0.5, { size: 13, color: COLOR.textDim, align: 'center' }, ui.dpr);
}

/** 底部：页签栏，外加只在城镇页露面的建造钮 */
function bottomBar(ui: Ui, m: HudModel, br: Bridge, tab: TabId): void {
  const top = ui.safe.y + ui.safe.h - KIT.tabBar;
  const r: Rect = { x: ui.safe.x, y: top, w: ui.safe.w, h: KIT.tabBar };
  speedPill(ui, m, br, tab === 'town' ? top - 84 : top - 8);
  if (tab === 'town') {
    const b: Rect = { x: r.x + r.w - 64, y: top - 76, w: 64, h: 64 };
    if (ui.button('hud.build', b, '建造', { kind: 'accent', glyph: 'plus', stack: true, size: 13, hint: '生产岗的建造汇报：盖新房、把活交给工程队。每种建筑盖好后能成立不同的组织' })) {
      br.buildMenu();
    }
    if (m.queue && m.queue.queued > 0) ui.badge(inset(b, 6), m.queue.queued + 1);
  }
  const cur = Math.max(0, m.tabs.findIndex(t => t.id === tab));
  const next = ui.tabBar(
    'tabs',
    r,
    m.tabs.map(t => ({ label: t.name, icon: TAB_ICON[t.id], locked: !t.unlocked, reason: t.why || '还没解锁', badge: t.badge || undefined })),
    cur,
  );
  const chosen = m.tabs[next];
  if (chosen && chosen.id !== tab && chosen.unlocked) br.tab(chosen.id);
  // 锁着的页签在控件库里只弹自己那句原因，不走桥。这里在同一格再登记一层同名命中：
  // 点它仍不换页，但由外壳的 openTab 给短提示、并把玩家带到市政厅对应空槽去派人
  const cw = r.w / Math.max(1, m.tabs.length);
  m.tabs.forEach((t, i) => {
    if (t.unlocked) return;
    ui.hit(`tabs.${i}`, { x: r.x + cw * i, y: r.y, w: cw, h: r.h }, {
      hint: t.why ? `${t.name}页还没开：${t.why}——派人到市政厅对应岗位就能开` : undefined,
      onTap: () => br.tab(t.id),
    });
  });
}

export interface HudOut {
  /** 常驻件之间留给场景或管理页的矩形 */
  area: Rect;
}

/** 画全部常驻件。返回中间那块可用区（管理页画在这里） */
/** covered＝有抽屉盖在上面：施工浮条不画——抽屉里的卡片写着同样的进度，隔着半透明面板浮上来只会打架 */
export function drawHud(ui: Ui, m: HudModel, tab: TabId, st: UiState, br: Bridge, covered = false): HudOut {
  topBar(ui, m, st);
  const y1 = ui.safe.y + KIT.topBar + GAP;
  const y2 = nextStep(ui, m, st, br, y1);
  const y3 = tipRow(ui, m, br, y2 + GAP);
  const tabTop = ui.safe.y + ui.safe.h - KIT.tabBar;
  if (tab === 'town' && m.queue && !covered) queueChip(ui, m.queue, st, br, tabTop - GAP);
  if (tab === 'town') hintPill(ui, m, st, y3 + GAP + 4);
  bottomBar(ui, m, br, tab);
  const top = y3 + GAP;
  return { area: { x: ui.safe.x, y: top, w: ui.safe.w, h: Math.max(0, tabTop - GAP - top) } };
}
