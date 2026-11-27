/* 演示页共享的状态与数据——"一个页面一份纯数据"：各演示部件只读写这份状态，
   测试钩子原样吐出它，自检脚本据此断言"点一下状态确实变了"。 */

import type { TabSpec } from "../widgets/selects";

export interface DemoState {
  /** 当前页签下标 */
  tab: number;
  /** 设置抽屉 / 离线报告是否开着 */
  sheet: boolean;
  modal: boolean;
  /** 开着的确认框是哪一个（null＝没开） */
  confirm: string | null;
  music: boolean;
  sfx: boolean;
  haptic: boolean;
  /** 画质档 */
  gfx: number;
  /** 指令面板：生产策略 */
  policy: number;
  /** 兵役制 */
  draft: number;
  /** 库存线 */
  stock: number;
  /** 组织政策：收货回运 / 自动补员 */
  haul: boolean;
  auto: boolean;
  /** 倍速：0 暂停，1..3 */
  speed: number;
  /** 当前号令 */
  command: number;
  /** 接管的兵（-1＝没接管） */
  possess: number;
  joy: { x: number; y: number; active: boolean };
  /** 芯片"直达问题处"：要高亮的行与剩余秒数 */
  focus: number;
  flash: number;
  /** 交互流水（最近 12 条），测试断言用 */
  log: string[];
}

export function initState(): DemoState {
  return {
    tab: 1,
    sheet: false,
    modal: false,
    confirm: null,
    music: true,
    sfx: true,
    haptic: false,
    gfx: 1,
    policy: 0,
    draft: 1,
    stock: 20,
    haul: true,
    auto: true,
    speed: 1,
    command: 0,
    possess: -1,
    joy: { x: 0, y: 0, active: false },
    focus: -1,
    flash: 0,
    log: [],
  };
}

export function note(s: DemoState, what: string): void {
  s.log.push(what);
  if (s.log.length > 12) s.log.shift();
}

export const TABS: TabSpec[] = [
  { label: "城镇", icon: "房屋", badge: 2 },
  { label: "组织", icon: "火柴人" },
  { label: "仓库", icon: "木桶", locked: true, reason: "仓库页：运输槽在编后解锁" },
  { label: "军备", icon: "短剑" },
  { label: "地图", icon: "卷地图", locked: true, reason: "出征：军事槽在编后解锁" },
];

export const RES = [
  { id: "res.wood", name: "原木", icon: "原木", value: "30", hint: "原木：伐木队从树林采回的基础原料。木工房锯成木板、木材，建造的立架铺椽也要它。" },
  { id: "res.iron", name: "铁矿", icon: "矿石", value: "0", hint: "铁矿：采矿队从矿洞采回。要先冶炼成铁锭，锻造坊才用得上——现在是 0，所以锻造坊在等料。" },
  { id: "res.crop", name: "农作物", icon: "麦穗", value: "30", hint: "农作物：农垦队从耕地收来的。口粮、织坊纺线都从它开始。" },
  { id: "res.pop", name: "人口", icon: "火柴人", value: "10/12", hint: "人口：城里的人 / 床位。有空床就有移民来投；人是一切产能的来源。" },
];
