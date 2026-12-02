/* 号令——指挥官的意图靠腿传到各班：传令兵从指挥官一带跑向班长，距离越远到得越晚；
   传令兵被杀号令就到不了，指挥官会再派；指挥官阵亡则传令变慢、再派更迟。
   班的锚点按号令移动。敌将与玩家走同一套机制——战争对称。
   意图粘性：指挥层 5~10 秒级才换令，最短保持期内只响应撤退这类事件，不做周期重判。 */

import { KNOBS, ORDER_NAMES, WEAPONS, type OrderId, type Personality } from './catalog';
import { squadCenter } from './ai';
import { addFx } from './fx';
import { rally } from './morale';
import { archerFrontX, archersAlive, casualtyRate, commanderAlive, dirOf, frontX, gap, gateOf, homeX, isAlive, strength } from './query';
import { clamp } from '../util/math';
import type { BattleState, Side, Squad, Unit } from './types';

/** 各性格的兵力比门槛：攻方过了 atk 就压上、过了 charge 就冲锋；守方要过了 counter 才出阵反击；
    伤亡率到了 retreat 就撤 */
const THRESH: Record<Personality, { charge: number; atk: number; counter: number; retreat: number }> = {
  aggressive: { charge: 1.3, atk: 0.5, counter: 1.15, retreat: 0.65 },
  balanced: { charge: 1.8, atk: 0.7, counter: 1.4, retreat: 0.5 },
  cautious: { charge: 2.6, atk: 1.0, counter: 2.0, retreat: 0.35 },
};

/** 下号令：squadId＝-1 为全军；集结溃兵只发给溃逃中的班，常规号令不发给他们 */
export function issueOrder(s: BattleState, side: Side, order: OrderId, squadId = -1): boolean {
  const st = s.sides[side];
  if (s.over) return false;
  const all = squadId >= 0 ? [squadId] : [...st.squads];
  const targets = all.filter(id => (s.squads[id].state === 'routed') === (order === 'rally') && s.squads[id].state !== 'gone');
  if (!targets.length) return false;
  // 同一个班排队中的旧号令让位
  st.queue = st.queue.filter(item => !targets.includes(item.squad));
  for (const q of targets) st.queue.push({ squad: q, order });
  if (order !== 'rally') {
    st.order = order;
    st.lastOrderAt = s.t;
  }
  const c = st.commander >= 0 ? s.units[st.commander] : undefined;
  if (c) addFx(s, 'order', c.x, c.y, 1.6, { side, text: ORDER_NAMES[order] });
  return true;
}

/** 号令之下班的锚点该去哪：坚守原地不动；撤退回自家边缘；进攻压向敌方战线，门没破先到门前 */
export function anchorGoalFor(s: BattleState, q: Squad): number {
  const dir = dirOf(q.side);
  if (q.order === 'hold') return q.anchorX;
  if (q.order === 'retreat') return homeX(s, q.side) + dir * 1.8;
  const gate = gateOf(s);
  if (gate && !gate.broken && q.side === 0) return gate.x - 1.6;
  const front = frontX(s, (q.side === 0 ? 1 : 0) as Side);
  return clamp(front - dir * (q.order === 'charge' ? 1.2 : 2.2), 1, s.length - 1);
}

/** 号令送达：班换令，锚点改向 */
export function setSquadOrder(s: BattleState, q: Squad, order: OrderId): void {
  q.order = order;
  q.orderAt = s.t;
  q.anchorGoal = anchorGoalFor(s, q);
  const c = squadCenter(s, q.id);
  addFx(s, 'order', c.x, c.y, 1.4, { side: q.side, text: ORDER_NAMES[order] });
  s.log.push({ t: s.t, kind: 'order', side: q.side, text: `${q.name}收到号令：${ORDER_NAMES[order]}` });
}

/** 身边两步内有几个敌人——挑传令兵时用来找缠斗最松的人 */
function foesNear(s: BattleState, u: Unit): number {
  let n = 0;
  for (const e of s.units) {
    if (e.side !== u.side && isAlive(e) && gap(u, e) < 2) n++;
  }
  return n;
}

/** 挑传令兵：先找离指挥官最近的闲着的兵（班长得带班，不派）；都在打就抽缠斗最松的那个 */
function pickRunner(s: BattleState, side: Side): Unit | undefined {
  const st = s.sides[side];
  const c = st.commander >= 0 ? s.units[st.commander] : undefined;
  const cx = c ? c.x : homeX(s, side);
  const cy = c ? c.y : s.depth / 2;
  const usable = (u: Unit): boolean =>
    u.side === side && isAlive(u) && u.squad >= 0 && u.role !== 'commander' && u.task === null && !u.onWall &&
    u.state !== 'routing' && u.state !== 'departed';
  let best: Unit | undefined;
  let bestScore = Infinity;
  for (const u of s.units) {
    if (!usable(u) || (u.state !== 'ready' && u.state !== 'retreating' && u.state !== 'enter')) continue;
    if (u.role === 'leader' && s.squads[u.squad].state === 'fighting') continue;
    const score = Math.abs(u.x - cx) + Math.abs(u.y - cy);
    if (score < bestScore) {
      bestScore = score;
      best = u;
    }
  }
  if (best) return best;
  for (const u of s.units) {
    if (!usable(u) || u.state !== 'fight' || u.role !== 'soldier') continue;
    const score = foesNear(s, u) * 10 + Math.abs(u.x - cx);
    if (score < bestScore) {
      bestScore = score;
      best = u;
    }
  }
  return best;
}

/** 传令兵到了班的跟前没有：离班长、或者班里任何一个人够近都算——号令是到了队里喊出去的。
    只认班长的话，人挤人的最小间距会让传令兵永远差半步，还会把班长一路顶走 */
function reachedSquad(s: BattleState, runner: Unit, squadId: number): boolean {
  const q = s.squads[squadId];
  if (!q) return false;
  for (const id of q.members) {
    const m = s.units[id];
    if (m && m !== runner && isAlive(m) && m.state !== 'departed' && gap(runner, m) <= KNOBS.command.deliverDist) return true;
  }
  return false;
}

/** 号令系统跑一拍：在途的传令兵、被杀的补派、新派的出发 */
export function runCommand(s: BattleState, side: Side): void {
  const st = s.sides[side];
  const k = KNOBS.command;
  for (let i = st.messengers.length - 1; i >= 0; i--) {
    const m = st.messengers[i];
    const u = s.units[m.unit];
    const q = s.squads[m.squad];
    // 传令兵被杀或半路丢了任务：号令放回队尾，等着再派
    if (!u || !isAlive(u) || u.task === null) {
      st.messengers.splice(i, 1);
      if (q && q.state !== 'gone') st.queue.push({ squad: m.squad, order: m.order });
      continue;
    }
    // 溃逃的班听不进常规号令；已经不溃逃的班不必再集结
    if (!q || (q.state === 'routed') !== (m.order === 'rally')) {
      u.task = null;
      u.state = 'ready';
      st.messengers.splice(i, 1);
      continue;
    }
    // 离指挥官太远的传令兵先回去领令；已经领了令、到了班跟前才送达
    if (!u.task.viaCommander && reachedSquad(s, u, m.squad)) {
      if (m.order === 'rally') rally(s, q);
      else setSquadOrder(s, q, m.order);
      u.task = null;
      u.state = 'ready';
      st.messengers.splice(i, 1);
    }
  }
  // 再派：同时在途的传令兵有数，两拨之间隔一点时间；指挥官阵亡后派得更迟
  while (st.queue.length && st.messengers.length < k.maxRunners && s.t >= st.nextSendAt) {
    const item = st.queue[0];
    const runner = pickRunner(s, side);
    if (!runner) break;
    st.queue.shift();
    const boss = st.commander >= 0 ? s.units[st.commander] : undefined;
    runner.task = { squad: item.squad, order: item.order, viaCommander: boss !== undefined && isAlive(boss) && gap(runner, boss) > 1.5 };
    runner.state = 'runner';
    runner.target = -1;
    runner.atk.phase = 0;
    st.messengers.push({ unit: runner.id, squad: item.squad, order: item.order, sentAt: s.t });
    const slow = commanderAlive(s, side) ? 1 : k.noCommanderSend / k.resend;
    st.nextSendAt = s.t + k.resend * 0.5 * slow;
  }
}

/** 班锚点按号令走：步行的速度，不瞬移 */
export function updateAnchors(s: BattleState): void {
  const step = KNOBS.walk * 0.9 * s.dt;
  for (const q of s.squads) {
    if (q.state === 'routed' || q.state === 'gone' || s.t < q.startAt) continue;
    const d = q.anchorGoal - q.anchorX;
    if (Math.abs(d) <= step) q.anchorX = q.anchorGoal;
    else q.anchorX += Math.sign(d) * step;
  }
}

/** 敌将：按兵力对比与个人性格下号令，撤仗只看伤亡率与战损比 */
export function thinkAI(s: BattleState, side: Side): void {
  const st = s.sides[side];
  if (!s.auto[side] || s.t < st.nextThink) return;
  st.nextThink = s.t + KNOBS.ai.think;
  // 有溃逃的班且还拉得回来：隔一阵派人去集结
  const fleeing = st.squads.some(id => s.squads[id].state === 'routed' && !s.squads[id].rallied);
  if (fleeing && s.t - st.lastRallyAt > 4) {
    st.lastRallyAt = s.t;
    issueOrder(s, side, 'rally');
  }
  const th = THRESH[st.personality];
  const other = (1 - side) as Side;
  const ratio = strength(s, side) / Math.max(0.01, strength(s, other));
  // 守方：占了明显上风才出阵，否则守；攻方：来就是要打的，势均力敌也压上——
  // 攻方不选坚守，否则两边都守着不动，仗就僵到超时
  let want: OrderId;
  if (side === 0) want = ratio >= th.charge ? 'charge' : 'attack';
  else want = ratio >= th.charge ? 'charge' : ratio >= th.counter ? 'attack' : 'hold';
  if (casualtyRate(s, side) >= th.retreat) want = 'retreat';
  // 门没破，或者得守着指挥所：守方不出城冲锋
  const gate = gateOf(s);
  const shutIn = (gate && !gate.broken) || s.form === 'town';
  if (want === 'charge' && side === 1 && shutIn) want = 'hold';
  // 挨着箭又射不回去（对面还有箭的弓手比自己多）：守着就是活靶子，压上去贴身。
  // 一经触发就保持到仗打完——不然压上去、粘性期一到又守回去、再挨箭再压上去，号令来回翻。
  // 关在城里、守着指挥所的除外——出不去，只能忍
  if (st.arrowHits > 0 && archersAlive(s, other) > archersAlive(s, side)) st.pinned = true;
  else if (archersAlive(s, side) >= archersAlive(s, other)) st.pinned = false;
  st.arrowHits = 0;
  const pressed = st.pinned && want === 'hold' && !shutIn;
  if (pressed) want = 'attack';
  // 攻方箭多、对面没什么弓：不急着贴上去——弓手进了射程就站定对射，逼守军出阵（守着挨箭的一方坐不住）。
  // 对面关在城里、守着指挥所的除外：射不下来，还得去破门
  const mine = archersAlive(s, side);
  if (side === 0 && want === 'attack' && !shutIn && mine >= KNOBS.ai.outshoot.min && mine >= archersAlive(s, other) * KNOBS.ai.outshoot.ratio &&
      Math.abs(frontX(s, other) - archerFrontX(s, side)) <= WEAPONS.bow.ranged!.range * KNOBS.bow.stand) {
    want = 'hold';
  }
  // 已经是现行号令就不重下：送没送到是传令系统的事（传令兵被杀会再派）
  if (want === st.order) return;
  // 意图粘性：最短保持期内只响应撤退，和被箭压出来
  if (want !== 'retreat' && !pressed && s.t - st.lastOrderAt < KNOBS.ai.minHold) return;
  issueOrder(s, side, want);
}
