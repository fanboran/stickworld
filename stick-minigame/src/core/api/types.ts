/* 玩家指令——改状态的唯一入口。UI/测试/平台层都只提交 Command，不直接碰状态。
   每条指令都是可序列化的纯数据：录像回放、跨端同步、无头测试都建立在这一点上。 */

import type { ItemId } from '../catalog/items';
import type { BuildingId } from '../catalog/buildings';
import type { OrgTplId } from '../catalog/orgs';
import type { OrderKind, RuleAct, RuleWhen } from '../state/types';

export type { Result } from '../util/result';
export { fail, ok } from '../util/result';

export type Side = 'left' | 'right' | 'sat';

export type Command =
  | { type: 'slot.putBest'; org: number; slot: string }
  | { type: 'slot.put'; org: number; slot: string; pid: number }
  | { type: 'slot.pull'; org: number; slot: string; pid: number }
  | { type: 'person.pull'; pid: number }
  | { type: 'org.found'; host: number; slot: string; tpl: OrgTplId }
  | { type: 'org.foundNow'; host: number; slot: string; tpl: OrgTplId }
  | { type: 'org.cancelTask'; host: number; slot: string }
  | { type: 'org.dissolve'; org: number }
  | { type: 'org.upgrade'; org: number }
  | { type: 'org.expand'; org: number }
  | { type: 'org.auto'; org: number; on: boolean }
  | { type: 'org.setting'; org: number; key: string; value: string }
  /** 搭规则：只改给出的那半（when/act），另一半保持；两半都给 null 即清空这个规则位 */
  | { type: 'org.rule'; org: number; index: number; when?: RuleWhen | null; act?: RuleAct | null }
  /** 供料接线：每样进料至多一条；keep=null 撤掉，否则按 from＋keep 落一条 */
  | { type: 'org.wire'; org: number; item: ItemId; from: number; keep: number | null }
  /** 今日事领奖：做完的任务点一下领取 */
  | { type: 'daily.claim'; id: string }
  /** 签到：日期由外壳按真实时间给（YYYY-MM-DD），同一天只能签一次 */
  | { type: 'checkin.claim'; day: string }
  | { type: 'build.queue'; kind: OrderKind; b: BuildingId; item?: string; idx?: number; side?: Side }
  | { type: 'build.cancel'; index: number }
  | { type: 'build.dismantle'; b: BuildingId; idx: number }
  /** 室内改布局：把一件已装设备挪到第 f 层第 c 格（左缘）；改一次记两个时的返工 */
  | { type: 'building.layout'; b: BuildingId; idx: number; item: string; f: number; c: number }
  /** 拓街：花料把一翼的街面加宽；不占施工队，料到即办 */
  | { type: 'street.extend'; side: 'left' | 'right' }
  | { type: 'policy.intake'; item: ItemId; on: boolean }
  | { type: 'policy.accepts'; item: ItemId; on: boolean }
  | { type: 'train.set'; org: number; goal: string }
  | { type: 'army.muster' }
  | { type: 'army.equip' }
  | { type: 'army.release' }
  | { type: 'army.trial'; site?: string }
  | { type: 'world.assault'; city: string }
  | { type: 'market.take'; id: number }
  | { type: 'market.drop'; id: number }
  | { type: 'market.deliver'; id: number }
  | { type: 'court.choose'; id: number; choice: string };
