/* 界面端口适配器——把控件库接到外壳的 UiPort 上：每帧清画布、画常驻件与管理页、画抽屉与覆盖件；
   判断某个屏幕点归不归界面；把外壳收到的指针事件换算到画布局部坐标。
   自己不碰游戏状态：所有回调走桥（Bridge），所有数据来自界面模型与面板模型。 */

import type { TabId } from '@/core';
import type { UiPort, SheetModel, BattleHud } from '../ports';
import type { EventSurface } from '../shell';
import type { Bridge } from '../shell';
import type { HudModel, OfflineReport } from '@/view/contracts';
import { mountUi, Ui, type SafeInsets } from '@/ui/index';
import { setIconCanvasFactory, setIconLoader, type IconCanvasFactory, type IconLoader } from '@/ui/draw/icons';
import { drawBanner, drawOffline, drawSettings, type Banner } from './overlays';
import { drawBattleHud } from './battleHud';
import { drawOrgPage, drawPersonnelPage, drawWarehousePage } from './pages';
import { drawOverviewPage } from './overviewPage';
import { drawMapPage } from './mapPage';
import { drawSheet } from './sheets';
import { drawHud, hintShowing } from './hud';
import { openSettingsPage } from './settingsPages';
import { newUiState, type UiState } from './state';

/** 开局多久内亮着"点建筑看详情"的镜头提示（实时间秒） */
const HINT_SECONDS = 40;
/** 里程碑横幅的高（与 overlays.ts 里画的一样） */
const BANNER_H = 74;
/** 排着队的横幅等多久就不补弹（秒） */
const BANNER_STALE = 20;
/** 抽屉标题行、底部内边距与正文余量合起来占的高度：抽屉封顶时要扣掉 */
const SHEET_FRAME = 60 + 16 + 8;

/** 界面的载体：一块画布＋画在上面的 Ui。浏览器里由 mountUi 建（自己接 Pointer Events）；测试里给一块假画布 */
export interface UiView {
  canvas: HTMLCanvasElement;
  ui: Ui;
  dispose(): void;
}

type Handler = (e: never) => void;

export class TownUi implements UiPort {
  readonly view: UiView;
  readonly ui: Ui;
  readonly state: UiState = newUiState();
  /** 交给外壳的指针事件面：坐标已经换算到画布局部 */
  readonly events: EventSurface;
  bridge: Bridge | null = null;

  /** 每帧自己清屏。小游戏端与场景共用一块画布，场景先清过了，置 false */
  private clearFrame = true;
  /** 战斗演出正铺满屏幕：界面只画战况条与跳过，触点也只认跳过 */
  private battleUp = false;

  private time = 0;
  private tab: TabId = 'town';
  /** 还在画着的抽屉（关掉的动画走完才丢）与它此刻开没开 */
  private shown: SheetModel | null = null;
  private sheetOpen = false;
  private offline: OfflineReport | null = null;
  private offlineOpen = false;
  private offlineGone = 0;
  /** 此刻在弹的里程碑横幅；等着弹的排在后面 */
  private banner: Banner | null = null;
  private banners: Banner[] = [];
  private lastToast: unknown = undefined;
  /** 最近一帧的界面模型（自动化验收读它） */
  model: HudModel | null = null;
  private box: DOMRect | null = null;
  private handlers: { type: string; fn: Handler; wrapped: EventListener; opts?: AddEventListenerOptions | boolean }[] = [];

  constructor(view: UiView) {
    this.view = view;
    this.ui = view.ui;
    this.state.hintUntil = HINT_SECONDS;
    this.events = this.localSurface(view.canvas);
  }

  /** 小游戏端装配：给一块现成的画布（与场景共用），不接 DOM 事件——触点由外壳的 touch() 喂进来。
      图标加载器与离屏画布工厂由平台注入（wx.createImage / wx.createCanvas）。 */
  static mountCanvas(
    canvas: HTMLCanvasElement,
    o: { w: number; h: number; dpr: number; safe: SafeInsets; makeCanvas: IconCanvasFactory; loadImage: IconLoader },
  ): TownUi {
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('拿不到 2D 画布上下文');
    ctx.imageSmoothingQuality = 'high';
    const ui = new Ui({
      ctx,
      w: o.w,
      h: o.h,
      dpr: o.dpr,
      safe: o.safe,
      makeCanvas: (w, h) => o.makeCanvas(w, h)?.ctx ?? null,
    });
    setIconCanvasFactory(o.makeCanvas);
    setIconLoader(o.loadImage);
    const view: UiView = { canvas, ui, dispose: () => {} };
    const t = new TownUi(view);
    t.clearFrame = false;
    return t;
  }

  /** 浏览器里建：界面画布浮在场景画布之上（两块都绝对定位叠在舞台里） */
  static mount(root: HTMLElement, w: number, h: number, safe?: SafeInsets): TownUi {
    const view = mountUi(root, { w, h, safe });
    const c = view.canvas;
    c.style.position = 'absolute';
    c.style.left = '0';
    c.style.top = '0';
    c.style.zIndex = '2';
    return new TownUi(view);
  }

  bind(bridge: Bridge): void {
    this.bridge = bridge;
  }

  resize(w: number, h: number): void {
    const c = this.view.canvas;
    const dpr = this.ui.dpr;
    c.width = Math.max(1, Math.round(w * dpr));
    c.height = Math.max(1, Math.round(h * dpr));
    c.style.width = `${w}px`;
    c.style.height = `${h}px`;
    this.ui.resize(w, h);
    this.box = null;
  }

  setTab(id: TabId): void {
    this.tab = id;
  }

  /** 归界面的点：战斗演出时整屏都算（只认跳过）；抽屉、离线报告、设置开着时整屏都算；否则看这个点上有没有控件（只管长按说明的穿透项不算） */
  hitTest(x: number, y: number): boolean {
    if (this.battleUp) return true;
    if (this.shown !== null || this.offline !== null || this.state.settings) return true;
    return this.ui.debugHitsAt(x, y).some(id => !id.endsWith('/lp'));
  }

  /** 小游戏端的触点：外壳判定归界面后喂到控件库 */
  pointerDown(id: number, x: number, y: number): void {
    this.ui.pointerDown(id, x, y, 'touch');
  }

  pointerMove(id: number, x: number, y: number): void {
    this.ui.pointerMove(id, x, y);
  }

  pointerUp(id: number, x: number, y: number): void {
    this.ui.pointerUp(id, x, y);
  }

  pointerCancel(id: number): void {
    this.ui.pointerCancel(id);
  }

  celebrate(title: string, blurb: string): void {
    this.banners.push({ title, blurb, at: this.time });
  }

  draw(model: HudModel, sheet: SheetModel | null, dt: number, battle: BattleHud | null = null): void {
    const ui = this.ui;
    const br = this.bridge;
    if (!br) return;
    this.time += dt;
    const c = this.view.canvas;
    const ctx = ui.ctx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    if (this.clearFrame) ctx.clearRect(0, 0, c.width, c.height);
    ui.begin(this.time);
    // 打仗时整屏归战场：只留战况条与跳过，城镇 HUD 一件不画
    if (battle) {
      this.battleUp = true;
      drawBattleHud(ui, battle, () => br.skipBattle());
      ui.end();
      return;
    }
    this.battleUp = false;
    // 开合记账：外壳给了面板就开；外壳收走后还得画到滑下去的动画走完
    if (sheet?.kind === 'offline') {
      this.offline = sheet.report;
      this.offlineOpen = true;
    } else {
      if (this.offlineOpen) {
        this.offlineOpen = false;
        this.offlineGone = this.time + 0.3;
      }
      if (this.offline && this.time > this.offlineGone) this.offline = null;
      const target = sheet && sheet.kind !== 'org' && sheet.kind !== 'warehouse' && sheet.kind !== 'personnel' && sheet.kind !== 'overview' ? sheet : null;
      if (target) {
        this.shown = target;
        this.sheetOpen = true;
      } else {
        this.sheetOpen = false;
      }
    }
    this.model = model;
    // 离线报告压在最上面：旧 Toast 收掉，别浮在结算卡上
    if (this.offline !== null) ui.clearToast();
    const { area } = drawHud(ui, model, this.tab, this.state, br, this.shown !== null);
    if (this.tab === 'org' && sheet?.kind === 'org') drawOrgPage(ui, model, sheet.orgs, br, area, sheet.prefer);
    else if (this.tab === 'warehouse' && sheet?.kind === 'warehouse') drawWarehousePage(ui, model, sheet.rows, br, area);
    else if (this.tab === 'personnel' && sheet?.kind === 'personnel') drawPersonnelPage(ui, sheet.rows, br, area);
    else if (this.tab === 'map' && sheet?.kind === 'map') drawMapPage(ui, sheet.world, br, area);
    else if (this.tab === 'overview' && sheet?.kind === 'overview') drawOverviewPage(ui, model, br, area);
    // 抽屉最高到提示行为止：顶栏、下一步、提示行露在外面，玩家对着"下一步"挑该盖什么
    const cap = ui.safe.y + ui.safe.h - area.y - SHEET_FRAME;
    if (this.shown) {
      drawSheet(ui, this.shown, { open: this.sheetOpen, close: () => br.closeSheet(), closed: () => (this.shown = null), cap }, br);
    }
    drawSettings(ui, this.state, model, br, cap);
    if (this.offline) drawOffline(ui, this.offline, this.offlineOpen, () => br.closeSheet());
    // 街景顶上一列一闪而过的东西，竖着排队、各占一行：镜头提示（开局四十秒）→ 里程碑横幅 → 提示条。
    // 叠在一起的话点一下"照做"同时弹出的横幅和提示条会压成一片，谁都读不清
    let ty = area.y + 8;
    if (hintShowing(model, this.state, this.time)) ty += 44;
    // 面板、整页的管理页、设置、离线报告开着时先不弹：横幅会盖在面板的标题和关闭钮上。等面板关下来再轮到下一张；
    // 等过二十秒的不再补弹——关了面板冷不丁蹦出一条旧闻，比不弹还糟
    const covered = this.shown !== null || this.state.settings || this.offline !== null || this.tab !== 'town';
    // 有东西盖着时连正在放的横幅也收起来，只把队列留住：横幅压在离线报告/抽屉的标题上读不清
    if (!covered) {
      if (!this.banner) {
        this.banners = this.banners.filter(b => this.time - b.at < BANNER_STALE);
        const next = this.banners.shift();
        if (next) this.banner = { title: next.title, blurb: next.blurb, at: this.time };
      }
      if (this.banner && !drawBanner(ui, this.banner, ty, () => {
        // 点横幅＝收下这枚图章：直接落到图章墙，连带收掉还在旁边排队的横幅
        this.banner = null;
        this.banners.length = 0;
        openSettingsPage(this.state, 'stamps');
        this.state.settings = true;
      })) this.banner = null;
      if (this.banner) ty += BANNER_H + 12;
    }
    ui.toastAnchorY = ty + 22;
    // 提示条：游戏控制器换了文案（换了个对象）才重弹。离线报告开着时不弹——报告里已经写了这段时间发生了什么
    const toast = model.toast;
    if (toast !== this.lastToast) {
      this.lastToast = toast;
      if (toast && this.offline === null) ui.toast(toast.text, toast.cls === 'good' ? 'success' : 'danger');
    }
    ui.end();
  }

  dispose(): void {
    this.view.dispose();
  }

  /** 指针事件面：开发期舞台居中在视口里，clientX/Y 不等于画布坐标。按下时读一次画布位置，
      之后这根手指的事件都按它平移到画布局部再交给外壳（真机上舞台铺满视口，平移量是 0） */
  private localSurface(canvas: HTMLCanvasElement): EventSurface {
    const local = (e: PointerEvent | WheelEvent): unknown => {
      if (!this.box) this.box = canvas.getBoundingClientRect();
      const { left, top } = this.box;
      return new Proxy(e, {
        get(t, k) {
          if (k === 'clientX') return t.clientX - left;
          if (k === 'clientY') return t.clientY - top;
          const v = (t as unknown as Record<string | symbol, unknown>)[k];
          return typeof v === 'function' ? v.bind(t) : v;
        },
      });
    };
    return {
      addEventListener: (type, fn, opts) => {
        const wrapped = (e: Event): void => {
          if (type === 'pointerdown') this.box = null;
          fn(local(e as PointerEvent | WheelEvent) as never);
        };
        canvas.addEventListener(type, wrapped, opts);
        this.handlers.push({ type, fn, wrapped, opts });
      },
      removeEventListener: (type, fn, opts) => {
        const i = this.handlers.findIndex(h => h.type === type && h.fn === fn);
        if (i < 0) return;
        const [h] = this.handlers.splice(i, 1);
        canvas.removeEventListener(type, h.wrapped, opts ?? h.opts);
      },
    };
  }

  // ───── 给自动化验收用的钩子 ─────

  /** 某控件上一帧的屏幕矩形；没画过为 null */
  rectOf(id: string): { x: number; y: number; w: number; h: number } | null {
    return this.ui.rectOf(id);
  }

  /** 上一帧画面上登记过的全部控件 id */
  ids(): string[] {
    return this.ui.dumpHits().map(h => h.id);
  }

  /** 这个屏幕点上压着哪些控件（从上层到下层） */
  hitsAt(x: number, y: number): string[] {
    return this.ui.debugHitsAt(x, y);
  }

  /** 模拟一次点按：在控件正中一按一抬。点击在下一帧画到它时才生效。没这个控件、或它被别的层盖着返回 false */
  tap(id: string): boolean {
    const r = this.ui.rectOf(id);
    if (!r) return false;
    const x = r.x + r.w / 2;
    const y = r.y + r.h / 2;
    // 抬起点得还是它自己才算点：被上层控件（遮罩、抽屉）盖着的不点
    const top = this.ui.debugHitsAt(x, y).filter(h => !h.endsWith('/lp'));
    if (top[top.length - 1] !== id) return false;
    this.ui.pointerDown(7, x, y, 'touch');
    this.ui.pointerMove(7, x, y);
    this.ui.pointerUp(7, x, y);
    return true;
  }
}
