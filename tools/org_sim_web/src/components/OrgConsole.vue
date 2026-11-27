<script setup>
import { computed, ref, watch, onMounted, onBeforeUnmount } from "vue";
import { S, ORG_PANELS, ARTS, circ, person, membersOf, idle, slotCandidates,
         createBlocked, startOrgTask, slotCap, slotArt, commonArts, orgLeader, orgLeadSlot,
         slotProduct, putPerson, pullPersons, putBest, toggleMobilized,
         select, stallInfo, wipOf } from "../sim.js";

/* 组织中控台：部门卡片块拼接——每张卡＝一个部门/岗位或一项运行设置，卡内控件按职能特化
   （工序卡看设备/在制，军事卡是动员，人事卡是补员/调剂，采集卡看场堆…），一屏铺开不滚。
   只装本组织特异性内容；城市级通用数据/控件不进来（资源流水归仓库页、施工队列归建筑页） */
const org = computed(() => (S.sel && S.orgs[S.sel]) || null);
const pickFor = ref("");    // 正在派人/换人的槽
const foundOpen = ref("");  // 正在筹建选择的槽
function close() { select(null); }
function onKey(e) { if (e.key === "Escape" && org.value) close(); }
onMounted(() => window.addEventListener("keydown", onKey));
onBeforeUnmount(() => window.removeEventListener("keydown", onKey));

const common = computed(() => commonArts());
const extra = p => (p?.skills || []).filter(a => !common.value.includes(a));
const ATTRS = [["str", "力量"], ["int", "智力"], ["agi", "敏捷"], ["cft", "灵巧"], ["cmd", "组织"]];
const attrStr = p => ATTRS.map(([k, n]) => n + p.attr[k]).join(" ");
const postSlots = computed(() => org.value
  ? Object.entries(org.value.slots).map(([fn, sl]) => ({ fn, sl })) : []);
const postPersons = sl => sl.persons.map(pid => person(pid)).filter(Boolean);
const staffedCount = computed(() => postSlots.value.filter(r => r.sl.persons.length || r.sl.institution).length);
const leader = computed(() => org.value ? orgLeader(org.value.id) : null);
const isHall = computed(() => org.value?.kind === "hall");
const isHR = computed(() => org.value?.template === "人事局");
const milStaffed = computed(() => Object.values(S.orgs).some(o =>
  o.template === "常备军" ? o.slots["军事"].persons.length > 0 : false)
  || !!S.orgs.o01?.slots["军事"]?.persons.length);
const militia = computed(() => S.people.filter(p => p.folk).length);

/* 运行设置卡（ORG_PANELS）与训练卡 */
const panels = computed(() => org.value ? (ORG_PANELS[org.value.template] || []) : []);
function choicesOf(o, opt) {
  if (opt.key !== "库存目标") return opt.choices;
  const k = S.buildings["仓库"]?.length || 1;
  return [["不限", opt.choices[0][1]],
    ...[20, 40, 80, 160].map(n => [`满${n * k}`,
      `产物库存≥${n * k} 歇线——满仓歇工、低于自动复工（军需式按需生产）`])];
}
function choose(o, opt, choice) { o.settings[opt.key] = choice; }
const lacks = c => c[2]?.need && S.res[c[2].need] < 1;
const curDesc = (o, opt) => choicesOf(o, opt).find(c => c[0] === o.settings[opt.key])?.[1] || "";
const P = computed(() => S.personnel || { auto: "开", adjust: "开" });
function toggleP(key) {
  if (!S.personnel) S.personnel = { auto: "开", adjust: "开" };
  S.personnel[key] = S.personnel[key] === "关" ? "开" : "关";
}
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

/* 工序/采集特化数据 */
const stepOf = sl => (sl.def.step !== undefined ? org.value?.steps?.[sl.def.step] || null : null);
const wipText = sl => {
  const st = stepOf(sl);
  if (!st) return "";
  return st.wip ? (wipOf(org.value)[st.wip] || 0).toFixed(1) : "—";
};
const stepOut = st => st ? [
  (st.inCity || st.altCity) ? "入 " + Object.keys(st.inCity || st.altCity).join("/") : "",
  st.outCity ? "出 " + Object.keys(st.outCity).join("/") : "",
  st.wipIn ? "半成品 " + st.wipIn : ""].filter(Boolean).join(" · ") : "";
const lackArt = sl => {
  const st = stepOf(sl);
  return !!(st?.art && sl.persons.length && !sl.persons.some(pid => person(pid)?.skills.includes(st.art)));
};
const pileOf = sl => S.buf[(sl.def.terrain || "") + "|" + slotProduct(sl)] || 0;

/* 任免与筹建 */
function candsFor(fn) {
  const a = org.value ? slotArt(org.value, fn) : "";
  return idle().filter(p => !a || p.skills.includes(a));
}
function assign(fn, pid) { if (org.value) putPerson(org.value.id, fn, pid); }
function autoPick(fn) { if (org.value) putBest(org.value.id, fn); }
const slotCapText = (o, sl) => sl.def.homog ? `${sl.persons.length}/${slotCap(o, sl)}`
  : (sl.persons.length ? `${sl.persons.length}人` : "");
function foundCands(fn) {
  if (!org.value) return [];
  return slotCandidates(fn).filter(nm => nm !== org.value.template);
}
function foundTask(fn) {
  return S.orgTasks.find(t => t.c === org.value?.id && t.fn === fn);
}

/* 卡片序列：市政厅＝概览卡（市长）＋六职能卡；其余＝岗位卡＋运行设置卡＋训练卡 */
const cards = computed(() => {
  const o = org.value; if (!o) return [];
  const out = [];
  if (o.kind === "hall") out.push({ key: "__ov", kind: "overview" });
  for (const [fn, sl] of Object.entries(o.slots)) {
    if (o.kind === "hall" && fn === "市长") continue;
    out.push({ key: fn, kind: "slot", fn, sl });
  }
  for (const opt of panels.value) out.push({ key: "set:" + opt.key, kind: "set", fn: "", sl: null, opt });
  if (o.template === "训练营") out.push({ key: "train", kind: "train" });
  return out;
});
const cols = computed(() => Math.min(4, Math.max(1, cards.value.length)));
</script>

<template>
  <div v-if="org" class="cmask" @click.self="close">
    <div class="console">
      <div class="chead">
        <span class="cname">{{ org.name }}</span>
        <span class="ctier">L{{ org.tier }}</span>
        <span class="csub">
          在编 {{ membersOf(org) }}{{ org.bldg ? " · 驻" + org.bldg.b + circ(org.bldg.idx)
            : (org.bldgType ? " · 缺" + org.bldgType : "") }}
          {{ leader ? " · 长官 " + leader.name : "" }}
        </span>
        <span v-if="stallInfo(org)" class="stall" :title="stallInfo(org)">⏸ 停摆</span>
        <button class="cx" title="关闭（Esc）" @click="close">×</button>
      </div>
      <div class="cpage">
        <div class="cards" :style="{ gridTemplateColumns: 'repeat(' + cols + ', 216px)' }">
          <div v-for="c in cards" :key="c.key" class="card">
            <!-- 概览（市政厅市长卡） -->
            <template v-if="c.kind === 'overview'">
              <div class="ch"><b>概览</b></div>
              <div class="kv"><span>在编</span><b>{{ membersOf(org) }}</b></div>
              <div class="kv"><span>岗位到位</span><b>{{ staffedCount }}/{{ postSlots.length }}</b></div>
              <div class="kv"><span>状态</span><b>{{ stallInfo(org) || (S.mobilized ? "战备" : "正常") }}</b></div>
              <div class="kv"><span>长官</span><b>{{ leader ? leader.name : "空缺" }}</b></div>
            </template>

            <!-- 岗位/部门卡 -->
            <template v-else-if="c.kind === 'slot'">
              <div class="ch">
                <i class="dot" :class="'p-' + (c.sl.def.pos || 'run')"></i>
                <b>{{ c.sl.def.lead ? "★" : "" }}{{ c.fn }}</b>
                <span class="cap">{{ slotCapText(org, c.sl) }}</span>
              </div>
              <!-- 机构入驻卡：下级组织＋长官＋进入 -->
              <template v-if="c.sl.institution">
                <div class="kv"><span>机构</span><b>{{ S.orgs[c.sl.institution]?.name || "?" }}</b></div>
                <div class="kv"><span>在编</span><b>{{ membersOf(S.orgs[c.sl.institution]) }}</b></div>
                <div class="kv"><span>长官</span><b>{{ orgLeader(c.sl.institution)?.name || "空缺" }}</b></div>
                <button class="mini wide" @click="select(c.sl.institution)">进入该组织</button>
              </template>
              <!-- 人员岗卡 -->
              <template v-else>
                <div class="names">
                  <span v-for="p in postPersons(c.sl)" :key="p.id" class="nm" :title="attrStr(p)">{{ p.name }}</span>
                  <span v-if="!c.sl.persons.length" class="dim">空缺</span>
                </div>
                <div class="dim role">{{ c.sl.def.role || "" }}</div>
                <!-- 工序特化 -->
                <template v-if="stepOf(c.sl)">
                  <div class="kv"><span>设备</span><b>{{ stepOf(c.sl).equip || "—" }}</b></div>
                  <div class="kv"><span>在制</span><b>{{ wipText(c.sl) }}</b></div>
                  <div class="dim">{{ stepOut(stepOf(c.sl)) }}</div>
                  <div v-if="lackArt(c.sl)" class="warnbadge">缺手艺：{{ stepOf(c.sl).art }}</div>
                </template>
                <!-- 采集特化 -->
                <template v-else-if="c.sl.def.terrain">
                  <div class="kv"><span>产出</span><b>{{ slotProduct(c.sl) }}</b></div>
                  <div class="kv"><span>场地堆</span><b>{{ pileOf(c.sl).toFixed(0) }}</b></div>
                </template>
                <!-- 市政厅职能控制：军事＝动员；行政＝补员/调剂（人事局的人事岗同） -->
                <div v-if="isHall && c.fn === '军事'" class="ctl">
                  <button class="mini" :class="{ on: S.mobilized }" :disabled="!milStaffed"
                          :title="milStaffed ? '战备＝全体产率减半' : '动员官在编才能动员'"
                          @click="toggleMobilized()">{{ S.mobilized ? "解除动员" : "动员" }}</button>
                  <span class="dim">民兵 {{ militia }}{{ S.mobilized ? " · 战备中" : "" }}</span>
                </div>
                <div v-if="(isHall && c.fn === '行政') || (isHR && c.fn === '人事')" class="ctl">
                  <button class="mini" :class="{ on: P.auto !== '关' }" @click="toggleP('auto')">补员 · {{ P.auto }}</button>
                  <button class="mini" :class="{ on: P.adjust !== '关' }" @click="toggleP('adjust')">调剂 · {{ P.adjust }}</button>
                </div>
                <!-- 任免 -->
                <div class="btns">
                  <button class="mini" @click="pickFor = (pickFor === c.fn ? '' : c.fn)">派人/换人</button>
                  <button class="mini" :disabled="!idle().length" @click="autoPick(c.fn)">自动</button>
                  <button v-if="c.sl.persons.length" class="mini" @click="pullPersons(org.id, c.fn)">撤出</button>
                  <button v-if="foundCands(c.fn).length" class="mini" @click="foundOpen = (foundOpen === c.fn ? '' : c.fn)">筹建</button>
                </div>
                <div v-if="pickFor === c.fn" class="pick">
                  <div v-for="p in candsFor(c.fn)" :key="p.id" class="pickrow" @click="assign(c.fn, p.id)">
                    <span class="pn">{{ p.name }}</span>
                    <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
                    <span class="go">派</span>
                  </div>
                  <div v-if="!candsFor(c.fn).length" class="dim">无合适待业者</div>
                </div>
                <div v-if="foundOpen === c.fn" class="pick">
                  <template v-if="foundTask(c.fn)">
                    <div class="dim">筹建{{ foundTask(c.fn).name }} {{ Math.floor(100 * foundTask(c.fn).prog / foundTask(c.fn).need) }}%</div>
                  </template>
                  <template v-else>
                    <button v-for="nm in foundCands(c.fn)" :key="nm" class="mini wide"
                            :disabled="!c.sl.persons.length || !!createBlocked(nm)"
                            :title="createBlocked(nm) || (c.sl.persons.length ? nm + '——读条 3 时建成' : '槽内先放人')"
                            @click="startOrgTask(org.id, c.fn, nm)">＋{{ nm }}</button>
                  </template>
                </div>
              </template>
            </template>

            <!-- 运行设置卡（按模板特化） -->
            <template v-else-if="c.kind === 'set'">
              <div class="ch"><b>{{ c.opt.key }}</b></div>
              <div class="btns wrap">
                <button v-for="ch in choicesOf(org, c.opt)" :key="ch[0]" class="mini"
                        :class="{ on: org.settings[c.opt.key] === ch[0] }"
                        :disabled="lacks(ch)" :title="ch[1]"
                        @click="choose(org, c.opt, ch[0])">{{ ch[0] }}</button>
              </div>
              <div class="dim">{{ curDesc(org, c.opt) }}</div>
            </template>

            <!-- 训练营卡 -->
            <template v-else-if="c.kind === 'train'">
              <div class="ch"><b>受训组织与目标</b></div>
              <select v-model="traineeId" class="tsel">
                <option value="">受训组织…</option>
                <option v-for="x in S.order.filter(y => y !== org.id && S.orgs[y] && S.orgs[y].kind !== 'hall' && S.orgs[y].template !== '训练营')"
                        :key="x" :value="x">{{ S.orgs[x].name }}（{{ membersOf(S.orgs[x]) }}）</option>
              </select>
              <select v-model="goal" class="tsel">
                <optgroup label="属性 +1">
                  <option v-for="[k, n] of ATTRS" :key="k" :value="'属性·' + k">{{ n }} +1</option>
                </optgroup>
                <optgroup label="技能">
                  <option v-for="a of ARTS" :key="a" :value="'技能·' + a">{{ a }}</option>
                </optgroup>
              </select>
              <div class="dim" :class="{ bad: !goalOk }">{{ goalOk ? "目标可行" : "教官无人会该技能" }}
                · 教官 {{ org.slots["教官"].persons.length }} 人（{{ 4 * org.slots["教官"].persons.length }} 点/时）</div>
              <div v-if="traineeOrg" class="trainrow">
                <span class="dim">{{ traineeOrg.name }}</span>
                <div class="bar"><i :style="{ width: traineeOrg.trainProg + '%' }"></i></div>
                <span class="dim">{{ Math.floor(traineeOrg.trainProg) }}%</span>
              </div>
            </template>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cmask { position: fixed; inset: 0; background: #0008; z-index: 50;
         display: flex; align-items: center; justify-content: center; }
/* 尺寸随内容：宽度＝卡片列宽之和，高度＝卡片行高之和；一屏铺开不靠滚动 */
.console { display: flex; flex-direction: column; width: fit-content; max-width: 94vw; max-height: 92vh;
           background: var(--panel2); border: 1px solid var(--line2); border-radius: 10px;
           box-shadow: 0 18px 60px #000b; overflow: hidden; }
.chead { display: flex; align-items: center; gap: 8px; padding: 7px 14px;
         border-bottom: 1px solid var(--line); background: #1b2130; white-space: nowrap; }
.chead .cname { font-weight: 700; font-size: 14px; }
.chead .ctier { color: var(--dim); font-size: 11px; }
.chead .csub { color: var(--dim); font-size: 11px; margin-left: 8px; }
.chead .stall { color: var(--warn); font-size: 11px; }
.chead .cx { margin-left: 12px; font-size: 16px; padding: 0 10px; }
.cpage { overflow-y: auto; padding: 10px 14px 14px; }
.cards { display: grid; gap: 8px; justify-content: start; align-items: start; }
.card { background: #1d2331; border: 1px solid var(--line); border-radius: 8px;
        padding: 6px 9px 8px; font-size: 11px; min-height: 56px; }
.ch { display: flex; align-items: center; gap: 5px; margin-bottom: 5px; }
.ch b { font-size: 11.5px; }
.ch .cap { margin-left: auto; color: var(--faint); font-size: 10px; }
.dot { width: 8px; height: 8px; border-radius: 50%; flex: none; }
.dot.p-must { background: #e08aa2; }
.dot.p-semi { background: #e0c98a; }
.dot.p-gain { background: #7fd8a8; }
.names { display: flex; flex-wrap: wrap; gap: 4px 8px; margin-bottom: 2px; }
.nm { color: var(--fg); }
.kv { display: flex; justify-content: space-between; gap: 8px; padding: 1px 0; }
.kv span { color: var(--dim); }
.kv b { font-weight: 500; }
.role { margin: 2px 0 3px; line-height: 1.45; }
.ctl { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; margin-top: 4px; padding-top: 4px;
       border-top: 1px dashed var(--line); }
.btns { display: flex; flex-wrap: wrap; gap: 4px; margin-top: 5px; }
.btns.wrap { margin-top: 0; }
.mini { padding: 1px 7px; font-size: 10.5px; border-radius: 5px; }
.mini.wide { display: block; width: 100%; margin-top: 4px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.pick { margin-top: 5px; border: 1px solid var(--line); border-radius: 6px; padding: 2px;
        max-height: 126px; overflow-y: auto; }
.pickrow { display: flex; align-items: center; gap: 5px; padding: 2px 5px; border-radius: 4px;
           cursor: pointer; font-size: 11px; }
.pickrow:hover { background: #ffffff0d; }
.pickrow .go { margin-left: auto; color: var(--acc); font-size: 10px; }
.badges { display: inline-flex; gap: 3px; flex-wrap: wrap; align-items: center; }
.badge { font-size: 9px; line-height: 14px; padding: 0 4px; border-radius: 7px;
         border: 1px solid var(--line2); color: var(--flow); white-space: nowrap; }
.warnbadge { margin-top: 3px; color: var(--warn); font-size: 10px; }
.dim { color: var(--dim); font-size: 10.5px; }
.tsel { width: 100%; font-size: 10.5px; margin: 2px 0; }
.trainrow { display: flex; align-items: center; gap: 6px; margin-top: 4px; }
.trainrow .bar { flex: 1; }
.bad { color: var(--bad); }
</style>
