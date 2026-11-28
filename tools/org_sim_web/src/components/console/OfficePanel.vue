<script setup>
import { computed } from "vue";
import { S, RES_CATS, staffed, orgMods, lineStats, hostParent, select, slotCap, orgEquip,
         idle, housingCap, intelInterval, refreshIntel, inviteImmigrant,
         catTotal, capOfCat, capTotal, resTotal } from "../../sim.js";

/* 所务组织业务面板（林务所/矿务所/农务所/库务所/人事局/情报局）：
   按 org.template 分模板渲染。只放该所的职能数字、岗位效果与运行按钮；
   人事（谁在哪个槽）与组织结构操作留在组织卡。 */
const props = defineProps({ org: { type: Object, required: true } });

const fmt = v => { const n = Number(v) || 0; return n >= 100 ? n.toFixed(0) : n.toFixed(1); };
const pct = (a, b) => Math.max(0, Math.min(100, b > 0 ? a / b * 100 : 0));

/* 模板→版式与一句话职能（标题只占一行小字） */
const LINE_OF = {
  林务所: { terrain: "树林", line: "伐木队", info: "木材信息" },
  矿务所: { terrain: "矿洞", line: "采矿队", info: "矿石信息" },
  农务所: { terrain: "耕地", line: "农垦队", info: "农情信息" },
};
const FUNC = {
  林务所: "巡看林场路况、护林防火、记木材台账——加成服务整片树林产地",
  矿务所: "巡看矿场坑道、排水清淤、记矿石台账——加成服务整片矿洞产地",
  农务所: "巡看田场田埂、堆肥养地、记农情台账——加成服务整片耕地",
  库务所: "出入库过秤记账、盘点守仓——管全城仓库容量与仓耗",
  人事局: "补员、调剂、招揽移民——把待业者送进缺员岗",
  情报局: "汇总各线呈递、生成一站式总览——人越多总览更新越快",
};
const kind = computed(() => {
  const t = props.org.template;
  if (LINE_OF[t]) return "line";
  return { 库务所: "store", 人事局: "hr", 情报局: "intel" }[t] || "misc";
});
const funcText = computed(() => FUNC[props.org.template] || "组织业务面板");

/* 岗位行（六种所务通用）：效果优先 orgMods（与 advance 乘区同源），找不到用 def.role；
   空岗/锁态给原因，不冒充生效。锁态判据与组织卡 isLocked 一致（软装前提）。
   同名多槽（人事局·考绩×2）按 def.fn 聚合成一行——面板报职责态，不是槽位键。 */
const mods = computed(() => orgMods(props.org));
const slotRows = computed(() => {
  const rows = new Map();
  for (const [fn, sl] of Object.entries(props.org.slots)) {
    const key = sl.def.fn;
    let r = rows.get(key);
    if (!r) {
      r = { fn: key, sl, n: 0, cap: 0, on: false, active: false, effect: "",
            lock: !!(sl.def.req && !orgEquip(props.org, sl.def.req.item)) };
      rows.set(key, r);
    }
    r.n += sl.persons.length;
    r.cap += slotCap(props.org, sl);
    r.on = r.on || staffed(props.org, fn);
  }
  for (const r of rows.values()) {
    const hits = mods.value.filter(m => m.fn === r.fn);
    r.effect = hits.length ? hits.map(m => m.text).join("；") : (r.sl.def.role || "");
    r.active = r.on && (hits.length ? hits.some(m => m.on) : true);
    r.lockText = r.sl.def.req
      ? `需 ${r.sl.def.req.b}${r.sl.def.req.item ? " 并装 " + r.sl.def.req.item : ""}` : "";
  }
  return [...rows.values()];
});

/* ── 林/矿/农所：对应采集线 KPI + 所属上级采集队 + 台账 ── */
const lineDef = computed(() => LINE_OF[props.org.template] || null);
const stat = computed(() => lineDef.value
  ? lineStats().find(r => r.terrain === lineDef.value.terrain) || null : null);
const product = computed(() => stat.value?.product || "");
const cap = computed(() => stat.value?.cap ?? Infinity);
const pilePct = computed(() => cap.value === Infinity ? 0 : pct(stat.value?.pile || 0, cap.value));
const pileCls = computed(() => pilePct.value >= 100 ? "full" : pilePct.value >= 80 ? "mid" : "");
/* 上级线：hostParent 给出所在采集队与入口槽；未入驻时按模板补出应挂位置 */
const parent = computed(() => hostParent(props.org));
const parentTxt = computed(() => parent.value
  ? `${parent.value.parent.name} · ${parent.value.fn}`
  : `未挂上级（应挂 ${lineDef.value?.line || ""}·${lineDef.value?.info || ""}）`);
const parentWhy = computed(() => parent.value
  ? `打开 ${parent.value.parent.name} 的业务面板`
  : `本所尚未入驻采集队信息槽——先在组织卡把本所放进${lineDef.value?.line || ""}·${lineDef.value?.info || ""}槽`);
function goParent() { if (parent.value) select(parent.value.parent.id); }
/* 台账：记档在编才可见（账要有记账的人） */
const ledgerVisible = computed(() => staffed(props.org, "记档"));
const ledgerVal = computed(() => {
  if (!ledgerVisible.value) return "";
  const v = S.ledger?.line?.[product.value];
  return fmt(v || 0);   // 记档在编但还没产出＝0
});

/* ── 库务所：全城库存/分类容量/收货政策/仓耗 ── */
const cats = computed(() => RES_CATS.map(([c, label]) => ({
  c, label, n: catTotal(c), cap: capOfCat(c),
})));
const totalPct = computed(() => pct(resTotal(), capTotal()));
const totalCls = computed(() => totalPct.value >= 100 ? "full" : totalPct.value >= 90 ? "mid" : "");
const INTAKE = ["原木", "铁矿", "农作物"];

/* ── 人事局：待业/在编/补员调剂/人事岗前提/招揽移民 ── */
const P = computed(() => S.personnel || { auto: "开", adjust: "开" });
function toggleP(key) {
  if (!S.personnel) S.personnel = { auto: "开", adjust: "开" };
  S.personnel[key] = S.personnel[key] === "关" ? "开" : "关";
}
const employed = computed(() => S.people.filter(p => p.org).length);
const room = computed(() => Math.max(0, housingCap() - S.people.length));
const grain = computed(() => S.res["农作物"] || 0);
const canInvite = computed(() => room.value > 0 && grain.value >= 10);
const inviteWhy = computed(() => {
  if (!room.value) return `无空床（居住位 ${housingCap()} / 人口 ${S.people.length}）——先建民居`;
  if (grain.value < 10) return `安家口粮不足（农作物 ${Math.floor(grain.value)}/10）——先开耕地收货或等农垦队产出`;
  return "空床 + 安家口粮 10 → 一名外来匠人（属性 3~9、匠艺概率高）";
});
/* 人事岗就绪＝槽在编且所驻办公楼装了档案柜（与 sim 补员硬前提同口径） */
const hrReady = computed(() => staffed(props.org, "人事") && orgEquip(props.org, "档案柜"));
const hrWhy = computed(() => {
  if (!staffed(props.org, "人事")) return "人事岗无人";
  if (!orgEquip(props.org, "档案柜")) return "所驻办公楼未装档案柜";
  return "";
});
const hrLine = computed(() => hrReady.value
  ? "人事岗在编且档案柜到位——补员生效"
  : `人事岗未就绪：${hrWhy.value}——补员不走`);

/* ── 情报局：更新周期/快照龄/汇总/采编 ── */
const interval = computed(() => intelInterval());
const snapAge = computed(() => S.snap ? Math.max(0, Math.floor(S.hours - S.snap.at)) : null);
const sumOn = computed(() => staffed(props.org, "汇总"));
const edN = computed(() => props.org.slots["采编"]?.persons.length || 0);
const edCap = computed(() => Object.values(props.org.slots)
  .filter(sl => sl.def.fn === "采编")
  .reduce((a, sl) => a + slotCap(props.org, sl), 0));
const intervalTxt = computed(() => interval.value === Infinity ? "停更" : interval.value + " 时");
const sumTitle = computed(() => sumOn.value
  ? "立即把当下实况抄成一份总览快照"
  : "汇总岗无人——总览更新没人办，先派汇总岗");
</script>

<template>
  <div class="panel">
    <!-- 标题一行小字 + 一句话职能 -->
    <div class="ohead">
      <b>{{ props.org.name }}</b>
      <span class="ofn">{{ funcText }}</span>
    </div>

    <!-- 林务所/矿务所/农务所：对应线 KPI + 所属上级采集队 -->
    <template v-if="kind === 'line'">
      <div class="kpis">
        <div class="kpi" title="该地形全线当前在编与乘区下的每时产出估算（与 advance 同源）">
          <span class="kt">产出</span>
          <b class="kv">{{ fmt(stat?.rate) }}<small> /时</small></b>
        </div>
        <div class="kpi" title="该地形全线在岗人数（所有采集该地形的队伍合计）">
          <span class="kt">线在岗</span>
          <b class="kv">{{ stat?.workers ?? 0 }}<small> 人</small></b>
        </div>
        <div class="kpi" :title="cap === Infinity
            ? '树林/耕地堆在主城侧空地——不设上限，采集不会因堆满停'
            : '矿洞＝卫星城：堆容 40+80×卫星仓＋支护/排水加容，满则停采'">
          <span class="kt">场地堆{{ lineDef?.terrain === "矿洞" ? "·卫星" : "" }}</span>
          <b class="kv">{{ fmt(stat?.pile) }}<small> {{ cap === Infinity ? "/ 无上限" : "/ " + cap }}</small></b>
          <div class="bar" v-if="cap !== Infinity"><i :class="pileCls" :style="{ width: pilePct + '%' }"></i></div>
        </div>
        <div class="kpi" :title="stat?.info ? '信息岗：' + stat.info : '堆量未过通报线'">
          <span class="kt">通报</span>
          <b class="kv" :class="{ bad: !stat?.notified }">{{ stat?.notified ? "开" : "停" }}</b>
          <small class="sub">{{ stat?.notified ? "全速搬运" : "搬运 " + S.knobs.uninfo + " 折" }}</small>
        </div>
      </div>
      <div class="parentrow">
        <span class="sk">所属上级线</span>
        <span class="pv">{{ parentTxt }}</span>
        <button class="mini" :disabled="!parent" :title="parentWhy" @click="goParent()">进入所属采集队中控台</button>
      </div>
    </template>

    <!-- 库务所：全城库存总占位/分类容量 + 收货政策（只读） -->
    <template v-else-if="kind === 'store'">
      <div class="kpis">
        <div class="kpi" title="全城库存总占位 / 分类容量合计">
          <span class="kt">总库存</span>
          <b class="kv">{{ fmt(resTotal()) }}<small> / {{ capTotal() }}</small></b>
          <div class="bar"><i :class="totalCls" :style="{ width: totalPct + '%' }"></i></div>
        </div>
        <div v-for="c in cats" :key="c.c" class="kpi"
             :title="c.label + '类容量＝收该类的仓库座数×单座容量（各类独立，满一类不堵别的）'">
          <span class="kt">{{ c.label }}</span>
          <b class="kv">{{ fmt(c.n) }}<small> / {{ c.cap }}</small></b>
          <div class="bar">
            <i :class="c.n >= c.cap ? 'full' : c.n >= c.cap * .9 ? 'mid' : ''"
               :style="{ width: pct(c.n, c.cap) + '%' }"></i>
          </div>
        </div>
      </div>
      <div class="chips">
        <span class="sk">收货政策</span>
        <span v-for="p in INTAKE" :key="p" class="ichip" :class="{ on: S.intake[p] }"
              title="在仓库页切换（本面板只读）">{{ p }} {{ S.intake[p] ? "收" : "停" }}</span>
      </div>
    </template>

    <!-- 人事局：待业/在编/空床/安家粮 + 补员调剂开关 + 人事岗就绪 -->
    <template v-else-if="kind === 'hr'">
      <div class="kpis">
        <div class="kpi" title="待业＝未挂组织且不在民兵名册">
          <span class="kt">待业</span>
          <b class="kv">{{ idle().length }}</b>
        </div>
        <div class="kpi" title="已挂组织的在编人数（全城各组织合计）">
          <span class="kt">在编</span>
          <b class="kv">{{ employed }}</b>
        </div>
        <div class="kpi" title="居住位－人口；有空床移民才来投">
          <span class="kt">空床</span>
          <b class="kv" :class="{ bad: !room }">{{ room }}</b>
        </div>
        <div class="kpi" title="招揽移民的安家口粮：农作物 10">
          <span class="kt">安家粮</span>
          <b class="kv" :class="{ bad: grain < 10 }">{{ Math.floor(grain) }}<small> / 10</small></b>
        </div>
      </div>
      <div class="ctlbar">
        <span class="sk">补员</span>
        <button class="mini" :class="{ on: P.auto !== '关' }"
                title="开：待业者自动补进缺员的必须岗（需人事岗在编+档案柜）；关：不自动补员"
                @click="toggleP('auto')">{{ P.auto !== "关" ? "开" : "关" }}</button>
        <span class="sk">调剂</span>
        <button class="mini" :class="{ on: P.adjust !== '关' }"
                title="开：无待业者时从多人非必须岗匀一人补缺；关：不调剂"
                @click="toggleP('adjust')">{{ P.adjust !== "关" ? "开" : "关" }}</button>
        <span class="sep"></span>
        <button class="mini" :disabled="!canInvite" :title="inviteWhy"
                @click="inviteImmigrant()">招揽移民（粮 10）</button>
      </div>
      <div class="hrstate" :class="{ bad: !hrReady }">
        <i class="led" :class="{ on: hrReady }"></i>
        <span>{{ hrLine }}</span>
      </div>
    </template>

    <!-- 情报局：更新周期/快照龄/汇总/采编 + 立即汇总 -->
    <template v-else-if="kind === 'intel'">
      <div class="kpis">
        <div class="kpi" title="基础 12 时，每名采编在编 -3 时（下限 1 时）；汇总在编才有更新">
          <span class="kt">更新周期</span>
          <b class="kv" :class="{ bad: interval === Infinity }">{{ intervalTxt }}</b>
        </div>
        <div class="kpi" title="距上一份一站式总览快照的时数（S.snap）">
          <span class="kt">快照龄</span>
          <b class="kv">{{ snapAge === null ? "无快照" : snapAge + " 时" }}</b>
        </div>
        <div class="kpi" title="汇总在编才生成总览；无人汇总＝停更">
          <span class="kt">汇总</span>
          <b class="kv" :class="{ bad: !sumOn }">{{ sumOn ? "在" : "缺" }}</b>
        </div>
        <div class="kpi" title="每名采编在编缩短总览周期 3 时">
          <span class="kt">采编</span>
          <b class="kv">{{ edN }}<small> / {{ edCap }}</small></b>
        </div>
      </div>
      <div class="ctlbar">
        <button class="mini" :disabled="!sumOn" :title="sumTitle" @click="refreshIntel()">立即汇总</button>
        <span class="hint">汇总在编才有总览更新；采编每人 -3 时（下限 1 时）。</span>
      </div>
    </template>

    <!-- 岗位行：槽名（位置标签色）＋在岗/坑位＋效果＋状态 -->
    <div class="slotlist">
      <div v-for="r in slotRows" :key="r.fn" class="srow"
           :class="{ off: !r.on, lock: r.lock }"
           :title="r.lock ? '未生效——' + r.lockText : (r.sl.def.role || '')">
        <i class="led" :class="r.lock ? 'lock' : r.active ? 'on' : ''"></i>
        <span class="fn" :class="'p-' + (r.sl.def.pos || 'gain')">{{ r.fn }}</span>
        <span class="cnt">{{ r.n }}/{{ r.cap }}</span>
        <span v-if="!r.on" class="eff dim">{{ r.lock ? "未生效——" + r.lockText : "该岗无人——效果未生效" }}</span>
        <span v-else class="eff" :class="{ dim: !r.active }" :title="r.effect">{{ r.effect }}</span>
        <span v-if="r.on" class="sst" :class="{ warn: !r.active }">{{ r.active ? "生效" : "未生效" }}</span>
      </div>
    </div>

    <!-- 各模板尾部：台账/仓耗/说明 -->
    <template v-if="kind === 'line'">
      <div class="ledger" :title="ledgerVisible
          ? '累计产出由本所记档岗记录'
          : '台账要有记账的人——记档岗在编后才可见'">
        <span class="lk">台账 · 累计{{ product }}</span>
        <b v-if="ledgerVisible">{{ ledgerVal }}</b>
        <span v-else class="dim">记档无人——累计产量不可见</span>
      </div>
      <div class="foot">巡看/护林/积肥等所务加成按整片地形生效——服务所有采集该地形的队伍，不只某一队。</div>
    </template>
    <template v-else-if="kind === 'store'">
      <div class="decay">
        <span class="sk">仓耗</span>
        <span>农作物/药水 0.2%/时、木炭 0.1%/时；守仓在编 ×0.25，炭棚再 ×0.5。</span>
      </div>
      <div class="foot">去仓库页切换收货与查看分类明细（本面板不跳转）。</div>
    </template>
    <template v-else-if="kind === 'hr'">
      <div class="foot">补员把待业者补进缺员的必须岗；调剂在无闲人时从多人非必须岗匀一人。招揽移民需空床与安家口粮 10。</div>
    </template>
    <template v-else-if="kind === 'intel'">
      <div class="foot">去总览页查看快照——本面板只负责更新，不跳转页面。</div>
    </template>
    <template v-else>
      <div class="foot">本模板暂无专属所务面板——岗位在编状态见组织卡。</div>
    </template>
  </div>
</template>

<style scoped>
/* 扁平暗色：标题一行小字、KPI/岗位/说明平铺；位置标签沿用必须/半必须/增益语义 */
.panel { display: flex; flex-direction: column; gap: 6px; padding: 10px 12px;
         min-width: 520px; max-width: 860px; }
.ohead { display: flex; align-items: baseline; gap: 8px; min-width: 0; white-space: nowrap; }
.ohead b { font-size: 12px; flex: none; }
.ohead .ofn { color: var(--dim); font-size: 10px; min-width: 0;
              overflow: hidden; text-overflow: ellipsis; }
.kpis { display: flex; gap: 6px; flex-wrap: wrap; }
.kpi { flex: 1 1 0; min-width: 96px; background: #1d2331; border: 1px solid var(--line);
       border-radius: 8px; padding: 5px 8px 6px; font-size: 10.5px; }
.kt { display: block; color: var(--dim); font-size: 10px; line-height: 1.3; }
.kv { display: block; font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums;
      line-height: 1.35; }
.kv small { font-size: 10px; font-weight: 400; color: var(--dim); }
.kv.bad { color: var(--bad); }
.kpi .sub { display: block; color: var(--faint); font-size: 9px; line-height: 1.3; }
.bar { height: 6px; margin-top: 3px; background: #12161e; border: 1px solid var(--line);
       border-radius: 3px; overflow: hidden; }
.bar i { display: block; height: 100%; background: var(--acc); }
.bar i.mid { background: var(--warn); }
.bar i.full { background: var(--bad); }
/* 上级线行 */
.parentrow { display: flex; align-items: center; gap: 7px; background: #1d2331;
             border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; font-size: 10.5px; }
.parentrow .sk { color: var(--dim); font-size: 9.5px; flex: none; }
.parentrow .pv { flex: 1 1 auto; min-width: 0; overflow: hidden; text-overflow: ellipsis;
                 white-space: nowrap; }
.parentrow .mini { flex: none; }
/* 收货政策只读芯片 */
.chips { display: flex; align-items: center; gap: 5px; flex-wrap: wrap; font-size: 10px; }
.ichip { border: 1px solid var(--line2); border-radius: 9px; padding: 0 7px; line-height: 18px;
         color: var(--faint); }
.ichip.on { color: #b8ecd0; border-color: #2f5a45; }
/* 控件行 */
.ctlbar { display: flex; align-items: center; gap: 4px; flex-wrap: wrap; }
.ctlbar .sk { color: var(--dim); font-size: 9.5px; margin-right: 1px; }
.ctlbar .sep { width: 1px; height: 14px; background: var(--line2); margin: 0 5px; }
.ctlbar .hint { color: var(--faint); font-size: 9.5px; }
.mini { height: 20px; padding: 0 8px; font-size: 10px; border-radius: 5px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.mini:disabled { opacity: .4; }
/* 人事岗就绪行 */
.hrstate { display: flex; align-items: center; gap: 6px; font-size: 10px; color: var(--dim); }
.hrstate.bad { color: var(--warn); }
/* 岗位行 */
.slotlist { display: flex; flex-direction: column; gap: 3px; }
.srow { display: flex; align-items: center; gap: 7px; background: #1d2331;
        border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; font-size: 10.5px; }
.srow.off { opacity: .62; }
.led { width: 6px; height: 6px; border-radius: 50%; flex: none; background: #39424f; }
.led.on { background: #7fd8a8; }
.led.lock { background: var(--warn); }
.fn { flex: none; border-radius: 5px; padding: 0 6px; font-size: 10px; line-height: 16px; }
.fn.p-must { background: #59323f; color: #f0c0cd; }
.fn.p-semi { background: #595032; color: #f0e2bc; }
.fn.p-gain { background: #1f5c3e; color: #b8ecd0; }
.cnt { flex: none; color: var(--dim); font-variant-numeric: tabular-nums; }
.eff { flex: 1 1 auto; min-width: 0; color: var(--dim); white-space: nowrap;
       overflow: hidden; text-overflow: ellipsis; }
.sst { flex: none; margin-left: auto; color: #7fd8a8; font-size: 9.5px; }
.sst.warn, .dim { color: var(--faint); }
.sst.warn { color: var(--warn); }
/* 台账/仓耗/脚注 */
.ledger { display: flex; align-items: baseline; gap: 8px; font-size: 10.5px; }
.lk { color: var(--dim); font-size: 10px; }
.ledger b { font-variant-numeric: tabular-nums; }
.decay { display: flex; align-items: baseline; gap: 8px; font-size: 10px; color: var(--dim);
         line-height: 1.45; }
.decay .sk { color: var(--dim); font-size: 9.5px; flex: none; }
.foot { color: var(--faint); font-size: 9.5px; line-height: 1.45; }
</style>
