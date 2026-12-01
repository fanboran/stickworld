/* 城镇场景——无头跑：画得出来（白天黑夜、有工地、有人走动），点选点得准，
   镜头接上活动中心之后真的跟过去、拖了就归玩家，缩放时指针下的那一点不动，
   面板开着时街上的名字牌收起来、关上再淡回来。
   （镜头自己的规则另见 townCamera.test.ts） */

import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { TownScene, activityOf } from '@/app/scene/townScene';
import { setCanvasFactory } from '@/render/canvas';
import { demoTown, type DemoTown } from '@/view/demoTown';
import type { TownAgent, TownView } from '@/view/contracts';
import { fakeCanvas, fakeCtx } from './helpers/fakeCanvas';

const W = 390;
const H = 844;
const CENTER = W / 2;
/** 刚建好的演示城镇里人人都在往岗位上走：先让街上转够这么多秒，才有人真在干活 */
const WARM = 90;

/** 把一局照着引导跑到第 hours 时，交出城镇、场景与热身后的那一帧视图 */
function open(hours: number, warm = 0): { town: DemoTown; scene: TownScene; view: TownView } {
  const town = demoTown(hours);
  for (let i = 0; i < warm; i++) town.frame(0.1);
  const view = town.frame(0.1);
  const scene = new TownScene({} as HTMLElement, W, H);
  scene.setView(view);
  scene.render(1 / 60);
  return { town, scene, view };
}

/** 只推镜头与画面（视图不动） */
const run = (scene: TownScene, frames: number): void => {
  for (let i = 0; i < frames; i++) scene.render(1 / 30);
};

beforeAll(() => setCanvasFactory({ main: () => fakeCanvas(), offscreen: () => fakeCanvas() }));
afterAll(() => setCanvasFactory(null));

describe('城镇场景', () => {
  it('画得出来：从清晨走到深夜、街上有工地也有人走动，一帧都不抛错', () => {
    const scene = new TownScene({} as HTMLElement, W, H);
    for (const hours of [0, 5, 30, 90, 150, 200, 400]) {
      const town = demoTown(hours);
      scene.setView(town.frame(0.1));
      scene.render(1 / 60);
      town.dispose();
    }
    scene.dispose();
  });

  it('点选：市政厅身上是市政厅，小人身上是人（在人身上优先于建筑），产地是产地', () => {
    const { town, scene, view } = open(40, WARM);
    // 镜头平时跟着活动中心，先把市政厅带进屏里再点
    scene.focusOn('hall#0');
    run(scene, 90);
    // 市政厅：沿墙找一段没被人挡着的位置
    const hall = town.layout.byKey.get('hall#0')!;
    let hit: string | null = null;
    for (let wx = hall.x + 0.8; wx < hall.x + hall.w; wx += 0.4) {
      const p = scene.screenOf(wx, 0);
      const k = scene.pick(p.x, p.y - 30);
      if (k?.startsWith('person:')) continue;
      hit = k;
      break;
    }
    expect(hit).toBe('hall#0');
    const agent = view.agents.find(a => {
      const x = scene.screenOf(a.x, a.y).x;
      return x > 40 && x < W - 40;
    });
    expect(agent).toBeDefined();
    const ap = scene.screenOf(agent!.x, agent!.y);
    expect(scene.pick(ap.x, ap.y - 5)?.startsWith('person:')).toBe(true);
    // 产地：把镜头带过去再点
    const forest = town.layout.sites.forest;
    scene.focusOn('site:forest');
    run(scene, 120);
    // 往上点在树干上：贴着街面那一段常有搬运的人走过，点到的是人
    const fp = scene.screenOf(forest.x + forest.w / 2, 0);
    expect(scene.pick(fp.x, fp.y - 58)).toBe('site:forest');
    scene.dispose();
    town.dispose();
  });

  it('镜头跟着干活的人走；玩家一拖就归玩家，不再自己漂', () => {
    // 用成型的城镇：街比屏宽，拖拽才有可挪的余量（开局街短，镜头本来就快贴满屏）
    const { town, scene, view } = open(300, WARM);
    const act = activityOf(view.agents, null);
    expect(act).not.toBeNull();
    run(scene, 600);
    // 干活最密的一簇可能贴着街的一头：镜头追到边界就停，不再硬把街外拉进屏
    const sx = scene.screenOf(act!, 0).x;
    expect(sx).toBeGreaterThan(0);
    expect(sx).toBeLessThan(W);
    const before = sx;
    // 往右拖：街上的东西跟着往右走；镜头贴右端时这一拖正好把它拉回街里
    scene.panBy(150, 0);
    run(scene, 600);
    const panned = scene.screenOf(act!, 0).x;
    expect(panned).toBeGreaterThan(before + 60);
    // 再放二十秒：镜头不往回漂
    run(scene, 600);
    expect(Math.abs(scene.screenOf(act!, 0).x - panned)).toBeLessThan(0.5);
    scene.dispose();
    town.dispose();
  });

  it('面板开着时镜头停住（外壳关掉跟随）；关上之后缓一会儿再跟', () => {
    const { town, scene, view } = open(40, WARM);
    const act = activityOf(view.agents, null)!;
    // 活动中心离市政厅足够远，"停住"与"跟过去"才分得出来
    expect(Math.abs(act)).toBeGreaterThan(4);
    scene.setAutoFollow(false);
    const still = scene.screenOf(0, 0).x;
    run(scene, 900);
    expect(Math.abs(scene.screenOf(0, 0).x - still)).toBeLessThan(1);
    scene.setAutoFollow(true);
    run(scene, 900);
    expect(Math.abs(scene.screenOf(act, 0).x - CENTER)).toBeLessThan(12);
    scene.dispose();
    town.dispose();
  });

  it('面板开着时街上的名字牌收起来；关上之后淡回来', () => {
    // 会数笔的画布：名字牌是场景里成行的字，数一帧画了几笔字就知道牌子在不在
    let texts = 0;
    const ctx = new Proxy(fakeCtx(), {
      get(t, k) {
        if (k === 'fillText') return (): void => { texts++; };
        return Reflect.get(t, k);
      },
    }) as CanvasRenderingContext2D;
    const canvas = { ...fakeCanvas(), getContext: () => ctx } as unknown as HTMLCanvasElement;
    setCanvasFactory({ main: () => canvas, offscreen: () => fakeCanvas() });
    try {
      // 用成型的城镇：名牌多几块，"收起来/淡回来"才数得清。
      // 镜头停在市政厅（自动跟随会追去街尾的工地，屏幕里只剩几块牌）
      const { town, scene } = open(300, WARM);
      scene.setAutoFollow(false);
      scene.focusOn('hall#0');
      run(scene, 90);
      const frame = (): number => {
        const before = texts;
        scene.render(1 / 30);
        return texts - before;
      };
      const shown = frame();
      scene.setLabelsVisible(false);
      for (let i = 0; i < 30; i++) frame();
      const hidden = frame();
      // 空地上的"＋"不是名牌，还在画；其余的字都收了
      expect(hidden).toBeLessThan(shown / 2);
      scene.setLabelsVisible(true);
      for (let i = 0; i < 30; i++) frame();
      // 名牌现在只写名字（状态改用记号/进度条），块数比旧版少；回来时至少要比收起时多画
      expect(frame()).toBeGreaterThan(hidden);
      scene.dispose();
      town.dispose();
    } finally {
      setCanvasFactory({ main: () => fakeCanvas(), offscreen: () => fakeCanvas() });
    }
  });

  it('工地头顶的进度条单独可点（搭把手），脚手架本身还是开建筑面板', () => {
    const { town, scene, view } = open(20, WARM);
    const b = view.buildings.find(x => x.build) ?? view.buildings[0];
    if (!b.build) {
      b.build = { progress: 0.35, phase: '立架', waiting: false };
      scene.setView(view);
      run(scene, 4);
    }
    const mid = scene.screenOf(b.x + b.w / 2, 0);
    let hit: string | null = null;
    for (let x = mid.x - 40; x <= mid.x + 40 && !hit; x += 4) {
      for (let dy = 8; dy <= 70; dy += 2) {
        const k = scene.pick(x, mid.y - dy);
        if (k === `build:${b.key}`) {
          hit = k;
          break;
        }
      }
    }
    expect(hit).toBe(`build:${b.key}`);
    scene.dust(b.key);
    run(scene, 30);
    scene.dispose();
    town.dispose();
  });

  it('缩放：以哪一点为中心放大，那一点底下的东西不动', () => {
    const { town, scene } = open(5);
    // 取街面往前两个多身位的点（再往前超出了点选认的街面纵深，会被夹回来）
    const sx = 120;
    const sy = scene.screenOf(0, 0).y + 20;
    const before = scene.screenToWorld(sx, sy);
    scene.zoomAt(1.8, sx, sy);
    run(scene, 180);
    const after = scene.screenOf(before.x, before.y);
    expect(Math.abs(after.x - sx)).toBeLessThan(1);
    expect(Math.abs(after.y - sy)).toBeLessThan(1);
    scene.dispose();
    town.dispose();
  });

  it('活动中心：取干活的人最扎堆的那一片；没人干活回市政厅', () => {
    const idle: TownAgent = { id: 1, name: '', x: 3, y: 0.5, facing: 1, pose: 'idle', poseT: 0, stride: 0, carrying: null, idle: true, injured: false, orgName: '', hue: 0 };
    expect(activityOf([idle, { ...idle, id: 2 }], null)).toBeNull();
    const base = { ...idle, pose: 'chop' as const, idle: false };
    const two = [{ ...base, id: 1, x: -20 }, { ...base, id: 2, x: -19 }, { ...base, id: 3, x: 14 }];
    expect(activityOf(two, null)).toBeCloseTo(-19.5, 5);
    // 并列时偏向上一回选中的那片，不来回跳
    const tie = [...two, { ...base, id: 4, x: 15 }];
    expect(activityOf(tie, -19.5)).toBeCloseTo(-19.5, 5);
    expect(activityOf(tie, 14.5)).toBeCloseTo(14.5, 5);
  });
});
