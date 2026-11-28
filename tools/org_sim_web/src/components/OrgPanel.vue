<script setup>
import { computed } from "vue";
import { S, idle, commonArts } from "../sim.js";

/* 右栏＝全城待业名册（组织详情已收进中控台弹窗）：派工/构筑前先看谁会什么；
   人人都会的技艺不列，只亮差异技能（基线见 sim.commonArts） */
const roster = computed(() => idle().slice(0, 16));
const common = computed(() => commonArts());
const extra = p => (p?.skills || []).filter(a => !common.value.includes(a));
const ATTRS = [["str", "力量"], ["int", "智力"], ["agi", "敏捷"], ["cft", "灵巧"], ["cmd", "组织"]];
const attrStr = p => ATTRS.map(([k, n]) => n + p.attr[k]).join(" ");
</script>

<template>
  <div id="orgpanel">
    <div class="pnote">点组织卡片头打开「组织中控台」（概览 / 人员与职位 / 运行指令 / 报表 / 下辖组织）；下面是全城待业名册——人人都会的技艺不列，只亮差异</div>
    <div v-for="p in roster" :key="p.id" class="rrow"
         :title="attrStr(p) + (extra(p).length ? '｜会 ' + extra(p).join('、') : '｜无差异技艺') + '｜已闲置 ' + Math.floor(p.idleT || 0) + ' 时（村民闲置满 72 时离乡）'">
      <div class="rline1">
        <b>{{ p.name }}</b>
        <span class="rattr">{{ attrStr(p) }}</span>
        <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
      </div>
    </div>
    <div v-if="!roster.length" class="pnote dim">无待业者</div>
    <div v-if="idle().length > roster.length" class="pnote dim">…另有 {{ idle().length - roster.length }} 人</div>
    <div class="pnote dim">在编 {{ S.people.filter(p => p.org).length }} · 待业 {{ idle().length }}{{ (S.conscript || []).length ? " · 民兵 " + S.conscript.length : "" }}</div>
  </div>
</template>

<style scoped>
#orgpanel { flex: none; max-height: 52%; overflow-y: auto; border-bottom: 1px solid var(--line);
            padding: 8px 10px; }
.pnote { color: var(--dim); font-size: 10.5px; margin: 4px 0 6px; line-height: 1.5; }
.pnote.dim { color: var(--faint); margin: 8px 0; }
.rrow { padding: 4px 0 3px; font-size: 11px; border-bottom: 1px dashed var(--line); }
.rline1 { display: flex; align-items: center; gap: 6px; }
.rrow b { flex: none; }
.rattr { color: var(--faint); font-size: 10px; font-variant-numeric: tabular-nums; }
.badges { display: inline-flex; gap: 3px; flex-wrap: wrap; align-items: center; }
.badge { font-size: 9.5px; line-height: 15px; padding: 0 5px; border-radius: 8px;
         border: 1px solid var(--line2); color: var(--flow); white-space: nowrap; }
</style>
