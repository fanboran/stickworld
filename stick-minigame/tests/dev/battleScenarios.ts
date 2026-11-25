/* 战斗对照场景库（开发工装）——配平对照组 battleLab 与逐拍追踪 battleTrace 共用。
   一个场景＝(seed) => BattleSpec；名字即场景标识。 */
import { field, type Make } from "../helpers/battleFixtures";
import { squad } from "../helpers/battleFixtures";
import { archer, fighter, militia, spearman, swordsman, troop } from "../helpers/battleFixtures";
import type { BattleSpec } from "@/core/battle";

type Order = "attack" | "hold" | "charge" | undefined;

/** 两个同规模同兵种的班对撞；可指定双方开局号令、是否交给敌将 AI */
const vs =
  (a: Order, d: Order, n = 8, mkA: Make = swordsman, mkD: Make = swordsman, auto = true) =>
  (seed: number): BattleSpec => {
    const spec = field({ attacker: [troop(n, mkA, "攻")], defender: [troop(n, mkD, "守")] })(seed);
    if (a) spec.attacker.defaultOrder = a;
    if (d) spec.defender.defaultOrder = d;
    if (!auto) spec.auto = [false, false];
    return spec;
  };

/** 分成三个班的 n 人 */
const big = (n: number, name: string) => [
  troop(Math.ceil(n / 3), swordsman, `${name}甲`),
  troop(Math.ceil(n / 3), swordsman, `${name}乙`),
  troop(n - 2 * Math.ceil(n / 3), swordsman, `${name}丙`),
];
const mixedA = (seed: number): BattleSpec =>
  field({ attacker: [troop(6, swordsman, "攻"), troop(6, archer, "弓")], defender: [troop(12, swordsman, "守")] })(seed);
const mixedD = (seed: number): BattleSpec =>
  field({ attacker: [troop(12, swordsman, "攻")], defender: [troop(6, swordsman, "守"), troop(6, archer, "守弓")] })(seed);
const lamellar = (name: string) => fighter(name, { weapon: "sword", armor: "lamellar" });
const fortressHeavy = (seed: number): BattleSpec =>
  field({
    form: "fortress",
    attacker: [troop(16, lamellar, "攻"), troop(8, archer, "弓")],
    defender: [troop(4, swordsman, "守"), troop(4, archer, "守弓")],
  })(seed);

export const SCENARIOS: Record<string, (seed: number) => BattleSpec> = {
  "8v8": vs(undefined, undefined),
  "12v12": vs(undefined, undefined, 12),
  "16v16": (seed) => field({ attacker: big(16, "攻"), defender: big(16, "守") })(seed),
  "进守-无将": vs("attack", "hold", 8, swordsman, swordsman, false),
  "冲守-无将": vs("charge", "hold", 8, swordsman, swordsman, false),
  "冲矛守-无将": vs("charge", "hold", 8, swordsman, spearman, false),
  "进矛守-无将": vs("attack", "hold", 8, swordsman, spearman, false),
  "矛进守-无将": vs("attack", "hold", 8, spearman, swordsman, false),
  "矛对剑": vs(undefined, undefined, 8, spearman, swordsman),
  "剑对矛": vs(undefined, undefined, 8, swordsman, spearman),
  "弓对农具": vs(undefined, undefined, 6, archer, militia),
  "弓对剑": vs(undefined, undefined, 6, archer, swordsman),
  "剑弓攻-剑守": mixedA,
  "剑攻-剑弓守": mixedD,
  "要塞-重兵": fortressHeavy,
  "城镇": (seed) =>
    field({
      form: "town",
      attacker: big(14, "攻"),
      defender: [squad([fighter("勇", { weapon: "sword", armor: "lamellar", helm: true }), ...Array.from({ length: 5 }, (_, i) => militia(`勇${i}`))])],
    })(seed),
};
