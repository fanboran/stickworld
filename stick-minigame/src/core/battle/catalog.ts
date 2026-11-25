/* 战斗目录——兵器与护具的物理量、号令、战形、调优杆。
   口径（小游戏设计文档 §五；正片 02-战斗系统）：效果只走物理因果——这里只有触及距离、出手间隔、
   伤害、击退这类物理量，没有任何"战斗力乘数"。手感参数不受资产数值口径约束。 */

export type WeaponId = 'sword' | 'spear' | 'bow' | 'tool' | 'fist' | 'giant_club';
export type ArmorId = 'padded_armor' | 'lamellar';
/** 全军进攻 / 坚守 / 冲锋 / 撤退 / 集结溃兵 */
export type OrderId = 'attack' | 'hold' | 'charge' | 'retreat' | 'rally';
export type BattleForm = 'field' | 'camp' | 'fortress' | 'town';
export type Personality = 'aggressive' | 'balanced' | 'cautious';

export interface WeaponDef {
  id: WeaponId;
  name: string;
  /** 触及距离：两单位中心点间距（已含身体半径） */
  reach: number;
  /** 出手间隔（秒）——攻速的权威；前摇+收招合计不得超过它 */
  cooldown: number;
  /** 前摇到命中帧的时长（秒） */
  hitAt: number;
  dmg: number;
  /** 击退（火柴人身高 H） */
  knock: number;
  /** 命中造成的硬直（秒） */
  stun: number;
  /** 对城门的伤害倍数 */
  gateMult: number;
  ranged?: { range: number; draw: number; speed: number; dmg: number };
}

export const WEAPONS: Record<WeaponId, WeaponDef> = {
  sword: { id: 'sword', name: '铁剑', reach: 1.0, cooldown: 1.0, hitAt: 0.32, dmg: 22, knock: 0.14, stun: 0.28, gateMult: 1 },
  spear: { id: 'spear', name: '长矛', reach: 1.5, cooldown: 1.9, hitAt: 0.55, dmg: 23, knock: 0.18, stun: 0.28, gateMult: 0.7 },
  // 弓的近战栏只在被贴身、没箭时肉搏用（弓当棍使，很弱）——远程参数见 ranged。
  // 一箭轻于一刀（够不着要害的多）；拉弓加收招是一个射箭周期。数值由 tests/dev/battleSweep 扫掠定
  bow: { id: 'bow', name: '木弓', reach: 0.6, cooldown: 0.9, hitAt: 0.25, dmg: 6, knock: 0.06, stun: 0.18, gateMult: 0.3,
    ranged: { range: 14, draw: 1.9, speed: 15, dmg: 18 } },
  tool: { id: 'tool', name: '农具', reach: 0.75, cooldown: 1.5, hitAt: 0.5, dmg: 12, knock: 0.12, stun: 0.22, gateMult: 0.8 },
  fist: { id: 'fist', name: '徒手', reach: 0.6, cooldown: 0.9, hitAt: 0.25, dmg: 6, knock: 0.06, stun: 0.18, gateMult: 0.3 },
  giant_club: { id: 'giant_club', name: '木桩', reach: 1.6, cooldown: 2.4, hitAt: 0.8, dmg: 48, knock: 0.9, stun: 0.5, gateMult: 4 },
};

export interface ArmorDef {
  id: ArmorId;
  name: string;
  /** 每次挨打吸收的伤害比例 */
  absorb: number;
  /** 能吸收几次，之后破损 */
  durability: number;
}

export const ARMORS: Record<ArmorId, ArmorDef> = {
  padded_armor: { id: 'padded_armor', name: '布甲', absorb: 0.35, durability: 8 },
  lamellar: { id: 'lamellar', name: '铁甲', absorb: 0.6, durability: 10 },
};

/** 爆头重击：基础概率、戴盔后的概率、伤害倍数 */
export const CRIT = { chance: 0.15, helmChance: 0.05, mult: 1.5 } as const;

/** 木盾：耐久（按挡下的伤害扣）、被打掉一层时给攻击者的反弹硬直 */
export const SHIELD = { hp: 60, wearPerDamage: 0.9, bounceStun: 0.15 } as const;

/** 身体：血量底子与力量加成、碰撞半径（H） */
export const BODY = { hpBase: 80, hpPerStr: 10, radius: 0.25, giantScale: 4 } as const;

export const ORDER_NAMES: Record<OrderId, string> = {
  attack: '进攻', hold: '坚守', charge: '冲锋', retreat: '撤退', rally: '集结溃兵',
};

export const FORM_NAMES: Record<BattleForm, string> = {
  field: '野战', camp: '营地', fortress: '要塞', town: '城镇',
};

/** 调优杆：战斗手感与节奏的集中调节处（单位：秒 / 火柴人身高 H） */
export const KNOBS = {
  /** 固定步长（秒） */
  dt: 1 / 30,
  /** 战场：长与纵深带 */
  length: 64,
  depth: 6,
  /** 整场时限（秒），到点按剩余兵力判 */
  timeLimit: 90,
  walk: 2.2,
  run: 3.6,
  messenger: 5.2,
  /** 属性折算：敏捷→速度，力量→伤害（均值 5 为基准 1.0） */
  agiSpeed: { base: 0.75, per: 0.05 },
  dmgStr: { base: 0.6, per: 0.08 },
  /** 伤害浮动区间 */
  variance: [0.85, 1.15] as const,
  /** 受击硬直与其后的硬直免疫窗（防多人围殴永久打停） */
  stun: 0.28,
  stunImmune: 0.45,
  /** 前摇走过了这个比例就收不住手：硬直只拖住刚起手的刀——同时起手的人同时命中，胜负交给力道与爆头 */
  commit: 0.5,
  /** 端平的长矛：站定多久算端平、对方动得多快算撞上矛尖（在走就算）、突刺到命中多久、
    伤害按（对方速度 ÷ 步速）² 的加成系数——动量：走进矛尖挨一记重的还打得动，全速撞上来近乎致命 */
  spear: { braceTime: 0.5, braceSpeed: 2.0, thrustTime: 0.06, thrustPer: 0.9 },
  /** 弓的散布：瞄准点的误差（基础 + 每格距离） */
  bow: { spread0: 0.25, spreadPer: 0.035, /** 敌人贴到这个距离内，弓手放下弓改近战 */ press: 1.2, /** 目标进了射程的这个比例内就站定放箭 */ stand: 0.8 },
  /** 索敌半径：进攻时近战的接敌距离（要盖过方阵的纵深——不然只有前排接敌，后排站在原地看）、坚守时的还手距离 */
  acquire: 6.0,
  acquireHold: 3.0,
  /** 一个目标身上最多几个攻击者（多出来的站第二线等位） */
  maxAttackers: 2,
  /** 士兵层微观决策间隔（秒），按个体相位错开——去齐步化 */
  think: 0.25,
  /** 开进：第一个班多久后拔营、相邻班拔营的间隔、班内相邻人起脚的间隔 */
  entry: { first: 0.6, squadGap: 2.6, memberGap: 0.2 },
  /** 开进：攻方第一线的锚点、守方野战阵线、攻方开拔的起点（战线从这里长出来） */
  deploy: { attackerX: 28, defenderX: 46, start: 22 },
  morale: {
    /** 每阵亡一人扣的士气（× 初始人数归一：损失过半约扣 80） */
    perDeath: 115,
    routLeader: 40,
    routNoLeader: 55,
    leaderDeath: 20,
    commanderDeath: 25,
    allyRout: 10,
    /** 临时冲击的恢复速度（每秒） */
    recover: 3,
    /** 低于此线算动摇：出手变慢 */
    wavering: 55,
    hesitation: 1.25,
  },
  command: {
    maxRunners: 3,
    resend: 1.5,
    /** 号令送达后每名士兵的反应延迟上限（错开） */
    reaction: 0.4,
    /** 到了班里任何人这么多距离内就算送达（要大过人挤人的最小间距——纵深 0.5 格加权后是 0.8） */
    deliverDist: 1.1,
    /** 指挥官阵亡：传令变慢、再派更迟 */
    noCommanderSpeed: 0.75,
    noCommanderSend: 2.0,
    /** 指挥官默认站在己方战线后几格：近了传令快，远了安全 */
    post: 6,
  },
  ai: { think: 0.5, minHold: 6.0, /** 攻方弓手至少这么多、且达到对面的这么多倍，才站定了对射逼对方出阵 */ outshoot: { min: 3, ratio: 2 } },
  takeover: { regen: 3 },
  fortress: { wallX: 52, wallH: 3.2, gateHp: 360, towerRange: 16, towerDmg: 20, towerEvery: 1.4 },
  town: { postX: 56, postR: 2.5, hold: 5, fallbackX: [30, 42] },
} as const;
