/* 手势路由——把指针事件翻译成场景听得懂的三句话：拖了多少、以哪点为中心放大几倍、在哪里点了一下。
   不认识 DOM：外壳把指针事件喂进来，场景实现 Sink。单指＝拖动或点按，双指＝捏合缩放（捏合会取消点按）。 */

export interface GestureSink {
  pan(dx: number, dy: number): void;
  /** 以屏幕点 (cx, cy) 为中心放大 factor 倍（小于 1＝缩小） */
  zoom(factor: number, cx: number, cy: number): void;
  tap(x: number, y: number): void;
}

interface Pt {
  x: number;
  y: number;
}

const dist = (a: Pt, b: Pt): number => Math.max(1, Math.hypot(a.x - b.x, a.y - b.y));

export class Gestures {
  private pts = new Map<number, Pt>();
  private sx = 0;
  private sy = 0;
  private startAt = 0;
  private moved = false;

  constructor(
    private sink: GestureSink,
    /** 挪动超过这么多像素就不算点按 */
    private slop = 8,
    /** 按下到抬起超过这么多毫秒不算点按 */
    private maxTapMs = 350,
  ) {}

  /** 这根手指是不是按在场景上（不在的，说明被界面吃掉了） */
  has(id: number): boolean {
    return this.pts.has(id);
  }

  down(id: number, x: number, y: number, t: number): void {
    if (this.pts.size === 0) {
      this.sx = x;
      this.sy = y;
      this.startAt = t;
      this.moved = false;
    } else {
      // 第二根手指落下：这是捏合，不是点按
      this.moved = true;
    }
    this.pts.set(id, { x, y });
  }

  move(id: number, x: number, y: number): void {
    const self = this.pts.get(id);
    if (!self) return;
    const other = this.other(id);
    if (other) {
      // 捏合：两指中点跟着手指走，两指间距的变化就是缩放
      const before = dist(self, other);
      const mx = (self.x + other.x) / 2;
      const my = (self.y + other.y) / 2;
      this.pts.set(id, { x, y });
      this.sink.zoom(dist({ x, y }, other) / before, (x + other.x) / 2, (y + other.y) / 2);
      this.sink.pan((x + other.x) / 2 - mx, (y + other.y) / 2 - my);
      return;
    }
    const dx = x - this.sx;
    const dy = y - this.sy;
    if (!this.moved && Math.hypot(dx, dy) <= this.slop) return;
    // 刚越过阈值的那一下把之前攒的位移一起交出去，画面不会跳
    if (!this.moved) {
      this.moved = true;
      this.sink.pan(dx, dy);
    } else {
      this.sink.pan(x - self.x, y - self.y);
    }
    this.pts.set(id, { x, y });
  }

  up(id: number, x: number, y: number, t: number): void {
    if (!this.pts.delete(id)) return;
    if (this.pts.size === 0) {
      if (!this.moved && t - this.startAt <= this.maxTapMs) this.sink.tap(x, y);
      return;
    }
    // 捏合后还剩一根手指：它重新起算，抬起时不算点按
    this.moved = true;
    const rest = this.other(id);
    if (rest) {
      this.sx = rest.x;
      this.sy = rest.y;
    }
  }

  cancel(id: number): void {
    this.pts.delete(id);
    this.moved = true;
  }

  /** 桌面滚轮：以指针所在点为中心缩放 */
  wheel(deltaY: number, x: number, y: number): void {
    this.sink.zoom(deltaY < 0 ? 1.12 : 1 / 1.12, x, y);
  }

  /** 除 id 之外的另一根手指 */
  private other(id: number): Pt | null {
    for (const [key, pt] of this.pts) if (key !== id) return pt;
    return null;
  }
}
