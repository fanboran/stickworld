/* 建筑剖面与室内动线：几层楼、设备落在哪、谁在设备之间走。
   点一件设备选中，再点一个空格把它挪过去；改布局走 building.layout，坊里乱两个时。
   布局口径在 core/interior/layout.ts，这里只画与收点。 */

import { CITY_W, type BuildingId } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import type { Rect } from '@/ui/core/types';
import type { BuildingSheet } from '@/view/contracts';
import type { Bridge } from '../shell';

/** 选中的设备：跨帧记在界面这一侧；换一座建筑就清掉 */
let picked: { key: string; item: string } | null = null;

const floorY = (base: number, f: number, fh: number): number => base - f * fh;

/** 剖面：墙、楼板、窗、设备、门、走动的成员；选中设备时给可放的空格描边。
    返回选中设备的名称（没有选中＝null），给下面那行动线文案用。 */
export function crossSection(ui: Ui, sh: BuildingSheet, b: BuildingId | null, r: Rect, br: Bridge): string | null {
  if (!b) return null;
  if (picked && picked.key !== sh.key) picked = null;
  const ctx = ui.ctx;
  const floors = Math.max(1, sh.maxStoreys);
  const fh = 22;
  const w = Math.min(232, r.w - 12);
  const x = r.x + (r.w - w) / 2;
  const base = r.y + r.h - 4;
  const top = base - floors * fh;
  const cols = CITY_W[b] * 2;
  const cw = w / cols;
  const doorX = x + (cols / 2) * cw;
  const installed = sh.interior.filter(it => it.installed && it.f !== undefined && it.c !== undefined);
  const at = sh.key.indexOf('#');
  const idx = at < 0 ? -1 : Number(sh.key.slice(at + 1));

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
    const fy = floorY(base, i, fh);
    if (i < sh.storeys) {
      ctx.fillStyle = 'rgba(242, 173, 64, 0.05)';
      ctx.fillRect(x + 1, fy - fh + 1, w - 2, fh - 1);
      ctx.strokeStyle = 'rgba(232, 222, 200, 0.35)';
      ctx.lineWidth = 1.6;
      ctx.beginPath();
      ctx.moveTo(x, fy);
      ctx.lineTo(x + w, fy);
      ctx.stroke();
      const lit = (sh.org?.slots.some(sl => sl.on > 0) ?? false) || installed.length > 0;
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

  // 设备：按落位摆，未选中的琥珀实块；选中的描白边
  for (const it of installed) {
    const dx = x + (it.c ?? 0) * cw + 1;
    const dy = floorY(base, (it.f ?? 0) + 1, fh) + 6;
    const dw = Math.max(3, (it.w ?? 1) * cw - 2);
    ctx.fillStyle = COLOR.accent;
    ctx.fillRect(dx, dy, dw, 10);
    ctx.strokeStyle = picked?.key === sh.key && picked.item === it.id ? '#fff' : 'rgba(20, 16, 11, 0.65)';
    ctx.lineWidth = picked?.key === sh.key && picked.item === it.id ? 1.6 : 1;
    ctx.strokeRect(dx + 0.5, dy + 0.5, dw - 1, 9);
    ui.hit(`bs.dev.${it.id}`, { x: dx - 1, y: dy - 3, w: dw + 2, h: 16 }, {
      hint: `${it.name}：点一下选中，再点空格挪位置；离门口越近，干活的人少跑`,
      onTap: () => {
        picked = picked?.key === sh.key && picked.item === it.id ? null : { key: sh.key, item: it.id };
      },
    });
  }

  // 选中后给能放的空格描边：同层不压别的设备，不越格宽
  const sel = picked?.key === sh.key ? installed.find(it => it.id === picked!.item) : undefined;
  if (sel) {
    const doorL = cols / 2 - 1;
    for (let f = 0; f < sh.storeys; f++) {
      // 按设备宽度整格跳，别把每半格都描成一块虚线，剖面上会糊成一片
      for (let c = 0; c + (sel.w ?? 1) <= cols; c += Math.max(1, sel.w ?? 1)) {
        // 自己现在待的那一格不画：点它只会原地重排，白吃一次返工
        if (sel.f === f && sel.c === c) continue;
        // 门口/楼梯两格留通道，不画落点
        if (c < doorL + 2 && doorL < c + (sel.w ?? 1)) continue;
        const clash = installed.some(o => o.id !== sel.id && o.f === f && c < (o.c ?? 0) + (o.w ?? 1) && (o.c ?? 0) < c + (sel.w ?? 1));
        if (clash) continue;
        const cell = { x: x + c * cw + 1, y: floorY(base, f + 1, fh) + 3, w: (sel.w ?? 1) * cw - 2, h: fh - 6 };
        ctx.setLineDash([2, 2]);
        ctx.strokeStyle = 'rgba(242, 173, 64, 0.55)';
        ctx.lineWidth = 1;
        ctx.strokeRect(cell.x + 0.5, cell.y + 0.5, cell.w - 1, cell.h - 1);
        ctx.setLineDash([]);
        ui.hit(`bs.cell.${f}.${c}`, cell, {
          hint: `把${sel.name}放这里`,
          onTap: () => {
            const res = br.command({ type: 'building.layout', b, idx, item: sel.id, f, c });
            if (!res.ok) ui.toast(res.why, 'warn');
            else picked = null;
          },
        });
      }
    }
  }

  // 门与台阶
  const dw = 16;
  ctx.strokeStyle = 'rgba(232, 222, 200, 0.4)';
  ctx.beginPath();
  ctx.moveTo(doorX - dw / 2, base);
  ctx.lineTo(doorX - dw / 2, base - 12);
  ctx.quadraticCurveTo(doorX, base - 21, doorX + dw / 2, base - 12);
  ctx.lineTo(doorX + dw / 2, base);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(doorX - dw / 2 - 4, base + 2);
  ctx.lineTo(doorX + dw / 2 + 4, base + 2);
  ctx.stroke();

  // 人：在门口与设备之间走；上层先沿门口上楼再横向走，位置只作表现
  let person = 0;
  for (const sl of sh.org?.slots ?? []) {
    for (let k = 0; k < sl.on; k++) {
      const dev = installed.length ? installed[person % installed.length] : undefined;
      const tx = dev ? x + ((dev.c ?? 0) + (dev.w ?? 1) / 2) * cw : doorX;
      const ty = floorY(base, (dev?.f ?? 0) + 1, fh) + 11;
      const phase = (ui.time * 0.35 + person * 0.17) % 2;
      const u = phase < 1 ? phase : 2 - phase;
      const px = u < 0.5 ? doorX : doorX + (tx - doorX) * ((u - 0.5) * 2);
      const py = u < 0.5 ? base - 8 + (ty - (base - 8)) * (u * 2) : ty;
      ctx.fillStyle = '#e8dfc8';
      ctx.beginPath();
      ctx.arc(px, py - 4, 1.9, 0, Math.PI * 2);
      ctx.fill();
      ctx.strokeStyle = 'rgba(232, 223, 200, 0.85)';
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      ctx.moveTo(px, py - 2);
      ctx.lineTo(px, py + 3);
      ctx.stroke();
      person++;
    }
  }
  // 空岗：门口一排空心点
  let empty = 0;
  for (const sl of sh.org?.slots ?? []) empty += Math.max(0, sl.cap - sl.on);
  if (empty > 0) {
    let px = doorX - Math.min(empty, 6) * 3;
    for (let i = 0; i < Math.min(empty, 6); i++) {
      ctx.beginPath();
      ctx.arc(px, base - 2, 1.6, 0, Math.PI * 2);
      ctx.strokeStyle = 'rgba(232, 222, 200, 0.3)';
      ctx.stroke();
      px += 6;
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

  return sel ? sel.name : null;
}

/** 动线一行：系数、平均路程、返工；选中设备后写"点空格放下" */
export function travelRow(sh: BuildingSheet, pickedName: string | null): string {
  if (pickedName) return `选中 ${pickedName} · 点空格放下`;
  if (sh.travel.rework > 0) return `动线重排中 ${sh.travel.rework.toFixed(1)} 时 · 产出折减`;
  if (sh.travel.base <= 0.01) return '还没装设备';
  return `动线 ${sh.travel.factor.toFixed(2)}× · 平均 ${sh.travel.avg.toFixed(1)} 格 · 点设备可挪`;
}
