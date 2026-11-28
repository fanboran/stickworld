/* 界面自己的零碎状态——跨帧才记得住、又不属于游戏状态的东西：设置项、抽屉开关、动效计数。
   游戏里的事一律走界面模型与桥，这里只放"界面这一侧"的记账。 */

export interface UiState {
  /** 设置抽屉开着 */
  settings: boolean;
  /** 设置抽屉里图章墙展开着 */
  showStamps: boolean;
  music: boolean;
  sfx: boolean;
  haptic: boolean;
  /** "重新开局"要点两下：第一次点之后到这个界面时刻为止算 Armed */
  resetArmedUntil: number;
  /** "点建筑看详情"的镜头提示还亮着（到点自动收） */
  hintUntil: number;
  /** 刚照做过：卡片上闪一下白的强度 0~1 */
  flash: number;
  /** 搭把手跳字：最近一次成功的界面时刻、垫进去的工作量、这一单的总工作量 */
  helpAt: number;
  helpGain: number;
  helpVol: number;
  /** 顶栏资源上一回显示的整数（进账跳字用） */
  resWas: Record<string, number>;
  /** 最近一笔进账：哪样料、多少、什么时刻（顶栏那格的副行闪一下 +N） */
  resPop: Record<string, { n: number; at: number }>;
}

export function newUiState(): UiState {
  return {
    settings: false, showStamps: false, music: true, sfx: true, haptic: true,
    resetArmedUntil: -1, hintUntil: 0, flash: 0, helpAt: 0, helpGain: 0, helpVol: 0, resWas: {}, resPop: {},
  };
}
