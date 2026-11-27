/* 管理页——组织页（一张组织卡＝槽位列表＋指令面板）与军备页。都是压在城镇上的黑玻璃大面板：
   标题行固定，正文整块是滚动视图（小屏放不下就滚，不在小屏上删内容）。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerY } from "../core/types";
import { drawText } from "../draw/text";
import { KIT } from "../draw/theme";
import { VFlow, vflow } from "../layout/flow";
import type { Tone } from "../widgets/row";
import { note, type DemoState } from "./state";

interface Item {
  icon: string;
  title: string;
  sub: string;
  value: string;
  tone?: Tone;
  badge?: true;
  hint?: string;
}

const ORGS: Item[] = [
  { icon: "斧头", title: "伐木队", sub: "主管在编 · 6 人", value: "原木 +3/时" },
  { icon: "十字镐", title: "采矿队", sub: "主管在编 · 4 人", value: "铁矿 +1/时" },
  { icon: "麦穗", title: "农垦队", sub: "主管在编 · 5 人", value: "农作物 +4/时" },
  { icon: "木锯", title: "木工房", sub: "主管在编 · 3 人", value: "木板 38/40" },
  { icon: "铁砧", title: "锻造坊", sub: "主管在编 · 2 人", value: "缺原料", tone: "danger", badge: true, hint: "锻造坊等铁矿：采矿队刚开采，第一车还没回仓。可以先去整线搭建里把运货线补上。" },
  { icon: "手推车", title: "运输队", sub: "主管在编 · 3 人", value: "3 车" },
];

const SQUADS: Item[] = [
  { icon: "短剑", title: "一班 · 剑士", sub: "班长在编 · 4 人", value: "铁剑 4", hint: "兵种不是职业，是装备出来的：手里是铁剑、会用，就是剑士。" },
  { icon: "长矛", title: "二班 · 矛兵", sub: "班长在编 · 5 人", value: "长矛 5" },
  { icon: "弓箭", title: "三班 · 弓手", sub: "班长在编 · 5 人", value: "缺箭矢 12", tone: "warn" },
];

const ORG_HINT = "组织树即构筑树：点卡片进下层，面包屑返回。点空槽自动放最合适的人；多坑位的同质岗再点一下就再加一人。";
const CMD_HINT = "指令面板：这里定的政策归这个组织自己管。按需生产＝产物压到库存线就歇，降下去自动复工。";
const ARMY_HINT = "常备军入驻市政厅军事槽，下辖班。编制即阵形：班的排列次序就是出战次序与前后排。";

/** 小节标题 + 右端「i」 */
function section(ui: Ui, id: string, r: Rect, title: string, hint: string): void {
  ui.label(r, title, { size: KIT.text.section, color: COLOR.textDim, bold: true });
  ui.hint(id, { x: r.x + r.w - 44, y: centerY(r) - 22, w: 44, h: 44 }, hint);
}

/** 一行"标题在上、进度条在下" */
function meter(ui: Ui, r: Rect, label: string, value: string, ratio: number, id: string, color?: string): void {
  drawText(ui.ctx, label, r.x + 2, r.y + 11, { size: KIT.text.sub, color: COLOR.textDim }, ui.dpr);
  drawText(ui.ctx, value, r.x + r.w - 2, r.y + 11, { size: KIT.text.chip, color: COLOR.text, bold: true, align: "right" }, ui.dpr);
  ui.progressBar({ x: r.x, y: r.y + 24, w: r.w, h: KIT.barH }, ratio, { id, color });
}

/** 一行"左标题副文、右控件" */
function setting(ui: Ui, r: Rect, title: string, sub: string): void {
  const tw = r.w - 150;
  drawText(ui.ctx, title, r.x + 2, centerY(r) - (sub ? 10 : 0), { size: KIT.text.body, color: COLOR.text, maxWidth: tw }, ui.dpr);
  if (sub) drawText(ui.ctx, sub, r.x + 2, centerY(r) + 11, { size: KIT.text.sub, color: COLOR.textDim, maxWidth: tw }, ui.dpr);
}

/** 列表：行间画波浪分隔，点行进下层 */
function list(ui: Ui, s: DemoState, f: VFlow, items: Item[], prefix: string, sc: { ensureVisible(top: number, bottom: number): void }): void {
  items.forEach((o, i) => {
    const r = f.row(58);
    if (i > 0) ui.separator({ x: r.x + 4, y: r.y - 4, w: r.w - 8, h: 8 });
    const sel = s.focus === i && s.flash > 0;
    if (ui.row(`${prefix}.${i}`, r, { ...o, chevron: true, selected: sel })) {
      ui.toast(`进入：${o.title}（卡片钻取）`);
      note(s, `${prefix}.row:${i}`);
    }
    // 被"直达"点名的行：滚到可见范围
    if (sel) sc.ensureVisible(r.y - 6, r.y + r.h + 6);
  });
}

export function drawOrgPage(ui: Ui, s: DemoState, area: Rect): void {
  const body = ui.panel(area, { id: "org", title: "市政厅", icon: "房屋", meta: "下辖 6 · 在编 9", hint: ORG_HINT });
  const sc = ui.beginScroll("org", body);
  const f = vflow({ x: 0, y: 8, w: body.w, h: 1e5 }, 8);

  let [a, b] = f.pair(48);
  if (ui.button("org.build", a, "筹建组织", { kind: "primary", icon: "卷轴", hint: "构筑＝在父组织面板下达筹建任务：先有一个待业的经办人，读条建出组织后他转任主管。" })) {
    ui.toast("打开筹建候选单（演示）");
    note(s, "org.build");
  }
  if (ui.button("org.line", b, "整线搭建", { icon: "科技树", hint: "整线＝把常见的一串组织排成一道筹建任务，少点几下。规则不变：仍然先有人、仍然读条、仍然占槽。" })) {
    ui.toast("整线：伐木线 / 运货线 / 铁剑线");
    note(s, "org.line");
  }
  [a, b] = f.pair(48);
  if (ui.button("org.remove", a, "撤销织坊", { kind: "danger" })) {
    s.confirm = "撤销织坊";
    note(s, "org.remove");
  }
  ui.button("org.expand", b, "加层", { disabled: true, reason: "缺 4 铁钉" });

  section(ui, "sec.cmd", f.row(30), "指令面板", CMD_HINT);
  s.policy = ui.segmented("org.policy", f.row(44), ["按需生产", "持续生产", "停工"], s.policy);
  s.haul = ui.toggle("org.haul", f.row(52), s.haul, { label: "收货回运", sub: "产出堆产地，开着才回运", hint: "物流是拉动制：产出默认堆在场地，仓库收货政策开着才回运。" });
  s.auto = ui.toggle("org.auto", f.row(52), s.auto, { label: "自动补员", sub: "人事局在编时生效", hint: "人事局自动补员：待业者优先，没人就从人手富余的非必须岗抽。" });
  const st = f.row(48);
  setting(ui, st, "库存线", "到线就歇，降下去复工");
  s.stock = ui.stepper("org.stock", { x: st.x + st.w - 137, y: st.y, w: 137, h: 48 }, s.stock, { min: 0, max: 60, step: 5 });

  meter(ui, f.row(38), "施工：民居扩建 · 立架", "62%", 0.62, "build");
  meter(ui, f.row(38), "训练：一班 · 挥砍", "40/100", 0.4, "train", COLOR.success);

  section(ui, "sec.orgs", f.row(30), "下辖组织", "点一张卡进下层：卡里是槽位列表和它自己的指令面板。");
  list(ui, s, f, ORGS, "org", sc);
  f.space(4);
  ui.endScroll(f.cursor);
}

export function drawArmyPage(ui: Ui, s: DemoState, area: Rect): void {
  const body = ui.panel(area, { id: "army", title: "常备军", icon: "短剑", meta: "3 班 · 14 人", hint: ARMY_HINT });
  const sc = ui.beginScroll("army", body);
  const f = vflow({ x: 0, y: 8, w: body.w, h: 1e5 }, 8);

  let [a, b] = f.pair(48);
  if (ui.button("army.recruit", a, "征兵", { kind: "primary", icon: "火柴人", hint: "征兵是从待业村民里征：是真的人离开生产岗位去当兵；退役回待业。" })) {
    ui.toast("待业 1 人 → 一班（演示）");
    note(s, "army.recruit");
  }
  if (ui.button("army.sort", b, "一键排序", { icon: "圆盾", hint: "按「盾前矛后弓在后」排好出战次序。" })) {
    ui.toast("已按 盾前矛后弓在后 排好");
    note(s, "army.sort");
  }
  section(ui, "sec.draft", f.row(30), "兵役制度", "动员兵役：战时集结，动员期间产率减半。常备兵役：职业兵，产线不受影响，装备损耗由军需岗办领用。");
  s.draft = ui.segmented("army.draft", f.row(44), ["动员兵役", "常备兵役"], s.draft);
  meter(ui, f.row(38), "训练：一班 · 挥砍", "40/100", 0.4, "train.a", COLOR.success);
  section(ui, "sec.squads", f.row(30), "编制", "长按或点「i」看每个班的说明。");
  list(ui, s, f, SQUADS, "army", sc);
  const order = f.row(52);
  ui.row("army.order", order, { title: "出战次序", sub: "盾前 · 矛后 · 弓在后", value: "已排好", tone: "success", static: true });
  ui.separator({ x: order.x + 4, y: order.y - 4, w: order.w - 8, h: 8 });
  const [c, d] = f.pair(48);
  if (ui.button("army.train", c, "训练", { icon: "哨子", hint: "训练营对整只编制施训：攒满 100 点内部进度涨 1 点属性，或让全员学会一项技能。目标技能须教官会。" })) {
    ui.toast("训练：一班 · 挥砍 +2");
    note(s, "army.train");
  }
  if (ui.button("army.gear", d, "配装", { icon: "背包", hint: "军需岗从库房领兵器甲胄发给班里。手里是什么、会不会用，就是什么兵。" })) {
    ui.toast("配装：军需岗领用（演示）");
    note(s, "army.gear");
  }
  f.space(4);
  ui.endScroll(f.cursor);
}
