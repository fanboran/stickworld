/* 覆盖件——设置抽屉、离线报告、里程碑横幅。
   设置是界面自己的事（开关只记在 UiState，由适配器负责存取）；音效开关顺手拧上 app/sfx 的总闸。
   离线报告与横幅只认交给它们的数据。 */

import { COLOR } from '@/render/tokens';
import { rgba } from '@/render/sketch';
import type { Ui } from '@/ui/core/ui';
import { Rect, centerX, centerY, easeOut, inset } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { sketchBox } from '@/ui/draw/sketch';
import { vflow } from '@/ui/layout/flow';
import type { HudModel, OfflineReport, Stamp } from '@/view/contracts';
import type { Bridge } from '../shell';
import { setSfx } from '../sfx';
import { itemIcon } from './icons';
import { shell } from './sheets';
import type { UiState } from './state';

const HEALTH = '抵制不良游戏，拒绝盗版游戏。注意自我保护，谨防受骗上当。适度游戏益脑，沉迷游戏伤身。合理安排时间，享受健康生活。';
/** "重新开局"点了第一下之后，多久内点第二下才算确认（秒） */
const REARM = 4;

/** 一枚图章：达成的是琥珀印章，没达成的是压暗的锁 */
function stamp(ui: Ui, s: Stamp, r: Rect): void {
  const got = s.at !== null;
  const ctx = ui.ctx;
  sketchBox(ui, r, ui.seedOf(`stamp.${s.id}`), {
    fill: got ? COLOR.accentBg : COLOR.btnDisabled,
    outline: got ? rgba(COLOR.accent, 0.9) : 'rgba(255, 255, 255, 0.08)',
    lineWidth: 1.3,
    radius: KIT.radius,
  });
  const d = 24;
  ctx.globalAlpha = got ? 1 : 0.32;
  if (got) {
    sketchBox(ui, { x: centerX(r) - d / 2, y: r.y + 7, w: d, h: d }, ui.seedOf(`stamp.icon.${s.id}`), { fill: COLOR.accent, radius: d / 2 });
    ui.glyph('flag', { x: centerX(r) - 7, y: r.y + 12, w: 14, h: 14 }, COLOR.ink);
  } else {
    ui.glyph('lock', { x: centerX(r) - 8, y: r.y + 10, w: 16, h: 16 }, COLOR.textDim);
  }
  ctx.globalAlpha = 1;
  drawText(ctx, s.title, centerX(r), r.y + 43, { size: 12, color: got ? COLOR.text : COLOR.textFaint, bold: got, align: 'center', maxWidth: r.w - 6 }, ui.dpr);
  if (got && s.at !== null) {
    drawText(ctx, `第 ${Math.floor(s.at / 24) + 1} 天`, centerX(r), r.y + 57, { size: 11, color: COLOR.textDim, align: 'center' }, ui.dpr);
  }
  const when = s.at === null ? '' : `第 ${Math.floor(s.at / 24) + 1} 天 ${String(Math.floor(s.at % 24)).padStart(2, '0')} 时达成`;
  ui.hit(`stamp.${s.id}`, hitRect(r), { hint: `${s.blurb}${when ? `（${when}）` : '——还没达成'}` });
}

function settingsBody(ui: Ui, st: UiState, m: HudModel, br: Bridge, body: Rect, paint: boolean): number {
  const f = vflow({ x: 0, y: 4, w: body.w, h: 1e5 }, 6);
  let r = f.row(50);
  if (paint) st.music = ui.toggle('set.music', r, st.music, { label: '音乐', sub: '城镇小调与战鼓' });
  r = f.row(50);
  if (paint) {
    st.sfx = ui.toggle('set.sfx', r, st.sfx, { label: '音效', sub: '点击、砍伐与落成' });
    setSfx(st.sfx);
  }
  r = f.row(50);
  if (paint) st.haptic = ui.toggle('set.haptic', r, st.haptic, { label: '震动', sub: '照做与达成时轻震一下' });

  const done = m.stamps.filter(s => s.at !== null).length;
  r = f.row(54);
  if (paint && ui.row('set.stamps', r, { title: '里程碑图章', sub: '从十个人一片林子，到一座小镇', value: `${done}/${m.stamps.length}`, chevron: true })) {
    st.showStamps = !st.showStamps;
  }
  if (st.showStamps) {
    const rows = Math.ceil(m.stamps.length / 4);
    for (let i = 0; i < rows; i++) {
      const cells = f.cols(4, 66, 6);
      if (paint) m.stamps.slice(i * 4, i * 4 + 4).forEach((s, k) => stamp(ui, s, cells[k]));
    }
    f.space(2);
  }

  r = f.row(46);
  if (paint) ui.row('set.save', r, { title: '存档', sub: `自动保存 · 现在是第 ${m.clock.day} 天`, static: true });

  // 重新开局要点两下：第一下只是"上膛"，按钮自己改成确认字样
  r = f.row(48);
  if (paint) {
    const armed = ui.time < st.resetArmedUntil;
    if (ui.button('set.reset', r, armed ? '再点一次：清掉这局，重新开局' : '重新开局', { kind: 'danger', hint: '删掉当前存档，从十个人和一片林子重来。要点两下，防误触' })) {
      if (armed) {
        st.resetArmedUntil = -1;
        st.settings = false;
        br.reset();
      } else {
        st.resetArmedUntil = ui.time + REARM;
      }
    }
  }
  r = f.row(ui.wrap(HEALTH, 12, body.w, false, 4).length * 17 + 4);
  if (paint) ui.label(r, HEALTH, { size: 12, color: COLOR.textDim, maxLines: 4 });
  r = f.row(48);
  if (paint && ui.button('set.done', r, '完成', { kind: 'primary' })) st.settings = false;
  return f.cursor;
}

/** 设置抽屉：叠在别的面板之上也关得掉（各自的层） */
export function drawSettings(ui: Ui, st: UiState, m: HudModel, br: Bridge, cap?: number): void {
  shell(ui, { open: st.settings, close: () => (st.settings = false), closed: () => undefined, cap }, '设置', '齿轮', (body, paint) => settingsBody(ui, st, m, br, body, paint), 'settings');
}

/** 游戏时长写成"几天几时" */
const span = (h: number): string => {
  const d = Math.floor(h / 24);
  const rest = Math.floor(h % 24);
  return d > 0 ? `${d} 天 ${rest} 时` : `${rest} 时`;
};

/** 离线报告：回来的第一件事。每一行都是城里真实发生的事 */
export function drawOffline(ui: Ui, rep: OfflineReport, open: boolean, close: () => void): void {
  const gains = rep.gains.slice(0, 5);
  const notes = [
    rep.people > 0 ? `有 ${rep.people} 位新村民来投` : '',
    rep.built.length ? `落成：${rep.built.join('、')}` : '',
    ...rep.notes.slice(0, 3),
  ].filter(Boolean);
  const height = 44 + gains.length * 50 + notes.length * 26 + 8 * (gains.length + notes.length + 2) + 48;
  const body = ui.beginModal('offline', { open, width: 332, height, title: '你不在的时候', icon: '沙漏', dismissOnBackdrop: true, onRequestClose: close });
  if (!body) return;
  const f = vflow(body, 8);
  ui.label(f.row(44), `离开了 ${span(rep.hours)}，小城照常运转：`, { size: KIT.text.value, maxLines: 2 });
  for (const g of gains) {
    ui.row(`off.${g.id}`, f.row(50), { title: g.name, icon: itemIcon(g.id), value: `+${Math.floor(g.amount)}`, tone: 'success', static: true });
  }
  for (const n of notes) ui.label(f.row(26), n, { size: 13, color: COLOR.textDim, maxLines: 1 });
  if (ui.button('off.ok', f.row(48), '收下', { kind: 'primary' })) close();
  ui.endModal();
}

export interface Banner {
  title: string;
  blurb: string;
  /** 弹出的界面时刻 */
  at: number;
}

const IN = 0.35;
const HOLD = 3.0;
const OUT = 0.4;

/** 里程碑横幅：从上落下来，停三秒，再抽走。返回 false＝已经走完，可以丢了 */
export function drawBanner(ui: Ui, b: Banner, y: number): boolean {
  const t = ui.time - b.at;
  if (t >= IN + HOLD + OUT) return false;
  const k = easeOut(Math.min(1, t / IN));
  const out = t > IN + HOLD ? (t - IN - HOLD) / OUT : 0;
  const ctx = ui.ctx;
  const w = Math.min(ui.safe.w - 24, 320);
  const r: Rect = { x: centerX(ui.safe) - w / 2, y: y - (1 - k) * 46 - out * 30, w, h: 74 };
  ctx.save();
  ctx.globalAlpha = k * (1 - out);
  // 刚落下时背后炸开一团琥珀光，很快收掉
  const glow = t < 0.9 ? (1 - t / 0.9) * 0.3 : 0;
  if (glow > 0.01) sketchBox(ui, inset(r, -14 - t * 20), ui.seedOf('banner.glow'), { fill: rgba(COLOR.accent, glow), radius: 30 });
  sketchBox(ui, r, ui.seedOf('banner'), { fill: COLOR.windowBg, outline: COLOR.accent, lineWidth: 2, radius: KIT.radiusPanel, grain: true });
  const d = 44;
  sketchBox(ui, { x: r.x + 14, y: centerY(r) - d / 2, w: d, h: d }, ui.seedOf('banner.icon'), { fill: COLOR.accent, radius: d / 2 });
  ui.glyph('flag', { x: r.x + 14 + 13, y: centerY(r) - 9, w: 18, h: 18 }, COLOR.ink);
  drawText(ctx, '里程碑', r.x + 70, r.y + 19, { size: 12, color: COLOR.accent, bold: true }, ui.dpr);
  drawText(ctx, b.title, r.x + 70, r.y + 40, { size: 20, color: COLOR.text, bold: true, maxWidth: w - 84 }, ui.dpr);
  drawText(ctx, b.blurb, r.x + 70, r.y + 59, { size: 12, color: COLOR.textDim, maxWidth: w - 84 }, ui.dpr);
  ctx.restore();
  return true;
}

