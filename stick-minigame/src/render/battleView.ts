/* 战斗视图模型——渲染层认识的"一场仗长什么样"。
   核心模拟层（core/battle）是无头确定性模拟，渲染层不读它的状态：由适配器把核心状态翻成本文件的纯数据再喂给
   BattleScene。渲染层只 import 本文件，永远不 import core——两边各自演进，接口只在这一点上对接。
   坐标：单位＝火柴人身高 H。x 沿战场（攻方在左、x 小），y 纵深带 [0, depth]（y 小＝远排），z 离地高度。 */

export type Side = 0 | 1;
export type WeaponId = 'sword' | 'spear' | 'bow' | 'tool' | 'fist' | 'giant_club';
export type ArmorId = 'padded_armor' | 'lamellar';
export type UnitRole = 'soldier' | 'leader' | 'commander';

/** 入场中 / 待命 / 交战 / 硬直 / 溃逃 / 有序撤退 / 传令中 / 阵亡 / 离场（传令兵与溃兵的区分靠 runner 与 routing） */
export type UnitState = 'enter' | 'ready' | 'fight' | 'stunned' | 'routing' | 'retreating' | 'runner' | 'dead' | 'departed';
/** 动作名；t＝动作内归一化进度 0~1 */
export type AnimName = 'idle' | 'walk' | 'run' | 'attack' | 'shoot' | 'block' | 'hit' | 'die' | 'rout';

export interface ViewUnit {
  id: number;
  /** 0 攻方（左） 1 守方（右） */
  side: Side;
  x: number;
  y: number;
  z: number;
  facing: 1 | -1;
  hp: number;
  hpMax: number;
  weapon: WeaponId;
  shield: boolean;
  armor: ArmorId | null;
  helm: boolean;
  state: UnitState;
  anim: { name: AnimName; t: number };
  role: UnitRole;
  /** 被玩家接管 */
  controlled: boolean;
  giant?: boolean;
  /** 当前移动速度（0＝静止），用于步频 */
  speed: number;
  /** 阵亡至今的秒数——尸体淡出的时间轴（缺省时渲染层自己计时） */
  deadFor?: number;
  /** 射箭仰角（弧度，正＝向上）：弓手在城墙上朝下射、在地面朝上射，姿势随之不同 */
  aim?: number;
}

export interface ViewArrow {
  x: number;
  y: number;
  z: number;
  vx: number;
  vz: number;
}

export interface ViewObstacle {
  kind: 'chevaux' | 'wall' | 'gate' | 'tower' | 'house' | 'post';
  /** 远左角：x＝左边缘，y＝远边缘（小 y） */
  x: number;
  y: number;
  /** 沿 x / 沿 y 的尺寸（身高 H） */
  w: number;
  h: number;
  hp?: number;
  hpMax?: number;
  /** 高度（身高 H）：缺省按种类取默认值 */
  tall?: number;
  /** 已破损（城门被砸开、房屋坍塌） */
  broken?: boolean;
  /** 指挥所的占领半径 */
  r?: number;
}

export interface ViewFx {
  kind: 'hit' | 'crit' | 'block' | 'death' | 'order' | 'rout' | 'break';
  x: number;
  y: number;
  z: number;
  /** 归一化寿命进度 0~1 */
  t: number;
  /** 与本条相关的一方：命中/爆头＝挨打的一方（伤害数字据此上色），号令/溃逃＝下号令或溃逃的一方 */
  side?: Side;
  /** 飘字内容：伤害数值、"格挡"、号令名…… */
  text?: string;
}

export interface ViewSquad {
  id: number;
  side: Side;
  /** 班长的单位 id */
  leader: number;
  state: 'fighting' | 'wavering' | 'routed' | 'gone';
  morale: number;
  order: string;
}

export interface BattleView {
  /** 秒 */
  time: number;
  form: 'field' | 'camp' | 'fortress' | 'town';
  /** 战场长（约 64）与纵深（约 6） */
  length: number;
  depth: number;
  units: ViewUnit[];
  arrows: ViewArrow[];
  obstacles: ViewObstacle[];
  fx: ViewFx[];
  squads: ViewSquad[];
  /** 倍速 */
  speed: number;
  /** 城镇：指挥所占领进度 0~1（只在有人占点时出现）；位置取 kind=post 的障碍 */
  capture?: { progress: number; side: Side };
}
