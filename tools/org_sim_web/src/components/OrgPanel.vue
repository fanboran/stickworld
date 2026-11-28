<script setup>
import { computed, ref } from "vue";
import { S, idle, person, commonArts, feed, disbandMilitia } from "../sim.js";
import { pick } from "../pick.js";

/* 右栏＝全城待业名册 / 民兵名册。点人＝选中（pick），再到组织卡槽位弹层里「放入所选」；
   点空槽则直接落位。这里不做组织业务，只做人的池子。 */
const tab = ref("idle");
const common = computed(() => commonArts());
const extra = p => (p?.skills || []).filter(a => !common.value.includes(a));
const ATTRS = [["str", "力量"], ["int", "智力"], ["agi", "敏捷"], ["cft", "灵巧"], ["cmd", "组织"]];
const attrStr = p => ATTRS.map(([k, n]) => n + p.attr[k]).join(" ");
const roster = computed(() => idle());
const militia = computed(() => (S.conscript || []).map(id => person(id)).filter(Boolean));
const picked = computed(() => person(pick.value));

function togglePick(p) {
  pick.value = pick.value === p.id ? "" : p.id;
}
function dismiss(pid) {
  S.conscript = (S.conscript || []).filter(x => x !== pid);
  if (!S.conscript.length && S.mobilized) S.mobilized = false;   // 最后一个民兵走了，战备自动解除
  feed(`${person(pid)?.name || "民兵"} 退出民兵名册（回待业）${!S.conscript.length && !S.mobilized ? "——名册已空" : ""}`, "warn");
}
</script>

<template>
  <div id="orgpanel">
    <div class="ptabs">
      <button :class="{ on: tab === 'idle' }" @click="tab = 'idle'">待业 {{ roster.length }}</button>
      <button :class="{ on: tab === 'mil' }" @click="tab = 'mil'">民兵 {{ militia.length }}</button>
    </div>
    <div class="pnote">
      点卡头开中控台；点槽位开派工弹层，可逐人撤出、从下面挑人放入。
      <template v-if="picked && tab === 'idle'"><br><b class="picked">已选 {{ picked.name }}</b>——点空槽直接落位，或到槽位弹层按「放入所选」。</template>
    </div>

    <template v-if="tab === 'idle'">
      <div v-for="p in roster" :key="p.id" class="rrow" :class="{ sel: pick === p.id }"
           :title="attrStr(p) + (extra(p).length ? '｜会 ' + extra(p).join('、') : '｜无差异技艺') + '｜已闲置 ' + Math.floor(p.idleT || 0) + ' 时（村民闲置满 72 时离乡）'"
           @click="togglePick(p)">
        <div class="rline1">
          <b>{{ p.name }}</b>
          <span class="rattr">{{ attrStr(p) }}</span>
          <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
          <span class="rpick">{{ pick === p.id ? "已选" : "选中" }}</span>
        </div>
      </div>
      <div v-if="!roster.length" class="pnote dim">无待业者——有活干有人留；空床与口粮会吸引移民来投</div>
    </template>

    <template v-else>
      <div v-for="p in militia" :key="p.id" class="rrow">
        <div class="rline1">
          <b>{{ p.name }}</b>
          <span class="rattr">{{ attrStr(p) }}</span>
          <span class="badges"><span v-for="a in extra(p)" :key="a" class="badge">{{ a }}</span></span>
          <button class="mini" title="退出民兵名册，回待业池" @click="dismiss(p.id)">遣散</button>
        </div>
      </div>
      <div v-if="!militia.length" class="pnote dim">无民兵——市政厅军事卡可征召（征召上限由哨卫在编数决定）</div>
      <button v-if="militia.length" class="mini wide" @click="disbandMilitia()">全部遣散</button>
    </template>
  </div>
</template>

<style scoped>
#orgpanel { flex: 1; min-height: 0; overflow-y: auto; padding: 8px 10px; }
.ptabs { display: flex; gap: 0; background: var(--panel2); border: 1px solid var(--line);
         border-radius: 7px; overflow: hidden; margin-bottom: 6px; }
.ptabs button { flex: 1; border: 0; border-radius: 0; border-right: 1px solid var(--line);
                background: transparent; font-size: 11px; padding: 4px 0; color: var(--dim); }
.ptabs button:last-child { border-right: 0; }
.ptabs button.on { background: #2c4d8f; color: #fff; }
.pnote { color: var(--dim); font-size: 10.5px; margin: 4px 0 6px; line-height: 1.5; }
.pnote.dim { color: var(--faint); margin: 8px 0; }
.pnote .picked { color: var(--ok); }
.rrow { padding: 4px 5px 3px; font-size: 11px; border-bottom: 1px dashed var(--line); cursor: pointer;
        border-radius: 5px; }
.rrow:hover { background: #ffffff08; }
.rrow.sel { background: #2c4d8f44; }
.rline1 { display: flex; align-items: center; gap: 6px; }
.rrow b { flex: none; }
.rattr { color: var(--faint); font-size: 10px; font-variant-numeric: tabular-nums; }
.badges { display: inline-flex; gap: 3px; flex-wrap: wrap; align-items: center; }
.badge { font-size: 9.5px; line-height: 15px; padding: 0 5px; border-radius: 8px;
         border: 1px solid var(--line2); color: var(--flow); white-space: nowrap; }
.rpick { margin-left: auto; color: var(--faint); font-size: 9.5px; opacity: 0; flex: none; }
.rrow:hover .rpick, .rrow.sel .rpick { opacity: 1; }
.rrow.sel .rpick { color: var(--ok); }
.rline1 .mini { margin-left: auto; padding: 0 6px; font-size: 9.5px; }
.mini.wide { width: 100%; margin-top: 6px; text-align: left; }
</style>
