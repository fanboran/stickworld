/* 冒烟演示——验证截图链与设计令牌：字体、手绘面板、强调色按钮。
   截图: node scripts/shot.mjs --demo smoke */

import { COLOR, FONT, FONT_FAMILY, SKETCH } from "@/render/tokens";
import type { DemoModule } from "./devApp";

/** 手绘抖动：圆角矩形路径，每个顶点沿法线小幅摆动；seed 每 SKETCH.boil 秒重掷一次（沸腾） */
function sketchRoundRect(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number, amp: number, seed: number): void {
  const hash = (i: number): number => {
    const v = Math.sin(i * 127.1 + seed * 311.7) * 43758.5453;
    return v - Math.floor(v);
  };
  const pts: [number, number][] = [];
  const edge = (x0: number, y0: number, x1: number, y1: number, n: number): void => {
    for (let i = 0; i < n; i++) {
      const t = i / n;
      pts.push([x0 + (x1 - x0) * t, y0 + (y1 - y0) * t]);
    }
  };
  edge(x + r, y, x + w - r, y, Math.max(2, Math.round(w / 14)));
  edge(x + w, y + r, x + w, y + h - r, Math.max(2, Math.round(h / 14)));
  edge(x + w - r, y + h, x + r, y + h, Math.max(2, Math.round(w / 14)));
  edge(x, y + h - r, x, y + r, Math.max(2, Math.round(h / 14)));
  ctx.beginPath();
  pts.forEach(([px, py], i) => {
    const jx = (hash(i * 2) - 0.5) * 2 * amp;
    const jy = (hash(i * 2 + 1) - 0.5) * 2 * amp;
    if (i === 0) ctx.moveTo(px + jx, py + jy);
    else ctx.lineTo(px + jx, py + jy);
  });
  ctx.closePath();
}

const mod: DemoModule = {
  mount(root, opts) {
    const canvas = document.createElement("canvas");
    canvas.width = opts.w;
    canvas.height = opts.h;
    canvas.style.width = "100%";
    canvas.style.height = "100%";
    root.appendChild(canvas);
    const ctx = canvas.getContext("2d")!;

    const draw = (t: number): void => {
      const { w, h } = opts;
      const sky = ctx.createLinearGradient(0, 0, 0, h);
      sky.addColorStop(0, "#f6d9a0");
      sky.addColorStop(0.55, "#e9b36a");
      sky.addColorStop(1, "#b97a3c");
      ctx.fillStyle = sky;
      ctx.fillRect(0, 0, w, h);

      // 黑玻璃面板
      ctx.fillStyle = COLOR.windowBg;
      sketchRoundRect(ctx, 24, 180, w - 48, 300, 6, SKETCH.wobblePanel, Math.floor(t / SKETCH.boil));
      ctx.fill();
      ctx.strokeStyle = COLOR.borderPanel;
      ctx.lineWidth = SKETCH.lineWidth;
      ctx.stroke();

      ctx.textBaseline = "top";
      ctx.textAlign = "left";
      ctx.fillStyle = COLOR.text;
      ctx.font = `${FONT.title}px ${FONT_FAMILY.hand}`;
      ctx.fillText("火柴人小城", 44, 204);
      ctx.font = `${FONT.body}px ${FONT_FAMILY.hand}`;
      ctx.fillStyle = COLOR.textDim;
      ctx.fillText("放置 · 模拟经营 · 自动战斗", 44, 240);
      ctx.font = `${FONT.hud}px ${FONT_FAMILY.hand}`;
      ctx.fillStyle = COLOR.text;
      ctx.fillText("原木 30  铁矿 0  农作物 30", 44, 276);
      ctx.font = `${FONT.hud}px ${FONT_FAMILY.round}`;
      ctx.fillStyle = COLOR.textDim;
      ctx.fillText("站酷快乐体对照 0123456789", 44, 306);

      // 主行动点：实底琥珀 + 墨字（亮底上强调色实体化）
      ctx.fillStyle = COLOR.accent;
      sketchRoundRect(ctx, 44, 380, w - 88, 44, 3, SKETCH.wobble, Math.floor(t / SKETCH.boil) + 7);
      ctx.fill();
      ctx.strokeStyle = COLOR.ink;
      ctx.stroke();
      ctx.fillStyle = COLOR.accentText;
      ctx.font = `${FONT.hud}px ${FONT_FAMILY.hand}`;
      ctx.textAlign = "center";
      ctx.fillText("开始游戏", w / 2, 392);
      ctx.textAlign = "left";

      // 一个火柴人占位：验证比例与线条
      const cx = w / 2;
      const ground = 620;
      ctx.strokeStyle = COLOR.ink;
      ctx.lineWidth = 3;
      ctx.lineCap = "round";
      ctx.beginPath();
      ctx.arc(cx, ground - 96, 11, 0, Math.PI * 2);
      ctx.moveTo(cx, ground - 85);
      ctx.lineTo(cx, ground - 46);
      ctx.moveTo(cx, ground - 46);
      ctx.lineTo(cx - 13, ground);
      ctx.moveTo(cx, ground - 46);
      ctx.lineTo(cx + 13, ground);
      ctx.moveTo(cx - 18, ground - 62);
      ctx.lineTo(cx + 18, ground - 78);
      ctx.stroke();
    };
    draw(0);
    opts.onFrame((_dt, t) => draw(t));
  },
};

export default mod;
