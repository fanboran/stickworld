/* 外壳文案表——指令回执、页签中文名、页签该去哪个空岗找人。
   集中放一处，外壳只留编排，不夹带文案细节。 */

import type { Command, TabId } from '../core';

/** 指令办成后的反馈文案（补员这类带人名的由调用方另弹） */
export const DONE_TEXT: Partial<Record<Command['type'], string>> = {
  'build.queue': '已排进施工队列',
  'build.cancel': '施工单已撤',
  'build.dismantle': '已拆除，料回了一部分',
  'street.extend': '街面拓开了',
  'slot.pull': '已撤下',
  'person.pull': '已撤下',
  'train.set': '训练目标已定',
  'org.auto': '托管已切换',
  'org.rule': '规则已下令',
  'army.muster': '编进常备军了',
  'army.equip': '从仓库配了装',
  'army.release': '兵已复员回城',
};

/** 页签中文名（锁定提示用） */
export const TAB_NAME: Record<TabId, string> = { town: '城镇', org: '组织', personnel: '人员', warehouse: '仓库', army: '军备', map: '地图', overview: '总览' };
/** 页面的信息有主人：这页归市政厅哪个槽管——空岗时把玩家带到市政厅去派人 */
export const TAB_SLOT: Partial<Record<TabId, string>> = {
  org: 'admin', personnel: 'admin', warehouse: 'transport', army: 'military', map: 'military', overview: 'intel',
};
