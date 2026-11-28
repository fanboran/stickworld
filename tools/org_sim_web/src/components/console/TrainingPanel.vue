<script setup>
import { computed } from "vue";
import { S, ARTS, person, membersOf, staffed, orgEquip, trainingSpeed, slotCap } from "../../sim.js";

/* 训练营业务面板：教官/器材/场地三项前提 + 受训编制与目标。
   训练是组织对组织（04 §三）：进度记在受训组织上，100 点结业；
   教官不会的艺教不了，无教官/无木人桩停摆但进度保留。 */
const props = defineProps({ org: { type: Object, required: true } });

const ATTRS = [["str", "力量"], ["int", "智力"], ["agi", "敏捷"], ["cft", "灵巧"], ["cmd", "组织"]];
const ROMAN = ["Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ", "Ⅵ", "Ⅶ", "Ⅷ"];

const teachers = computed(() => props.org.slots["教官"]?.persons || []);
const teacherCap = computed(() => props.org.slots["教官"] ? slotCap(props.org, props.org.slots["教官"]) : 4);
const teacherSkills = computed(() => {
  const set = new Set();
  for (const pid of teachers.value) for (const a of (person(pid)?.skills || [])) set.add(a);
  return set;
});
const teacherHas = a => teacherSkills.value.has(a);

/* 受训组织与目标都写在营地 settings 里（存档字段）；目标技能须教官会 */
const traineeId = computed({
  get: () => {
    const id = props.org.settings["受训组织"];
    return id && S.orgs[id] ? id : "";   // 受训组织被解散＝下拉回空
  },
  set: v => { props.org.settings["受训组织"] = v || ""; },
});
const trainee = computed(() => (traineeId.value ? S.orgs[traineeId.value] || null : null));
const goal = computed({
  get: () => props.org.settings["训练目标"] || "属性·cft",
  set: v => {
    props.org.settings["训练目标"] = v;
    if (trainee.value) trainee.value.trainProg = 0;   // 换课目＝进度清零（进度挂在受训组织上）
  },
});
const goalOk = computed(() => {
  if (!goal.value.startsWith("技能·")) return true;
  return teacherHas(goal.value.slice(3));
});

/* 受训编制 tier 不得高于训练营 tier+1（组织对组织的施训口径；sim 未设硬校验，UI 侧过滤并说明） */
const tierLimit = computed(() => (props.org.tier ?? 1) + 1);
const candidates = computed(() => S.order
  .map(id => S.orgs[id])
  .filter(x => x && x.id !== props.org.id && x.kind !== "hall" && (x.tier ?? 1) <= tierLimit.value));

const speed = computed(() => trainingSpeed(props.org));
const prog = computed(() => Math.max(0, trainee.value?.trainProg || 0));
const progPct = computed(() => Math.min(100, prog.value));
const lvText = n => n > 0 ? ("训" + (ROMAN[n - 1] || n)) : "未训";

/* 停摆原因按前提链给：教官→木人桩→受训组织→技能可否教 */
const halt = computed(() => {
  if (!teachers.value.length) return "无教官——训练停摆（进度保留）";
  if (!orgEquip(props.org, "木人桩")) return "训练场未装木人桩——教官不施训（进度保留）";
  if (!trainee.value) return "未选受训组织——施训无对象";
  if (!goalOk.value) return `教官无人会「${goal.value.slice(3)}」——教不了（进度保留）`;
  return "";
});
const speedTitle = computed(() => halt.value
  || `4 点/人时 × 教官 ${teachers.value.length} 人 × cmd × 受训在编 int × 场地加成${S.mobilized ? "（动员中：×0.5，常备兵役不减）" : ""}`);
</script>

<template>
  <div class="panel">
    <!-- KPI：三个前提 + 两件场地器材 + 当前速率 -->
    <div class="kpis">
      <div class="kpi" title="教官施训须训练场装木人桩；4 点/人时基线，带兵吃 cmd">
        <span class="kt">教官</span>
        <b class="kv" :class="{ bad: !teachers.length }">{{ teachers.length }}<small> / {{ teacherCap }}</small></b>
      </div>
      <div class="kpi" title="训练管理在编：训练 +10%">
        <span class="kt">训练管理</span>
        <b class="kv" :class="{ dim: !staffed(props.org, '训练管理') }">{{ staffed(props.org, "训练管理") ? "在" : "缺" }}</b>
      </div>
      <div class="kpi" title="器材管理在编：训练 +20%">
        <span class="kt">器材管理</span>
        <b class="kv" :class="{ dim: !staffed(props.org, '器材管理') }">{{ staffed(props.org, "器材管理") ? "在" : "缺" }}</b>
      </div>
      <div class="kpi" title="教官施训的实物前提：无桩则教官不生效">
        <span class="kt">木人桩</span>
        <b class="kv" :class="{ bad: !orgEquip(props.org, '木人桩') }">{{ orgEquip(props.org, "木人桩") ? "装" : "缺" }}</b>
      </div>
      <div class="kpi" title="靶场合训：训练提速 10%">
        <span class="kt">靶场</span>
        <b class="kv" :class="{ dim: !orgEquip(props.org, '靶场') }">{{ orgEquip(props.org, "靶场") ? "装" : "缺" }}</b>
      </div>
      <div class="kpi" :title="speedTitle">
        <span class="kt">训练速度</span>
        <b class="kv" :class="{ bad: !speed }">{{ speed.toFixed(1) }}<small> /时</small></b>
      </div>
    </div>

    <!-- 受训编制与目标：tier 过滤在 UI 说明，技能项不会即禁用 -->
    <div class="ctlbar">
      <label class="field">
        <span class="lbl">受训组织</span>
        <select v-model="traineeId" class="tsel"
                :title="`排除本营与市政厅；受训编制 tier 不高于本营+1（≤ L${tierLimit}）`">
          <option value="">受训组织…</option>
          <option v-for="x in candidates" :key="x.id" :value="x.id">
            {{ x.name }}（L{{ x.tier ?? 1 }} · 在编 {{ membersOf(x) }}）
          </option>
        </select>
      </label>
      <label class="field">
        <span class="lbl">训练目标</span>
        <select v-model="goal" class="tsel">
          <optgroup label="属性 +1">
            <option v-for="[k, n] in ATTRS" :key="k" :value="'属性·' + k">{{ n }} +1</option>
          </optgroup>
          <optgroup label="技能（教官须会）">
            <option v-for="a in ARTS" :key="a" :value="'技能·' + a" :disabled="!teacherHas(a)"
                    :title="teacherHas(a) ? '教官会该手艺' : '教官无人会该手艺——教不了'">
              {{ a }}{{ teacherHas(a) ? "" : "（教官不会）" }}
            </option>
          </optgroup>
        </select>
      </label>
      <span v-if="!candidates.length" class="empty">无可受训编制——tier 不高于 L{{ tierLimit }} 才有资格</span>
    </div>

    <!-- 受训组织状态：名字/tier/在编/训练等级（进度条读它的 trainProg） -->
    <div v-if="trainee" class="trow">
      <b class="tn">{{ trainee.name }}</b>
      <span class="tag">L{{ trainee.tier ?? 1 }}</span>
      <span class="tag">在编 {{ membersOf(trainee) }}</span>
      <span class="tag">训练等级 {{ lvText(trainee.trainLv) }}</span>
      <span class="tag dim" v-if="(trainee.tier ?? 1) > tierLimit">tier 超过本营+1</span>
    </div>
    <div v-else class="empty">未选受训组织——从下拉选择一条编制；受训组织被解散时下拉自动回空。</div>

    <!-- 训练进度：100 点一结业；停摆时进度条原地保留 -->
    <div class="progbox">
      <div class="plabel">
        <span>训练进度</span>
        <b>{{ Math.floor(prog) }} / 100 点</b>
      </div>
      <div class="bar"><i :class="{ mid: progPct >= 75 }" :style="{ width: progPct + '%' }"></i></div>
      <div v-if="halt" class="halt">⚠ {{ halt }}</div>
    </div>

    <div class="note">
      100 点结业：属性 +1（钳 0~10，已满级者不计）或全员习得所选技能；无教官停摆，进度保留。
      技能目标须教官会——不会的选项禁用。
    </div>
  </div>
</template>

<style scoped>
/* 扁平机台：KPI 小格 + 一行两个下拉 + 进度量条 */
.panel { display: flex; flex-direction: column; gap: 6px; padding: 10px 12px; min-width: 520px; max-width: 900px; }
.kpis { display: flex; gap: 6px; flex-wrap: wrap; }
.kpi { flex: 1 1 0; min-width: 82px; background: #1d2331; border: 1px solid var(--line);
       border-radius: 8px; padding: 5px 8px 6px; font-size: 10.5px; }
.kt { display: block; color: var(--dim); font-size: 10px; line-height: 1.3; }
.kv { display: block; font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums; line-height: 1.35; }
.kv small { font-size: 10px; font-weight: 400; color: var(--dim); }
.kv.dim { color: var(--dim); }
.kv.bad { color: var(--bad); }
.ctlbar { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
.field { display: inline-flex; align-items: center; gap: 5px; }
.lbl { color: var(--dim); font-size: 10px; }
.tsel { font-size: 10.5px; padding: 2px 6px; max-width: 260px; }
.trow { display: flex; align-items: baseline; gap: 7px; background: #1d2331;
        border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; font-size: 10.5px; }
.trow .tn { font-size: 11.5px; }
.tag { color: var(--dim); font-size: 10px; }
.tag.dim { color: var(--faint); }
.progbox { display: flex; flex-direction: column; gap: 4px; background: #1d2331;
           border: 1px solid var(--line); border-radius: 8px; padding: 5px 8px 6px; }
.plabel { display: flex; align-items: baseline; justify-content: space-between; font-size: 10.5px; color: var(--dim); }
.plabel b { color: var(--fg); font-variant-numeric: tabular-nums; }
.bar { height: 6px; background: #12161e; border: 1px solid var(--line); border-radius: 3px; overflow: hidden; }
.bar i { display: block; height: 100%; background: var(--acc); }
.bar i.mid { background: var(--warn); }
.halt { color: var(--warn); font-size: 10px; line-height: 1.4; }
.empty { color: var(--faint); font-size: 10px; line-height: 1.45; }
.note { color: var(--faint); font-size: 9.5px; line-height: 1.45; }
</style>
