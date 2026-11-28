<script setup>
import { computed, onMounted, onBeforeUnmount } from "vue";
import { S, ORG_PANELS, ARTS, person, membersOf, idle, slotProduct, slotCap, housingCap, mineBufCap,
         militiaCap, toggleMobilized, select, stallInfo, wipOf, orgEquip, targetHit, targetOf, targetResOf,
         stepBlock, orgMods, conscriptFolk, disbandMilitia, inviteImmigrant, refreshIntel } from "../sim.js";
import GatherPanel from "./console/GatherPanel.vue";
import LogisticsPanel from "./console/LogisticsPanel.vue";
import MilitaryPanel from "./console/MilitaryPanel.vue";
import TrainingPanel from "./console/TrainingPanel.vue";
import BuildPanel from "./console/BuildPanel.vue";
import OfficePanel from "./console/OfficePanel.vue";
import AggregatePanel from "./console/AggregatePanel.vue";

/* 业务面板：只放部门职能控件与业务数字，不放人事、不放组织结构控制。
   市政厅＝五张部门职能卡；工厂＝按工序依赖排成的产线（来料→工序段→出品，底部运行设定/辅机），
   排版跟着生产结构走，不是等宽卡片阵列。扁平样式：指示灯/量条/流程都用主题色平铺。 */
/* 业务面板只在「选中组织且没选中具体槽」时打开：卡头＝中控台，槽行＝派工弹层 */
const org = computed(() => (S.sel && !S.selSlot && S.orgs[S.sel]) || null);
function close() { select(null); }
function onKey(e) { if (e.key === "Escape" && org.value) close(); }
onMounted(() => window.addEventListener("keydown", onKey));
onBeforeUnmount(() => window.removeEventListener("keydown", onKey));

const isHall = computed(() => org.value?.kind === "hall");
/* 组织家族：不同业务面用不同控制台版式（同一弹窗壳，内容各特化） */
const family = computed(() => {
  const o = org.value; if (!o) return "";
  if (o.kind === "hall") return "hall";
  if (o.steps?.length) return "factory";
  if (["伐木队", "采矿队", "农垦队"].includes(o.template)) return "gather";
  if (o.template === "运输队") return "logistics";
  if (o.template === "常备军") return "military";
  if (o.template === "训练营") return "training";
  if (["工程队", "木作班", "泥瓦班"].includes(o.template)) return "build";
  if (["生产局", "采集中心", "制造中心"].includes(o.template)) return "aggregate";
  if (/总坊|总队/.test(o.template)) return "aggregate";
  if (["林务所", "矿务所", "农务所", "库务所", "人事局", "情报局"].includes(o.template)) return "office";
  return "misc";
});
const custom = computed(() => ["gather", "logistics", "military", "training", "build", "aggregate", "office"].includes(family.value));
const P = computed(() => S.personnel || { auto: "开", adjust: "开" });
function toggleP(key) {
  if (!S.personnel) S.personnel = { auto: "开", adjust: "开" };
  S.personnel[key] = S.personnel[key] === "关" ? "开" : "关";
}
const militia = computed(() => (S.conscript || []).length);
const milCap = computed(() => militiaCap());
const milStaffed = computed(() => Object.values(S.orgs).some(o =>
  o.template === "常备军" ? o.slots["军事"].persons.length > 0 : false)
  || !!S.orgs.o01?.slots["军事"]?.persons.length);
const duty = fn => {
  const sl = org.value?.slots?.[fn];
  return !!sl && (sl.persons.length > 0 ||
    (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0));
};
const canInvite = computed(() => (S.res["农作物"] || 0) >= 10 && housingCap() > S.people.length);
const snapAge = computed(() => S.snap ? Math.max(0, Math.floor(S.hours - S.snap.at)) : null);
const intakeOn = computed(() => ["原木", "铁矿", "农作物"].filter(r => S.intake[r]).length);
const pct = (a, b) => Math.max(0, Math.min(100, b > 0 ? (a / b) * 100 : 0));
const fmt = v => v >= 100 ? v.toFixed(0) : v.toFixed(1);

/* 机构入驻卡的基础控件（机构首项运行设置） */
const panelsOf = o => (o ? (ORG_PANELS[o.template] || []) : []);
function choicesOf(o, opt) {
  if (opt.key !== "库存目标") return opt.choices;
  const k = S.buildings["仓库"]?.length || 1;
  return [["不限", opt.choices[0][1]],
    ...[20, 40, 80, 160].map(n => [`满${n * k}`,
      `产物库存≥${n * k} 歇线——满仓歇工、低于自动复工（军需式按需生产）`])];
}
function choose(o, opt, choice) { o.settings[opt.key] = choice; }
const lacks = c => c[2]?.need && S.res[c[2].need] < 1;
const instOrgOf = sl => sl.institution ? S.orgs[sl.institution] || null : null;
const instPanel = sub => (sub ? (panelsOf(sub)[0] || null) : null);

/* 训练营 */
const traineeId = computed({
  get: () => org.value?.settings["受训组织"] || "",
  set: v => { if (org.value) org.value.settings["受训组织"] = v; },
});
const traineeOrg = computed(() => {
  const id = org.value?.settings["受训组织"];
  return id && S.orgs[id] ? S.orgs[id] : null;
});
const goal = computed({
  get: () => org.value?.settings["训练目标"] || "属性·cft",
  set: v => { if (org.value) { org.value.settings["训练目标"] = v; org.value.trainProg = 0; } },
});
const goalOk = computed(() => {
  const g = goal.value;
  if (!g.startsWith("技能·")) return true;
  const camp = org.value;
  return (camp?.slots["教官"].persons || []).some(pid => person(pid)?.skills.includes(g.slice(3)));
});

/* ── 工厂产线：工序按半成品依赖分段（无 wipIn＝来料段），段内保留工序序 ── */
const ROMAN = ["Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ", "Ⅵ", "Ⅶ", "Ⅷ"];
const inTxtOf = st => st.inCity
  ? Object.entries(st.inCity).map(([r, n]) => n > 1 ? r + "×" + n : r).join("+")
  : st.wipIn ? st.wipIn + (st.altCity ? "/" + Object.keys(st.altCity).join("/") : "")
  : "—";
const outTxtOf = st => st.outCity
  ? Object.entries(st.outCity).map(([r, n]) => n > 1 ? r + "×" + n : r).join("+")
  : (st.wip || "—");

function factoryModel(o) {
  const outResOf = st => Object.keys(st.outCity || {});
  const internal = new Set(o.steps.flatMap(outResOf));   // 本厂自己能产出的物料（含成品与流转料）
  const producerOfWip = w => o.steps.find(s => s.wip === w);
  const producerOfRes = r => o.steps.find(s => r in (s.outCity || {}));
  const memo = new Map();
  const depthOf = (st, guard = 0) => {
    if (memo.has(st)) return memo.get(st);
    memo.set(st, 0);   // 先落 0 防环
    let d = 0;
    const ups = [];
    if (st.wipIn) {
      const p = producerOfWip(st.wipIn);
      if (p) ups.push(p);
    }
    /* 走仓库的流转料（如木材→刨光→木板）也是工序依赖，不只在厂内 wip 上 */
    for (const r of Object.keys(st.inCity || {})) {
      const p = producerOfRes(r);
      if (p && p !== st) ups.push(p);
    }
    for (const p of ups) if (guard < 8) d = Math.max(d, depthOf(p, guard + 1) + 1);
    memo.set(st, d);
    return d;
  };
  const byStage = [];
  o.steps.forEach((st, i) => {
    const d = depthOf(st);
    (byStage[d] ||= []).push({ st, i });
  });
  /* 工时份额：与 tick 同口径——可开工工序间按 出材偏好 2:1 加权均摊 */
  const pref = o.settings["出材偏好"];
  const weights = o.steps.map(st => {
    if (!pref) return 1;
    const main = pref === "优先木材" ? "锯解" : "刨光";
    return st.name === main ? 2 : 1;
  });
  const live = o.steps.map(st => !stepBlock(o, st));
  const wSum = weights.reduce((a, b, i) => a + (live[i] ? b : 0), 0);
  const workers = membersOf(o);
  const idleAll = targetHit(o) || !o.bldg || !workers;

  const stages = byStage.filter(Boolean).map((items, d) => {
    const consumedWip = new Set(o.steps.map(s => s.wipIn).filter(Boolean));
    const steps = items.map(({ st }) => {
      const block = stepBlock(o, st);
      const state = idleAll
        ? { k: targetHit(o) ? "idle" : "off", t: targetHit(o) ? "达标歇线" : (!o.bldg ? "未驻建筑" : "无人") }
        : block ? { k: /缺料|断料/.test(block) ? "wait" : "off", t: block }
        : { k: "run", t: "开工" };
      return {
        st,
        state,
        inTxt: inTxtOf(st),
        outTxt: outTxtOf(st),
        equip: st.equip,
        equipOk: orgEquip(o, st.equip),
        /* 被下道吃掉的半成品在消费段段头已有量条，工序卡不再重复；无人消费的才在卡上亮 */
        wipStock: st.wip && !consumedWip.has(st.wip) ? (wipOf(o)[st.wip] || 0) : null,
        slot: o.slots[st.name] || null,
        labor: !idleAll && state.k === "run" && wSum ? workers * weights[o.steps.indexOf(st)] / wSum : 0,
      };
    });
    const uniq = arr => [...new Set(arr)];
    const wips = uniq(items.map(x => x.st.wipIn).filter(Boolean));
    const feeds = uniq(items.flatMap(x => Object.keys(x.st.inCity || {})).filter(r => internal.has(r)));
    const alts = uniq(items.flatMap(x => x.st.altCity ? Object.keys(x.st.altCity) : []));
    const extIns = uniq(items.flatMap(x => Object.keys(x.st.inCity || {})).filter(r => !internal.has(r)));
    /* 段头：吃的是厂内半成品（wip/仓库流转料）；来料段吃外部原料 */
    const inLabel = [...wips, ...feeds].join("/") || extIns.join("/");
    return { d, steps, wips, feeds, alts, inLabel };
  });

  const ins = [...new Set(o.steps.flatMap(st => [
    ...Object.keys(st.inCity || {}), ...Object.keys(st.altCity || {})]).filter(r => !internal.has(r)))];
  const outs = [...new Set(o.steps.flatMap(outResOf))];
  return { stages, ins, outs, target: targetResOf(o) };
}
const factory = computed(() => (org.value?.steps?.length ? factoryModel(org.value) : null));

/* 辅机/班组：不占工序的槽（风箱/上料/窑头/采药…）——只报在岗与功效，不在这里安排人 */
const AUX_EFF = { "风箱": ["熔炼", "熔炼提速 20%"], "上料": ["冶炼", "冶炼提速 20%"], "鼓风": ["冶炼", "冶炼提速 20%"] };
function auxRows(o) {
  const rows = [];
  for (const [fn, sl] of Object.entries(o.slots)) {
    if (sl.def.step !== undefined) continue;
    const n = sl.persons.length;
    const cap = sl.def.homog ? slotCap(o, sl) : 1;
    let extra = "";
    if (sl.def.terrain) {
      const pile = S.buf[sl.def.terrain + "|" + slotProduct(sl)] || 0;
      extra = `｜${sl.def.terrain}场地堆 ${pile.toFixed(0)}`;
    } else if (sl.institution) {
      extra = "｜下辖 " + (S.orgs[sl.institution]?.name || "");
    } else if (/信息/.test(fn)) {
      extra = n ? "｜通报开" : "｜通报停";
    } else if (AUX_EFF[fn] && o.steps.some(st => st.name === AUX_EFF[fn][0])) {
      extra = "｜" + AUX_EFF[fn][1];
    }
    rows.push({
      key: fn, n, cap,
      label: `${fn} ${n}/${cap}`,
      cls: n > 0 ? "on" : "off",
      title: (sl.def.role || "") + extra,
      enter: sl.institution || "",
    });
  }
  return rows;
}
const aux = computed(() => (org.value && factory.value ? auxRows(org.value) : []));
/* 该组织吃到的产能加成（与 tick 乘区同源）：只亮生效项，未生效项收在悬停里 */
const modsOn = computed(() => (org.value ? orgMods(org.value).filter(m => m.on) : []));
const modsOff = computed(() => (org.value ? orgMods(org.value).filter(m => !m.on) : []));

/* 市政厅五职能卡（教育已撤） */
const HALL_FNS = ["军事", "行政", "生产", "运输", "情报"];
const hallCards = computed(() => {
  const o = org.value; if (!o) return [];
  return HALL_FNS.map(fn => ({ key: fn, fn, sl: o.slots[fn] || null })).filter(c => c.sl);
});

/* 其余组织：采集/信息/机构/设置/训练 卡（工厂走产线，不在此列） */
const orgCards = computed(() => {
  const o = org.value; if (!o) return [];
  const out = [];
  for (const [fn, sl] of Object.entries(o.slots)) {
    if (sl.def.terrain) out.push({ key: fn, kind: "gather", fn, sl });
    else if (sl.institution) out.push({ key: fn, kind: "inst", fn, sl });
    else if (/信息/.test(fn)) out.push({ key: fn, kind: "info", fn, sl });
  }
  for (const opt of panelsOf(o)) out.push({ key: "set:" + opt.key, kind: "set", opt });
  if (o.template === "训练营") out.push({ key: "train", kind: "train" });
  return out;
});
const cards = computed(() => isHall.value ? hallCards.value : orgCards.value);
const cols = computed(() => {
  const n = cards.value.length;
  if (n <= 4) return Math.max(1, n);
  if (n <= 6) return 3;
  return 4;
});
const consoleW = computed(() => cols.value * 190 + (cols.value - 1) * 6 + 28);
const INTAKE = ["原木", "铁矿", "农作物"];
const pileOf = sl => S.buf[(sl.def.terrain || "") + "|" + slotProduct(sl)] || 0;
const pileCap = sl => sl.def.terrain && ["矿洞"].includes(sl.def.terrain) ? mineBufCap() : 0;
const infoOn = sl => sl.persons.length > 0 ||
  (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0);
</script>

<template>
  <div v-if="org" class="cmask" @click.self="close">
    <div class="console" :class="{ auto: !!factory || custom }" :style="!factory && !custom ? { width: consoleW + 'px' } : {}">
      <div class="chead">
        <span class="led" :class="stallInfo(org) ? 'off' : 'on'"></span>
        <span class="cname">{{ org.name }}</span>
        <span class="ctier">L{{ org.tier }}</span>
        <span v-if="stallInfo(org)" class="stall" :title="stallInfo(org)">⏸ {{ stallInfo(org) }}</span>
        <button class="cx" title="关闭（Esc）" @click="close">×</button>
      </div>

      <!-- 市政厅：五张部门职能卡 -->
      <div v-if="isHall" class="cards">
        <div v-for="c in hallCards" :key="c.key" class="card">
          <!-- 军事 -->
          <template v-if="c.fn === '军事'">
            <div class="ct"><i class="led" :class="S.mobilized ? 'on amber' : (duty('军事') ? 'on' : 'off')"></i>军事
              <span class="rt">民兵 {{ militia }}/{{ milCap }}</span></div>
            <div class="bar"><i :style="{ width: pct(militia, milCap) + '%' }"></i></div>
            <div class="ctl">
              <button class="mini" :disabled="!duty('军事') || !idle().length || militia >= milCap"
                      :title="!duty('军事') ? '军事岗无人——无人领军' : !idle().length ? '无待业村民可征召'
                        : militia >= milCap ? '民兵已满编——增设哨卫才能扩编（每名哨卫 +5 上限）' : '征召待业村民入民兵名册'"
                      @click="conscriptFolk()">征召</button>
              <button class="mini" :disabled="!duty('军事') || !militia"
                      :title="!militia ? '民兵名册为空' : '遣散全部民兵，回待业'"
                      @click="disbandMilitia()">遣散</button>
              <button class="mini" :class="{ on: S.mobilized }" :disabled="!milStaffed"
                      :title="milStaffed ? '耕战一体：动员后产率减半（常备兵役职业兵不减产）' : '需动员官在编（市政厅军事槽或常备军军事槽）'"
                      @click="toggleMobilized()">{{ S.mobilized ? "解除" : "动员" }}</button>
            </div>
            <template v-if="instOrgOf(c.sl)">
              <div class="ctl" v-if="instPanel(instOrgOf(c.sl))">
                <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini"
                        :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                        :title="ch[1]"
                        @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
              </div>
              <button class="mini wide" @click="select(c.sl.institution)">进入常备军 ›</button>
            </template>
          </template>
          <!-- 行政 -->
          <template v-else-if="c.fn === '行政'">
            <div class="ct"><i class="led" :class="duty('行政') ? 'on' : 'off'"></i>行政
              <span class="rt">待业 {{ idle().length }}</span></div>
            <div class="bar"><i :style="{ width: pct(idle().length, S.people.length) + '%' }"></i></div>
            <div class="ctl">
              <button class="mini" :class="{ on: P.auto !== '关' }" :disabled="!duty('行政')"
                      :title="duty('行政') ? '开：待业者补进缺员的必须岗（人事岗越多补得越勤）' : '行政槽无人——补员停'"
                      @click="toggleP('auto')">补员</button>
              <button class="mini" :class="{ on: P.adjust !== '关' }" :disabled="!duty('行政')"
                      :title="duty('行政') ? '开：无闲人时从多人非必须岗匀一人补缺（不拆必须岗）' : '行政槽无人——调剂停'"
                      @click="toggleP('adjust')">调剂</button>
            </div>
            <button class="mini wide" :disabled="!duty('行政') || !canInvite"
                    :title="!duty('行政') ? '行政槽无人——无人办招揽'
                      : housingCap() <= S.people.length ? '无空床——先建民居/装床铺'
                      : (S.res['农作物'] || 0) < 10 ? '安家口粮不足（需农作物 10）' : '空床＋安家口粮 10，吸引外来匠人'"
                    @click="inviteImmigrant()">招揽移民（粮 10）</button>
            <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入人事局 ›</button>
          </template>
          <!-- 生产 -->
          <template v-else-if="c.fn === '生产'">
            <div class="ct"><i class="led" :class="duty('生产') ? 'on' : 'off'"></i>生产
              <span class="rt">在建 {{ S.buildOrders.length }}</span></div>
            <div class="modes">
              <button v-for="l in ['均匀', '原木', '铁矿', '农作物']" :key="l" class="mode"
                      :class="{ on: S.idleLine === l }" :disabled="!duty('生产')"
                      :title="duty('生产') ? '散工（生产槽/生产局·采集岗）泛采集去向：均匀分摊或偏某条线' : '生产槽无人——散工没有督办者'"
                      @click="S.idleLine = l">{{ l }}</button>
            </div>
            <div class="st">散工去向 · 泛采集</div>
            <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入生产局 ›</button>
          </template>
          <!-- 运输 -->
          <template v-else-if="c.fn === '运输'">
            <div class="ct"><i class="led" :class="duty('运输') ? 'on' : 'off'"></i>运输
              <span class="rt">收货 {{ intakeOn }}/3</span></div>
            <div class="chans">
              <div v-for="r in INTAKE" :key="r" class="chan" :class="{ on: S.intake[r] }"
                   :title="S.intake[r] ? '收货中' : '停收'" @click="duty('运输') && (S.intake[r] = !S.intake[r])">
                <i class="led" :class="S.intake[r] ? 'on' : 'off'"></i>{{ r }}<span class="cv">{{ S.intake[r] ? "收" : "停" }}</span>
              </div>
            </div>
            <button v-if="instOrgOf(c.sl)" class="mini wide"
                    @click="select(c.sl.institution)">进入运输队{{ instOrgOf(c.sl).settings["载具"] ? " · " + instOrgOf(c.sl).settings["载具"] : "" }} ›</button>
          </template>
          <!-- 情报 -->
          <template v-else-if="c.fn === '情报'">
            <div class="ct"><i class="led" :class="duty('情报') ? 'on' : 'off'"></i>情报
              <span class="rt">{{ snapAge === null ? "无快照" : snapAge + " 时" }}</span></div>
            <div class="bar"><i :style="{ width: pct(snapAge === null ? 24 : snapAge, 24) + '%' }"></i></div>
            <div class="ctl">
              <button class="mini" :disabled="!duty('情报')"
                      :title="duty('情报') ? '立刻把各线文书汇总成快照（平时按情报链周期自动更新）' : '情报岗无人——无人汇总文书'"
                      @click="refreshIntel()">汇总一次</button>
            </div>
            <div class="st">一站式总览</div>
            <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入情报局 ›</button>
          </template>
        </div>
      </div>

      <!-- 工厂：产线排版（来料 → 工序段 → 出品；底部运行设定与辅机） -->
      <template v-else-if="factory">
        <div class="pipe">
          <div v-if="factory.ins.length" class="pcol pio">
            <div class="ph">来料</div>
            <div v-for="r in factory.ins" :key="r" class="res" :class="{ low: (S.res[r] || 0) < .001 }">
              <span>{{ r }}</span><b>{{ fmt(S.res[r] || 0) }}</b>
            </div>
          </div>
          <div v-for="sg in factory.stages" :key="sg.d" class="pcol pstage">
            <div class="ph">
              <span>工序{{ ROMAN[sg.d] || sg.d + 1 }}</span>
              <span class="pin" v-if="!sg.wips.length && !sg.feeds.length"
                    :title="'本段吃：' + sg.inLabel">{{ sg.inLabel || "—" }}</span>
            </div>
            <div v-for="w in sg.wips" :key="w" class="wiprow" :class="{ full: (wipOf(org)[w] || 0) >= 20 }">
              <span>{{ w }}</span><b>{{ (wipOf(org)[w] || 0).toFixed(1) }}/20</b>
              <div class="bar"><i :class="{ mid: (wipOf(org)[w] || 0) >= 16, full: (wipOf(org)[w] || 0) >= 20 }"
                   :style="{ width: pct(wipOf(org)[w] || 0, 20) + '%' }"></i></div>
            </div>
            <!-- 走仓库的流转料：吃上一段的产出，库存直接读仓库 -->
            <div v-for="r in sg.feeds" :key="'f' + r" class="feedrow" :class="{ low: (S.res[r] || 0) < .001 }">
              <span>吃 {{ r }}</span><b>{{ fmt(S.res[r] || 0) }}</b>
            </div>
            <div v-for="x in sg.steps" :key="x.st.name" class="step" :class="x.state.k">
              <div class="s1">
                <i class="led" :class="x.state.k === 'run' ? 'on' : x.state.k === 'wait' ? 'on amber' : ''"></i>
                <b>{{ x.st.name }}</b>
                <span class="sst">{{ x.state.t }}</span>
                <span v-if="x.labor" class="slabor">{{ x.labor.toFixed(1) }}工</span>
              </div>
              <div class="flow">
                <span class="cell" :title="x.inTxt">{{ x.inTxt }}</span>
                <span class="arr">→</span>
                <span class="cell eq" :class="{ miss: !x.equipOk }" :title="x.equip">{{ x.equip }}</span>
                <span class="arr">→</span>
                <span class="cell out" :title="x.outTxt">{{ x.outTxt }}</span>
              </div>
              <div class="s3">
                <span v-if="x.wipStock !== null">在制 {{ x.wipStock.toFixed(1) }}/20</span>
                <span v-if="x.slot && !x.slot.persons.length" class="borrow">本槽空·借调</span>
                <span v-if="sg.alts.length && x.st.altCity" class="alt">可吃{{ Object.keys(x.st.altCity).join("/") }}</span>
              </div>
            </div>
          </div>
          <div v-if="factory.outs.length" class="pcol pio">
            <div class="ph">出品</div>
            <div v-for="r in factory.outs" :key="r" class="res" :class="{ hit: r === factory.target && targetHit(org) }">
              <span>{{ r }}</span><b>{{ fmt(S.res[r] || 0) }}</b>
            </div>
            <template v-if="factory.target">
              <div class="bar tbar"><i :class="{ full: targetHit(org) }"
                   :style="{ width: pct(S.res[factory.target] || 0, targetOf(org)) + '%' }"></i></div>
              <div class="st">{{ targetOf(org) === Infinity ? "库存目标 不限" : "库存目标 满" + targetOf(org) }}</div>
            </template>
          </div>
        </div>
        <div class="pfoot">
          <div v-for="opt in panelsOf(org)" :key="opt.key" class="setgrp">
            <span class="sk">{{ opt.key }}</span>
            <button v-for="ch in choicesOf(org, opt)" :key="ch[0]" class="mini"
                    :class="{ on: org.settings[opt.key] === ch[0] }"
                    :disabled="lacks(ch)" :title="ch[1]"
                    @click="choose(org, opt, ch[0])">{{ ch[0] }}</button>
          </div>
          <div v-if="aux.length" class="auxgrp">
            <span class="sk">辅机/班组</span>
            <span v-for="a in aux" :key="a.key" class="auxchip" :class="a.cls" :title="a.title"
                  @click="a.enter && select(a.enter)">{{ a.label }}</span>
          </div>
          <div v-if="modsOn.length || modsOff.length" class="auxgrp modsgrp">
            <span class="sk">产能加成</span>
            <span v-for="m in modsOn" :key="m.fn + m.text" class="auxchip on" :title="m.text">{{ m.text }}</span>
            <span v-if="modsOff.length" class="auxchip off"
                  :title="modsOff.map(m => m.text).join('\n')">另有 {{ modsOff.length }} 项未生效</span>
          </div>
        </div>
      </template>

      <!-- 家族业务面板：采集 / 运输 / 军政 / 训练 / 施工 / 所务 / 统筹 -->
      <GatherPanel v-else-if="family === 'gather'" :org="org" />
      <LogisticsPanel v-else-if="family === 'logistics'" :org="org" />
      <MilitaryPanel v-else-if="family === 'military'" :org="org" />
      <TrainingPanel v-else-if="family === 'training'" :org="org" />
      <BuildPanel v-else-if="family === 'build'" :org="org" />
      <OfficePanel v-else-if="family === 'office'" :org="org" />
      <AggregatePanel v-else-if="family === 'aggregate'" :org="org" />

      <!-- 兜底：未知模板用通用卡 -->
      <div v-else class="cards">
        <div v-for="c in orgCards" :key="c.key" class="card">
          <template v-if="c.kind === 'gather'">
            <div class="ct"><i class="led" :class="infoOn(c.sl) ? 'on' : 'off'"></i>{{ c.fn }}<span class="rt">{{ slotProduct(c.sl) }}</span></div>
            <div class="bar"><i :style="{ width: pileCap(c.sl) ? pct(pileOf(c.sl), pileCap(c.sl)) + '%' : (pileOf(c.sl) ? 100 : 0) + '%' }"></i></div>
            <div class="kv2"><span>场地堆</span><b>{{ pileOf(c.sl).toFixed(0) }}{{ pileCap(c.sl) ? " / " + pileCap(c.sl) : "" }}</b></div>
          </template>
          <template v-else-if="c.kind === 'info'">
            <div class="ct"><i class="led" :class="infoOn(c.sl) ? 'on' : 'off'"></i>{{ c.fn }}<span class="rt">{{ infoOn(c.sl) ? "通报开" : "通报停" }}</span></div>
          </template>
          <template v-else-if="c.kind === 'inst'">
            <div class="ct"><i class="led on"></i>{{ c.fn }}<span class="rt">{{ S.orgs[c.sl.institution]?.name }}</span></div>
            <div class="ctl" v-if="instPanel(instOrgOf(c.sl))">
              <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini"
                      :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                      :disabled="lacks(ch)" @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
            </div>
            <button class="mini wide" @click="select(c.sl.institution)">进入该组织 ›</button>
          </template>
          <template v-else-if="c.kind === 'set'">
            <div class="ct"><i class="led on"></i>{{ c.opt.key }}</div>
            <div class="ctl">
              <button v-for="ch in choicesOf(org, c.opt)" :key="ch[0]" class="mini"
                      :class="{ on: org.settings[c.opt.key] === ch[0] }"
                      :disabled="lacks(ch)" :title="ch[1]"
                      @click="choose(org, c.opt, ch[0])">{{ ch[0] }}</button>
            </div>
          </template>
          <template v-else-if="c.kind === 'train'">
            <div class="ct"><i class="led on"></i>受训</div>
            <select v-model="traineeId" class="tsel">
              <option value="">受训组织…</option>
              <option v-for="x in S.order.filter(y => y !== org.id && S.orgs[y] && S.orgs[y].kind !== 'hall' && S.orgs[y].template !== '训练营')"
                      :key="x" :value="x">{{ S.orgs[x].name }}</option>
            </select>
            <select v-model="goal" class="tsel">
              <optgroup label="属性 +1">
                <option v-for="[k, n] of [['str','力量'],['int','智力'],['agi','敏捷'],['cft','灵巧'],['cmd','组织']]" :key="k" :value="'属性·' + k">{{ n }} +1</option>
              </optgroup>
              <optgroup label="技能">
                <option v-for="a of ARTS" :key="a" :value="'技能·' + a">{{ a }}</option>
              </optgroup>
            </select>
            <div class="st" :class="{ bad: !goalOk }">{{ goalOk ? "目标可行" : "教官无人会该技能" }}</div>
            <div v-if="traineeOrg" class="trainrow">
              <div class="bar"><i :style="{ width: traineeOrg.trainProg + '%' }"></i></div>
              <span class="st">{{ Math.floor(traineeOrg.trainProg) }}%</span>
            </div>
          </template>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
/* 扁平样式（不用材质/渐变/光效）：机台排版、卡片与量条都用主题色平铺 */
.cmask { position: fixed; inset: 0; background: #0008; z-index: 50;
         display: flex; align-items: center; justify-content: center; }
.console { display: flex; flex-direction: column; max-width: 94vw; max-height: 92vh;
           background: var(--panel2); border: 1px solid var(--line2); border-radius: 10px;
           box-shadow: 0 18px 60px #000b; overflow: hidden; }
.console.auto { width: auto; }   /* 工厂产线：宽度由段数与内容撑开 */
.chead { display: flex; align-items: center; gap: 8px; padding: 6px 12px;
         border-bottom: 1px solid var(--line); background: #1b2130; white-space: nowrap; }
.chead .cname { font-weight: 700; font-size: 13px; }
.chead .ctier { color: var(--dim); font-size: 10.5px; }
.chead .stall { color: var(--warn); font-size: 10.5px; }
.chead .cx { margin-left: auto; font-size: 14px; padding: 0 8px; }
.cards { display: flex; flex-wrap: wrap; justify-content: center; gap: 6px; padding: 8px 10px 10px; }
/* 卡片：标题一行小字，控件区占主体 */
.card { width: 190px; display: flex; flex-direction: column;
        background: #1d2331; border: 1px solid var(--line); border-radius: 8px;
        padding: 6px 9px 8px; font-size: 10.5px; }
.ct { display: flex; align-items: center; gap: 5px; font-size: 10.5px; color: var(--fg); }
.ct .rt { margin-left: auto; color: var(--dim); font-size: 10.5px; font-variant-numeric: tabular-nums; }
.led { width: 6px; height: 6px; border-radius: 50%; flex: none; background: #39424f; }
.led.on { background: #7fd8a8; }
.led.on.amber { background: #e0c98a; }
/* 量条：平槽＋纯色填充 */
.bar { height: 6px; margin-top: 4px; background: #12161e; border: 1px solid var(--line);
       border-radius: 3px; overflow: hidden; }
.bar i { display: block; height: 100%; background: var(--acc); }
.bar i.mid { background: var(--warn); }
.bar i.full { background: var(--bad); }
/* 按钮：沿用全局按钮样式，只标激活态 */
.mini { height: 20px; padding: 0 8px; font-size: 10px; border-radius: 5px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.mini:disabled { opacity: .4; }
.mini.wide { width: 100%; margin-top: 4px; text-align: left; }
/* 模式钮（生产四线） */
.modes { display: flex; gap: 3px; margin-top: 4px; }
.mode { flex: 1 1 0; min-width: 0; height: 22px; font-size: 9.5px; padding: 0 2px; white-space: nowrap;
        border-radius: 5px; color: var(--dim);
        border: 1px solid var(--line); background: #161b24; }
.mode.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
/* 运输通道行 */
.chans { display: flex; flex-direction: column; gap: 3px; margin-top: 4px; }
.chan { display: flex; align-items: center; gap: 5px; height: 20px; padding: 0 6px;
        font-size: 10px; color: var(--dim); cursor: pointer; border-radius: 5px;
        border: 1px solid var(--line); background: #161b24; }
.chan .cv { margin-left: auto; }
.chan.on { color: var(--fg); border-color: #4368b8; }
/* 工序流程框：入 → 设备 → 出 */
.flow { display: flex; align-items: stretch; gap: 3px; margin-top: 4px; }
.cell { flex: 1; text-align: center; font-size: 9.5px; padding: 2px 3px; color: var(--dim);
        border: 1px solid var(--line); border-radius: 4px; background: #161b24;
        white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.cell.eq { color: var(--fg); }
.cell.eq.miss { color: var(--bad); border-color: var(--bad); }
.cell.out { color: var(--flow); }
.arr { color: var(--faint); font-size: 10px; align-self: center; }
.kv2 { display: flex; justify-content: space-between; margin-top: 3px; font-size: 10.5px; }
.kv2 span { color: var(--dim); }
.kv2 b { font-weight: 600; font-variant-numeric: tabular-nums; }
.st { color: var(--faint); font-size: 9.5px; margin-top: 3px; line-height: 1.4; }
.st.bad, .bad { color: var(--bad); }
.ctl { display: flex; flex-wrap: wrap; gap: 3px; margin-top: 4px; }
.tsel { width: 100%; font-size: 10px; margin-top: 3px; }
.trainrow { display: flex; align-items: center; gap: 6px; margin-top: 4px; }
.trainrow .bar { flex: 1; margin-top: 0; }

/* ── 工厂产线 ── */
.pipe { display: flex; align-items: stretch; gap: 6px; padding: 8px 10px 6px;
        max-width: 94vw; overflow: auto; }
.pcol { display: flex; flex-direction: column; gap: 4px; flex: none; }
.pcol.pio { width: 132px; }
.pcol.pstage { width: 178px; }
.ph { display: flex; align-items: baseline; gap: 5px; padding: 0 2px 3px;
      border-bottom: 1px solid var(--line); color: var(--fg); font-size: 10.5px; font-weight: 600; }
.ph .pin { margin-left: auto; color: var(--dim); font-size: 10px; font-weight: 400;
           overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 106px; }
.res { display: flex; justify-content: space-between; align-items: baseline; gap: 4px;
       padding: 3px 6px; border-radius: 4px; background: #161b24; border: 1px solid var(--line);
       font-size: 10.5px; color: var(--dim); }
.res b { color: var(--fg); font-variant-numeric: tabular-nums; }
.res.low b, .res.low { color: var(--bad); }
.res.hit b { color: var(--flow); }
.wiprow { display: flex; align-items: center; gap: 5px; padding: 2px 4px; font-size: 10px; color: var(--dim); }
.wiprow b { color: var(--fg); font-variant-numeric: tabular-nums; }
.wiprow .bar { flex: 1; margin-top: 0; }
.wiprow.full { color: var(--warn); }
.wiprow.full b { color: var(--warn); }
.feedrow { display: flex; align-items: center; justify-content: space-between; gap: 5px;
           padding: 2px 4px; font-size: 10px; color: var(--dim); }
.feedrow b { color: var(--fg); font-variant-numeric: tabular-nums; }
.feedrow.low, .feedrow.low b { color: var(--bad); }
.step { background: #1d2331; border: 1px solid var(--line); border-radius: 6px;
        padding: 4px 7px 5px; font-size: 10.5px; }
.step.run { border-color: #2f5a45; }
.step.wait { border-color: #5a4c2f; }
.step.off { opacity: .75; }
.step.idle { opacity: .75; }
.s1 { display: flex; align-items: center; gap: 5px; white-space: nowrap; }
.s1 .sst { color: var(--dim); font-size: 9.5px; overflow: hidden; text-overflow: ellipsis; }
.step.run .sst { color: #7fd8a8; }
.step.wait .sst { color: var(--warn); }
.step.off .sst { color: var(--bad); }
.s1 .slabor { margin-left: auto; color: var(--dim); font-size: 9.5px; font-variant-numeric: tabular-nums; }
.s3 { display: flex; gap: 7px; margin-top: 3px; color: var(--faint); font-size: 9.5px; }
.s3 .borrow { color: var(--warn); }
.s3 .alt { color: var(--dim); }
.tbar { margin-top: 2px; }
/* 底部运行设定＋辅机：控件在左，辅机状态在右 */
.pfoot { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 14px;
         border-top: 1px solid var(--line); padding: 6px 10px; }
.setgrp { display: flex; align-items: center; gap: 3px; }
.sk { color: var(--dim); font-size: 9.5px; margin-right: 2px; }
.auxgrp { display: flex; align-items: center; gap: 4px; margin-left: auto; }
.auxchip { font-size: 9.5px; padding: 1px 6px; border-radius: 9px; border: 1px solid var(--line2);
           color: var(--dim); white-space: nowrap; }
.auxchip.on { color: #b8ecd0; border-color: #2f5a45; }
.auxchip.off { color: var(--faint); }
.auxchip[title] { cursor: help; }
.modsgrp { max-width: 100%; }
.modsgrp .auxchip { max-width: 168px; overflow: hidden; text-overflow: ellipsis; }
</style>
