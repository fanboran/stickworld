/* 黄金测试——自举到第一把铁剑。
   这是"游戏能玩"的底线证明：十个人的落脚点，只靠玩家指令，能把组织树搭到锻造坊并炼出第一把剑。 */

import { describe, expect, it } from 'vitest';
import { collectCrews, housingCap, newGame, resOf, sanityCheck } from '@/core';
import { Bot, TIMELINE } from './helpers/bot';
import { runBootstrap } from './helpers/bootstrap';

describe('黄金路径：自举到第一把铁剑', () => {
  it(
    '从落脚点到第一把铁剑，1500 时内走通，全程账目干净',
    () => {
      const b = new Bot(newGame(1));
      try {
        runBootstrap(b);
        b.until(() => b.res('sword') >= 1, 1200, '第一把铁剑');
      } catch (e) {
        // 失败先把现场打出来，再让测试红
        console.log((e as Error).message);
        throw e;
      }
      const s = b.s;
      b.mark('第一把铁剑');
      // 里程碑时间线：节奏卡在哪一段一眼可见
      console.log('时间线：' + TIMELINE.map(([name, t]) => `${name}@${t.toFixed(0)}时`).join(' → '));
      console.log(
        `第一把铁剑 @${s.hours.toFixed(0)}时（约 ${Math.round(s.hours / 60)} 分钟 ×1 速）  ` +
          `人口=${Object.keys(s.people).length}/${housingCap(s)}  组织=${s.orgOrder.length}  民居=${s.buildings.house.length}`,
      );
      expect(s.hours).toBeLessThan(1500);
      expect(resOf(s, 'sword')).toBeGreaterThanOrEqual(1);
      expect(sanityCheck(s)).toEqual([]);
      // 施工队三行齐全（脚本派过小工/木匠/瓦匠）
      const crews = collectCrews(s);
      expect(crews.laborer.length).toBeGreaterThanOrEqual(1);
      expect(crews.carpenter.length).toBeGreaterThanOrEqual(1);
      expect(crews.roofer.length).toBeGreaterThanOrEqual(1);
    },
    60000,
  );
});
