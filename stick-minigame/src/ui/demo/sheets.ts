/* 抽屉与模态的演示内容——设置抽屉、离线报告、确认框。
   三者都只认状态里的布尔值（确认框认一个字符串）：关闭请求改状态，关闭动画由框架走完。
   高度都在开窗之前按内容算好（行高 × 行数），不写死——小屏多折一行也不溢出。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { KIT } from "../draw/theme";
import { vflow } from "../layout/flow";
import { note, type DemoState } from "./state";

const HEALTH = "抵制不良游戏，拒绝盗版游戏。注意自我保护，谨防受骗上当。适度游戏益脑，沉迷游戏伤身。合理安排时间，享受健康生活。";
const NOTE_SIZE = KIT.text.note;

/** 健康忠告在给定宽度下占几行、多高（最多 4 行，再多由省略号收尾） */
function noteBox(ui: Ui, w: number): { h: number; lines: number } {
  const lines = ui.wrap(HEALTH, NOTE_SIZE, w, false, 4).length;
  return { h: Math.ceil(lines * NOTE_SIZE * KIT.lineHeight) + 4, lines };
}

/** 设置抽屉的内容高度：三行开关 + 画质 + 账号行 + 忠告 + 底部按钮，行距 8 */
function sheetHeight(ui: Ui): number {
  // 抽屉横贯屏宽，内容区宽＝屏宽减两侧内边距
  return 52 * 3 + 44 + 52 + noteBox(ui, ui.w - KIT.padPanel * 2).h + 48 + 8 * 6;
}

/** 设置抽屉：开关 ×3、画质单选、账号行、健康忠告、恢复默认与主行动 */
export function drawSettingsSheet(ui: Ui, s: DemoState): void {
  const body = ui.beginSheet("settings", {
    open: s.sheet,
    height: sheetHeight(ui),
    title: "设置",
    icon: "齿轮",
    onRequestClose: () => {
      if (s.sheet) {
        s.sheet = false;
        note(s, "sheet.close");
      }
    },
  });
  if (!body) return;
  const f = vflow(body, 8);
  s.music = ui.toggle("set.music", f.row(52), s.music, { label: "音乐", sub: "战鼓、号角与城镇小调" });
  s.sfx = ui.toggle("set.sfx", f.row(52), s.sfx, { label: "音效", sub: "点击、挥砍与落成" });
  s.haptic = ui.toggle("set.haptic", f.row(52), s.haptic, { label: "震动", sub: "受击与下号令时轻震" });
  s.gfx = ui.segmented("set.gfx", f.row(44), ["省电", "均衡", "高清"], s.gfx);
  if (ui.row("set.account", f.row(52), { title: "账号与存档", sub: "自动保存 · 第 3 天 08:10", chevron: true })) {
    ui.toast("存档分片保存，可迁移（演示）");
    note(s, "set.account");
  }
  const nb = noteBox(ui, body.w);
  ui.label(f.row(nb.h), HEALTH, { size: NOTE_SIZE, color: COLOR.textDim, maxLines: nb.lines });
  const [reset, done] = f.pair(48, 1, 1.45);
  if (ui.button("set.reset", reset, "恢复默认", { hint: "把音乐、音效、画质调回默认值；要先过一道确认框。" })) {
    s.confirm = "恢复默认";
    note(s, "set.reset");
  }
  if (ui.button("set.done", done, "完成", { kind: "primary" })) {
    s.sheet = false;
    note(s, "sheet.done");
  }
  ui.endSheet();
}

const GAINS = [
  { icon: "原木", title: "原木", value: "+12" },
  { icon: "麦穗", title: "农作物", value: "+9" },
  { icon: "铁砧", title: "铁锭", value: "+2" },
  { icon: "矢量示例", title: "矢量顶位", value: "示例" },
];

/** 离线报告：回来的第一件事。每一项都对应城里真实发生的事 */
export function drawOfflineModal(ui: Ui, s: DemoState): void {
  const body = ui.beginModal("offline", {
    open: s.modal,
    width: 332,
    height: 48 + 50 * 3 + 44 + 48 + 8 * 5,
    title: "离线报告",
    icon: "沙漏",
    dismissOnBackdrop: true,
    onRequestClose: () => (s.modal = false),
  });
  if (!body) return;
  const f = vflow(body, 8);
  ui.label(f.row(48), "你离开了 2 时 15 分，小城照常运转：", { size: KIT.text.value, maxLines: 2 });
  for (const g of GAINS) {
    ui.row(`off.${g.title}`, f.row(50), { title: g.title, icon: g.icon, value: g.value, tone: "success", static: true });
  }
  ui.label(f.row(44), "锻造坊打出了 2 把铁剑，已入库。", { size: KIT.text.sub, color: COLOR.textDim, maxLines: 2 });
  if (ui.button("off.ok", f.row(48), "收下", { kind: "primary" })) {
    s.modal = false;
    note(s, "offline.ok");
  }
  ui.endModal();
}

/** 确认框文案表：键＝状态里 confirm 的字符串 */
const CONFIRMS: Record<string, { body: string; yes: string; done: string }> = {
  撤销织坊: { body: "在办的筹建单一并作废，已付的料退回仓库。织匠回待业名册。", yes: "确认撤销", done: "已撤销织坊，料已退库" },
  恢复默认: { body: "音乐、音效、画质回到默认，震动保持关闭。存档不受影响。", yes: "确认恢复", done: "已恢复默认设置" },
};

/** 危险确认框：主行动是红色的确认键，另一边是普通的取消 */
export function drawConfirmModal(ui: Ui, s: DemoState): void {
  // 关闭动画期间还得有内容可画：记住最后一次开的是哪一个
  const last = ui.remember("confirm:last", () => ({ key: "" }));
  if (s.confirm) last.key = s.confirm;
  const spec = CONFIRMS[last.key];
  if (!spec) return;
  const body = ui.beginModal("confirm", {
    open: !!s.confirm,
    width: 320,
    height: 76 + 48 + 12,
    title: `${last.key}？`,
    onRequestClose: () => (s.confirm = null),
  });
  if (!body) return;
  const f = vflow(body, 12);
  ui.label(f.row(76), spec.body, { size: KIT.text.body, maxLines: 3 });
  const [no, yes] = f.pair(48, 1, 1.25);
  if (ui.button("cf.no", no, "取消")) s.confirm = null;
  if (ui.button("cf.yes", yes, spec.yes, { kind: "danger" })) {
    s.confirm = null;
    ui.toast(spec.done);
    if (last.key === "恢复默认") {
      s.music = true;
      s.sfx = true;
      s.gfx = 1;
      s.haptic = false;
    }
    note(s, `confirm.yes:${last.key}`);
  }
  ui.endModal();
}
