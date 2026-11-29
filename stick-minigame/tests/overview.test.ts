/* 总览页——点顶栏图标开整页：商会委托的单子摆在板上、接单钮点得到；
   接单与交货走真桥，库存与回礼落回城里；军备抽屉按据点表列出出征钮，首处已解锁、末处还锁着。 */

import { describe, expect, it } from 'vitest';
import { SETTLE } from '@/app/autoplay';
import { Game } from '@/app/game';
import { Shell } from '@/app/shell';
import { TownUi } from '@/app/ui/uiPort';
import { addOrgRaw, advance, armyView } from '@/core';
import { Ui } from '@/ui/index';
import type { ScenePort } from '@/app/ports';
import { fakeCanvas } from './helpers/fakeCanvas';
import { fakePlatform } from './helpers/fakePlatform';

/** 抽屉从底下滑到位要画的帧数（0.18 秒的过渡，留足余量） */
const SHEET_FRAMES = 12;

/** 假场景：只记镜头指令，点选要什么给什么 */
class FakeScene implements ScenePort {
  pickKey: string | null = null;
  resize(): void {}
  setView(): void {}
  render(): void {}
  setCamera(): void {}
  panBy(): void {}
  zoomAt(): void {}
  screenToWorld(sx: number, sy: number) {
    return { x: sx, y: sy };
  }
  pick() {
    return this.pickKey;
  }
  focusOn(): void {}
  dispose(): void {}
}

/** 开一局：假场景＋假画布上的真界面＋真外壳。先画几帧，开局画面的控件才登记得上 */
function setup(w = 390, h = 844) {
  const { platform } = fakePlatform();
  const scene = new FakeScene();
  const canvas = fakeCanvas();
  const ui = new TownUi({ canvas, ui: new Ui({ ctx: canvas.getContext('2d')!, w, h, dpr: 1 }), dispose: () => undefined });
  const shell = new Shell({ platform, game: Game.create(platform, 3), scene, ui }, null, null, null);
  ui.bind(shell.bridge);
  shell.resize(w, h);
  const frame = (n = 1): void => {
    for (let i = 0; i < n; i++) shell.frame(1 / 30);
  };
  frame(SETTLE);
  /** 点一下并等它落地 */
  const tap = (id: string): boolean => {
    const ok = ui.tap(id);
    frame(SETTLE);
    return ok;
  };
  return { shell, scene, ui, frame, tap, canvas };
}

describe('总览页', () => {
  it('点顶栏总览图标打开整页，委托板上的单带着接单钮', () => {
    const { shell, ui, tap } = setup();
    const s = shell.parts.game.s;
    // 推到 20 时：商队已经递过单（板上至少一张），委托板的接单钮该出现在总览页上
    advance(s, 20);
    expect(s.market.offers.length).toBeGreaterThan(0);
    expect(tap('hud.overview')).toBe(true);
    expect(shell.tab).toBe('overview');
    expect(shell.sheet?.kind).toBe('overview');
    // 整页的面板与滚动视图都画出来了
    expect(ui.rectOf('page.overview')).not.toBeNull();
    for (const o of s.market.offers) expect(ui.rectOf(`ov.take.${o.id}`)).not.toBeNull();
    shell.dispose();
  });

  it('接单占位，交货扣库存、回礼入库、单据从板上撤下', () => {
    const { shell } = setup();
    const s = shell.parts.game.s;
    advance(s, 20);
    const offer = s.market.offers[0];
    expect(offer).toBeDefined();
    // 接单：走界面用的同一条桥
    expect(shell.bridge.command({ type: 'market.take', id: offer.id }).ok).toBe(true);
    expect(s.market.offers.find(o => o.id === offer.id)?.taken).toBe(true);
    // 仓库里正好备够这单要的货，交货后扣到 0、回礼按单上的数入账
    s.res[offer.want] = offer.n;
    const before = s.res[offer.get] ?? 0;
    expect(shell.bridge.command({ type: 'market.deliver', id: offer.id }).ok).toBe(true);
    expect(s.market.done).toBe(1);
    expect(s.res[offer.want]).toBe(0);
    expect(s.res[offer.get]).toBeCloseTo(before + offer.getN, 6);
    expect(s.market.offers.some(o => o.id === offer.id)).toBe(false);
    shell.dispose();
  });

  it('军备抽屉按据点表列出出征钮：首处已解锁、末处还锁着', () => {
    const { shell, ui, frame } = setup();
    const s = shell.parts.game.s;
    // 军事岗开局有人（动员官），军备页开得；常备军组织先立起来，抽屉里才有据点表
    addOrgRaw(s, 'army');
    frame(SETTLE);
    shell.bridge.tab('army');
    expect(shell.tab).toBe('army');
    expect(shell.sheet?.kind).toBe('army');
    // 抽屉要等滑上来的动画走完，控件才停在最终位置上
    frame(SHEET_FRAMES);
    expect(ui.rectOf('army.go.camp')).not.toBeNull();
    expect(ui.rectOf('army.go.mine')).not.toBeNull();
    const sites = armyView(s).sites;
    expect(sites.length).toBe(6);
    // 第一处（山贼营地）门槛为 0，开局就能打；最后一处（铁矿山口）要先清剿过 5 处
    expect(sites[0].open).toBe(true);
    expect(sites[sites.length - 1].open).toBe(false);
    expect(sites[sites.length - 1].canGo).toBe(false);
    shell.dispose();
  });
});
