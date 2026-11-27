<script setup>
import { computed, ref, watch } from "vue";
import { S, ORG_PANELS, ARTS, circ, person, membersOf, delOrg, idle, feed, slotCandidates,
         createBlocked, startOrgTask, slotCap, slotArt, commonArts, orgLeader, orgLeadSlot,
         putPerson, pullPersons, pullPerson, putBest, toggleMobilized, select } from "../sim.js";

/* 指令面板：各组织专属运行操作所在地（结构各异），实际游戏为定制精美 UI，sim 只模拟基础功能 */
const sel = computed(() => S.sel && !S.selSlot && S.orgs[S.sel] ? S.orgs[S.sel] : null);
/* 槽详情：点卡片槽位后的详细指定（派入/换人/撤出、官职命令、机构与长官）——取代旧内联选框 */
const slotSel = computed(() => {
  if (!S.sel || !S.selSlot) return null;
  const o = S.orgs[S.sel];
  const slot = o?.slots?.[S.selSlot];
  return slot ? { org: o, fn: S.selSlot, slot } : null;
});
const POS_NAME = { must: "必须：至少一人该组织才能开工", semi: "半必须：需人运行，可移调顶岗", gain: "增益：无人也行，只是缺该功能" };
/* 人人都会的技能不显示（基线＝村民交集，sim.commonArts）——徽标只列差异 */
const common = computed(() => commonArts());
const extra = p => (p?.skills || []).filter(a => !common.value.includes(a));
const occ = computed(() => slotSel.value
  ? slotSel.value.slot.persons.map(pid => person(pid)).filter(Boolean) : []);
const reqArt = computed(() => slotSel.value ? slotArt(slotSel.value.org, slotSel.value.fn) : "");
/* 派工候选＝待业者；工序槽只列会该艺的（不会的人不塞进空转岗），无相关手艺者直接不出现在列表 */
const cands = computed(() => {
  const a = reqArt.value;
  return idle().filter(p => !a || p.skills.includes(a));
});
const slotFull = computed(() => !!(slotSel.value && slotSel.value.slot.def.homog
  && slotSel.value.slot.persons.length >= slotCap(slotSel.value.org, slotSel.value.slot)));
const instOrg = computed(() => slotSel.value?.slot.institution
  ? S.orgs[slotSel.value.slot.institution] || null : null);
const instLeader = computed(() => instOrg.value ? orgLeader(instOrg.value.id) : null);
const instLeadSlot = computed(() => instOrg.value ? orgLeadSlot(instOrg.value) : null);
/* 耕战一体：市政厅军事槽有人，或常备军军事槽在编（与页头动员按钮同口径） */
const milStaffed = computed(() => Object.values(S.orgs).some(o =>
  o.template === "常备军" ? o.slots["军事"].persons.length > 0 : false)
  || !!S.orgs.o01?.slots["军事"]?.persons.length);
/* 市政厅各职能槽在岗＝人员顶岗或机构入驻有在编（机构入驻即算在岗，裁决10） */
const hallDuty = fn => {
  const o = sel.value;
  if (!o || o.kind !== "hall") return false;
  const sl = o.slots[fn];
  return !!sl && (sl.persons.length > 0 ||
    (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0));
};
const engOrg = computed(() => Object.values(S.orgs).find(o => o.template === "工程队") || null);
const sciOrg = computed(() => Object.values(S.orgs).find(o => o.template === "科研院") || null);
/* 人事补员/调剂开关（S.personnel，与 tick ⑥′ 同源）：行政官的指挥项 */
const P = computed(() => S.personnel || { auto: "开", adjust: "开" });
function toggleP(key) {
  if (!S.personnel) S.personnel = { auto: "开", adjust: "开" };
  S.personnel[key] = S.personnel[key] === "关" ? "开" : "关";
  feed(key === "auto" ? `自动补员：${S.personnel[key]}` : `人事调剂：${S.personnel[key]}`,
       S.personnel[key] === "开" ? "good" : "warn");
}
/* 运输官·收货政策（S.intake 与仓库页同一状态） */
const INTAKE = ["原木", "铁矿", "农作物"];
function toggleIntake(r) {
  S.intake[r] = !S.intake[r];
  feed(`${r} 收货${S.intake[r] ? "开" : "关"}（与仓库页同源）`, S.intake[r] ? "good" : "warn");
}
/* 人员与槽位总览：每槽一行（人/机构/空槽），点行→槽详情派工 */
const slotRows = computed(() => sel.value ? Object.entries(sel.value.slots).map(([fn, sl]) => ({ fn, sl })) : []);
function slotChips(sl) {
  const m = new Map();
  for (const pid of sl.persons) { const n = person(pid)?.name || "?"; m.set(n, (m.get(n) || 0) + 1); }
  return [...m].map(([n, c]) => c > 1 ? `${n}×${c}` : n);
}
/* 本槽筹建候选（构筑树的选择题，裁决48 口径）：槽有人才可下达读条 */
const slotFound = computed(() => {
  const v = slotSel.value;
  if (!v || v.slot.institution) return null;
  const names = slotCandidates(v.fn).filter(nm => nm !== v.org.template);
  if (!names.length) return null;
  return { names, staffed: v.slot.persons.length > 0,
           task: S.orgTasks.find(t => t.c === v.org.id && t.fn === v.fn) };
});
function assign(pid) {
  const v = slotSel.value; if (!v) return;
  if (slotFull.value) { feed(`「${v.fn}」坑位已满`, "bad"); return; }
  putPerson(v.org.id, v.fn, pid);
}
/* 换人＝先清空本槽再派入（n:1 岗一人在位语义；工序槽要多班直接派入） */
function swapIn(pid) {
  const v = slotSel.value; if (!v) return;
  pullPersons(v.org.id, v.fn);
  putPerson(v.org.id, v.fn, pid);
}
const traineeId = computed({
  get: () => sel.value?.settings["受训组织"] || "",
  set: v => { if (sel.value) { sel.value.settings["受训组织"] = v;
    if (v) feed(`${sel.value.name} 接收 ${S.orgs[v].name} 整编制受训`, "good"); } },
});
const traineeOrg = computed(() => {
  const id = sel.value?.settings["受训组织"];
  return id && S.orgs[id] ? S.orgs[id] : null;
});
const panels = computed(() => sel.value ? (ORG_PANELS[sel.value.template] || []) : []);
/* 筹建任务行：本组织各槽的可构筑候选（槽有人=可下达；读条中=示进度） */
const foundRows = computed(() => {
  if (!sel.value) return [];
  const rows = [];
  for (const [fn, sl] of Object.entries(sel.value.slots)) {
    const cands = slotCandidates(fn).filter(nm => nm !== sel.value.template);
    if (sl.institution || !cands.length) continue;
    rows.push({ fn, cands, staffed: sl.persons.length > 0, task: S.orgTasks.find(t => t.c === sel.value.id && t.fn === fn) });
  }
  return rows;
});
/* 库存目标档位随仓库座数放大（基数 20/40/80/160 × 座数，仍取整十）——大库容下档位不再形同虚设；
   档值是绝对数：旧档存的「满40」在任何座数下含义不变 */
function choicesOf(org, opt) {
  if (opt.key !== "库存目标") return opt.choices;
  const k = S.buildings["仓库"]?.length || 1;
  return [["不限", opt.choices[0][1]],
    ...[20, 40, 80, 160].map(n => [`满${n * k}`,
      `产物库存≥${n * k} 歇线——满仓歇工、低于自动复工（军需式按需生产）`])];
}
function choose(org, opt, choice) { org.settings[opt.key] = choice; }
/* 选项可带实物前提 { need: 资源名 }：库中无此物则禁用——载具等耐用品的物理在场门槛 */
const lacks = c => c[2]?.need && S.res[c[2].need] < 1;
const curDesc = (org, opt) => choicesOf(org, opt).find(c => c[0] === org.settings[opt.key])?.[1] || "";
/* 训练目标（17 §二 落到个体）：属性+1 或 全员习得技能；目标技能教官须会 */
const ATTRS = [["str", "力量"], ["int", "智力"], ["agi", "敏捷"], ["cft", "灵巧"], ["cmd", "组织"]];
const goal = computed({
  get: () => sel.value?.settings["训练目标"] || "属性·cft",
  set: v => { if (sel.value) { sel.value.settings["训练目标"] = v; sel.value.trainProg = 0; feed(`${sel.value.name} 改训练目标：${v.replace("属性·", "").replace("技能·", "")}（进度重置）`, "warn"); } },
});
const goalOk = computed(() => {
  const g = goal.value;
  if (!g.startsWith("技能·")) return true;
  const camp = sel.value;
  return (camp?.slots["教官"].persons || []).some(pid => S.people.find(p => p.id === pid)?.skills.includes(g.slice(3)));
});
/* 待业名册（右侧栏空态）：一眼看清谁会什么——派工/构筑的前提情报 */
const roster = computed(() => idle().slice(0, 12));
const attrStr = p => ATTRS.map(([k, n]) => n + p.attr[k]).join(" ");
/* 解散两步确认（同 OrgCols askDel）：首点布防 2.5s，再点执行 */
const armed = ref("");
let armTimer = null;
function askDisband() {
  if (!sel.value) return;
  if (armed.value) { clearTimeout(armTimer); armed.value = ""; delOrg(sel.value.id); return; }
  armed.value = sel.value.id;
  clearTimeout(armTimer);
  armTimer = setTimeout(() => armed.value = "", 2500);
}
watch(sel, () => armed.value = "");
</script>

<template>
  <div id="orgpanel">
    <!-- 槽详情（点卡片槽位）：右侧主面板做详细指定——不在槽下弹选框 -->
    <template v-if="slotSel">
      <div class="phead">
        {{ slotSel.org.name }}<span class="tier">{{ slotSel.fn }}槽</span>
        <span class="sub">{{ POS_NAME[slotSel.slot.def.pos] || "常规岗" }}</span>
      </div>
      <div class="pnote">
        {{ slotSel.slot.def.role || "" }}
        <template v-if="slotSel.slot.def.lead">｜★主管岗：在编者兼任本组织主管（自己也干活）</template>
      </div>
      <!-- 动员令：市政厅军事槽＝L1 直接指挥，不需要先建常备军（耕战一体） -->
      <div v-if="slotSel.org.kind === 'hall' && slotSel.fn === '军事'" class="opt">
        <div class="optkey">动员令（耕战一体：平时生产、战时皆兵）</div>
        <button :class="{ on: S.mobilized }" :disabled="!milStaffed"
                :title="milStaffed ? '战备＝全体产率减半' : '动员官在编才能动员（市政厅军事槽或常备军军事槽）'"
                @click="toggleMobilized()">{{ S.mobilized ? "解除动员" : "动员" }}</button>
        <div class="optdesc">{{ S.mobilized ? "战备中——全体产率减半；解除即回生产"
          : "动员官在编即可下达；没有军事组织也能动员（常备军是后来的事）" }}</div>
      </div>
      <!-- 机构入驻：显示组织本体与其长官（长官＝本组织在上级槽位中的代表，桥接两级） -->
      <div v-if="instOrg" class="opt">
        <div class="optkey">机构入驻：{{ instOrg.name }}（在编 {{ membersOf(instOrg) }}）</div>
        <div class="optdesc">
          组织长官：{{ instLeader ? instLeader.name
            : (instLeadSlot?.institution ? "由 " + (S.orgs[instLeadSlot.institution]?.name || "下级机构") + " 顶替" : "岗空缺")
          }}——本组织在上级槽位中的代表（桥梁）
          <span v-if="instLeader" class="badges">
            <span v-for="a in extra(instLeader)" :key="a" class="badge">{{ a }}</span>
          </span>
        </div>
        <button @click="select(instOrg.id)">打开组织面板</button>
      </div>
      <!-- 顶岗者：本槽在编者档案（属性＋差异技能徽标） -->
      <div class="opt" v-if="occ.length">
        <div class="optkey">本槽在编（{{ occ.length }}{{ slotSel.slot.def.homog ? " / " + slotCap(slotSel.org, slotSel.slot) : "" }}）</div>
        <div v-for="p in occ" :key="p.id" class="occ" :title="attrStr(p)">
          <b>{{ p.name }}</b>
          <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
          <span class="cattr">{{ attrStr(p) }}</span>
          <button class="sw" title="撤出此人（单独撤，不动同槽其他人）"
                  @click="pullPerson(slotSel.org.id, slotSel.fn, p.id)">撤</button>
        </div>
        <button @click="pullPersons(slotSel.org.id, slotSel.fn)">撤出全部</button>
      </div>
      <!-- 派工候选：详细指定（小徽标只列差异技能；工序槽按所需手艺过滤） -->
      <div class="opt" v-if="!instOrg">
        <div class="optkey">派工候选{{ reqArt ? "（本槽需「" + reqArt + "」——不会者不列）" : "" }}</div>
        <button :disabled="slotFull || !idle().length" @click="putBest(slotSel.org.id, slotSel.fn)">自动最合适</button>
        <div class="cands" v-if="cands.length">
          <div v-for="p in cands" :key="p.id" class="cand" :title="attrStr(p)" @click="assign(p.id)">
            <span class="cname">{{ p.name }}</span>
            <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
            <span class="go">派入</span>
            <button v-if="occ.length && !slotFull" class="sw" title="清空本槽并派入此人"
                    @click.stop="swapIn(p.id)">换</button>
          </div>
        </div>
        <div v-else class="optdesc">{{ reqArt ? `待业中无人会「${reqArt}」——练人或等对口移民`
          : "无待业者" }}</div>
      </div>
      <!-- 本槽筹建（构筑树的选择题）：槽内先有人才可下达 -->
      <div v-if="slotFound" class="opt">
        <div class="optkey">本槽可筹建</div>
        <template v-if="slotFound.task">
          <div class="trow"><span class="tprog">筹建{{ slotFound.task.name }} {{ Math.floor(100 * slotFound.task.prog / slotFound.task.need) }}%</span></div>
        </template>
        <template v-else>
          <div class="trow">
            <button v-for="nm in slotFound.names" :key="nm" :disabled="!slotFound.staffed || !!createBlocked(nm)"
                    :title="createBlocked(nm) || (slotFound.staffed ? nm + '——读条 3 时建成，经办人转任主管' : '槽内先放人')"
                    @click="startOrgTask(slotSel.org.id, slotSel.fn, nm)">＋{{ nm }}</button>
            <span v-if="!slotFound.staffed" class="ohint">槽内先放人</span>
          </div>
        </template>
      </div>
    </template>
    <template v-else-if="sel">
      <div class="phead">
        {{ sel.name }}<span class="tier">L{{ sel.tier }}</span>
        <span class="sub">在编 {{ membersOf(sel) }}{{ sel.bldg ? " · 驻" + sel.bldg.b + circ(sel.bldg.idx) : (sel.bldgType ? " · 缺" + sel.bldgType : "") }}</span>
      </div>
      <div class="pnote">指令面板——各组织专属（结构各异），此处模拟基础功能</div>
      <!-- 人员与槽位：每槽一行，点行开槽详情派工/下指令——组织面板即指挥台 -->
      <div class="opt">
        <div class="optkey">人员与槽位（点行派工/换人/撤出）</div>
        <div class="slotrows">
          <div v-for="row in slotRows" :key="row.fn" class="slrow2" @click="select(sel.id, row.fn)">
            <span class="sfn2" :class="'p-' + (row.sl.def.pos || 'run')">{{ row.sl.def.lead ? "★" : "" }}{{ row.fn }}</span>
            <span class="schips">
              <span v-for="c in slotChips(row.sl)" :key="c" class="chip mini">{{ c }}</span>
              <span v-if="row.sl.institution" class="chip mini orgchip">{{ S.orgs[row.sl.institution]?.name || "?" }}</span>
              <span v-if="!row.sl.persons.length && !row.sl.institution" class="chip mini empty">空槽</span>
            </span>
            <span class="sgo">指挥›</span>
          </div>
        </div>
      </div>
      <!-- 市政厅＝L1 指挥台（裁决57/58）：指令挂在在岗的人/机构上——不先建组织也能下令 -->
      <div class="opt" v-if="hallDuty('军事')">
        <div class="optkey">军事 · 动员官</div>
        <div class="optbtns">
          <button :class="{ on: S.mobilized }" :disabled="!milStaffed"
                  :title="milStaffed ? '战备＝全体产率减半' : '动员官在编才能动员'"
                  @click="toggleMobilized()">{{ S.mobilized ? "解除动员" : "动员" }}</button>
        </div>
        <div class="optdesc">耕战一体：平时生产、战时皆兵——战备期全体产率减半；常备军成立前也照样能动员</div>
      </div>
      <div class="opt" v-if="hallDuty('行政') || sel.template === '人事局'">
        <div class="optkey">行政 · 人事</div>
        <div class="optbtns">
          <button :class="{ on: P.auto !== '关' }" @click="toggleP('auto')">自动补员 · {{ P.auto }}</button>
          <button :class="{ on: P.adjust !== '关' }" @click="toggleP('adjust')">人事调剂 · {{ P.adjust }}</button>
        </div>
        <div class="optdesc">行政槽在编＝基础补员一岗；人事局在编补得更勤（在编越多越勤）。关掉＝完全手动派工</div>
      </div>
      <div class="opt" v-if="hallDuty('生产')">
        <div class="optkey">生产 · 建造</div>
        <div class="optbtns" v-if="engOrg">
          <button v-for="c in ((ORG_PANELS['工程队'] || [])[0]?.choices || [])" :key="c[0]"
                  :class="{ on: engOrg.settings['自动扩建'] === c[0] }"
                  @click="choose(engOrg, ORG_PANELS['工程队'][0], c[0])">自动扩建 · {{ c[0] }}</button>
        </div>
        <div class="optdesc">{{ engOrg ? "工程队自动扩建（与工程队面板同源）：仓库近满自动排队新仓"
          : "构筑工程队后可在此设自动扩建；三线产能靠采集/制造中心下辖的队坊" }}</div>
      </div>
      <div class="opt" v-if="hallDuty('运输')">
        <div class="optkey">运输 · 收货政策</div>
        <div class="optbtns">
          <button v-for="r in INTAKE" :key="r" :class="{ on: S.intake[r] }" @click="toggleIntake(r)">{{ r }}{{ S.intake[r] ? "·收货" : "·停收" }}</button>
        </div>
        <div class="optdesc">仓库收货开关（与仓库页同一状态）：产出先堆产地，开的线才回运——某类满仓不堵别的</div>
      </div>
      <div class="opt" v-if="hallDuty('教育')">
        <div class="optkey">教育 · 研究</div>
        <div class="optbtns" v-if="sciOrg">
          <button v-for="c in ((ORG_PANELS['科研院'] || [])[0]?.choices || [])" :key="c[0]"
                  :class="{ on: sciOrg.settings['选题'] === c[0] }"
                  @click="choose(sciOrg, ORG_PANELS['科研院'][0], c[0])">选题 · {{ c[0] }}</button>
        </div>
        <div class="optdesc">{{ sciOrg ? "科研院选题（与科研院面板同源）" : "构筑科研院后可在此设选题方向" }}</div>
      </div>
      <div class="opt" v-if="hallDuty('情报')">
        <div class="optkey">情报 · 总览</div>
        <div class="optdesc">情报链在岗——一站式总览按情报速度更新（文书要真的运回市政厅）；停更即陈旧</div>
      </div>
      <!-- 筹建任务（裁决48）：命令槽内在编者读条建组织（完成转任主管，裁决47）；门槛＝槽内先有人 -->
      <div v-if="foundRows.length" class="opt">
        <div class="optkey">筹建任务（槽内在编者读条 3 时成编制）</div>
        <div v-for="row in foundRows" :key="row.fn" class="trow">
          <span class="tf">{{ row.fn }}：</span>
          <template v-if="row.task">
            <span class="tprog">筹建{{ row.task.name }} {{ Math.floor(100 * row.task.prog / row.task.need) }}%</span>
          </template>
          <template v-else>
            <button v-for="nm in row.cands" :key="nm"
                    :disabled="!row.staffed || !!createBlocked(nm)"
                    :title="(createBlocked(nm) || (row.staffed ? nm + '——读条 3 时建成，经办人转任主管' : '槽内先放人（点击槽自动派最合适的待业者）'))"
                    @click="startOrgTask(sel.id, row.fn, nm)">＋{{ nm }}</button>
            <span v-if="!row.staffed" class="ohint">槽内先放人</span>
          </template>
        </div>
      </div>
      <!-- 训练营：受训组织选择与训练进度（04 §三 组织对组织） -->
      <div v-if="sel.template === '训练营'" class="opt">
        <div class="optkey">受训组织（整只编制开过来受训）</div>
        <select v-model="traineeId">
          <option value="">选择编制组织…</option>
          <option v-for="x in S.order.filter(y => y !== sel.id && S.orgs[y] && S.orgs[y].kind !== 'hall' && S.orgs[y].template !== '训练营')"
                  :key="x" :value="x">{{ S.orgs[x].name }}（在编 {{ membersOf(S.orgs[x]) }}）</option>
        </select>
        <div class="optdesc">
          教官 {{ sel.slots["教官"].persons.length }} 人在编 · 速率 {{ 4 * sel.slots["教官"].persons.length }} 点/时
          （100 点一结业；无教官停摆进度不丢）
        </div>
        <div class="optkey">训练目标（结业落到每名在编身上）</div>
        <select v-model="goal">
          <optgroup label="属性 +1（钳 0~10）">
            <option v-for="[k, n] of ATTRS" :key="k" :value="'属性·' + k">{{ n }} +1</option>
          </optgroup>
          <optgroup label="技能（全员习得；教官须会）">
            <option v-for="a of ARTS" :key="a" :value="'技能·' + a">{{ a }}</option>
          </optgroup>
        </select>
        <div class="optdesc" :class="{ bad: !goalOk }">
          {{ goalOk ? "目标可行" : "教官无人会该技能——不会的教不了，先换教官或改目标" }}
        </div>
        <template v-if="traineeOrg">
          <div class="trainrow">
            <span>{{ traineeOrg.name }} · 训练{{ ["Ⅰ","Ⅱ","Ⅲ","Ⅳ","Ⅴ","Ⅵ","Ⅶ","Ⅷ"][traineeOrg.trainLv - 1] || "—" }}</span>
            <div class="bar"><i :style="{ width: traineeOrg.trainProg + '%' }"></i></div>
            <span class="dim">{{ Math.floor(traineeOrg.trainProg) }}%</span>
          </div>
        </template>
      </div>
      <!-- 受训等级呈报（任何有等级的组织都显示） -->
      <div v-if="sel.trainLv" class="optdesc">受训等级：训练{{ ["Ⅰ","Ⅱ","Ⅲ","Ⅳ","Ⅴ","Ⅵ","Ⅶ","Ⅷ"][sel.trainLv - 1] }}（继续受训在训练营面板发起）</div>
      <div v-for="opt in panels" :key="opt.key" class="opt">
        <div class="optkey">{{ opt.key }}</div>
        <div class="optbtns">
          <button v-for="c in choicesOf(sel, opt)" :key="c[0]"
                  :class="{ on: sel.settings[opt.key] === c[0] }"
                  :disabled="lacks(c)"
                  :title="c[1] + (lacks(c) ? '｜库中无' + c[2].need + '，先让木器坊出一辆' : '')"
                  @click="choose(sel, opt, c[0])">{{ c[0] }}</button>
        </div>
        <div class="optdesc">{{ curDesc(sel, opt) }}</div>
      </div>
      <div v-if="!panels.length" class="pnote dim">本组织暂无专属运行指令（随机制补）——人员与槽位照常可指挥</div>
      <button v-if="sel.kind !== 'hall'" class="warn dis" @click="askDisband()">{{ armed === sel.id ? "再点一次——确认解散" : "解散组织（人员回待业）" }}</button>
    </template>
    <div v-else class="roster">
      <div class="pnote">点组织卡片头部打开它的指令面板；点槽位在右侧详细派工。下面是待业名册——人人都会的技能不列，只亮差异</div>
      <div v-for="p in roster" :key="p.id" class="rrow" :title="attrStr(p) + (extra(p).length ? '｜会 ' + extra(p).join('、') : '｜无差异技艺') + '｜已闲置 ' + Math.floor(p.idleT || 0) + ' 时（村民闲置满 72 时离乡）'">
        <div class="rline1"><b>{{ p.name }}</b><span class="rattr">{{ attrStr(p) }}</span>
          <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
        </div>
      </div>
      <div v-if="!roster.length" class="pnote dim">无待业者</div>
      <div v-if="idle().length > roster.length" class="pnote dim">…另有 {{ idle().length - roster.length }} 人</div>
    </div>
  </div>
</template>

<style scoped>
#orgpanel { flex: none; max-height: 46%; overflow-y: auto; border-bottom: 1px solid var(--line);
            padding: 8px 10px; }
.phead { font-weight: 700; font-size: 13px; display: flex; align-items: baseline; gap: 6px; }
.phead .tier { color: var(--dim); font-size: 10.5px; font-weight: 400; }
.phead .sub { color: var(--dim); font-size: 10.5px; font-weight: 400; margin-left: auto; }
.pnote { color: var(--dim); font-size: 10.5px; margin: 4px 0 6px; }
.pnote.dim { color: var(--faint); margin: 8px 0; }
.opt { margin: 7px 0; }
.optkey { font-size: 11.5px; color: var(--fg); font-weight: 600; margin-bottom: 3px; }
.optbtns { display: flex; gap: 4px; flex-wrap: wrap; }
.optbtns button { font-size: 11px; padding: 2px 9px; }
.optbtns button.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.optdesc { color: var(--dim); font-size: 10.5px; margin-top: 3px; }
.opt select { max-width: 150px; font-size: 11px; }
.trainrow { display: flex; align-items: center; gap: 6px; margin-top: 5px; font-size: 11.5px; }
.trainrow .bar { flex: 1; }
.dim { color: var(--dim); font-size: 10.5px; font-variant-numeric: tabular-nums; }
.optdesc.bad { color: var(--bad); }
.roster .rrow { padding: 4px 0 3px; font-size: 11px; border-bottom: 1px dashed var(--line); }
.roster .rline1 { display: flex; align-items: center; gap: 6px; }
.roster .rrow b { flex: none; }
.roster .rattr { color: var(--faint); font-size: 10px; font-variant-numeric: tabular-nums; }
/* 技能小徽标：差异技能才出徽标（人人都会的基线已滤掉，见 sim.commonArts） */
.badges { display: inline-flex; gap: 3px; flex-wrap: wrap; align-items: center; }
.badge { font-size: 9.5px; line-height: 15px; padding: 0 5px; border-radius: 8px;
         border: 1px solid var(--line2); color: var(--flow); white-space: nowrap; }
/* 槽详情：顶岗者与派工候选 */
.occ { display: flex; align-items: center; gap: 6px; font-size: 11.5px; padding: 2px 0; }
.occ .cattr { color: var(--faint); font-size: 10px; font-variant-numeric: tabular-nums; margin-left: auto; }
.occ .sw { padding: 0 6px; font-size: 10px; }
/* 人员与槽位总览：点行进槽详情（组织面板即指挥台） */
.slotrows { display: flex; flex-direction: column; gap: 2px; margin-top: 3px; }
.slrow2 { display: flex; align-items: center; gap: 6px; padding: 2px 5px; border-radius: 5px;
          font-size: 11px; cursor: pointer; }
.slrow2:hover { background: #ffffff0d; }
.sfn2 { flex: none; border-radius: 5px; padding: 1px 7px; font-size: 10.5px; }
.sfn2.p-must { background: #59323f; color: #f0c0cd; }
.sfn2.p-semi { background: #595032; color: #f0e2bc; }
.sfn2.p-gain { background: #1f5c3e; color: #b8ecd0; }
.schips { display: inline-flex; gap: 3px; flex-wrap: wrap; min-width: 0; overflow: hidden; }
.chip.mini { font-size: 10px; padding: 0 6px; border-radius: 8px; line-height: 15px; }
.sgo { margin-left: auto; color: var(--acc); font-size: 10.5px; opacity: .75; flex: none; }
.cands { max-height: 210px; overflow-y: auto; margin-top: 4px; border: 1px solid var(--line);
         border-radius: 6px; padding: 2px; }
.cand { display: flex; align-items: center; gap: 6px; padding: 3px 6px; border-radius: 5px;
        cursor: pointer; font-size: 11.5px; }
.cand:hover { background: #ffffff0d; }
.cand .cname { font-weight: 600; }
.cand .cattr { color: var(--faint); font-size: 10px; margin-left: auto; }
.cand .go { color: var(--acc); font-size: 10.5px; opacity: .75; }
.cand .sw { padding: 0 6px; font-size: 10px; }
.dis { width: 100%; margin-top: 8px; }
.trow { display: flex; align-items: center; gap: 5px; flex-wrap: wrap; margin: 3px 0; }
.trow .tf { font-size: 11px; color: var(--dim); min-width: 52px; }
.trow .tprog { font-size: 11px; color: var(--acc); font-variant-numeric: tabular-nums; }
.trow .ohint { font-size: 10px; color: var(--faint); }
</style>
