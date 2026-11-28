<script setup>
import { computed, ref } from "vue";
import { S, idle, person, unitTag, feed, disbandMilitia } from "../sim.js";
import { pick } from "../pick.js";

/* 右栏＝全城待业名册 / 民兵名册。点人＝选中（pick），再到组织卡槽位弹层里「放入所选」；
   点空槽则直接落位。单位只有编号（#01…），没有姓名/属性/技能。 */
const tab = ref("idle");
const roster = computed(() => idle());
const militia = computed(() => (S.conscript || []).map(id => person(id)).filter(Boolean));
const picked = computed(() => person(pick.value));

function togglePick(p) {
  pick.value = pick.value === p.id ? "" : p.id;
}
function dismiss(pid) {
  S.conscript = (S.conscript || []).filter(x => x !== pid);
  if (!S.conscript.length && S.mobilized) S.mobilized = false;   // 最后一个民兵走了，战备自动解除
  feed(`${unitTag(pid)} 退出民兵名册（回待业）${!S.conscript.length && !S.mobilized ? "——名册已空" : ""}`, "warn");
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
      <template v-if="picked && tab === 'idle'"><br><b class="picked">已选 {{ unitTag(picked.id) }}</b>——点空槽直接落位，或到槽位弹层按「放入所选」。</template>
    </div>

    <template v-if="tab === 'idle'">
      <div v-for="p in roster" :key="p.id" class="rrow" :class="{ sel: pick === p.id }"
           :title="'闲置 ' + Math.floor(p.idleT || 0) + ' 时（任何单位闲置满 72 时离乡）'"
           @click="togglePick(p)">
        <div class="rline1">
          <b>{{ unitTag(p.id) }}</b>
          <span class="rattr">待业 {{ Math.floor(p.idleT || 0) }} 时</span>
          <span class="rpick">{{ pick === p.id ? "已选" : "选中" }}</span>
        </div>
      </div>
      <div v-if="!roster.length" class="pnote dim">无待业者——有活干有人留；空床与口粮会吸引移民来投</div>
    </template>

    <template v-else>
      <div v-for="p in militia" :key="p.id" class="rrow">
        <div class="rline1">
          <b>{{ unitTag(p.id) }}</b>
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
.rrow b { flex: none; font-variant-numeric: tabular-nums; }
.rattr { color: var(--faint); font-size: 10px; font-variant-numeric: tabular-nums; }
.rpick { margin-left: auto; color: var(--faint); font-size: 9.5px; opacity: 0; flex: none; }
.rrow:hover .rpick, .rrow.sel .rpick { opacity: 1; }
.rrow.sel .rpick { color: var(--ok); }
.rline1 .mini { margin-left: auto; padding: 0 6px; font-size: 9.5px; }
.mini.wide { width: 100%; margin-top: 6px; text-align: left; }
</style>
