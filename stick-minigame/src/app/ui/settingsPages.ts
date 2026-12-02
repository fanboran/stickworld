/* 设置二级页——图章墙、统计、帮助、物品图鉴。
   设置抽屉是入口清单，点一行换一页；二级页顶上留一格「‹ 设置」回去，抽屉标题跟着换。
   页内不复述别页的操作：图章讲一路的第一次，统计报这一局走到哪，帮助只给几句话，图鉴收见过的货。
   二级页状态挂在 UiState 上（WeakMap），界面自己记得住，不往游戏状态里塞。 */

import { ITEM_CATS } from '@/core/catalog/items';
import { COLOR } from '@/render/tokens';
import { rgba } from '@/render/sketch';
import type { Ui } from '@/ui/core/ui';
import type { Rect } from '@/ui/core/types';
import { centerY } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { sketchBox } from '@/ui/draw/sketch';
import { vflow, type VFlow } from '@/ui/layout/flow';
import type { HudModel, SettingsData, Stamp } from '@/view/contracts';
import type { Bridge } from '../shell';
import { section } from './sheetParts';
import type { UiState } from './state';

export type SettingsPage = 'stamps' | 'stats' | 'help' | 'codex';

interface PageMeta {
  title: string;
  icon: string;
}

export const SETTINGS_PAGES: Record<SettingsPage, PageMeta> = {
  stamps: { title: '图章', icon: '奖章' },
  stats: { title: '统计', icon: '账本' },
  help: { title: '帮助', icon: '信封' },
  codex: { title: '图鉴', icon: '木桶' },
};

/** 二级页开在哪一页；没开为 null。键是 UiState：各界面实例互不影响，不进存档 */
const pages = new WeakMap<UiState, SettingsPage>();

export const settingsPage = (st: UiState): SettingsPage | null => pages.get(st) ?? null;

export function openSettingsPage(st: UiState, page: SettingsPage): void {
  pages.set(st, page);
}

export function closeSettingsPage(st: UiState): void {
  pages.delete(st);
}

/* ── 图章 ── */

/** 图章分组：按玩家一路走来的阶段分。表序即组序；不认识的新图章落进「其他」，不会漏画 */
const STAMP_GROUPS: readonly { name: string; ids: readonly string[] }[] = [
  { name: '开创', ids: ['first_org', 'first_build', 'log_in', 'first_house', 'first_immigrant', 'first_lumber', 'pop_20', 'three_lines', 'first_ore', 'first_sword'] },
  { name: '城建', ids: ['town_10', 'pop_30', 'full_works', 'first_charcoal', 'first_ingot', 'sword_5', 'second_camp', 'wood_shop', 'weaver', 'pop_40', 'town_15', 'pop_50', 'town_20', 'first_equip'] },
  { name: '扩岗', ids: ['shift_5', 'shift_20', 'first_expand', 'first_upgrade', 'first_auto'] },
  { name: '远征', ids: ['first_army', 'first_victory', 'site_toll', 'site_ferry', 'site_keep', 'site_ruintown', 'site_mine', 'all_sites', 'wave_1', 'first_training'] },
  { name: '疆土', ids: ['first_city', 'cities_4', 'plain_all', 'first_region'] },
  { name: '商会', ids: ['first_contract', 'contracts_10', 'contracts_50'] },
  { name: '议事', ids: ['first_petition', 'petitions_25', 'daily_three'] },
];

export interface StampGroup {
  name: string;
  stamps: Stamp[];
}

/** 把全部图章按组切开（组内保持表序）。表里新增的图章没有归组时进「其他」 */
export function groupStamps(stamps: readonly Stamp[]): StampGroup[] {
  const byId = new Map(stamps.map(s => [s.id, s]));
  const used = new Set<string>();
  const out: StampGroup[] = [];
  for (const g of STAMP_GROUPS) {
    const list = g.ids.flatMap(id => {
      const s = byId.get(id);
      if (!s) return [];
      used.add(id);
      return [s];
    });
    if (list.length) out.push({ name: g.name, stamps: list });
  }
  const rest = stamps.filter(s => !used.has(s.id));
  if (rest.length) out.push({ name: '其他', stamps: rest });
  return out;
}

/** 达成时刻写成"第几天几时"——图章的收藏面就靠这个时间锚 */
export const stampTime = (at: number): string =>
  `第 ${Math.floor(at / 24) + 1} 天 ${String(Math.floor(at % 24)).padStart(2, '0')} 时`;

/** 一枚图章一行：印章/锁 + 名称 + 怎么拿（或达成时刻）+ 进度。整行只挂长按说明 */
function stampEntry(ui: Ui, s: Stamp, r: Rect): void {
  const got = s.at !== null;
  const bar = !got && s.progress !== null;
  const d = 34;
  const cx = r.x + d / 2;
  const cy = centerY(r) - (bar ? 5 : 0);
  sketchBox(ui, { x: cx - d / 2, y: cy - d / 2, w: d, h: d }, ui.seedOf(`sg.${s.id}`), {
    fill: got ? COLOR.accent : COLOR.btnDisabled,
    outline: got ? rgba(COLOR.accent, 0.9) : 'rgba(255, 255, 255, 0.08)',
    lineWidth: 1.3,
    radius: d / 2,
  });
  ui.glyph(got ? 'flag' : 'lock', { x: cx - 7, y: cy - 7, w: 14, h: 14 }, got ? COLOR.ink : COLOR.textDim);
  const tx = r.x + d + 12;
  const rightW = 62;
  drawText(ui.ctx, s.title, tx, r.y + 20, {
    size: 15,
    color: got ? COLOR.text : COLOR.textDim,
    bold: got,
    maxWidth: r.w - (tx - r.x) - rightW,
  }, ui.dpr);
  // 没得给"怎么拿"，得了给达成时刻——两句话都只占一行
  drawText(ui.ctx, got ? `${stampTime(s.at as number)} 达成` : s.how, tx, r.y + 38, {
    size: 12,
    color: got ? COLOR.textDim : COLOR.textFaint,
    maxWidth: r.w - (tx - r.x) - 6,
  }, ui.dpr);
  if (got) drawText(ui.ctx, '已得', r.x + r.w, r.y + 20, { size: 12, color: COLOR.success, align: 'right' }, ui.dpr);
  else if (s.progress !== null) {
    drawText(ui.ctx, `${Math.round(Math.max(0, Math.min(1, s.progress)) * 100)}%`, r.x + r.w, r.y + 20, {
      size: 13,
      color: COLOR.text,
      bold: true,
      align: 'right',
    }, ui.dpr);
  } else drawText(ui.ctx, '未得', r.x + r.w, r.y + 20, { size: 12, color: COLOR.textFaint, align: 'right' }, ui.dpr);
  if (bar) ui.progressBar({ x: tx, y: r.y + 48, w: r.w - (tx - r.x) - 4, h: 6 }, s.progress as number, { id: `sg.${s.id}` });
  const when = s.at === null ? '——还没达成' : `（${stampTime(s.at)} 达成）`;
  ui.hit(`sg.${s.id}/lp`, hitRect(r), { hint: `${s.blurb}。${s.how}${when}`, pass: true });
}

function stampsBody(ui: Ui, f: VFlow, m: HudModel, paint: boolean): void {
  const total = m.stamps.length;
  const done = m.stamps.filter(s => s.at !== null).length;
  const head = f.row(30);
  if (paint) {
    drawText(ui.ctx, `${done}/${total} 已得`, head.x, head.y + 17, { size: 16, color: COLOR.text, bold: true }, ui.dpr);
    drawText(ui.ctx, '长按看这一枚的来历', head.x + head.w, head.y + 17, { size: 12, color: COLOR.textDim, align: 'right' }, ui.dpr);
  }
  const bar = f.row(10);
  if (paint) ui.progressBar(bar, total ? done / total : 0, { id: 'sg.all' });
  f.space(2);
  for (const g of groupStamps(m.stamps)) {
    const got = g.stamps.filter(s => s.at !== null).length;
    section(ui, f, g.name, `${got}/${g.stamps.length}`, paint);
    for (const s of g.stamps) {
      const r = f.row(s.at === null && s.progress !== null ? 68 : 56);
      if (paint) stampEntry(ui, s, r);
    }
    f.space(2);
  }
}

/* ── 统计 ── */

/** 一格数：标签在上、数在下；说明贴右上角，不抢数的位置 */
function statTile(ui: Ui, id: string, label: string, value: string, note: string, r: Rect): void {
  sketchBox(ui, r, ui.seedOf(`st.${id}`), { fill: COLOR.btnBg, outline: COLOR.border, lineWidth: 1.1, radius: KIT.radius });
  drawText(ui.ctx, label, r.x + 12, r.y + 22, { size: 12, color: COLOR.textDim, maxWidth: r.w - 24 }, ui.dpr);
  if (note) drawText(ui.ctx, note, r.x + r.w - 10, r.y + 22, { size: 11, color: COLOR.textDim, align: 'right', maxWidth: r.w * 0.55 }, ui.dpr);
  drawText(ui.ctx, value, r.x + 12, r.y + 53, { size: 20, color: COLOR.text, bold: true, maxWidth: r.w - 22 }, ui.dpr);
  ui.hit(`st.${id}/lp`, hitRect(r), { hint: `${label}：${value}${note ? `（${note}）` : ''}`, pass: true });
}

function statsBody(ui: Ui, f: VFlow, data: SettingsData, paint: boolean): void {
  for (const g of data.stats) {
    section(ui, f, g.name, '', paint);
    for (let i = 0; i < g.items.length; i += 2) {
      const [a, b] = f.pair(72, 1, 1, 6);
      if (!paint) continue;
      const one = g.items[i];
      statTile(ui, one.id, one.label, one.value, one.note, a);
      const two = g.items[i + 1];
      if (two) statTile(ui, two.id, two.label, two.value, two.note, b);
    }
    f.space(2);
  }
}

/* ── 图鉴 ── */

function codexBody(ui: Ui, f: VFlow, data: SettingsData, paint: boolean): void {
  const total = data.codex.length;
  const seen = data.codex.filter(e => e.seen).length;
  const head = f.row(30);
  if (paint) {
    drawText(ui.ctx, `${seen}/${total} 种见过`, head.x, head.y + 17, { size: 16, color: COLOR.text, bold: true }, ui.dpr);
    drawText(ui.ctx, '仓库里到过的货', head.x + head.w, head.y + 17, { size: 12, color: COLOR.textDim, align: 'right' }, ui.dpr);
  }
  const bar = f.row(10);
  if (paint) ui.progressBar(bar, total ? seen / total : 0, { id: 'cx.all' });
  f.space(2);
  for (const [cat, name] of ITEM_CATS) {
    const all = data.codex.filter(e => e.cat === cat);
    const got = all.filter(e => e.seen);
    section(ui, f, name, `${got.length}/${all.length}`, paint);
    for (const e of got) {
      const r = f.row(52);
      if (!paint) continue;
      ui.row(`cx.${e.id}`, r, {
        title: e.name,
        sub: e.src,
        icon: e.icon,
        value: `峰值 ${e.peak}`,
        tone: 'plain',
        static: true,
      });
      ui.hit(`cx.${e.id}/lp`, hitRect(r), { hint: e.src, pass: true });
    }
    const missing = all.length - got.length;
    if (missing) {
      const r = f.row(22);
      if (paint) ui.label(r, `还有 ${missing} 种没见过`, { size: 12, color: COLOR.textFaint });
    }
    f.space(2);
  }
}

/* ── 帮助 ── */

/** 帮助只给"这游戏怎么转"的短条目：每条一句，按主题分组，不写教程长文 */
const HELP: readonly { name: string; lines: readonly string[] }[] = [
  {
    name: '时间与倍速',
    lines: [
      '1 游戏时约等于 1 真实秒；右下角胶囊在 ×1／×2／×3 之间换挡。',
      '广告加速五分钟内再翻一倍；离线回来最多补算 3 小时。',
    ],
  },
  {
    name: '页签与岗位',
    lines: [
      '每个页签归市政厅一个岗：组织与人员归行政，仓库归运输，军备与地图归军事，总览归情报。',
      '空岗时页签锁着，点一下会把人带到市政厅对应的空槽。',
    ],
  },
  {
    name: '建造与产线',
    lines: [
      '建造归生产岗：先在生产岗立生产局，再立工程队、配大匠与匠人。',
      '施工按工序走，缺料就停；产出先堆在产地，收货开着才运回仓库。',
      '施工浮条上的「搭把手」最多帮一张单三成，帮完交给施工队。',
    ],
  },
  {
    name: '组织与托管',
    lines: [
      '空岗点一下就从待业里派人；点坐人的槽去人员页看这个人。',
      '「扩岗 +1」给所有班组岗各加一个坑位；主管在岗且编制够大才能开托管。',
    ],
  },
  {
    name: '远征与攻城',
    lines: [
      '军备页编班、配装再出征；六处据点逐处开放，全平之后匪患按轮复起。',
      '地图页打城邦：守军随城邦成长，打下来按日纳贡。',
    ],
  },
];

function helpBody(ui: Ui, f: VFlow, paint: boolean): void {
  for (const g of HELP) {
    section(ui, f, g.name, '', paint);
    for (const line of g.lines) {
      const lines = ui.wrap(line, 13, f.r.w - 4, false, 3);
      const r = f.row(lines.length * 20 + 4);
      if (paint) {
        ui.label(r, line, { size: 13, color: COLOR.textDim, maxLines: 3 });
      }
    }
    f.space(2);
  }
}

/** 画当前二级页（含返回设置那一格）。返回内容总高 */
export function drawSettingsPage(ui: Ui, page: SettingsPage, st: UiState, m: HudModel, br: Bridge, body: Rect, paint: boolean): number {
  const f = vflow({ x: 0, y: 4, w: body.w, h: 1e5 }, 6);
  const rb = f.row(44);
  if (paint && ui.button('set.back', { x: rb.x, y: rb.y, w: 96, h: 40 }, '设置', { glyph: 'chevronLeft', size: 14, hint: '回到设置入口' })) {
    closeSettingsPage(st);
  }
  if (page === 'stamps') stampsBody(ui, f, m, paint);
  else if (page === 'stats') statsBody(ui, f, br.settingsData(), paint);
  else if (page === 'codex') codexBody(ui, f, br.settingsData(), paint);
  else helpBody(ui, f, paint);
  return f.cursor;
}
