/* 地图页——一张摊在案上的手绘舆图：地形、河流、道路、势力 wash 与城池群都画进图里，
   点城在图下摊开一张城情纸牌，出征就印在牌里。数字只留人口、守军、财富与纳贡，
   势力归属靠 wash 颜色与旗号读，不再用彩色圆点＋行列表。 */

import type { CityView, WorldView } from '@/core';
import { COLOR } from '@/render/tokens';
import { sketchBox } from '@/ui/draw/sketch';
import { drawText } from '@/ui/draw/text';
import { KIT } from '@/ui/draw/theme';
import type { Ui } from '@/ui/core/ui';
import { Rect } from '@/ui/core/types';
import { vflow } from '@/ui/layout/flow';
import type { Bridge } from '../shell';

/** 各政权在地图上的墨色：玩家金，四家 AI 各一色 */
const FACTION: Readonly<Record<string, string>> = {
  player: '#e8b45a',
  hedong: '#7fa9d6',
  beiling: '#b18ad8',
  nanwu: '#83b98b',
  pingyuan: '#d0926a',
};
const FACTIONS: readonly { id: string; name: string }[] = [
  { id: 'player', name: '你的城' },
  { id: 'hedong', name: '河东' },
  { id: 'beiling', name: '北岭' },
  { id: 'nanwu', name: '南坞' },
  { id: 'pingyuan', name: '平原' },
];

/** 舆图高度：手机上摊得开山河与八城，又把城情纸牌留在页签栏之上 */
const MAP_H = 272;
const INK = 'rgba(232, 222, 200, 0.55)';

/** 每块 Ui 自己的选城状态：跨帧记得住、不进游戏存档 */
const SELECTED = new WeakMap<Ui, string | null>();

/** 小确定性随机：地形装饰每帧都长一样，不闪 */
function rngOf(seed: number): () => number {
  let x = Math.floor(seed) % 233280;
  return () => {
    x = (x * 9301 + 49297) % 233280;
    return x / 233280;
  };
}

const px = (r: Rect, x: number): number => r.x + 12 + x * (r.w - 24);
const py = (r: Rect, y: number): number => r.y + 12 + y * (r.h - 24);

/** 山：几座带皴线的尖峰 */
function mountains(ctx: CanvasRenderingContext2D, x: number, y: number, n: number, s: number, rnd: () => number): void {
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1.1;
  for (let i = 0; i < n; i++) {
    const cx = x + (i - (n - 1) / 2) * s * 0.9;
    const h = s * (0.65 + rnd() * 0.5);
    const w = s * (0.55 + rnd() * 0.3);
    ctx.beginPath();
    ctx.moveTo(cx - w, y);
    ctx.lineTo(cx, y - h);
    ctx.lineTo(cx + w, y);
    ctx.stroke();
    // 皴：两笔短线，别太密
    ctx.beginPath();
    ctx.moveTo(cx, y - h * 0.72);
    ctx.lineTo(cx - w * 0.28, y - h * 0.18);
    ctx.moveTo(cx, y - h * 0.55);
    ctx.lineTo(cx + w * 0.22, y - h * 0.12);
    ctx.stroke();
  }
}

/** 树：两叠松冠＋一笔干 */
function tree(ctx: CanvasRenderingContext2D, x: number, y: number, s: number): void {
  ctx.strokeStyle = INK;
  ctx.fillStyle = 'rgba(232, 222, 200, 0.10)';
  ctx.lineWidth = 1;
  ctx.beginPath();
  ctx.moveTo(x, y);
  ctx.lineTo(x, y - s * 0.45);
  ctx.stroke();
  for (let i = 0; i < 2; i++) {
    const h = s * (0.55 + i * 0.35);
    const w = s * (0.42 - i * 0.1);
    const yy = y - s * 0.4 - i * s * 0.32;
    ctx.beginPath();
    ctx.moveTo(x - w, yy);
    ctx.lineTo(x, yy - h);
    ctx.lineTo(x + w, yy);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();
  }
}

/** 一座聚落：三到五座尖顶屋加一面城主旗；gold＝玩家城，多一圈金环 */
function settlement(ctx: CanvasRenderingContext2D, x: number, y: number, level: number, col: string, s: number, gold: boolean): void {
  ctx.fillStyle = 'rgba(18, 15, 11, 0.9)';
  ctx.strokeStyle = col;
  ctx.lineWidth = 1.4;
  const roofs = level >= 3 ? 5 : level >= 2 ? 4 : 3;
  for (let i = 0; i < roofs; i++) {
    const off = (i - (roofs - 1) / 2) * s * 0.62;
    const hh = s * (i === Math.floor(roofs / 2) ? 1.15 : 0.82);
    const ww = s * 0.42;
    ctx.beginPath();
    ctx.moveTo(x + off - ww, y);
    ctx.lineTo(x + off, y - hh);
    ctx.lineTo(x + off + ww, y);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();
  }
  // 旗：城主旗色
  ctx.beginPath();
  ctx.strokeStyle = col;
  ctx.lineWidth = 1.2;
  ctx.moveTo(x + s * 0.78, y);
  ctx.lineTo(x + s * 0.78, y - s * 1.5);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(x + s * 0.78, y - s * 1.5);
  ctx.lineTo(x + s * 1.35, y - s * 1.28);
  ctx.lineTo(x + s * 0.78, y - s * 1.06);
  ctx.closePath();
  ctx.fillStyle = col;
  ctx.fill();
  if (!gold) return;
  ctx.beginPath();
  ctx.arc(x, y - s * 0.1, s * 1.15, 0, Math.PI * 2);
  ctx.strokeStyle = 'rgba(232, 180, 90, 0.85)';
  ctx.lineWidth = 1.6;
  ctx.stroke();
}

/** 舆图底子：纸、河、山、树、路、势力 wash 与城 */
function drawMap(ui: Ui, w: WorldView, r: Rect): void {
  const ctx = ui.ctx;
  const rnd = rngOf(w.region * 977 + 31);
  ctx.save();
  // 纸：暖灰底，四角压暗
  ctx.fillStyle = '#15120e';
  ctx.fillRect(r.x, r.y, r.w, r.h);
  const vig = ctx.createRadialGradient(r.x + r.w / 2, r.y + r.h / 2, r.h * 0.2, r.x + r.w / 2, r.y + r.h / 2, r.w * 0.7);
  vig.addColorStop(0, 'rgba(80, 64, 42, 0.10)');
  vig.addColorStop(1, 'rgba(0, 0, 0, 0.32)');
  ctx.fillStyle = vig;
  ctx.fillRect(r.x, r.y, r.w, r.h);
  // 纸纹：几道极淡的横线
  ctx.strokeStyle = 'rgba(232, 222, 200, 0.035)';
  ctx.lineWidth = 1;
  for (let i = 0; i < 9; i++) {
    const y = r.y + (i + 0.5) * (r.h / 9);
    ctx.beginPath();
    ctx.moveTo(r.x + 6, y);
    ctx.lineTo(r.x + r.w - 6, y + rnd() * 3 - 1.5);
    ctx.stroke();
  }
  // 河：从左下斜穿到右上；河谷版图河更宽
  const wide = w.region === 2;
  const river = (k: number, alpha: number): void => {
    ctx.beginPath();
    ctx.moveTo(r.x - 4, py(r, 0.78));
    ctx.bezierCurveTo(px(r, 0.3), py(r, wide ? 0.7 : 0.66), px(r, 0.52), py(r, 0.36), r.x + r.w + 4, py(r, 0.22));
    ctx.strokeStyle = `rgba(96, 136, 146, ${alpha})`;
    ctx.lineWidth = k;
    ctx.stroke();
  };
  river(wide ? 9 : 5.5, 0.28);
  river(1.4, 0.35);
  // 山：摆在城与城之间的空处；山地版图再加一簇
  mountains(ctx, px(r, 0.4), py(r, 0.28), 3, 16, rnd);
  mountains(ctx, px(r, 0.33), py(r, 0.56), 3, 14, rnd);
  if (w.region === 1) mountains(ctx, px(r, 0.47), py(r, 0.45), 3, 15, rnd);
  // 树：只散在城中带，别压城名
  for (let i = 0; i < 10; i++) {
    tree(ctx, px(r, 0.32 + rnd() * 0.36), py(r, 0.3 + rnd() * 0.38), 6 + rnd() * 3);
  }
  // 势力 wash：每城一团低透明度墨色，叠出大致地盘
  for (const c of w.cities) {
    const x = px(r, c.x);
    const y = py(r, c.y);
    const rad = r.w * (0.11 + c.level * 0.012);
    const col = FACTION[c.owner] ?? '#9aa4b2';
    const g = ctx.createRadialGradient(x, y, 2, x, y, rad);
    g.addColorStop(0, `${col}55`);
    g.addColorStop(1, `${col}00`);
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(x, y, rad, 0, Math.PI * 2);
    ctx.fill();
  }
  // 本城在舆图正中：金 wash 垫底，路从这里接出
  const hx = px(r, 0.5);
  const hy = py(r, 0.52);
  const homeWash = ctx.createRadialGradient(hx, hy, 2, hx, hy, r.w * 0.16);
  homeWash.addColorStop(0, `${FACTION.player}66`);
  homeWash.addColorStop(1, `${FACTION.player}00`);
  ctx.fillStyle = homeWash;
  ctx.beginPath();
  ctx.arc(hx, hy, r.w * 0.16, 0, Math.PI * 2);
  ctx.fill();
  // 路：每城连最近一城，去重；本城再接最近两座
  const roads = new Set<string>();
  const seg = (ax: number, ay: number, bx: number, by: number, key: string): void => {
    if (roads.has(key)) return;
    roads.add(key);
    ctx.beginPath();
    ctx.setLineDash([3, 5]);
    ctx.moveTo(ax, ay);
    ctx.lineTo(bx, by);
    ctx.strokeStyle = 'rgba(232, 222, 200, 0.22)';
    ctx.lineWidth = 1.1;
    ctx.stroke();
    ctx.setLineDash([]);
  };
  for (const a of w.cities) {
    let best: CityView | null = null;
    let bd = Infinity;
    for (const b of w.cities) {
      if (b === a) continue;
      const d = Math.hypot(b.x - a.x, b.y - a.y);
      if (d < bd) {
        bd = d;
        best = b;
      }
    }
    if (best) seg(px(r, a.x), py(r, a.y), px(r, best.x), py(r, best.y), a.id < best.id ? `${a.id}|${best.id}` : `${best.id}|${a.id}`);
  }
  for (const c of [...w.cities].sort((a, b) => Math.hypot(a.x - 0.5, a.y - 0.52) - Math.hypot(b.x - 0.5, b.y - 0.52)).slice(0, 2)) {
    seg(hx, hy, px(r, c.x), py(r, c.y), `home|${c.id}`);
  }
  // 本城：金屋群＋金环
  settlement(ctx, hx, hy, 3, FACTION.player, 13, true);
  drawText(ctx, '你的城', hx, Math.min(r.y + r.h - 4, hy + 21), { size: 11, color: COLOR.accent, bold: true, align: 'center' }, ui.dpr);
  // 城：屋群＋旗，玩家城加金环；选中的城再套一圈虚线
  const sel = SELECTED.get(ui) ?? null;
  for (const c of w.cities) {
    const x = px(r, c.x);
    const y = py(r, c.y);
    const col = FACTION[c.owner] ?? '#9aa4b2';
    const s = 8 + c.level * 3;
    settlement(ctx, x, y, c.level, col, s, c.player);
    if (sel === c.id) {
      ctx.beginPath();
      ctx.setLineDash([4, 4]);
      ctx.arc(x, y - s * 0.1, s * 1.45, 0, Math.PI * 2);
      ctx.strokeStyle = COLOR.accent;
      ctx.lineWidth = 1.6;
      ctx.stroke();
      ctx.setLineDash([]);
    }
    // 名字：城下，给旗与金环留出空；贴边的往上收
    const labelY = Math.min(r.y + r.h - 4, y + s * 1.1 + 8);
    drawText(ctx, c.name, x, labelY, { size: 11, color: c.player ? COLOR.accent : 'rgba(235, 228, 210, 0.78)', bold: c.player, align: 'center' }, ui.dpr);
    // 点击范围：整座城连同名字
    ui.hit(`map.city.${c.id}`, { x: x - s * 1.6, y: y - s * 1.9, w: s * 3.2, h: s * 2.4 + 16 }, { hint: `${c.name}：${c.ownerName}` });
    if (ui.takeClick(`map.city.${c.id}`)) {
      SELECTED.set(ui, sel === c.id ? null : c.id);
    }
  }
  // 图框
  ctx.strokeStyle = 'rgba(232, 222, 200, 0.18)';
  ctx.lineWidth = 1;
  ctx.strokeRect(r.x + 5.5, r.y + 5.5, r.w - 11, r.h - 11);
  ctx.restore();
}

/** 图下的势力图例：一枚墨点＋名 */
function drawLegend(ui: Ui, r: Rect): void {
  const ctx = ui.ctx;
  let x = r.x;
  for (const f of FACTIONS) {
    ctx.beginPath();
    ctx.arc(x + 5, r.y + r.h / 2, 4, 0, Math.PI * 2);
    ctx.fillStyle = FACTION[f.id];
    ctx.globalAlpha = 0.85;
    ctx.fill();
    ctx.globalAlpha = 1;
    const tw = drawText(ctx, f.name, x + 13, r.y + r.h / 2 + 4, { size: 11, color: 'rgba(235, 228, 210, 0.6)' }, ui.dpr);
    x += 13 + tw + 12;
    if (x > r.x + r.w - 40) break;
  }
}

/** 城情纸牌：点开的城在这一张上；出征印在牌底 */
function cityCard(ui: Ui, c: CityView, br: Bridge, r: Rect): void {
  const ctx = ui.ctx;
  const col = FACTION[c.owner] ?? '#9aa4b2';
  const h = c.player ? 118 : 156;
  const card = { x: r.x, y: r.y, w: r.w, h };
  sketchBox(ui, card, 0x2a7b1c3d, {
    fill: 'rgba(28, 24, 18, 0.92)',
    outline: c.player ? 'rgba(232, 180, 90, 0.55)' : 'rgba(232, 222, 200, 0.22)',
    lineWidth: 1.2,
    radius: KIT.radiusPanel,
  });
  // 印：归谁的旗色
  ctx.beginPath();
  ctx.arc(card.x + 20, card.y + 22, 7, 0, Math.PI * 2);
  ctx.fillStyle = col;
  ctx.fill();
  drawText(ctx, c.name, card.x + 36, card.y + 27, { size: 16, color: COLOR.text, bold: true }, ui.dpr);
  drawText(ctx, `${c.ownerName} · ${['', '村', '镇', '城'][c.level]}`, card.x + 36 + ui.measure(c.name, 16, true) + 10, card.y + 26, { size: 11, color: COLOR.textDim }, ui.dpr);
  // 三列数字：人口 / 守军 / 财富
  const cols: { label: string; value: string }[] = [
    { label: '人口', value: String(c.pop) },
    { label: '守军', value: String(c.garrison) },
    { label: '财富', value: String(c.wealth) },
  ];
  const cw = (card.w - 24) / 3;
  for (let i = 0; i < cols.length; i++) {
    const x = card.x + 12 + cw * i;
    drawText(ctx, cols[i].value, x, card.y + 62, { size: 20, color: COLOR.text, bold: true }, ui.dpr);
    drawText(ctx, cols[i].label, x, card.y + 80, { size: 11, color: COLOR.textDim }, ui.dpr);
  }
  // 一句结果：占下后按日纳贡多少，或此刻能不能打
  const note = c.player
    ? `纳贡 粮 ${Math.max(1, Math.round(c.pop / 40))}/日 · 铁 ${Math.max(1, Math.round(c.pop / 120))}/日`
    : c.canGo
      ? `守 ${c.garrison} 人；打下来按日纳贡`
      : c.why;
  drawText(ctx, note, card.x + 12, card.y + 104, { size: 11, color: c.player ? 'rgba(115, 204, 122, 0.85)' : COLOR.textDim, maxWidth: card.w - 24 }, ui.dpr);
  if (c.player) return;
  const btn = { x: card.x + 12, y: card.y + 112, w: card.w - 24, h: 34 };
  if (ui.button(`map.go.${c.id}`, btn, `出征 ${c.name}`, {
    kind: c.level >= 3 ? 'danger' : 'primary',
    size: 14,
    disabled: !c.canGo,
    reason: c.why || '没人能上阵',
    hint: c.why || `派常备军攻取${c.name}：守军 ${c.garrison} 人`,
  })) {
    br.worldAssault(c.id);
  }
}

/** 地图整页：舆图、图例、纳贡与选中城的纸牌 */
export function drawMapPage(ui: Ui, w: WorldView, br: Bridge, area: Rect): void {
  const page = { x: area.x, y: area.y, w: area.w, h: Math.max(0, area.h - 10) };
  const body = ui.panel(page, {
    id: 'page.map',
    title: '地图',
    icon: '旗帜',
    meta: `第 ${w.day} 日 · ${w.regionName} ${w.owned}/${w.total}`,
    hint: '点城看情报；占下的城按日纳贡',
  });
  ui.beginScroll('page.map', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 6);
  drawMap(ui, w, f.row(MAP_H));
  drawLegend(ui, f.row(18));
  const tip = f.row(20);
  ui.label(
    tip,
    `纳贡 粮 ${w.tribute.crop}/日 · 铁 ${w.tribute.ore}/日${w.empire > w.owned ? ` · 全域 ${w.empire} 城` : ''}`,
    { size: 12, color: w.owned ? COLOR.textDim : COLOR.textFaint, maxLines: 1 },
  );
  const sel = SELECTED.get(ui);
  const city = sel ? w.cities.find(c => c.id === sel) : undefined;
  if (city) {
    const card = f.row(city.player ? 118 : 156);
    cityCard(ui, city, br, card);
  } else {
    const blank = f.row(44);
    ui.label(blank, '点图上任意一座城，看它的家底与出征', { size: 12, color: COLOR.textFaint, align: 'center' });
  }
  // 页签栏压在整页底部：留一截空，纸牌底下的出征钮不被盖住
  f.space(18);
  ui.endScroll(f.cursor);
}
