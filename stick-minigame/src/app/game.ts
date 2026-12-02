/* 游戏控制器——把核心模拟、界面模型与城镇生活接成一个"能一直跑的游戏"：
   固定步长推进（倍速只改每帧推几拍，不改拍长）、自动存档、离线结算、把"照做"落成指令并给出反馈。
   它不认识画布与输入：外壳（shell）负责每帧调 update、把点击翻译成 act / focus。 */

import {
  BUILDINGS, ITEMS, ITEM_IDS, TICK_H, advance, advisorSpare, applyAct, checkMilestones, deserialize, lendHand, newGame, serialize, tick,
  type Act, type GameState, type HandOut, type ItemId, type Milestone, type Result,
} from '../core';
import type { Platform } from '../platform/types';
import type { OfflineReport } from '../view/contracts';
import { layoutTown, type Layout } from '../view/layout';
import { newTracker, type Tracker } from '../view/hud';
import { TownLife } from '../view/townLife';
import { knock } from './sfx';

const SAVE_KEY = 'stickminigame.save.v1';
/** 多久自动存一次档（秒） */
const AUTOSAVE = 10;
/** 离线最多补多少游戏时（×1 速下等于离开的秒数）；再久也不补，防止一回来跑半天 */
const OFFLINE_CAP = 3 * 3600;
/** 离线补算的墙钟预算（毫秒）：城镇大了补不满就算到哪算哪 */
const OFFLINE_BUDGET = 1500;
/** 一帧最多推多少拍：标签页睡醒后不许一口气追出几百拍 */
const MAX_TICKS_PER_FRAME = 60;
/** 激励视频加速：看完一段，城镇运转加倍这么久（秒），且这段时间里不能再看 */
const BOOST_SECONDS = 300;
const BOOST_MULT = 2;
/** 两下搭把手之间至少隔多久（真实秒）：连点顺畅，又不至于每帧都算 */
const HELP_GAP = 0.18;

/** 存档信封：状态本体之外，还要记住存档时刻（离线结算用）与跨帧才有的界面状态 */
interface Envelope {
  v: 1;
  savedAt: number;
  state: string;
  speed: number;
  seen: string[];
}

const OK_TEXT: Record<Act['kind'], string> = {
  ensureOrg: '开始筹建',
  build: '已排进施工队列',
  streetExtend: '街面已拓开',
  install: '已排进施工队列',
  intake: '收货已打开',
  pullLead: '人手已调整',
  armyMuster: '已编班',
  armyEquip: '已配装',
  armyTrial: '已出征',
  worldAssault: '已出征',
  orgUpgrade: '已扩编',
  orgExpand: '已扩岗',
  orgRule: '规则已下令',
  marketTake: '已接单',
  marketDeliver: '已交货',
  staff: '人已派上工',
  staffAny: '人已派上工',
};

export class Game {
  s: GameState;
  readonly tr: Tracker;
  readonly life: TownLife;
  layout: Layout;
  /** 刚达成、还没被界面庆祝的里程碑（界面取走后清空） */
  fresh: Milestone[] = [];

  private acc = 0;
  private sinceSave = 0;
  /** 上一次搭把手的时刻（真实秒，与 life.clock 同一时钟） */
  private lastHelp = -9;
  private offs: (() => void)[] = [];

  constructor(readonly platform: Platform, state: GameState, tr: Tracker) {
    this.s = state;
    this.tr = tr;
    this.life = new TownLife(state.seed);
    this.layout = layoutTown(state);
    this.offs.push(platform.onHide(() => this.save()));
  }

  static create(platform: Platform, seed = (Date.now() % 2147483647) | 1): Game {
    return new Game(platform, newGame(seed), newTracker());
  }

  /** 读档；没有存档或存档坏了就新开一局。读到了会先补算离线期间 */
  static load(platform: Platform): { game: Game; offline: OfflineReport | null } {
    const raw = platform.storage.get(SAVE_KEY);
    if (raw) {
      try {
        const env = JSON.parse(raw) as Partial<Envelope>;
        const state = env.state ? deserialize(env.state) : null;
        if (state && typeof env.savedAt === 'number') {
          const tr = newTracker();
          if (env.speed === 1 || env.speed === 2 || env.speed === 3) tr.speed = env.speed;
          for (const id of env.seen ?? []) if ((ITEM_IDS as string[]).includes(id)) tr.seen.add(id as ItemId);
          const game = new Game(platform, state, tr);
          const offline = game.catchUp(Math.max(0, (platform.now() - env.savedAt) / 1000));
          return { game, offline };
        }
      } catch {
        // 坏档：当没有存档，新开一局
      }
    }
    return { game: Game.create(platform), offline: null };
  }

  dispose(): void {
    for (const off of this.offs) off();
    this.offs = [];
    this.life.dispose();
  }

  /** 每帧调一次。dtReal＝真实经过的秒数 */
  update(dtReal: number): void {
    const dt = Math.min(dtReal, 0.1);
    const boosted = this.life.clock < this.tr.boostUntil;
    this.acc += dt * this.tr.speed * (boosted ? BOOST_MULT : 1);
    let n = 0;
    while (this.acc >= TICK_H && n < MAX_TICKS_PER_FRAME) {
      tick(this.s, TICK_H);
      this.acc -= TICK_H;
      n++;
    }
    if (n >= MAX_TICKS_PER_FRAME) this.acc = 0;
    if (n > 0) this.fresh.push(...checkMilestones(this.s));
    this.layout = layoutTown(this.s);
    this.life.update(this.s, dt, this.tr.speed, this.layout);
    this.sinceSave += dt;
    if (this.sinceSave >= AUTOSAVE) this.save();
  }

  setSpeed(n: number): void {
    this.tr.speed = n;
  }

  /** 看一段激励视频换一段加速；正在加速时不能再看。返回是否开始了 */
  async watchBoost(): Promise<boolean> {
    if (this.life.clock < this.tr.boostUntil) return false;
    if (!(await this.platform.showAd())) return false;
    this.tr.boostUntil = this.life.clock + BOOST_SECONDS;
    this.toast(`加速 ${BOOST_SECONDS / 60} 分钟：城镇运转加倍`, 'good');
    return true;
  }

  /** 照做：顾问或提示给出的动作。成功弹一句确认，被拒把原因弹出来 */
  act(a: Act, spare = advisorSpare(this.s)): Result {
    const r = applyAct(this.s, a, spare);
    this.toast(r.ok ? OK_TEXT[a.kind] : r.why, r.ok ? 'good' : 'bad');
    if (r.ok) this.platform.vibrate(12);
    return r;
  }

  /** 搭把手：点一下给队头这张单垫一小段工作量。冷却里的连点直接吞掉（不弹原因，免得刷屏）；
      成了轻震一下、敲一记木槌。返回垫了多少与这一单的方位，界面拿去画跳字、场景拿去扬尘 */
  help(): HandOut & { key: string; vol: number } {
    const ord = this.s.buildOrders[0];
    const key = ord ? (ord.idx < 0 ? `plot:${ord.side}` : `${ord.b}#${ord.idx}`) : '';
    const vol = ord?.vol ?? 0;
    if (!ord) return { ok: false, why: '现在没有在建的东西', left: 0, amount: 0, key, vol };
    if (this.life.clock - this.lastHelp < HELP_GAP) return { ok: false, why: '', left: 0, amount: 0, key, vol };
    const r = lendHand(this.s);
    if (r.ok) {
      this.lastHelp = this.life.clock;
      this.platform.vibrate(10);
      knock(this.platform);
    }
    return { ...r, key, vol };
  }

  toast(text: string, cls: 'good' | 'bad'): void {
    this.tr.toast = { text, cls };
    this.tr.toastUntil = this.life.clock + 2.2;
  }

  save(): void {
    this.sinceSave = 0;
    const env: Envelope = {
      v: 1,
      savedAt: this.platform.now(),
      state: serialize(this.s),
      speed: this.tr.speed,
      seen: [...this.tr.seen],
    };
    try {
      this.platform.storage.set(SAVE_KEY, JSON.stringify(env));
    } catch {
      // 存不进去（满了、被禁）：这一帧不存，下次再试
    }
  }

  /** 删档重开 */
  reset(): void {
    this.platform.storage.remove(SAVE_KEY);
  }

  /** 离线补算：离开的这阵子城镇照常运转。返回给玩家看的结算报告 */
  private catchUp(away: number): OfflineReport | null {
    // 离开不到半分钟不算离线
    if (away < 30) return null;
    const before = this.snapshot();
    const start = this.platform.now();
    let hours = 0;
    const target = Math.min(away, OFFLINE_CAP);
    while (hours < target && this.platform.now() - start < OFFLINE_BUDGET) {
      const chunk = Math.min(50, target - hours);
      advance(this.s, chunk);
      hours += chunk;
    }
    this.layout = layoutTown(this.s);
    const after = this.snapshot();
    const gains = ITEM_IDS.map(id => ({ id, name: ITEMS[id].name, amount: after.res[id] - before.res[id] }))
      .filter(g => g.amount >= 1)
      .sort((a, b) => b.amount - a.amount)
      .slice(0, 6);
    return {
      away,
      hours,
      gains,
      people: after.people - before.people,
      built: this.builtNames(after.built.filter(b => !before.built.includes(b))),
      notes: this.s.feed.filter(f => f.cls === 'good' || f.cls === 'bad').slice(-5).reverse().map(f => f.text),
    };
  }

  private snapshot(): { res: Record<string, number>; people: number; built: string[] } {
    const res: Record<string, number> = {};
    for (const id of ITEM_IDS) res[id] = this.s.res[id] ?? 0;
    const built: string[] = [];
    for (const b of Object.keys(BUILDINGS) as (keyof typeof BUILDINGS)[]) for (let i = 0; i < this.s.buildings[b].length; i++) built.push(`${b}#${i}`);
    return { res, people: Object.keys(this.s.people).length, built };
  }

  /** 离线期间新落成的建筑名（去重） */
  private builtNames(keys: string[]): string[] {
    return [...new Set(keys.map(k => BUILDINGS[k.split('#')[0] as keyof typeof BUILDINGS]?.name).filter((n): n is string => !!n))];
  }
}
