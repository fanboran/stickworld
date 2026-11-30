/* 覆盖件——设置抽屉、离线报告、里程碑横幅。
   设置是界面自己的事（开关只记在 UiState，由适配器负责存取）；音效开关顺手拧上 app/sfx 的总闸。
   设置抽屉只做入口清单：图章、统计、帮助、图鉴各开到二级页（见 settingsPages.ts），不在这里重复铺内容。
   离线报告与横幅只认交给它们的数据。 */

import { COLOR } from '@/render/tokens';
import { rgba } from '@/render/sketch';
import type { Ui } from '@/ui/core/ui';
import { Rect, centerX, centerY, easeOut, inset } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { sketchBox } from '@/ui/draw/sketch';
import { drawIcon } from '@/ui/draw/icons';
import { vflow } from '@/ui/layout/flow';
import type { HudModel, OfflineReport } from '@/view/contracts';
import type { Bridge } from '../shell';
import { setSfx } from '../sfx';
import { itemIcon } from './icons';
import { closeSettingsPage, drawSettingsPage, openSettingsPage, settingsPage, SETTINGS_PAGES } from './settingsPages';
import { shell } from './sheets';
import type { UiState } from './state';

const HEALTH = '抵制不良游戏，拒绝盗版游戏。注意自我保护，谨防受骗上当。适度游戏益脑，沉迷游戏伤身。合理安排时间，享受健康生活。';
/** "重新开局"点了第一下之后，多久内点第二下才算确认（秒） */
const REARM = 4;

/** 设置入口的一格：图标＋标题＋一句计数。四页在抽屉里排成两行两列，像手机设置的入口格 */
function entryTile(ui: Ui, id: string, r: Rect, title: string, value: string, icon: string, open: () => void): void {
  const down = ui.isDown(id);
  sketchBox(ui, r, ui.seedOf(id), {
    fill: down ? COLOR.btnHover : COLOR.btnBg,
    outline: down ? COLOR.accent : COLOR.border,
    lineWidth: down ? 1.5 : 1.1,
    radius: KIT.radius,
  });
  drawIcon(ui.ctx, icon, { x: r.x + 12, y: r.y + 12, w: 26, h: 26 }, ui.seedOf(`${id}.icon`));
  drawText(ui.ctx, title, r.x + 46, r.y + 28, { size: 15, color: COLOR.text, bold: true, maxWidth: r.w - 58 }, ui.dpr);
  if (value) drawText(ui.ctx, value, r.x + 46, r.y + 49, { size: 12, color: COLOR.textDim, maxWidth: r.w - 58 }, ui.dpr);
  ui.hit(id, r, { hint: `打开${title}` });
  if (ui.takeClick(id)) open();
}

function settingsBody(ui: Ui, st: UiState, m: HudModel, br: Bridge, body: Rect, paint: boolean): number {
  const f = vflow({ x: 0, y: 4, w: body.w, h: 1e5 }, 6);
  let r = f.row(46);
  if (paint) st.music = ui.toggle('set.music', r, st.music, { label: '音乐', sub: '城镇小调与战鼓' });
  r = f.row(46);
  if (paint) {
    st.sfx = ui.toggle('set.sfx', r, st.sfx, { label: '音效', sub: '点击、砍伐与落成' });
    setSfx(st.sfx);
  }
  r = f.row(46);
  if (paint) st.haptic = ui.toggle('set.haptic', r, st.haptic, { label: '震动', sub: '照做与达成时轻震一下' });
  f.space(2);

  const done = m.stamps.filter(s => s.at !== null).length;
  let [a, b] = f.pair(72, 1, 1, 6);
  if (paint) {
    entryTile(ui, 'set.stamps', a, '图章', `${done}/${m.stamps.length} 已得`, '奖章', () => openSettingsPage(st, 'stamps'));
    entryTile(ui, 'set.stats', b, '统计', `第 ${m.clock.day} 天 · ${m.pop.now} 人`, '账本', () => openSettingsPage(st, 'stats'));
  }
  [a, b] = f.pair(72, 1, 1, 6);
  if (paint) {
    entryTile(ui, 'set.codex', a, '图鉴', '仓库里见过的货', '木桶', () => openSettingsPage(st, 'codex'));
    entryTile(ui, 'set.help', b, '帮助', '五组一句话说明', '信封', () => openSettingsPage(st, 'help'));
  }

  r = f.row(40);
  if (paint) ui.row('set.save', r, { title: '存档', sub: `自动保存 · 现在是第 ${m.clock.day} 天`, static: true });

  // 重新开局要点两下：第一下只是"上膛"，按钮自己改成确认字样
  r = f.row(46);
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
  r = f.row(46);
  if (paint && ui.button('set.done', r, '完成', { kind: 'primary' })) st.settings = false;
  return f.cursor;
}

/** 设置抽屉：叠在别的面板之上也关得掉（各自的层）。进了二级页标题跟着换，顶上留一格「‹ 设置」 */
export function drawSettings(ui: Ui, st: UiState, m: HudModel, br: Bridge, cap?: number): void {
  const page = settingsPage(st);
  const meta = page ? SETTINGS_PAGES[page] : null;
  shell(
    ui,
    { open: st.settings, close: () => (st.settings = false), closed: () => closeSettingsPage(st), cap },
    meta?.title ?? '设置',
    meta?.icon ?? '齿轮',
    (body, paint) => (page ? drawSettingsPage(ui, page, st, m, br, body, paint) : settingsBody(ui, st, m, br, body, paint)),
    'settings',
  );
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
    rep.people > 0 ? `来投 ${rep.people}` : '',
    rep.built.length ? `落成 ${rep.built.join('、')}` : '',
    ...rep.notes.slice(0, 3),
  ].filter(Boolean);
  const height = 44 + gains.length * 50 + notes.length * 26 + 8 * (gains.length + notes.length + 2) + 48;
  const body = ui.beginModal('offline', { open, width: 332, height, title: '你不在的时候', icon: '沙漏', dismissOnBackdrop: true, onRequestClose: close });
  if (!body) return;
  const f = vflow(body, 8);
  ui.label(f.row(44), `离开 ${span(rep.hours)}`, { size: KIT.text.value, maxLines: 2 });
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

/** 里程碑横幅：从上落下来，停三秒，再抽走。返回 false＝已经走完，可以丢了。
    onTap＝点横幅落到图章墙（达成的那一刻离收藏只差一下） */
export function drawBanner(ui: Ui, b: Banner, y: number, onTap?: () => void): boolean {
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
  if (onTap) ui.hit('banner', hitRect(r), { hint: '点一下打开图章墙，看这一枚的来历', onTap });
  return true;
}

