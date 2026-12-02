/* 城镇镜头——横版街景的取景：镜头对准世界 x 的哪一点、缩放几倍、街面在屏幕上的高低。
   默认框住"市政厅＋两侧扩建位"。镜头会跟着干活的地点走（活动中心由场景每帧交进来）：
     · 外部指定焦点（顾问的"去看"、点施工浮条）后先停几秒，再慢慢漂回活动中心；
     · 玩家自己一拖动或缩放，镜头就归玩家，不再自己漂——直到下一次外部指定焦点；
     · 面板开着时外壳让镜头停住（setFollowing(false)），免得人在看面板、镜头自己走了。
   趋近分两段（帧率无关）：离得远时限速匀速滑过去，近了按指数缓入——纯指数的话起步速度与距离成正比，
   隔半个城挪过来头两秒就跑掉九成多，成了甩镜。巡游比聚焦慢得多。第一帧直接落位。 */

import { approach, clamp } from '@/render/sketch';

/** 缩放范围（倍，相对默认取景） */
const ZOOM_MIN = 0.6;
const ZOOM_MAX = 2.6;
/** 默认取景框住多少 H 宽：市政厅居中，不落建筑的那一侧扩建位整块可见 */
const FIT_W = 23;
/** 默认取景、屏宽 390 时的每 H 像素——屏幕比例 k 以它为 1 */
export const REF_PX = 390 / FIT_W;
/** 常驻界面在上下各占多少像素：上＝资源条＋下一步＋提示行，下＝页签栏。街景只在中间那一段取景 */
export const SCENE_TOP = 196;
const SCENE_BOTTOM = 68;
/** 街面落在可用段的哪个高度：上面留天与远山（占大头），下面留一条草地（名字牌、施工浮条、建造钮） */
const GROUND_AT = 0.64;
/** 外部指定焦点后先停几秒；面板关上后停几秒 */
const HOLD_AFTER_FOCUS = 8;
const HOLD_AFTER_SHEET = 2;
/** 聚焦与漂移的趋近速率（每秒把差距缩小到 e 的负几次方） */
const RATE_FOCUS = 9;
const RATE_DRIFT = 1.6;
/** 巡游的最快速度（H/秒）：约七个身位，隔着半个城要滑五六秒 */
const DRIFT_SPEED = 7;
/** 聚焦的最快速度（H/秒）：顾问说"去看"，一秒内带到 */
const FOCUS_SPEED = 36;

export class TownCamera {
  w: number;
  h: number;
  /** 镜头对准的世界 x（此刻） */
  camX = 0;
  zoom = 1;
  /** 每 H 像素、屏幕比例、街面的屏幕 y——每帧 tick 后更新 */
  px = REF_PX;
  k = 1;
  gy = 0;

  private tCamX = 0;
  private tZoom = 1;
  /** 街面相对默认位置的竖向偏移（拖动、缩放都会改它） */
  private vy = 0;
  private tVy = 0;
  private snap = true;
  private base = REF_PX;
  /** 玩家自己拖过或缩过：镜头归玩家 */
  private userHeld = false;
  /** 外壳要求停住（面板开着） */
  private paused = false;
  /** 还要停几秒才开始跟 */
  private hold = 0;
  /** 此刻是在慢慢漂向活动中心 */
  private drifting = false;
  /** 活动中心：干着活的人最扎堆的那一片的世界 x；没人干活为 null（回市政厅） */
  private activityX: number | null = null;

  constructor(w: number, h: number) {
    this.w = w;
    this.h = h;
    this.layout();
  }

  /** 世界 x → 屏幕 x */
  x(wx: number): number {
    return this.w / 2 + (wx - this.camX) * this.px;
  }

  resize(w: number, h: number): void {
    this.w = w;
    this.h = h;
    this.snap = true;
  }

  /** 由缩放与屏幕算出每 H 像素、屏幕比例与街面的屏幕 y */
  private layout(): void {
    // 太窄的屏放大些，小人不至于成蚂蚁；太宽的屏收着些，街不至于一眼到头
    this.base = clamp(this.w / FIT_W, 13, 30);
    this.px = this.base * this.zoom;
    this.k = this.px / REF_PX;
    this.gy = this.gy0() + this.vy;
  }

  /** 推进一帧。bounds＝街的两端（含产地） */
  tick(dt: number, bounds: { x0: number; x1: number } | null): void {
    // 负 dt／巨帧把指数趋近算成 -Infinity 的话，镜头会永久变 NaN；入口先夹一道
    const d = Number.isFinite(dt) ? Math.max(0, Math.min(dt, 0.25)) : 0;
    this.hold = Math.max(0, this.hold - d);
    if (!this.userHeld && !this.paused && this.hold <= 0) {
      this.tCamX = this.activityX ?? 0;
      this.drifting = true;
    }
    this.zoom += (this.tZoom - this.zoom) * approach(d, 16);
    this.vy += (this.tVy - this.vy) * approach(d, 16);
    this.tCamX = this.clampCam(this.tCamX, bounds);
    // 远的时候每帧只走限速那一截（匀速），指数项要更小的时候才轮到它（缓入）；两段交界处速度正好相等，不顿
    const cap = (this.drifting ? DRIFT_SPEED : FOCUS_SPEED) * d;
    this.camX += clamp((this.tCamX - this.camX) * approach(d, this.drifting ? RATE_DRIFT : RATE_FOCUS), -cap, cap);
    if (this.snap) {
      this.camX = this.tCamX;
      this.vy = this.tVy;
      this.zoom = this.tZoom;
      this.snap = false;
    }
    this.layout();
  }

  /** 外部指定焦点与缩放：focusX 传 NaN＝回到市政厅。指定之后镜头先停一会儿 */
  set(focusX: number, zoom: number): void {
    const home = Number.isNaN(focusX);
    this.tCamX = home ? 0 : focusX;
    if (home) {
      this.tVy = 0;
      // 没另给缩放就连缩放一起回默认
      if (!(zoom > 0)) this.tZoom = 1;
    }
    if (zoom > 0) this.tZoom = clamp(zoom, ZOOM_MIN, ZOOM_MAX);
    this.userHeld = false;
    this.drifting = false;
    this.hold = HOLD_AFTER_FOCUS;
  }

  /** 玩家拖动：镜头从此归玩家 */
  pan(dxScreen: number, dyScreen: number): void {
    this.tCamX -= dxScreen / this.px;
    this.tVy = this.clampVy(this.tVy + dyScreen);
    this.userHeld = true;
    this.drifting = false;
  }

  /** 以屏幕点 (sx, sy) 为中心放大 factor 倍：那一点底下的东西不动。玩家缩放：镜头从此归玩家 */
  zoomAt(factor: number, sx: number, sy: number): void {
    this.userHeld = true;
    this.drifting = false;
    const z = clamp(this.tZoom * factor, ZOOM_MIN, ZOOM_MAX);
    if (z === this.tZoom) return;
    const wx = this.camX + (sx - this.w / 2) / this.px;
    this.tZoom = z;
    this.tCamX = wx - (sx - this.w / 2) / (this.base * z);
    const k2 = (this.base * z) / REF_PX;
    this.tVy = this.clampVy(sy - (sy - this.gy) * (k2 / this.k) - this.gy0());
  }

  /** 场景每帧交进来的活动中心 */
  activity(x: number | null): void {
    this.activityX = x;
  }

  /** 跟不跟着活动中心走：面板开着时关掉，关上后缓一会儿再跟 */
  setFollowing(on: boolean): void {
    if (on === !this.paused) return;
    this.paused = !on;
    if (on) this.hold = Math.max(this.hold, HOLD_AFTER_SHEET);
  }

  screenToWorld(sx: number, sy: number): { x: number; y: number } {
    return { x: this.camX + (sx - this.w / 2) / this.px, y: clamp((sy - this.gy) / (7 * this.k), 0, 3) };
  }

  /** 世界点 → 屏幕点：y 是离墙脚线往街面的前后位置（H）。点选判定与自动化验收用 */
  screenOf(wx: number, y = 0): { x: number; y: number } {
    return { x: this.x(wx), y: this.gy + y * 7 * this.k };
  }

  /** 不算竖向拖动时街面该在的屏幕 y */
  private gy0(): number {
    return Math.max(120, SCENE_TOP + (this.h - SCENE_TOP - SCENE_BOTTOM) * GROUND_AT);
  }

  /** 街面最多能被拖高、拖低多少：别把天拖没，也别把街拖出屏幕 */
  private clampVy(v: number): number {
    return clamp(v, -this.h * 0.22, this.h * 0.26);
  }

  /** 镜头能到哪：街的两端各多留 2 H；视野比整条街还宽时就停在正中 */
  private clampCam(x: number, bounds: { x0: number; x1: number } | null): number {
    if (!bounds) return x;
    const half = this.w / 2 / this.px;
    const lo = bounds.x0 + half - 2;
    const hi = bounds.x1 - half + 2;
    return lo > hi ? (bounds.x0 + bounds.x1) / 2 : clamp(x, lo, hi);
  }
}
