/* 战形——据点类型决定的打法。
   营地：阵地前的拒马带，踩进去减速、冲锋失效。
   要塞：城墙挡路挡箭；城门关着，近战只能砸门；墙上守军只有远程和巨人够得着；
         箭塔持续放箭；破门才能进城，墙上没箭的守军这时下墙迎战。
   城镇：房屋挡路挡箭；守军在街口设防，街口被越过就且战且退到下一道，最后退守指挥所；
         攻方占住指挥所而守方无人时开始占领，守满时限即胜。 */

import { KNOBS } from './catalog';
import { anchorGoalFor } from './command';
import { endBattle } from './end';
import { addFx } from './fx';
import { isArcher, isHere } from './query';
import { towerShoot } from './ranged';
import { clamp } from '../util/math';
import type { BattleState, Obstacle } from './types';

export function updateForms(s: BattleState): void {
  const gate = s.obstacles.find(o => o.kind === 'gate');
  if (gate && !gate.broken && gate.hp <= 0) breakGate(s, gate);
  const tower = s.obstacles.find(o => o.kind === 'tower');
  if (tower && s.t >= s.towerAt) {
    s.towerAt = s.t + KNOBS.fortress.towerEvery;
    towerShoot(s, tower);
  }
  if (s.form === 'town') {
    updateFallback(s);
    updateCapture(s);
  }
}

function breakGate(s: BattleState, gate: Obstacle): void {
  gate.broken = true;
  gate.hp = 0;
  addFx(s, 'break', gate.x, gate.y + gate.h / 2, 1.5, { text: '城门破了' });
  s.log.push({ t: s.t, kind: 'gate', text: '城门被砸开' });
  // 墙上没箭的守军下墙，退到门里迎战
  for (const u of s.units) {
    if (u.side !== 1 || !u.onWall || isArcher(u)) continue;
    u.onWall = false;
    u.z = 0;
    u.x = KNOBS.fortress.wallX + 1.0 + (u.id % 3) * 0.5;
    u.y = clamp(u.y, 2.4, 3.8);
  }
  // 攻方不再堵在门前，转去压城里
  for (const q of s.sides[0].squads) s.squads[q].anchorGoal = anchorGoalFor(s, s.squads[q]);
}

/** 城镇：街口被越过就退守下一道，最后退守指挥所 */
function updateFallback(s: BattleState): void {
  const lines = KNOBS.town.fallbackX;
  if (s.fallback >= lines.length) return;
  const line = lines[s.fallback];
  let past = 0;
  for (const u of s.units) {
    if (u.side === 0 && isHere(u) && u.state !== 'enter' && u.x > line + 1.5) past++;
  }
  // 守这道街口的班折了四成人，就算还没被越过也该往后退了
  const battered = s.sides[1].squads.some(id => {
    const q = s.squads[id];
    return q.state !== 'gone' && q.state !== 'routed' && q.anchorX >= line - 1 && q.deaths >= q.initial * 0.4;
  });
  if (past < 2 && !battered) return;
  s.fallback += 1;
  const last = s.fallback >= lines.length;
  const next = last ? KNOBS.town.postX : lines[s.fallback];
  const where = last ? '指挥所' : '下一道街口';
  for (const id of s.sides[1].squads) {
    const q = s.squads[id];
    if (q.state === 'gone' || q.state === 'routed') continue;
    q.order = 'hold';
    q.anchorGoal = next;
  }
  addFx(s, 'order', next, s.depth / 2, 1.4, { side: 1, text: '退守' });
  s.log.push({ t: s.t, kind: 'fallback', side: 1, text: `守军退守${where}` });
}

/** 城镇：攻方占住指挥所且守方无人，占领进度上涨；守方有人或攻方撤了就回落 */
function updateCapture(s: BattleState): void {
  const post = s.obstacles.find(o => o.kind === 'post');
  if (!post) return;
  let atk = 0;
  let def = 0;
  for (const u of s.units) {
    if (!isHere(u) || u.state === 'enter') continue;
    if (Math.hypot(u.x - post.x, u.y - post.y) > post.r) continue;
    if (u.side === 0) atk++;
    else def++;
  }
  if (atk > 0 && def === 0) {
    s.capture += s.dt;
    if (s.capture >= KNOBS.town.hold) {
      s.log.push({ t: s.t, kind: 'capture', side: 0, text: '攻方占领了指挥所' });
      endBattle(s, 0, 'capture');
    }
  } else {
    s.capture = Math.max(0, s.capture - 2 * s.dt);
  }
}
