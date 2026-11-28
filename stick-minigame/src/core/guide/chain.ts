/* 成立一个组织要沿着哪条上级链走：子组织 → 它挂在哪个父组织下（槽位取目录的 host） */

import type { OrgTplId } from '../catalog/orgs';

export const PARENT: Partial<Record<OrgTplId, OrgTplId>> = {
  prod_bureau: 'hall', engineers: 'prod_bureau', mfg_center: 'prod_bureau', gather_center: 'prod_bureau',
  logging_crew: 'gather_center', mining_crew: 'gather_center', farming_crew: 'gather_center',
  transport: 'hall', hr: 'hall', intel: 'hall', army: 'hall', research: 'hall', training_camp: 'army',
  sawmill: 'mfg_center', forge: 'mfg_center', smelter: 'mfg_center', kiln_crew: 'mfg_center',
  pharmacy: 'mfg_center', woodshop: 'mfg_center', weaver: 'mfg_center',
};
