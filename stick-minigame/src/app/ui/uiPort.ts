/* 界面端口适配器——把控件库接到外壳的 UiPort 上：每帧清画布、画常驻件与管理页、画抽屉与覆盖件；
   判断某个屏幕点归不归界面；把外壳收到的指针事件换算到画布局部坐标。
   自己不碰游戏状态：所有回调走桥（Bridge），所有数据来自界面模型与面板模型。 */

import type { TabId } from '@/core';
import type { UiPort, SheetModel } from '../ports';
import type { EventSurface } from '../shell';
import type { Bridge } from '../shell';
import type { HudModel, OfflineReport } from '@/view/contracts';
import { mountUi, type Ui, type SafeInsets } from '@/ui/index';
import './itemIcons';
import { drawBanner, drawOffline, drawSettings, type Banner } from './overlays';
import { drawOrgPage, drawWarehousePage } from './pages';
import { drawSheet } from './sheets';
import { drawHud } from './hud';
import { newUiState, type UiState } from './state';

/** 开局多久内亮着"点建筑看详情"的镜头提示（实时间秒） */
const HINT_SECONDS = 40;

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

  private time = 0;
  private tab: TabId = 'town';
  /** 还在画着的抽屉（关掉的动画走完才丢）与它此刻开没开 */
  private shown: SheetModel | null = null;
  private sheetOpen = false;
  private offline: OfflineReport | null = null;
  private offlineOpen = false;
  private offlineGone = 0;
  private banner: Banner | null = null;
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

  /** 归界面的点：抽屉、离线报告、设置开着时整屏都算；否则看这个点上有没有控件（只管长按说明的穿透项不算） */
  hitTest(x: number, y: number): boolean {
    if (this.shown !== null || this.offline !== null || this.state.settings) return true;
    return this.ui.debugHitsAt(x, y).some(id => !id.endsWith('/lp'));
  }

  celebrate(title: string, blurb: string): void {
    this.banner = { title, blurb, at: this.time };
  }

  draw(model: HudModel, sheet: SheetModel | null, dt: number): void {
    const ui = this.ui;
    const br = this.bridge;
    if (!br) return;
    this.time += dt;
    const c = this.view.canvas;
    const ctx = ui.ctx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, c.width, c.height);
    ui.begin(this.time);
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
      const target = sheet && sheet.kind !== 'org' && sheet.kind !== 'warehouse' ? sheet : null;
      if (target) {
        this.shown = target;
        this.sheetOpen = true;
      } else {
        this.sheetOpen = false;
      }
    }
    this.model = model;
    const { area } = drawHud(ui, model, this.tab, this.state, br);
    if (this.tab === 'org' && sheet?.kind === 'org') drawOrgPage(ui, model, sheet.orgs, br, area);
    else if (this.tab === 'warehouse' && sheet?.kind === 'warehouse') drawWarehousePage(ui, sheet.rows, area);
    if (this.shown) {
      drawSheet(ui, this.shown, { open: this.sheetOpen, close: () => br.closeSheet(), closed: () => (this.shown = null) }, br);
    }
    drawSettings(ui, this.state, model, br);
    if (this.offline) drawOffline(ui, this.offline, this.offlineOpen, () => br.closeSheet());
    if (this.banner && !drawBanner(ui, this.banner, area.y + 30)) this.banner = null;
    // 提示条：游戏控制器换了文案（换了个对象）才重弹
    const toast = model.toast;
    if (toast !== this.lastToast) {
      this.lastToast = toast;
      if (toast) ui.toast(toast.text, toast.cls === 'good' ? 'success' : 'danger');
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
