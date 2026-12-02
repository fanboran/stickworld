/* 城镇场景——把城镇视图画成一条横版街景，并实现外壳的场景端口（ScenePort）。
   画的次序：天与地 → 产地 → 街上的建筑与工地 → 天黑压蓝、点灯 → 小人与特效（按纵深排）→ 记号与名字牌。
   墙脚线在街面后侧，小人在门前的活儿线上走动；纵深（y）是离墙脚线往街面方向的前后位置——越大越靠前，画得越靠下、略大。
   只读视图（TownView）与镜头指令，不碰游戏状态，自己不监听指针。 */

import { createSurface, destroySurface, resizeSurface, type Surface } from '@/render/canvas';
import type { PoseIn } from '@/render/stickman/anim';
import { contains, type Rect } from '@/ui/core/types';
import type { TownView } from '@/view/contracts';
import type { ScenePort } from '../ports';
import { drawAgent, drawFx, isWork, newUnit, type AgentRect, type Unit } from './townActors';
import { drawGround, drawSky, nightOf, type Painter } from './townBackdrop';
import { drawBuilding, drawConstruction } from './townBuildings';
import { SCENE_TOP, TownCamera } from './townCamera';
import { burstFx, constructionBar, dustFx, markers, type Burst, type Dust } from './townMarkers';
import { labels } from './sceneText';
import { drawSite } from './townSites';
import { drawProps } from './townProps';

interface Pickable {
  key: string;
  rect: Rect;
}

/** 产地的可点范围有多高（屏幕比例 k 的倍数）：从远处的坡顶到街面 */
const SITE_H = 70;
/** 算活动中心时，相隔多远还算"同一片"（H） */
const CLUSTER_W = 8;
/** 天色一轮昼夜走多少游戏时。游戏里一天只有 24 时（一分钟不到），天色要是跟着它转就会十几秒黑一次 */
const VISUAL_DAY = 360;

/** 活动中心：干着活的人最扎堆的那一片（相隔不到 CLUSTER_W 的算一片）。
    并列时偏向上一回选中的那片，免得两片人数一样时镜头来回跳。没人干活为 null＝回市政厅 */
export function activityOf(agents: TownView['agents'], prev: number | null): number | null {
  const workers = agents.filter(a => isWork(a.pose));
  let best = 0;
  let bestX: number | null = null;
  for (const a of workers) {
    let n = 0;
    let sum = 0;
    for (const b of workers) {
      if (Math.abs(b.x - a.x) >= CLUSTER_W) continue;
      n++;
      sum += b.x;
    }
    const keep = n === best && prev !== null && Math.abs(a.x - prev) < CLUSTER_W;
    if (n > best || keep) {
      best = n;
      bestX = sum / n;
    }
  }
  return bestX;
}

export class TownScene implements ScenePort {
  private surface: Surface;
  private cam: TownCamera;
  private view: TownView | null = null;
  private time = 0;
  private painter: Painter;
  private units = new Map<number, Unit>();
  private freshAt = new Map<string, number>();
  private bursts: Burst[] = [];
  /** 搭把手扬起的尘土（与庆祝光环分开攒，别互相挤掉） */
  private dusts: Dust[] = [];
  /** 上一帧选中的活动中心 */
  private activity: number | null = null;
  private pickables: Pickable[] = [];
  private agentRects: AgentRect[] = [];
  private pose: PoseIn = { anim: 'idle', t: 0, weapon: 'fist', shield: false, speed: 0, wx: 0, facing: 1, dt: 0, aim: 0.3 };
  private labelsOn = true;
  /** 名字牌的不透明度：收起与放出来都走约 0.15 秒的淡变，不闪 */
  private labelAlpha = 1;

  constructor(container: HTMLElement | null, w: number, h: number) {
    this.surface = createSurface(container, w, h);
    this.cam = new TownCamera(w, h);
    this.painter = {
      ctx: this.surface.ctx,
      w,
      h,
      top: SCENE_TOP,
      x: wx => this.cam.x(wx),
      camX: 0,
      px: 0,
      k: 0,
      gy: 0,
      time: 0,
      night: 0,
      lights: [],
    };
  }

  resize(w: number, h: number): void {
    resizeSurface(this.surface, w, h);
    this.cam.resize(w, h);
  }

  setView(view: TownView): void {
    this.view = view;
    // 走散的人多了就把他们的绘制状态还回去
    if (this.units.size > view.agents.length + 8) {
      const alive = new Set(view.agents.map(a => a.id));
      for (const id of [...this.units.keys()]) if (!alive.has(id)) this.units.delete(id);
    }
  }

  setCamera(focusX: number, zoom: number): void {
    this.cam.set(focusX, zoom);
  }

  panBy(dxScreen: number, dyScreen: number): void {
    this.cam.pan(dxScreen, dyScreen);
  }

  zoomAt(factor: number, sx: number, sy: number): void {
    this.cam.zoomAt(factor, sx, sy);
  }

  setAutoFollow(on: boolean): void {
    this.cam.setFollowing(on);
  }

  setLabelsVisible(on: boolean): void {
    this.labelsOn = on;
  }

  screenToWorld(sx: number, sy: number): { x: number; y: number } {
    return this.cam.screenToWorld(sx, sy);
  }

  /** 世界点 → 屏幕点（自动化验收定位用） */
  screenOf(wx: number, y = 0): { x: number; y: number } {
    return this.cam.screenOf(wx, y);
  }

  /** 某一格的中心世界 x（建筑按 key，产地按 `site:种类`） */
  private centerOf(key: string): number | null {
    const v = this.view;
    if (!v) return null;
    const b = v.buildings.find(s => s.key === key);
    if (b) return b.x + b.w / 2;
    const site = v.sites.find(s => `site:${s.kind}` === key);
    return site ? site.x + site.w / 2 : null;
  }

  /** 把镜头带到某一格 */
  focusOn(key: string): void {
    const c = this.centerOf(key);
    if (c !== null) this.cam.set(c, Number.NaN);
  }

  /** 在某一格上方炸一下（庆祝） */
  burst(key: string): void {
    const c = this.centerOf(key);
    if (c === null) return;
    this.bursts.push({ x: c, y: 3.6, at: this.time });
    if (this.bursts.length > 6) this.bursts.shift();
  }

  /** 在某一格脚下扬一把土（搭把手） */
  dust(key: string): void {
    const c = this.centerOf(key);
    if (c === null) return;
    this.dusts.push({ x: c, at: this.time });
    if (this.dusts.length > 6) this.dusts.shift();
  }

  /** 点到了哪：先小人（在建筑前面），再建筑与产地——后画的在上，倒着找 */
  pick(sx: number, sy: number): string | null {
    for (let i = this.agentRects.length - 1; i >= 0; i--) {
      const a = this.agentRects[i];
      if (sx >= a.x - a.r * 0.6 && sx <= a.x + a.r * 0.6 && sy >= a.y - a.r * 2.4 && sy <= a.y + a.r * 0.5) return `person:${a.id}`;
    }
    for (let i = this.pickables.length - 1; i >= 0; i--) {
      const p = this.pickables[i];
      if (contains(p.rect, sx, sy)) return p.key;
    }
    return null;
  }

  dispose(): void {
    destroySurface(this.surface);
    this.units.clear();
    this.view = null;
  }

  render(dt: number): void {
    this.time += dt;
    const s = this.surface;
    const ctx = s.ctx;
    ctx.setTransform(s.dpr, 0, 0, s.dpr, 0, 0);
    ctx.clearRect(0, 0, s.w, s.h);
    const v = this.view;
    if (!v) return;
    this.activity = activityOf(v.agents, this.activity);
    this.cam.activity(this.activity);
    this.cam.tick(dt, v.bounds);
    const cam = this.cam;
    const p = this.painter;
    p.w = s.w;
    p.h = s.h;
    p.camX = cam.camX;
    p.px = cam.px;
    p.k = cam.k;
    p.gy = cam.gy;
    p.time = this.time;
    // 一轮昼夜从清晨算起
    const dayPhase = (v.t / VISUAL_DAY) % 1;
    p.night = nightOf(dayPhase);
    p.lights.length = 0;
    this.pickables.length = 0;
    this.agentRects.length = 0;

    drawSky(p, dayPhase);
    drawGround(p);
    drawProps(p);
    for (const site of v.sites) {
      drawSite(p, site);
      // 名字牌写在街面以下（gy+39/46），命中也得盖到牌子；只到墙脚的话点牌子没反应
      this.pickables.push({ key: `site:${site.kind}`, rect: { x: cam.x(site.x), y: cam.gy - SITE_H * cam.k, w: site.w * cam.px, h: SITE_H * cam.k + 56 * cam.k } });
    }
    // 建筑的墙脚线比街面退后一点：人走在它们前面
    const base = cam.gy - 14 * cam.k;
    for (const b of v.buildings) {
      const x0 = cam.x(b.x + 0.3);
      const w = (b.w - 0.6) * cam.px;
      if (x0 > s.w + 60 * cam.k || x0 + w < -60 * cam.k) continue;
      const top = b.build ? drawConstruction(p, b, x0, base, w) : drawBuilding(p, b, x0, base, w);
      // 点建筑：从屋顶一直盖到名字牌的第二行（gy+53），牌子和墙脚都能点开面板
      this.pickables.push({ key: b.key, rect: { x: cam.x(b.x), y: top, w: b.w * cam.px, h: cam.gy + 58 * cam.k - top } });
      // 工地头顶的进度条单独算一块：点它就是搭把手（点脚手架本身还是开建筑面板）
      if (b.build) {
        const barY = cam.gy - 14 * cam.k - 3.6 * cam.px;
        const pad = 14 * cam.k;
        this.pickables.push({
          key: `build:${b.key}`,
          rect: { x: x0 - pad, y: barY - Math.max(30, 24 * cam.k), w: Math.max(48, w + pad * 2), h: Math.max(40, 32 * cam.k) },
        });
      }
      if (b.fresh) this.freshAt.set(b.key, this.time);
    }
    // 天黑：整幅压一层蓝，再把有人上工的窗单独点亮（连着一圈暖光）
    if (p.night > 0.01) {
      ctx.fillStyle = `rgba(28, 36, 66, ${p.night * 0.5})`;
      ctx.fillRect(0, 0, s.w, s.h);
    }
    for (const r of p.lights) {
      ctx.fillStyle = `rgba(255, 196, 90, ${0.2 * p.night})`;
      ctx.fillRect(r.x - 6 * cam.k, r.y - 6 * cam.k, r.w + 12 * cam.k, r.h + 12 * cam.k);
      ctx.fillStyle = '#ffd873';
      ctx.fillRect(r.x, r.y, r.w, r.h);
    }
    // 小人与特效按纵深排：远的先画
    const order = v.agents.map(a => ({ a, z: a.y * 1000 + a.x })).sort((m, n) => m.z - n.z);
    for (const { a } of order) {
      let u = this.units.get(a.id);
      if (!u) {
        u = newUnit(a);
        this.units.set(a.id, u);
      }
      const hit = drawAgent(p, a, u, dt, s.dpr, this.pose);
      if (hit) this.agentRects.push(hit);
    }
    for (const f of v.fx) drawFx(p, f);
    for (const b of v.buildings) {
      if (b.build) constructionBar(p, b);
      markers(p, b, base, this.freshAt);
    }
    burstFx(p, this.bursts);
    dustFx(p, this.dusts);
    this.labelAlpha += ((this.labelsOn ? 1 : 0) - this.labelAlpha) * Math.min(1, dt * 14);
    if (this.labelAlpha > 0.01) {
      ctx.globalAlpha = this.labelAlpha;
      labels(p, v);
      ctx.globalAlpha = 1;
    }
  }
}
