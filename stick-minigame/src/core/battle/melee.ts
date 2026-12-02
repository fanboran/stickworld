/* 近战——成对锁定的决斗：前摇 → 命中帧 → 收招；出手间隔是攻速的权威（动画被冷却截断是表现层的事）。
   命中结算只走物理因果：盾挡正面、甲吸伤害、盔降爆头、击退、硬直与其后的免疫窗。 */

import { ARMORS, CRIT, KNOBS, SHIELD, WEAPONS, type WeaponDef } from './catalog';
import { addFx } from './fx';
import { blockerAt, gap, gateOf, inReach, isAlive } from './query';
import { range01, u01 } from '../util/hash';
import { onDeath } from './morale';
import { GATE, type BattleState, type Side, type Unit } from './types';

/** 打击的来源：一名单位，或箭塔（没有单位可记功） */
export type Striker = { kind: 'unit'; unit: Unit } | { kind: 'tower'; side: Side; x: number };

const strikerId = (src: Striker): number => (src.kind === 'unit' ? src.unit.id : 9999);
const strikerSide = (src: Striker): Side => (src.kind === 'unit' ? src.unit.side : src.side);

/** 伤害的力量折算（均值 5 为基准 1.0） */
export const dmgOf = (u: Unit): number =>
  WEAPONS[u.weapon].dmg * (KNOBS.dmgStr.base + KNOBS.dmgStr.per * u.attr.str);

/** 动摇的班出手迟疑（只拖收招，不改伤害） */
export function hesitation(s: BattleState, u: Unit): number {
  return u.squad >= 0 && s.squads[u.squad].state === 'wavering' ? KNOBS.morale.hesitation : 1;
}

/** 近战单位的出手循环（弓手另有一套，见 ranged） */
export function updateMelee(s: BattleState, u: Unit): void {
  if (!isAlive(u)) return;
  if (u.state === 'runner' || u.state === 'routing' || u.state === 'departed') {
    u.atk.phase = 0;
    return;
  }
  const w = WEAPONS[u.weapon];
  // 硬直只拖住刚起手的刀，不清零——前摇过半收不住手，所以同时起手的两人同时命中，
  // 均势决斗不会被先出一拍的人锁死；真正被打断的只有爆头重击（见 applyHit）
  if (u.stun > 0 && u.atk.t < w.hitAt * KNOBS.commit) return;
  if (u.atk.phase === 0) {
    if (u.cooldown > 0) {
      u.cooldown -= s.dt;
      return;
    }
    if (u.target === GATE) {
      const g = gateOf(s);
      if (!g || g.broken || Math.abs(u.x - g.x) > w.reach + 0.2) {
        u.target = -1;
        return;
      }
    } else {
      const e = s.units[u.target];
      if (!e || !isAlive(e) || !inReach(u, e)) return;
    }
    // 跑动中不起手：先站定再挥——迎面跑上来的人与原地列阵的人同时出刀
    if (u.speedNow > 1.0) return;
    // 端平的长矛：站定了的人不用抡，冲进矛尖的人自己撞上来——出手即到，力道随对方的速度
    const foe = s.units[u.target];
    if (u.weapon === 'spear' && foe && u.braced >= KNOBS.spear.braceTime && foe.speedNow > KNOBS.spear.braceSpeed) {
      u.thrust = foe.speedNow;
      u.atk = { phase: 1, t: w.hitAt - KNOBS.spear.thrustTime };
      return;
    }
    u.atk = { phase: 1, t: 0 };
    return;
  }
  u.atk.t += s.dt;
  if (u.atk.phase === 1) {
    // 命中帧＝伤害时点
    if (u.atk.t >= w.hitAt) {
      strike(s, u, w);
      u.atk.phase = 2;
      u.atk.t = 0;
    }
  } else if (u.atk.t >= (w.cooldown - w.hitAt) * hesitation(s, u)) {
    u.atk.phase = 0;
  }
}

function strike(s: BattleState, u: Unit, w: WeaponDef): void {
  const dmg = dmgOf(u) * range01(s.seed, s.tick, u.id * 31 + 5, KNOBS.variance[0], KNOBS.variance[1]);
  if (u.target === GATE) {
    const g = gateOf(s);
    if (!g || g.broken) return;
    g.hp -= dmg * w.gateMult;
    addFx(s, 'hit', g.x, u.y, 1.0, { side: u.side, text: String(Math.round(dmg * w.gateMult)) });
    return;
  }
  const e = s.units[u.target];
  const charging = u.charge;
  const thrust = u.thrust;
  u.charge = false;
  u.thrust = 0;
  // 命中帧到了人却走开了：这一击落空（收招照走）
  if (!e || !isAlive(e) || !inReach(u, e)) return;
  const stabbed = thrust > 0;
  const power = stabbed ? 1 + KNOBS.spear.thrustPer * (thrust / KNOBS.walk) ** 2 : 1;
  applyHit(s, { kind: 'unit', unit: u }, e, dmg * power, 'melee', w.knock * (stabbed ? 1.8 : 1), w.stun + (stabbed ? 0.2 : 0), u.weapon === 'spear', charging, u.facing);
}

/** 一次打击落到人身上。返回是否真的掉了血（被盾挡下返回否） */
export function applyHit(
  s: BattleState,
  src: Striker,
  b: Unit,
  dmg: number,
  kind: 'melee' | 'arrow',
  knock: number,
  stun: number,
  stopsCharge: boolean,
  charging: boolean,
  pushDir: number,
): boolean {
  // 举盾：面向来敌、没在硬直里、没在前摇——挡下这一击；近战被盾磕得顿一下
  const facingAttacker = -pushDir * b.facing > 0;
  if (b.shield && b.shieldHp > 0 && facingAttacker && b.stun <= 0 && b.atk.phase !== 1) {
    b.shieldHp -= dmg * SHIELD.wearPerDamage;
    b.stun = Math.max(b.stun, 0.08);
    if (kind === 'melee' && src.kind === 'unit') src.unit.stun = Math.max(src.unit.stun, SHIELD.bounceStun);
    addFx(s, 'block', b.x, b.y, b.z + 1.2, { side: b.side, text: '格挡' });
    if (b.shieldHp <= 0) {
      b.shield = false;
      addFx(s, 'break', b.x, b.y, b.z + 1.2, { side: b.side, text: '盾碎' });
    }
    return false;
  }
  // 爆头重击：铁盔把概率压下来
  const crit = u01(s.seed, s.tick, strikerId(src) * 131 + b.id * 17) < (b.helm ? CRIT.helmChance : CRIT.chance);
  let d = dmg * (crit ? CRIT.mult : 1);
  // 护甲：每吸收一次损耗一点
  if (b.armor && b.armorHp > 0) {
    d *= 1 - ARMORS[b.armor].absorb;
    b.armorHp -= 1;
    if (b.armorHp <= 0) addFx(s, 'break', b.x, b.y, b.z + 1.2, { side: b.side, text: '甲破' });
  }
  b.hp -= d;
  if (src.kind === 'unit') src.unit.damage += d;
  if (kind === 'arrow') s.sides[b.side].arrowHits += 1;
  // 挨了打就认得打我的人：手里没目标的转头找他——射程外的弓手也会被还以颜色（指挥官只自卫，不追）
  const from = src.kind === 'unit' ? src.unit : undefined;
  if (
    from && from.side !== b.side && isAlive(from) && from.state !== 'routing' && from.state !== 'departed' && !from.onWall &&
    b.role !== 'commander' && !b.task && (b.target < 0 || b.target === GATE) && gap(b, from) < 9
  ) {
    b.target = from.id;
  }
  // 硬直与免疫窗：窗内的打击照样掉血，但不再定身——多人围殴不会把人永久打停。
  // 普通命中只定身不打断前摇（否则先手一方会把后手的出刀节奏整个打乱，镜像决斗成了先手必胜）；
  // 爆头重击才打断
  if (b.stunImmune <= 0) {
    b.stun = Math.max(b.stun, stun * (crit ? 1.6 : 1));
    b.stunImmune = KNOBS.stunImmune;
    if (crit && b.atk.phase === 1) b.atk.phase = 0;
  }
  // 击退：巨人身沉推不动；被顶进墙里、门里的击退作废
  if (!b.onWall) {
    const nx = b.x + pushDir * ((knock * (charging ? 1.5 : 1)) / (b.giant ? 4 : 1));
    if (blockerAt(s, nx, b.y) === undefined) b.x = nx;
  }
  // 长矛对冲锋中的目标一击止冲
  if (stopsCharge && b.charge) {
    b.charge = false;
    b.stun = Math.max(b.stun, stun + 0.2);
  }
  addFx(s, crit ? 'crit' : 'hit', b.x, b.y, b.z + 1.2, { side: b.side, text: String(Math.round(d)), amount: d });
  if (b.hp <= 0) kill(s, b, src);
  return true;
}

/** 阵亡：永久减员。记功、报事件、班里的账在 onDeath 里结 */
export function kill(s: BattleState, v: Unit, src: Striker): void {
  if (!isAlive(v)) return;
  v.hp = 0;
  v.state = 'dead';
  v.target = -1;
  v.atk.phase = 0;
  v.vx = 0;
  v.vy = 0;
  v.speedNow = 0;
  v.task = null;
  const side = strikerSide(src);
  if (src.kind === 'unit' && side !== v.side) {
    src.unit.kills += 1;
    s.sides[side].kills += 1;
  }
  addFx(s, 'death', v.x, v.y, v.z, { side: v.side });
  if (v.squad >= 0) onDeath(s, v);
  if (v.role === 'commander' || s.sides[v.side].commander === v.id) {
    const st = s.sides[v.side];
    st.commanderDead = true;
    s.log.push({ t: s.t, kind: 'commander_down', side: v.side, text: `${v.name}（指挥官）阵亡` });
    for (const q of st.squads) s.squads[q].shock -= KNOBS.morale.commanderDeath;
  }
}
