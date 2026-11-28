<script setup>
import { computed } from "vue";
import { S, ORG_PANELS, staffed, lineStats, slotCap, person } from "../../sim.js";

/* 运输队业务面板：搬运能力/载具/调度/三线分配一眼看全，运行设置就地切换。
   设置写 org.settings（与工厂底部运行设定同一交互）；收货开关归仓库页，不在这里做。 */
const props = defineProps({ org: { type: Object, required: true } });

const fmt = v => { const n = Number(v) || 0; return n >= 100 ? n.toFixed(0) : n.toFixed(1); };
const pct = (a, b) => Math.max(0, Math.min(100, b > 0 ? a / b * 100 : 0));

/* 岗位态：库管/调度可有人顶岗，也可由机构入驻（staffed 统一口径） */
const haulSlot = computed(() => props.org.slots["搬运"] || null);
const haulN = computed(() => haulSlot.value?.persons.length || 0);
const haulCap = computed(() => haulSlot.value ? slotCap(props.org, haulSlot.value) : 0);
const keeper = computed(() => staffed(props.org, "库管"));
const dispatcher = computed(() => staffed(props.org, "调度"));
const keeperVia = computed(() => {
  const sl = props.org.slots["库管"];
  if (!sl) return "本队无库管槽";
  if (sl.persons.length) return "槽内有人";
  const inst = sl.institution ? S.orgs[sl.institution] : null;
  return inst ? `入驻 ${inst.name}` : "无人";
});

/* 载具占编：与 advance 同序模拟——一队一车、队级独占，库里车不够则后队仍人力。
   这里只估算「本队是否占到车」与全城在编队数，不改任何状态。 */
const carts = computed(() => {
  let left = Math.floor(S.res["手推车"] || 0), teams = 0, mine = false;
  for (const o of Object.values(S.orgs)) {
    if (!o.slots["搬运"]) continue;
    const n = o.slots["搬运"].persons.length;
    if (o.settings["载具"] === "手推车" && n > 0 && left >= 1) {
      left -= 1; teams += 1;
      if (o.id === props.org.id) mine = true;
    }
  }
  return { stock: Math.floor(S.res["手推车"] || 0), teams, mine };
});

/* 运力估算：K.haul × 搬运人数 × 力气系数 × 载具系数（不精确到 tick，KPI 标「估」）。
   力气系数与 sim 的 attrMult 同式（均值 5＝1.0）；只用于面板读数，tick 仍以 sim 为准 */
const avgStr = computed(() => {
  const ps = (haulSlot.value?.persons || []).map(person).filter(Boolean);
  return ps.length ? ps.reduce((a, p) => a + (p.attr?.str ?? 5), 0) / ps.length : 5;
});
const attrM = computed(() => 0.7 + 0.06 * avgStr.value);
const speed = computed(() => S.knobs.haul * haulN.value * attrM.value * (carts.value.mine ? 1.5 : 1));

/* 三条线：堆量/收货/偏重/预计分配。偏重只认「运输计划命中该线 且 调度在编」，
   与 advance 的 wOf 同判据；预计分配按堆量×偏重权重占开收线的比例粗估。 */
const plan = computed(() => props.org.settings["运输计划"] || "均匀");
const lines = computed(() => {
  const rows = lineStats();
  const active = rows.filter(r => S.intake[r.product] !== false && r.pile > 0.001);
  const wsum = active.reduce((a, r) => {
    const hit = plan.value.includes(r.product);
    return a + r.pile * (dispatcher.value && hit ? 2 : 1);
  }, 0);
  return rows.map(r => {
    const closed = S.intake[r.product] === false;
    const hit = plan.value.includes(r.product);
    const biased = hit && dispatcher.value;
    let share = "—";
    if (closed) share = "停收";
    else if (r.pile > 0.001 && wsum > 0)
      share = Math.round(100 * r.pile * (biased ? 2 : 1) / wsum) + "%";
    return {
      ...r, closed, hit, biased, share,
      biasTxt: hit ? (dispatcher.value ? "×2" : "×2·未生效") : "—",
    };
  });
});

/* 运行设置：直接取 ORG_PANELS["运输队"]（载具/装卸规则/运输计划），选中写 org.settings */
const groups = computed(() => ORG_PANELS["运输队"] || []);
function choose(opt, ch) { props.org.settings[opt.key] = ch[0]; }
const lacks = ch => !!(ch[2]?.need && (S.res[ch[2].need] || 0) < 1);
function choiceTitle(opt, ch) {
  let t = ch[1];
  if (lacks(ch)) t += `（库存无${ch[2].need}——先让木器坊产出）`;
  if (opt.key === "运输计划" && !dispatcher.value) t += "（调度岗无人——当前未生效）";
  return t;
}

/* 车损：每 240 搬运人时折损一辆（物理 sink，只计占到车的搬运工） */
const wear = computed(() => S.wear?.cart || 0);
const wearPct = computed(() => pct(wear.value, 240));
const wearCls = computed(() => wear.value >= 240 ? "full" : wear.value >= 180 ? "mid" : "");
</script>

<template>
  <div class="panel">
    <!-- KPI：搬运/库管/调度/载具库存/运力/未通报折扣 -->
    <div class="kpis">
      <div class="kpi" title="搬运坑位＝5×仓库座数">
        <span class="kt">搬运</span>
        <b class="kv">{{ haulN }}<small> / {{ haulCap }}</small></b>
      </div>
      <div class="kpi" :title="'库管在岗（或库务所入驻）搬运才运转——' + keeperVia">
        <span class="kt">库管</span>
        <b class="kv" :class="{ bad: !keeper }">{{ keeper ? "在" : "缺" }}</b>
        <small v-if="!keeper" class="sub bad">搬运停摆</small>
      </div>
      <div class="kpi" title="调度在岗运输计划偏好才生效——排单是调度的活">
        <span class="kt">调度</span>
        <b class="kv" :class="{ warn: !dispatcher }">{{ dispatcher ? "在" : "缺" }}</b>
        <small class="sub">{{ dispatcher ? "计划生效" : "计划不生效" }}</small>
      </div>
      <div class="kpi" title="一队一车、队级独占；设了手推车但库里无车仍按人力搬运">
        <span class="kt">手推车</span>
        <b class="kv">{{ carts.stock }}<small> 辆</small></b>
        <small class="sub">在编 {{ carts.teams }} 队{{ carts.mine ? "·本队占车" : "" }}</small>
      </div>
      <div class="kpi" :title="`估：K.haul ${S.knobs.haul} × 搬运 ${haulN} 人 × 力气系数 ${attrM.toFixed(2)} × 载具系数 ${carts.mine ? 1.5 : 1} = ${speed.toFixed(2)}/时`">
        <span class="kt">运力·估</span>
        <b class="kv">{{ speed.toFixed(1) }}<small> /时</small></b>
      </div>
      <div class="kpi" :title="'未通报的场地搬运按此折扣结算（信息岗在编或堆量未过线即全速）'">
        <span class="kt">未通报</span>
        <b class="kv">×{{ S.knobs.uninfo }}</b>
        <small class="sub">折扣</small>
      </div>
    </div>

    <!-- 三线：堆量 / 收货 / 偏重 / 预计分配（行内不放下拉，设置统一在底部） -->
    <div class="lhead">
      <span>线</span><span>场地堆</span><span>收货</span><span>偏重</span><span>预计分配</span>
    </div>
    <div v-for="r in lines" :key="r.terrain" class="lrow">
      <span class="ln"><b>{{ r.product }}</b><small>{{ r.terrain }}</small></span>
      <span class="num">{{ fmt(r.pile) }}</span>
      <span :class="{ bad: r.closed, ok: !r.closed }">{{ r.closed ? "停" : "开" }}</span>
      <span :class="{ warn: r.biased, dim: !r.biased }"
            :title="r.hit && !dispatcher ? '调度岗无人——排单是调度的活，计划未生效' : '运输计划命中该线且调度在编时运力×2'">
        {{ r.biasTxt }}
      </span>
      <span class="num" :title="'粗估：按堆量×偏重权重占开收线的比例'">{{ r.share }}</span>
    </div>

    <!-- 运行设置：来源 ORG_PANELS['运输队']，点击写 org.settings -->
    <div class="sets">
      <div v-for="opt in groups" :key="opt.key" class="setgrp">
        <span class="sk">{{ opt.key }}</span>
        <button v-for="ch in opt.choices" :key="ch[0]" class="mini"
                :class="{ on: props.org.settings[opt.key] === ch[0] }"
                :disabled="lacks(ch)" :title="choiceTitle(opt, ch)"
                @click="choose(opt, ch)">{{ ch[0] }}</button>
        <span v-if="opt.key === '运输计划' && !dispatcher" class="warnmark"
              title="调度岗无人——排单是调度的活，计划只写在纸上">未生效</span>
      </div>
    </div>

    <!-- 车损：S.wear.cart / 240 -->
    <div class="wear">
      <span class="sk">车辆磨损</span>
      <div class="bar wbar"><i :class="wearCls" :style="{ width: wearPct + '%' }"></i></div>
      <span class="wv">{{ wear.toFixed(1) }} / 240 人时</span>
      <span class="dim">每 240 搬运人时折损一辆</span>
    </div>

    <div class="foot">三线收货开关在仓库页。</div>
  </div>
</template>

<style scoped>
/* 扁平暗色：读数格与设置按钮平铺，不用材质/渐变/光效 */
.panel { display: flex; flex-direction: column; gap: 6px; padding: 10px 12px;
         min-width: 520px; max-width: 860px; }
.kpis { display: flex; gap: 6px; flex-wrap: wrap; }
.kpi { flex: 1 1 0; min-width: 76px; background: #1d2331; border: 1px solid var(--line);
       border-radius: 8px; padding: 5px 7px 6px; font-size: 10.5px; }
.kt { display: block; color: var(--dim); font-size: 10px; line-height: 1.3; }
.kv { display: block; font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums;
      line-height: 1.35; }
.kv small { font-size: 10px; font-weight: 400; color: var(--dim); }
.kv.bad { color: var(--bad); }
.kv.warn { color: var(--warn); }
.kpi .sub { display: block; color: var(--faint); font-size: 9px; line-height: 1.3;
            white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.kpi .sub.bad { color: var(--bad); }
/* 三线表 */
.lhead, .lrow { display: grid; grid-template-columns: 1.3fr .8fr .55fr 1fr .7fr;
                gap: 6px; align-items: center; }
.lhead { color: var(--dim); font-size: 10px; padding: 0 2px; }
.lrow { background: #1d2331; border: 1px solid var(--line); border-radius: 8px;
        padding: 3px 8px; font-size: 10.5px; }
.ln { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.ln b { font-weight: 600; }
.ln small { color: var(--faint); font-size: 9.5px; margin-left: 5px; }
.num { font-variant-numeric: tabular-nums; color: var(--dim); }
.ok { color: #7fd8a8; }
.bad { color: var(--bad); }
.warn { color: var(--warn); }
.dim { color: var(--faint); }
/* 运行设置 */
.sets { display: flex; flex-direction: column; gap: 4px; }
.setgrp { display: flex; align-items: center; gap: 3px; flex-wrap: wrap; }
.sk { color: var(--dim); font-size: 9.5px; margin-right: 2px; }
.mini { height: 20px; padding: 0 8px; font-size: 10px; border-radius: 5px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.mini:disabled { opacity: .4; }
.warnmark { color: var(--warn); font-size: 9.5px; border: 1px solid #5a4c2f;
            border-radius: 8px; padding: 0 5px; line-height: 16px; }
/* 车损条 */
.wear { display: flex; align-items: center; gap: 7px; font-size: 10px; }
.bar { height: 6px; background: #12161e; border: 1px solid var(--line);
       border-radius: 3px; overflow: hidden; }
.bar i { display: block; height: 100%; background: var(--acc); }
.bar i.mid { background: var(--warn); }
.bar i.full { background: var(--bad); }
.wbar { flex: 1 1 auto; }
.wv { color: var(--dim); font-variant-numeric: tabular-nums; flex: none; }
.foot { color: var(--faint); font-size: 9.5px; line-height: 1.4; }
</style>
