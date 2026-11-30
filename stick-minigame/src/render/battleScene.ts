/* 战斗场景——渲染层对外的唯一入口。主循环（或适配层）每帧：setView(最新视图) → render(dt)。
   这里只做编排：相机 → 背景 → 障碍物缓存 → 单位收集 → 影子 → （障碍物条＋单位）按远近排序逐个画 → 箭 → 特效 → 头顶标记。
   渲染层不认识核心模拟：只认 battleView.ts 的视图模型。视觉用的时间分两种——
   · 视图时间：单位位置、动作进度、特效寿命，由视图给，倍速/暂停/定格都跟着它；
   · 实时间：线条沸腾、旗子飘动、闪白衰减、尸体淡出计时，用 render(dt) 累加，不受倍速影响。 */

import { drawArrows } from "./battle/arrows";
import { Backdrop } from "./battle/backdrop";
import { drawCapture, drawFx } from "./battle/fx";
import { Markers } from "./battle/markers";
import { ObstacleLayer } from "./battle/obstacles";
import { UnitLayer } from "./battle/units";
import type { BattleView } from "./battleView";
import { createSurface, destroySurface, resizeSurface } from "./canvas";
import { Camera, Projection } from "./camera";

export interface BattleScene {
  resize(w: number, h: number): void;
  /** 每帧喂最新视图 */
  setView(view: BattleView): void;
  /** 画一帧。dt＝距上一帧的秒数（实时间） */
  render(dt: number): void;
  /** 外部指定镜头：focusX＝镜头对准的世界 x，zoom＝缩放（约 0.7~1.7）。
   *  focusX 传 NaN 交还给自动跟随战线；zoom 传 0 或 NaN 保持当前缩放 */
  setCamera(focusX: number, zoom: number): void;
  /** 屏幕坐标（逻辑像素）→ 世界地面坐标 */
  screenToWorld(sx: number, sy: number): { x: number; y: number };
  dispose(): void;
}

const MAX_ITEMS = 256;
/** 序列项的编码：小于 MAX_ITEMS 的是障碍物条，否则减去 MAX_ITEMS 是单位序号 */
const UNIT_BIT = 0x10000;

export function createBattleScene(container: HTMLElement | null, opts: { w: number; h: number }): BattleScene {
  const surface = createSurface(container, opts.w, opts.h);
  const proj = new Projection(opts.w, opts.h, 28);
  const camera = new Camera();
  const backdrop = new Backdrop();
  const obstacles = new ObstacleLayer();
  const units = new UnitLayer();
  const markers = new Markers();
  let view: BattleView | null = null;
  let time = 0;
  let lastLength = -1;
  const keys = new Float32Array(MAX_ITEMS + 160);
  const order = new Int32Array(MAX_ITEMS + 160);

  const resize = (w: number, h: number): void => {
    if (!resizeSurface(surface, w, h)) return;
    proj.setLayout(w, h);
    backdrop.resize();
    obstacles.resize();
  };

  const render = (dt: number): void => {
    const { ctx, dpr, w, h } = surface;
    time += Math.min(dt, 0.1);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.globalAlpha = 1;
    if (!view) {
      ctx.fillStyle = "#0b0c10";
      ctx.fillRect(0, 0, w, h);
      return;
    }
    if (view.length !== lastLength) {
      camera.setBounds(-2, view.length + 2);
      lastLength = view.length;
    }
    camera.follow(units.focus(view));
    camera.update(dt, proj);
    ctx.lineCap = "round";
    ctx.lineJoin = "round";

    backdrop.draw(ctx, proj, view.form, wallX(view), time, dt);
    obstacles.prepare(view, proj, dt);
    markers.reset();
    units.prepare(view, proj, time, dt, markers);
    units.drawShadows(ctx, view);

    // 障碍物条与单位并成一张远近序列（序键＝所在的排 y，小＝远＝先画）
    let n = 0;
    for (let i = 0; i < obstacles.n && n < MAX_ITEMS; i++) {
      keys[n] = obstacles.key[i];
      order[n] = i;
      n++;
    }
    for (let k = 0; k < units.n && n < order.length; k++) {
      keys[n] = units.key[k];
      order[n] = UNIT_BIT | k;
      n++;
    }
    // 插入排序：逐帧之间序列基本有序，近似线性
    for (let i = 1; i < n; i++) {
      const o = order[i];
      const key = keys[i];
      let j = i - 1;
      while (j >= 0 && keys[j] > key) {
        keys[j + 1] = keys[j];
        order[j + 1] = order[j];
        j--;
      }
      keys[j + 1] = key;
      order[j + 1] = o;
    }
    for (let i = 0; i < n; i++) {
      const o = order[i];
      if (o < MAX_ITEMS) {
        obstacles.drawCut(ctx, o, dpr, proj.zoom);
        // 城门的各条都贴完后、身前的人画之前，补上门上的裂纹
        if (obstacles.isGateCutEnd(o)) obstacles.drawGateCracks(ctx, proj, o);
      } else {
        units.drawUnit(ctx, o - UNIT_BIT, view, dpr, time, dt);
      }
    }

    obstacles.drawGateBar(ctx, proj, view);
    drawArrows(ctx, proj, view.arrows);
    drawFx(ctx, view, proj);
    drawCapture(ctx, view, proj, time);
    markers.draw(ctx, time);
  };

  return {
    resize,
    setView: v => {
      view = v;
    },
    render,
    setCamera: (focusX, zoom) => camera.set(focusX, zoom),
    screenToWorld: (sx, sy) => proj.screenToWorld(sx, sy),
    dispose: () => {
      view = null;
      destroySurface(surface);
    },
  };
}

/** 城墙在世界里的 x；没有城墙（野战/营地/城镇）返回 NaN */
function wallX(view: BattleView): number {
  for (const ob of view.obstacles) if (ob.kind === "wall") return ob.x;
  return NaN;
}
