/* 总览页——点顶栏图标开整页：今日事摆得出来、做完点得到领取；
   军备抽屉按据点表列出出征钮，首处已解锁、末处还锁着。 */

import { describe, expect, it } from 'vitest';
import { SETTLE } from '@/app/autoplay';
import { Game } from '@/app/game';
import { Shell } from '@/app/shell';
import { TownUi } from '@/app/ui/uiPort';
import { addOrgRaw, armyView, resOf } from '@/core';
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
  it('总览页摆出今日事；做完点一下领取，资源进库', () => {
    const { shell, ui, tap, frame } = setup();
    const s = shell.parts.game.s;
    expect(tap('hud.overview')).toBe(true);
    expect(shell.tab).toBe('overview');
    expect(shell.sheet?.kind).toBe('overview');
    expect(ui.rectOf('page.overview')).not.toBeNull();
    // 钉一条已完成的规则任务：行上出现"领"，点一下奖励进库
    s.daily.goals = [{ id: 'rule', kind: 'rule', target: 1, done: true, claimed: false }];
    s.daily.base = { built: 0, staffed: 0, rules: 0, wires: 0, wins: 0 };
    frame(SETTLE);
    expect(ui.rectOf('daily.rule')).not.toBeNull();
    const before = resOf(s, 'ingot');
    expect(tap('daily.rule')).toBe(true);
    expect(resOf(s, 'ingot')).toBeGreaterThan(before);
    expect(s.daily.goals[0].claimed).toBe(true);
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
