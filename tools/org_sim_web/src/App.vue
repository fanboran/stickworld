<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from "vue";
import { S, advance, loadDemo, reset, saveState, clearSave, tabUnlocked } from "./sim.js";
import TopBar from "./components/TopBar.vue";
import OrgPage from "./components/OrgPage.vue";
import CityPage from "./components/CityPage.vue";
import Warehouse from "./components/Warehouse.vue";
import Overview from "./components/Overview.vue";

const page = ref(localStorage.getItem("orgsim.tab") || "org");   // org=组织 / city=建筑 / wh=仓库 / ov=总览（页签记忆）
if (!tabUnlocked(page.value)) page.value = "org";   // 记忆的页签已锁（新局/重开）→ 回组织页
watch(() => tabUnlocked(page.value), ok => { if (!ok) page.value = "org"; });   // 在编撤空时锁页即回退
watch(page, p => localStorage.setItem("orgsim.tab", p));

/* ── 设置面板（原「参数」）：模拟参数 / 开局 两组 ── */
const showKnobs = ref(false);
const seedIn = ref("");   // 按种子重开：留档 seed 可复现初始布局
const KNOB_LABELS = { gather: "采集/人时", deptGather: "兜底采集/人时", haul: "搬运/人时",
                      craft: "工序/人时", uninfo: "未通报折扣", buf: "场地堆上限", cap: "单座仓库容量" };
const KNOB_DEFAULTS = { gather: 0.8, deptGather: 0.4, haul: 1.2, craft: 0.6, uninfo: 0.5, buf: 40, cap: 600 };
function restoreKnobs() { Object.assign(S.knobs, KNOB_DEFAULTS); }   // 就地改值：sim 各处读的是同一 S.knobs 引用
/* 两步确认：第一下按钮换文案，2.5 秒内第二下才执行——重开/载样板都是毁档级操作 */
const pending = ref("");   // "" / seed / demo
let pendingTimer = null;
function confirmAction(key, fn) {
  if (pending.value === key) {
    clearTimeout(pendingTimer);
    pending.value = "";
    fn();
  } else {
    clearTimeout(pendingTimer);
    pending.value = key;
    pendingTimer = setTimeout(() => pending.value = "", 2500);
  }
}
function reopenSeed() {
  confirmAction("seed", () => {
    const n = Number(seedIn.value);
    clearSave();   // 重开＝换新局：旧档一并清掉，免得刷新时又回到重开前的局面
    reset(Number.isFinite(n) && n > 0 ? n : undefined);
    page.value = "org";   // 重开回组织页（其余页会因槽位撤空而锁）
  });
}
function loadDemoConfirm() { confirmAction("demo", () => loadDemo()); }

/* ── 时钟与自动存档 ── */
let timer = null, saveTimer = null;
const savedAt = ref(0), savedHour = ref(0);   // 最近一次自动存档的墙钟 / 游戏时（状态栏「已存」用）
function autoSave() {
  if (S.hours <= 0) return;   // 新局还没推进过：不落档（与原有行为一致）
  saveState();
  savedAt.value = Date.now();
  savedHour.value = S.hours;
}
const saveText = computed(() => {
  if (!savedAt.value) return "尚未存档";
  const ago = Math.max(0, S.hours - savedHour.value);   // 距存档的游戏时（暂停时不动）
  if (ago < 1) {                                        // 不足 1 游戏时＝刚存过：给墙钟精确时刻
    const d = new Date(savedAt.value), pad = n => String(n).padStart(2, "0");
    return `已存 ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
  }
  return `已存 ${Math.floor(ago)} 时前`;
});
const saveHint = "存档状态：自动存档每 30 秒一次（开局推进后才存）；相对时长按游戏时计，暂停时不动";
const clockText = computed(() =>
  `第${Math.floor(S.hours / 24) + 1}天 ${S.hours.toFixed(1)}时 · ${S.speed === 0 ? "暂停" : S.speed + "×"}`);

/* ── 键盘：空格暂停/恢复（记住上次倍速）、1/2/3＝1×/10×/100× ── */
const lastSpeed = ref(10);   // 空格恢复的目标倍速（随玩家实际选速更新）
watch(() => S.speed, v => { if (v > 0) lastSpeed.value = v; });
const typing = e => {
  const el = e.target;
  return !!el && (["INPUT", "SELECT", "TEXTAREA"].includes(el.tagName) || el.isContentEditable);
};
function onKey(e) {
  if (e.repeat || e.ctrlKey || e.metaKey || e.altKey) return;   // 组合键留给浏览器/系统
  if (typing(e)) return;   // 输入框里敲空格/数字是打字，不是快捷键
  if (e.code === "Space") {
    e.preventDefault();   // 顺带挡掉「焦点在按钮时空格触发点击」的副作用
    S.speed = S.speed > 0 ? 0 : (lastSpeed.value || 10);
    return;
  }
  const sp = { "1": 1, "2": 10, "3": 100 }[e.key];
  if (sp) S.speed = sp;
}

/* ── 底部事件流（裁决58：事件归底部流）：常驻最新一条 + 可展开最近 80 条 ── */
const drawer = ref(false);
const latest = computed(() => S.feed[S.feed.length - 1] || null);
const recent = computed(() => S.feed.slice(-80).reverse());   // 抽屉：最近 80 条，最新在上

/* 就地 toast：feed 最新一条浮层 3s（UI 规范 T_TOAST）——与状态栏分工：状态栏常驻，toast 只做即时浮层 */
const toast = ref(null);
let toastTimer = null;
watch(() => S.feed.length, () => {
  const f = S.feed[S.feed.length - 1];
  if (!f) return;
  toast.value = f;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.value = null, 3000);
});

onMounted(() => {
  timer = setInterval(() => {
    if (S.speed > 0) advance(0.1 * S.speed);   // 时钟在 advance 内自增（与 __sim.advance 直驱同一口径）
  }, 100);
  saveTimer = setInterval(autoSave, 30000);   // 自动存档
  window.addEventListener("beforeunload", saveState);
  window.addEventListener("keydown", onKey);
});
onUnmounted(() => {
  clearInterval(timer); clearInterval(saveTimer);
  clearTimeout(toastTimer); clearTimeout(pendingTimer);
  window.removeEventListener("beforeunload", saveState);
  window.removeEventListener("keydown", onKey);
});
</script>

<template>
  <div id="shell">
    <TopBar :page="page" @go="p => page = p" @knobs="showKnobs = !showKnobs" />
    <!-- 设置面板：模拟参数（即时生效，可恢复默认）与开局（seed 重开 / 完全体样板，均两步确认） -->
    <div v-if="showKnobs" id="knobs">
      <div class="krow">
        <span class="kgroup">模拟参数</span>
        <span class="knob" v-for="(v, key) in S.knobs" :key="key">
          {{ KNOB_LABELS[key] }}
          <input type="number" step="0.05" v-model.number="S.knobs[key]">
        </span>
        <button title="恢复 7 项模拟参数为默认值（不改 seed，不动存档）" @click="restoreKnobs">恢复默认</button>
      </div>
      <div class="krow">
        <span class="kgroup">开局</span>
        <span class="knob">本局 seed {{ S.seed }}
          <input type="number" v-model.number="seedIn" placeholder="留档 seed">
          <button :class="{ warn: pending === 'seed' }"
                  :title="pending === 'seed' ? '再点一次确认：按该 seed 重开（2.5 秒内有效）'
                         : '按留档 seed 重开：需二次确认，重开后回组织页'"
                  @click="reopenSeed">{{ pending === "seed" ? "确认重开？" : "按 seed 重开" }}</button>
        </span>
        <button class="warn"
                :title="pending === 'demo' ? '再点一次确认：载入完全体样板（2.5 秒内有效）'
                       : '载入完全体展示样板（会覆盖当前局面）：需二次确认'"
                @click="loadDemoConfirm">{{ pending === "demo" ? "确认载入？" : "载入完全体样板" }}</button>
      </div>
    </div>
    <OrgPage v-if="page === 'org'" />
    <CityPage v-else-if="page === 'city'" />
    <Warehouse v-else-if="page === 'wh'" />
    <Overview v-else-if="page === 'ov'" />

    <!-- 事件抽屉：最近 80 条，最新在上；点条目不产生操作 -->
    <div v-if="drawer" id="drawer">
      <div class="dhead">
        事件记录 · 最近 {{ recent.length }} 条（最新在上）
        <button @click="drawer = false">收起</button>
      </div>
      <div class="dlist">
        <div v-for="(f, i) in recent" :key="i" class="drow">
          <span class="t">{{ f.t.toFixed(1) }}时</span><span :class="f.cls">{{ f.text }}</span>
        </div>
        <div v-if="!recent.length" class="dempty">暂无事件——组织产出/停摆/施工进展会记在这里</div>
      </div>
    </div>

    <!-- 底部常驻状态栏：左＝最新一条事件，中＝时钟/倍速/存档，右＝展开记录 -->
    <div id="statusbar">
      <span v-if="latest" class="sfeed" :class="latest.cls" :title="latest.text">
        <span class="t">{{ latest.t.toFixed(1) }}时</span>{{ latest.text }}</span>
      <span v-else class="sfeed empty">暂无事件（通报名册见「展开记录」）</span>
      <span class="smid" :title="saveHint">{{ clockText }} · {{ saveText }}</span>
      <button @click="drawer = !drawer">{{ drawer ? "收起记录" : "展开记录" }}</button>
    </div>

    <transition name="tst">
      <div v-if="toast" id="toast" :class="toast.cls">{{ toast.text }}</div>
    </transition>
  </div>
</template>

<style scoped>
#shell { display: flex; flex-direction: column; height: 100vh; }

/* ── 设置面板 ── */
#knobs { display: flex; flex-direction: column; gap: 4px; padding: 6px 14px;
         border-bottom: 1px solid var(--line); background: var(--panel); }
.krow { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; }
.kgroup { font-size: 11px; font-weight: 600; color: var(--fg); min-width: 52px; }
.knob { display: inline-flex; align-items: center; gap: 4px; font-size: 11px; color: var(--dim); }
.knob input { width: 54px; }

/* ── 事件抽屉（底部流上方展开） ── */
#drawer { flex: none; height: 180px; display: flex; flex-direction: column;
          border-top: 1px solid var(--line); background: var(--panel); }
.dhead { flex: none; display: flex; align-items: center; gap: 8px; padding: 3px 10px;
         border-bottom: 1px solid var(--line); font-size: 11px; color: var(--dim); }
.dhead button { margin-left: auto; padding: 2px 8px; font-size: 11px; }
.dlist { flex: 1; overflow-y: auto; padding: 4px 10px 6px; font-size: 11.5px; }
.drow { display: flex; gap: 8px; padding: 1px 0; }
.drow .t { flex: none; width: 48px; text-align: right; color: var(--faint); font-variant-numeric: tabular-nums; }
.drow .good { color: var(--ok); } .drow .bad { color: var(--bad); } .drow .warn { color: var(--warn); }
.dempty { color: var(--faint); padding: 4px 0; }

/* ── 底部常驻状态栏（26px）：最新事件 / 时钟与存档 / 展开记录 ── */
#statusbar { flex: none; height: 26px; display: flex; align-items: center; gap: 10px;
             padding: 0 10px; background: var(--panel); border-top: 1px solid var(--line);
             font-size: 11.5px; }
.sfeed { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.sfeed .t { color: var(--faint); margin-right: 6px; font-variant-numeric: tabular-nums; }
.sfeed.good { color: var(--ok); }
.sfeed.bad { color: var(--bad); }
.sfeed.warn { color: var(--warn); }
.sfeed.empty { color: var(--faint); }
.smid { flex: none; color: var(--dim); white-space: nowrap; font-variant-numeric: tabular-nums; }
#statusbar button { padding: 2px 8px; font-size: 11px; }

#toast { position: fixed; right: 16px; bottom: 36px; max-width: 380px; z-index: 99;
         background: var(--panel3); border: 1px solid var(--line2); border-left: 3px solid var(--acc);
         border-radius: 8px; padding: 7px 12px; font-size: 12px; box-shadow: 0 4px 16px #0008; }
#toast.good { border-left-color: var(--ok); }
#toast.bad { border-left-color: var(--bad); }
#toast.warn { border-left-color: var(--warn); }
.tst-enter-active, .tst-leave-active { transition: opacity .18s, transform .18s; }
.tst-enter-from, .tst-leave-to { opacity: 0; transform: translateY(6px); }
</style>
