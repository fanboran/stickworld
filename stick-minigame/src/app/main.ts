/* 正式入口（Web 端）——打开页面就进游戏：量视口、建舞台、加载字体、装配启动。
   带 ?demo= 参数时转去开发入口（演示页目录）。小游戏平台的入口在平台层接入后另立。 */

import { loadFonts } from '@/render/fonts';
import { bootGame, type GameHandle } from './boot';

/** 桌面浏览器上把舞台收成一根手机宽的柱子（逻辑像素）；手机上铺满视口 */
const MAX_W = 480;

function fit(handle: GameHandle, stage: HTMLElement): void {
  const w = Math.min(window.innerWidth, MAX_W);
  const h = window.innerHeight;
  stage.style.width = `${w}px`;
  stage.style.height = `${h}px`;
  handle.resize(w, h);
}

async function main(): Promise<void> {
  if (new URLSearchParams(location.search).has('demo')) {
    await import('./devApp');
    return;
  }
  const stage = document.getElementById('stage')!;
  stage.style.width = `${Math.min(window.innerWidth, MAX_W)}px`;
  stage.style.height = `${window.innerHeight}px`;
  // 字体先到位再装配：控件的测宽有缓存，字体没到就量，之后排版会一直偏
  await loadFonts();
  const handle = bootGame(stage, { w: stage.clientWidth, h: stage.clientHeight });
  fit(handle, stage);
  handle.start();
  window.addEventListener('resize', () => fit(handle, stage));
}

void main();
