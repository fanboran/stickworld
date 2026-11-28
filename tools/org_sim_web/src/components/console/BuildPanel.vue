<script setup>
import { computed } from "vue";
import { S, ORG_PANELS, circ, costStr, crewCounts, staffed, hasDesigner,
         hostParent, slotCap } from "../../sim.js";

/* 工程队 / 木作班 / 泥瓦班业务面板。
   工程队＝施工项目部：KPI＋当前施工单的环节条＋自动扩建开关；
   匠班＝只读班组：在岗/上级/本工种环节与出力口径，不设控件（人事与结构操作仍在组织卡）。 */
const props = defineProps({ org: { type: Object, required: true } });

const isEng = computed(() => props.org.template === "工程队");
const isCrew = computed(() => ["木作班", "泥瓦班"].includes(props.org.template));
const crews = computed(() => crewCounts());
const cur = computed(() => S.buildOrders[0] || null);

/* 施工单标签与建筑页施工条同口径（shell=新座 / floor=加层 / interior=软装） */
const orderLabel = o => o.kind === "shell"
  ? `${o.b}·新座（${o.side === "矿卫" ? "矿井卫星区" : o.side === "左" ? "左" : "右"}翼）`
  : o.kind === "floor" ? `${o.b}${circ(o.idx)}·加层` : `${o.b}${circ(o.idx)}·${o.item}`;

/* 在跑环节＝依赖已满足且未完（与 CityPage / advance 同源）：等料⚠、缺人⛔、其余在跑 */
const doneOf = (o, id) => {
  const p = o.phases.find(x => x.id === id);
  return !p || p.done >= p.vol;
};
const activePhases = computed(() => {
  const o = cur.value;
  if (!o) return [];
  return o.phases.filter(p => p.done < p.vol && p.deps.every(id => doneOf(o, id)));
});
const orderPct = computed(() => {
  const o = cur.value;
  return o ? Math.min(100, 100 * (o.done || 0) / (o.vol || o.work || 1)) : 0;
});
const phaseTitle = ph => ph.nostaff
  ? `缺人：${ph.trade}无人——工程队·对应工种槽直派或放整班`
  : ph.waiting ? `等料：${costStr(ph.cost)}（未开工环节料不齐）`
  : `在跑：${ph.name}（${ph.trade}·工作量 ${ph.vol}）`;

/* 工程队：管理层在编状态 + 自动扩建运行设定 */
const designer = computed(() => staffed(props.org, "大匠"));
const supervisor = computed(() => staffed(props.org, "监工"));
const previewUnlocked = computed(() => hasDesigner());
const autoOpt = computed(() => (ORG_PANELS["工程队"] || []).find(o => o.key === "自动扩建") || null);

/* 匠班：本班只出一门工种；出力经上级工程队的木作/泥瓦槽收编后才进施工池 */
const tradeKey = computed(() => props.org.template === "木作班" ? "木匠" : "瓦匠");
const wantSlot = computed(() => props.org.template === "木作班" ? "木作" : "泥瓦");
const hosted = computed(() => hostParent(props.org));
const parentOk = computed(() => !!hosted.value && hosted.value.fn === wantSlot.value);
const crewRows = computed(() => Object.entries(props.org.slots).map(([fn, sl]) => ({
  key: fn, fn, n: sl.persons.length, cap: slotCap(props.org, sl), role: sl.def.role || "",
})));
const crewTotal = computed(() => crewRows.value.reduce((a, r) => a + r.n, 0));
const crewCap = computed(() => crewRows.value.reduce((a, r) => a + r.cap, 0));
/* 本班投入：班组长与匠人计本工种、配属小工计小工（与 collectCrews 的收编口径一致） */
const myMain = computed(() => Object.values(props.org.slots)
  .filter(sl => sl.def.fn === "班组长" || sl.def.fn === tradeKey.value)
  .reduce((a, sl) => a + sl.persons.length, 0));
const myHelpers = computed(() => Object.values(props.org.slots)
  .filter(sl => sl.def.fn === "小工")
  .reduce((a, sl) => a + sl.persons.length, 0));

/* 当前单里本工种的环节：完成/等前序/缺人/等料/在跑——贡献＝本班人数摊到这些环节 */
const tradePhases = computed(() => {
  const o = cur.value;
  if (!o) return [];
  return o.phases.filter(p => p.trade === tradeKey.value).map(p => {
    const active = p.done < p.vol && p.deps.every(id => doneOf(o, id));
    const state = p.done >= p.vol ? { k: "done", t: "完成" }
      : !active ? { k: "dep", t: "等前序" }
      : p.nostaff ? { k: "bad", t: "缺人" }
      : p.waiting ? { k: "warn", t: "等料" }
      : { k: "run", t: "在跑" };
    return { id: p.id, name: p.name, vol: p.vol, done: Math.min(p.done, p.vol),
      pct: Math.min(100, 100 * p.done / (p.vol || 1)), state, active };
  });
});
const activeTrade = computed(() => tradePhases.value.filter(p => p.active).length);
</script>

<template>
  <div class="panel">
    <!-- ── 工程队：项目部视图 ── -->
    <template v-if="isEng">
      <div class="kpis">
        <div class="kpi" :title="designer
            ? '大匠掌墨：施工 +10%；在编解锁建筑页内部结构预览（墨线即图纸）'
            : (previewUnlocked
              ? '本队大匠空缺：施工 +10% 缺失；建筑页剖视图由其他工程队的大匠提供'
              : '大匠空缺：施工 +10% 缺失；建筑页剖视图不可见（掌墨师即设计师）')">
          <span class="kt">大匠</span>
          <b class="kv" :class="{ bad: !designer }">{{ designer ? "在" : "缺" }}</b>
        </div>
        <div class="kpi" title="监工核验：材料收发/工序核验/工账——施工 +10%">
          <span class="kt">监工</span>
          <b class="kv" :class="{ bad: !supervisor }">{{ supervisor ? "在" : "缺" }}</b>
        </div>
        <div class="kpi" title="木匠（含入驻木作班的班组长与匠人）——构架/铺椽/门窗">
          <span class="kt">木匠</span>
          <b class="kv">{{ crews.木匠 }}</b>
        </div>
        <div class="kpi" title="瓦匠（含入驻泥瓦班的班组长与匠人）——砌墙/屋面/抹灰">
          <span class="kt">瓦匠</span>
          <b class="kv">{{ crews.瓦匠 }}</b>
        </div>
        <div class="kpi" title="小工（机动直属＋各班配属）——备料/场地/夯地">
          <span class="kt">小工</span>
          <b class="kv">{{ crews.小工 }}</b>
        </div>
        <div class="kpi" title="S.buildOrders 队列长度——一单一个工地，可多单排队">
          <span class="kt">在建</span>
          <b class="kv">{{ S.buildOrders.length }}<small> 单</small></b>
        </div>
      </div>

      <!-- 当前施工单：与建筑页施工条同源（S.buildOrders[0].phases） -->
      <div class="order">
        <div class="orow">
          <span class="lbl">当前施工单</span>
          <b v-if="cur">{{ orderLabel(cur) }}</b>
          <span v-else class="empty">无施工单——去建筑页两端扩建位开工</span>
          <span v-if="S.buildOrders.length > 1" class="dim">＋{{ S.buildOrders.length - 1 }} 单排队</span>
          <span v-if="cur" class="pct">{{ orderPct.toFixed(0) }}%</span>
        </div>
        <template v-if="cur">
          <div class="phrow">
            <span v-for="ph in activePhases" :key="ph.id" class="ph"
                  :class="{ wait: ph.waiting, lack: ph.nostaff }" :title="phaseTitle(ph)">
              {{ ph.nostaff ? "⛔" : ph.waiting ? "⚠" : "" }}{{ ph.name }}
            </span>
            <span v-if="!activePhases.length" class="dim">无在跑环节——前序未完或本单将交付</span>
          </div>
          <div class="bar"><i :style="{ width: orderPct + '%' }"></i></div>
        </template>
      </div>

      <!-- 自动扩建：仓库近满自动排队新仓（唯一由工程队自持的建造自动化） -->
      <div class="ctlbar" v-if="autoOpt">
        <span class="lbl">{{ autoOpt.key }}</span>
        <button v-for="ch in autoOpt.choices" :key="ch[0]" class="mini"
                :class="{ on: props.org.settings[autoOpt.key] === ch[0] }" :title="ch[1]"
                @click="props.org.settings[autoOpt.key] = ch[0]">{{ ch[0] }}</button>
      </div>

      <div class="note">
        施工队编制＝木作/泥瓦/小工槽直派或整班入驻；木匠吃灵巧、小工吃力气，各出各力互不抢人。
      </div>
      <div class="note" :class="{ bad: !previewUnlocked }">
        {{ previewUnlocked
          ? "大匠在编：建筑页各座内部结构预览可见。"
          : "大匠空缺：建筑页内部结构预览不可见——工程队·大匠槽放人（掌墨师即设计师）。" }}
      </div>
    </template>

    <!-- ── 木作班 / 泥瓦班：只读班组视图 ── -->
    <template v-else-if="isCrew">
      <div class="kpis">
        <div class="kpi" title="本班各槽在岗/坑位合计">
          <span class="kt">在岗</span>
          <b class="kv">{{ crewTotal }}<small> / {{ crewCap }}</small></b>
        </div>
        <div class="kpi" :title="hosted ? `入驻 ${hosted.parent.name} 的「${hosted.fn}」槽` : '未入驻工程队的木作/泥瓦槽——本班人员不进施工出力池'">
          <span class="kt">所属上级</span>
          <b class="kv small" :class="{ bad: !parentOk }">{{ hosted ? hosted.parent.name : "未入驻" }}</b>
        </div>
        <div class="kpi" title="当前施工单（队列首单）">
          <span class="kt">当前施工单</span>
          <b class="kv small">{{ cur ? cur.b : "无" }}</b>
        </div>
        <div class="kpi" :title="`本工种在当前单里的环节：在办 ${activeTrade} / 共 ${tradePhases.length}（等料/缺人也算在办）`">
          <span class="kt">本班环节</span>
          <b class="kv">{{ activeTrade }}<small> / {{ tradePhases.length }}</small></b>
        </div>
      </div>

      <div class="hostline">
        <span class="lbl">所属上级</span>
        <b v-if="parentOk">{{ hosted.parent.name }} · {{ hosted.fn }} 槽</b>
        <span v-else-if="hosted" class="warn">入驻「{{ hosted.fn }}」槽——应为「{{ wantSlot }}」槽，出力口径不符</span>
        <span v-else class="bad">未入驻上级槽——本班人员不计入施工出力</span>
      </div>

      <!-- 在岗/坑位：班组长带班 + 匠人 + 配属小工 -->
      <div class="slotlist">
        <div v-for="r in crewRows" :key="r.key" class="srow" :class="{ off: !r.n }">
          <i class="dot" :class="{ on: r.n }"></i>
          <b class="fn">{{ r.fn }}</b>
          <span class="cnt">{{ r.n }}/{{ r.cap }}</span>
          <span class="eff">{{ r.role }}</span>
        </div>
      </div>

      <!-- 当前单本工种环节：进度与状态（等料/缺人/等前序） -->
      <div class="phasebox">
        <div class="phead">当前施工单 · 本工种（{{ tradeKey }}）环节</div>
        <template v-if="cur">
          <div v-for="p in tradePhases" :key="p.id" class="prow" :class="p.state.k">
            <b>{{ p.name }}</b>
            <span class="pst">{{ p.state.t }}</span>
            <span class="pnums">{{ p.done.toFixed(0) }} / {{ p.vol }}</span>
            <div class="bar"><i :class="{ mid: p.state.k === 'warn', bad: p.state.k === 'bad' }"
                 :style="{ width: p.pct + '%' }"></i></div>
          </div>
          <div v-if="!tradePhases.length" class="empty">
            当前单无{{ tradeKey }}环节——本班等前序工序
          </div>
        </template>
        <div v-else class="empty">无施工单——建筑页两端扩建位开工后，本班按工种进场</div>
      </div>

      <div class="contrib">
        本班出力：{{ tradeKey }} {{ myMain }} 人（吃灵巧 cft）＋配属小工 {{ myHelpers }} 人（吃力气 str）；
        出力＝在编×属性系数，本单同工种在办环节按 sim 的开工判定分摊（等料环节不入分摊）。
      </div>
      <div class="note">班组不设独立控件：在岗人员与结构位置在组织卡槽位里调整。</div>
    </template>

    <!-- 兜底：不该出现的组织型（模板判定之外） -->
    <div v-else class="empty">本面板只服务工程队/木作班/泥瓦班——当前组织模板：{{ props.org.template }}</div>
  </div>
</template>

<style scoped>
/* 扁平机台：KPI 小格、施工条、只读班组行；不引入材质/渐变/光效 */
.panel { display: flex; flex-direction: column; gap: 6px; padding: 10px 12px; min-width: 520px; max-width: 900px; }
.kpis { display: flex; gap: 6px; flex-wrap: wrap; }
.kpi { flex: 1 1 0; min-width: 82px; background: #1d2331; border: 1px solid var(--line);
       border-radius: 8px; padding: 5px 8px 6px; font-size: 10.5px; }
.kt { display: block; color: var(--dim); font-size: 10px; line-height: 1.3; }
.kv { display: block; font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums; line-height: 1.35; }
.kv.small { font-size: 11.5px; }
.kv small { font-size: 10px; font-weight: 400; color: var(--dim); }
.kv.bad { color: var(--bad); }
.kv.warn { color: var(--warn); }
.order { display: flex; flex-direction: column; gap: 4px; background: #1d2331;
         border: 1px solid var(--line); border-radius: 8px; padding: 5px 8px 6px; }
.orow { display: flex; align-items: baseline; gap: 7px; font-size: 10.5px; }
.lbl { color: var(--dim); font-size: 10px; }
.pct { margin-left: auto; color: var(--dim); font-variant-numeric: tabular-nums; }
.phrow { display: flex; flex-wrap: wrap; gap: 4px; }
.ph { background: #161b24; border: 1px solid var(--line); border-radius: 7px; padding: 1px 7px;
      font-size: 10px; color: var(--dim); white-space: nowrap; }
.ph.wait { color: var(--warn); border-color: var(--warn); }
.ph.lack { color: var(--bad); border-color: var(--bad); }
.bar { height: 6px; background: #12161e; border: 1px solid var(--line); border-radius: 3px; overflow: hidden; }
.bar i { display: block; height: 100%; background: var(--acc); }
.bar i.mid { background: var(--warn); }
.bar i.bad { background: var(--bad); }
.ctlbar { display: flex; align-items: center; gap: 4px; flex-wrap: wrap; }
.mini { height: 20px; padding: 0 8px; font-size: 10px; border-radius: 5px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.note { color: var(--faint); font-size: 9.5px; line-height: 1.45; }
.hostline { display: flex; align-items: baseline; gap: 7px; font-size: 10.5px; }
.slotlist { display: flex; flex-direction: column; gap: 3px; }
.srow { display: flex; align-items: center; gap: 7px; background: #1d2331;
        border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; font-size: 10.5px; }
.srow.off { opacity: .62; }
.dot { width: 6px; height: 6px; border-radius: 50%; flex: none; background: #39424f; }
.dot.on { background: #7fd8a8; }
.srow .fn { flex: none; min-width: 42px; }
.srow .cnt { flex: none; color: var(--dim); font-variant-numeric: tabular-nums; }
.srow .eff { color: var(--dim); }
.phasebox { display: flex; flex-direction: column; gap: 4px; background: #1d2331;
            border: 1px solid var(--line); border-radius: 8px; padding: 5px 8px 6px; }
.phead { color: var(--dim); font-size: 10px; }
.prow { display: flex; align-items: center; gap: 7px; font-size: 10.5px; }
.prow b { flex: none; min-width: 54px; }
.pst { flex: none; color: var(--dim); font-size: 10px; min-width: 44px; }
.prow.run .pst { color: #7fd8a8; }
.prow.warn .pst { color: var(--warn); }
.prow.bad .pst { color: var(--bad); }
.prow.dep .pst { color: var(--faint); }
.pnums { margin-left: auto; color: var(--dim); font-variant-numeric: tabular-nums; font-size: 10px; }
.prow .bar { flex: 1 1 80px; max-width: 160px; }
.contrib { color: var(--dim); font-size: 10px; line-height: 1.45;
           background: #1d2331; border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; }
.empty { color: var(--faint); font-size: 10px; line-height: 1.45; }
.dim { color: var(--dim); }
.bad { color: var(--bad); }
.warn { color: var(--warn); }
</style>
