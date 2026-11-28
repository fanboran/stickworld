/* UI 控件族演示页——把 Canvas 2D 自研 UI 框架的全部件摆在一屏里验收。
   截图:
     node scripts/shot.mjs --demo ui/kit --query "state=main" --size 390x844 --size 360x780
   ?state=      main（组织页，缺省）| tabs（军备页）| town（裸街景）| sheet（设置抽屉）
                | modal（离线报告）| stack（抽屉上再开模态）| joystick（战斗操作层）| toast
   ?freeze=1    冻结：背景停住、手绘扰动钉住，界面时间只在 tick(秒, 帧数) / advance(秒) 时前进。
                前后两张截图的差异因此只剩交互造成的那一部分（scripts/ui-check.mjs 靠这个做像素比对）
   ?safeTop=44&safeBottom=34   模拟刘海与底部指示条，验证安全区避让
   测试钩子 window.__uiDemo：getState() 取可序列化状态、rectOf(id) 取控件屏幕矩形、
   advance(秒) 推进冻结的时间——scripts/ui-check.mjs 靠它做触控注入前后的断言。
   背景是替身小城（demo/townBg.ts），只为验证黑玻璃透出来的效果。 */

import type { DemoModule } from "../app/devApp";
import { COLOR } from "@/render/tokens";
import { ScrollState, mountUi, registerVectorIcon, KIT, type Ui } from "./index";
import { drawChips, drawTabBar, drawTopBar, drawTownPage } from "./demo/hud";
import { drawArmyPage, drawOrgPage } from "./demo/pages";
import { drawConfirmModal, drawOfflineModal, drawSettingsSheet } from "./demo/sheets";
import { drawBattle, ownUnits } from "./demo/battle";
import { drawTown } from "./demo/townBg";
import { initState, type DemoState } from "./demo/state";

/** 矢量顶位的示例：库里没有这枚成品，演示"缺图回退矢量"（其余资源图标都是管线成品 PNG）。
    一截横放的原木：深褐筒身 + 浅色年轮端面。22px 下只有两个大色块读得出来，细节一律不画 */
registerVectorIcon("矢量示例", (ctx, cx, cy, r, _seed) => {
  ctx.save();
  ctx.lineJoin = "round";
  const ink = Math.max(1.3, r * 0.11);
  ctx.strokeStyle = COLOR.ink;
  ctx.lineWidth = ink;
  const top = cy - r * 0.56;
  const bot = cy + r * 0.56;
  ctx.beginPath();
  ctx.moveTo(cx - r * 0.72, top);
  ctx.lineTo(cx + r * 0.16, top);
  ctx.lineTo(cx + r * 0.16, bot);
  ctx.lineTo(cx - r * 0.72, bot);
  ctx.closePath();
  ctx.fillStyle = "#8a5a2e";
  ctx.fill();
  ctx.stroke();
  ctx.beginPath();
  ctx.ellipse(cx + r * 0.24, cy, r * 0.46, r * 0.64, 0, 0, Math.PI * 2);
  ctx.fillStyle = "#e6c88f";
  ctx.fill();
  ctx.stroke();
  ctx.lineWidth = Math.max(1, r * 0.08);
  ctx.beginPath();
  ctx.ellipse(cx + r * 0.24, cy, r * 0.2, r * 0.3, 0, 0, Math.PI * 2);
  ctx.stroke();
  ctx.restore();
});

type DemoName = "main" | "tabs" | "town" | "sheet" | "modal" | "stack" | "joystick" | "toast";

/** 钩子：自检脚本与页内调试用 */
interface Hook {
  getState(): Record<string, unknown>;
  rectOf(id: string): { x: number; y: number; w: number; h: number } | null;
  advance(sec: number): void;
  /** 同步推进 sec 秒并分 steps 帧重画：不依赖 rAF，帧数确定（自检脚本用） */
  tick(sec: number, steps?: number): void;
  /** 还在加载中的图标个数 */
  pendingIcons(): number;
  /** 诊断：当前按着的指针、某屏幕点压着哪些登记项（从上层到下层） */
  debug(x: number, y: number): unknown;
  /** 战斗演示里己方第 i 个兵的落位（屏幕坐标） */
  ownUnit(i: number): { x: number; y: number } | null;
  /** 排版探针：按框架的折行规则把一段文字断行（调布局用） */
  wrap(text: string, size: number, maxWidth: number, maxLines?: number): string[];
  /** 排版探针：测一段文字的宽 */
  measure(text: string, size: number, bold?: boolean): number;
  toast(text: string, kind?: "info" | "success" | "warn" | "danger"): void;
}

function applyState(name: DemoName, s: DemoState): void {
  if (name === "tabs") s.tab = 3;
  if (name === "town" || name === "sheet" || name === "modal" || name === "stack") s.tab = 0;
  if (name === "sheet" || name === "stack") s.sheet = true;
  if (name === "modal") s.modal = true;
  if (name === "stack") s.confirm = "恢复默认";
}

const mod: DemoModule = {
  mount(root, opts) {
    const q = opts.query;
    const name = (q.get("state") ?? "main") as DemoName;
    const state = initState();
    applyState(name, state);
    const num = (k: string): number => Number(q.get(k) ?? 0) || 0;
    const view = mountUi(root, { w: opts.w, h: opts.h, safe: { top: num("safeTop"), bottom: num("safeBottom") } });
    const ui: Ui = view.ui;
    const frozen = q.get("freeze") === "1";
    // 冻结：背景停住、手绘扰动钉住；界面时间只由 tick()/advance() 推进——画面只随交互变
    ui.pinBoil(frozen);
    let time = 0;
    let frames = 0;
    let toasted = false;

    const render = (): void => {
      frames++;
      if (state.flash > 0) state.flash = Math.max(0, state.flash - ui.dt);
      // 冻结时背景也停住：背景动一分，整屏像素就都变了，自检的像素比对只剩界面的差异
      const sceneT = frozen ? 0 : time;
      if (name !== "joystick") drawTown(ui.ctx, opts.w, opts.h, sceneT);
      ui.begin(time);
      if (name === "joystick") {
        drawBattle(ui, state, sceneT);
      } else {
        // 先定页签：切页签后的内容与高亮出现在同一帧
        drawTabBar(ui, state);
        drawTopBar(ui, state);
        const chipsBottom = drawChips(ui, state);
        const bottom = ui.safe.y + ui.safe.h - KIT.tabBar - 8;
        const area = { x: ui.safe.x, y: chipsBottom + 8, w: ui.safe.w, h: bottom - chipsBottom - 8 };
        if (state.tab === 1) drawOrgPage(ui, state, area);
        else if (state.tab === 3) drawArmyPage(ui, state, area);
        else drawTownPage(ui, chipsBottom, bottom);
        drawSettingsSheet(ui, state);
        drawOfflineModal(ui, state);
        drawConfirmModal(ui, state);
        if (name === "toast" && !toasted) {
          toasted = true;
          ui.toast("已保存：铁剑 ×2 入库", "success");
        }
      }
      ui.end();
    };

    opts.onFrame(dt => {
      if (!frozen) time += dt;
      render();
    });
    render();

    const hook: Hook = {
      getState: () => ({
        ...state,
        joy: { ...state.joy },
        frames,
        time: Math.round(time * 1000) / 1000,
        bubble: ui.bubbleOpen() ? "open" : null,
        toast: ui.toastText(),
        scroll: Math.round(ui.remember("scroll:org", () => new ScrollState()).offset * 10) / 10,
        ids: ui.dumpHits().map(h => h.id),
      }),
      rectOf: id => ui.rectOf(id),
      advance: sec => {
        time += sec;
      },
      tick: (sec, steps = 1) => {
        for (let i = 0; i < steps; i++) {
          time += sec / steps;
          render();
        }
      },
      pendingIcons: () => ui.pendingIcons(),
      ownUnit: i => ownUnits[i] ?? null,
      debug: (x, y) => ({ pointers: ui.debugPointers(), hits: ui.debugHitsAt(x, y), mouse: ui.mouse, inside: ui.mouseInside, hover: ui.hoverId }),
      wrap: (text, size, maxWidth, maxLines) => ui.wrap(text, size, maxWidth, false, maxLines),
      measure: (text, size, bold) => ui.measure(text, size, bold),
      toast: (text, kind) => ui.toast(text, kind),
    };
    (globalThis as unknown as { __uiDemo: Hook }).__uiDemo = hook;
  },
};

export default mod;
