<script setup>
import { computed, ref } from "vue";
import { S, TERRAIN, idle, mineBufCap, militiaCap, toggleMobilized } from "../sim.js";
import { usePanelSize } from "../panel.js";
import OrgCols from "./OrgCols.vue";
import OrgPanel from "./OrgPanel.vue";
import OrgConsole from "./OrgConsole.vue";

/* 地形条：各采集场的场地堆存（缓冲堆，待运输队搬运） */
const terrainRows = computed(() => Object.entries(TERRAIN).map(([site, t]) => {
  const parts = t.products.map(p => ({ p, v: S.buf[site + "|" + p] || 0 }));
  const sat = t.satellite;
  const cap = sat ? mineBufCap() : Infinity;
  const fill = sat ? Math.max(...parts.map(x => x.v / cap)) : 0;
  return { site, parts, fill, sat, cap };
}));
const staffed = computed(() => S.people.filter(p => p.org).length);
/* 耕战一体：动员官在编才能动员；战备=全体产率减半 */
const milStaffed = computed(() => Object.values(S.orgs).some(o =>
  o.template === "常备军" ? o.slots["军事"].persons.length > 0 : false) ||
  (S.orgs.o01 && S.orgs.o01.slots["军事"].persons.length > 0));
const militia = computed(() => (S.conscript || []).length);
const milCap = computed(() => militiaCap());
/* 动员令＝sim 单一入口（页头快捷入口与槽详情里的动员官命令同源） */
const toggleMob = toggleMobilized;
/* 右侧栏（指令面板）VSCode 式拖拽调宽：左缘手柄，双击复位（解构成顶层 ref——模板自动解包只对顶层生效） */
const { size: rightW, onDown: rpDown, onDbl: rpDbl } = usePanelSize("orgRight", "x", 248, 200, 560);
</script>

<template>
  <div id="orgpage">
    <div id="otool">
      <div class="tgroup">
        <div v-for="t in terrainRows" :key="t.site" class="tchip" :class="{ full: t.fill >= 1 }"
             :title="t.sat ? '卫星城：产出进矿场堆待运（堆满停采）；可建分布式卫星仓扩堆容'
                    : '主城侧产地：产出进场堆待运（堆不设上限），搬运工城内短驳'">
          <span class="nm">{{ t.site }}·{{ t.sat ? "卫星" : "城内" }}</span>
          <span class="piles">
            <span v-for="x in t.parts" :key="x.p" class="pile" :class="{ stop: S.intake[x.p] === false }"
                  :title="S.intake[x.p] === false ? '收货已停——产出继续堆在产地（仓库页可开收）' : '收货中——搬运工往回运'">
              待运 {{ x.v.toFixed(0) }}{{ t.sat ? "/" + t.cap : "" }}</span>
          </span>
          <div v-if="t.sat" class="bar tb"><i :class="{ mid: t.fill >= .8, full: t.fill >= 1 }"
               :style="{ width: Math.min(100, t.fill * 100) + '%' }"></i></div>
        </div>
      </div>
      <div class="oright">
        <span class="legend" title="岗位标签按用人类型分色">
          <i class="lg p-must" /><span>必须</span>
          <i class="lg p-semi" /><span>半必须</span>
          <i class="lg p-gain" /><span>增益</span>
        </span>
        <span class="popu" title="在编=挂在各组织槽上；待业=可派；民兵=征召名册（上限 10+5×哨卫在编）">在编 {{ staffed }} · 待业 {{ idle().length }}{{ militia ? " · 民兵 " + militia + "/" + milCap : "" }}</span>
        <button class="mob" :class="{ war: S.mobilized }" :disabled="!milStaffed"
                :title="milStaffed ? '耕战一体：平时生产、战时皆兵（战备产率减半；民兵上限 ' + milCap + ' 人）' : '需动员官在编（市政厅军事槽或常备军军事槽）'"
                @click="toggleMob">
          {{ S.mobilized ? `战备中·民兵${militia}，解除` : "动员" }}
        </button>
      </div>
    </div>
    <div id="obody">
      <OrgCols />
      <div class="pz v" title="拖动调宽 · 双击复位" @mousedown="rpDown" @dblclick="rpDbl"></div>
      <!-- 右侧栏：全城待业名册；组织详情在组织中控台（弹窗） -->
      <div id="rightcol" :style="{ width: rightW + 'px' }">
        <OrgPanel />
      </div>
    </div>
    <OrgConsole />
  </div>
</template>

<style scoped>
#orgpage { flex: 1; display: flex; flex-direction: column; min-height: 0; }
#otool { display: flex; align-items: center; gap: 14px; padding: 7px 14px; flex-wrap: wrap;
         border-bottom: 1px solid var(--line); background: #131826; flex: none; }
.tgroup { display: flex; gap: 7px; }
.tchip { width: 136px; min-height: 36px; background: var(--panel2); border: 1px solid var(--line);
         border-radius: 8px; padding: 4px 8px; font-size: 11px; }   /* min-height：卫星有进度条、城内没有，统一高度不参差 */
.tchip .nm { color: var(--dim); margin-right: 4px; }
.tchip .pile { color: var(--fg); margin-right: 6px; font-variant-numeric: tabular-nums; }
.tchip .pile.stop { color: var(--warn); }   /* 停收：产出继续堆产地，一眼可见 */
.tchip .tb { margin-top: 3px; }
.tchip.full { border-color: var(--bad); }
.oright { display: flex; align-items: center; gap: 10px; margin-left: auto; }
.legend { display: inline-flex; align-items: center; gap: 4px; color: var(--dim); font-size: 10.5px; }
.legend .lg { width: 9px; height: 9px; border-radius: 3px; display: inline-block; margin-left: 5px; }
.legend .lg:first-child { margin-left: 0; }
.lg.p-must { background: #8a4a55; }
.lg.p-semi { background: #8a7640; }
.lg.p-gain { background: #3a7a5a; }
.popu { color: var(--dim); font-size: 11.5px; white-space: nowrap; }
#rightcol { flex: none; display: flex; flex-direction: column;
            background: var(--panel); border-left: 1px solid var(--line); min-height: 0; }
.mob.war { background: #5c441f; border-color: var(--warn); color: var(--warn); }
#obody { flex: 1; display: flex; min-height: 0; }
</style>
