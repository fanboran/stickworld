/* 启动——组合根：把平台层、游戏控制器、城镇场景与界面装配成一个能跑的应用。
   浏览器正式入口（main.ts）与验收演示页（game.demo.ts）共用这一条装配路径；
   差别只在帧循环由谁驱动、存档落在哪、要不要测试钩子。 */

import { BUILDING_IDS, ITEM_IDS, resOf, type TabId } from '@/core';
import type { Platform } from '@/platform/types';
import { webPlatform } from '@/platform/web';
import type { SafeInsets } from '@/ui/core/frame';
import type { IconCanvasFactory, IconLoader } from '@/ui/draw/icons';
import { Game } from './game';
import type { Frames } from './ports';
import { Shell, browserFrames } from './shell';
import { BattleLayer } from './scene/battleLayer';
import { TownScene } from './scene/townScene';
import { TownUi } from './ui/uiPort';

export interface BootOpts {
  w: number;
  h: number;
  /** 安全区（刘海、底部指示条）；缺省由控件库自己探 */
  safe?: SafeInsets;
  /** 帧循环：缺省用 requestAnimationFrame；传 null＝由调用方一帧帧推 */
  frames?: Frames | null;
  /** 平台层：缺省浏览器（存档在 localStorage）。演示与测试传自己的 */
  platform?: Platform;
  /** 小游戏端：主画布由平台给，场景与界面共用这一块（不建 DOM 画布） */
  canvas?: HTMLCanvasElement;
  /** 小游戏端：后台缓冲像素比（缺省由画布底座读 window） */
  dpr?: number;
  /** 小游戏端：图标离屏画布与图片加载器（wx.createCanvas / wx.createImage） */
  makeCanvas?: IconCanvasFactory;
  loadImage?: IconLoader;
}

/** 现状一眼：自动化验收与演示钩子读它，不碰内部结构 */
export interface Snapshot {
  /** 开局到现在过了多少时 */
  hours: number;
  day: number;
  hour: number;
  speed: number;
  pop: number;
  idle: number;
  /** 下级组织数（不含聚落） */
  orgs: number;
  /** 各类建筑各有几座 */
  buildings: Record<string, number>;
  /** 施工队列里有几张单 */
  orders: number;
  res: Record<string, number>;
  /** 下一步：顾问此刻给的活 */
  step: { goal: string; text: string; act: string | null; blocked: string; progress: number | null; eta: string } | null;
  /** 此刻的提示（id） */
  tips: string[];
  tab: TabId;
  sheet: string | null;
  toast: string | null;
  /** 已达成的里程碑 */
  stamps: string[];
}

export interface GameHandle {
  readonly shell: Shell;
  /** 现在跑着的游戏控制器（重新开局会换一个，所以读的时候现取） */
  readonly game: Game;
  readonly ui: TownUi;
  readonly scene: TownScene;
  /** 开始按帧循环跑（帧循环由调用方推时无效） */
  start(): void;
  /** 推一帧（dt＝实时间秒） */
  frame(dt: number): void;
  /** 读一眼现状 */
  snapshot(): Snapshot;
  resize(w: number, h: number): void;
  dispose(): void;
}

const round1 = (v: number): number => Math.round(v * 10) / 10;

/** 装配并启动。存档读得出来就接着上回的局，离线补算的报告先摆成开场面板 */
export function bootGame(root: HTMLElement | null, o: BootOpts): GameHandle {
  const platform = o.platform ?? webPlatform();
  const { game, offline } = Game.load(platform);
  const scene = new TownScene(o.canvas ? null : root, o.w, o.h);
  // 战斗演出层：Web 端自建一层画布垫在界面下；小游戏端与城镇共用主画布
  const battle = new BattleLayer(o.canvas ? null : root, o.w, o.h);
  const ui = o.canvas && o.dpr && o.makeCanvas && o.loadImage
    ? TownUi.mountCanvas(o.canvas, {
      w: o.w,
      h: o.h,
      dpr: o.dpr,
      safe: o.safe ?? { top: 0, right: 0, bottom: 0, left: 0 },
      makeCanvas: o.makeCanvas,
      loadImage: o.loadImage,
    })
    : TownUi.mount(root as HTMLElement, o.w, o.h, o.safe);
  const frames = o.frames === undefined ? browserFrames : o.frames;
  const shell = new Shell({ platform, game, scene, ui, battle }, ui.events, offline ? { kind: 'offline', report: offline } : null, frames);
  ui.bind(shell.bridge);
  shell.resize(o.w, o.h);

  const snapshot = (): Snapshot => {
    // 从外壳取控制器：重新开局后开局那个已经不用了
    const s = shell.parts.game.s;
    const m = ui.model;
    const step = m?.step ?? null;
    return {
      hours: round1(s.hours),
      day: m?.clock.day ?? 1,
      hour: m?.clock.hour ?? 7,
      speed: game.tr.speed,
      pop: m?.pop.now ?? 0,
      idle: m?.pop.idle ?? 0,
      orgs: Math.max(0, s.orgOrder.length - 1),
      buildings: Object.fromEntries(BUILDING_IDS.map(b => [b, s.buildings[b].length])),
      orders: s.buildOrders.length,
      res: Object.fromEntries(ITEM_IDS.map(id => [id, Math.floor(resOf(s, id) * 10) / 10])),
      step: step ? { goal: step.goal, text: step.text, act: step.act?.kind ?? null, blocked: step.blocked, progress: step.progress, eta: step.eta } : null,
      tips: m?.tips.map(t => t.id) ?? [],
      tab: shell.tab,
      sheet: shell.sheet?.kind ?? null,
      toast: game.tr.toast?.text ?? null,
      stamps: Object.keys(s.meta.stamps),
    };
  };

  return {
    shell,
    // 重新开局会换掉控制器：读的时候现取
    get game(): Game {
      return shell.parts.game;
    },
    ui,
    scene,
    start: () => shell.start(),
    frame: dt => shell.frame(dt),
    snapshot,
    resize: (w, h) => shell.resize(w, h),
    dispose: () => shell.dispose(),
  };
}
