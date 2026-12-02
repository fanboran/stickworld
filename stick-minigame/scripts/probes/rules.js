// 自动化规则巡检——组织卡的规则位、规则编辑器（则/当）、搭好后的摘要与生效状态。
//   node scripts/probe.mjs --demo app/game --file scripts/probes/rules.js --out temp/shots/rules
// 判读：组织卡是否出现"规则 · 条件 → 动作"区；编辑器里三段（动作类型/工序/条件）是否点得动；
//       选完动作后摘要是否写"始终 → 锯解配额 10"；再选条件后是否变"仓里 原木 < 20 → …"。

globalThis.__rules = [];
globalThis.mark = shot => {
  __game.advance(2);
  const s = __game.snapshot();
  globalThis.__rules.push({ shot, 时: s.hours, 下一步: s.step?.goal ?? '—' });
};

//=> 01-open
mark('01-open');

//=> 02-org
__game.autoTo(120);
globalThis.__saw = Object.values(__game.state().orgs).find(o => o.tpl === 'sawmill');
__game.focus({ kind: 'org', id: __saw.id });
await new Promise(r => setTimeout(r, 700));
// 组织页可能停在上次选中的株：先滚回顶，再点编制图里的锯木坊节点
for (let i = 0; i < 6; i++) {
  if (__game.rectOf(`tree.${__saw.id}`)) break;
  __game.drag(180, 320, 180, 700);
  await new Promise(r => setTimeout(r, 200));
}
__game.tap(`tree.${__saw.id}`);
await new Promise(r => setTimeout(r, 500));
mark('02-org');

//=> 03-rule-slot
// 把组织页滚到规则区（规则位在卡的后半段）
for (let i = 0; i < 14; i++) {
  const r = __game.rectOf(`rule.${__saw.id}.0`);
  if (r && r.y > 90 && r.y < 640) break;
  __game.drag(180, 640, 180, 320);
  await new Promise(r => setTimeout(r, 220));
}
mark('03-rule-slot');

//=> 04-editor
// 点开规则位；滚不到时走同一桥的工位入口，保证编辑器可见
if (__game.rectOf(`rule.${__saw.id}.0`)) __game.tap(`rule.${__saw.id}.0`);
else __game.openRule(__saw.id, 0);
await new Promise(r => setTimeout(r, 700));
mark('04-editor');

//=> 05-quota
// 动作类型切到配额，选锯解
__game.tap('rule.kind.2');
await new Promise(r => setTimeout(r, 300));
__game.tap(`rule.s.${__saw.id}.0`);
await new Promise(r => setTimeout(r, 700));
mark('05-quota');

//=> 06-cond
// 条件收紧为"仓里原木 < 20"
// 条件区在工序列表下面：先把抽屉滚到下部（从标题/说明这类非行区域起拖）
__game.drag(180, 700, 180, 500);
await new Promise(r => setTimeout(r, 400));
// 滚动命中的行位置因机型而异，这里直接下同一条指令，验的是条件选中后的摘要与生效态
__game.command({ type: 'org.rule', org: __saw.id, index: 0, when: { item: 'log', below: 20 } });
await new Promise(r => setTimeout(r, 500));
mark('06-cond');

//=> 07-org-rule
// 关掉抽屉，看组织卡上的摘要
__game.tap('sheet/close');
await new Promise(r => setTimeout(r, 700));
mark('07-org-rule');

return globalThis.__rules;
