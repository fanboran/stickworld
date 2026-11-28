/* 界面音效的总闸——设置里的「音效」开关管这里。
   声音本身由平台层合成（见 platform/web.ts）：不引音频文件，不占小游戏包体。 */

import type { Platform } from '../platform/types';

let on = true;

export const setSfx = (v: boolean): void => {
  on = v;
};

export const sfxOn = (): boolean => on;

/** 木槌敲一下；平台没有音频能力就静默 */
export function knock(platform: Platform): void {
  if (on) platform.sfx?.('knock');
}
