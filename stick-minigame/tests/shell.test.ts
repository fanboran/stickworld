/* 外壳——无头跑：游戏在走、场景与界面每帧都拿到数据、指针在界面与场景之间分家、
   手势翻译得对（拖动、捏合、点按）、界面回调的桥（照做、聚焦、切页签、关抽屉）都对得上。 */

import { describe, expect, it } from 'vitest';
import { Game } from '@/app/game';
import { Gestures, type GestureSink } from '@/app/gestures';
import { Shell, type EventSurface } from '@/app/shell';
import type { ScenePort, UiPort } from '@/app/ports';
import type { OfflineReport } from '@/view/contracts';
import type { HudModel, TownView } from '@/view/contracts';
import { fakePlatform } from './helpers/fakePlatform';

class FakeScene implements ScenePort {
  log: string[] = [];
  views: TownView[] = [];
  pickKey: string | null = null;
  resize(): void {}
  setView(view: TownView): void {
    this.views.push(view);
  }
  render(): void {}
  setCamera(focusX: number, zoom: number): void {
    this.log.push(`camera ${focusX} ${zoom}`);
  }
  panBy(dx: number, dy: number): void {
    this.log.push(`pan ${dx.toFixed(1)} ${dy.toFixed(1)}`);
  }
  zoomAt(f: number, x: number, y: number): void {
    this.log.push(`zoom ${f.toFixed(2)} ${x} ${y}`);
  }
  screenToWorld(sx: number, sy: number) {
    return { x: sx, y: sy };
  }
  pick(x: number, y: number): string | null {
    this.log.push(`pick ${x} ${y}`);
    return this.pickKey;
  }
  focusOn(key: string): void {
    this.log.push(`focus ${key}`);
  }
  burst(key: string): void {
    this.log.push(`burst ${key}`);
  }
  dispose(): void {}
}

class FakeUi implements UiPort {
  log: string[] = [];
  hit = false;
  models: HudModel[] = [];
  sheets: unknown[] = [];
  resize(): void {}
  draw(model: HudModel, sheet: unknown): void {
    this.models.push(model);
    this.sheets.push(sheet);
  }
  hitTest(): boolean {
    return this.hit;
  }
  setTab(id: string): void {
    this.log.push(`tab ${id}`);
  }
  celebrate(title: string): void {
    this.log.push(`celebrate ${title}`);
  }
  dispose(): void {}
}

interface FakeEvent {
  clientX: number;
  clientY: number;
  pointerId: number;
  timeStamp: number;
  deltaY?: number;
  prevented: boolean;
  stopped: boolean;
}

/** 假的指针事件面：记下监听器，测试里手动触发 */
function fakeSurface(): EventSurface & { fire(type: string, x: number, y: number, id: number, t: number, deltaY?: number): FakeEvent } {
  const listeners: { type: string; fn: (e: unknown) => void }[] = [];
  const surface = {
    addEventListener: (type: string, fn: (e: never) => void): void => void listeners.push({ type, fn: fn as (e: unknown) => void }),
    removeEventListener: (): void => {},
    fire(type: string, x: number, y: number, id: number, t: number, deltaY = 0) {
      const e: FakeEvent = { clientX: x, clientY: y, pointerId: id, timeStamp: t, deltaY, prevented: false, stopped: false };
      for (const l of listeners) {
        if (l.type === type) l.fn({ ...e, preventDefault: () => (e.prevented = true), stopPropagation: () => (e.stopped = true) });
      }
      return e;
    },
  };
  return surface;
}

const FPS = 1 / 60;

describe('手势路由', () => {
  it('单指：没挪够不算拖；挪够了一次把攒的位移交出去；拖过就不算点', () => {
    const log: string[] = [];
    const sink: GestureSink = {
      pan: (dx, dy) => void log.push(`pan ${dx} ${dy}`),
      zoom: f => void log.push(`zoom ${f.toFixed(2)}`),
      tap: (x, y) => void log.push(`tap ${x} ${y}`),
    };
    const g = new Gestures(sink, 8, 350);
    g.down(1, 100, 100, 0);
    g.move(1, 105, 100);
    expect(log).toEqual([]);
    g.move(1, 112, 104);
    expect(log).toEqual(['pan 12 4']);
    g.move(1, 120, 104);
    expect(log[1]).toBe('pan 8 0');
    g.up(1, 120, 104, 200);
    expect(log.some(l => l.startsWith('tap'))).toBe(false);
  });

  it('点按：原地抬起、时间够短才算；按住不动太久不算', () => {
    const log: string[] = [];
    const g = new Gestures({ pan: () => {}, zoom: () => {}, tap: (x, y) => void log.push(`tap ${x} ${y}`) });
    g.down(1, 50, 60, 1000);
    g.up(1, 50, 60, 1100);
    g.down(2, 70, 80, 2000);
    g.up(2, 70, 80, 2600);
    expect(log).toEqual(['tap 50 60']);
  });

  it('双指捏合：间距变两倍就放大两倍，中点跟手，抬手不算点', () => {
    const log: string[] = [];
    const g = new Gestures({ pan: (dx, dy) => void log.push(`pan ${dx} ${dy}`), zoom: (f, x, y) => void log.push(`zoom ${f.toFixed(2)} ${x} ${y}`), tap: () => void log.push('tap') });
    g.down(1, 100, 100, 0);
    g.down(2, 200, 100, 10);
    g.move(2, 300, 110);
    expect(log).toEqual(['zoom 2.00 200 105', 'pan 50 5']);
    g.up(1, 100, 100, 100);
    g.up(2, 300, 110, 200);
    expect(log.some(l => l === 'tap')).toBe(false);
  });
});

describe('游戏外壳', () => {
  const setup = (open: SheetModelLike = null) => {
    const { platform, buzz } = fakePlatform();
    const game = Game.create(platform, 3);
    const scene = new FakeScene();
    const ui = new FakeUi();
    const surface = fakeSurface();
    const shell = new Shell({ platform, game, scene, ui }, surface, open);
    shell.resize(390, 844);
    return { shell, game, scene, ui, surface, buzz };
  };
  type SheetModelLike = { kind: 'offline'; report: OfflineReport } | null;

  it('每帧：游戏在走，场景拿到城镇视图，界面拿到模型；新达成的里程碑会庆祝', () => {
    const { shell, game, scene, ui, buzz } = setup();
    expect(scene.views.length).toBe(0);
    for (let i = 0; i < 60; i++) shell.frame(FPS);
    // 一秒＝一时：累积器的零头允许差一拍
    expect(game.s.hours).toBeGreaterThan(0.85);
    expect(scene.views.length).toBe(60);
    expect(scene.views[59].agents.length).toBe(10);
    expect(ui.models[59].pop.now).toBe(10);
    expect(ui.models[0].step?.act?.kind).toBe('ensureOrg');
    // 照做一步：第一个下级组织成立是第一个里程碑
    expect(shell.bridge.act({ kind: 'ensureOrg', tpl: 'prod_bureau' }).ok).toBe(true);
    for (let i = 0; i < 60 * 6; i++) shell.frame(FPS);
    expect(ui.log.some(l => l === 'celebrate 有人替你分忧')).toBe(true);
    expect(scene.log).toContain('burst hall#0');
    expect(buzz.length).toBeGreaterThan(0);
    shell.dispose();
  });

  it('指针分家：界面上有控件就归界面，否则拦下来给场景', () => {
    const { shell, scene, ui, surface } = setup();
    ui.hit = true;
    const onUi = surface.fire('pointerdown', 10, 10, 1, 0);
    expect(onUi.prevented).toBe(false);
    surface.fire('pointermove', 60, 70, 1, 50);
    expect(scene.log).toEqual([]);
    ui.hit = false;
    const onScene = surface.fire('pointerdown', 100, 100, 2, 100);
    expect(onScene.prevented).toBe(true);
    expect(onScene.stopped).toBe(true);
    surface.fire('pointermove', 120, 130, 2, 150);
    expect(scene.log).toEqual(['pan 20.0 30.0']);
    surface.fire('pointerup', 120, 130, 2, 200);
    // 拖过了，不该点选
    expect(scene.log.some(l => l.startsWith('pick'))).toBe(false);
    // 点选：点到市政厅就开它的面板并把镜头带过去；点空地关面板
    scene.pickKey = 'hall#0';
    surface.fire('pointerdown', 50, 50, 3, 300);
    surface.fire('pointerup', 50, 50, 3, 380);
    expect(shell.sheet?.kind).toBe('building');
    expect(scene.log).toContain('focus hall#0');
    scene.pickKey = null;
    surface.fire('pointerdown', 50, 50, 4, 400);
    surface.fire('pointerup', 50, 50, 4, 450);
    expect(shell.sheet).toBeNull();
    shell.dispose();
  });

  it('桥：锁定的页签给原因，照做有反馈，聚焦把人和面板带到该去的地方', () => {
    const { shell, scene, game } = setup();
    shell.bridge.tab('warehouse');
    expect(shell.tab).toBe('warehouse');
    expect(shell.sheet?.kind).toBe('warehouse');
    // 总览归情报岗：先把情报岗的人撤掉，它才锁着
    const hall = Object.values(game.s.orgs).find(o => o.tpl === 'hall')!;
    hall.slots.intel.persons.length = 0;
    shell.bridge.tab('overview');
    expect(game.tr.toast?.cls).toBe('bad');
    expect(game.tr.toast?.text).toContain('情报岗空岗');
    expect(shell.tab).toBe('warehouse');
    // 锁页不只弹一句：市政厅的面板摆出来，那排槽就是补人的地方
    expect(shell.sheet?.kind).toBe('building');
    shell.bridge.tab('org');
    expect(shell.sheet?.kind).toBe('org');
    shell.bridge.closeSheet();
    expect(shell.sheet).toBeNull();
    // 聚焦到扩建位：镜头过去，顺手打开建造菜单
    shell.bridge.focus({ kind: 'plot', side: 'left' });
    expect(scene.log).toContain('focus plot:left');
    expect(shell.sheet?.kind).toBe('buildMenu');
    shell.bridge.focus({ kind: 'building', b: 'warehouse', idx: 0 });
    expect(shell.sheet?.kind).toBe('building');
    shell.bridge.setSpeed(3);
    expect(game.tr.speed).toBe(3);
    shell.dispose();
  });

  it('离线结算：启动时先摆着结算面板', () => {
    const { shell, ui } = setup({ kind: 'offline', report: { away: 600, hours: 600, gains: [], people: 0, built: [], notes: [] } });
    shell.frame(FPS);
    expect((ui.sheets[0] as { kind: string }).kind).toBe('offline');
    shell.dispose();
  });
});
