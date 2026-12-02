/* 假战场的"规则常数"——走速、出手周期、命中帧、伤害与护甲减伤。
   只是一组让画面像在打仗的数字，不是战斗系统的平衡值；剧本（script.ts）与战果推演（scriptFx.ts）共用。 */

import type { ArmorId, WeaponId } from "../battleView";

export const WALK = 2.2;
export const RUN = 3.6;
/** 命中帧在出手周期里的位置；硬直时长（秒） */
export const HIT = 0.32;
export const STUN = 0.3;
export const DMG: Record<WeaponId, number> = { sword: 22, spear: 26, bow: 6, tool: 12, fist: 6, giant_club: 48 };
export const PERIOD: Record<WeaponId, number> = { sword: 1, spear: 1.7, bow: 2.6, tool: 1.5, fist: 0.9, giant_club: 2.4 };
/** 兵刃的触及距离（H）：双方站位差小于它就算够着 */
export const REACH: Record<WeaponId, number> = { sword: 0.7, spear: 1.35, bow: 0.6, tool: 0.6, fist: 0.6, giant_club: 1.7 };
export const ARMOR: Record<ArmorId, number> = { padded_armor: 0.65, lamellar: 0.4 };
