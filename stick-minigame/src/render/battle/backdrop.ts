/* 背景层——天空、云、远山、近丘、中景、地面，按"越远越先画"叠起来，带视差（相机横移时远处的走得慢）。
   全部走离屏缓存：静态景每帧只做几次 drawImage，不在主循环里重画成千上万笔草。
   · 天空：整屏一张（随屏幕尺寸重建）。
   · 远山/近丘/中景：横向可平铺的小图，按视差系数循环贴。
   · 地面：世界锁定（视差 1）的平铺图，含纵深带与前景；它和单位一样要随缩放变大——
     捏合期间先把旧图拉伸凑合，等缩放静止（ZoomGate）再按新缩放重画成清晰的原尺寸。
   缩放对远景的影响打折扣（zoom 的低次幂）：拉远拉近时地面前景变得多、天边变得少，才像真的在推拉镜头。
   色调：白昼色板（scenery 的平涂色）画完后整屏过两道暮色分级（见 dusk）——薄雾降饱和、乘法压暗，
   与城镇街景共用同一套"土黄＋灰蓝"的暮色气质；景物的几何一处不动，单位层画在这之后，不受影响。 */

import type { BattleView } from "../battleView";
import { clearOffscreen, offscreen, offscreenDpr, type Offscreen } from "../canvas";
import { ZoomGate, type Projection } from "../camera";
import { drawEdgeProps } from "./edgeProps";
import { FORM, paintFarRidge, paintGround, paintHills, paintMid, paintSky } from "./scenery";
import { TAU, hash2 } from "../sketch";

type Form = BattleView["form"];
type Ctx = CanvasRenderingContext2D;

const TILE_W = 640;
const FAR_H = 190;
const HILL_H = 110;
const MID_H = 88;
/** 地面图的横向周期：16 个身高（按 zoom=1） */
const GROUND_W = 704;

/** 天空里的太阳（scenery.paintSky 画的那个）在天空小图里的位置与半径：暮色补光叠在同一处，只换色不挪位 */
const SUN_X = 0.8;
const SUN_Y = 0.2;
const SUN_R = 20;

/** 云朵小图：平涂的团，下沿压一层略深的当阴影。
    影子调成暖灰——叠在暮色分级下仍比云身暖，云底就带一圈晚照的暖边 */
function paintCloud(ctx: Ctx, w: number, h: number): void {
  const blobs = (dy: number, color: string): void => {
    ctx.fillStyle = color;
    ctx.beginPath();
    ctx.ellipse(w / 2, h - 13 + dy, 54, 16, 0, 0, TAU);
    ctx.moveTo(w / 2 + 16, 24 + dy);
    ctx.arc(w / 2 - 10, 24 + dy, 26, 0, TAU);
    ctx.moveTo(w / 2 + 43, 28 + dy);
    ctx.arc(w / 2 + 22, 28 + dy, 20, 0, TAU);
    ctx.moveTo(w / 2 - 20, 31 + dy);
    ctx.arc(w / 2 - 36, 31 + dy, 16, 0, TAU);
    ctx.fill();
  };
  blobs(2, "#c9a06a");
  blobs(0, "#f6ead4");
}

/** 天空小图：paintSky 的白昼底子＋暮色补光。
    午后的太阳该发暖黄而不是发白，于是同位置压一层暖光并把日盘染黄；暖光罩满原来的白晕，
    免得分级后留下一圈发灰的光环。云在天空之后画，不受这层影响 */
function paintDuskSky(ctx: Ctx, w: number, h: number): void {
  paintSky(ctx, w, h);
  const sx = w * SUN_X;
  const sy = h * SUN_Y;
  const r = Math.max(SUN_R * 2, Math.min(w, h) * 0.34);
  const glow = ctx.createRadialGradient(sx, sy, SUN_R, sx, sy, r);
  glow.addColorStop(0, "rgba(255, 208, 138, 0.78)");
  glow.addColorStop(0.4, "rgba(255, 194, 126, 0.50)");
  glow.addColorStop(0.75, "rgba(252, 186, 128, 0.22)");
  glow.addColorStop(1, "rgba(252, 186, 128, 0)");
  ctx.fillStyle = glow;
  ctx.fillRect(0, 0, w, h);
  // 日盘上再薄薄压一层暖金：压成比光晕略亮的一小块，别让它看起来像个暗洞
  const disc = ctx.createRadialGradient(sx, sy, 0, sx, sy, SUN_R);
  disc.addColorStop(0, "rgba(255, 236, 178, 0.62)");
  disc.addColorStop(1, "rgba(255, 208, 132, 0.30)");
  ctx.beginPath();
  ctx.arc(sx, sy, SUN_R, 0, TAU);
  ctx.fillStyle = disc;
  ctx.fill();
}

export class Backdrop {
  private w = 0;
  private sky: Offscreen | null = null;
  private far: Offscreen | null = null;
  private hills: Offscreen | null = null;
  private mid: Offscreen | null = null;
  private midKind = "";
  private cloud: Offscreen | null = null;
  private ground: Offscreen | null = null;
  /** 地面图对应的战形与屏幕，变了才重画 */
  private groundKey = "";
  /** 地面图上沿在其自身投影里的 y */
  private groundTop = 0;
  private gate = new ZoomGate();
  /** 暮色分级的两道渐变：随屏幕尺寸重建（见 dusk） */
  private duskKey = "";
  private duskMist: CanvasGradient | null = null;
  private duskShade: CanvasGradient | null = null;

  /** 屏幕尺寸变了：天空重建，地面作废 */
  resize(): void {
    this.sky = null;
    this.groundKey = "";
    this.duskKey = "";
  }

  private make(w: number, h: number, paint: (ctx: Ctx, w: number, h: number) => void, reuse?: Offscreen | null): Offscreen {
    const o = offscreen(w, h, offscreenDpr(), reuse ?? undefined);
    paint(o.ctx, w, h);
    return o;
  }

  /** 把一张平铺图沿屏幕横向循环贴满。baseY＝图的下沿贴在哪条屏幕线上；offset＝已随视差与缩放折算的横向位移 */
  private tile(ctx: Ctx, o: Offscreen, baseY: number, offset: number, s: number): void {
    const tw = o.w * s;
    const th = o.h * s;
    let off = offset % tw;
    if (off < 0) off += tw;
    // 横向位置对齐到设备像素：落在半个像素上整块图都会被重采样发虚，相邻两块清晰度就不一样了
    const dpr = o.canvas.width / o.w;
    const step = Math.max(1, Math.round(tw * dpr)) / dpr;
    for (let x = -Math.round(off * dpr) / dpr - step; x < this.w; x += step) ctx.drawImage(o.canvas, x, baseY - th, step + 1 / dpr, th);
  }

  draw(ctx: Ctx, proj: Projection, form: Form, wallX: number, time: number, dt: number): void {
    const w = proj.w;
    this.w = w;
    const zoom = proj.zoom;
    const base = proj.groundY(0);

    const skyH = proj.gyMid + 12;
    if (!this.sky || this.sky.w !== w || this.sky.h !== skyH) this.sky = this.make(w, skyH, paintDuskSky, this.sky);
    ctx.drawImage(this.sky.canvas, 0, 0, w, skyH);

    // 云：极慢的视差＋随时间飘
    this.cloud ??= this.make(150, 64, paintCloud);
    const cloudW = 150;
    for (let i = 0; i < 5; i++) {
      const span = w + cloudW * 2;
      let x = (hash2(i, 61) * span + time * (5 + hash2(i, 62) * 5) - proj.camX * 1.4) % span;
      if (x < 0) x += span;
      ctx.drawImage(this.cloud.canvas, x - cloudW, 36 + hash2(i, 63) * (proj.gyMid * 0.5), cloudW, 64);
    }

    this.far ??= this.make(TILE_W, FAR_H, paintFarRidge);
    this.hills ??= this.make(TILE_W, HILL_H, paintHills);
    const sFar = Math.pow(zoom, 0.45);
    const sHill = Math.pow(zoom, 0.7);
    const sMid = Math.pow(zoom, 0.85);
    this.tile(ctx, this.far, base + 2, proj.camX * proj.unitPx * 0.05 * sFar, sFar);
    this.tile(ctx, this.hills, base + 2, proj.camX * proj.unitPx * 0.16 * sHill, sHill);
    const kind = FORM[form].mid;
    if (!this.mid || this.midKind !== kind) {
      this.mid = this.make(TILE_W, MID_H, (c, mw, mh) => paintMid(c, mw, mh, kind), this.mid);
      this.midKind = kind;
    }
    this.tile(ctx, this.mid, base + 2, proj.camX * proj.unitPx * 0.42 * sMid, sMid);

    drawEdgeProps(ctx, proj, form, wallX, time);
    this.drawGround(ctx, proj, form, zoom, dt);
    this.dusk(ctx, proj);
  }

  /** 暮色分级：景物画完后整屏过两道叠加，只调色、不动任何几何。
      ① 薄雾（source-over）：天顶一层冷雾、贴地一线暖光，整幅往低饱和的土黄/灰蓝上拉；
      ② 压暗（multiply）：竖渐变，天顶几乎不动，越往近景越沉一档。
      渐变只在屏幕尺寸变化时重建；每帧固定两次 fillRect。 */
  private dusk(ctx: Ctx, proj: Projection): void {
    const key = `${proj.w}|${proj.h}|${proj.gyMid}`;
    // 地平线在屏幕高度里的位置：地平线以上是雾与天光，以下是地面
    const hz = proj.gyMid / proj.h;
    if (key !== this.duskKey) {
      this.duskKey = key;
      // ① 薄雾：天顶灰蓝 → 山脊一带淡青 → 地平线一线暖沙 → 地面暖灰
      const mist = ctx.createLinearGradient(0, 0, 0, proj.h);
      mist.addColorStop(0, "rgba(126, 150, 190, 0.54)");
      mist.addColorStop(hz * 0.55, "rgba(150, 168, 190, 0.46)");
      mist.addColorStop(Math.max(0, hz - 0.06), "rgba(202, 214, 224, 0.50)");
      mist.addColorStop(hz, "rgba(246, 210, 160, 0.50)");
      mist.addColorStop(Math.min(1, hz + 0.06), "rgba(214, 190, 156, 0.26)");
      mist.addColorStop(Math.min(1, hz + 0.28), "rgba(172, 168, 144, 0.16)");
      mist.addColorStop(1, "rgba(126, 132, 110, 0.14)");
      this.duskMist = mist;
      // ② 压暗：天顶轻、地面重；贴地平线那一段留一点暖，余晖落在地面上
      const shade = ctx.createLinearGradient(0, 0, 0, proj.h);
      shade.addColorStop(0, "rgba(238, 240, 246, 0.24)");
      shade.addColorStop(hz, "rgba(242, 228, 204, 0.30)");
      shade.addColorStop(Math.min(1, hz + 0.14), "rgba(184, 186, 168, 0.38)");
      shade.addColorStop(1, "rgba(138, 146, 126, 0.50)");
      this.duskShade = shade;
    }
    ctx.save();
    ctx.fillStyle = this.duskMist!;
    ctx.fillRect(0, 0, proj.w, proj.h);
    ctx.globalCompositeOperation = "multiply";
    ctx.fillStyle = this.duskShade!;
    ctx.fillRect(0, 0, proj.w, proj.h);
    ctx.restore();
  }

  private drawGround(ctx: Ctx, proj: Projection, form: Form, zoom: number, dt: number): void {
    const key = `${form}|${proj.w}|${proj.h}|${proj.unitPx}`;
    const keyChanged = key !== this.groundKey;
    // 换战形或换屏幕：直接按当前缩放重画，不必等缩放静止
    if (keyChanged) this.gate.settle(zoom);
    const rebuild = keyChanged || this.gate.update(zoom, dt) || !this.ground;
    if (rebuild) {
      this.gate.settle(zoom);
      // 小图自己的投影：与主屏同比例，横向原点在小图左上（camX=0）
      const tp = proj.derive(0, proj.gyMid, 0, zoom);
      const top = tp.groundY(0) - 6;
      const h = Math.max(8, proj.h - top + 8);
      this.ground = offscreen(GROUND_W, h, offscreenDpr(), this.ground ?? undefined);
      clearOffscreen(this.ground);
      paintGround(this.ground.ctx, tp, GROUND_W, h, top, form);
      this.groundTop = top;
      this.groundKey = key;
    }
    const o = this.ground;
    if (!o) return;
    const s = this.gate.scale(zoom);
    const top = proj.gyMid + (this.groundTop - proj.gyMid) * s;
    const tw = GROUND_W * s;
    const th = o.h * s;
    // 世界锁定的横向相位：按缓存时的缩放算（与单位同一把尺），再按 s 放大——地面与单位的横移严格同步
    const period = proj.unitPx * this.gate.zoom;
    const phase = (((proj.camX * period) % GROUND_W) + GROUND_W) % GROUND_W;
    // 周期与位置都对齐到设备像素（见 tile()）
    const dpr = o.canvas.width / GROUND_W;
    const step = Math.max(1, Math.round(tw * dpr)) / dpr;
    let x = Math.round((proj.cx - phase * s) * dpr) / dpr;
    // 退到最左一块还露在屏内的图
    x -= Math.floor((x + step) / step) * step;
    for (; x < proj.w; x += step) ctx.drawImage(o.canvas, x, top, step + 1 / dpr, th);
    // 拉远后地面图盖不到屏幕底：用前景的底色补齐
    if (top + th < proj.h) {
      ctx.fillStyle = FORM[form].fore1;
      ctx.fillRect(0, top + th - 1, proj.w, proj.h - (top + th) + 2);
    }
  }
}
