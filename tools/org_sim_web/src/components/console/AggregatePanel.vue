<script setup>
import { computed } from "vue";
import { S, membersOf, staffed, slotCandidates, lineStats, stepRunnable, stallInfo,
         targetResOf, targetHit, subOrgs, select, crewCounts } from "../../sim.js";

/* 复合组织中控台：生产局 / 采集中心 / 制造中心 / 总坊·总队。
   一行一个子组织或一条线，平铺行式；只做业务数据与「进入下辖」跳转，
   空槽只提示可放什么，不在这里做结构操作（构筑回组织卡）。 */
const props = defineProps({ org: { type: Object, required: true } });

const tpl = computed(() => props.org.template);
const isDept = computed(() => tpl.value === "生产局");
const isGather = computed(() => tpl.value === "采集中心");
const isWorks = computed(() => tpl.value === "制造中心");
const isMiddle = computed(() => /总坊|总队/.test(tpl.value));
const isBranch = computed(() => isDept.value || isGather.value || isWorks.value || isMiddle.value);

const slotsOf = fn => Object.values(props.org.slots).filter(sl => sl.def.fn === fn);
const dutyOf = fn => slotsOf(fn).some(sl => sl.persons.length > 0 ||
  (sl.institution && S.orgs[sl.institution] && membersOf(S.orgs[sl.institution]) > 0));
const enter = id => { if (id) select(id); };
/* 空槽提示按槽名走构筑候选（slotCandidates）——只报可放什么，不做放入操作 */
const candidateHint = fn => {
  const list = slotCandidates(fn) || [];
  return list.length ? list.join("/") : "无匹配子组织";
};

/* 全城工厂（有 steps 的组织）：运转＝有在编、未达标歇线、至少一道工序可开工；
   其余计停摆（无人在编/缺设备/缺手艺/缺料/达标歇线）——title 逐座给停因 */
const factStat = computed(() => {
  const fs = Object.values(S.orgs).filter(o => o.steps?.length);
  const run = fs.filter(o => membersOf(o) > 0 && !targetHit(o) && o.steps.some(st => stepRunnable(o, st)));
  const down = fs.filter(o => !run.includes(o));
  return {
    total: fs.length, run: run.length, down: down.length,
    title: down.length
      ? down.map(o => `${o.name}：${stallInfo(o) || (membersOf(o) ? "工序均不可开工" : "无人在编")}`).join("\n")
      : "全部工厂在运转",
  };
});

/* ── 生产局：采集/建造/制造三槽，一行一槽 ── */
const deptRows = computed(() => {
  const g = props.org.slots["采集"], b = props.org.slots["建造"], m = props.org.slots["制造"];
  const gSub = g?.institution ? S.orgs[g.institution] : null;
  const bSub = b?.institution ? S.orgs[b.institution] : null;
  const mSub = m?.institution ? S.orgs[m.institution] : null;
  const gN = g?.persons.length || 0;
  const idleTo = S.idleLine && S.idleLine !== "均匀" ? `定向 ${S.idleLine}` : "均匀（均摊各线）";
  const c = crewCounts();
  const fs = factStat.value;
  return [
    { key: "采集", label: "采集槽", on: dutyOf("采集"), sub: gSub, subName: gSub?.name || "",
      enter: gSub?.id || "",
      status: `泛采集 ${S.knobs.deptGather}/人时 × ${gN} 人 = ${(S.knobs.deptGather * gN).toFixed(1)}/时 · 散工去向：${idleTo}`,
      hint: !gSub ? (gN ? "有人顶岗·无下辖机构" : `空槽——${candidateHint("采集")}`) : "",
      title: "泛采集兜底：产出进场地堆待运；散工去向决定均摊到哪条线" },
    { key: "建造", label: "建造槽", on: dutyOf("建造"), sub: bSub, subName: bSub?.name || "",
      enter: bSub?.id || "",
      status: `在建 ${S.buildOrders.length} 单 · 匠班 木匠${c.木匠}/瓦匠${c.瓦匠}/小工${c.小工}`
        + (dutyOf("建造") ? " · 督造 +5%" : ""),
      hint: !bSub ? (b?.persons.length ? "有人顶岗·无工程队" : `空槽——${candidateHint("建造")}`) : "",
      title: "建造槽在编：施工 +5%；工程队可入驻成建制施工" },
    { key: "制造", label: "制造槽", on: dutyOf("制造"), sub: mSub, subName: mSub?.name || "",
      enter: mSub?.id || "",
      status: fs.total
        ? `全城工厂 ${fs.total} 座 · 运转 ${fs.run} · 停摆 ${fs.down}`
        : "全城尚无工厂——先构筑锯木坊/锻造坊等",
      hint: !mSub ? (m?.persons.length ? "有人顶岗·无制造中心" : `空槽——${candidateHint("制造")}`) : "",
      title: fs.title },
  ];
});

/* ── 采集中心：伐木/采矿/农垦三行，数据取 lineStats()（整条线口径） ── */
const GATHER = [["伐木", "树林"], ["采矿", "矿洞"], ["农垦", "耕地"]];
const gatherRows = computed(() => {
  const stats = lineStats();
  return GATHER.map(([fn, terrain]) => {
    const sl = props.org.slots[fn];
    const sub = sl?.institution ? S.orgs[sl.institution] : null;
    const st = stats.find(x => x.terrain === terrain) || { workers: 0, rate: 0, pile: 0, cap: Infinity, product: "" };
    const pile = Number.isFinite(st.cap)
      ? `${(st.pile || 0).toFixed(0)} / ${st.cap}`
      : `${(st.pile || 0).toFixed(0)}（不设上限）`;
    const notice = st.notified
      ? (st.info ? `通报开·${st.info}` : "通报开（堆量未过阈值）")
      : "通报停（未通报场地搬运打折）";
    return {
      key: fn, label: fn, on: dutyOf(fn), sub, subName: sub?.name || "", enter: sub?.id || "",
      status: `线在岗 ${st.workers} · ${st.product} ${(st.rate || 0).toFixed(1)}/时 · 场地堆 ${pile} · ${notice}`,
      hint: !sub ? (sl?.persons.length ? "有人顶岗·无采集队" : `空槽——${candidateHint(fn)}`) : "",
      title: st.info ? `信息岗：${st.info}` : "信息岗空缺——场地堆过阈值时无人通报，搬运打折",
    };
  });
});

/* ── 制造中心：六条线，一行一线；子组织可能是单厂，也可能是总坊 ── */
const WORK_LINES = ["锯木", "锻造", "制药", "木器", "冶炼", "烧炭"];
const worksRows = computed(() => WORK_LINES.map(fn => {
  const sl = props.org.slots[fn];
  const sub = sl?.institution ? S.orgs[sl.institution] : null;
  let status = "", hint = "", title = "";
  if (sub) {
    const m = membersOf(sub);
    const stall = stallInfo(sub);
    const down = subOrgs(sub).length;
    const target = targetResOf(sub);
    /* 有厂 / 有总坊：中间层也是本线的机构，但不冒充单株工厂 */
    const kindTxt = sub.steps?.length ? "有厂" : down ? "有总坊" : "有机构";
    const extra = target
      ? `${target} 库存 ${(S.res[target] || 0).toFixed(0)}${targetHit(sub) ? "·达标歇线" : ""}`
      : down ? `下辖 ${down} 株`
      : sub.steps?.length ? `工序 ${sub.steps.filter(st => stepRunnable(sub, st)).length}/${sub.steps.length} 可开工`
      : "运转";
    status = m ? `${kindTxt} · 在编 ${m} · ${stall || extra}` : `${kindTxt} · 在编 0 · 无人在编——工序停摆`;
    title = stall || `${sub.name}：在编 ${m}${target ? " · 盯" + target : ""}`;
  } else {
    status = "无厂";
    hint = sl?.persons.length ? "有人顶岗·无厂" : `空槽——${candidateHint(fn)}`;
  }
  return { key: fn, label: fn + "线", on: dutyOf(fn), sub, subName: sub?.name || "",
    enter: sub?.id || "", status, hint, title };
}));

/* ── 总坊/总队：总管 + 3 个 leaf 槽（中间层不再嵌套） ── */
const leafSlots = computed(() => Object.entries(props.org.slots).filter(([, sl]) => sl.def.fn !== "总管"));
const bossOn = computed(() => staffed(props.org, "总管"));
const filledLeaves = computed(() => leafSlots.value.filter(([, sl]) => sl.institution).length);
const middleRows = computed(() => {
  const totals = {};
  for (const [, sl] of leafSlots.value) totals[sl.def.fn] = (totals[sl.def.fn] || 0) + 1;
  const seen = {};
  const c = crewCounts();
  return leafSlots.value.map(([key, sl]) => {
    seen[sl.def.fn] = (seen[sl.def.fn] || 0) + 1;
    const label = totals[sl.def.fn] > 1 ? `${sl.def.fn}·${seen[sl.def.fn]}` : sl.def.fn;
    const sub = sl.institution ? S.orgs[sl.institution] || null : null;
    let status = "", hint = "", title = "";
    if (sub) {
      const m = membersOf(sub);
      const stall = stallInfo(sub);
      const tr = targetResOf(sub);
      let extra = "";
      if (tr) extra = `${tr} 库存 ${(S.res[tr] || 0).toFixed(0)}${targetHit(sub) ? "·达标歇线" : ""}`;
      else if (sub.template === "工程队") extra = `施工单 ${S.buildOrders.length} · 匠班 ${c.木匠}/${c.瓦匠}/${c.小工}`;
      else if (sub.steps?.length) extra = `工序 ${sub.steps.filter(st => stepRunnable(sub, st)).length}/${sub.steps.length} 可开工`;
      else extra = "运转";
      status = m ? `在编 ${m} · ${stall || extra}` : "在编 0 · 无人在编";
      title = stall || `${sub.name}：在编 ${m}`;
    } else {
      status = "空槽";
      hint = `在组织卡槽位里构筑/放入（${candidateHint(sl.def.fn)}）`;
    }
    return { key, label, on: !!sub && membersOf(sub) > 0, sub, subName: sub?.name || "",
      enter: sub?.id || "", status, hint, title };
  });
});

const rows = computed(() => isDept.value ? deptRows.value
  : isGather.value ? gatherRows.value
  : isWorks.value ? worksRows.value
  : isMiddle.value ? middleRows.value
  : []);
</script>

<template>
  <div class="panel">
    <!-- 总坊/总队：总管统筹 + 下辖槽位计数 -->
    <div v-if="isMiddle" class="kpis">
      <div class="kpi" title="总管在编：下辖厂队产出 +5%（父级中间层统筹）；空缺则无此加成">
        <span class="kt">总管</span>
        <b class="kv" :class="{ bad: !bossOn }">{{ bossOn ? "在" : "缺" }}</b>
      </div>
      <div class="kpi" title="下辖 leaf 槽（中间层不再嵌套）">
        <span class="kt">下辖</span>
        <b class="kv">{{ filledLeaves }}<small> / {{ leafSlots.length }}</small></b>
      </div>
      <div class="kpi" title="总管在编时下辖厂队产出 +5%">
        <span class="kt">统筹</span>
        <b class="kv" :class="{ dim: !bossOn }">{{ bossOn ? "+5%" : "—" }}</b>
      </div>
    </div>
    <div v-if="isMiddle && !bossOn" class="warnline">总管空缺——下辖厂队无 +5% 统筹（总管岗放人）</div>

    <!-- 一行一线/一槽：名 · 在岗灯 · 业务数据 · 入驻机构 · 空槽提示 · 进入 -->
    <div v-if="rows.length" class="rows">
      <div v-for="r in rows" :key="r.key" class="row" :class="{ click: !!r.enter }"
           @click="r.enter && enter(r.enter)">
        <i class="dot" :class="{ on: r.on }"></i>
        <b class="nm">{{ r.label }}</b>
        <span class="st" :title="r.title">{{ r.status }}</span>
        <span v-if="r.subName" class="chip" :title="'下辖/入驻：' + r.subName">{{ r.subName }}</span>
        <span v-if="r.hint" class="hint">{{ r.hint }}</span>
        <button v-if="r.enter" class="mini" title="进入下辖组织中控台"
                @click.stop="enter(r.enter)">进入 ›</button>
      </div>
    </div>
    <div v-else-if="!isBranch" class="empty">
      本面板只服务生产局/采集中心/制造中心/总坊/总队——当前组织模板：{{ tpl }}
    </div>

    <div class="note">
      空槽只提示可放入的组织；构筑与放入在组织卡槽位里办（业务面板不承担结构操作）。
    </div>
  </div>
</template>

<style scoped>
/* 扁平行式：一行一个子组织/线，不做网格卡片墙 */
.panel { display: flex; flex-direction: column; gap: 6px; padding: 10px 12px; min-width: 520px; max-width: 900px; }
.kpis { display: flex; gap: 6px; flex-wrap: wrap; }
.kpi { flex: 1 1 0; min-width: 90px; background: #1d2331; border: 1px solid var(--line);
       border-radius: 8px; padding: 5px 8px 6px; font-size: 10.5px; }
.kt { display: block; color: var(--dim); font-size: 10px; line-height: 1.3; }
.kv { display: block; font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums; line-height: 1.35; }
.kv small { font-size: 10px; font-weight: 400; color: var(--dim); }
.kv.dim { color: var(--dim); }
.kv.bad { color: var(--bad); }
.rows { display: flex; flex-direction: column; gap: 3px; }
.row { display: flex; align-items: center; gap: 7px; flex-wrap: wrap; background: #1d2331;
       border: 1px solid var(--line); border-radius: 8px; padding: 4px 8px; font-size: 10.5px; }
.row.click { cursor: pointer; }
.row.click:hover { border-color: var(--acc); }
.dot { width: 6px; height: 6px; border-radius: 50%; flex: none; background: #39424f; }
.dot.on { background: #7fd8a8; }
.nm { flex: none; min-width: 62px; }
.st { flex: 1 1 260px; min-width: 0; color: var(--dim); }
.chip { flex: none; max-width: 150px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
        background: #161b24; border: 1px solid var(--line); border-radius: 7px; padding: 1px 6px;
        color: var(--fg); font-size: 10px; }
.hint { flex: 1 1 auto; color: var(--faint); font-size: 10px; }
.mini { flex: none; height: 20px; padding: 0 8px; font-size: 10px; border-radius: 5px; }
.warnline { color: var(--warn); font-size: 10px; }
.note { color: var(--faint); font-size: 9.5px; line-height: 1.45; }
.empty { color: var(--faint); font-size: 10px; line-height: 1.45; }
</style>
