/* 地图页——平原八城邦的示意图与情报：谁占了哪座城、各有多少人、多少守军。
   示意图只负责"在哪、归谁、多大"；数字留给下面的城邦行。玩家城在正中，攻下的城染成自己的颜色。
   出征与匪患远征共用同一支常备军与同一张战报。 */

import type { WorldView } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { Rect } from '@/ui/core/types';
import { vflow } from '@/ui/layout/flow';
import type { Bridge } from '../shell';

/** 各政权在地图上的颜色；玩家金黄，四家 AI 各自一色 */
const FACTION_COLOR: Readonly<Record<string, string>> = {
  player: '#f2ad40',
  hedong: '#79a6d2',
  beiling: '#b08bd6',
  nanwu: '#82b98a',
  pingyuan: '#d0916b',
};

const MAP_H = 200;

/** 平原示意图：先画道路（每座城连最近的一座，去重），再把玩家城画在正中，最后点城 */
function drawMap(ui: Ui, w: WorldView, r: Rect): void {
  const ctx = ui.ctx;
  const pad = 18;
  const px = (x: number): number => r.x + pad + x * (r.w - pad * 2);
  const py = (y: number): number => r.y + pad + y * (r.h - pad * 2);
  ctx.save();
  ctx.fillStyle = 'rgba(255, 255, 255, 0.025)';
  ctx.fillRect(r.x, r.y, r.w, r.h);
  // 道路：玩家城连最近两座，各城连最近一座（同一条路只画一次）
  const nodes = [...w.cities];
  const roads = new Set<string>();
  const road = (ax: number, ay: number, bx: number, by: number): void => {
    ctx.beginPath();
    ctx.moveTo(ax, ay);
    ctx.lineTo(bx, by);
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.09)';
    ctx.lineWidth = 1;
    ctx.stroke();
  };
  const home = { x: px(0.5), y: py(0.5) };
  const near = [...nodes].sort((a, b) => Math.hypot(a.x - 0.5, a.y - 0.5) - Math.hypot(b.x - 0.5, b.y - 0.5)).slice(0, 2);
  for (const c of near) road(home.x, home.y, px(c.x), py(c.y));
  for (const a of nodes) {
    let best: (typeof nodes)[number] | null = null;
    let bd = Infinity;
    for (const b of nodes) {
      if (b === a) continue;
      const d = Math.hypot(b.x - a.x, b.y - a.y);
      if (d < bd) {
        bd = d;
        best = b;
      }
    }
    if (!best) continue;
    const key = a.id < best.id ? `${a.id}|${best.id}` : `${best.id}|${a.id}`;
    if (roads.has(key)) continue;
    roads.add(key);
    road(px(a.x), py(a.y), px(best.x), py(best.y));
  }
  // 玩家城：正中的金色圆环（不参与列表，只做方位锚点）
  ctx.beginPath();
  ctx.arc(home.x, home.y, 9, 0, Math.PI * 2);
  ctx.fillStyle = FACTION_COLOR.player;
  ctx.fill();
  ctx.strokeStyle = 'rgba(242, 173, 64, 0.45)';
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.arc(home.x, home.y, 14, 0, Math.PI * 2);
  ctx.stroke();
  // 城邦节点：大小随规模档，颜色随归属；攻下的城直接染金
  for (const c of w.cities) {
    const x = px(c.x);
    const y = py(c.y);
    const rad = 3 + c.level * 1.6;
    ctx.beginPath();
    ctx.arc(x, y, rad, 0, Math.PI * 2);
    ctx.fillStyle = FACTION_COLOR[c.owner] ?? '#9aa4b2';
    ctx.fill();
    if (c.player) {
      ctx.strokeStyle = 'rgba(242, 173, 64, 0.8)';
      ctx.lineWidth = 1.6;
      ctx.stroke();
    }
    // 名字写在节点下方；贴边的城把字往上收，别出图
    ctx.font = '10px sans-serif';
    ctx.fillStyle = c.player ? COLOR.accent : 'rgba(235, 238, 245, 0.75)';
    ctx.textAlign = 'center';
    ctx.fillText(c.name, x, Math.min(r.y + r.h - 6, y + rad + 12));
  }
  ctx.restore();
}

/** 地图整页：示意图、纳贡、各城情报与出征 */
export function drawMapPage(ui: Ui, w: WorldView, br: Bridge, area: Rect): void {
  const page = { x: area.x, y: area.y, w: area.w, h: Math.max(0, area.h - 10) };
  const body = ui.panel(page, {
    id: 'page.map',
    title: '地图',
    icon: '旗帜',
    meta: `第 ${w.day} 日 · ${w.regionName} ${w.owned}/${w.total}`,
    hint: '平原八城邦：世界日按人口与守军成长，强邻会互相吞并；用常备军逐城攻取，占下就按日纳贡。',
  });
  ui.beginScroll('page.map', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 6);
  const map = f.row(MAP_H);
  drawMap(ui, w, map);
  const tip = f.row(20);
  ui.label(
    tip,
    `纳贡 粮 ${w.tribute.crop}/日 · 铁 ${w.tribute.ore}/日${w.empire > w.owned ? ` · 全域 ${w.empire} 城` : ''}`,
    { size: 12, color: w.owned ? COLOR.textDim : COLOR.textFaint, maxLines: 1 },
  );
  for (const c of w.cities) {
    const row = f.row(52);
    const bw = 64;
    ui.row(`city.${c.id}`, { x: row.x, y: row.y, w: row.w - bw - 8, h: row.h }, {
      title: c.player ? `${c.name} · 你的` : c.name,
      sub: `${c.ownerName} · 人 ${c.pop} · 守 ${c.garrison}`,
      value: `财 ${c.wealth}`,
      tone: c.player ? 'success' : c.level >= 3 ? 'warn' : 'plain',
      static: true,
      hint: `规模 ${['', '村', '镇', '城'][c.level]}；守军 ${c.garrison} 人。攻下后按日纳贡，城越大纳得越多。`,
    });
    if (!c.player) {
      if (
        ui.button(`city.go.${c.id}`, { x: row.x + row.w - bw, y: row.y + 8, w: bw, h: row.h - 16 }, '出征', {
          kind: c.level >= 3 ? 'danger' : 'normal',
          glyph: 'flag',
          size: 13,
          disabled: !c.canGo,
          reason: c.why || '没人能上阵',
          hint: c.why || `派常备军攻取${c.name}：守军 ${c.garrison} 人`,
        })
      ) {
        br.worldAssault(c.id);
      }
    }
  }
  ui.endScroll(f.cursor);
}
