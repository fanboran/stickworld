/* 相机与投影——战场世界坐标到屏幕的唯一换算处。
   投影是"斜二测 + 远小近大"：
   · 横向：x 等比映射，远排整体向左错开（slant）——这样沿纵深方向延展的物体（城墙、房屋）能看见它们的侧面，
     城门才有正面可画；纯侧视下城墙永远是一条竖线。
   · 纵向：第 y 排的地面线由透视系数 k(y) 定，远排地面更高、单位更小（k 小），近排更低更大。
   · 高度：z 按所在排的 k 缩放。
   缩放锚点＝屏幕中线与纵深带正中那一排的地面线，所以捏合缩放时战场带始终居中。
   全部是纯函数、零分配：每帧几十上百次的调用不允许在堆上留东西。 */

import { approach, clamp } from "./sketch";

export const VIEW = {
  /** 远排向左的错开量（每单位纵深，单位 H） */
  slant: 0.4,
  /** 相机到纵深带近边缘的距离（H）——越小远近大小差越大 */
  perspNear: 12,
  /** 参考纵深（H）；视图给的 depth 只用来算排布，透视系数按这个参考值定 */
  depth: 6,
  /** 纵深带在 zoom=1 时的屏幕高度（逻辑像素） */
  bandPx: 160,
  zoomMin: 0.7,
  zoomMax: 1.7,
  /** 默认缩放：正中排的兵约 50px 高、远排约 42px——比「44px 可辨识」的基准略放大，画面更像个近景 */
  defaultZoom: 1.15,
} as const;

const KD = VIEW.perspNear + VIEW.depth / 2;
const K_FAR = KD / (VIEW.perspNear + VIEW.depth);
const K_NEAR = KD / VIEW.perspNear;

/** 一套"世界→屏幕"参数。改 w/h/zoom/camX 后调 sync() 重算派生量 */
export class Projection {
  w = 0;
  h = 0;
  /** 屏幕中线的 x */
  cx = 0;
  /** 纵深带正中那一排的地面线（屏幕 y） */
  gyMid = 0;
  camX = 0;
  zoom = 1;
  /** zoom=1 时正中排每 H 的像素数 */
  unitPx = 44;

  private f = 44;
  private bandA = 384;

  constructor(w: number, h: number, camX = 0) {
    this.setLayout(w, h);
    this.camX = camX;
  }

  /** 改屏幕尺寸：定中线、地面线与基准比例。窄屏 1H≈44px（正中排），大屏略放大 */
  setLayout(w: number, h: number): void {
    this.w = w;
    this.h = h;
    this.cx = w / 2;
    this.gyMid = Math.round(h * 0.53);
    this.unitPx = clamp(w * 0.113, 44, 66);
    this.bandA = VIEW.bandPx / (K_NEAR - K_FAR);
    this.sync();
  }

  sync(): void {
    this.f = this.unitPx * this.zoom;
  }

  /** 第 y 排的透视系数：正中排＝1 */
  rowK(y: number): number {
    return KD / (VIEW.perspNear + VIEW.depth - y);
  }

  /** 第 y 排每 H 的像素数 */
  scale(y: number): number {
    return this.f * this.rowK(y);
  }

  /** 第 y 排的地面线（屏幕 y） */
  groundY(y: number): number {
    return this.gyMid + this.bandA * (this.rowK(y) - 1) * this.zoom;
  }

  /** 地面线上一点 (x, y, z) 的屏幕 x */
  x(wx: number, wy: number): number {
    return this.cx + ((wx - this.camX) + (wy - VIEW.depth / 2) * VIEW.slant) * this.f;
  }

  /** 地面线上一点 (x, y, z) 的屏幕 y */
  y(wy: number, wz: number): number {
    return this.groundY(wy) - wz * this.scale(wy);
  }

  /** 屏幕坐标 → 世界（取 z=0 的地面点）。超出纵深带也照样算，交给调用方钳制 */
  screenToWorld(sx: number, sy: number): { x: number; y: number } {
    const k = 1 + (sy - this.gyMid) / (this.bandA * this.zoom);
    const y = k <= 0.05 ? 40 : VIEW.perspNear + VIEW.depth - KD / k;
    const x = this.camX + (sx - this.cx) / this.f - (y - VIEW.depth / 2) * VIEW.slant;
    return { x, y };
  }

  /** 当前缩放下，纵深带两端的可见世界 x 范围 */
  viewHalf(): number {
    return this.w / 2 / this.f;
  }

  /** 派生一块局部投影：比例、透视、缩放都相同，只换原点——给"画进离屏小图"的静物用。
   *  小图内用 world 坐标照常调用 x/y/groundY/scale，画完再按锚点贴回主屏。 */
  derive(cx: number, gyMid: number, camX: number, zoom = this.zoom): Projection {
    const p = new Projection(this.w, this.h, camX);
    p.cx = cx;
    p.gyMid = gyMid;
    p.unitPx = this.unitPx;
    p.bandA = this.bandA;
    p.zoom = zoom;
    p.sync();
    return p;
  }
}

/** 缩放闸门：捏合缩放期间缓存图按比例拉伸凑合着用，等缩放静止一小段时间再重画成清晰的原尺寸。
 *  返回 true 表示"这一帧该重建缓存了"（调用方重建后调 settle 记下新缩放） */
export class ZoomGate {
  private calm = 0;
  /** 缓存图当前的缩放 */
  zoom: number;
  constructor(zoom = 1) {
    this.zoom = zoom;
  }

  update(zoom: number, dt: number): boolean {
    if (Math.abs(zoom - this.zoom) <= 0.06) {
      this.calm = 0;
      return false;
    }
    this.calm += dt;
    return this.calm > 0.25;
  }

  settle(zoom: number): void {
    this.zoom = zoom;
    this.calm = 0;
  }

  /** 缓存图当前该按几倍贴（缓存缩放 → 实时缩放） */
  scale(zoom: number): number {
    return zoom / this.zoom;
  }
}

/** 相机：横向跟随战线，可外部指定焦点与缩放。平滑用指数趋近（帧率无关） */
export class Camera {
  x = 0;
  zoom: number = VIEW.defaultZoom;
  private tx = 0;
  private tz: number = VIEW.defaultZoom;
  private manual = false;
  private minX = -3;
  private maxX = 67;
  /** 还没出过第一帧：第一帧直接落到目标上，不从战场左端一路平移过来 */
  private first = true;

  /** 相机可到达的世界范围（战场两端各留一点余量） */
  setBounds(minX: number, maxX: number): void {
    this.minX = minX;
    this.maxX = maxX;
  }

  /** 自动跟随：每帧把战线位置交进来（manual 模式下忽略） */
  follow(focusX: number): void {
    if (!this.manual) this.tx = focusX;
  }

  /** 外部指定焦点与缩放：focusX 为 NaN 时交还给自动跟随；zoom<=0 或 NaN 时保持当前缩放 */
  set(focusX: number, zoom: number): void {
    if (Number.isNaN(focusX)) {
      this.manual = false;
    } else {
      this.manual = true;
      this.tx = focusX;
    }
    if (zoom > 0) this.tz = clamp(zoom, VIEW.zoomMin, VIEW.zoomMax);
  }

  targetZoom(): number {
    return this.tz;
  }

  /** 钳到战场范围内；视野比战场还宽时居中 */
  private clampX(x: number, proj: Projection): number {
    const margin = (VIEW.depth / 2) * VIEW.slant;
    const hw = proj.viewHalf() + margin;
    const lo = this.minX + hw;
    const hi = this.maxX - hw;
    if (lo > hi) return (this.minX + this.maxX) / 2;
    return clamp(x, lo, hi);
  }

  update(dt: number, proj: Projection): void {
    this.zoom += (this.tz - this.zoom) * approach(dt, 10);
    this.zoom = Math.abs(this.tz - this.zoom) < 0.0005 ? this.tz : this.zoom;
    proj.zoom = this.zoom;
    proj.sync();
    const target = this.clampX(this.tx, proj);
    if (this.first) {
      // 开场第一帧：镜头直接对准战线，没有"从远处飞过来"的一段
      this.first = false;
      this.zoom = this.tz;
      proj.sync();
      this.x = target;
    }
    this.x += (target - this.x) * approach(dt, 7);
    if (Math.abs(target - this.x) < 0.002) this.x = target;
    proj.camX = this.x;
  }
}
