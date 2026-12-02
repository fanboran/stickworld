/* 滚动物理——纯逻辑，不认识画布。ScrollView（widgets/scroll.ts）每帧把视口高与内容高
   告诉它、把手指位移喂给它，它只维护一个 offset（内容被卷上去的像素数）。

   手感口径（对齐手机原生列表）：
   - 拖动跟手；越过两端后手指要走更多路才多露一点（越界阻尼），松手回弹；
   - 松手带惯性，速度按指数衰减，不做回弹过冲；
   - 回弹与惯性都是"趋近"而不是弹跳——动效纪律里只做透明度与位移，不做 bounce。 */

import { approach, clamp } from "./types";

/** 越界阻尼常数：越界量 = d * x / (d + x)，x 为手指越界后的行程。60 时行程 60px 只露 30px */
const OVER_D = 60;
/** 惯性衰减率：每秒速度降到 e^-2.4 ≈ 9% */
const FRICTION = 2.4;
/** 低于这个速度就停 */
const STOP_V = 8;

const damp = (x: number): number => (x < 0 ? -1 : 1) * (OVER_D * Math.abs(x)) / (OVER_D + Math.abs(x));
const undamp = (d: number): number => (d < 0 ? -1 : 1) * (OVER_D * Math.abs(d)) / Math.max(1, OVER_D - Math.abs(d));

export class ScrollState {
  /** 内容被卷上去的距离（像素）；可为负或超 max＝正处于越界回弹中 */
  offset = 0;
  /** 惯性速度（px/s）；正值＝继续往上卷 */
  vel = 0;
  contentH = 0;
  viewH = 0;
  /** 视口的屏幕矩形（滚动条画在它右缘） */
  view: { x: number; y: number; w: number; h: number } | null = null;
  /** 有手指按着 */
  dragging = false;
  /** 滚动条可见度 0..1 */
  bar = 0;
  /** 告诉别人"我这次是真的在滚"：供滚动条、边缘渐隐、测试钩子读取 */
  moving = false;
  /** ensureVisible 的目标（拖动即取消） */
  private target: number | null = null;
  private trail: number[] = [];

  /** 最多能卷多少 */
  get max(): number {
    return Math.max(0, this.contentH - this.viewH);
  }

  get over(): number {
    return this.offset - clamp(this.offset, 0, this.max);
  }

  /** 手指落下：清掉惯性，开始记录轨迹 */
  beginDrag(time: number): void {
    this.dragging = true;
    this.vel = 0;
    this.target = null;
    this.trail.length = 0;
    this.trail.push(time, this.offset);
  }

  /** 手指移动 delta 像素（沿滚动轴，向下为正）。越界部分按阻尼计入 */
  drag(delta: number): void {
    const max = this.max;
    const before = this.offset;
    const raw = before - delta;
    if (raw >= 0 && raw <= max) {
      this.offset = raw;
    } else {
      // 换算出手指在界外的行程，加上这一步，再阻尼回越界量
      const bound = before < 0 ? 0 : before > max ? max : raw < 0 ? 0 : max;
      const travel = undamp(before - bound) - delta;
      this.offset = bound + damp(travel);
    }
  }

  /** 记一笔轨迹（估速度用） */
  sample(time: number): void {
    const t = this.trail;
    t.push(time, this.offset);
    while (t.length > 2 && time - t[0] > 0.1) t.splice(0, 2);
  }

  /** 手指抬起：按最近 0.1 秒的位移给惯性；正在越界则不给 */
  endDrag(time: number): void {
    this.dragging = false;
    const t = this.trail;
    this.vel = 0;
    if (t.length >= 4) {
      const dt = time - t[0];
      if (dt > 0.012) this.vel = clamp((this.offset - t[1]) / dt, -5000, 5000);
    }
    if (this.offset < 0 || this.offset > this.max) this.vel = 0;
  }

  /** 惯性滚动到某个位置（"直达问题处"）；拖动会取消 */
  ensureVisible(top: number, bottom: number): void {
    const max = this.max;
    let to = this.offset;
    if (top < this.offset) to = top;
    else if (bottom > this.offset + this.viewH) to = bottom - this.viewH;
    this.target = clamp(to, 0, max);
    this.vel = 0;
  }

  /** 每帧推进：惯性、回弹、滚动条淡入淡出 */
  update(dt: number): void {
    if (this.target !== null && !this.dragging) {
      this.offset = approach(this.offset, this.target, 16, dt);
      if (Math.abs(this.offset - this.target) < 0.5) {
        this.offset = this.target;
        this.target = null;
      }
    } else if (!this.dragging) {
      if (this.offset < 0 || this.offset > this.max) {
        const edge = clamp(this.offset, 0, this.max);
        this.offset = approach(this.offset, edge, 18, dt);
        if (Math.abs(this.offset - edge) < 0.4) this.offset = edge;
        this.vel = 0;
      } else if (Math.abs(this.vel) > STOP_V) {
        this.offset += this.vel * dt;
        this.vel *= Math.exp(-FRICTION * dt);
        // 冲过头一点再弹回：惯性带出的小越界交给上面的回弹分支
        if (this.offset < -OVER_D * 0.5 || this.offset > this.max + OVER_D * 0.5) this.vel = 0;
      } else {
        this.vel = 0;
      }
    }
    this.moving = this.dragging || Math.abs(this.vel) > STOP_V || this.over !== 0 || this.target !== null;
    this.bar = approach(this.bar, this.moving ? 1 : 0, this.moving ? 16 : 5, dt);
  }

  /** 把偏移对齐到设备像素格：滚动中的文字不因亚像素位置发虚 */
  snapped(dpr: number): number {
    return Math.round(this.offset * dpr) / dpr;
  }
}
