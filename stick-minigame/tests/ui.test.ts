/* 界面适配器——无头跑：假画布上画真控件，用"点按"驱动真外壳。
   验的是玩家会走的那条路：点"照做"状态真的变了、照着提示一路点到第一个组织与第一座房、
   点建造钮菜单真的开了、锁着的页签点了给原因、抽屉关了要等动画走完才把触摸还给场景。
   时序：点击在下一帧画到那个控件时才生效；控件登记表画完一帧才换新——点完推 SETTLE 帧，再找下一个控件。 */

import { describe, expect, it } from 'vitest';
import { autoTo, drivable, SETTLE } from '@/app/autoplay';
import { Game } from '@/app/game';
import { Shell } from '@/app/shell';
import { TownUi } from '@/app/ui/uiPort';
import { Ui } from '@/ui/index';
import type { ScenePort } from '@/app/ports';
import type { OfflineReport } from '@/view/contracts';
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
function setup(w = 390, h = 844, open: ConstructorParameters<typeof Shell>[2] = null) {
  const { platform } = fakePlatform();
  const scene = new FakeScene();
  const canvas = fakeCanvas();
  const ui = new TownUi({ canvas, ui: new Ui({ ctx: canvas.getContext('2d')!, w, h, dpr: 1 }), dispose: () => undefined });
  const shell = new Shell({ platform, game: Game.create(platform, 3), scene, ui }, null, open, null);
  ui.bind(shell.bridge);
  shell.resize(w, h);
  const frame = (n = 1): void => {
    for (let i = 0; i < n; i++) shell.frame(1 / 30);
  };
  frame(SETTLE);
  /** 点一下并等它落地（重新开局会换掉游戏控制器，所以每次都从外壳取现在那个） */
  const tap = (id: string): boolean => {
    const ok = ui.tap(id);
    frame(SETTLE);
    return ok;
  };
  const drive = (hours: number): void => autoTo(drivable(shell, frame), ui, hours);
  return { get game() { return shell.parts.game; }, shell, scene, ui, frame, tap, drive, canvas };
}

const SCENE_POINT = { x: 195, y: 420 } as const;

describe('界面适配器', () => {
  it('开局：顶栏有"下一步"的照做钮，场景那一块不归界面', () => {
    const { ui } = setup();
    expect(ui.rectOf('next.act')).not.toBeNull();
    expect(ui.rectOf('pop')).not.toBeNull();
    expect(ui.rectOf('hud.build')).not.toBeNull();
    expect(ui.rectOf('hud.speed')).not.toBeNull();
    expect(ui.rectOf('tabs.0')).not.toBeNull();
    // 中间的街景归场景：手指落在那儿是拖动，不是点界面
    expect(ui.hitTest(SCENE_POINT.x, SCENE_POINT.y)).toBe(false);
    expect(ui.hitTest(20, 30)).toBe(true);
  });

  it('点"照做"：第一个下级组织开始筹建，几秒后里程碑达成', () => {
    const { shell, tap, frame } = setup();
    expect(tap('next.act')).toBe(true);
    expect(shell.parts.game.tr.toast?.text).toBe('开始筹建');
    frame(30 * 8);
    expect(shell.parts.game.s.meta.stamps.first_org).toBeDefined();
    shell.dispose();
  });

  it('照着提示一路点：30 时之内组织成型、第一座自己盖的房子落成，工程有人手不会卡在 0%', () => {
    const { shell, drive } = setup();
    drive(30);
    const s = shell.parts.game.s;
    expect(s.hours).toBeLessThan(31);
    expect(s.orgOrder.length).toBeGreaterThanOrEqual(4);
    expect(s.meta.stamps.first_build).toBeDefined();
    expect(s.buildings.lumber_camp.length).toBe(1);
    expect(Object.values(s.people).filter(p => p.org !== 0).length).toBeGreaterThan(2);
    // 待业的人不堆着：顾问每一步"只能等"的时候都在推派工
    expect(Object.values(s.people).filter(p => p.org === 0).length).toBeLessThan(4);
    shell.dispose();
  });

  it('自动照做到 60 时：人口在涨、组织在多、原木进了仓', () => {
    const { shell, drive } = setup();
    drive(60);
    const s = shell.parts.game.s;
    expect(Object.keys(s.people).length).toBeGreaterThan(10);
    expect(s.orgOrder.length).toBeGreaterThanOrEqual(5);
    expect(s.meta.stamps.log_in).toBeDefined();
    shell.dispose();
  });

  it('建造：没有工程队时卡锁着；工程队成立后点卡就排进施工队列', () => {
    const { shell, ui, tap, frame, drive } = setup();
    const s = () => shell.parts.game.s;
    expect(tap('hud.build')).toBe(true);
    expect(shell.sheet?.kind).toBe('buildMenu');
    // 菜单开着：整屏都归界面，街景摸不到
    expect(ui.hitTest(SCENE_POINT.x, SCENE_POINT.y)).toBe(true);
    // 抽屉升到位，卡片才停在它最终的位置上
    frame(SHEET_FRAMES);
    expect(ui.rectOf('bc.house')).not.toBeNull();
    // 开局没有工程队：卡是锁的，点下去不排队（免得玩家以为点了就会盖）
    tap('bc.house');
    expect(s().buildOrders.some(o => o.b === 'house')).toBe(false);
    // 关上菜单，照引导跑到工程队有人
    shell.bridge.closeSheet();
    frame(30);
    drive(15);
    expect(Object.values(s().orgs).some(o => o.tpl === 'engineers')).toBe(true);
    expect(tap('hud.build')).toBe(true);
    frame(SHEET_FRAMES);
    expect(tap('bc.house')).toBe(true);
    expect(s().buildOrders.some(o => o.b === 'house')).toBe(true);
    shell.dispose();
  });

  it('页签：仓库页点得开；锁着的页签点了给原因、页不换', () => {
    const { shell, ui, tap, frame } = setup();
    expect(tap('tabs.2')).toBe(true);
    expect(shell.tab).toBe('warehouse');
    expect(shell.sheet?.kind).toBe('warehouse');
    frame(SHEET_FRAMES);
    expect(ui.rectOf('page.wh')).not.toBeNull();
    // 库存行是静态的（不接点击），每行只挂一条长按说明
    expect(ui.ids().filter(id => id.startsWith('wh.')).length).toBeGreaterThan(3);
    expect(tap('tabs.5')).toBe(true);
    expect(shell.tab).toBe('warehouse');
    // 界面层的拒绝走控件库自己的提示条（不是城镇动态）
    expect(ui.ui.toastText()).toContain('情报局');
    shell.dispose();
  });

  it('抽屉关上：滑下去的动画走完，才把触摸还给场景', () => {
    const { shell, ui, frame } = setup();
    shell.bridge.buildMenu();
    frame(SHEET_FRAMES);
    expect(ui.hitTest(SCENE_POINT.x, SCENE_POINT.y)).toBe(true);
    shell.bridge.closeSheet();
    // 关的那一帧还挡着（遮罩还在淡出）
    frame(1);
    expect(ui.hitTest(SCENE_POINT.x, SCENE_POINT.y)).toBe(true);
    let n = 0;
    while (ui.hitTest(SCENE_POINT.x, SCENE_POINT.y) && n++ < 60) frame(1);
    expect(n).toBeLessThan(60);
    shell.dispose();
  });

  it('设置：齿轮开抽屉，开关记得住，完成关掉；重新开局要点两下', () => {
    const { shell, ui, tap, frame } = setup();
    expect(tap('hud.gear')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.state.settings).toBe(true);
    expect(tap('set.music')).toBe(true);
    expect(ui.state.music).toBe(false);
    expect(tap('set.done')).toBe(true);
    expect(ui.state.settings).toBe(false);
    // 第一下只是上膛
    ui.state.settings = true;
    frame(30 * 3);
    const before = shell.parts.game;
    expect(before.s.hours).toBeGreaterThan(2);
    expect(tap('set.reset')).toBe(true);
    expect(shell.parts.game).toBe(before);
    expect(tap('set.reset')).toBe(true);
    expect(shell.parts.game).not.toBe(before);
    expect(shell.parts.game.s.hours).toBeLessThan(1);
    shell.dispose();
  });

  it('离线报告：开场先摆着，点"收下"才放行', () => {
    const report: OfflineReport = { away: 600, hours: 600, gains: [{ id: 'log', name: '原木', amount: 12 }], people: 1, built: ['民居'], notes: [] };
    const { shell, ui, tap, frame } = setup(390, 844, { kind: 'offline', report });
    expect(ui.hitTest(SCENE_POINT.x, SCENE_POINT.y)).toBe(true);
    expect(tap('off.ok')).toBe(true);
    expect(shell.sheet).toBeNull();
    let n = 0;
    while (ui.hitTest(SCENE_POINT.x, SCENE_POINT.y) && n++ < 60) frame(1);
    expect(n).toBeLessThan(60);
    shell.dispose();
  });

  it('窄屏（320 宽）也放得下人口与三种原料', () => {
    const { ui } = setup(320, 640);
    expect(ui.rectOf('pop')).not.toBeNull();
    expect(ui.rectOf('res.log')).not.toBeNull();
    expect(ui.rectOf('hud.gear')).not.toBeNull();
    expect(ui.rectOf('hud.build')).not.toBeNull();
  });
});
