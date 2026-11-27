<script setup>
import { computed, ref, onMounted, onBeforeUnmount } from "vue";
import { S, ORG_PANELS, ARTS, person, membersOf, idle,
         createBlocked, startOrgTask, slotProduct,
         toggleMobilized, select, stallInfo, wipOf } from "../sim.js";

/* 组织中控台＝业务面板：只放各部门的职能控件与业务数字。
   不显示人事信息（几个人/长官是谁都不进面板）；人由组织卡上的槽位管。
   槽位有机构的部门显示该机构的基础控件/数据，详细信息走「进入」到机构自己的面板。
   卡片平铺、按列数对称排布，一屏放下 */
const org = computed(() => (S.sel && S.orgs[S.sel]) || null);
function close() { select(null); }
function onKey(e) { if (e.key === "Escape" && org.value) close(); }
onMounted(() => window.addEventListener("keydown", onKey));
onBeforeUnmount(() => window.removeEventListener("keydown", onKey));

const P = computed(() => S.personnel || { auto: "开", adjust: "开" });
function toggleP(key) {
  if (!S.personnel) S.personnel = { auto: "开", adjust: "开" };
  S.personnel[key] = S.personnel[key] === "关" ? "开" : "关";
}
const militia = computed(() => S.people.filter(p => p.folk).length);
const milStaffed = computed(() => Object.values(S.orgs).some(o =>
  o.template === "常备军" ? o.slots["军事"].persons.length > 0 : false)
  || !!S.orgs.o01?.slots["军事"]?.persons.length);
const isHall = computed(() => org.value?.kind === "hall");

/* 运行设置（ORG_PANELS） */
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
const panel = o => panelsOf(o)[0] || null;   // 卡片上只放首项基础控件，细节进机构面板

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

/* 市政厅六职能卡：业务控件＋业务数字 */
const HALL_FNS = ["军事", "行政", "生产", "运输", "教育", "情报"];
const hallCards = computed(() => {
  const o = org.value; if (!o) return [];
  return HALL_FNS.map(fn => ({ key: fn, fn, sl: o.slots[fn] || null })).filter(c => c.sl);
});

/* 非市政厅：工序卡/采集卡/信息卡/机构卡 + 运行设置卡 + 训练卡 */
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
/* 列数取对称优先：6 卡走 3×2，8 卡走 4×2，5 卡走 3+2（末行居中） */
const cols = computed(() => {
  const n = cards.value.length;
  if (n <= 4) return Math.max(1, n);
  if (n === 6) return 3;
  return 4;
});
const consoleW = computed(() => cols.value * 188 + (cols.value - 1) * 8 + 30);

/* 机构卡上的基础控件（机构首项运行设置） */
function instPanel(sub) { return sub ? panel(sub) : null; }
function instOrgOf(sl) { return sl.institution ? S.orgs[sl.institution] || null : null; }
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
        <!-- 市政厅六职能 -->
        <template v-if="isHall">
          <div v-for="c in hallCards" :key="c.key" class="card">
            <div class="ct"><i class="dot" :class="'p-' + (c.sl.def.pos || 'run')"></i>{{ c.fn }}</div>
            <!-- 军事 -->
            <template v-if="c.fn === '军事'">
              <div class="num">{{ militia }}<span class="lab">民兵</span></div>
              <div class="btns">
                <button class="mini" :class="{ on: S.mobilized }" :disabled="!milStaffed"
                        @click="toggleMobilized()">{{ S.mobilized ? "解除动员" : "动员" }}</button>
                <span class="st">{{ S.mobilized ? "战备" : "平时" }}</span>
              </div>
              <div class="btns" v-if="instOrgOf(c.sl) && instPanel(instOrgOf(c.sl))">
                <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini tiny"
                        :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                        @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
              </div>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入常备军</button>
              <button v-else class="mini wide" :disabled="!!createBlocked('常备军')"
                      :title="createBlocked('常备军') || '槽内经办人读条 3 时建出常备军'"
                      @click="startOrgTask(org.id, '军事', '常备军')">构筑常备军</button>
            </template>
            <!-- 行政 -->
            <template v-else-if="c.fn === '行政'">
              <div class="num">{{ idle().length }}<span class="lab">待业</span></div>
              <div class="btns">
                <button class="mini" :class="{ on: P.auto !== '关' }" @click="toggleP('auto')">补员 · {{ P.auto }}</button>
                <button class="mini" :class="{ on: P.adjust !== '关' }" @click="toggleP('adjust')">调剂 · {{ P.adjust }}</button>
              </div>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入人事局</button>
              <button v-else class="mini wide" :disabled="!!createBlocked('人事局') || !c.sl.persons.length"
                      :title="createBlocked('人事局') || '槽内经办人读条 3 时建出人事局'"
                      @click="startOrgTask(org.id, '行政', '人事局')">构筑人事局</button>
            </template>
            <!-- 生产 -->
            <template v-else-if="c.fn === '生产'">
              <div class="num">{{ S.buildOrders.length }}<span class="lab">在建建造单</span></div>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入生产局</button>
              <button v-else class="mini wide" :disabled="!!createBlocked('生产局') || !c.sl.persons.length"
                      :title="createBlocked('生产局') || '槽内经办人读条 3 时建出生产局'"
                      @click="startOrgTask(org.id, '生产', '生产局')">构筑生产局</button>
            </template>
            <!-- 运输 -->
            <template v-else-if="c.fn === '运输'">
              <template v-if="instOrgOf(c.sl)">
                <div class="num">{{ instOrgOf(c.sl).settings["载具"] || "人力" }}<span class="lab">载具</span></div>
                <div class="btns" v-if="instPanel(instOrgOf(c.sl))">
                  <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini tiny"
                          :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                          :disabled="lacks(ch)" @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
                </div>
                <button class="mini wide" @click="select(c.sl.institution)">进入运输队</button>
              </template>
              <button v-else class="mini wide" :disabled="!!createBlocked('运输队') || !c.sl.persons.length"
                      :title="createBlocked('运输队') || '槽内经办人读条 3 时建出运输队'"
                      @click="startOrgTask(org.id, '运输', '运输队')">构筑运输队</button>
            </template>
            <!-- 教育 -->
            <template v-else-if="c.fn === '教育'">
              <template v-if="instOrgOf(c.sl)">
                <div class="num sm">{{ instOrgOf(c.sl).settings["选题"] || "—" }}<span class="lab">选题</span></div>
                <div class="btns" v-if="instPanel(instOrgOf(c.sl))">
                  <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini tiny"
                          :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                          @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
                </div>
                <button class="mini wide" @click="select(c.sl.institution)">进入科研院</button>
              </template>
              <button v-else class="mini wide" :disabled="!!createBlocked('科研院') || !c.sl.persons.length"
                      :title="createBlocked('科研院') || '槽内经办人读条 3 时建出科研院'"
                      @click="startOrgTask(org.id, '教育', '科研院')">构筑科研院</button>
            </template>
            <!-- 情报 -->
            <template v-else-if="c.fn === '情报'">
              <div class="num sm">{{ instOrgOf(c.sl) ? "更新中" : "停更" }}<span class="lab">一站式总览</span></div>
              <button v-if="instOrgOf(c.sl)" class="mini wide" @click="select(c.sl.institution)">进入情报局</button>
              <button v-else class="mini wide" :disabled="!!createBlocked('情报局') || !c.sl.persons.length"
                      :title="createBlocked('情报局') || '槽内经办人读条 3 时建出情报局'"
                      @click="startOrgTask(org.id, '情报', '情报局')">构筑情报局</button>
            </template>
          </div>
        </template>

        <!-- 其他组织：工序/采集/信息/机构/设置/训练 卡 -->
        <template v-else>
          <div v-for="c in orgCards" :key="c.key" class="card">
            <template v-if="c.kind === 'step'">
              <div class="ct"><i class="dot p-semi"></i>{{ c.fn }}<span class="st right">{{ stepOf(c.sl)?.equip || "" }}</span></div>
              <div class="num">{{ wipNum(c.sl) === null ? "—" : wipNum(c.sl).toFixed(1) }}<span class="lab">在制</span></div>
              <div class="st">{{ stepOut(stepOf(c.sl)) }}</div>
              <div v-if="lackArt(c.sl)" class="warnbadge">缺手艺：{{ stepOf(c.sl).art }}</div>
            </template>
            <template v-else-if="c.kind === 'gather'">
              <div class="ct"><i class="dot p-semi"></i>{{ c.fn }}</div>
              <div class="num">{{ pileOf(c.sl).toFixed(0) }}<span class="lab">场地堆</span></div>
              <div class="st">产出 {{ slotProduct(c.sl) }}</div>
            </template>
            <template v-else-if="c.kind === 'info'">
              <div class="ct"><i class="dot p-gain"></i>{{ c.fn }}</div>
              <div class="num sm">{{ infoOn(c.sl) ? "在岗" : "空缺" }}<span class="lab">通报</span></div>
            </template>
            <template v-else-if="c.kind === 'inst'">
              <div class="ct">{{ c.fn }}<span class="st right">{{ S.orgs[c.sl.institution]?.name }}</span></div>
              <template v-if="instPanel(instOrgOf(c.sl))">
                <div class="btns">
                  <button v-for="ch in choicesOf(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)))" :key="ch[0]" class="mini tiny"
                          :class="{ on: instOrgOf(c.sl).settings[instPanel(instOrgOf(c.sl)).key] === ch[0] }"
                          :disabled="lacks(ch)" @click="choose(instOrgOf(c.sl), instPanel(instOrgOf(c.sl)), ch[0])">{{ ch[0] }}</button>
                </div>
              </template>
              <button class="mini wide" @click="select(c.sl.institution)">进入该组织</button>
            </template>
            <template v-else-if="c.kind === 'set'">
              <div class="ct">{{ c.opt.key }}</div>
              <div class="btns">
                <button v-for="ch in choicesOf(org, c.opt)" :key="ch[0]" class="mini tiny"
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
/* 业务面板：宽度按列数算，卡片等宽等高，末行居中——左右对称 */
.console { display: flex; flex-direction: column; max-width: 94vw; max-height: 92vh;
           background: var(--panel2); border: 1px solid var(--line2); border-radius: 10px;
           box-shadow: 0 18px 60px #000b; overflow: hidden; }
.chead { display: flex; align-items: center; gap: 8px; padding: 6px 12px;
         border-bottom: 1px solid var(--line); background: #1b2130; white-space: nowrap; }
.chead .cname { font-weight: 700; font-size: 13.5px; }
.chead .ctier { color: var(--dim); font-size: 10.5px; }
.chead .stall { color: var(--warn); font-size: 10.5px; }
.chead .cx { margin-left: auto; font-size: 15px; padding: 0 8px; }
.cards { display: flex; flex-wrap: wrap; justify-content: center; gap: 8px; padding: 10px 12px 12px; }
.card { width: 188px; min-height: 96px; display: flex; flex-direction: column;
        background: #1d2331; border: 1px solid var(--line); border-radius: 8px;
        padding: 7px 9px 8px; font-size: 11px; }
.ct { display: flex; align-items: center; gap: 5px; font-weight: 600; font-size: 11.5px; }
.ct .right { margin-left: auto; font-weight: 400; color: var(--dim); font-size: 10px; }
.dot { width: 7px; height: 7px; border-radius: 50%; flex: none; }
.dot.p-must { background: #e08aa2; }
.dot.p-semi { background: #e0c98a; }
.dot.p-gain { background: #7fd8a8; }
.num { font-size: 22px; font-weight: 700; line-height: 1.15; margin-top: 3px;
       font-variant-numeric: tabular-nums; }
.num.sm { font-size: 15px; }
.num .lab { font-size: 10px; font-weight: 400; color: var(--dim); margin-left: 5px; }
.st { color: var(--dim); font-size: 10px; margin-top: 1px; }
.st.bad, .bad { color: var(--bad); }
.btns { display: flex; flex-wrap: wrap; gap: 4px; margin-top: auto; padding-top: 5px; }
.mini { padding: 1px 7px; font-size: 10.5px; border-radius: 5px; }
.mini.tiny { padding: 0 6px; font-size: 10px; }
.mini.wide { display: block; width: 100%; margin-top: 5px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.warnbadge { margin-top: 3px; color: var(--warn); font-size: 10px; }
.tsel { width: 100%; font-size: 10.5px; margin-top: 3px; }
.trainrow { display: flex; align-items: center; gap: 6px; margin-top: 4px; }
.trainrow .bar { flex: 1; }
</style>
