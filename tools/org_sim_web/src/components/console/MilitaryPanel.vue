<script setup>
import { computed } from "vue";
import * as simApi from "../../sim.js";
import { S, ORG_PANELS, idle, membersOf, staffed, conscriptFolk, disbandMilitia,
         toggleMobilized, orgMods, orgEquip, militiaCap, slotCap } from "../../sim.js";

/* 常备军业务面板：只放军事职能控件与业务数字。
   人事（谁在哪个槽）与组织结构操作都留在组织卡，这里只报岗位态与效果。
   军械磨损是物理 sink：常备兵役才累积，兵营装兵器架则换装周期拉长。 */
const props = defineProps({ org: { type: Object, required: true } });

/* 换装阈值以 sim 为单一真相源：另一代理若补出磨损阈值导出则直取；
   未导出时按 advance() 的同一条物理口径兜底（装兵器架 200 时/换，未装 150）——
   只在这一处落兜底，面板里不另立第二套规则 */
function wearSpanOf(army) {
  for (const name of ["swordWearSpan", "swordWearMax", "wearSpan", "wearMaxOf"])
    if (typeof simApi[name] === "function") return simApi[name](army);
  for (const name of ["SWORD_WEAR_SPAN", "SWORD_WEAR_MAX"])
    if (Number.isFinite(simApi[name])) return simApi[name];
  return orgEquip(army, "兵器架") ? 200 : 150;
}

/* 同名多槽（哨卫×2）按 def.fn 聚合：军种面板报的是职责态，不是槽位键 */
const slotsOf = fn => Object.values(props.org.slots).filter(sl => sl.def.fn === fn);
const countOf = fn => slotsOf(fn).reduce((a, sl) => a + sl.persons.length, 0);
const capOf = fn => slotsOf(fn).reduce((a, sl) => a + slotCap(props.org, sl), 0);
/* 在岗＝槽内有人，或机构入驻且其有在编（放人=放机构，同一效果——裁决49） */
const dutyOf = fn => slotsOf(fn).some(sl =>
  sl.persons.length > 0 ||
  (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0));

const members = computed(() => membersOf(props.org));
const militia = computed(() => (S.conscript || []).length);
const militiaMax = computed(() => militiaCap());
const swords = computed(() => S.res["铁剑"] || 0);
const wearMax = computed(() => wearSpanOf(props.org));
const wearNow = computed(() => S.wear.sword || 0);
const wearPct = computed(() => Math.min(100, 100 * wearNow.value / Math.max(1, wearMax.value)));
const career = computed(() => props.org.settings["兵役制度"] === "常备兵役");
/* 动员令的签发权：全城任一「军事」槽在编（市政厅军事槽或常备军军事槽） */
const hasCmd = computed(() => Object.values(S.orgs).some(o => staffed(o, "军事")));
const quaStaffed = computed(() => dutyOf("军需"));
const mods = computed(() => orgMods(props.org));
const dutyPanel = computed(() => (ORG_PANELS["常备军"] || []).find(o => o.key === "兵役制度") || null);

/* 征召集结条件：名册未满 + 有可征的待业村民 */
const conscriptWhy = computed(() => {
  if (militia.value >= militiaMax.value)
    return `民兵已满编 ${militiaMax.value} 人（上限＝10+5×哨卫在编）——增设哨卫才能扩编`;
  if (!idle().some(p => p.folk)) return "无待业村民可征召——等移民或从别岗撤人";
  return "";
});
const mobTitle = computed(() => {
  if (!hasCmd.value) return "无军事岗在编——无人领军，动员令不下（市政厅军事槽或常备军军事槽放人）";
  if (S.mobilized) return "解除动员，回到生产";
  return career.value ? "常备兵役：职业兵动员，生产照转" : "动员兵役：战时集结，产率减半";
});
/* 换装失败的两个物理缺口：经办人（军需）与实物（铁剑）。
   sim 的呈报流只在磨损到点时报；面板提前把因果摆出来，不叠加惩罚 */
const warnings = computed(() => {
  if (!career.value) return [];
  const out = [];
  if (!quaStaffed.value) out.push("军需岗空缺：磨损到点换装没人办，领用失败");
  if (swords.value < 1) out.push("库中铁剑 0：磨损到点换装失败——锻造坊该开工了");
  return out;
});
const slotRows = computed(() => [
  { fn: "军事", n: countOf("军事"), cap: capOf("军事"), on: dutyOf("军事"),
    text: "在编即可动员" },
  { fn: "军需", n: countOf("军需"), cap: capOf("军需"), on: dutyOf("军需"),
    text: dutyOf("军需") ? "换装领用有人办" : "换装领用没人办" },
  { fn: "哨卫", n: countOf("哨卫"), cap: capOf("哨卫"), on: countOf("哨卫") > 0,
    text: `民兵上限 +5/人（现 ${militiaMax.value}）` },
  { fn: "训练", n: countOf("训练"), cap: capOf("训练"), on: dutyOf("训练"),
    text: "可入驻训练营" },
]);
</script>

<template>
  <div class="panel">
    <!-- KPI：兵力/名册/军械实物/磨损/动员态 -->
    <div class="kpis">
      <div class="kpi" title="在编＝各槽人数合计（军事/军需/哨卫/训练）">
        <span class="kt">常备军</span>
        <b class="kv">{{ members }}<small> 人</small></b>
      </div>
      <div class="kpi" :title="`民兵上限＝10+5×哨卫在编（现 ${militiaMax}）——哨卫每人在编 +5`">
        <span class="kt">民兵</span>
        <b class="kv">{{ militia }}<small> / {{ militiaMax }}</small></b>
      </div>
      <div class="kpi" title="成军军械储备，也是换装领用的实物消耗">
        <span class="kt">铁剑库存</span>
        <b class="kv" :class="{ bad: career && !swords }">{{ Math.floor(swords) }}<small> 柄</small></b>
      </div>
      <div class="kpi" :title="career
          ? `常备兵役每 ${wearMax} 时换装 1 柄铁剑（兵营装兵器架则周期拉长）`
          : '动员兵役不操练——磨损只在常备兵役累积'">
        <span class="kt">军械磨损</span>
        <b class="kv">{{ Math.floor(wearNow) }}<small> / {{ wearMax }} 时</small></b>
        <div class="bar"><i :class="{ mid: wearPct > 75 }" :style="{ width: wearPct + '%' }"></i></div>
      </div>
      <div class="kpi" :title="mobTitle">
        <span class="kt">动员状态</span>
        <b class="kv" :class="{ warn: S.mobilized }">{{ S.mobilized ? "战备中" : "平时" }}</b>
      </div>
    </div>

    <!-- 控件：征召/遣散/动员 + 兵役制度（组织运行设定，效果写在选项 title 里） -->
    <div class="ctlbar">
      <button class="mini" :disabled="!!conscriptWhy" :title="conscriptWhy || '把待业村民编入民兵名册——不占待业，可遣散'"
              @click="conscriptFolk()">征召</button>
      <button class="mini" :disabled="!militia" :title="militia ? '解散民兵名册，全员回待业' : '民兵名册为空——先征召'"
              @click="disbandMilitia()">遣散</button>
      <button class="mini" :class="{ on: S.mobilized }" :disabled="!hasCmd" :title="mobTitle"
              @click="toggleMobilized()">{{ S.mobilized ? "解除动员" : "动员" }}</button>
      <template v-if="dutyPanel">
        <span class="sep"></span>
        <span class="lbl">{{ dutyPanel.key }}</span>
        <button v-for="ch in dutyPanel.choices" :key="ch[0]" class="mini"
                :class="{ on: props.org.settings[dutyPanel.key] === ch[0] }" :title="ch[1]"
                @click="props.org.settings[dutyPanel.key] = ch[0]">{{ ch[0] }}</button>
      </template>
    </div>

    <!-- 常备兵役的换装断点：军需无人 / 无剑，磨损到点就是空报 -->
    <div v-if="warnings.length" class="badline">
      ⚠ 常备兵役换装失败风险：{{ warnings.join("；") }}
    </div>

    <!-- 岗位状态：在编与否 + 该岗提供的效果 -->
    <div class="slotlist">
      <div v-for="r in slotRows" :key="r.fn" class="srow" :class="{ off: !r.on }">
        <i class="dot" :class="{ on: r.on }"></i>
        <b class="fn">{{ r.fn }}</b>
        <span class="cnt">{{ r.n }}/{{ r.cap }}</span>
        <span class="eff">{{ r.text }}</span>
      </div>
    </div>

    <!-- 加成核对：与 advance 同源的乘区/设备清单（orgMods），on=当前吃到 -->
    <div class="modline">
      <span class="sk">加成</span>
      <span v-for="m in mods" :key="m.fn + '|' + m.text" class="mod" :class="{ off: !m.on }"
            :title="m.text">{{ m.on ? "●" : "○" }} {{ m.text }}</span>
    </div>

    <div class="note">民兵名册在组织页右栏——本面板只给计数；征召/遣散在此下达。</div>
  </div>
</template>

<style scoped>
/* 扁平机台：小标题一行，数字 tabular-nums，控件与状态行平铺 */
.panel { display: flex; flex-direction: column; gap: 6px; padding: 10px 12px; min-width: 520px; max-width: 900px; }
.kpis { display: flex; gap: 6px; flex-wrap: wrap; }
.kpi { flex: 1 1 0; min-width: 92px; background: #1d2331; border: 1px solid var(--line);
       border-radius: 8px; padding: 5px 8px 6px; font-size: 10.5px; }
.kt { display: block; color: var(--dim); font-size: 10px; line-height: 1.3; }
.kv { display: block; font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums;
      line-height: 1.35; }
.kv small { font-size: 10px; font-weight: 400; color: var(--dim); }
.kv.warn { color: var(--warn); }
.kv.bad { color: var(--bad); }
.bar { height: 6px; margin-top: 3px; background: #12161e; border: 1px solid var(--line);
       border-radius: 3px; overflow: hidden; }
.bar i { display: block; height: 100%; background: var(--acc); }
.bar i.mid { background: var(--warn); }
.ctlbar { display: flex; align-items: center; gap: 4px; flex-wrap: wrap; }
.ctlbar .sep { width: 1px; height: 14px; background: var(--line2); margin: 0 5px; }
.lbl { color: var(--dim); font-size: 10px; margin-right: 2px; }
.mini { height: 20px; padding: 0 8px; font-size: 10px; border-radius: 5px; }
.mini.on { background: #2c4d8f; border-color: #4368b8; color: #fff; }
.badline { color: var(--bad); font-size: 10.5px; line-height: 1.45;
           border: 1px solid #5c2f2f; border-radius: 8px; padding: 4px 8px; background: #2a1c1e; }
.slotlist { display: flex; flex-direction: column; gap: 3px; }
.srow { display: flex; align-items: center; gap: 7px; background: #1d2331;
        border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; font-size: 10.5px; }
.srow.off { opacity: .62; }
.dot { width: 6px; height: 6px; border-radius: 50%; flex: none; background: #39424f; }
.dot.on { background: #7fd8a8; }
.srow .fn { flex: none; min-width: 34px; }
.srow .cnt { flex: none; color: var(--dim); font-variant-numeric: tabular-nums; }
.srow .eff { color: var(--dim); }
.modline { display: flex; flex-wrap: wrap; align-items: baseline; gap: 4px 10px; font-size: 9.5px; }
.modline .sk { color: var(--faint); }
.mod { color: #b8ecd0; }
.mod.off { color: var(--faint); }
.note { color: var(--faint); font-size: 9.5px; line-height: 1.45; }
</style>
