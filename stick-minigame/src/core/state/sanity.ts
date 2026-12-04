/* 结构自检——引用悬空、库存为负、进度越界；测试与开发期每拍抽查用，返回问题描述，空数组即健康。
   从存档模块分出：读档对齐与事后体检是两件事，体检也只读状态。 */

import { ITEM_IDS } from '../catalog/items';
import { ORGS, ORG_TPL_IDS } from '../catalog/orgs';
import { ATTR_KEYS, type GameState } from './types';
import { streetUsed } from '../street';

/** 结构自检：引用悬空、库存为负、进度越界——测试与开发期每拍抽查用。返回问题描述，空数组即健康 */
export function sanityCheck(s: GameState): string[] {
  const bad: string[] = [];
  for (const p of Object.values(s.people)) {
    if (p.org !== 0) {
      const org = s.orgs[p.org];
      const slot = org?.slots[p.slot];
      if (!org) bad.push(`person ${p.id} → missing org ${p.org}`);
      else if (!slot) bad.push(`person ${p.id} → missing slot ${p.slot} in org ${p.org}`);
      else if (!slot.persons.includes(p.id)) bad.push(`person ${p.id} not listed in ${p.org}/${p.slot}`);
    } else if (p.slot !== '') {
      bad.push(`person ${p.id} idle but slot=${p.slot}`);
    }
    if (typeof p.idleT !== 'number' || p.idleT < 0) bad.push(`person ${p.id} idleT=${p.idleT}`);
    if (typeof p.injured !== 'number' || p.injured < 0) bad.push(`person ${p.id} injured=${p.injured}`);
    for (const k of ATTR_KEYS) {
      if (!(p.attr[k] >= 1 && p.attr[k] <= 10)) bad.push(`person ${p.id} attr ${k}=${p.attr[k]}`);
    }
  }
  for (const org of Object.values(s.orgs)) {
    for (const [sid, slot] of Object.entries(org.slots)) {
      for (const pid of slot.persons) {
        const p = s.people[pid];
        if (!p) bad.push(`org ${org.id} slot ${sid} → missing person ${pid}`);
        else if (p.org !== org.id || p.slot !== sid) bad.push(`person ${pid} listed in ${org.id}/${sid} but is at ${p.org}/${p.slot}`);
      }
      if (slot.inst !== 0) {
        const sub = s.orgs[slot.inst];
        if (!sub) bad.push(`org ${org.id} slot ${sid} → missing inst ${slot.inst}`);
        else if (sub.hostOrg !== org.id || sub.hostSlot !== sid) bad.push(`org ${sub.id} inst at ${org.id}/${sid} but host is ${sub.hostOrg}/${sub.hostSlot}`);
      }
    }
    if (!ORG_TPL_IDS.includes(org.tpl)) bad.push(`org ${org.id} has unknown tpl ${org.tpl}`);
    if (org.hostOrg !== 0 && !s.orgs[org.hostOrg]) bad.push(`org ${org.id} → missing host ${org.hostOrg}`);
    if (org.hostOrg !== 0 && !s.orgs[org.hostOrg]?.slots[org.hostSlot]) bad.push(`org ${org.id} → missing host slot ${org.hostSlot}`);
    if (org.bldg) {
      const inst = s.buildings[org.bldg.b]?.[org.bldg.idx];
      if (!inst) bad.push(`org ${org.id} → missing building ${org.bldg.b}[${org.bldg.idx}]`);
      else if (inst.org !== org.id) bad.push(`building ${org.bldg.b}[${org.bldg.idx}].org=${inst.org} but claimed by ${org.id}`);
    }
    for (const w of org.wires ?? []) {
      if (!ITEM_IDS.includes(w.item)) bad.push(`org ${org.id} wire → unknown item ${w.item}`);
      if (!s.orgs[w.from] || w.from === org.id) bad.push(`org ${org.id} wire → bad supplier ${w.from}`);
      if (!(w.keep > 0)) bad.push(`org ${org.id} wire ${w.item} keep=${w.keep}`);
    }
    for (const r of org.rules ?? []) {
      if (!r) continue;
      const w = r.when;
      if (w !== null && w !== 'always') {
        if ((w.kind === 'stock' || w.kind === 'lack') && !ITEM_IDS.includes(w.item)) {
          bad.push(`org ${org.id} rule → unknown item ${w.item}`);
        }
        if (w.kind === 'lack' && !s.orgs[w.org]) bad.push(`org ${org.id} rule → unknown org ${w.org}`);
        if (w.kind === 'vacancy' && !ORGS[org.tpl]?.slots.some(sl => sl.id === w.slot)) {
          bad.push(`org ${org.id} rule → unknown slot ${w.slot}`);
        }
      }
      if (r.act !== null) {
        if (!ORGS[org.tpl]?.steps?.some(st => st.id === r.act!.step)) bad.push(`org ${org.id} rule → unknown step ${r.act.step}`);
        if (r.act.kind === 'quota' && !(r.act.n > 0)) bad.push(`org ${org.id} rule quota=${r.act.n}`);
      }
    }
  }
  for (const [id, n] of Object.entries(s.res)) {
    if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`res ${id}=${n}`);
  }
  for (const [k, n] of Object.entries(s.piles)) {
    if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`pile ${k}=${n}`);
  }
  for (const [k, wips] of Object.entries(s.wip)) {
    if (!s.orgs[Number(k)]) bad.push(`wip of missing org ${k}`);
    for (const [id, n] of Object.entries(wips)) {
      if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`wip ${id}=${n}`);
    }
  }
  for (const [b, list] of Object.entries(s.buildings)) {
    list.forEach((inst, i) => {
      if (inst.storeys < 1) bad.push(`building ${b}[${i}] storeys=${inst.storeys}`);
      for (const [id, n] of Object.entries(inst.out ?? {})) {
        if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`out ${b}[${i}].${id}=${n}`);
      }
      if (inst.org !== 0) {
        const org = s.orgs[inst.org];
        if (!org) bad.push(`building ${b}[${i}] → missing org ${inst.org}`);
        else if (org.bldg?.b !== b || org.bldg.idx !== i) bad.push(`building ${b}[${i}].org=${inst.org} not pointing back`);
      }
    });
  }
  for (const [name, cells] of [['left', s.cityLeft], ['right', s.cityRight], ['sat', s.citySat]] as const) {
    for (const c of cells) {
      if (!s.buildings[c.b]?.[c.idx]) bad.push(`city ${name} → missing building ${c.b}[${c.idx}]`);
    }
  }
  for (const side of ['left', 'right'] as const) {
    if (!(s.street[side] >= streetUsed(s, side))) bad.push(`street ${side} ${s.street[side]} < used ${streetUsed(s, side)}`);
  }
  if (!Number.isFinite(s.hours) || s.hours < 0) bad.push(`hours=${s.hours}`);
  return bad;
}
