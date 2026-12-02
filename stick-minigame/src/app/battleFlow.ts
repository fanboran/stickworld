/* 出征/攻城的界面流程——拿核心编排出的 spec 开演真实战斗，演完用这一场的结算回账并弹战报。
   没有演出层（无头测试、终端）时退化成一条龙：无头打完直接开战报。
   外壳只把桥上的两个入口转给这里，自己不碰战斗与回账。 */

import { assaultCity, planAssault, planTrial, runTrial, settleAssault, settleTrial, type Result } from '../core';
import type { ArmyLast } from '../core/state/types';
import type { Game } from './game';
import type { BattlePort, SheetModel } from './ports';
import type { Platform } from '../platform/types';

export interface BattleFlowPorts {
  /** 现取控制器：重新开局会换掉它 */
  game(): Game;
  battle?: BattlePort;
  platform: Platform;
  /** 外壳的抽屉：开演时收起，战报出来时盖上 */
  sheet(s: SheetModel | null): void;
}

export class BattleFlow {
  constructor(private readonly p: BattleFlowPorts) {}

  /** 出征一处据点（缺省表头那处） */
  trial(site?: string): Result {
    if (this.p.battle?.active()) return { ok: false, why: '正在交战' };
    const game = this.p.game();
    const s = game.s;
    const plan = planTrial(s, site);
    if (!plan.ok) {
      game.toast(plan.why, 'bad');
      return plan;
    }
    const p = plan.plan!;
    if (!this.p.battle) {
      const r = runTrial(s, site);
      this.report(r, 'army');
      return r;
    }
    this.p.sheet(null);
    this.p.battle.play({
      spec: p.spec,
      title: p.title,
      onEnd: result => this.report(settleTrial(s, p, result), 'army'),
    });
    return { ok: true };
  }

  /** 攻取一座城邦 */
  assault(city: string): Result {
    if (this.p.battle?.active()) return { ok: false, why: '正在交战' };
    const game = this.p.game();
    const s = game.s;
    const plan = planAssault(s, city);
    if (!plan.ok) {
      game.toast(plan.why, 'bad');
      return plan;
    }
    const p = plan.plan!;
    if (!this.p.battle) {
      const r = assaultCity(s, city);
      this.report(r, 'map');
      return r;
    }
    this.p.sheet(null);
    this.p.battle.play({
      spec: p.spec,
      title: `攻·${p.city.name}`,
      onEnd: result => this.report(settleAssault(s, p, result), 'map'),
    });
    return { ok: true };
  }

  /** 回账结果 → 战报抽屉；没打成把原因弹出来 */
  private report(r: Result & { report?: ArmyLast }, from: 'army' | 'map'): void {
    if (r.ok && r.report) {
      this.p.sheet({ kind: 'battle', report: r.report, from });
      this.p.platform.vibrate(r.report.won ? 40 : 20);
    } else if (!r.ok) {
      this.p.game().toast(r.why, 'bad');
    }
  }
}
