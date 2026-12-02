/* 自动照做——照着"下一步"点画面上的"照做"，有"一键派工"的芯片就点它，把一局推到第 target 时。
   验收演示页与无头测试共用：点的是画面上真实的控件，所以它走得通＝玩家照着提示点也走得通。
   中途"照做"消失了（只能等）就一帧帧推，等它再出现。
   照做了一串城镇却毫无进展＝这条路卡死了：不再点，停手让调用方看见（测试在这里断言状态）。 */

import type { Shell } from './shell';
import type { TownUi } from './ui/uiPort';

/** 能被推着走的一局 */
export interface Drivable {
  /** 推一帧（实时间秒） */
  frame(dt: number): void;
  /** 现在到第几时了 */
  hours(): number;
  setSpeed(n: number): void;
  /** 城镇往前走的凭据（人口、组织、施工单、落成的房、图章拼成一串）：一直点却一直没变＝卡住了 */
  progress(): string;
}

/** 点完一下要再画几帧：点击在下一帧画到那个控件时才生效，控件登记表再下一帧才换新 */
export const SETTLE = 3;
const DT = 1 / 30;
/** 最多推多少帧：够把一局推到上万时，也防意外死循环 */
const MAX_FRAMES = 120000;
/** 连点这么多次城镇毫无进展：判定卡死。同一步点好几次是常事（招人、装窗），所以按连点次数算，不按步子算 */
const TAPS_PER_PROGRESS = 60;

export function autoTo(d: Drivable, ui: TownUi, target: number): void {
  const settle = (): void => {
    for (let i = 0; i < SETTLE; i++) d.frame(DT);
  };
  let taps = 0;
  let mark = d.progress();
  let stuck = false;
  /** 点一下并等它落地；卡死之后不再点 */
  const tap = (id: string): boolean => {
    if (stuck || !ui.tap(id)) return false;
    settle();
    if (++taps >= TAPS_PER_PROGRESS) {
      stuck = d.progress() === mark;
      mark = d.progress();
      taps = 0;
    }
    return !stuck;
  };
  d.frame(DT);
  d.setSpeed(3);
  let guard = 0;
  while (d.hours() < target && guard++ < MAX_FRAMES) {
    // 一路照做到没有可照做的
    while (guard++ < MAX_FRAMES && tap('next.act'));
    tap('tip.staff');
    d.frame(DT);
  }
  d.setSpeed(1);
  d.frame(DT);
}

/** 把外壳接上：自动照做只认这几个口子 */
export function drivable(shell: Shell, frame: (dt: number) => void): Drivable {
  return {
    frame,
    hours: () => shell.parts.game.s.hours,
    setSpeed: n => shell.bridge.setSpeed(n),
    progress: () => {
      const s = shell.parts.game.s;
      const built = Object.values(s.buildings).reduce((a, list) => a + list.length, 0);
      return `${Object.keys(s.people).length}/${s.orgOrder.length}/${s.buildOrders.length}/${built}/${Object.keys(s.meta.stamps).length}`;
    },
  };
}
