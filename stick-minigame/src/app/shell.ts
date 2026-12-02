/* 游戏外壳——把游戏控制器、城镇场景与界面接成一个能跑的应用：
   每帧推进游戏 → 出城镇视图交给场景 → 出界面模型交给界面；
   把指针事件分家（界面上有控件就归界面，否则当作场景手势）；实现界面回调用的桥（照做、聚焦、切页签、关抽屉、提示）。
   它不认识画布怎么建：场景与界面由各自的适配器创建后作为"端口"交进来；rAF 与 DOM 监听可以注入，测试里无头跑。 */

import {
  armyView, dispatch, personById, tabUnlocked, worldView,
  type Act, type BuildingId, type Command, type Focus, type HandOut, type ItemId, type Result, type TabId,
} from '../core';
import type { Platform } from '../platform/types';
import { buildHud, buildingSheet, orgCards, personnelRows, warehouseRows } from '../view/hud';
import { ruleSheet } from '../view/rules';
import { wireSheet } from '../view/wires';
import { buildTownView } from '../view/townView';
import { BattleFlow } from './battleFlow';
import { Game } from './game';
import { DONE_TEXT, TAB_NAME, TAB_SLOT } from './copy';
import { Gestures, type GestureSink } from './gestures';
import type { BattlePort, Frames, ScenePort, SheetModel, UiPort } from './ports';
import { buildMenuSheet, refreshSheet as refreshSheetOf } from './sheetRefresh';
import type { TownView, SettingsData } from '../view/contracts';
import { buildSettingsData } from '../view/settings';

/** 界面回调外壳的通道 */
export interface Bridge {
  act(act: Act, spare?: number): Result;
  focus(f: Focus | null): void;
  setSpeed(n: number): void;
  tab(id: TabId): void;
  closeSheet(): void;
  toast(text: string, cls: 'good' | 'bad'): void;
  /** 看一段激励视频换一段加速；正在加速时返回 false */
  boost(): Promise<boolean>;
  /** 直接下一条指令（补员、撤人、加层、装设备……）；成了轻震一下，没成把原因弹出来 */
  command(cmd: Command): Result;
  /** 搭把手：施工浮条上的按钮与街上工地都走这里；成了扬尘、轻震、敲一记，没成把原因弹出来 */
  help(): HandOut & { key: string; vol: number };
  /** 出征一处据点（缺省表头那处）：铺开真实战斗演完再回账；没打成弹原因 */
  armyTrial(site?: string): Result;
  /** 攻取一座城邦：铺开真实战斗演完再回账；没打成弹原因 */
  worldAssault(city: string): Result;
  /** 跳过正在演的战斗：同一场快进到底，照样回账 */
  skipBattle(): void;
  /** 打开建造菜单（不动镜头） */
  buildMenu(): void;
  /** 建造菜单换一翼：左街/右街/矿场侧，街面与运距跟着换 */
  buildSide(side: 'left' | 'right' | 'sat'): void;
  /** 规则编辑器：打开某株组织的某个规则位；kind 只是面板本地状态（停线/增产/配额），不下指令 */
  openRule(org: number, index: number): void;
  ruleKind(kind: 'stop' | 'boost' | 'quota'): void;
  /** 供料接线：打开某株组织的接线抽屉（可带正在编辑的料）；wireItem 只切料，不下指令 */
  openWire(org: number, item?: ItemId): void;
  wireItem(item: ItemId): void;
  /** 设置二级页的汇总数据（统计与图鉴）：由当前局面直接出数，界面不碰游戏状态 */
  settingsData(): SettingsData;
  /** 删档重开 */
  reset(): void;
}

export interface ShellParts {
  platform: Platform;
  game: Game;
  scene: ScenePort;
  ui: UiPort;
  /** 战斗演出层；无头测试可以不给（出征退化成无头打完直接看战报） */
  battle?: BattlePort;
}

/** 接指针事件的元素（界面画布）。只要求这两个方法，方便测试里给个假的 */
export interface EventSurface {
  addEventListener(type: string, fn: (e: never) => void, opts?: AddEventListenerOptions | boolean): void;
  removeEventListener(type: string, fn: (e: never) => void, opts?: EventListenerOptions | boolean): void;
}

export class Shell {
  sheet: SheetModel | null;
  tab: TabId = 'town';
  readonly bridge: Bridge;

  private gestures: Gestures;
  private battleFlow: BattleFlow;
  private raf = 0;
  private last = 0;
  private running = false;
  private bound: { type: string; fn: (e: never) => void; capture: boolean }[] = [];
  /** 每根触点按下时归谁：true＝界面，false＝场景。小游戏端没有 DOM，用这张表续上 move/up */
  private touchOn = new Map<number, boolean>();
  /** 最近一帧的城镇视图（点产地时查它） */
  private lastView: TownView | null = null;

  constructor(
    readonly parts: ShellParts,
    private surface: EventSurface | null,
    /** 启动就打开的面板（离线结算等） */
    open: SheetModel | null = null,
    private frames: Frames | null = null,
  ) {
    this.sheet = open;
    this.gestures = new Gestures(this.sceneSink());
    this.battleFlow = new BattleFlow({
      game: () => this.parts.game,
      battle: this.parts.battle,
      platform: this.parts.platform,
      sheet: s => {
        this.sheet = s;
      },
    });
    this.bridge = {
      act: (act, spare) => this.parts.game.act(act, spare),
      focus: f => this.focus(f),
      setSpeed: n => {
        this.parts.game.setSpeed(n);
        this.parts.platform.vibrate(8);
      },
      tab: id => this.openTab(id),
      closeSheet: () => {
        // 战报关了回打之前那一页：军备来的回编制，地图来的回城邦；规则/接线编辑器是从组织卡点开的，回组织页
        if (this.sheet?.kind === 'rule' || this.sheet?.kind === 'wire') {
          this.tab = 'org';
          this.sheet = { kind: 'org', orgs: orgCards(this.parts.game.s, this.sheet.sheet.org), prefer: this.sheet.sheet.org };
        } else if (this.sheet?.kind !== 'battle') this.sheet = null;
        else if (this.sheet.from === 'map') this.sheet = { kind: 'map', world: worldView(this.parts.game.s) };
        else this.sheet = { kind: 'army', sheet: armyView(this.parts.game.s) };
      },
      toast: (text, cls) => this.parts.game.toast(text, cls),
      boost: () => this.parts.game.watchBoost(),
      command: cmd => {
        const r = dispatch(this.parts.game.s, cmd);
        this.parts.game.toast(r.ok ? DONE_TEXT[cmd.type] ?? '办好了' : r.why, r.ok ? 'good' : 'bad');
        if (r.ok) this.parts.platform.vibrate(10);
        return r;
      },
      buildMenu: () => this.openBuildMenu(),
      buildSide: side => this.openBuildMenu(side, this.sheet?.kind === 'buildMenu' ? this.sheet.prefer : undefined),
      openRule: (org, index) => {
        const sh = ruleSheet(this.parts.game.s, org, index);
        if (sh) this.sheet = { kind: 'rule', sheet: sh, kindSel: sh.act?.kind ?? 'stop' };
      },
      ruleKind: kind => { if (this.sheet?.kind === 'rule') this.sheet = { ...this.sheet, kindSel: kind }; },
      openWire: (org, item) => {
        const sh = wireSheet(this.parts.game.s, org, item);
        if (sh) this.sheet = { kind: 'wire', sheet: sh, itemSel: sh.item };
      },
      wireItem: item => {
        if (this.sheet?.kind !== 'wire') return;
        const sh = wireSheet(this.parts.game.s, this.sheet.sheet.org, item);
        if (sh) this.sheet = { kind: 'wire', sheet: sh, itemSel: sh.item };
      },
      settingsData: () => buildSettingsData(this.parts.game.s),
      help: () => {
        const r = this.parts.game.help();
        if (r.ok) this.parts.scene.dust?.(r.key);
        else if (r.why) this.parts.game.toast(r.why, 'bad');
        return r;
      },
      armyTrial: (site?: string) => this.battleFlow.trial(site),
      worldAssault: (city: string) => this.battleFlow.assault(city),
      skipBattle: () => this.parts.battle?.skip(),
      reset: () => {
        // 清档后当场开一局新的：不用刷新页面，也不会留下"存档已清但还在跑旧局"的半截状态
        const { platform } = this.parts;
        this.parts.game.reset();
        this.parts.game.dispose();
        this.parts.game = Game.create(platform);
        this.sheet = null;
        this.tab = 'town';
      },
    };
    this.attach();
  }

  resize(w: number, h: number): void {
    this.parts.scene.resize(w, h);
    this.parts.ui.resize(w, h);
    this.parts.battle?.resize(w, h);
  }

  /** 平台直接喂触点（小游戏没有 DOM）：按下时按界面的命中表分家，之后这根手指一直跟着原来的归属 */
  touch(kind: 'down' | 'move' | 'up' | 'cancel', id: number, x: number, y: number, t = 0): void {
    const ui = this.parts.ui;
    if (kind === 'down') {
      const onUi = ui.hitTest(x, y);
      this.touchOn.set(id, onUi);
      if (onUi) ui.pointerDown?.(id, x, y);
      else this.gestures.down(id, x, y, t);
      return;
    }
    const onUi = this.touchOn.get(id) ?? false;
    if (kind === 'move') {
      if (onUi) ui.pointerMove?.(id, x, y);
      else if (this.gestures.has(id)) this.gestures.move(id, x, y);
      return;
    }
    if (kind === 'up') {
      if (onUi) ui.pointerUp?.(id, x, y);
      else if (this.gestures.has(id)) this.gestures.up(id, x, y, t);
      this.touchOn.delete(id);
      return;
    }
    if (onUi) ui.pointerCancel?.(id);
    else if (this.gestures.has(id)) this.gestures.cancel(id);
    this.touchOn.delete(id);
  }

  /** 启动：每帧一拍 */
  start(): void {
    if (this.running || !this.frames) return;
    this.running = true;
    this.last = this.frames.request(t => this.loop(t));
  }

  stop(): void {
    this.running = false;
    if (this.raf && this.frames) this.frames.cancel(this.raf);
    this.raf = 0;
  }

  private loop(t: number): void {
    if (!this.running) return;
    const dt = this.last ? Math.min(0.1, (t - this.last) / 1000) : 0;
    this.last = t;
    this.frame(dt);
    this.raf = this.frames?.request(next => this.loop(next)) ?? 0;
  }

  /** 一帧：推进游戏、出视图与模型、处理新达成的里程碑 */
  frame(dt: number): void {
    // 时钟倒退（长任务阻塞后首帧的 rAF 时间戳早于 performance.now）或后台睡醒的巨帧，
    // 都不许直接喂给镜头与动画：负 dt 会让指数趋近算出 -Infinity，把镜头毒成 NaN，画面从此画不出来
    dt = Number.isFinite(dt) ? Math.max(0, Math.min(dt, 0.1)) : 0;
    const { game, scene, ui, platform } = this.parts;
    game.update(dt);
    this.lastView = buildTownView(game.s, game.layout, game.life);
    scene.setView(this.lastView);
    // 面板开着时镜头别自己漂走、街上的名字牌收起来：人正在看面板
    scene.setAutoFollow?.(!this.sheet);
    scene.setLabelsVisible?.(!this.sheet);
    scene.render(dt);
    // 战斗演出画在城镇之上、界面之下；演完（或跳过）在 onEnd 里回账并弹战报
    this.parts.battle?.frame(dt);
    this.refreshSheet();
    ui.setTab(this.tab);
    ui.draw(buildHud(game.s, game.tr, game.life.clock), this.sheet, dt, this.parts.battle?.hud() ?? null);
    for (const m of game.fresh.splice(0)) {
      ui.celebrate(m.title, m.blurb);
      platform.vibrate(60);
      scene.burst?.('hall#0');
    }
  }

  dispose(): void {
    this.stop();
    for (const { type, fn, capture } of this.bound) this.surface?.removeEventListener(type, fn, capture);
    this.bound = [];
    this.parts.battle?.dispose();
    this.parts.scene.dispose();
    this.parts.ui.dispose();
    this.parts.game.dispose();
  }

  /** 抽屉开着时内容跟着状态走（派了人、装了设备，面板上立刻变） */
  private refreshSheet(): void {
    this.sheet = refreshSheetOf(this.parts.game.s, this.sheet);
  }

  /** 开建造菜单：side 缺省按当前城形推荐一翼；prefer 把某张卡排到第一张 */
  openBuildMenu(side?: 'left' | 'right' | 'sat', prefer?: BuildingId): void {
    this.sheet = buildMenuSheet(this.parts.game.s, prefer, side);
  }

  openBuilding(key: string): void {
    const sheet = buildingSheet(this.parts.game.s, key);
    if (!sheet) return;
    this.sheet = { kind: 'building', sheet };
    this.parts.scene.focusOn(key);
  }

  openTab(id: TabId): void {
    const s = this.parts.game.s;
    if (!tabUnlocked(s, id)) {
      const tab = buildHud(s, this.parts.game.tr, this.parts.game.life.clock).tabs.find(t => t.id === id);
      // 短提示只说缺哪个岗；接着把玩家带到市政厅——那排槽就是补人的地方
      const short = tab?.why || '还没解锁';
      this.parts.game.toast(`「${TAB_NAME[id]}」${short} · 点空岗派人`, 'bad');
      this.parts.platform.vibrate(30);
      if (TAB_SLOT[id] && s.buildings.hall?.length) this.openBuilding('hall#0');
      return;
    }
    this.tab = id;
    if (id === 'town') this.sheet = null;
    else if (id === 'org') this.sheet = { kind: 'org', orgs: orgCards(s) };
    else if (id === 'personnel') this.sheet = { kind: 'personnel', rows: personnelRows(s) };
    else if (id === 'warehouse') this.sheet = { kind: 'warehouse', rows: warehouseRows(s) };
    else if (id === 'army') this.sheet = { kind: 'army', sheet: armyView(s) };
    else if (id === 'map') this.sheet = { kind: 'map', world: worldView(s) };
    else if (id === 'overview') this.sheet = { kind: 'overview' };
    else this.sheet = { kind: 'placeholder', title: TAB_NAME[id], text: '这一页还在施工队手里，下一版见。' };
  }

  /** 把镜头或界面带到某处：顾问的"点一下去看" */
  private focus(f: Focus | null): void {
    const s = this.parts.game.s;
    if (!f) return;
    if (f.kind === 'plot') {
      this.parts.scene.focusOn(`plot:${f.side}`);
      this.openBuildMenu(f.side === 'left' ? 'left' : f.side === 'right' ? 'right' : undefined);
    } else if (f.kind === 'building') {
      this.openBuilding(`${f.b}#${f.idx}`);
    } else if (f.kind === 'org') {
      const org = s.orgs[f.id];
      this.parts.scene.focusOn(org?.bldg ? `${org.bldg.b}#${org.bldg.idx}` : 'hall#0');
      this.tab = 'org';
      // first＝从停摆提示点进来：把该组织排到最前，玩家一眼看到空着的岗
      const first = f.first ? f.id : undefined;
      this.sheet = { kind: 'org', orgs: orgCards(s, first), prefer: first };
    } else if (f.kind === 'build') {
      // 扩产：建造菜单里把该盖的那座排到第一张；不动镜头
      this.openBuildMenu(undefined, f.b);
    } else if (f.kind === 'tab') {
      this.openTab(f.id);
    } else {
      this.parts.scene.focusOn('hall#0');
    }
  }

  /** 场景手势落到哪：拖动、缩放、点选 */
  private sceneSink(): GestureSink {
    return {
      pan: (dx, dy) => this.parts.scene.panBy(dx, dy),
      zoom: (factor, cx, cy) => this.parts.scene.zoomAt(factor, cx, cy),
      tap: (x, y) => {
        const key = this.parts.scene.pick(x, y);
        // 点工地头顶的进度条＝搭把手；队列里还没轮到的单先挡一下，别把帮手用到别的工地
        if (key?.startsWith('build:')) {
          const want = key.slice(6);
          const ord = this.parts.game.s.buildOrders[0];
          const head = ord ? (ord.idx < 0 ? `plot:${ord.side}` : `${ord.b}#${ord.idx}`) : '';
          if (want !== head) {
            this.parts.game.toast('这一处还没轮到，先等前面的单', 'bad');
            return;
          }
          this.bridge.help();
          return;
        }
        // 点产地：一句话说清这是什么地方、几个人在干活、场地堆了多少
        if (key?.startsWith('site:')) {
          const site = this.lastView?.sites.find(t => t.kind === key.slice(5));
          if (site) {
            const pile = site.pile > 0.5 ? `，场地堆着 ${Math.floor(site.pile)}` : '';
            this.parts.game.toast(`${site.name}：${site.workers} 人在干活${pile}`, site.active ? 'good' : 'bad');
          }
          return;
        }
        if (key?.startsWith('person:')) {
          const p = personById(this.parts.game.s, Number(key.slice(7)));
          const org = p?.org ? this.parts.game.s.orgs[p.org]?.name : '';
          if (p) this.parts.game.toast(`${p.name || '村民'}｜${org || '待业'}`, 'good');
          return;
        }
        // 点到建筑就开它的面板；点到空地关掉面板
        if (key) this.openBuilding(key);
        else this.sheet = null;
      },
    };
  }

  /** 指针分家：capture 阶段先问界面——有控件就归界面，否则拦下来当场景手势 */
  private attach(): void {
    const el = this.surface;
    if (!el) return;
    const on = (type: string, fn: (e: never) => void): void => {
      el.addEventListener(type, fn, { capture: true, passive: false });
      this.bound.push({ type, fn, capture: true });
    };
    on('pointerdown', (e: PointerEvent) => {
      const x = e.clientX;
      const y = e.clientY;
      if (this.parts.ui.hitTest(x, y)) return;
      e.preventDefault();
      e.stopPropagation();
      this.gestures.down(e.pointerId, x, y, e.timeStamp);
    });
    on('pointermove', (e: PointerEvent) => {
      if (!this.gestures.has(e.pointerId)) return;
      e.preventDefault();
      e.stopPropagation();
      this.gestures.move(e.pointerId, e.clientX, e.clientY);
    });
    const end = (e: PointerEvent): void => {
      if (!this.gestures.has(e.pointerId)) return;
      e.preventDefault();
      e.stopPropagation();
      this.gestures.up(e.pointerId, e.clientX, e.clientY, e.timeStamp);
    };
    on('pointerup', end);
    on('pointercancel', (e: PointerEvent) => {
      if (!this.gestures.has(e.pointerId)) return;
      this.gestures.cancel(e.pointerId);
    });
    on('wheel', (e: WheelEvent) => {
      if (this.parts.ui.hitTest(e.clientX, e.clientY)) return;
      e.preventDefault();
      this.gestures.wheel(e.deltaY, e.clientX, e.clientY);
    });
  }
}

/** 浏览器里默认的帧循环 */
export const browserFrames = {
  request: (cb: (t: number) => void): number => globalThis.requestAnimationFrame(cb),
  cancel: (id: number): void => globalThis.cancelAnimationFrame(id),
};
