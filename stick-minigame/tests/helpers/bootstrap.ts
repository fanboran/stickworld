/* 黄金路径脚本——从十个人的落脚点自举到锻造坊成立。黄金测试与 soak 共用这一份。
   每一步都是玩家拿得到的指令；任何一步走不通（死锁、缺料、没人），调用方会带着现场一起红。
   沿途记里程碑时刻（TIMELINE），测试输出里能直接看出节奏卡在哪一段。 */

import { newGame, type Org } from '@/core';
import { Bot } from './bot';

/** 在给定机器人上执行自举脚本 */
export function runBootstrap(b: Bot): void {
  b.try({ type: 'org.found', host: b.hall.id, slot: 'prod', tpl: 'prod_bureau' });
  b.until(() => b.orgOf('prod_bureau') !== undefined, 48, '生产局成立');
  const prod = b.orgOf('prod_bureau') as Org;
  b.found(prod, 'build', 'engineers');
  b.mark('工程队成立');
  b.employ();
  b.build('lumber_camp', 'left');
  b.mark('伐木小屋落成');
  b.found(prod, 'gather', 'gather_center');
  const gather = b.orgOf('gather_center') as Org;
  b.found(gather, 'logging', 'logging_crew');
  b.found(b.hall, 'transport', 'transport');
  // 筹建运输队的经办人成了调度——把他撤下来当搬运工
  const transport = b.orgOf('transport') as Org;
  for (const pid of [...transport.slots.dispatcher.persons]) {
    b.try({ type: 'slot.pull', org: transport.id, slot: 'dispatcher', pid });
  }
  for (const item of ['log', 'crop', 'iron_ore'] as const) b.try({ type: 'policy.intake', item, on: true });
  b.mark('物流开张');
  b.employ();
  b.until(() => b.res('log') >= 20, 300, '仓库攒到 20 原木');
  b.house();
  b.mark('第一座民居');
  b.idle(1);
  b.found(gather, 'farming', 'farming_crew');
  b.build('sawmill');
  b.install('sawmill', 0, 'saw_horse');
  b.install('sawmill', 0, 'planer');
  b.mark('锯木坊开张');
  b.idle(1);
  b.found(prod, 'craft', 'mfg_center');
  const mfg = b.orgOf('mfg_center') as Org;
  b.found(mfg, 'sawing', 'sawmill');
  for (const item of ['beam_bench', 'shingle_knife', 'door_bench', 'window_bench']) b.install('sawmill', 0, item);
  b.build('charcoal_kiln');
  b.install('charcoal_kiln', 0, 'kiln');
  b.mark('炭窑砌好');
  b.idle(1);
  b.found(mfg, 'charkiln', 'kiln_crew');
  b.idle(1);
  b.found(gather, 'mining', 'mining_crew');
  b.mark('采矿队下矿');
  b.build('smelter');
  b.install('smelter', 0, 'smelting_furnace');
  b.idle(1);
  b.found(mfg, 'smelting', 'smelter');
  b.mark('冶炼坊开炉');
  b.build('forge');
  for (const item of ['furnace', 'anvil', 'quench_tub', 'whetstone']) b.install('forge', 0, item);
  b.idle(1);
  b.found(mfg, 'forging', 'forge');
  b.mark('锻造坊成立');
}

/** 新开一局并跑到锻造坊成立 */
export function bootstrap(seed = 1): Bot {
  const b = new Bot(newGame(seed));
  runBootstrap(b);
  return b;
}
