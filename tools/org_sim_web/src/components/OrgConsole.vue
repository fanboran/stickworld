<script setup>
import { computed, onMounted, onBeforeUnmount } from "vue";
import { S, ORG_PANELS, ARTS, person, membersOf, idle, slotProduct, housingCap,
         toggleMobilized, select, stallInfo, wipOf,
         conscriptFolk, disbandMilitia, inviteImmigrant, refreshIntel } from "../sim.js";

/* 业务面板：只放部门职能控件与业务数字。标题行只占一行小字，控件区占主要面积；
   不放人事、不放组织结构控制（构筑回组织卡）。教育部门已撤（后期并入生产拓展） */
const org = computed(() => (S.sel && S.orgs[S.sel]) || null);
function close() { select(null); }
function onKey(e) { if (e.key === "Escape" && org.value) close(); }
onMounted(() => window.addEventListener("keydown", onKey));
onBeforeUnmount(() => window.removeEventListener("keydown", onKey));

const isHall = computed(() => org.value?.kind === "hall");
const P = computed(() => S.personnel || { auto: "开", adjust: "开" });
function toggleP(key) {
  if (!S.personnel) S.personnel = { auto: "开", adjust: "开" };
  S.personnel[key] = S.personnel[key] === "关" ? "开" : "关";
}
const militia = computed(() => (S.conscript || []).length);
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

/* 工序/采集业务数据 */
const stepOf = sl => (sl.def.step !== undefined ? org.value?.steps?.[sl.def.step] || null : null);
const wipNum = sl => { const st = stepOf(sl); return st?.wip ? (wipOf(org.value)[st.wip] || 0) : null; };
const stepOut = st => st ? [
  (st.inCity || st.altCity) ? "入 " + Object.keys(st.inCity || st.altCity).join("/") : "",
  st.outCity ? "出 " + Object.keys(st.outCity).join("/") : "",
  st.wipIn ? "半成品 " + st.wipIn : ""].filter(Boolean).join(" · ") : "";
const lackArt = sl => {
  const st = stepOf(sl);
  return !!(st?.art && sl.persons.length && !sl.persons.some(pid => person(pid)?.skills.includes(st.art)));
};
const pileOf = sl => S.buf[(sl.def.terrain || "") + "|" + slotProduct(sl)] || 0;
const infoOn = sl => sl.persons.length > 0 ||
  (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0);

/* 市政厅职能卡（教育已撤） */
const HALL_FNS = ["军事", "行政", "生产", "运输", "情报"];
const hallCards = computed(() => {
  const o = org.value; if (!o) return [];
  return HALL_FNS.map(fn => ({ key: fn, fn, sl: o.slots[fn] || null })).filter(c => c.sl);
});

/* 非市政厅：工序/采集/信息/机构卡 + 运行设置卡 + 训练卡 */
const orgCards = computed(() => {
  const o = org.value; if (!o) return [];
  const out = [];
  for (const [fn, sl] of Object.entries(o.slots)) {
    if (sl.def.step !== undefined) out.push({ key: fn, kind: "step", fn, sl });
    else if (sl.def.terrain) out.push({ key: fn, kind: "gather", fn, sl });
    else if (sl.institution) out.push({ key: fn, kind: "inst", fn, sl });
    else if (/信息/.test(fn)) out.push({ key: fn, kind: "info", fn, sl });
  }
  for (const opt of panelsOf(o)) out.push({ key: "set:" + opt.key, kind: "set", opt });
  if (o.template === "训练营") out.push({ key: "train", kind: "train" });
  return out;
});
const cards = computed(() => isHall.value ? hallCards.value : orgCards.value);
/* 列数取对称优先：5/6 卡 3 列（末行居中）、7+ 卡 4 列 */
const cols = computed(() => {
  const n = cards.value.length;
  if (n <= 4) return Math.max(1, n);
  if (n <= 6) return 3;
  return 4;
});
const consoleW = computed(() => cols.value * 186 + (cols.value - 1) * 6 + 24);
const INTAKE = ["原木", "铁矿", "农作物"];
</script>

<template>
  <div v-if="org" class="cmask" @click.self="close">
    <div class="console" :style="{ width: consoleW + 'px' }">
      <div class="chead">
        <span class="cname">{{ org.name }}</span>
        <span class="ctier">L{{ org.tier }}</span>
        <span v-if="stallInfo(org)" class="stall" :title="stallInfo(org)">⏸ 停摆</span>
        <button class="cx" title="关闭（Esc）" @click="close">×</button>
      </div>
      <div class="cards">
        <!-- 市政厅五职能 -->
        <template v-if="isHall">
          <div v-for="c in hallCards" :key="c.key" class="card">
            <!-- 军事 -->
            <template v-if="c.fn === '军事'">
              <div class="ct"><i class="dot" :class="'p-' + (c.sl.def.pos || 'run')"></i>军事
                <span class="rt">{{ duty('军事') ? "民兵 " + militia : "无人" }}</span></div>
              <div class="ctl">
                <button class="mini" :disabled="!duty('军事') || !idle().length" @click="conscriptFolk()">征召</button>
                <button class="mini" :disabled="!duty('军事') || !militia" @click="disbandMilitia()">遣散</button>
                <button class="mini" :class="{ on: S.mobilized }" :disabled="!milStaffed"
                        @click="toggleMobilized()">{{ S.mobilized ? "解除" : "动员" }}</button>
              </div>
              <template v-if="instOrgOf(c.sl)">
                <div class="ctl" v-if="instPanel(instOrgOf(c.sl))">
                  <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini"
                          :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                          @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
                </div>
                <button class="mini wide" @click="select(c.sl.institution)">进入常备军</button>
              </template>
            </template>
            <!-- 行政 -->
            <template v-else-if="c.fn === '行政'">
              <div class="ct"><i class="dot" :class="'p-' + (c.sl.def.pos || 'run')"></i>行政
                <span class="rt">{{ duty('行政') ? "待业 " + idle().length : "无人" }}</span></div>
              <div class="ctl">
                <button class="mini" :class="{ on: P.auto !== '关' }" :disabled="!duty('行政')" @click="toggleP('auto')">补员 · {{ P.auto }}</button>
                <button class="mini" :class="{ on: P.adjust !== '关' }" :disabled="!duty('行政')" @click="toggleP('adjust')">调剂 · {{ P.adjust }}</button>
              </div>
              <button class="mini wide" :disabled="!duty('行政') || !canInvite" title="空床＋安家口粮 10"
                      @click="inviteImmigrant()">招揽移民</button>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入人事局</button>
            </template>
            <!-- 生产 -->
            <template v-else-if="c.fn === '生产'">
              <div class="ct"><i class="dot" :class="'p-' + (c.sl.def.pos || 'run')"></i>生产
                <span class="rt">{{ duty('生产') ? "在建 " + S.buildOrders.length : "无人" }}</span></div>
              <div class="ctl">
                <button v-for="l in ['均匀', '原木', '铁矿', '农作物']" :key="l" class="mini"
                        :class="{ on: S.idleLine === l }" :disabled="!duty('生产')"
                        @click="S.idleLine = l">{{ l }}</button>
              </div>
              <div class="st">散工去向 · 泛采集 0.4/人时</div>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入生产局</button>
            </template>
            <!-- 运输 -->
            <template v-else-if="c.fn === '运输'">
              <div class="ct"><i class="dot" :class="'p-' + (c.sl.def.pos || 'run')"></i>运输
                <span class="rt">{{ duty('运输') ? "收货 " + intakeOn + "/3" : "无人" }}</span></div>
              <div class="ctl">
                <button v-for="r in INTAKE" :key="r" class="mini" :class="{ on: S.intake[r] }"
                        :disabled="!duty('运输')" @click="S.intake[r] = !S.intake[r]">{{ r }}</button>
              </div>
              <div class="st">产出先堆产地，开的线才回运</div>
              <button v-if="instOrgOf(c.sl)" class="mini wide"
                      @click="select(c.sl.institution)">进入运输队{{ instOrgOf(c.sl).settings["载具"] ? " · " + instOrgOf(c.sl).settings["载具"] : "" }}</button>
            </template>
            <!-- 情报 -->
            <template v-else-if="c.fn === '情报'">
              <div class="ct"><i class="dot" :class="'p-' + (c.sl.def.pos || 'run')"></i>情报
                <span class="rt">{{ duty('情报') ? (snapAge === null ? "无快照" : snapAge + " 时前") : "无人" }}</span></div>
              <div class="ctl">
                <button class="mini" :disabled="!duty('情报')" @click="refreshIntel()">汇总一次</button>
              </div>
              <div class="st">一站式总览快照</div>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入情报局</button>
            </template>
          </div>
        </template>

        <!-- 其他组织：工序/采集/信息/机构/设置/训练 卡 -->
        <template v-else>
          <div v-for="c in orgCards" :key="c.key" class="card">
            <template v-if="c.kind === 'step'">
              <div class="ct"><i class="dot p-semi"></i>{{ c.fn }}<span class="rt">{{ stepOf(c.sl)?.equip || "" }}</span></div>
              <div class="kv2"><span>在制</span><b>{{ wipNum(c.sl) === null ? "—" : wipNum(c.sl).toFixed(1) }}</b></div>
              <div class="st">{{ stepOut(stepOf(c.sl)) }}</div>
              <div v-if="lackArt(c.sl)" class="warnbadge">缺手艺：{{ stepOf(c.sl).art }}</div>
            </template>
            <template v-else-if="c.kind === 'gather'">
              <div class="ct"><i class="dot p-semi"></i>{{ c.fn }}<span class="rt">产出 {{ slotProduct(c.sl) }}</span></div>
              <div class="kv2"><span>场地堆</span><b>{{ pileOf(c.sl).toFixed(0) }}</b></div>
            </template>
            <template v-else-if="c.kind === 'info'">
              <div class="ct"><i class="dot p-gain"></i>{{ c.fn }}<span class="rt">{{ infoOn(c.sl) ? "通报 开" : "通报 停" }}</span></div>
            </template>
            <template v-else-if="c.kind === 'inst'">
              <div class="ct">{{ c.fn }}<span class="rt">{{ S.orgs[c.sl.institution]?.name }}</span></div>
              <div class="ctl" v-if="instPanel(instOrgOf(c.sl))">
                <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini"
                        :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                        :disabled="lacks(ch)" @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
              </div>
              <button class="mini wide" @click="select(c.sl.institution)">进入该组织</button>
            </template>
            <template v-else-if="c.kind === 'set'">
              <div class="ct">{{ c.opt.key }}</div>
              <div class="ctl">
                <button v-for="ch in choicesOf(org, c.opt)" :key="ch[0]" class="mini"
                        :class="{ on: org.settings[c.opt.key] === ch[0] }"
                        :disabled="lacks(ch)" :title="ch[1]"
                        @click="choose(org, c.opt, ch[0])">{{ ch[0] }}</button>
              </div>
            </template>
            <template v-else-if="c.kind === 'train'">
              <div class="ct">受训</div>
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
        </template>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cmask { position: fixed; inset: 0; background: #0008; z-index: 50;
         display: flex; align-items: center; justify-content: center; }
.console { display: flex; flex-direction: column; max-width: 94vw; max-height: 92vh;
           background: var(--panel2); border: 1px solid var(--line2); border-radius: 10px;
           box-shadow: 0 18px 60px #000b; overflow: hidden; }
.chead { display: flex; align-items: center; gap: 8px; padding: 5px 11px;
         border-bottom: 1px solid var(--line); background: #1b2130; white-space: nowrap; }
.chead .cname { font-weight: 700; font-size: 12.5px; }
.chead .ctier { color: var(--dim); font-size: 10px; }
.chead .stall { color: var(--warn); font-size: 10px; }
.chead .cx { margin-left: auto; font-size: 14px; padding: 0 7px; }
.cards { display: flex; flex-wrap: wrap; justify-content: center; gap: 6px; padding: 8px 10px 10px; }
/* 卡片：标题只占一行小字，控件区占主要面积 */
.card { width: 186px; display: flex; flex-direction: column;
        background: #1d2331; border: 1px solid var(--line); border-radius: 7px;
        padding: 4px 7px 6px; font-size: 10.5px; }
.ct { display: flex; align-items: center; gap: 4px; font-size: 10px; color: var(--dim); }
.ct .rt { margin-left: auto; color: var(--fg); font-size: 10.5px; font-variant-numeric: tabular-nums; }
.dot { width: 5px; height: 5px; border-radius: 50%; flex: none; }
.dot.p-must { background: #e08aa2; }
.dot.p-semi { background: #e0c98a; }
.dot.p-gain { background: #7fd8a8; }
.ctl { display: flex; flex-wrap: wrap; gap: 3px; margin-top: 4px; }
.mini { height: 19px; padding: 0 7px; font-size: 10.5px; border-radius: 5px; }
.mini.wide { width: 100%; margin-top: 4px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.kv2 { display: flex; justify-content: space-between; margin-top: 3px; font-size: 10.5px; }
.kv2 span { color: var(--dim); }
.kv2 b { font-weight: 600; font-variant-numeric: tabular-nums; }
.st { color: var(--faint); font-size: 9.5px; margin-top: 3px; line-height: 1.4; }
.st.bad, .bad { color: var(--bad); }
.warnbadge { margin-top: 3px; color: var(--warn); font-size: 9.5px; }
.tsel { width: 100%; font-size: 10px; margin-top: 3px; }
.trainrow { display: flex; align-items: center; gap: 6px; margin-top: 4px; }
.trainrow .bar { flex: 1; }
</style>
