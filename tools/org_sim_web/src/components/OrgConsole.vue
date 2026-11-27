<script setup>
import { computed, onMounted, onBeforeUnmount } from "vue";
import { S, ORG_PANELS, ARTS, person, membersOf, idle, slotProduct, housingCap, mineBufCap,
         toggleMobilized, select, stallInfo, wipOf,
         conscriptFolk, disbandMilitia, inviteImmigrant, refreshIntel } from "../sim.js";

/* 业务面板：只放部门职能控件与业务数字；工业模组式机台皮肤（分层边框/铆钉/指示灯/量条/流程框）。
   标题一行小字，控件区占主体；不放人事、不放组织结构控制；教育已撤（后期并入生产拓展） */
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
const folkTotal = computed(() => S.people.filter(p => p.folk).length);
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
const stepIn = st => st ? Object.keys(st.inCity || st.altCity || {}).join("/") || (st.wipIn || "") : "";
const stepOutName = st => st ? (st.outCity ? Object.keys(st.outCity).join("/") : (st.wip || "")) : "";
const lackArt = sl => {
  const st = stepOf(sl);
  return !!(st?.art && sl.persons.length && !sl.persons.some(pid => person(pid)?.skills.includes(st.art)));
};
const pileOf = sl => S.buf[(sl.def.terrain || "") + "|" + slotProduct(sl)] || 0;
const pileCap = sl => sl.def.terrain && ["矿洞"].includes(sl.def.terrain) ? mineBufCap() : 0;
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
const cols = computed(() => {
  const n = cards.value.length;
  if (n <= 4) return Math.max(1, n);
  if (n <= 6) return 3;
  return 4;
});
const consoleW = computed(() => cols.value * 190 + (cols.value - 1) * 6 + 28);
const INTAKE = ["原木", "铁矿", "农作物"];
</script>

<template>
  <div v-if="org" class="cmask" @click.self="close">
    <div class="console" :style="{ width: consoleW + 'px' }">
      <div class="chead">
        <span class="led" :class="stallInfo(org) ? 'off' : 'on'"></span>
        <span class="cname">{{ org.name }}</span>
        <span class="ctier">L{{ org.tier }}</span>
        <span v-if="stallInfo(org)" class="stall" :title="stallInfo(org)">⏸ 停摆</span>
        <button class="cx" title="关闭（Esc）" @click="close">×</button>
      </div>
      <div class="cards">
        <!-- 市政厅五职能：机台模块 -->
        <template v-if="isHall">
          <div v-for="c in hallCards" :key="c.key" class="card">
            <!-- 军事 -->
            <template v-if="c.fn === '军事'">
              <div class="ct"><i class="led" :class="S.mobilized ? 'on amber' : (duty('军事') ? 'on' : 'off')"></i>军事
                <span class="rt">民兵 {{ militia }}</span></div>
              <div class="bar"><i :style="{ width: pct(militia, folkTotal) + '%' }"></i></div>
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
                <button class="mini wide" @click="select(c.sl.institution)">进入常备军 ›</button>
              </template>
            </template>
            <!-- 行政 -->
            <template v-else-if="c.fn === '行政'">
              <div class="ct"><i class="led" :class="duty('行政') ? 'on' : 'off'"></i>行政
                <span class="rt">待业 {{ idle().length }}</span></div>
              <div class="bar"><i :style="{ width: pct(idle().length, S.people.length) + '%' }"></i></div>
              <div class="ctl">
                <button class="mini" :class="{ on: P.auto !== '关' }" :disabled="!duty('行政')" @click="toggleP('auto')">补员</button>
                <button class="mini" :class="{ on: P.adjust !== '关' }" :disabled="!duty('行政')" @click="toggleP('adjust')">调剂</button>
              </div>
              <button class="mini wide" :disabled="!duty('行政') || !canInvite" title="空床＋安家口粮 10"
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
                <button class="mini" :disabled="!duty('情报')" @click="refreshIntel()">汇总一次</button>
              </div>
              <div class="st">一站式总览</div>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入情报局 ›</button>
            </template>
          </div>
        </template>

        <!-- 其他组织：工序/采集/信息/机构/设置/训练 卡 -->
        <template v-else>
          <div v-for="c in orgCards" :key="c.key" class="card">
            <template v-if="c.kind === 'step'">
              <div class="ct"><i class="led" :class="lackArt(c.sl) ? 'off' : 'on'"></i>{{ c.fn }}</div>
              <div class="flow">
                <span class="cell">{{ stepIn(stepOf(c.sl)) || "—" }}</span>
                <span class="arr">→</span>
                <span class="cell eq">{{ stepOf(c.sl)?.equip || "—" }}</span>
                <span class="arr">→</span>
                <span class="cell out">{{ stepOutName(stepOf(c.sl)) || "—" }}</span>
              </div>
              <div class="bar"><i :style="{ width: pct(wipNum(c.sl) === null ? 0 : wipNum(c.sl), 20) + '%' }"></i></div>
              <div class="kv2"><span>在制</span><b>{{ wipNum(c.sl) === null ? "—" : wipNum(c.sl).toFixed(1) }}</b></div>
              <div v-if="lackArt(c.sl)" class="warnbadge">缺手艺：{{ stepOf(c.sl).art }}</div>
            </template>
            <template v-else-if="c.kind === 'gather'">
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
        </template>
      </div>
    </div>
  </div>
</template>

<style scoped>
/* ── 机台外框：双层金属壳＋铆钉 ── */
.cmask { position: fixed; inset: 0; background: #0009; z-index: 50;
         display: flex; align-items: center; justify-content: center; }
.console { display: flex; flex-direction: column; max-width: 94vw; max-height: 92vh;
           background:
             radial-gradient(circle at 5px 5px, #5a6578 1.2px, transparent 1.8px),
             radial-gradient(circle at calc(100% - 5px) 5px, #5a6578 1.2px, transparent 1.8px),
             radial-gradient(circle at 5px calc(100% - 5px), #5a6578 1.2px, transparent 1.8px),
             radial-gradient(circle at calc(100% - 5px) calc(100% - 5px), #5a6578 1.2px, transparent 1.8px),
             linear-gradient(180deg, #232b39, #161b24);
           border: 2px solid #3d4757; border-radius: 4px;
           box-shadow: inset 0 1px 0 #4d596d, inset 0 -1px 0 #070a0f, 0 22px 60px #000c; }
.chead { display: flex; align-items: center; gap: 7px; padding: 5px 12px;
         border-bottom: 2px solid #0b0e13;
         background: linear-gradient(180deg, #2e3849, #1c2330);
         box-shadow: inset 0 1px 0 #4a5568; white-space: nowrap; }
.chead .cname { font-weight: 700; font-size: 12.5px; letter-spacing: .04em; color: #d8e2f2; }
.chead .ctier { color: #7e8ca3; font-size: 10px; }
.chead .stall { color: #e0c98a; font-size: 10px; }
.chead .cx { margin-left: auto; font-size: 14px; padding: 0 7px; height: 20px;
             border: 1px solid #4a5568; border-radius: 2px;
             background: linear-gradient(180deg, #3a4456, #252c39);
             box-shadow: inset 0 1px 0 #5a6a86; color: #dbe4f2; }
.chead .cx:hover { background: linear-gradient(180deg, #46536b, #2c3444); }
.cards { display: flex; flex-wrap: wrap; justify-content: center; gap: 6px; padding: 8px 10px 10px; }
/* ── 模块卡：机台面板＋四角铆钉 ── */
.card { position: relative; width: 190px; display: flex; flex-direction: column;
        background:
          radial-gradient(circle at 4px 4px, #4d596d 1px, transparent 1.5px),
          radial-gradient(circle at calc(100% - 4px) 4px, #4d596d 1px, transparent 1.5px),
          radial-gradient(circle at 4px calc(100% - 4px), #4d596d 1px, transparent 1.5px),
          radial-gradient(circle at calc(100% - 4px) calc(100% - 4px), #4d596d 1px, transparent 1.5px),
          linear-gradient(180deg, #29313f, #1c222d);
        border: 1px solid #3d4757; border-radius: 3px;
        box-shadow: inset 0 1px 0 #48546a, inset 0 -1px 0 #0a0d12, 0 1px 3px #0009;
        padding: 5px 8px 7px; font-size: 10.5px; }
.ct { display: flex; align-items: center; gap: 5px; font-size: 10px; letter-spacing: .04em;
      color: #b9c6da; text-shadow: 0 1px 0 #000; }
.ct .rt { margin-left: auto; color: #e6eefb; font-size: 10.5px; font-variant-numeric: tabular-nums; }
/* 指示灯 */
.led { width: 6px; height: 6px; border-radius: 1px; flex: none; background: #39424f;
       box-shadow: inset 0 0 0 1px #0a0d12; }
.led.on { background: #63c78f; box-shadow: 0 0 5px #63c78f88, inset 0 0 0 1px #0a0d12; }
.led.on.amber { background: #e0c98a; box-shadow: 0 0 5px #e0c98a88, inset 0 0 0 1px #0a0d12; }
/* 量条：内嵌槽＋分段填充 */
.bar { height: 7px; margin-top: 4px; background: #0d1118; border: 1px solid #333d4c;
       box-shadow: inset 0 1px 3px #000; border-radius: 1px; overflow: hidden; }
.bar i { display: block; height: 100%;
         background: repeating-linear-gradient(90deg, #5fae7f 0 5px, #4c966b 5px 6px); }
/* 机台按钮 */
.mini { height: 20px; padding: 0 8px; font-size: 10px; border-radius: 2px;
        border: 1px solid #4a5568; color: #dbe4f2;
        background: linear-gradient(180deg, #3a4456, #252c39);
        box-shadow: inset 0 1px 0 #5a6a86, inset 0 -1px 0 #151a22; }
.mini:hover { background: linear-gradient(180deg, #46536b, #2c3444); }
.mini:active { box-shadow: inset 0 2px 3px #0008; }
.mini.on { background: linear-gradient(180deg, #3f7a5c, #2b5a42);
           border-color: #5aa87e; color: #dcffec;
           box-shadow: inset 0 1px 0 #7fd8a8, 0 0 6px #2f7d5555; }
.mini:disabled { opacity: .35; }
.mini.wide { width: 100%; margin-top: 4px; text-align: left; }
/* 模式选择（生产四线）：方块按钮 */
.modes { display: flex; gap: 3px; margin-top: 4px; }
.mode { flex: 1 1 0; min-width: 0; height: 22px; font-size: 9.5px; padding: 0 2px; white-space: nowrap;
        border-radius: 2px; color: #b9c6da;
        border: 1px solid #333d4c; background: #12161e;
        box-shadow: inset 0 1px 2px #000; }
.mode.on { color: #dcffec; border-color: #5aa87e;
           background: linear-gradient(180deg, #35684f, #234b38);
           box-shadow: inset 0 1px 0 #7fd8a8, 0 0 5px #2f7d5544; }
/* 运输通道行 */
.chans { display: flex; flex-direction: column; gap: 3px; margin-top: 4px; }
.chan { display: flex; align-items: center; gap: 5px; height: 20px; padding: 0 6px;
        font-size: 10px; color: #9fb0c8; cursor: pointer; border-radius: 2px;
        border: 1px solid #333d4c; background: #12161e; box-shadow: inset 0 1px 2px #000; }
.chan .cv { margin-left: auto; color: #7e8ca3; }
.chan.on { color: #dcffec; border-color: #4c7a63; }
.chan.on .cv { color: #9fe0b8; }
/* 工序流程：入 → 设备 → 出 */
.flow { display: flex; align-items: stretch; gap: 3px; margin-top: 4px; }
.cell { flex: 1; text-align: center; font-size: 9.5px; padding: 2px 3px; color: #b9c6da;
        border: 1px solid #333d4c; border-radius: 2px; background: #12161e;
        box-shadow: inset 0 1px 2px #000; white-space: nowrap; overflow: hidden; }
.cell.eq { color: #e6eefb; background: linear-gradient(180deg, #2b3342, #1c222d); }
.cell.out { color: #9fe0b8; }
.arr { color: #5fae7f; font-size: 10px; align-self: center; }
.kv2 { display: flex; justify-content: space-between; margin-top: 3px; font-size: 10.5px; }
.kv2 span { color: #7e8ca3; }
.kv2 b { font-weight: 600; color: #e6eefb; font-variant-numeric: tabular-nums; }
.st { color: #7e8ca3; font-size: 9.5px; margin-top: 3px; line-height: 1.4; }
.st.bad, .bad { color: #e08aa2; }
.warnbadge { margin-top: 3px; color: #e0c98a; font-size: 9.5px; }
.ctl { display: flex; flex-wrap: wrap; gap: 3px; margin-top: 4px; }
.tsel { width: 100%; font-size: 10px; margin-top: 3px; }
.trainrow { display: flex; align-items: center; gap: 6px; margin-top: 4px; }
.trainrow .bar { flex: 1; margin-top: 0; }
</style>
