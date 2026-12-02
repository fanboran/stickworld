/* 顶部资源条——人口与原料的存量/流速、总览入口、设置入口。
   它只认界面模型与桥：总览的解锁与锁定提示走 br.tab（外壳统一门控），这里不自己读游戏状态。 */

import type { TabId } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { Rect, centerY } from '@/ui/core/types';
import { drawIcon } from '@/ui/draw/icons';
import { drawText, measure } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { sketchBox } from '@/ui/draw/sketch';
import type { HudModel } from '@/view/contracts';
import type { Bridge } from '../shell';
import { TAB_ICON } from './icons';
import type { UiState } from './state';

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

/** 顶部资源条：人口与原料（存量＋每时流速的小字），右端是总览与设置。倍速不在这儿——它在右下角建造钮上方。
    总览是顶栏图标，不占底部页签（设计文档：底部六页签，总览走顶栏）。
    人口格最先占位、永不丢；放不下的资源格从最后一种起不画（仓库页里全有） */
export function topBar(ui: Ui, m: HudModel, st: UiState, br: Bridge, tab: TabId): void {
  const r: Rect = { x: ui.safe.x, y: ui.safe.y, w: ui.safe.w, h: KIT.topBar };
  ui.panel(r, { tone: 'light' });
  const ctx = ui.ctx;
  const cy = centerY(r);
  const gear: Rect = { x: r.x + r.w - 46, y: cy - 22, w: 44, h: 44 };
  if (ui.iconButton('hud.gear', gear, '齿轮', { size: 0.56, hint: '设置、里程碑图章、重新开局' })) {
    st.settings = true;
  }
  const ov = m.tabs.find(t => t.id === 'overview');
  const ob: Rect = { x: gear.x - 48, y: cy - 22, w: 44, h: 44 };
  if (ui.iconButton('hud.overview', ob, TAB_ICON.overview, {
    size: 0.56,
    hint: ov?.unlocked ? '总览：呈报流、各线报表与图章' : `总览页还没开：${ov?.why ?? '情报岗空岗'}——派人到市政厅情报岗`,
  })) br.tab('overview');
  if (ov?.badge) ui.badge(ob, ov.badge);
  if (tab === 'overview') sketchBox(ui, ob, ui.seedOf('hud.overview'), { outline: COLOR.accent, lineWidth: 1.6, radius: KIT.radius * 0.75 });
  // 广告加速：顶栏的一格，不再挤在告警行里——告警行只留真卡住的事
  const bb: Rect = { x: ob.x - 48, y: cy - 22, w: 44, h: 44 };
  if (ui.iconButton('hud.boost', bb, 'play', {
    size: 0.5,
    hint: m.boost.active ? `广告加速中：还剩 ${Math.ceil(m.boost.left / 60)} 分钟，城镇运转与倍速都翻倍` : '看一段激励视频，换 5 分钟城镇运转与倍速翻倍',
  })) {
    if (!m.boost.active) void br.boost();
  }
  if (m.boost.active) {
    sketchBox(ui, bb, ui.seedOf('hud.boost'), { outline: COLOR.accent, lineWidth: 1.6, radius: KIT.radius * 0.75 });
    ui.badge(bb, Math.ceil(m.boost.left / 60));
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
  const room = r.x + r.w - 142 - 6 - left;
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
