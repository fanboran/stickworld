/* 游戏外壳——把游戏控制器、城镇场景与界面接成一个能跑的应用：
   每帧推进游戏 → 出城镇视图交给场景 → 出界面模型交给界面；
   把指针事件分家（界面上有控件就归界面，否则当作场景手势）；实现界面回调用的桥（照做、聚焦、切页签、关抽屉、提示）。
   它不认识画布怎么建：场景与界面由各自的适配器创建后作为"端口"交进来；rAF 与 DOM 监听可以注入，测试里无头跑。 */

import { personById, tabUnlocked, type Act, type Focus, type Result, type TabId } from '../core';
import type { Platform } from '../platform/types';
import { buildHud, buildMenu, buildingSheet, orgCards } from '../view/hud';
import { buildTownView } from '../view/townView';
import { Game } from './game';
import { Gestures, type GestureSink } from './gestures';
import type { ScenePort, SheetModel, UiPort } from './ports';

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
}

export interface ShellParts {
  platform: Platform;
  game: Game;
  scene: ScenePort;
  ui: UiPort;
}

/** 接指针事件的元素（界面画布）。只要求这两个方法，方便测试里给个假的 */
export interface EventSurface {
  addEventListener(type: string, fn: (e: never) => void, opts?: AddEventListenerOptions | boolean): void;
  removeEventListener(type: string, fn: (e: never) => void, opts?: EventListenerOptions | boolean): void;
}

/** 页签中文名（锁定提示用） */
const TAB_NAME: Record<TabId, string> = { town: '城镇', org: '组织', warehouse: '仓库', army: '军备', map: '地图', overview: '总览' };

export class Shell {
  sheet: SheetModel | null;
  tab: TabId = 'town';
  readonly bridge: Bridge;

  private gestures: Gestures;
  private raf = 0;
  private last = 0;
  private running = false;
  private bound: { type: string; fn: (e: never) => void; capture: boolean }[] = [];

  constructor(
    readonly parts: ShellParts,
    private surface: EventSurface | null,
    /** 启动就打开的面板（离线结算等） */
    open: SheetModel | null = null,
    private frames: { request(cb: (t: number) => void): number; cancel(id: number): void } | null = null,
  ) {
    this.sheet = open;
    this.gestures = new Gestures(this.sceneSink());
    this.bridge = {
      act: (act, spare) => this.parts.game.act(act, spare),
      focus: f => this.focus(f),
      setSpeed: n => {
        this.parts.game.setSpeed(n);
        this.parts.platform.vibrate(8);
      },
      tab: id => this.openTab(id),
      closeSheet: () => {
        this.sheet = null;
      },
      toast: (text, cls) => this.parts.game.toast(text, cls),
      boost: () => this.parts.game.watchBoost(),
    };
    this.attach();
  }

  resize(w: number, h: number): void {
    this.parts.scene.resize(w, h);
    this.parts.ui.resize(w, h);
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
    const { game, scene, ui, platform } = this.parts;
    game.update(dt);
    scene.setView(buildTownView(game.s, game.layout, game.life));
    scene.render(dt);
    this.refreshSheet();
    ui.setTab(this.tab);
    ui.draw(buildHud(game.s, game.tr, game.life.clock), this.sheet, dt);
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
    this.parts.scene.dispose();
    this.parts.ui.dispose();
    this.parts.game.dispose();
  }

  /** 抽屉开着时内容跟着状态走（派了人、装了设备，面板上立刻变） */
  private refreshSheet(): void {
    const s = this.parts.game.s;
    const cur = this.sheet;
    if (!cur) return;
    if (cur.kind === 'building') {
      const key = cur.sheet.key;
      this.sheet = { kind: 'building', sheet: buildingSheet(s, key) ?? { ...cur.sheet, note: '这座建筑已经不在了' } };
    } else if (cur.kind === 'buildMenu') {
      this.sheet = { kind: 'buildMenu', cards: buildMenu(s) };
    } else if (cur.kind === 'org') {
      this.sheet = { kind: 'org', orgs: orgCards(s) };
    }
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
      this.parts.game.toast(`「${TAB_NAME[id]}」还没解锁：${tab?.why ?? ''}`, 'bad');
      this.parts.platform.vibrate(30);
      return;
    }
    this.tab = id;
    if (id === 'town') this.sheet = null;
    else if (id === 'org') this.sheet = { kind: 'org', orgs: orgCards(s) };
    else if (id === 'warehouse') this.sheet = { kind: 'warehouse' };
    else this.sheet = { kind: 'placeholder', title: TAB_NAME[id], text: '这一页还在施工队手里，下一版见。' };
  }

  /** 把镜头或界面带到某处：顾问的"点一下去看" */
  private focus(f: Focus | null): void {
    const s = this.parts.game.s;
    if (!f) return;
    if (f.kind === 'plot') {
      this.parts.scene.focusOn(`plot:${f.side}`);
      this.sheet = { kind: 'buildMenu', cards: buildMenu(s) };
    } else if (f.kind === 'building') {
      this.openBuilding(`${f.b}#${f.idx}`);
    } else if (f.kind === 'org') {
      const org = s.orgs[f.id];
      this.parts.scene.focusOn(org?.bldg ? `${org.bldg.b}#${org.bldg.idx}` : 'hall#0');
      this.tab = 'org';
      this.sheet = { kind: 'org', orgs: orgCards(s) };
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
