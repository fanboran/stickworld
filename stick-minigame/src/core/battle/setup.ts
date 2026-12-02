/* 开战场——把双方的编制与装备摆成一座战场：单位、班、指挥官、战形障碍、列阵与分批入场。
   守方按据点类型列阵（已经就位）；攻方从战场边缘分批开进，战线是长出来的。 */

import { u01 } from '../util/hash';
import { clamp } from '../util/math';
import { anchorGoalFor } from './command';
import { ARMORS, BODY, KNOBS, SHIELD, type WeaponId } from './catalog';
import {
  type BattleSpec, type BattleState, type FighterSpec, type Obstacle, type Side, type SideSpec, type Squad, type Unit,
} from './types';

function newSide(index: Side): BattleState['sides'][Side] {
  return {
    index,
    squads: [],
    commander: -1,
    commanderDead: false,
    personality: 'balanced',
    order: index === 0 ? 'attack' : 'hold',
    queue: [],
    messengers: [],
    nextSendAt: 0,
    lastOrderAt: 0,
    lastRallyAt: 0,
    nextThink: KNOBS.ai.think,
    kills: 0,
    arrowsShot: 0,
    arrowHits: 0,
    pinned: false,
  };
}

/** 兵器是装备出来的：巨人抡木桩；发了什么拿什么；动员兵没发兵器拿农具；其余徒手 */
export function weaponOf(spec: FighterSpec): WeaponId {
  if (spec.giant) return 'giant_club';
  const w = spec.gear?.weapon;
  if (w === 'sword' || w === 'spear' || w === 'bow') return w;
  return spec.militia ? 'tool' : 'fist';
}

function makeUnit(id: number, spec: FighterSpec, side: Side, squad: number, role: Unit['role'], seed: number): Unit {
  const giant = spec.giant === true;
  const gear = spec.gear;
  const weapon = weaponOf(spec);
  const hpMax = Math.round((BODY.hpBase + BODY.hpPerStr * spec.attr.str) * (giant ? BODY.giantScale : 1));
  const armor = gear?.armor === 'padded_armor' || gear?.armor === 'lamellar' ? gear.armor : null;
  const phase = u01(seed, id, 7);
  return {
    id,
    pid: spec.pid,
    side,
    squad,
    name: spec.name,
    role,
    attr: { ...spec.attr },
    weapon,
    ammo: Math.max(0, Math.floor(gear?.ammo ?? 0)),
    shield: gear?.shield === true,
    shieldHp: SHIELD.hp,
    armor,
    armorHp: armor ? ARMORS[armor].durability : 0,
    helm: gear?.helm === true,
    giant,
    x: 0,
    y: 0,
    z: 0,
    vx: 0,
    vy: 0,
    facing: side === 0 ? 1 : -1,
    hp: Math.round(hpMax * clamp(spec.hpRatio ?? 1, 0.05, 1)),
    hpMax,
    state: 'ready',
    target: -1,
    atk: { phase: 0, t: 0 },
    cooldown: phase * 0.3,
    stun: 0,
    stunImmune: 0,
    charge: false,
    braced: 0,
    thrust: 0,
    slotX: 0,
    slotY: 0,
    phase,
    thinkAt: phase * KNOBS.think,
    reactAt: 0,
    task: null,
    goalX: 0,
    goalY: 0,
    run: false,
    order: side === 0 ? 'attack' : 'hold',
    orderSeenAt: 0,
    onWall: false,
    backUntil: 0,
    enterAt: 0,
    kills: 0,
    damage: 0,
    speedNow: 0,
  };
}

/** 班方阵的槽位：兵四人一排、从第一排向后排开；班长在第二排正中，夹在两个兵之间——
    开进时第一个撞进敌阵的不该是班长（dir＝本方开进方向，后排在其反方向） */
function slotOf(ordinal: number, dir: 1 | -1): [number, number] {
  if (ordinal === 0) return [-dir, 0];
  const k = ordinal - 1;
  return [-Math.floor(k / 4) * dir, ((k % 4) - 1.5) * 1.0];
}

/** 守方阵线 x：按战形定（要塞守在城内、城镇守在第一道街口） */
function defenseLine(form: BattleSpec['form']): number {
  if (form === 'camp') return KNOBS.deploy.defenderX + 1;
  if (form === 'fortress') return KNOBS.fortress.wallX + 4.5;
  if (form === 'town') return KNOBS.town.fallbackX[0];
  return KNOBS.deploy.defenderX;
}

function buildSide(s: BattleState, spec: SideSpec, side: Side): void {
  const st = s.sides[side];
  st.personality = spec.personality ?? 'balanced';
  st.order = spec.defaultOrder ?? (side === 0 ? 'attack' : 'hold');
  const dir = side === 0 ? 1 : -1;
  const n = spec.squads.length;
  spec.squads.forEach((sq, k) => {
    const squadId = s.squads.length;
    const startAt = side === 0 ? KNOBS.entry.first + k * KNOBS.entry.squadGap : 0;
    const anchorX = side === 0 ? KNOBS.deploy.start : defenseLine(s.form);
    const anchorY = clamp(s.depth / 2 + (k - (n - 1) / 2) * 1.3, 1.3, s.depth - 1.3);
    const squad: Squad = {
      id: squadId,
      side,
      name: sq.name ?? `第${k + 1}班`,
      members: [],
      leader: -1,
      initial: sq.members.length,
      deaths: 0,
      morale: 100,
      shock: 0,
      state: 'fighting',
      order: st.order,
      anchorX,
      anchorGoal: anchorX,
      anchorY,
      rallied: false,
      orderAt: 0,
      startAt,
    };
    s.squads.push(squad);
    st.squads.push(squadId);
    sq.members.forEach((m, i) => {
      const id = s.units.length;
      const isLeader = i === sq.leader;
      // 班长站前中（0 号槽），其余人顺次填后面的槽——班长前面的人序号往后挪一位，不能和他重叠
      const ordinal = i === sq.leader ? 0 : i < sq.leader ? i + 1 : i;
      const u = makeUnit(id, m, side, squadId, isLeader ? 'leader' : 'soldier', s.seed);
      const [slotX, slotY] = slotOf(ordinal, dir);
      u.slotX = slotX;
      u.slotY = slotY;
      u.y = clamp(anchorY + slotY, 0.4, s.depth - 0.4);
      u.x = anchorX + slotX;
      if (side === 0) {
        // 攻方成建制开进：全班在开拔线上按槽位列队，到点一起拔营（前排先动、第二排跟上、班长随第二排），
        // 锚点带着队形压向敌阵，进了接敌距离才散开找目标——不是一个一个往敌阵里添
        const entry = ordinal === 0 ? 4 : ordinal - 1;
        u.state = 'enter';
        u.enterAt = startAt + entry * KNOBS.entry.memberGap;
      } else {
        u.state = 'ready';
      }
      squad.members.push(id);
      if (isLeader) squad.leader = id;
      s.units.push(u);
    });
  });
  // 指挥官：自带的是专职指挥官；没有就由指挥最高的班长兼任。指挥官后方留守，slotX 记他的位置
  if (spec.commander) {
    const id = s.units.length;
    const u = makeUnit(id, spec.commander, side, -1, 'commander', s.seed);
    u.slotX = side === 0 ? KNOBS.deploy.attackerX - 4 : s.form === 'fortress' ? KNOBS.fortress.wallX + 7 : s.form === 'town' ? KNOBS.town.postX + 1.6 : KNOBS.deploy.defenderX + KNOBS.command.post;
    u.x = side === 0 ? KNOBS.deploy.start - 3 : u.slotX;
    u.y = s.depth / 2;
    if (side === 0) {
      u.state = 'enter';
      u.enterAt = 0.2;
    }
    s.units.push(u);
    st.commander = id;
  } else {
    let best = -1;
    let bestCmd = -1;
    for (const q of st.squads) {
      const u = s.units[s.squads[q].leader];
      if (u && u.attr.cmd > bestCmd) {
        bestCmd = u.attr.cmd;
        best = u.id;
      }
    }
    st.commander = best;
  }
}

function addObstacle(s: BattleState, o: Pick<Obstacle, 'kind' | 'x' | 'y' | 'w' | 'h' | 'tall'> & Partial<Obstacle>): void {
  s.obstacles.push({ hp: 0, hpMax: 0, broken: false, r: 0, ...o });
}

function buildObstacles(s: BattleState): void {
  const D = s.depth;
  const f = KNOBS.fortress;
  if (s.form === 'camp') {
    // 拒马：三段，留在守方阵前三步——近战从口子过，踩进去减速
    const x = KNOBS.deploy.defenderX - 3;
    for (const [y, h] of [[0.3, 1.4], [2.3, 1.4], [4.3, 1.4]] as const) {
      addObstacle(s, { kind: 'chevaux', x, y, w: 1.2, h, tall: 1.0 });
    }
  } else if (s.form === 'fortress') {
    const x = f.wallX - 0.3;
    addObstacle(s, { kind: 'wall', x, y: 0, w: 0.6, h: 2.1, tall: f.wallH });
    addObstacle(s, { kind: 'wall', x, y: 3.9, w: 0.6, h: D - 3.9, tall: f.wallH });
    addObstacle(s, { kind: 'gate', x, y: 2.1, w: 0.6, h: 1.8, tall: f.wallH, hp: f.gateHp, hpMax: f.gateHp });
    addObstacle(s, { kind: 'tower', x: f.wallX - 0.5, y: 0.5, w: 1, h: 1, tall: f.wallH + 1.2 });
  } else if (s.form === 'town') {
    // 房屋是掩体：挡路也挡箭；街口设在房屋之间
    const houses: [number, number, number, number][] = [
      [16, 0, 5, 1.9], [16, 4.3, 5, 1.7],
      [33, 0, 5, 1.7], [33, 4.2, 5, 1.8],
      [46, 0, 4, 2.2], [46, 4.3, 4, 1.7],
    ];
    for (const [hx, hy, hw, hh] of houses) addObstacle(s, { kind: 'house', x: hx, y: hy, w: hw, h: hh, tall: 2.4 });
    addObstacle(s, { kind: 'post', x: KNOBS.town.postX, y: D / 2, w: 0, h: 0, tall: 0, r: KNOBS.town.postR });
  }
}

/** 要塞：弓手上墙（近战够不着），其余守在城门后的院子里 */
function deployFortress(s: BattleState): void {
  const wallY = [0.9, 5.1, 1.6, 4.4, 1.2, 4.8, 0.6, 5.4];
  let k = 0;
  for (const q of s.sides[1].squads) {
    const squad = s.squads[q];
    let rank = 0;
    for (const id of squad.members) {
      const u = s.units[id];
      const archer = u.weapon === 'bow' && u.ammo > 0 && k < wallY.length;
      if (archer) {
        u.onWall = true;
        u.x = KNOBS.fortress.wallX;
        u.y = wallY[k++];
        u.z = KNOBS.fortress.wallH;
        u.slotX = 0;
        u.slotY = 0;
      } else {
        u.slotX = -(rank % 2) * 0.9;
        u.slotY = (Math.floor(rank / 2) - 1) * 1.1;
        u.x = squad.anchorX + u.slotX;
        u.y = clamp(3 + u.slotY, 2.6, 3.4);
        rank++;
      }
    }
    squad.anchorY = 3;
  }
}

export function createBattle(spec: BattleSpec): BattleState {
  const { length, depth } = KNOBS;
  const s: BattleState = {
    seed: spec.seed,
    form: spec.form,
    t: 0,
    tick: 0,
    dt: KNOBS.dt,
    length,
    depth,
    timeLimit: spec.timeLimit ?? KNOBS.timeLimit,
    units: [],
    squads: [],
    sides: [newSide(0), newSide(1)],
    arrows: [],
    obstacles: [],
    fx: [],
    fxSeq: 0,
    log: [],
    controlled: -1,
    input: { dx: 0, dy: 0 },
    auto: spec.auto ? [spec.auto[0], spec.auto[1]] : [false, true],
    capture: 0,
    fallback: 0,
    towerAt: 0,
    over: null,
    nextArrow: 1,
  };
  buildSide(s, spec.attacker, 0);
  buildSide(s, spec.defender, 1);
  buildObstacles(s);
  if (spec.form === 'fortress') deployFortress(s);
  // 初始号令已经生效：各班的锚点该去哪现在就定下来（之后只在号令送达时改）
  for (const q of s.squads) q.anchorGoal = anchorGoalFor(s, q);
  // 开局的目标点就是脚下：每个人第一次决策（错开的，最迟 0.25 秒后）之前不走动——
  // 不然会朝着原点先迈一步再折回，站定计时也被搅了
  for (const u of s.units) {
    u.goalX = u.x;
    u.goalY = u.y;
  }
  const formName = { field: '野战', camp: '营地', fortress: '要塞', town: '城镇' }[spec.form];
  s.log.push({
    t: 0,
    kind: 'start',
    text: `开战：${spec.attacker.squads.length} 个班进攻，${spec.defender.squads.length} 个班守${formName}`,
  });
  return s;
}
