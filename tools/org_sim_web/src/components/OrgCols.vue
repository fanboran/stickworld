<script setup>
import { computed, ref } from "vue";
import { S, BUILDINGS, circ, person, membersOf, wipOf, orgEquip, stepDesc, slotProduct,
         idle, select, delOrg, feed, slotCap, stallInfo, putBest, slotCandidates,
         createBlocked, startOrgTask,
         commonArts, orgLeader, orgLeadSlot } from "../sim.js";

const host = computed(() => {
  const h = {};
  for (const o of Object.values(S.orgs))
    for (const slot of Object.values(o.slots))
      if (slot.institution && S.orgs[slot.institution]) h[slot.institution] = { org: o.id, fn: slot.def.fn };
  return h;
});
function depthOf(id) {
  let d = 0, cur = id;
  while (host.value[cur]) { cur = host.value[cur].org; d += 1; if (d > 8) break; }
  if (d === 0 && S.orgs[id] && S.orgs[id].kind !== "hall") d = 1;
  return d;
}

/* ── 列＝深度，列内按「父卡槽序」排列：连线起点序＝落点序，兄弟线天然不交叉 ── */
const columns = computed(() => {
  const byDepth = {};
  for (const id of S.order) {
    if (!S.orgs[id]) continue;
    (byDepth[depthOf(id)] ||= []).push(id);
  }
  const maxD = Math.max(...Object.keys(byDepth).map(Number));
  const cols = [];
  let prevSorted = [];
  for (let d = 0; d <= maxD; d++) {
    let ids = byDepth[d] || [];
    if (d > 0) {
      const key = {};
      for (const id of ids) {
        const h = host.value[id];   // { org: 父id, fn: 入驻槽名 }
        if (!h) { key[id] = 1e9; continue; }
        key[id] = prevSorted.indexOf(h.org) * 1000 +
                  Object.keys(S.orgs[h.org].slots).indexOf(h.fn);
      }
      ids = [...ids].sort((a, b) =>
        (key[a] - key[b]) || (S.order.indexOf(a) - S.order.indexOf(b)));
    }
    prevSorted = ids;
    cols.push({ orgs: ids.map(x => S.orgs[x]) });
  }
  return cols;
});

function borrowsOf(orgId) { return S.borrows[orgId] || []; }
function chipName(pid) { return person(pid)?.name || "?"; }
/* 人人都会的技能不显示（基线＝村民交集，sim.commonArts）——悬停个体档只列差异，不再人人拖长串 */
const common = computed(() => commonArts());
const extraArts = p => (p?.skills || []).filter(a => !common.value.includes(a));
/* 同名在编聚合显示：同质化槽一颗「阿石×3」芯片；悬停见个体档（属性/差异技能） */
function chipsOf(slot) {
  const m = new Map();
  for (const pid of slot.persons) {
    const p = person(pid);
    const n = p?.name || "?";
    const prev = m.get(n) || { c: 0, det: [] };
    prev.c += 1;
    const ex = extraArts(p);
    prev.det.push(`${p?.name} 力${p?.attr.str} 智${p?.attr.int} 敏${p?.attr.agi} 巧${p?.attr.cft} 组${p?.attr.cmd}${ex.length ? "｜会" + ex.join("/") : ""}`);
    m.set(n, prev);
  }
  return [...m].map(([n, v]) => ({ label: v.c > 1 ? `${n}×${v.c}` : n, title: v.det.join("\n") }));
}
/* 机构槽：显示下级组织与其长官——长官＝该组织在上级槽位中的代表（桥梁） */
function orgChipTitle(id) {
  const o = S.orgs[id]; if (!o) return "";
  const lead = orgLeadSlot(o), ld = orgLeader(id);
  const loc = o.bldg ? `驻${o.bldg.b}${circ(o.bldg.idx)}` : (o.bldgType ? `缺${o.bldgType}` : "");
  const leadTxt = ld ? `长官 ${ld.name}`
    : (lead?.institution ? `长官位由 ${S.orgs[lead.institution]?.name || "下级机构"} 顶替` : "长官岗空缺");
  return `${o.name}：在编 ${membersOf(o)}${loc ? " · " + loc : ""}｜${leadTxt}——下级组织在上级槽位中的代表`;
}
/* 长官芯片：有长官显示其人；person 长官位空着显示缺员；长官位被机构顶替则不出芯片（不误报） */
function leadChip(id) {
  const o = S.orgs[id]; if (!o) return null;
  const ld = orgLeader(id), lead = orgLeadSlot(o);
  if (ld) return { label: "★" + ld.name, empty: false,
    title: `${ld.name}：${o.name}长官——本组织在上级槽位中的代表（桥梁）` };
  if (lead && !lead.institution) return { label: "★缺长官", empty: true,
    title: `长官岗（${lead.def.fn}）空缺——构筑时的经办人会自动转任长官` };
  return null;
}
/* 槽位解锁看本组织所驻建筑实例（03 §一），不看全城 */
const isLocked = (o, slot) => !!(slot.def.req && !orgEquip(o, slot.def.req.item));
function clickSlot(o, fn, slot) {
  if (isLocked(o, slot)) {
    const d = slot.def;
    feed(`${fn} 槽被禁：需 ${d.req.b}${d.req.item ? " 并装 " + d.req.item : ""}（组织无建筑仍可基础运转）`, "bad");
    return;
  }
  /* 点空槽＝自动放最合适（裁决48，保留）；放完同时选中该槽——右面板做详细指定/换人/撤出 */
  if (!slot.persons.length && !slot.institution && idle().length) putBest(o.id, fn);
  if (S.sel === o.id && S.selSlot === fn) { select(o.id, null); return; }   // 再点收起
  select(o.id, fn);
}
const taskOf = (oid, fn) => S.orgTasks.find(t => t.c === oid && t.fn === fn);
/* 组织结构操作（建子组织）留在组织卡上：槽行的小＋展开候选，不放进业务面板 */
const buildOpen = ref("");
const buildCands = (o, fn) => slotCandidates(fn).filter(nm => nm !== o.template);
const buildKey = (o, fn) => o.id + "|" + fn;
const POS_NAME = { must: "必须：至少一人该组织才能开工", semi: "半必须：需人运行，可移调顶岗", gain: "增益：无人也行，只是缺该功能" };
/* 卡头悬停＝所驻建筑与设备明细（如「驻锻造坊①：熔炉/铁砧/水槽/磨石/风箱」）；缺址则示缺 */
function bldgTitle(o) {
  if (!o.bldgType) return "";
  if (!o.bldg) return `缺${o.bldgType}——基础运转受限`;
  const inst = S.buildings[o.bldg.b]?.[o.bldg.idx];
  const eq = (BUILDINGS[o.bldg.b]?.interior || []).filter(it => inst?.interior[it.item]).map(it => it.item);
  return `驻${o.bldg.b}${circ(o.bldg.idx)}${eq.length ? "：" + eq.join("/") : ""}`;
}
/* 解散两步确认：首点布防 2.5s，再点执行（审计：误点毁树无确认） */
const armedDel = ref("");
let delTimer = null;
function askDel(id) {
  if (armedDel.value === id) { clearTimeout(delTimer); armedDel.value = ""; delOrg(id); return; }
  armedDel.value = id;
  clearTimeout(delTimer);
  delTimer = setTimeout(() => armedDel.value = "", 2500);
}

</script>

<template>
  <div id="orgCols">
    <div class="ocol" v-for="(col, ci) in columns" :key="ci">
      <div v-for="o in col.orgs" :key="o.id" class="card" :data-org="o.id"
           :class="{ hall: o.kind === 'hall', sel: S.sel === o.id && !S.selSlot }">
        <div class="hd" :title="bldgTitle(o)" @click="select(o.id)">
          <span>{{ o.name }}</span><span class="tier">L{{ o.tier }}</span><span v-if="o.trainLv" class="tier">训{{ ["Ⅰ","Ⅱ","Ⅲ","Ⅳ","Ⅴ","Ⅵ","Ⅶ","Ⅷ"][o.trainLv - 1] }}</span>
          <span class="sub">{{ o.kind === "hall" ? "根节点" :
            (host[o.id] ? "入驻·" + host[o.id].fn + "槽" : "未入驻") }}{{ o.bldgType
              ? (o.bldg ? " · 驻" + o.bldg.b + circ(o.bldg.idx) : " · 缺" + o.bldgType)
              : "" }}</span>
          <span v-if="stallInfo(o)" class="stall" :title="stallInfo(o)">⏸</span>
          <span class="mem">在编 {{ membersOf(o) }}</span>
          <button v-if="o.kind !== 'hall'" class="del warn"
                  :title="armedDel === o.id ? '再点一次确认解散（人员回待业）' : '解散组织（点两次确认）'"
                  @click.stop="askDel(o.id)">{{ armedDel === o.id ? "确认？" : "×" }}</button>
        </div>
        <div v-for="(slot, fn) in o.slots" :key="fn" class="slotwrap">
          <div class="srow"
               :class="{ locked: isLocked(o, slot), sel: S.sel === o.id && S.selSlot === fn }"
               @click="clickSlot(o, fn, slot)">
            <span class="fn" :class="'p-' + (slot.def.pos || 'run')"
                  :title="POS_NAME[slot.def.pos || 'run'] + (slot.def.lead ? '｜★士官长——本组织主管岗（在此岗的人兼任主管，自己也干活，裁决50）' : '') + '｜' + (slot.def.role || '')">{{ slot.def.lead ? "★" : "" }}{{ fn }}</span>
            <span v-if="slot.def.homog" class="cnt">{{ slot.persons.length }}/{{ slotCap(o, slot) }}</span>
            <span v-else-if="slot.def.step !== undefined && slot.persons.length" class="cnt">{{ slot.persons.length }}人</span>   <!-- 工序槽一设备多班：n:1 非工位上限 -->
            <template v-if="slot.persons.length || slot.institution">
              <span v-for="c in chipsOf(slot)" :key="c.label" class="chip" :title="c.title">{{ c.label }}</span>
              <!-- 机构入驻：显示组织本体＋其长官（长官＝本组织在上级槽位中的代表，桥接两级） -->
              <template v-if="slot.institution">
                <span class="chip orgchip" :title="orgChipTitle(slot.institution)">{{ S.orgs[slot.institution]?.name || "?" }}</span>
                <span v-if="leadChip(slot.institution)" class="chip leadchip"
                      :class="{ empty: leadChip(slot.institution).empty }"
                      :title="leadChip(slot.institution).title">{{ leadChip(slot.institution).label }}</span>
              </template>
            </template>
            <span v-else class="chip empty">空槽</span>
            <!-- 移调动效：目标槽半透明人名+慢速圈 -->
            <span v-for="(b, i) in borrowsOf(o.id).filter(x => x.to === fn)" :key="'g' + i" class="ghostbox">
              <span>{{ chipName(o.slots[b.from]?.persons[0]) }}↦</span><span class="spin"></span>
            </span>
            <span v-if="slot.def.step !== undefined && o.steps[slot.def.step]?.wip" class="wip">
              {{ o.steps[slot.def.step].wip }} {{ (wipOf(o)[o.steps[slot.def.step].wip] || 0).toFixed(1) }}
            </span>
            <span v-if="slot.persons.length" class="spin"
                  :class="{ paused: borrowsOf(o.id).filter(x => x.from === fn).length >= slot.persons.length }"></span>
            <span v-if="taskOf(o.id, fn)" class="wip" :title="'筹建中——经办人读条，完成转任主管（裁决47/48）'">
              筹建{{ taskOf(o.id, fn).name }} {{ Math.floor(100 * taskOf(o.id, fn).prog / taskOf(o.id, fn).need) }}%</span>
            <span v-if="isLocked(o, slot)" class="need">
              需{{ slot.def.req.b }}{{ slot.def.req.item ? "·" + slot.def.req.item : "" }}
            </span>
            <span class="par">
              <template v-if="slot.def.terrain">{{ slot.def.terrain }}·{{ slotProduct(slot) }}</template>
              <template v-else-if="slot.def.step !== undefined && o.steps[slot.def.step]">{{ stepDesc(o.steps[slot.def.step]) }}</template>
              <template v-else-if="slot.def.role">{{ slot.def.role.slice(0, 14) }}</template>
            </span>
            <button v-if="!slot.institution && buildCands(o, fn).length" class="mk"
                    title="构筑本槽的子组织（结构操作——业务面板不承担）"
                    @click.stop="buildOpen = buildOpen === buildKey(o, fn) ? '' : buildKey(o, fn)">＋</button>
          </div>
          <!-- 筹建候选（组织卡上的结构操作，不在业务面板里） -->
          <div v-if="buildOpen === buildKey(o, fn)" class="bpop" @click.stop>
            <span class="bt">构筑{{ slot.persons.length ? "（经办人读条 3 时）" : "：槽内先放人" }}</span>
            <button v-for="nm in buildCands(o, fn)" :key="nm"
                    :disabled="!slot.persons.length || !!createBlocked(nm)"
                    :title="createBlocked(nm) || (slot.persons.length ? nm + '——读条 3 时建成，经办人转任主管' : '槽内先放人')"
                    @click="startOrgTask(o.id, fn, nm); buildOpen = ''">＋{{ nm }}</button>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
#orgCols { flex: 1; display: flex; align-items: flex-start; overflow-x: auto; overflow-y: auto;
           padding: 10px 16px 20px 10px; position: relative; }   /* 右 16px：给 9px 滚动条让位，末列卡头不再被遮压截断 */
.ocol { flex: none; width: 262px; display: flex; flex-direction: column; gap: 10px; z-index: 2; }
.ocol + .ocol { border-left: 1px solid var(--line); padding-left: 12px; margin-left: 10px; }
.card { background: var(--panel2); border: 1px solid var(--line); border-radius: 9px;
        box-shadow: 0 2px 8px #0006; overflow: hidden; flex: none; }
.card.sel { border-color: var(--acc); }
.card.hall { border-color: var(--warn); }
.card .hd { display: flex; align-items: center; gap: 6px; padding: 5px 9px; height: 32px;
            border-bottom: 1px solid var(--line); font-weight: 600; font-size: 12px; cursor: pointer;
            white-space: nowrap; overflow: hidden; }
.card .hd:hover { background: #ffffff07; }
.card .hd .tier { color: var(--dim); font-size: 10.5px; font-weight: 400; }
.card .hd > span:first-child { flex: none; }   /* 卡名不收缩，溢出让给 sub */
.card .hd .sub { color: #9aa4bb; font-size: 10.5px; font-weight: 400;
                 margin-left: auto; flex: 1 1 auto; min-width: 0;
                 text-align: right; overflow: hidden; text-overflow: ellipsis; }   /* 长入驻串优雅省略，不再静默截断 */
.card .hd .mem { color: var(--fg); font-size: 10.5px; font-weight: 400; opacity: .8;
                 font-variant-numeric: tabular-nums; flex: none; }
.card .hd .stall { color: var(--warn); font-size: 11px; cursor: help; }
.card .hd .del { visibility: hidden; padding: 1px 7px; font-size: 10px; }
.card .hd:hover .del { visibility: visible; }
.srow { display: flex; align-items: center; gap: 5px; padding: 0 9px; height: 24px; border-radius: 5px;
        font-size: 11.5px; cursor: pointer; white-space: nowrap; overflow: hidden; }
.srow:hover { background: #ffffff08; }
.srow.sel { background: #4f8cff22; }
.srow.locked { opacity: .55; }
.srow .fn { flex: none; border-radius: 5px; padding: 1px 7px; font-size: 11px; }
.fn.p-must { background: #59323f; color: #f0c0cd; }
.fn.p-semi { background: #595032; color: #f0e2bc; }
.fn.p-gain { background: #1f5c3e; color: #b8ecd0; }
.srow .cnt { color: var(--dim); }
.srow .par { color: var(--dim); font-size: 10.5px; margin-left: auto; overflow: hidden;
             text-overflow: ellipsis; }
.srow .need { color: var(--bad); font-size: 10.5px; }
.srow .wip { color: var(--flow); font-size: 10.5px; }
/* 结构操作：槽行小＋与候选popover（业务面板不承担建组织） */
.srow .mk { flex: none; padding: 0 4px; font-size: 10px; border-radius: 4px; opacity: .45; }
.srow:hover .mk { opacity: 1; }
.slotwrap { position: relative; }
.bpop { position: absolute; right: 8px; top: 26px; z-index: 6; display: flex; flex-wrap: wrap; gap: 4px;
        background: #202838; border: 1px solid var(--line2); border-radius: 6px; padding: 4px 6px;
        box-shadow: 0 6px 18px #0009; }
.bpop .bt { width: 100%; color: var(--dim); font-size: 9.5px; }
.bpop button { padding: 1px 7px; font-size: 10.5px; }
</style>
