/* 出征与攻城的「编排→演出→回账」两段式：编排不动账，演完才回；跳过走同一份 spec 的确定性结算。
   外壳在有演出层时不开无头结算，战斗演完才弹战报。 */

import { describe, expect, it } from 'vitest';
import {
  addImmigrant, addOrgRaw, armyView, ensureWorld, muster, planAssault, planTrial, PLAYER, runTrial, settleAssault, settleTrial,
} from '@/core';
import { runBattle } from '@/core/battle';
import { Shell } from '@/app/shell';
import type { BattleHud, BattleMovie, BattlePort, ScenePort, UiPort } from '@/app/ports';
import { Game } from '@/app/game';
import type { HudModel, TownView } from '@/view/contracts';
import { fakePlatform } from './helpers/fakePlatform';

/** 一支有常备军、也有待业者的城（与 army.test 的白盒立军同口径） */
function armyTown() {
  const { platform } = fakePlatform();
  const game = Game.create(platform, 3);
  const s = game.s;
  addOrgRaw(s, 'army');
  for (let i = 0; i < 10; i++) addImmigrant(s);
  muster(s);
  return { game, s };
}

class FakeBattle implements BattlePort {
  movie: BattleMovie | null = null;
  played = 0;
  frames = 0;
  play(m: BattleMovie): void {
    this.movie = m;
    this.played++;
  }
  frame(): void {
    this.frames++;
  }
  skip(): void {
    const m = this.movie;
    if (!m) return;
    this.movie = null;
    m.onEnd(runBattle(m.spec));
  }
  stop(): void {
    this.movie = null;
  }
  active(): boolean {
    return this.movie !== null;
  }
  hud(): BattleHud | null {
    return this.movie ? { title: this.movie.title, ours: 9, theirs: 4 } : null;
  }
  resize(): void {}
  dispose(): void {
    this.movie = null;
  }
}

class Scene implements ScenePort {
  resize(): void {}
  setView(_v: TownView): void {}
  render(): void {}
  setCamera(): void {}
  panBy(): void {}
  zoomAt(): void {}
  screenToWorld(x: number, y: number) {
    return { x, y };
  }
  pick(): string | null {
    return null;
  }
  focusOn(): void {}
  dispose(): void {}
}

class Ui implements UiPort {
  models: HudModel[] = [];
  huds: (BattleHud | null)[] = [];
  draw(model: HudModel, _sheet: unknown, _dt: number, battle: BattleHud | null = null): void {
    this.models.push(model);
    this.huds.push(battle);
  }
  resize(): void {}
  hitTest(): boolean {
    return false;
  }
  setTab(): void {}
  celebrate(): void {}
  dispose(): void {}
}

describe('出征两段式', () => {
  it('编排只出 spec 不动账；按 spec 无头打完再回账，与一条龙的 runTrial 同一结果', () => {
    const a = armyTown().s;
    const beforeWins = a.army.wins ?? 0;
    const p = planTrial(a);
    expect(p.ok).toBe(true);
    if (!p.ok) return;
    expect(p.plan!.spec.attacker.squads.length).toBeGreaterThan(0);
    // 编排本身不动胜负、不发战利品
    expect(a.army.wins ?? 0).toBe(beforeWins);
    expect(a.army.last).toBeFalsy();

    const b = armyTown().s;
    const oneShot = runTrial(b);
    const settled = settleTrial(a, p.plan!, runBattle(p.plan!.spec));
    expect(settled.ok).toBe(true);
    expect(settled.report).toEqual(oneShot.report);
    expect(a.army.last).toEqual(b.army.last);
  });

  it('攻城同样两段式：打完才易手与回账', () => {
    const { s } = armyTown();
    const city = ensureWorld(s).find(c => c.owner !== PLAYER)!;
    const p = planAssault(s, city.id);
    expect(p.ok).toBe(true);
    if (!p.ok) return;
    expect(city.owner).not.toBe(PLAYER);
    const r = settleAssault(s, p.plan!, runBattle(p.plan!.spec));
    expect(r.ok).toBe(true);
    expect(r.report).toBeTruthy();
    if (r.report!.won) expect(city.owner).toBe(PLAYER);
    expect(s.army.last).toBe(r.report);
  });
});

describe('外壳接战斗演出', () => {
  it('出征先开演不弹战报；跳过用同一份 spec 结算，弹战报且只回一次账', () => {
    const { game } = armyTown();
    const battle = new FakeBattle();
    const ui = new Ui();
    const { platform } = fakePlatform();
    const shell = new Shell({ platform, game, scene: new Scene(), ui, battle }, null, null, null);
    const wins = game.s.army.wins ?? 0;

    const r = shell.bridge.armyTrial('camp');
    expect(r.ok).toBe(true);
    expect(battle.played).toBe(1);
    expect(shell.sheet).toBeNull();
    // 演出期间界面只拿到战况条，不拿城镇 HUD
    shell.frame(1 / 60);
    expect(ui.huds.at(-1)?.title).toContain('营地');
    expect(ui.models.length).toBe(1);

    shell.bridge.skipBattle();
    expect(battle.active()).toBe(false);
    expect(shell.sheet?.kind).toBe('battle');
    expect(game.s.army.wins).toBe(wins + 1);
    const once = game.s.army.last;
    // 已收摊再跳过：不重复结算
    shell.bridge.skipBattle();
    expect(game.s.army.last).toBe(once);
    expect(game.s.army.wins).toBe(wins + 1);
    shell.dispose();
  });

  it('军备页的士兵数在开演时不被提前改掉；战报关掉回到军备页', () => {
    const { game } = armyTown();
    const battle = new FakeBattle();
    const { platform } = fakePlatform();
    const shell = new Shell({ platform, game, scene: new Scene(), ui: new Ui(), battle }, null, null, null);
    const total = armyView(game.s).total;
    shell.bridge.armyTrial('camp');
    expect(armyView(game.s).total).toBe(total);
    battle.skip();
    expect(shell.sheet?.kind).toBe('battle');
    shell.bridge.closeSheet();
    expect(shell.sheet?.kind).toBe('army');
    shell.dispose();
  });
});
