/* 图标垫边——深色底上的浅色剪影边：第一次画的时候在离屏画布上合成一张"外扩一圈的剪影＋原图盖回正中"，
   之后每帧只画这一张，并且矩形按比例外扩、原图落回原位。平台没给离屏画布就画原图。
   假加载器同步回图（比框架记下图片还早——垫边因此放在第一次画的时候做），假画布记下每一次调用。 */

import { afterEach, describe, expect, it } from 'vitest';
import { RIM_RATIO, drawIcon, registerVectorIcon, setIconCanvasFactory, setIconLoader, type IconImage } from '@/ui/draw/icons';

type Call = { k: string; args: unknown[] };

/** 记调用的上下文：方法调用与属性赋值都按先后记下来（赋值的键前带一个 = 号） */
function recorder(): { ctx: CanvasRenderingContext2D; calls: Call[] } {
  const calls: Call[] = [];
  const store: Record<string | symbol, unknown> = {};
  const ctx = new Proxy(store, {
    get(t, k) {
      if (k in t) return t[k];
      return (...args: unknown[]) => {
        calls.push({ k: String(k), args });
      };
    },
    set(t, k, v) {
      calls.push({ k: `=${String(k)}`, args: [v] });
      t[k] = v;
      return true;
    },
  }) as unknown as CanvasRenderingContext2D;
  return { ctx, calls };
}

const IMG = { naturalWidth: 64, naturalHeight: 64 } as unknown as IconImage;
const BOX = { x: 10, y: 20, w: 30, h: 30 };
/** 64 像素的原图上，边的粗细取到半像素档 */
const RIM = 2;
const PAD = RIM / 64;

/** 同步回图的加载器：done 在返回图片之前就调了 */
function loadOk(): void {
  setIconLoader((_src, done) => {
    done(true);
    return IMG;
  });
}

/** 给一个离屏画布工厂，返回它记下的调用与要来的尺寸 */
function canvasFactory(): { sprite: Call[]; made: Array<[number, number]> } {
  const sprite = recorder();
  const made: Array<[number, number]> = [];
  setIconCanvasFactory((w, h) => {
    made.push([w, h]);
    return { canvas: {} as IconImage, ctx: sprite.ctx };
  });
  return { sprite: sprite.calls, made };
}

const draws = (calls: Call[]): Call[] => calls.filter((c) => c.k === 'drawImage');

afterEach(() => {
  setIconLoader(null);
  setIconCanvasFactory(null);
});

describe('图标垫边', () => {
  it('第一次画：剪影沿圆周外扩一圈 → 染成一个颜色 → 原图盖回正中', () => {
    loadOk();
    const { sprite, made } = canvasFactory();
    const screen = recorder();
    drawIcon(screen.ctx, '木炭', BOX, 0);

    expect(made).toEqual([[64 + RIM * 2, 64 + RIM * 2]]);
    const ring = draws(sprite).slice(0, 16);
    expect(ring).toHaveLength(16);
    const angles = new Set<number>();
    for (const c of ring) {
      const [img, x, y, w, h] = c.args as [IconImage, number, number, number, number];
      expect(img).toBe(IMG);
      expect([w, h]).toEqual([64, 64]);
      // 每一份都以 (RIM, RIM) 为圆心、RIM 为半径落笔，十六份铺满一圈
      const dx = x - RIM;
      const dy = y - RIM;
      expect(Math.hypot(dx, dy)).toBeCloseTo(RIM, 6);
      angles.add(Math.round(Math.atan2(dy, dx) * 1000));
    }
    expect(angles.size).toBe(16);

    const ops = sprite.map((c) => c.k);
    expect(ops.slice(0, 16).every((k) => k === 'drawImage')).toBe(true);
    expect(sprite[16]).toEqual({ k: '=globalCompositeOperation', args: ['source-in'] });
    expect(sprite[17]?.k).toBe('=fillStyle');
    expect(sprite[18]).toEqual({ k: 'fillRect', args: [0, 0, 64 + RIM * 2, 64 + RIM * 2] });
    expect(sprite[19]).toEqual({ k: '=globalCompositeOperation', args: ['source-over'] });
    expect(draws(sprite)[16]).toEqual({ k: 'drawImage', args: [IMG, RIM, RIM, 64, 64] });
  });

  it('画的时候矩形四边按比例外扩：浅色边落在原矩形外面，原图落回原位', () => {
    loadOk();
    canvasFactory();
    const screen = recorder();
    drawIcon(screen.ctx, '木炭', BOX, 0);

    const [c] = draws(screen.calls);
    expect(screen.calls).toHaveLength(1);
    const [, x, y, w, h] = c!.args as [IconImage, number, number, number, number];
    expect(x).toBeCloseTo(BOX.x - BOX.w * PAD, 9);
    expect(y).toBeCloseTo(BOX.y - BOX.h * PAD, 9);
    expect(w).toBeCloseTo(BOX.w * (1 + PAD * 2), 9);
    expect(h).toBeCloseTo(BOX.h * (1 + PAD * 2), 9);
  });

  it('合成只做一次：第二帧起不再要离屏画布', () => {
    loadOk();
    const { made } = canvasFactory();
    const screen = recorder();
    drawIcon(screen.ctx, '木炭', BOX, 0);
    drawIcon(screen.ctx, '木炭', { ...BOX, x: 50 }, 0);
    drawIcon(screen.ctx, '木炭', { ...BOX, x: 90 }, 0);

    expect(made).toHaveLength(1);
    expect(draws(screen.calls)).toHaveLength(3);
  });

  it('边的粗细跟原图边长走：占原图边长的固定比例', () => {
    expect(RIM).toBe(Math.max(1, Math.round(64 * RIM_RATIO * 2) / 2));
  });

  it('平台没给离屏画布：画原图，矩形不动', () => {
    loadOk();
    const screen = recorder();
    drawIcon(screen.ctx, '木炭', BOX, 0);
    expect(screen.calls).toEqual([{ k: 'drawImage', args: [IMG, 10, 20, 30, 30] }]);
  });

  it('离屏画布工厂拿不到画布：同样画原图', () => {
    loadOk();
    setIconCanvasFactory(() => null);
    const screen = recorder();
    drawIcon(screen.ctx, '木炭', BOX, 0);
    expect(screen.calls).toEqual([{ k: 'drawImage', args: [IMG, 10, 20, 30, 30] }]);
  });

  it('换了工厂就清缓存：新工厂造的合成图顶替旧的', () => {
    loadOk();
    const first = canvasFactory();
    const screen = recorder();
    drawIcon(screen.ctx, '木炭', BOX, 0);
    const second = canvasFactory();
    drawIcon(screen.ctx, '木炭', BOX, 0);

    expect(first.made).toHaveLength(1);
    expect(second.made).toHaveLength(1);
  });

  it('缺图回退：成品加载不了，登记了同名矢量就画矢量', () => {
    const drawn: unknown[][] = [];
    setIconLoader((_src, done) => {
      done(false);
      return null;
    });
    registerVectorIcon('木桶', (_ctx, cx, cy, r) => {
      drawn.push([cx, cy, r]);
    });
    const screen = recorder();
    drawIcon(screen.ctx, '木桶', BOX, 0);

    expect(drawn).toEqual([[BOX.x + BOX.w / 2, BOX.y + BOX.h / 2, BOX.w / 2]]);
    expect(draws(screen.calls)).toHaveLength(0);
  });
});
