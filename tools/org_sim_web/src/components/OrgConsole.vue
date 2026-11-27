<script setup>
import { computed, ref, watch, onMounted, onBeforeUnmount } from "vue";
import { S, ORG_PANELS, ARTS, circ, person, membersOf, idle, slotCandidates,
         createBlocked, startOrgTask, slotCap, slotArt, commonArts, orgLeader, orgLeadSlot,
         postTitle, putPerson, pullPersons, pullPerson, putBest, toggleMobilized,
         select, stallInfo, wipOf } from "../sim.js";

/* 组织中控台：只装本组织特异性的控制与报表（城市级通用数据/控件不进来——资源流水看仓库页、
   施工队列看建筑页、事件看底部流）。单页铺开，不设页签；弹窗尺寸随内容收放
   （width: fit-content / height: auto，上限 92vw×90vh） */
const org = computed(() => (S.sel && S.orgs[S.sel]) || null);
const postFn = ref("");
const firstFn = computed(() => org.value ? (Object.keys(org.value.slots)[0] || "") : "");
watch(() => S.sel, () => { postFn.value = S.selSlot || firstFn.value; }, { immediate: true });
watch(() => S.selSlot, fn => { if (fn) postFn.value = fn; });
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
  if (slotFull.value) return;
  putPerson(org.value.id, cur.value.fn, pid);
}
function swapIn(pid) {
  if (!org.value || !cur.value) return;
  pullPersons(org.value.id, cur.value.fn);
  putPerson(org.value.id, cur.value.fn, pid);
}
function autoPick() { if (org.value && cur.value) putBest(org.value.id, cur.value.fn); }
const capText = row => row.sl.def.homog
  ? `${row.sl.persons.length}/${slotCap(org.value, row.sl)}`
  : (row.sl.persons.length ? `${row.sl.persons.length}人` : "");
const postPersons = sl => sl.persons.map(pid => person(pid)).filter(Boolean);
function compactNames(sl, fn) {
  const m = new Map();
  for (const pid of sl.persons) {
    const t = postTitle(org.value, fn, person(pid));
    m.set(t, (m.get(t) || 0) + 1);
  }
  return [...m].map(([t, c]) => c > 1 ? `${t}×${c}` : t).join("、");
}

/* 长官（机构槽的桥梁代表） */
const leader = computed(() => org.value ? orgLeader(org.value.id) : null);
const fnOfLead = o => {
  const lead = o ? orgLeadSlot(o) : null;
  return lead ? (Object.keys(o.slots).find(k => o.slots[k] === lead) || "") : "";
};
const leaderLabel = computed(() => leader.value ? postTitle(org.value, fnOfLead(org.value), leader.value) : "");

/* 本组织适用范围的在岗判断（人员顶岗或机构入驻有在编，机构入驻即算在岗） */
const slotDuty = fn => {
  const o = org.value;
  if (!o) return false;
  const sl = o.slots[fn];
  return !!sl && (sl.persons.length > 0 ||
    (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0));
};
const milStaffed = computed(() => Object.values(S.orgs).some(o =>
  o.template === "常备军" ? o.slots["军事"].persons.length > 0 : false)
  || !!S.orgs.o01?.slots["军事"]?.persons.length);

/* 本组织专属运行指令：市政厅＝军事动员/行政人事；其余模板走 ORG_PANELS；训练营走受训面板 */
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
const isHall = computed(() => org.value?.kind === "hall");
const isHR = computed(() => org.value?.template === "人事局");
const showMil = computed(() => isHall.value && slotDuty("军事"));
const showHR = computed(() => (isHall.value && slotDuty("行政")) || isHR.value);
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
const hasOrders = computed(() => showMil.value || showHR.value || panels.value.length
  || org.value?.template === "训练营");

/* 本组织报表（只吃本组织数据：编制/工序/在制；城市级资源与施工队列不进来） */
const slotState = row => {
  const sl = row.sl;
  if (sl.institution) return "机构入驻";
  if (!sl.persons.length) return "空缺";
  const art = org.value?.steps?.[sl.def.step]?.art;
  if (sl.def.step !== undefined && art && !sl.persons.some(pid => person(pid)?.skills.includes(art)))
    return "缺手艺";
  if (sl.def.req && !org.value?.bldg) return "缺建筑";
  return "在岗";
};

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
/* 职位板列数随槽数（1~3 列）——弹窗宽度跟着内容走，不硬撑 */
const postCols = computed(() => Math.min(3, Math.max(1, postSlots.value.length)));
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
          {{ leaderLabel ? " · 长官 " + leaderLabel : "" }}
        </span>
        <span v-if="stallInfo(org)" class="stall" :title="stallInfo(org)">⏸ 停摆</span>
        <button class="cx" title="关闭（Esc）" @click="close">×</button>
      </div>
      <div class="cpage">
        <!-- ① 职位板＋任免：本组织全部职位，点卡看任免 -->
        <div class="toprow">
          <div class="posts" :style="{ gridTemplateColumns: 'repeat(' + postCols + ', 176px)' }">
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
              <div class="pdkey">委任候选{{ reqArt ? "（需「" + reqArt + "」，不会者不列）" : "" }}</div>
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

        <!-- ② 本组织专属运行指令（城市级通用控制不进来） -->
        <div class="sec">
          <div class="sk">运行指令</div>
          <div class="orders">
            <div v-if="showMil" class="ord">
              <div class="ok">军事 · 动员官</div>
              <div class="pdbtns">
                <button :class="{ on: S.mobilized }" :disabled="!milStaffed"
                        :title="milStaffed ? '战备＝全体产率减半' : '动员官在编才能动员'"
                        @click="toggleMobilized()">{{ S.mobilized ? "解除动员" : "动员" }}</button>
              </div>
              <div class="pdrole">耕战一体：平时生产、战时皆兵——战备期全体产率减半</div>
            </div>
            <div v-if="showHR" class="ord">
              <div class="ok">人事 · 行政官</div>
              <div class="pdbtns">
                <button :class="{ on: P.auto !== '关' }" @click="toggleP('auto')">自动补员 · {{ P.auto }}</button>
                <button :class="{ on: P.adjust !== '关' }" @click="toggleP('adjust')">人事调剂 · {{ P.adjust }}</button>
              </div>
              <div class="pdrole">行政槽在编＝基础补员一岗；人事局在编补得更勤（在编越多越勤）</div>
            </div>
            <div v-for="opt in panels" :key="opt.key" class="ord">
              <div class="ok">{{ opt.key }}</div>
              <div class="pdbtns">
                <button v-for="c in choicesOf(org, opt)" :key="c[0]"
                        :class="{ on: org.settings[opt.key] === c[0] }"
                        :disabled="lacks(c)"
                        :title="c[1] + (lacks(c) ? '｜库中无' + c[2].need : '')"
                        @click="choose(org, opt, c[0])">{{ c[0] }}</button>
              </div>
              <div class="pdrole">{{ curDesc(org, opt) }}</div>
            </div>
            <div v-if="org.template === '训练营'" class="ord">
              <div class="ok">受训组织与目标</div>
              <div class="pdbtns">
                <select v-model="traineeId" class="tsel">
                  <option value="">受训组织…</option>
                  <option v-for="x in S.order.filter(y => y !== org.id && S.orgs[y] && S.orgs[y].kind !== 'hall' && S.orgs[y].template !== '训练营')"
                          :key="x" :value="x">{{ S.orgs[x].name }}（在编 {{ membersOf(S.orgs[x]) }}）</option>
                </select>
                <select v-model="goal" class="tsel">
                  <optgroup label="属性 +1（钳 0~10）">
                    <option v-for="[k, n] of ATTRS" :key="k" :value="'属性·' + k">{{ n }} +1</option>
                  </optgroup>
                  <optgroup label="技能（教官须会）">
                    <option v-for="a of ARTS" :key="a" :value="'技能·' + a">{{ a }}</option>
                  </optgroup>
                </select>
              </div>
              <div class="pdrole" :class="{ bad: !goalOk }">{{ goalOk ? "目标可行" : "教官无人会该技能——先换教官或改目标" }}
                · 教官 {{ org.slots["教官"].persons.length }} 人（{{ 4 * org.slots["教官"].persons.length }} 点/时，100 点结业）</div>
              <div v-if="traineeOrg" class="trainrow">
                <span>{{ traineeOrg.name }} · 训练{{ ["Ⅰ","Ⅱ","Ⅲ","Ⅳ","Ⅴ","Ⅵ","Ⅶ","Ⅷ"][traineeOrg.trainLv - 1] || "—" }}</span>
                <div class="bar"><i :style="{ width: traineeOrg.trainProg + '%' }"></i></div>
                <span class="dim">{{ Math.floor(traineeOrg.trainProg) }}%</span>
              </div>
            </div>
            <div v-if="!hasOrders" class="pdrole">本组织暂无专属运行指令（随机制补）</div>
          </div>
        </div>

        <!-- ③ 本组织报表：编制＋工序在制（不含全城资源/施工队列/事件流） -->
        <div class="sec">
          <div class="sk">本组织报表</div>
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
          <table class="rep" v-if="org.steps.length" style="margin-top:8px">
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

        <!-- ④ 下辖组织（本组织子树） -->
        <div class="sec" v-if="treeRows.length">
          <div class="sk">下辖组织</div>
          <div class="tree">
            <div v-for="r in treeRows" :key="r.id" class="treerow" :style="{ paddingLeft: r.depth * 18 + 'px' }">
              <span class="cfn">{{ r.fn }}</span>
              <b>{{ r.o.name }}</b>
              <span class="dim">L{{ r.o.tier }} · 在编 {{ membersOf(r.o) }}</span>
              <button class="mini" @click="select(r.o.id)">进入</button>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cmask { position: fixed; inset: 0; background: #0008; z-index: 50;
         display: flex; align-items: center; justify-content: center; }
/* 尺寸随内容：宽度 fit-content（职位板＋详情决定），高度 auto（上限 90vh 滚动） */
.console { display: flex; flex-direction: column; width: fit-content; max-width: 92vw; max-height: 90vh;
           background: var(--panel2); border: 1px solid var(--line2); border-radius: 10px;
           box-shadow: 0 18px 60px #000b; overflow: hidden; }
.chead { display: flex; align-items: center; gap: 8px; padding: 8px 14px;
         border-bottom: 1px solid var(--line); background: #1b2130; white-space: nowrap; }
.chead .cname { font-weight: 700; font-size: 15px; }
.chead .ctier { color: var(--dim); font-size: 11px; }
.chead .csub { color: var(--dim); font-size: 11px; margin-left: 8px; }
.chead .stall { color: var(--warn); font-size: 11px; }
.chead .cx { margin-left: 12px; font-size: 16px; padding: 0 10px; }
.cpage { overflow-y: auto; padding: 12px 16px 16px; }
.toprow { display: flex; gap: 14px; align-items: flex-start; }
.posts { display: grid; gap: 8px; flex: none; }
.post { background: #1d2331; border: 1px solid var(--line); border-radius: 8px; padding: 7px 9px;
        cursor: pointer; min-height: 52px; }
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
.postdetail { flex: none; width: 330px; background: #1a2030; border: 1px solid var(--line);
              border-radius: 8px; padding: 10px 12px; }
.pdhead { font-weight: 700; font-size: 13px; display: flex; gap: 8px; align-items: baseline; }
.pdkey { font-size: 11px; font-weight: 600; margin: 7px 0 3px; }
.pdbtns { display: flex; gap: 5px; flex-wrap: wrap; align-items: center; }
.pdsec { margin-top: 2px; }
.occ { display: flex; align-items: center; gap: 6px; font-size: 11.5px; padding: 3px 0; }
.occ .cattr { color: var(--faint); font-size: 10px; margin-left: auto; font-variant-numeric: tabular-nums; }
.occ .sw { padding: 0 6px; font-size: 10px; }
.badges { display: inline-flex; gap: 3px; flex-wrap: wrap; align-items: center; }
.badge { font-size: 9.5px; line-height: 15px; padding: 0 5px; border-radius: 8px;
         border: 1px solid var(--line2); color: var(--flow); white-space: nowrap; }
.cands { max-height: 168px; overflow-y: auto; margin-top: 4px; border: 1px solid var(--line);
         border-radius: 6px; padding: 2px; }
.cand { display: flex; align-items: center; gap: 6px; padding: 3px 6px; border-radius: 5px;
        cursor: pointer; font-size: 11.5px; }
.cand:hover { background: #ffffff0d; }
.cand .cname { font-weight: 600; }
.cand .go { color: var(--acc); font-size: 10.5px; opacity: .75; margin-left: auto; }
.cand .sw { padding: 0 6px; font-size: 10px; }
.tprog { color: var(--acc); font-size: 11px; }
.tsel { max-width: 220px; font-size: 11px; }
.trainrow { display: flex; align-items: center; gap: 8px; margin-top: 5px; font-size: 11.5px; }
.trainrow .bar { flex: 1; }
.sec { margin-top: 14px; }
.sk { font-size: 12px; font-weight: 600; margin-bottom: 6px; color: var(--fg); }
.orders { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 8px 16px; }
.ord { background: #1d2331; border: 1px solid var(--line); border-radius: 8px; padding: 7px 10px; }
.ord .ok { font-size: 11.5px; font-weight: 600; margin-bottom: 4px; }
.pdrole { color: var(--dim); font-size: 10.5px; margin: 3px 0; line-height: 1.5; }
.dim { color: var(--dim); font-size: 10.5px; }
.rep { border-collapse: collapse; font-size: 11px; min-width: 560px; }
.rep th { text-align: left; color: var(--dim); font-weight: 500; border-bottom: 1px solid var(--line);
          padding: 3px 8px; }
.rep td { padding: 2px 8px; border-bottom: 1px dashed #ffffff0a; font-variant-numeric: tabular-nums; }
.rep td.bad { color: var(--warn); }
.tree { display: flex; flex-direction: column; }
.treerow { display: flex; align-items: center; gap: 8px; font-size: 11.5px; padding: 3px 0; }
.treerow .cfn { color: var(--dim); }
.treerow button { margin-left: auto; }
.bad { color: var(--bad); }
</style>
