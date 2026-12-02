/* 持械姿势表——每种武器"平时怎么拿"（待机 / 走 / 跑）。动作片段（clips.ts）只写偏离这些姿势的部分，
   没写的通道自动落回本表，所以换武器不用重写整套动作。
   书写用度；legNIK 类字段是"脚踩在哪"（相对身体原点，[x, 抬高]），编译时反解成大腿/小腿角度，保证脚落地不悬空。 */

import type { WeaponId } from "../battleView";
import type { Channel } from "./rig";

/** 一份姿势书写：只写关心的通道，其余落回基底 */
export type PV = { [K in Channel]?: number } & {
  footNIK?: readonly [number, number];
  footFIK?: readonly [number, number];
};

const LEGS_STAND = { hipX: 0, hipZ: 0.485, footNIK: [0.06, 0] as const, footFIK: [-0.05, 0] as const };
/** 迎敌站架：重心略降、前后开立 */
const LEGS_BRACE = { hipX: 0.01, hipZ: 0.462, footNIK: [0.19, 0] as const, footFIK: [-0.15, 0] as const };
const UP = { torso: 4, bend: 2, head: 1 };

export interface Stance {
  idle: PV;
  walk: PV;
  run: PV;
}

export const STANCE: Record<WeaponId, Stance> = {
  sword: {
    // 剑举在胸前偏上，剑尖斜向前上——随时能劈的戒备
    idle: { ...LEGS_BRACE, ...UP, armN: 45, elbN: 75, wpn: 32, armF: 40, elbF: 95, shield: 0.45 },
    walk: { ...LEGS_STAND, torso: 4, bend: 1, head: 0, armN: 18, elbN: 22, wpn: 150 },
    run: { ...LEGS_STAND, torso: 13, bend: 6, head: -5, armN: 42, elbN: 62, wpn: 118 },
  },
  spear: {
    // 双手握矛、矛尖略朝上前指
    idle: { ...LEGS_BRACE, ...UP, armN: 30, elbN: 55, wpn: 75, grip2: 1 },
    walk: { ...LEGS_STAND, torso: 3, bend: 0, head: 0, armN: 8, elbN: 10, wpn: 4, grip2: 0 },
    run: { ...LEGS_STAND, torso: 14, bend: 6, head: -5, armN: 55, elbN: 50, wpn: 72, grip2: 1 },
  },
  bow: {
    // 弓在远侧手，垂在体侧；wpn 通道对弓表示瞄准仰角
    idle: { ...LEGS_STAND, ...UP, armF: 12, elbF: 18, wpn: 0, armN: 10, elbN: 15 },
    walk: { ...LEGS_STAND, torso: 3, bend: 0, head: 0, armF: 14, elbF: 20, wpn: 0, armN: 0, elbN: 25 },
    run: { ...LEGS_STAND, torso: 14, bend: 6, head: -5, armF: 22, elbF: 32, wpn: 0, armN: 25, elbN: 95 },
  },
  tool: {
    // 农具扛在肩上，斧头探到脑后
    idle: { ...LEGS_BRACE, ...UP, armN: 62, elbN: 92, wpn: -22, armF: 5, elbF: 10 },
    walk: { ...LEGS_STAND, torso: 5, bend: 2, head: 0, armN: 62, elbN: 92, wpn: -22, armF: 0, elbF: 25 },
    run: { ...LEGS_STAND, torso: 14, bend: 8, head: -6, armN: 58, elbN: 98, wpn: -26, armF: 12, elbF: 80 },
  },
  fist: {
    // 徒手护头
    idle: { hipZ: 0.468, footNIK: [0.1, 0], footFIK: [-0.08, 0], torso: 8, bend: 8, head: 4, armN: 62, elbN: 118, armF: 48, elbF: 125 },
    walk: { ...LEGS_STAND, torso: 4, bend: 1, head: 0, armN: 0, elbN: 30, armF: 0, elbF: 30 },
    run: { ...LEGS_STAND, torso: 15, bend: 7, head: -5, armN: 30, elbN: 100, armF: 30, elbF: 100 },
  },
  giant_club: {
    // 木桩当拐杖拄在手边，桩头高过头顶
    idle: { ...LEGS_BRACE, torso: 6, bend: 4, head: 2, armN: 32, elbN: 12, wpn: 8, armF: 5, elbF: 10 },
    walk: { ...LEGS_STAND, torso: 7, bend: 3, head: 0, armN: 30, elbN: 15, wpn: 20, armF: 0, elbF: 25 },
    run: { ...LEGS_STAND, torso: 16, bend: 9, head: -6, armN: 60, elbN: 20, wpn: 62, grip2: 1 },
  },
};

/** 摆臂幅度（度）：[远臂走, 远臂跑, 近臂走, 近臂跑]。手里有东西的手臂（盾、弓、双手武器）在 anim.ts 里另判 */
export const SWING: Record<WeaponId, [number, number, number, number]> = {
  sword: [26, 44, 0, 0],
  spear: [26, 44, 0, 0],
  bow: [0, 0, 26, 44],
  tool: [26, 44, 0, 0],
  fist: [26, 44, 26, 44],
  giant_club: [24, 40, 0, 0],
};
