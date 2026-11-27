/* 假画布——Node 里没有 DOM：给一个"什么都能调、什么都不画"的 2D 上下文，
   量宽按"字号×字数"估（汉字算一个字宽，别的算半个）。界面与场景的无头测试靠它跑真正的绘制代码。 */

type Store = Record<string | symbol, unknown>;

const fontSize = (font: unknown): number => Number(/(\d+(?:\.\d+)?)px/.exec(String(font))?.[1] ?? 10);

export function fakeCtx(): CanvasRenderingContext2D {
  const store: Store = {};
  const gradient = (): unknown => ({ addColorStop(): void {} });
  return new Proxy(store, {
    get(t, k) {
      if (k in t) return t[k];
      if (k === 'measureText') {
        return (text: string): { width: number } => {
          const n = [...String(text)].reduce((a, ch) => a + (ch.charCodeAt(0) > 0x2e7f ? 1 : 0.55), 0);
          return { width: n * fontSize(store.font) };
        };
      }
      if (k === 'createLinearGradient' || k === 'createRadialGradient' || k === 'createPattern') return gradient;
      if (k === 'getImageData') {
        return (_x: number, _y: number, w: number, h: number): { data: Uint8ClampedArray } => ({ data: new Uint8ClampedArray(Math.max(4, w * h * 4)) });
      }
      return (): void => undefined;
    },
    set(t, k, v) {
      t[k] = v;
      return true;
    },
  }) as unknown as CanvasRenderingContext2D;
}

export function fakeCanvas(): HTMLCanvasElement {
  const ctx = fakeCtx();
  const box = { x: 0, y: 0, left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0, toJSON: (): object => ({}) };
  return {
    width: 0,
    height: 0,
    style: {},
    getContext: () => ctx,
    addEventListener: (): void => undefined,
    removeEventListener: (): void => undefined,
    getBoundingClientRect: () => box,
  } as unknown as HTMLCanvasElement;
}
