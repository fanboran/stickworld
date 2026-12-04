/* 正式游戏的验收演示页——跑的就是正式入口那套装配（boot.ts），外加一组测试钩子（window.__game）。
   截图:
     node scripts/shot.mjs --demo app/game --size 390x844 --size 360x780
   ?at=<时>        开局先快进到第几时（照着"下一步"自动点），再出图
   ?sheet=build|hall|house|org|personnel|warehouse|overview|plot|settings|offline   快进后顺手打开某张面板
   ?zoom=<倍>      手动缩放（1＝默认取景）
   存档落在内存里：既不会读到浏览器里的正式存档，也不会污染它。
   测试钩子 window.__game：snapshot() 读现状、tap(id) 点控件、autoTo(时) 照着"下一步"自动点到某一刻、
   advance(秒) 推帧、open(名) 开面板、hits() 列出画面上此刻的控件。 */

import type { Platform } from '@/platform/types';
import { webPlatform } from '@/platform/web';
import { addImmigrant, addOrgRaw, armyView, equipArmy, muster, orgsOfTpl, putBest } from '@/core';
import type { OfflineReport } from '@/view/contracts';
import { openSettingsPage, type SettingsPage } from './ui/settingsPages';
import { autoTo as drive, drivable } from './autoplay';
import { bootGame, type GameHandle, type Snapshot } from './boot';
import type { DemoModule } from './devApp';

type SheetName = 'build' | 'hall' | 'house' | 'org' | 'personnel' | 'wh' | 'warehouse' | 'army' | 'map' | 'overview' | 'plot' | 'settings' | 'offline';

/** 照着"下一步"自动点到第 target 时（见 autoplay.ts），返回那一刻的现状 */
function autoTo(handle: GameHandle, target: number): Snapshot {
  drive(drivable(handle.shell, dt => handle.frame(dt)), handle.ui, target);
  return handle.snapshot();
}

/** 开一张面板（按演示参数里的名字） */
function open(handle: GameHandle, name: SheetName, q?: URLSearchParams): void {
  const { shell, ui } = handle;
  switch (name) {
    case 'build':
      shell.bridge.buildMenu();
      break;
    case 'hall':
      shell.openBuilding('hall#0');
      break;
    case 'house': {
      const idx = handle.game.s.buildings.house.length - 1;
      if (idx >= 0) shell.openBuilding(`house#${idx}`);
      else shell.bridge.buildMenu();
      break;
    }
    case 'org':
      shell.bridge.tab('org');
      break;
    case 'personnel':
      shell.bridge.tab('personnel');
      break;
    case 'warehouse':
      shell.bridge.tab('warehouse');
      break;
    case 'army':
      shell.bridge.tab('army');
      break;
    case 'map':
      shell.bridge.tab('map');
      break;
    case 'overview':
      shell.bridge.tab('overview');
      break;
    case 'plot':
      shell.bridge.focus({ kind: 'plot', side: 'right' });
      break;
    case 'settings': {
      ui.state.settings = true;
      // ?page=stamps|stats|help|codex：截图工位直接落到二级页
      const page = q?.get('page') as SettingsPage | null;
      if (page === 'stamps' || page === 'stats' || page === 'help' || page === 'codex') openSettingsPage(ui.state, page);
      break;
    }
    case 'offline': {
      const report: OfflineReport = {
        away: 7200,
        hours: 7200,
        gains: [
          { id: 'log', name: '原木', amount: 214 },
          { id: 'crop', name: '农作物', amount: 96 },
          { id: 'lumber', name: '木材', amount: 38 },
        ],
        people: 3,
        built: ['民居', '锯木坊'],
        notes: ['锻造坊打出了 2 把铁剑，已入库'],
      };
      shell.sheet = { kind: 'offline', report };
      break;
    }
  }
  handle.frame(1 / 30);
}

const mod: DemoModule = {
  mount(root, opts) {
    const q = opts.query;
    // 存档放内存：截图与自检都不碰浏览器里的正式存档
    const mem = new Map<string, string>();
    const platform: Platform = {
      ...webPlatform(),
      storage: {
        get: k => mem.get(k) ?? null,
        set: (k, v) => void mem.set(k, v),
        remove: k => void mem.delete(k),
      },
    };
    const handle = bootGame(root, { w: opts.w, h: opts.h, platform, frames: null });
    handle.frame(1 / 30);
    const at = Number(q.get('at') ?? 0);
    if (at > 0) autoTo(handle, at);
    const sheet = q.get('sheet') as SheetName | null;
    if (sheet) open(handle, sheet, q);
    const zoom = Number(q.get('zoom') ?? 0);
    if (zoom > 0) {
      handle.scene.setCamera(Number.NaN, zoom);
      // 镜头趋近要几帧，先推到位再交给实时循环
      for (let i = 0; i < 90; i++) handle.frame(1 / 30);
    }

    opts.onFrame(dt => handle.frame(dt));

    const hook = {
      snapshot: () => handle.snapshot(),
      /** 这一帧的界面模型（排查浮条、按钮这些派生值用） */
      model: () => handle.ui.model,
      /** 核心状态与当前抽屉：验收时造停摆、看杆落到哪 */
      state: () => handle.game.s,
      sheet: () => handle.shell.sheet,
      focus: (f: Parameters<typeof handle.shell.bridge.focus>[0]) => handle.shell.bridge.focus(f),
      command: (cmd: Parameters<typeof handle.shell.bridge.command>[0]) => handle.shell.bridge.command(cmd),
      /** 验收工位：直接打开某株组织的规则位（抽屉内容与从组织卡点进去同一条路径） */
      openRule: (org: number, index: number) => {
        handle.shell.bridge.openRule(org, index);
        handle.frame(1 / 30);
      },
      /** 验收工位：直接打开某株组织的供料接线抽屉（可带正在编辑的料） */
      openWire: (org: number, item?: Parameters<typeof handle.shell.bridge.openWire>[1]) => {
        handle.shell.bridge.openWire(org, item);
        handle.frame(1 / 30);
      },
      tap: (id: string) => uiTap(handle, id),
      /** 在屏幕某点按一下（走外壳的触点分家，和手指一样） */
      tapAt: (x: number, y: number) => {
        const t = performance.now();
        handle.shell.touch('down', 99, x, y, t);
        handle.shell.touch('up', 99, x, y, t + 30);
        handle.frame(1 / 30);
      },
      /** 在屏幕上拖一段（滚动面列表用）：分六步喂 move，和手指一样走外壳的界面/场景分家 */
      drag: (x0: number, y0: number, x1: number, y1: number) => {
        const t = performance.now();
        handle.shell.touch('down', 97, x0, y0, t);
        for (let i = 1; i <= 6; i++) {
          handle.shell.touch('move', 97, x0 + ((x1 - x0) * i) / 6, y0 + ((y1 - y0) * i) / 6);
          handle.frame(2 / 30);
        }
        handle.shell.touch('up', 97, x1, y1, t + 220);
        handle.frame(1 / 30);
      },
      rectOf: (id: string) => handle.ui.rectOf(id),
      hits: () => handle.ui.ids(),
      hitsAt: (x: number, y: number) => handle.ui.hitsAt(x, y),
      autoTo: (hours: number) => autoTo(handle, hours),
      advance: (sec: number) => {
        for (let i = 0, n = Math.round(sec * 30); i < n; i++) handle.frame(1 / 30);
      },
      open: (name: SheetName) => open(handle, name),
      /** 验收工位：白盒立一支能打的常备军（截图战斗演出与战报用） */
      setupArmy: () => {
        const s = handle.game.s;
        if (!orgsOfTpl(s, 'army').length) addOrgRaw(s, 'army');
        while (Object.keys(s.people).length < 42) addImmigrant(s);
        const hall = orgsOfTpl(s, 'hall')[0];
        if (hall && !hall.slots.military?.persons.length) putBest(s, hall, 'military');
        muster(s);
        s.res.sword = 12;
        s.res.shield = 6;
        s.res.helm = 4;
        equipArmy(s);
        handle.frame(1 / 30);
        return armyView(s);
      },
      /** 验收工位：走界面同一条出征路径（开演，不无头结算） */
      trial: (site?: string) => handle.shell.bridge.armyTrial(site),
    };
    (globalThis as unknown as { __game: typeof hook }).__game = hook;
  },
};

/** 点一下控件并推一帧让点击落地 */
function uiTap(handle: GameHandle, id: string): boolean {
  const ok = handle.ui.tap(id);
  handle.frame(1 / 30);
  return ok;
}

export default mod;
