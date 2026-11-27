<script setup>
import { computed, ref, watch, onMounted, onBeforeUnmount } from "vue";
import { S, RES, ORG_PANELS, ARTS, circ, person, membersOf, idle, feed, slotCandidates,
         createBlocked, startOrgTask, slotCap, slotArt, commonArts, orgLeader, orgLeadSlot,
         postTitle, putPerson, pullPersons, pullPerson, putBest, toggleMobilized,
         select, stallInfo, wipOf } from "../sim.js";

/* 组织中控台＝大弹窗：一屏收拢该组织全部控件（多页签）。点组织卡头开概览；
   点槽位开「人员与职位」并选中该职；× / Esc / 点遮罩关闭 */
const org = computed(() => (S.sel && S.orgs[S.sel]) || null);
const TABS = [["overview", "概览"], ["staff", "人员与职位"], ["orders", "运行指令"],
              ["report", "报表"], ["tree", "下辖组织"]];
const tab = ref("overview");
const postFn = ref("");
const firstFn = computed(() => org.value ? (Object.keys(org.value.slots)[0] || "") : "");
watch(() => S.sel, () => {
  tab.value = S.selSlot ? "staff" : "overview";
  postFn.value = S.selSlot || "";
}, { immediate: true });
watch(() => S.selSlot, fn => { if (fn) { tab.value = "staff"; postFn.value = fn; } });
watch(tab, t => { if (t === "staff" && !postFn.value) postFn.value = firstFn.value; });
watch(org, () => { if (postFn.value && !org.value?.slots[postFn.value]) postFn.value = firstFn.value; });
function close() { select(null); }
function onKey(e) { if (e.key === "Escape" && org.value) close(); }
onMounted(() => window.addEventListener("keydown", onKey));
onBeforeUnmount(() => window.removeEventListener("keydown", onKey));

/* 编制与人事 */
const postSlots = computed(() => org.value
  ? Object.entries(org.value.slots).map(([fn, sl]) => ({ fn, sl })) : []);
const cur = computed(() => (org.value && postFn.value && org.value.slots[postFn.value])
  ? { fn: postFn.value, sl: org.value.slots[postFn.value] } : null);
const common = computed(() => commonArts());
const extra = p => (p?.skills || []).filter(a => !common.value.includes(a));
const ATTRS = [["str", "力量"], ["int", "智力"], ["agi", "敏捷"], ["cft", "灵巧"], ["cmd", "组织"]];
const attrStr = p => ATTRS.map(([k, n]) => n + p.attr[k]).join(" ");
const occ = computed(() => (cur.value?.sl.persons || []).map(pid => person(pid)).filter(Boolean));
const reqArt = computed(() => org.value && postFn.value ? slotArt(org.value, postFn.value) : "");
const cands = computed(() => {
  const a = reqArt.value;
  return idle().filter(p => !a || p.skills.includes(a));
});
const slotFull = computed(() => !!(cur.value && cur.value.sl.def.homog
  && cur.value.sl.persons.length >= slotCap(org.value, cur.value.sl)));
const instOrg = computed(() => cur.value?.sl.institution ? S.orgs[cur.value.sl.institution] || null : null);
const instLeader = computed(() => instOrg.value ? orgLeader(instOrg.value.id) : null);
const instLeadSlot = computed(() => instOrg.value ? orgLeadSlot(instOrg.value) : null);
const instLeaderLabel = computed(() => instOrg.value && instLeader.value
  ? postTitle(instOrg.value, fnOfLead(instOrg.value), instLeader.value) : "");
const postFound = computed(() => {
  const v = cur.value;
  if (!v || v.sl.institution) return null;
  const names = slotCandidates(v.fn).filter(nm => nm !== org.value.template);
  if (!names.length) return null;
  return { names, staffed: v.sl.persons.length > 0,
           task: S.orgTasks.find(t => t.c === org.value.id && t.fn === v.fn) };
});
function assign(pid) {
  if (!org.value || !cur.value) return;
  if (slotFull.value) { feed(`「${cur.value.fn}」坑位已满`, "bad"); return; }
  putPerson(org.value.id, cur.value.fn, pid);
}
function swapIn(pid) {
  if (!org.value || !cur.value) return;
  pullPersons(org.value.id, cur.value.fn);
  putPerson(org.value.id, cur.value.fn, pid);
}
function autoPick() {
  if (org.value && cur.value) putBest(org.value.id, cur.value.fn);
}
const capText = row => row.sl.def.homog
  ? `${row.sl.persons.length}/${slotCap(org.value, row.sl)}`
  : (row.sl.persons.length ? `${row.sl.persons.length}人` : "");
const postPersons = sl => sl.persons.map(pid => person(pid)).filter(Boolean);
/* 编制摘要用：岗位称谓聚合（同一称谓合并 ×N） */
function compactNames(sl, fn) {
  const m = new Map();
  for (const pid of sl.persons) {
    const t = postTitle(org.value, fn, person(pid));
    m.set(t, (m.get(t) || 0) + 1);
  }
  return [...m].map(([t, c]) => c > 1 ? `${t}×${c}` : t).join("、");
}

/* 概览 */
const leader = computed(() => org.value ? orgLeader(org.value.id) : null);
const fnOfLead = o => {
  const lead = o ? orgLeadSlot(o) : null;
  return lead ? (Object.keys(o.slots).find(k => o.slots[k] === lead) || "") : "";
};
const leaderFn = computed(() => fnOfLead(org.value));
const leaderLabel = computed(() => leader.value ? postTitle(org.value, leaderFn.value, leader.value) : "");
const children = computed(() => org.value ? Object.entries(org.value.slots)
  .filter(([, sl]) => sl.institution && S.orgs[sl.institution])
  .map(([fn, sl]) => ({ fn, o: S.orgs[sl.institution] })) : []);
const hallDuty = fn => {
  const o = org.value;
  if (!o || o.kind !== "hall") return false;
  const sl = o.slots[fn];
  return !!sl && (sl.persons.length > 0 ||
    (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0));
};
const milStaffed = computed(() => Object.values(S.orgs).some(o =>
  o.template === "常备军" ? o.slots["军事"].persons.length > 0 : false)
  || !!S.orgs.o01?.slots["军事"]?.persons.length);

/* 运行指令：通用面板 + 市政厅职能 + 训练营 */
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
  feed(key === "auto" ? `自动补员：${S.personnel[key]}` : `人事调剂：${S.personnel[key]}`,
       S.personnel[key] === "开" ? "good" : "warn");
}
const INTAKE = ["原木", "铁矿", "农作物"];
function toggleIntake(r) {
  S.intake[r] = !S.intake[r];
  feed(`${r} 收货${S.intake[r] ? "开" : "关"}（与仓库页同源）`, S.intake[r] ? "good" : "warn");
}
const engOrg = computed(() => Object.values(S.orgs).find(o => o.template === "工程队") || null);
const sciOrg = computed(() => Object.values(S.orgs).find(o => o.template === "科研院") || null);
const traineeId = computed({
  get: () => org.value?.settings["受训组织"] || "",
  set: v => { if (org.value) { org.value.settings["受训组织"] = v;
    if (v && S.orgs[v]) feed(`${org.value.name} 接收 ${S.orgs[v].name} 整编制受训`, "good"); } },
});
const traineeOrg = computed(() => {
  const id = org.value?.settings["受训组织"];
  return id && S.orgs[id] ? S.orgs[id] : null;
});
const goal = computed({
  get: () => org.value?.settings["训练目标"] || "属性·cft",
  set: v => { if (org.value) { org.value.settings["训练目标"] = v; org.value.trainProg = 0;
    feed(`${org.value.name} 改训练目标：${v.replace("属性·", "").replace("技能·", "")}（进度重置）`, "warn"); } },
});
const goalOk = computed(() => {
  const g = goal.value;
  if (!g.startsWith("技能·")) return true;
  const camp = org.value;
  return (camp?.slots["教官"].persons || []).some(pid => person(pid)?.skills.includes(g.slice(3)));
});

/* 报表 */
const resRows = computed(() => RES.map(r => ({ r, v: S.res[r] || 0, rate: S.rates[r] || 0 })));
const slotState = row => {
  const sl = row.sl;
  if (sl.institution) return "机构入驻";
  if (!sl.persons.length) return "空缺";
  if (sl.def.step !== undefined && rowArt(sl) && !sl.persons.some(pid => person(pid)?.skills.includes(rowArt(sl))))
    return "缺手艺";
  if (sl.def.req && !org.value?.bldg) return "缺建筑";
  return "在岗";
};
function rowArt(sl) { return org.value?.steps?.[sl.def.step]?.art || ""; }
const feedRows = computed(() => {
  const o = org.value; if (!o) return [];
  const hit = S.feed.filter(f => f.text.includes(o.name));
  return (hit.length ? hit : S.feed).slice(-14).reverse();
});

/* 下辖组织树 */
function descendants(id, depth = 0, out = []) {
  const o = S.orgs[id]; if (!o) return out;
  for (const [fn, sl] of Object.entries(o.slots))
    if (sl.institution && S.orgs[sl.institution]) {
      out.push({ id: sl.institution, fn, depth, o: S.orgs[sl.institution] });
      descendants(sl.institution, depth + 1, out);
    }
  return out;
}
const treeRows = computed(() => org.value ? descendants(org.value.id) : []);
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
          {{ leader ? " · 长官 " + leaderLabel : "" }}
        </span>
        <span v-if="stallInfo(org)" class="stall" :title="stallInfo(org)">⏸ 停摆</span>
        <button class="cx" title="关闭（Esc）" @click="close">×</button>
      </div>
      <div class="cbody">
        <nav class="ctabs">
          <button v-for="[k, n] in TABS" :key="k" :class="{ on: tab === k }" @click="tab = k">{{ n }}</button>
          <div class="tabsfoot">组织中控台——全部控件在此收拢；Esc 关闭</div>
        </nav>
        <section class="cpage">
          <!-- ── 概览 ── -->
          <template v-if="tab === 'overview'">
            <div class="kpis">
              <div class="kpi"><div class="kv">{{ membersOf(org) }}</div><div class="kl">在编</div></div>
              <div class="kpi"><div class="kv">{{ postSlots.filter(r => r.sl.persons.length || r.sl.institution).length }}/{{ postSlots.length }}</div><div class="kl">岗位到位</div></div>
              <div class="kpi"><div class="kv">{{ org.settings["兵役制度"] || (org.kind === "hall" ? (S.mobilized ? "战备" : "平时") : "—") }}</div><div class="kl">运行状态</div></div>
              <div class="kpi"><div class="kv">{{ leaderLabel || "空缺" }}</div><div class="kl">长官</div></div>
            </div>
            <div class="sec">
              <div class="sk">编制摘要</div>
              <div class="chipsrow">
                <div v-for="row in postSlots" :key="row.fn" class="minibar">
                  <span class="mbn">{{ row.sl.def.lead ? "★" : "" }}{{ row.fn }}</span>
                  <span class="mbv">{{ row.sl.institution ? (S.orgs[row.sl.institution]?.name || "?")
                    : row.sl.persons.length ? compactNames(row.sl, row.fn)
                    : "空缺" }}</span>
                </div>
              </div>
            </div>
            <div class="sec" v-if="org.kind === 'hall'">
              <div class="sk">七职能在岗</div>
              <div class="dutygrid">
                <div v-for="[fn, title] in Object.entries({ '军事': '动员官', '行政': '行政官', '生产': '生产官', '运输': '运输官', '教育': '教育官', '情报': '情报官' })"
                     :key="fn" class="duty" :class="{ off: !hallDuty(fn) }">
                  <b>{{ fn }}</b><span>{{ hallDuty(fn) ? title + "在岗" : "空缺" }}</span>
                </div>
              </div>
            </div>
            <div class="sec" v-if="children.length">
              <div class="sk">下辖机构</div>
              <div v-for="c in children" :key="c.fn" class="childrow">
                <span class="cfn">{{ c.fn }}</span>
                <b>{{ c.o.name }}</b>
                <span class="dim">在编 {{ membersOf(c.o) }}</span>
                <button class="mini" @click="select(c.o.id)">进入</button>
              </div>
            </div>
            <div class="sec" v-if="stallInfo(org)">
              <div class="sk">告警</div>
              <div class="warnbox">{{ stallInfo(org) }}</div>
            </div>
          </template>

          <!-- ── 人员与职位（TW3K 式职位板） ── -->
          <template v-else-if="tab === 'staff'">
            <div class="staffwrap">
              <div class="posts">
                <div v-for="row in postSlots" :key="row.fn" class="post"
                     :class="{ on: postFn === row.fn, empty: !row.sl.persons.length && !row.sl.institution }"
                     @click="postFn = row.fn">
                  <div class="ph">
                    <i class="posdot" :class="'p-' + (row.sl.def.pos || 'run')"></i>
                    <b>{{ row.sl.def.lead ? "★" : "" }}{{ row.fn }}</b>
                    <span class="pcap">{{ capText(row) }}</span>
                  </div>
                  <div class="pbody">
                    <template v-if="row.sl.institution">
                      <span class="instchip">{{ S.orgs[row.sl.institution]?.name || "?" }}</span>
                      <span class="dim">{{ orgLeader(row.sl.institution)?.name || "缺长官" }}</span>
                    </template>
                    <template v-else-if="row.sl.persons.length">
                      <span v-for="p in postPersons(row.sl)" :key="p.id" class="pname">{{ postTitle(org, row.fn, p) }}</span>
                    </template>
                    <span v-else class="dim">空缺</span>
                  </div>
                </div>
              </div>
              <!-- 职位详情：任免 -->
              <div class="postdetail" v-if="cur">
                <div class="pdhead">{{ cur.sl.def.lead ? "★" : "" }}{{ cur.fn }}
                  <span class="dim">{{ { must: "必须岗", semi: "半必须", gain: "增益岗" }[cur.sl.def.pos] || "常规岗" }}</span>
                </div>
                <div class="pdrole">{{ cur.sl.def.role || "" }}</div>
                <div class="pdsec" v-if="occ.length">
                  <div class="pdkey">任职者（{{ occ.length }}{{ cur.sl.def.homog ? " / " + slotCap(org, cur.sl) : "" }}）</div>
                  <div v-for="p in occ" :key="p.id" class="occ">
                    <b>{{ postTitle(org, cur.fn, p) }}</b>
                    <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
                    <span class="cattr">{{ attrStr(p) }}</span>
                    <button class="sw" title="撤出此人（单独撤，不动同槽其他人）"
                            @click="pullPerson(org.id, cur.fn, p.id)">撤</button>
                  </div>
                  <button @click="pullPersons(org.id, cur.fn)">全员撤出</button>
                </div>
                <div class="pdsec" v-if="instOrg">
                  <div class="pdkey">机构入驻：{{ instOrg.name }}（在编 {{ membersOf(instOrg) }}）</div>
                  <div class="pdrole">组织长官：{{ instLeader ? instLeaderLabel
                    : (instLeadSlot?.institution ? "由 " + (S.orgs[instLeadSlot.institution]?.name || "下级机构") + " 顶替" : "岗空缺")
                  }}——本组织在上级槽位中的代表（桥梁）</div>
                  <button @click="select(instOrg.id)">进入该组织</button>
                </div>
                <div class="pdsec" v-if="!instOrg">
                  <div class="pdkey">委任候选{{ reqArt ? "（本槽需「" + reqArt + "」——不会者不列）" : "" }}</div>
                  <div class="pdbtns">
                    <button :disabled="slotFull || !idle().length" @click="autoPick">自动委任最合适</button>
                  </div>
                  <div class="cands" v-if="cands.length">
                    <div v-for="p in cands" :key="p.id" class="cand" :title="attrStr(p)" @click="assign(p.id)">
                      <span class="cname">{{ p.name }}</span>
                      <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
                      <span class="go">委任</span>
                      <button v-if="occ.length && !slotFull" class="sw" title="清空本槽并委任此人"
                              @click.stop="swapIn(p.id)">换</button>
                    </div>
                  </div>
                  <div v-else class="pdrole">{{ reqArt ? `无待业者会「${reqArt}」——练人或等对口移民` : "无待业者" }}</div>
                </div>
                <div class="pdsec" v-if="postFound">
                  <div class="pdkey">由此岗筹建</div>
                  <template v-if="postFound.task">
                    <div class="tprog">筹建{{ postFound.task.name }} {{ Math.floor(100 * postFound.task.prog / postFound.task.need) }}%</div>
                  </template>
                  <template v-else>
                    <div class="pdbtns">
                      <button v-for="nm in postFound.names" :key="nm"
                              :disabled="!postFound.staffed || !!createBlocked(nm)"
                              :title="createBlocked(nm) || (postFound.staffed ? nm + '——读条 3 时建成，经办人转任主管' : '槽内先放人')"
                              @click="startOrgTask(org.id, cur.fn, nm)">＋{{ nm }}</button>
                    </div>
                    <div v-if="!postFound.staffed" class="pdrole">槽内先放人，才能由其筹建子组织</div>
                  </template>
                </div>
              </div>
            </div>
          </template>

          <!-- ── 运行指令 ── -->
          <template v-else-if="tab === 'orders'">
            <template v-if="org.kind === 'hall'">
              <div class="sec" v-if="hallDuty('军事')">
                <div class="sk">军事 · 动员官</div>
                <div class="pdbtns">
                  <button :class="{ on: S.mobilized }" :disabled="!milStaffed"
                          :title="milStaffed ? '战备＝全体产率减半' : '动员官在编才能动员'"
                          @click="toggleMobilized()">{{ S.mobilized ? "解除动员" : "动员" }}</button>
                </div>
                <div class="pdrole">耕战一体：平时生产、战时皆兵——战备期全体产率减半；常备军成立前也照样能动员</div>
              </div>
              <div class="sec" v-if="hallDuty('行政')">
                <div class="sk">行政 · 人事</div>
                <div class="pdbtns">
                  <button :class="{ on: P.auto !== '关' }" @click="toggleP('auto')">自动补员 · {{ P.auto }}</button>
                  <button :class="{ on: P.adjust !== '关' }" @click="toggleP('adjust')">人事调剂 · {{ P.adjust }}</button>
                </div>
                <div class="pdrole">行政槽在编＝基础补员一岗；人事局在编补得更勤（在编越多越勤）。关掉＝完全手动派工</div>
              </div>
              <div class="sec" v-if="hallDuty('生产')">
                <div class="sk">生产 · 建造</div>
                <div class="pdbtns" v-if="engOrg">
                  <button v-for="c in ((ORG_PANELS['工程队'] || [])[0]?.choices || [])" :key="c[0]"
                          :class="{ on: engOrg.settings['自动扩建'] === c[0] }"
                          @click="choose(engOrg, ORG_PANELS['工程队'][0], c[0])">自动扩建 · {{ c[0] }}</button>
                </div>
                <div class="pdrole">{{ engOrg ? "工程队自动扩建（与工程队面板同源）：仓库近满自动排队新仓"
                  : "构筑工程队后可设自动扩建；三线产能靠采集/制造中心下辖的队坊" }}</div>
              </div>
              <div class="sec" v-if="hallDuty('运输')">
                <div class="sk">运输 · 收货政策</div>
                <div class="pdbtns">
                  <button v-for="r in INTAKE" :key="r" :class="{ on: S.intake[r] }"
                          @click="toggleIntake(r)">{{ r }}{{ S.intake[r] ? "·收货" : "·停收" }}</button>
                </div>
                <div class="pdrole">仓库收货开关（与仓库页同一状态）：产出先堆产地，开的线才回运——某类满仓不堵别的</div>
              </div>
              <div class="sec" v-if="hallDuty('教育')">
                <div class="sk">教育 · 研究</div>
                <div class="pdbtns" v-if="sciOrg">
                  <button v-for="c in ((ORG_PANELS['科研院'] || [])[0]?.choices || [])" :key="c[0]"
                          :class="{ on: sciOrg.settings['选题'] === c[0] }"
                          @click="choose(sciOrg, ORG_PANELS['科研院'][0], c[0])">选题 · {{ c[0] }}</button>
                </div>
                <div class="pdrole">{{ sciOrg ? "科研院选题（与科研院面板同源）" : "构筑科研院后可设选题方向" }}</div>
              </div>
              <div class="sec" v-if="hallDuty('情报')">
                <div class="sk">情报 · 总览</div>
                <div class="pdrole">情报链在岗——一站式总览按情报速度更新（文书要真的运回市政厅）；停更即陈旧</div>
              </div>
            </template>
            <!-- 组织专属运行指令（ORG_PANELS） -->
            <div class="sec" v-for="opt in panels" :key="opt.key">
              <div class="sk">{{ opt.key }}</div>
              <div class="pdbtns">
                <button v-for="c in choicesOf(org, opt)" :key="c[0]"
                        :class="{ on: org.settings[opt.key] === c[0] }"
                        :disabled="lacks(c)"
                        :title="c[1] + (lacks(c) ? '｜库中无' + c[2].need : '')"
                        @click="choose(org, opt, c[0])">{{ c[0] }}</button>
              </div>
              <div class="pdrole">{{ curDesc(org, opt) }}</div>
            </div>
            <!-- 训练营（组织对组织受训） -->
            <template v-if="org.template === '训练营'">
              <div class="sec">
                <div class="sk">受训组织（整只编制开过来受训）</div>
                <select v-model="traineeId" class="tsel">
                  <option value="">选择编制组织…</option>
                  <option v-for="x in S.order.filter(y => y !== org.id && S.orgs[y] && S.orgs[y].kind !== 'hall' && S.orgs[y].template !== '训练营')"
                          :key="x" :value="x">{{ S.orgs[x].name }}（在编 {{ membersOf(S.orgs[x]) }}）</option>
                </select>
                <div class="pdrole">教官 {{ org.slots["教官"].persons.length }} 人在编 · 速率 {{ 4 * org.slots["教官"].persons.length }} 点/时（100 点一结业；无教官停摆不丢进度）</div>
                <div class="sk" style="margin-top:8px">训练目标（结业落到每名在编身上）</div>
                <select v-model="goal" class="tsel">
                  <optgroup label="属性 +1（钳 0~10）">
                    <option v-for="[k, n] of ATTRS" :key="k" :value="'属性·' + k">{{ n }} +1</option>
                  </optgroup>
                  <optgroup label="技能（全员习得；教官须会）">
                    <option v-for="a of ARTS" :key="a" :value="'技能·' + a">{{ a }}</option>
                  </optgroup>
                </select>
                <div class="pdrole" :class="{ bad: !goalOk }">{{ goalOk ? "目标可行" : "教官无人会该技能——先换教官或改目标" }}</div>
                <div v-if="traineeOrg" class="trainrow">
                  <span>{{ traineeOrg.name }} · 训练{{ ["Ⅰ","Ⅱ","Ⅲ","Ⅳ","Ⅴ","Ⅵ","Ⅶ","Ⅷ"][traineeOrg.trainLv - 1] || "—" }}</span>
                  <div class="bar"><i :style="{ width: traineeOrg.trainProg + '%' }"></i></div>
                  <span class="dim">{{ Math.floor(traineeOrg.trainProg) }}%</span>
                </div>
              </div>
            </template>
            <div class="sec" v-if="org.template === '人事局'">
              <div class="sk">人事 · 补员</div>
              <div class="pdbtns">
                <button :class="{ on: P.auto !== '关' }" @click="toggleP('auto')">自动补员 · {{ P.auto }}</button>
                <button :class="{ on: P.adjust !== '关' }" @click="toggleP('adjust')">人事调剂 · {{ P.adjust }}</button>
              </div>
              <div class="pdrole">行政槽在编＝基础补员一岗；人事局在编补得更勤（在编越多越勤）</div>
            </div>
            <div class="sec" v-if="!panels.length && org.kind !== 'hall' && org.template !== '训练营' && org.template !== '人事局'">
              <div class="pdrole">本组织暂无专属运行指令（随机制补）——人员与职位、报表照常</div>
            </div>
          </template>

          <!-- ── 报表 ── -->
          <template v-else-if="tab === 'report'">
            <div class="sec">
              <div class="sk">编制表</div>
              <table class="rep">
                <thead><tr><th>岗位</th><th>类型</th><th>在编</th><th>编制</th><th>状态</th></tr></thead>
                <tbody>
                  <tr v-for="row in postSlots" :key="row.fn">
                    <td>{{ row.sl.def.lead ? "★" : "" }}{{ row.fn }}</td>
                    <td>{{ { must: "必须", semi: "半必须", gain: "增益" }[row.sl.def.pos] || "常规" }}</td>
                    <td>{{ row.sl.institution ? "机构" : row.sl.persons.length }}</td>
                    <td>{{ row.sl.def.homog ? slotCap(org, row.sl) : "—" }}</td>
                    <td :class="{ bad: slotState(row) === '空缺' || slotState(row) === '缺手艺' }">{{ slotState(row) }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <div class="sec" v-if="org.steps.length">
              <div class="sk">工序表</div>
              <table class="rep">
                <thead><tr><th>环节</th><th>设备</th><th>在编</th><th>在制</th><th>产出</th></tr></thead>
                <tbody>
                  <tr v-for="(st, i) in org.steps" :key="i">
                    <td>{{ st.name }}</td>
                    <td>{{ st.equip || "—" }}</td>
                    <td>{{ (Object.values(org.slots).find(s => s.def.step === i)?.persons.length) ?? 0 }}</td>
                    <td>{{ st.wip ? (wipOf(org)[st.wip] || 0).toFixed(1) : "—" }}</td>
                    <td>{{ [st.inCity || st.altCity ? "入：" + Object.keys(st.inCity || st.altCity).join("/") : "",
                             st.outCity ? "出：" + Object.keys(st.outCity).join("/") : "",
                             st.wipIn ? "半成品：" + st.wipIn : ""].filter(Boolean).join(" ") }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <div class="sec">
              <div class="sk">资源与净流</div>
              <table class="rep">
                <thead><tr><th>资源</th><th>库存</th><th>每时净流</th></tr></thead>
                <tbody>
                  <tr v-for="r in resRows" :key="r.r">
                    <td>{{ r.r }}</td><td>{{ r.v.toFixed(1) }}</td>
                    <td :class="{ bad: r.rate < -0.01, good: r.rate > 0.01 }">{{ r.rate.toFixed(2) }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <div class="sec">
              <div class="sk">施工队列</div>
              <div v-if="!S.buildOrders.length" class="pdrole">无在办建造单</div>
              <div v-for="(bo, i) in S.buildOrders" :key="i" class="childrow">
                <span class="cfn">{{ bo.kind === 'shell' ? '新座' : bo.kind === 'floor' ? '加层' : bo.item }}</span>
                <b>{{ bo.b }}</b>
                <span class="dim">{{ Math.floor(bo.done) }}/{{ bo.vol }}</span>
                <span class="dim">环节 {{ bo.phases.filter(p => p.done >= p.vol).length }}/{{ bo.phases.length }}</span>
              </div>
            </div>
            <div class="sec">
              <div class="sk">事件</div>
              <div v-for="(f, i) in feedRows" :key="i" class="evt" :class="f.cls">{{ f.text }}</div>
            </div>
          </template>

          <!-- ── 下辖组织 ── -->
          <template v-else-if="tab === 'tree'">
            <div class="sec">
              <div class="sk">组织树</div>
              <div class="treerow root"><b>{{ org.name }}</b><span class="dim">L{{ org.tier }} · 在编 {{ membersOf(org) }}</span></div>
              <div v-for="r in treeRows" :key="r.id" class="treerow" :style="{ paddingLeft: 16 + r.depth * 20 + 'px' }">
                <span class="cfn">{{ r.fn }}</span>
                <b>{{ r.o.name }}</b>
                <span class="dim">L{{ r.o.tier }} · 在编 {{ membersOf(r.o) }}</span>
                <button class="mini" @click="select(r.o.id)">进入</button>
              </div>
              <div v-if="!treeRows.length" class="pdrole">无下辖组织</div>
            </div>
          </template>
        </section>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cmask { position: fixed; inset: 0; background: #0008; z-index: 50;
         display: flex; align-items: center; justify-content: center; }
.console { width: min(1180px, 94vw); height: min(820px, 90vh); display: flex; flex-direction: column;
           background: var(--panel2); border: 1px solid var(--line2); border-radius: 10px;
           box-shadow: 0 18px 60px #000b; overflow: hidden; }
.chead { display: flex; align-items: center; gap: 8px; padding: 8px 12px;
         border-bottom: 1px solid var(--line); background: #1b2130; }
.chead .cname { font-weight: 700; font-size: 15px; }
.chead .ctier { color: var(--dim); font-size: 11px; }
.chead .csub { color: var(--dim); font-size: 11px; margin-left: 8px; }
.chead .stall { color: var(--warn); font-size: 11px; }
.chead .cx { margin-left: auto; font-size: 16px; padding: 0 10px; }
.cbody { flex: 1; display: flex; min-height: 0; }
.ctabs { flex: none; width: 148px; display: flex; flex-direction: column; gap: 2px;
         padding: 8px 6px; border-right: 1px solid var(--line); background: #161b27; }
.ctabs button { text-align: left; padding: 6px 10px; font-size: 12px; border-radius: 6px; }
.ctabs button.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.tabsfoot { margin-top: auto; color: var(--faint); font-size: 9.5px; padding: 6px 4px; line-height: 1.5; }
.cpage { flex: 1; overflow-y: auto; padding: 12px 16px 18px; }
.kpis { display: flex; gap: 10px; margin-bottom: 10px; }
.kpi { flex: 1; background: #1d2331; border: 1px solid var(--line); border-radius: 8px;
       padding: 8px 12px; }
.kpi .kv { font-size: 16px; font-weight: 700; }
.kpi .kl { color: var(--dim); font-size: 10.5px; }
.sec { margin: 10px 0 14px; }
.sec .sk { font-size: 12px; font-weight: 600; margin-bottom: 5px; color: var(--fg); }
.pdrole { color: var(--dim); font-size: 10.5px; margin: 3px 0; }
.dim { color: var(--dim); font-size: 10.5px; }
.chipsrow { display: flex; flex-wrap: wrap; gap: 4px 10px; }
.minibar { display: inline-flex; align-items: baseline; gap: 5px; font-size: 11px;
           background: #1d2331; border: 1px solid var(--line); border-radius: 6px; padding: 2px 8px; }
.minibar .mbn { color: var(--dim); }
.minibar .mbv { color: var(--fg); }
.dutygrid { display: flex; flex-wrap: wrap; gap: 6px; }
.duty { display: inline-flex; gap: 6px; align-items: baseline; font-size: 11px;
        background: #1d2331; border: 1px solid var(--line); border-radius: 6px; padding: 3px 10px; }
.duty.off { opacity: .5; border-style: dashed; }
.childrow { display: flex; align-items: center; gap: 8px; font-size: 11.5px; padding: 3px 0;
            border-bottom: 1px dashed var(--line); }
.childrow .cfn { color: var(--dim); min-width: 56px; }
.childrow button { margin-left: auto; }
.warnbox { color: var(--warn); font-size: 11px; }
/* 职位板 */
.staffwrap { display: flex; gap: 12px; align-items: flex-start; }
.posts { flex: 1; display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; }
.post { background: #1d2331; border: 1px solid var(--line); border-radius: 8px; padding: 7px 9px;
        cursor: pointer; min-height: 54px; }
.post:hover { border-color: var(--line2); }
.post.on { border-color: var(--acc); box-shadow: 0 0 0 1px var(--acc) inset; }
.post.empty { border-style: dashed; }
.post .ph { display: flex; align-items: center; gap: 5px; font-size: 11px; }
.post .ph b { font-size: 11.5px; }
.post .pcap { margin-left: auto; color: var(--faint); font-size: 10px; }
.posdot { width: 8px; height: 8px; border-radius: 50%; display: inline-block; flex: none; }
.posdot.p-must { background: #e08aa2; }
.posdot.p-semi { background: #e0c98a; }
.posdot.p-gain { background: #7fd8a8; }
.post .pbody { margin-top: 4px; display: flex; flex-wrap: wrap; gap: 4px 6px; font-size: 11px; }
.post .pname { color: var(--fg); }
.instchip { background: var(--nest); color: #fff; border-radius: 8px; padding: 0 6px; font-size: 10px; }
.postdetail { flex: none; width: 380px; background: #1a2030; border: 1px solid var(--line);
              border-radius: 8px; padding: 10px 12px; }
.pdhead { font-weight: 700; font-size: 13px; display: flex; gap: 8px; align-items: baseline; }
.pdkey { font-size: 11px; font-weight: 600; margin: 7px 0 3px; }
.pdbtns { display: flex; gap: 5px; flex-wrap: wrap; }
.occ { display: flex; align-items: center; gap: 6px; font-size: 11.5px; padding: 3px 0; }
.occ .cattr { color: var(--faint); font-size: 10px; margin-left: auto; font-variant-numeric: tabular-nums; }
.occ .sw { padding: 0 6px; font-size: 10px; }
.badges { display: inline-flex; gap: 3px; flex-wrap: wrap; align-items: center; }
.badge { font-size: 9.5px; line-height: 15px; padding: 0 5px; border-radius: 8px;
         border: 1px solid var(--line2); color: var(--flow); white-space: nowrap; }
.cands { max-height: 190px; overflow-y: auto; margin-top: 4px; border: 1px solid var(--line);
         border-radius: 6px; padding: 2px; }
.cand { display: flex; align-items: center; gap: 6px; padding: 3px 6px; border-radius: 5px;
        cursor: pointer; font-size: 11.5px; }
.cand:hover { background: #ffffff0d; }
.cand .cname { font-weight: 600; }
.cand .go { color: var(--acc); font-size: 10.5px; opacity: .75; margin-left: auto; }
.cand .sw { padding: 0 6px; font-size: 10px; }
.tprog { color: var(--acc); font-size: 11px; }
.tsel { max-width: 240px; font-size: 11px; }
.trainrow { display: flex; align-items: center; gap: 8px; margin-top: 5px; font-size: 11.5px; }
.trainrow .bar { flex: 1; }
/* 报表 */
.rep { width: 100%; border-collapse: collapse; font-size: 11px; }
.rep th { text-align: left; color: var(--dim); font-weight: 500; border-bottom: 1px solid var(--line);
          padding: 3px 6px; }
.rep td { padding: 2px 6px; border-bottom: 1px dashed #ffffff0a; font-variant-numeric: tabular-nums; }
.rep td.bad { color: var(--warn); }
.rep td.good { color: var(--good, #7fd8a8); }
.evt { font-size: 10.5px; color: var(--dim); padding: 2px 0; }
.evt.good { color: #9fd8b4; }
.evt.bad { color: var(--bad); }
.evt.warn { color: var(--warn); }
/* 组织树 */
.treerow { display: flex; align-items: center; gap: 8px; font-size: 11.5px; padding: 3px 0; }
.treerow.root { border-bottom: 1px solid var(--line); padding-bottom: 5px; }
.treerow .cfn { color: var(--dim); }
.treerow button { margin-left: auto; }
.bad { color: var(--bad); }
</style>
