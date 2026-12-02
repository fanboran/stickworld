/* 外壳的端口——外壳只认这两张结构类型，不认具体实现：场景（渲染层）与界面（UI 层）各一。
   子系统交付后各写一个薄适配器把自己接上来；测试用假端口把外壳整个无头跑一遍。 */

import type { BuildingId } from '../core/catalog/buildings';
import type { ItemId } from '../core/catalog/items';
import type { BattleResult, BattleSpec } from '../core/battle';
import type { BuildCard, BuildCrew, BuildSideInfo, BuildingSheet, HudModel, OfflineReport, OrgCard, PersonRow, RuleKind, RuleSheet, TownView, WarehouseRow, WireSheet } from '../view/contracts';
import type { ArmyView } from '../core/sim/army';
import type { WorldView } from '../core/sim/world';
import type { ArmyLast } from '../core/state/types';

/** 城镇场景：只收数据与镜头指令，自己不监听指针 */
export interface ScenePort {
  resize(w: number, h: number): void;
  setView(view: TownView): void;
  /** dt＝实时间秒 */
  render(dt: number): void;
  /** focusX、zoom 传 NaN＝回到自动取景 */
  setCamera(focusX: number, zoom: number): void;
  panBy(dxScreen: number, dyScreen: number): void;
  zoomAt(factor: number, sx: number, sy: number): void;
  screenToWorld(sx: number, sy: number): { x: number; y: number };
  /** 点到了哪一格：建筑 key；点到小人 `person:${id}`；都没到 null */
  pick(sx: number, sy: number): string | null;
  focusOn(key: string): void;
  /** 在某一格上炸一下（庆祝）。实现方可以不支持 */
  burst?(key: string): void;
  /** 在某格脚下扬一把土（搭把手）。实现方可以不支持 */
  dust?(key: string): void;
  /** 镜头跟不跟着城里的活动自己走：面板开着时外壳会关掉它 */
  setAutoFollow?(on: boolean): void;
  /** 街面上的名字牌画不画：面板开着时外壳会收起它——面板是半透明的，牌子透上来会和面板里的字叠在一起 */
  setLabelsVisible?(on: boolean): void;
  dispose(): void;
}

/** 一仗的演出：核心编排给的 spec 原样播；演完（或跳过）把这一场的结算交回去回账 */
export interface BattleMovie {
  spec: BattleSpec;
  title: string;
  onEnd(result: BattleResult): void;
}

/** 战斗演出端口的当前状态：界面照它画题条、兵力与跳过钮 */
export interface BattleHud {
  title: string;
  ours: number;
  theirs: number;
}

/** 战斗演出：真实横版战斗铺满屏幕，城镇场景垫在下面。界面只读 hud、只发跳过 */
export interface BattlePort {
  play(movie: BattleMovie): void;
  /** 每帧推进并画；没有演出时什么都不做 */
  frame(dt: number): void;
  /** 跳过演出：把这一场快进到底，照样出真结算 */
  skip(): void;
  /** 收摊（演出结束、战报关掉后） */
  stop(): void;
  active(): boolean;
  hud(): BattleHud | null;
  resize(w: number, h: number): void;
  dispose(): void;
}

/** 抽屉或整页面板当前展示的内容 */
export type SheetModel =
  | { kind: 'building'; sheet: BuildingSheet }
  /** prefer＝从停摆提示点进来要扩的那座/那支：排到最前并标推荐；
      side＝当前选中的一翼（建造菜单顶部可换，含矿场侧），streets＝各翼街面与运距 */
  | { kind: 'buildMenu'; cards: BuildCard[]; crew: BuildCrew; prefer?: BuildingId; side: 'left' | 'right' | 'sat'; streets: Record<'left' | 'right' | 'sat', BuildSideInfo> }
  | { kind: 'org'; orgs: OrgCard[]; prefer?: number }
  /** 规则编辑器：某株组织的某个规则位。kindSel＝当前选的动作类型（面板本地状态，不下指令） */
  | { kind: 'rule'; sheet: RuleSheet; kindSel: RuleKind }
  /** 供料接线：itemSel＝正在编辑的料（面板本地状态，不下指令） */
  | { kind: 'wire'; sheet: WireSheet; itemSel: ItemId }
  | { kind: 'warehouse'; rows: WarehouseRow[] }
  | { kind: 'personnel'; rows: PersonRow[] }
  | { kind: 'army'; sheet: ArmyView }
  /** 地图整页：平原城邦示意图、情报与出征 */
  | { kind: 'map'; world: WorldView }
  /** 总览整页：委托板、图章与呈报（内容全在 HudModel 里） */
  | { kind: 'overview' }
  /** 刚打完的一仗：战报压在所有东西上面。from＝关掉后回哪一页 */
  | { kind: 'battle'; report: ArmyLast; from?: 'army' | 'map' }
  | { kind: 'placeholder'; title: string; text: string }
  | { kind: 'offline'; report: OfflineReport };

/** 帧循环：浏览器是 requestAnimationFrame，测试与验收演示页可以自己推 */
export interface Frames {
  request(cb: (t: number) => void): number;
  cancel(id: number): void;
}

/** 界面：画在场景之上的一张透明画布 */
export interface UiPort {
  resize(w: number, h: number): void;
  /** battle 非空＝战斗演出正铺满屏幕：只画战况题条与跳过，不画城镇 HUD */
  draw(model: HudModel, sheet: SheetModel | null, dt: number, battle?: BattleHud | null): void;
  /** 这个屏幕点上有没有可交互的控件（含抽屉遮罩）——外壳据此决定触摸给谁 */
  hitTest(sx: number, sy: number): boolean;
  /** 当前页签（高亮用） */
  setTab(id: HudModel['tabs'][number]['id']): void;
  /** 里程碑横幅 */
  celebrate(title: string, blurb: string): void;
  /** 平台直接喂触点（小游戏没有 DOM）：外壳的 touch() 判定归界面后调这里 */
  pointerDown?(id: number, x: number, y: number): void;
  pointerMove?(id: number, x: number, y: number): void;
  pointerUp?(id: number, x: number, y: number): void;
  pointerCancel?(id: number): void;
  dispose(): void;
}
