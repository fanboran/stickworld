/* 微信小游戏入口——打包成 game.js。平台对象从全局拿（wx 就挂在 GameGlobal 上）。 */

import type { WxApi } from '@/platform/wx';
import { startWxGame } from './start';

const g = globalThis as unknown as { wx?: WxApi; GameGlobal?: { wx?: WxApi } };
const wx = g.wx ?? g.GameGlobal?.wx;

if (wx) {
  void startWxGame(wx, { asciiIcons: true }).then(handle => {
    // 真机调试时在控制台敲 __stick 看状态
    (g as { __stick?: unknown }).__stick = handle;
  });
} else {
  // 不在小游戏环境里：留一句可诊断的错，别静默白屏
  console.error('[stick] 没找到 wx：这个包要在微信小游戏里跑');
}
