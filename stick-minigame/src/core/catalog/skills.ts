/* 技能清单（04-科技系统 §二 技能三类；裁决46：基础行为不算技能）。
   采集三线/搬运/施工是任何单位都能干的基础行为——个体差异走属性（17 号）；
   技能表只留手艺与识字。会/不会二元，无等级无熟练度。 */

export type SkillId = 'carpentry' | 'smithing' | 'alchemy' | 'smelting' | 'literacy' | 'archery' | 'tailoring';

export interface SkillDef {
  id: SkillId;
  name: string;
  /** 一句话：这项手艺管什么——人才卡、技能台账、科研选题共用 */
  desc: string;
  /** 开局创始班底是否自带（裁决48：开局村民基本技能全有；稀缺手艺随移民进场） */
  atStart: boolean;
  /** 移民身上的出现概率（外来成年匠人概率高于本地出生） */
  migRate: number;
  /** 这项手艺是从外地传进来的（征服/移民才会带进来）——影响科研选题排序 */
  foreign: boolean;
}

export const SKILL_IDS: readonly SkillId[] = [
  'carpentry', 'smithing', 'alchemy', 'smelting', 'literacy', 'archery', 'tailoring',
];

export const SKILLS: Record<SkillId, SkillDef> = {
  carpentry: { id: 'carpentry', name: '木工', desc: '刨光、制门、制窗、制弓等细木活的把关手艺', atStart: true, migRate: 0.35, foreign: false },
  smithing:  { id: 'smithing', name: '锻造', desc: '开刃、铸锋、制箭头、冲盔、裁片等铁活的把关手艺', atStart: true, migRate: 0.35, foreign: false },
  alchemy:   { id: 'alchemy', name: '制药', desc: '熬制药水的手艺', atStart: true, migRate: 0.25, foreign: false },
  smelting:  { id: 'smelting', name: '冶炼', desc: '看火候炼铁的手艺', atStart: true, migRate: 0.25, foreign: false },
  literacy:  { id: 'literacy', name: '识字', desc: '读文书写账目——科研院的明面前提', atStart: true, migRate: 0.2, foreign: false },
  archery:   { id: 'archery', name: '射箭', desc: '拉弓放箭的本事——弓手的明面前提', atStart: false, migRate: 0.08, foreign: true },
  tailoring: { id: 'tailoring', name: '裁缝', desc: '缝布甲、缀铁甲的手艺', atStart: false, migRate: 0.08, foreign: true },
};

/** 开局创始班底自带的技能 */
export const START_SKILLS: readonly SkillId[] = SKILL_IDS.filter(id => SKILLS[id].atStart);
