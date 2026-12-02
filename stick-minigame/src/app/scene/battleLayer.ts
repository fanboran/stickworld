/* 战斗演出层——把核心编排出来的一场仗铺在城镇画面上逐帧演，演完把真结算交回外壳回账。
   它夹在城镇场景与界面之间：Web 端自建一层画布（z-index 低于界面），小游戏端与城镇共用上屏画布；
   本层不碰游戏状态，只认 BattleSpec 与渲染视图；跳过＝同一 spec 快进到底，结果仍是确定性模拟的结算。 */

import { createBattle, endBattle, headcount, runBattle, settle, step, type BattleResult, type BattleState } from '@/core/battle';
import { createBattleScene, type BattleScene } from '@/render/battleScene';
import type { BattleHud, BattleMovie, BattlePort } from '../ports';
import { battleViewOf, type DeadSince } from './battleFromCore';

/** 演出倍速：模拟按两倍走，一仗十来秒看完（跳过钮随时可走） */
const SPEED = 2;
/** 分出胜负后定格多久再弹战报（实时间秒）：让最后几具尸体落定 */
const FREEZE = 1.1;

export class BattleLayer implements BattlePort {
  private scene: BattleScene | null = null;
  private state: BattleState | null = null;
  private dead: DeadSince = new Map();
  private movie: BattleMovie | null = null;
  private acc = 0;
  /** 已分胜负后的定格倒计时；<0＝还没到 */
  private freeze = -1;
  private layer: HTMLElement | null = null;
  private w: number;
  private h: number;

  /** root＝Web 的舞台（自建一层画布）；小游戏端传 null，与城镇共用主画布 */
  constructor(root: HTMLElement | null, w: number, h: number) {
    this.w = w;
    this.h = h;
    if (root) {
      const el = root.ownerDocument.createElement('div');
      el.style.cssText = 'position:absolute;left:0;top:0;width:100%;height:100%;z-index:1;pointer-events:none;display:none';
      root.appendChild(el);
      this.layer = el;
    }
  }

  private sceneOf(): BattleScene {
    if (!this.scene) this.scene = createBattleScene(this.layer, { w: this.w, h: this.h });
    return this.scene;
  }

  play(movie: BattleMovie): void {
    this.movie = movie;
    this.state = createBattle(movie.spec);
    this.dead = new Map();
    this.acc = 0;
    this.freeze = -1;
    if (this.layer) this.layer.style.display = 'block';
    const scene = this.sceneOf();
    scene.setView(battleViewOf(this.state, this.dead));
    scene.render(0);
  }

  frame(dt: number): void {
    const movie = this.movie;
    const s = this.state;
    const scene = this.scene;
    if (!movie || !s || !scene) return;
    if (s.over) {
      if (this.freeze < 0) this.freeze = FREEZE;
      this.freeze -= dt;
      scene.setView(battleViewOf(s, this.dead));
      scene.render(dt);
      if (this.freeze <= 0) this.finish(settle(s));
      return;
    }
    this.acc += Math.min(dt, 0.1) * SPEED;
    const maxTicks = Math.ceil((s.timeLimit + 30) / s.dt);
    let guard = 0;
    while (this.acc >= s.dt && !s.over && guard++ < 600) {
      step(s);
      this.acc -= s.dt;
    }
    // 到点还没分胜负：和无头跑法一样按到点判
    if (!s.over && s.tick >= maxTicks) endBattle(s, 1, 'timeout');
    if (s.over) this.freeze = FREEZE;
    // 镜头对准还在场上的人堆：窄屏上自动跟随偶尔跑偏，取活人中心更稳；略推近，别让下半屏空成一片草地
    const alive = s.units.filter(u => u.state !== 'dead' && u.state !== 'departed' && u.state !== 'routing' && u.state !== 'retreating');
    scene.setCamera(alive.length ? alive.reduce((a, u) => a + u.x, 0) / alive.length : Number.NaN, 1.25);
    scene.setView(battleViewOf(s, this.dead));
    scene.render(dt);
  }

  /** 跳过演出：同一 spec 快进到底，照样是真结算 */
  skip(): void {
    const movie = this.movie;
    if (!movie) return;
    this.finish(runBattle(movie.spec));
  }

  stop(): void {
    this.movie = null;
    this.state = null;
    if (this.layer) this.layer.style.display = 'none';
  }

  active(): boolean {
    return this.movie !== null;
  }

  hud(): BattleHud | null {
    const movie = this.movie;
    const s = this.state;
    if (!movie || !s) return null;
    return { title: movie.title, ours: headcount(s, 0), theirs: headcount(s, 1) };
  }

  resize(w: number, h: number): void {
    this.w = w;
    this.h = h;
    this.scene?.resize(w, h);
  }

  dispose(): void {
    this.stop();
    this.scene?.dispose();
    this.scene = null;
    if (this.layer?.parentNode) this.layer.parentNode.removeChild(this.layer);
    this.layer = null;
  }

  /** 收场：先藏层再交结算——外壳在 onEnd 里会打开战报 */
  private finish(result: BattleResult): void {
    const movie = this.movie;
    this.movie = null;
    this.state = null;
    if (this.layer) this.layer.style.display = 'none';
    movie?.onEnd(result);
  }
}
