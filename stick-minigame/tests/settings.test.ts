/* 设置二级页——抽屉里的入口格、图章墙/统计/帮助/图鉴四页、返回、横幅点进图章墙。
   另有一段纯数据检查：统计与图鉴从开局局面出数，图章分组不漏不重。 */

import { describe, expect, it } from 'vitest';
import { autoTo, drivable, SETTLE } from '@/app/autoplay';
import { Game } from '@/app/game';
import { Shell } from '@/app/shell';
import { TownUi } from '@/app/ui/uiPort';
import { groupStamps } from '@/app/ui/settingsPages';
import type { ScenePort } from '@/app/ports';
import { advance, MILESTONES, milestoneList, newGame } from '@/core';
import { buildSettingsData } from '@/view/settings';
import { Ui } from '@/ui/index';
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

/** 开一局：假场景＋假画布上的真界面＋真外壳 */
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
  const tap = (id: string): boolean => {
    const ok = ui.tap(id);
    frame(SETTLE);
    return ok;
  };
  const drive = (hours: number): void => autoTo(drivable(shell, frame), ui, hours);
  return { shell, scene, ui, frame, tap, drive };
}

/** 某一格统计（数据层） */
function stat(data: ReturnType<typeof buildSettingsData>, id: string): { label: string; value: string; note: string } {
  const item = data.stats.flatMap(g => g.items).find(i => i.id === id);
  if (!item) throw new Error(`没有这一格统计：${id}`);
  return item;
}

describe('设置数据', () => {
  it('开局统计：十个人、两座自带建筑、一支组织；还没打没交没拍板', () => {
    const s = newGame(3);
    const data = buildSettingsData(s);
    expect(stat(data, 'pop').value).toBe('10');
    expect(stat(data, 'buildings').value).toBe('2');
    expect(stat(data, 'orgs').value).toBe('1');
    expect(stat(data, 'shifts').value).toBe('0 层');
    expect(stat(data, 'orders').value).toBe('0 张');
    expect(stat(data, 'wins').value).toBe('0');
    expect(stat(data, 'contracts').value).toBe('0');
    expect(stat(data, 'court').value).toBe('0');
    expect(stat(data, 'sites').value).toBe('0/6');
    expect(stat(data, 'cities').value).toBe('0');
    expect(stat(data, 'day').value).toBe('第 1 天');
    expect(stat(data, 'play').value).toBe('0 时');
  });

  it('时间往前走，时长与天数跟着走；开局家底的货在图鉴里算"见过"', () => {
    const s = newGame(3);
    advance(s, 30);
    const data = buildSettingsData(s);
    expect(stat(data, 'day').value).toBe('第 2 天');
    expect(stat(data, 'play').value).toBe('1 天 6 时');
    const log = data.codex.find(e => e.id === 'log')!;
    expect(log.seen).toBe(true);
    expect(log.peak).toBeGreaterThanOrEqual(30);
    // 铁矿一单位都没进过仓：图鉴里还是没见过的
    expect(data.codex.find(e => e.id === 'iron_ore')!.seen).toBe(false);
  });

  it('图章分组不漏不重：每个里程碑恰好落进一组', () => {
    const s = newGame(3);
    const groups = groupStamps(milestoneList(s));
    expect(groups.map(g => g.name)).toEqual(['开创', '城建', '扩岗', '远征', '疆土', '商会', '议事']);
    const ids = groups.flatMap(g => g.stamps.map(m => m.id));
    expect(new Set(ids).size).toBe(ids.length);
    expect([...ids].sort()).toEqual(MILESTONES.map(m => m.id).sort());
  });
});

describe('设置二级页', () => {
  it('齿轮抽屉只摆入口格：四个入口在，旧的图章内联网格不再画', () => {
    const { ui, tap, frame } = setup();
    expect(tap('hud.gear')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.rectOf('set.stamps')).not.toBeNull();
    expect(ui.rectOf('set.stats')).not.toBeNull();
    expect(ui.rectOf('set.codex')).not.toBeNull();
    expect(ui.rectOf('set.help')).not.toBeNull();
    expect(ui.rectOf('stamp.first_org')).toBeNull();
  });

  it('统计：点入口换页，铺出数字格；返回回到入口清单', () => {
    const { ui, tap, frame } = setup();
    expect(tap('hud.gear')).toBe(true);
    frame(SHEET_FRAMES);
    expect(tap('set.stats')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.rectOf('st.pop/lp')).not.toBeNull();
    expect(ui.rectOf('st.buildings/lp')).not.toBeNull();
    expect(ui.rectOf('st.contracts/lp')).not.toBeNull();
    expect(ui.rectOf('set.back')).not.toBeNull();
    expect(tap('set.back')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.rectOf('set.stamps')).not.toBeNull();
  });

  it('图章：全部图章按行铺开，未得的写怎么拿、得了的写达成时刻', () => {
    const { ui, tap, frame } = setup();
    expect(tap('hud.gear')).toBe(true);
    frame(SHEET_FRAMES);
    expect(tap('set.stamps')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.rectOf('sg.first_org/lp')).not.toBeNull();
    expect(ui.rectOf('sg.plain_all/lp')).not.toBeNull();
    // 整墙都在：一枚不少（滚动视图里没露头的也算画过）
    const rows = ui.ids().filter(id => /^sg\..+\/lp$/.test(id));
    expect(rows.length).toBe(MILESTONES.length);
  });

  it('帮助：点入口换页，入口格让位给返回格', () => {
    const { ui, tap, frame } = setup();
    expect(tap('hud.gear')).toBe(true);
    frame(SHEET_FRAMES);
    expect(tap('set.help')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.rectOf('set.back')).not.toBeNull();
    expect(ui.rectOf('set.stats')).toBeNull();
  });

  it('图鉴：开局见过家底的货，没进过仓的货不列名', () => {
    const { ui, tap, frame } = setup();
    expect(tap('hud.gear')).toBe(true);
    frame(SHEET_FRAMES);
    expect(tap('set.codex')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.rectOf('cx.log/lp')).not.toBeNull();
    expect(ui.rectOf('cx.iron_ore/lp')).toBeNull();
  });

  it('里程碑横幅点一下：收起横幅，落到图章墙', () => {
    const { ui, tap, frame } = setup();
    expect(tap('next.act')).toBe(true);
    let n = 0;
    while (!ui.rectOf('banner') && n++ < 600) frame(1);
    expect(ui.rectOf('banner')).not.toBeNull();
    expect(tap('banner')).toBe(true);
    frame(SHEET_FRAMES);
    expect(ui.state.settings).toBe(true);
    expect(ui.rectOf('set.back')).not.toBeNull();
    expect(ui.rectOf('sg.first_org/lp')).not.toBeNull();
  });
});
