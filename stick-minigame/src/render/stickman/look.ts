/* 火柴人的外观——阵营色与随身装备。双方一眼分清靠体色：我方炭黑＋琥珀头带，敌方暗红棕。
   颜色在这里一次算好存进 StickLook（含受击闪白的配色），绘制循环里不再做字符串拼接。 */

import type { ArmorId, Side, UnitRole, WeaponId } from "../battleView";
import { mix } from "../sketch";
import { COLOR, PALETTE } from "../tokens";

export interface StickLook {
  weapon: WeaponId;
  shield: boolean;
  armor: ArmorId | null;
  helm: boolean;
  giant: boolean;
  role: UnitRole;
  /** 近侧肢体色 */
  body: string;
  /** 远侧肢体色：比体色浅一成多，叠在一起时能分出前后 */
  bodyFar: string;
  /** 受击闪白时的两种体色 */
  bodyHit: string;
  bodyFarHit: string;
  /** 剪影外的一圈浅描边（"贴纸"感，也让人从背景里跳出来） */
  outline: string;
  outlineHit: string;
  /** 头带色（只有我方戴）；null＝不画 */
  band: string | null;
  /** 矛缨一类的本方点缀色 */
  accent: string;
  /** 背旗色 */
  flag: string;
  /** 指挥官披风色 */
  cape: string;
  /** 受击闪白 0~1 */
  flash: number;
}

const SIDE_BODY = ["#1e1c22", "#5a2a22"] as const;
const SIDE_BAND: readonly [string, null] = [COLOR.accent, null];
const SIDE_ACCENT = [COLOR.accent, PALETTE.red[0]] as const;
const SIDE_FLAG = [COLOR.accent, PALETTE.red[1]] as const;
const SIDE_CAPE = ["#2f4a5a", "#7a2a22"] as const;

export function createLook(side: Side): StickLook {
  const body = SIDE_BODY[side];
  return {
    weapon: "fist",
    shield: false,
    armor: null,
    helm: false,
    giant: false,
    role: "soldier",
    body,
    bodyFar: mix(body, "#fff6e8", 0.13),
    bodyHit: "#fffdf7",
    bodyFarHit: "#ffe9b8",
    outline: "#fbf4e4",
    /** 闪白时的描边换成墨色：白衣白边在亮地上会整个人消失 */
    outlineHit: "#2b2622",
    band: SIDE_BAND[side],
    accent: SIDE_ACCENT[side],
    flag: SIDE_FLAG[side],
    cape: SIDE_CAPE[side],
    flash: 0,
  };
}
