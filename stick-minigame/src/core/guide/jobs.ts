/* 推荐编制——"从落脚点到第一把铁剑"的最小编制与之后的产能扩充顺序。
   这是设计数据不是测试数据：测试机器人照它派人证明走得通，界面上的"一键派工"和开局引导的"下一步"也照它来。
   一条＝一个座位，表序即优先级。 */

import type { OrgTplId } from '../catalog/orgs';
import type { SkillId } from '../catalog/skills';

export interface Job {
  tpl: OrgTplId;
  slot: string;
  /** 这个岗需要会这门手艺的人（缺省时按目录查：工序带手艺门槛的岗都算） */
  art?: SkillId;
}

export const RECOMMENDED_JOBS: readonly Job[] = [
  { tpl: 'transport', slot: 'keeper' },
  { tpl: 'logging_crew', slot: 'feller' },
  { tpl: 'engineers', slot: 'carpentry' },
  { tpl: 'engineers', slot: 'masonry' },
  { tpl: 'engineers', slot: 'labor' },
  { tpl: 'transport', slot: 'hauler' },
  { tpl: 'farming_crew', slot: 'tiller' },
  { tpl: 'mining_crew', slot: 'miner' },
  { tpl: 'sawmill', slot: 'saw' },
  { tpl: 'sawmill', slot: 'plane' },
  { tpl: 'kiln_crew', slot: 'burner' },
  { tpl: 'smelter', slot: 'smelt' },
  // 铁剑链四道工序——缺一道剑就出不来
  { tpl: 'forge', slot: 'melt' },
  { tpl: 'forge', slot: 'sharpen' },
  { tpl: 'forge', slot: 'punch' },
  { tpl: 'forge', slot: 'quench' },
  // 以下为扩充
  { tpl: 'sawmill', slot: 'beam' },
  { tpl: 'sawmill', slot: 'shingle' },
  { tpl: 'transport', slot: 'hauler' },
  { tpl: 'engineers', slot: 'carpentry' },
  { tpl: 'logging_crew', slot: 'feller' },
  { tpl: 'farming_crew', slot: 'tiller' },
  { tpl: 'sawmill', slot: 'plane' },
  { tpl: 'mining_crew', slot: 'miner' },
  { tpl: 'engineers', slot: 'carpentry' },
  { tpl: 'engineers', slot: 'masonry' },
  { tpl: 'smelter', slot: 'loader' },
  { tpl: 'sawmill', slot: 'door' },
  { tpl: 'sawmill', slot: 'window' },
];
