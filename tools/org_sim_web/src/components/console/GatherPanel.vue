<script setup>
import { computed } from "vue";
import { S, staffed, orgMods, lineStats, slotCap, orgEquip, subOrgs } from "../../sim.js";

/* 采集队业务面板（伐木队/采矿队/农垦队）：一条线从产地到仓库的实况。
   不放人事与组织结构操作（那些在组织卡），只报产出/堆量/搬运/岗位效果/台账。
   布局：KPI 行 → 产地→场地堆→搬运→仓库流程行 → 岗位行 → 台账一行。无组织级开关。 */
const props = defineProps({ org: { type: Object, required: true } });

const fmt = v => { const n = Number(v) || 0; return n >= 100 ? n.toFixed(0) : n.toFixed(1); };
const pct = (a, b) => Math.max(0, Math.min(100, b > 0 ? a / b * 100 : 0));

/* 本队走哪条线：地形槽（队长/工人）是唯一凭据；一队只挂一条线 */
const terrain = computed(() => {
  const sl = Object.values(props.org.slots).find(s => s.def.terrain);
  return sl ? sl.def.terrain : "";
});
/* lineStats 是采集乘区的单一真相源（与 advance 同源），这里只做展示，不另算一套 */
const line = computed(() => lineStats().find(r => r.terrain === terrain.value) || null);
const product = computed(() => line.value?.product || "");
const cap = computed(() => line.value?.cap ?? Infinity);
const pilePct = computed(() => cap.value === Infinity ? 0 : pct(line.value?.pile || 0, cap.value));
const pileCls = computed(() => pilePct.value >= 100 ? "full" : pilePct.value >= 80 ? "mid" : "");

/* 采集岗合计：只算地形槽（队长+工人），信息/探测/记录不算产能坑位 */
const workSlots = computed(() => Object.values(props.org.slots).filter(s => s.def.terrain));
const workN = computed(() => workSlots.value.reduce((a, s) => a + s.persons.length, 0));
const workCap = computed(() => workSlots.value.reduce((a, s) => a + slotCap(props.org, s), 0));

/* 搬运实况：全城运输队的搬运人数与库管是否在岗（不造新状态，直接读 S.orgs）。
   库管可有人顶岗，也可由库务所入驻履职（staffed 统一口径）。 */
const haul = computed(() => {
  let n = 0, keeper = false;
  for (const o of Object.values(S.orgs)) {
    if (o.slots["搬运"]) n += o.slots["搬运"].persons.length;
    if (o.slots["库管"] && staffed(o, "库管")) keeper = true;
  }
  return { n, keeper };
});
const intakeOn = computed(() => product.value ? S.intake[product.value] !== false : false);

/* 岗位行：效果优先取 orgMods 的同名项（与 advance 乘区同源），找不到用槽 def.role。
   锁态＝软装前提未满足（如探测/记录需伐木小屋装办公桌椅），与组织卡 isLocked 同判据。 */
const mods = computed(() => orgMods(props.org));
const slotRows = computed(() => Object.entries(props.org.slots).map(([fn, sl]) => {
  const inSlot = sl.persons.length;
  const capN = slotCap(props.org, sl);
  const lock = !!(sl.def.req && !orgEquip(props.org, sl.def.req.item));
  const on = staffed(props.org, fn);
  const inst = sl.institution ? S.orgs[sl.institution] || null : null;
  const hits = mods.value.filter(m => m.fn === sl.def.fn);
  const effect = hits.length ? hits.map(m => m.text).join("；") : (sl.def.role || "");
  const status = lock ? "锁" : on ? "开" : "空";
  const title = lock
    ? `未生效——需 ${sl.def.req.b}${sl.def.req.item ? " 并装 " + sl.def.req.item : ""}`
    : on ? (inst ? `入驻：${inst.name}` : "在岗——效果生效")
    : "该岗无人——效果未生效";
  return { fn, sl, inSlot, capN, lock, on, inst, effect, status, title };
}));

/* 台账：本队「记录」或下辖所务「记档」在编才可见——账要有记账的人 */
const ledgerVisible = computed(() => staffed(props.org, "记录") ||
  subOrgs(props.org).some(s => s.slots["记档"] && staffed(s, "记档")));
const ledgerVal = computed(() => {
  if (!ledgerVisible.value) return "";
  const v = S.ledger?.line?.[product.value];
  return fmt(v || 0);   // 记档在编但还没产出＝0，不是「未记档」
});
</script>

<template>
  <div class="panel">
    <!-- KPI：产出/在岗/场地堆/通报 -->
    <div class="kpis">
      <div class="kpi" title="该地形全线当前在编与乘区下的每时产出估算（与 advance 同源）">
        <span class="kt">产出</span>
        <b class="kv">{{ fmt(line?.rate) }}<small> /时</small></b>
      </div>
      <div class="kpi" title="采集岗在岗/坑位（队长+工人；信息/探测/记录不算产能坑位）">
        <span class="kt">在岗</span>
        <b class="kv">{{ workN }}<small> / {{ workCap }}</small></b>
      </div>
      <div class="kpi" :title="cap === Infinity
          ? '树林/耕地堆在主城侧空地——不设上限，采集不会因堆满停'
          : '矿洞＝卫星城：堆容 40+80×卫星仓＋支护/排水加容，满则停采'">
        <span class="kt">场地堆{{ terrain === "矿洞" ? "·卫星" : "" }}</span>
        <b class="kv">{{ fmt(line?.pile) }}<small> {{ cap === Infinity ? "/ 无上限" : "/ " + cap }}</small></b>
        <div class="bar" v-if="cap !== Infinity">
          <i :class="pileCls" :style="{ width: pilePct + '%' }"></i>
        </div>
      </div>
      <div class="kpi" :title="line?.notified
          ? (line?.info ? '信息岗：' + line.info : '堆量未过通报线')
          : '未通报——搬运按 ' + S.knobs.uninfo + ' 折'">
        <span class="kt">通报</span>
        <b class="kv" :class="{ bad: !line?.notified }">{{ line?.notified ? "开" : "停" }}</b>
        <small class="sub">{{ line?.notified ? "全速搬运" : "搬运 " + S.knobs.uninfo + " 折" }}</small>
      </div>
    </div>

    <!-- 产地 → 场地堆 → 搬运 → 仓库：一格一读数，一眼看完整条动线 -->
    <div class="flow">
      <div class="fcell">
        <div class="fh">产地</div>
        <div class="fv">{{ terrain }} · {{ product }}</div>
        <div class="fs">采出 {{ fmt(line?.rate) }}/时</div>
      </div>
      <span class="arr">→</span>
      <div class="fcell">
        <div class="fh">场地堆</div>
        <div class="fv">{{ fmt(line?.pile) }}<small> {{ cap === Infinity ? "/ 无上限" : "/ " + cap }}</small></div>
        <div class="fs">{{ cap === Infinity ? "堆场不设上限" : "满则停采" }}</div>
      </div>
      <span class="arr">→</span>
      <div class="fcell" :class="{ bad: !haul.keeper || !haul.n }">
        <div class="fh">搬运</div>
        <div class="fv">{{ haul.keeper ? (haul.n ? haul.n + " 人在岗" : "无搬运工")
                                        : (haul.n ? "库管缺·停摆" : "无运输队") }}</div>
        <div class="fs">{{ !intakeOn ? "收货停——不搬" : !haul.keeper ? "库管在岗才运转" : "按收货政策回运" }}</div>
      </div>
      <span class="arr">→</span>
      <div class="fcell" title="收货开关在仓库页切换（本面板只读）">
        <div class="fh">仓库</div>
        <div class="fv" :class="{ bad: !intakeOn }">{{ intakeOn ? "收货 开" : "收货 停" }}</div>
        <div class="fs">{{ intakeOn ? "库存 " + fmt(S.res[product] || 0) : "继续堆场地" }}</div>
      </div>
    </div>

    <!-- 岗位：槽名（位置标签色）＋在岗/坑位＋效果＋状态灯 -->
    <div class="sect">岗位</div>
    <div class="slots">
      <div v-for="r in slotRows" :key="r.fn" class="srow"
           :class="{ off: !r.on && !r.lock, lock: r.lock }" :title="r.title">
        <i class="led" :class="r.lock ? 'lock' : r.on ? 'on' : ''"></i>
        <span class="fn" :class="'p-' + (r.sl.def.pos || 'gain')">{{ r.fn }}</span>
        <span class="cnt">{{ r.inSlot }}/{{ r.capN }}</span>
        <span v-if="r.inst" class="inst">入驻 {{ r.inst.name }}</span>
        <span class="eff" :title="r.effect">{{ r.effect }}</span>
        <span class="sst">{{ r.status }}</span>
      </div>
    </div>

    <!-- 台账：记录/记档在编才读出累计 -->
    <div class="ledger" :title="ledgerVisible
        ? '累计产出由本队记录岗或下辖所务记档岗记录'
        : '台账要有记账的人——本队记录岗或信息槽下辖所务的记档岗在编后才可见'">
      <span class="lk">台账 · 累计{{ product }}</span>
      <b v-if="ledgerVisible">{{ ledgerVal }}</b>
      <span v-else class="dim">记档无人——累计产量不可见</span>
    </div>

    <div class="foot">散工去向在市政厅·生产卡；收货政策在仓库页。</div>
  </div>
</template>

<style scoped>
/* 扁平暗色：KPI/流程/岗位都是同一种平铺小格，不用材质、渐变、光效 */
.panel { display: flex; flex-direction: column; gap: 6px; padding: 10px 12px;
         min-width: 520px; max-width: 860px; }
.kpis { display: flex; gap: 6px; flex-wrap: wrap; }
.kpi { flex: 1 1 0; min-width: 96px; background: #1d2331; border: 1px solid var(--line);
       border-radius: 8px; padding: 5px 8px 6px; font-size: 10.5px; }
.kt { display: block; color: var(--dim); font-size: 10px; line-height: 1.3; }
.kv { display: block; font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums;
      line-height: 1.35; }
.kv small { font-size: 10px; font-weight: 400; color: var(--dim); }
.kv.bad { color: var(--bad); }
.kpi .sub { display: block; color: var(--faint); font-size: 9.5px; line-height: 1.3; }
.bar { height: 6px; margin-top: 3px; background: #12161e; border: 1px solid var(--line);
       border-radius: 3px; overflow: hidden; }
.bar i { display: block; height: 100%; background: var(--acc); }
.bar i.mid { background: var(--warn); }
.bar i.full { background: var(--bad); }
/* 流程行：产地→堆→搬运→仓库，格内读数，箭头只做方向 */
.flow { display: flex; align-items: stretch; gap: 4px; }
.fcell { flex: 1 1 0; min-width: 0; background: #1d2331; border: 1px solid var(--line);
         border-radius: 8px; padding: 5px 7px; }
.fcell.bad { border-color: #5c2f2f; }
.fh { color: var(--dim); font-size: 10px; line-height: 1.3; }
.fv { font-size: 12px; font-weight: 600; font-variant-numeric: tabular-nums;
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.fv small { font-size: 9.5px; font-weight: 400; color: var(--dim); }
.fv.bad { color: var(--bad); }
.fs { color: var(--faint); font-size: 9.5px; line-height: 1.35; white-space: nowrap;
      overflow: hidden; text-overflow: ellipsis; }
.arr { align-self: center; color: var(--faint); font-size: 11px; flex: none; }
/* 岗位行：位置标签色沿用必须/半必须/增益语义 */
.sect { color: var(--dim); font-size: 10px; line-height: 1.2; }
.slots { display: flex; flex-direction: column; gap: 3px; }
.srow { display: flex; align-items: center; gap: 7px; background: #1d2331;
        border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; font-size: 10.5px; }
.srow.off { opacity: .62; }
.srow.lock { opacity: .62; }
.led { width: 6px; height: 6px; border-radius: 50%; flex: none; background: #39424f; }
.led.on { background: #7fd8a8; }
.led.lock { background: var(--warn); }
.fn { flex: none; border-radius: 5px; padding: 0 6px; font-size: 10px; line-height: 16px; }
.fn.p-must { background: #59323f; color: #f0c0cd; }
.fn.p-semi { background: #595032; color: #f0e2bc; }
.fn.p-gain { background: #1f5c3e; color: #b8ecd0; }
.cnt { flex: none; color: var(--dim); font-variant-numeric: tabular-nums; }
.inst { flex: none; color: var(--nest); font-size: 9.5px; }
.eff { flex: 1 1 auto; min-width: 0; color: var(--dim); white-space: nowrap;
       overflow: hidden; text-overflow: ellipsis; }
.sst { flex: none; margin-left: auto; color: var(--faint); font-size: 9.5px; }
.srow.lock .sst { color: var(--warn); }
/* 台账一行 */
.ledger { display: flex; align-items: baseline; gap: 8px; font-size: 10.5px; }
.lk { color: var(--dim); font-size: 10px; }
.ledger b { font-variant-numeric: tabular-nums; }
.dim { color: var(--faint); }
.foot { color: var(--faint); font-size: 9.5px; line-height: 1.4; }
</style>
