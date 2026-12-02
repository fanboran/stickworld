/* soak——自举之后挂机 3000 时：没人操作也不能崩、不能出负账、结构不能坏。 */

import { describe, expect, it } from 'vitest';
import { FEED_MAX, ITEM_IDS, WIP_CAP, housingCap, resOf, sanityCheck } from '@/core';
import { bootstrap } from './helpers/bootstrap';

describe('soak：自举后挂机 3000 时', () => {
  it(
    '开自动扩建与人事局后挂机 3000 时，账目与结构始终干净',
    () => {
      const b = bootstrap(1);
      const s = b.s;
      // 自动化：工程队自动扩建；人事局自动补员
      const eng = b.orgOf('engineers')!;
      b.try({ type: 'org.setting', org: eng.id, key: 'autoExpand', value: '开' });
      b.build('office');
      b.install('office', 0, 'cabinet');
      b.found(b.hall, 'admin', 'hr');
      const startPop = Object.keys(s.people).length;
      const invariants = (where: string): void => {
        expect(sanityCheck(s), where).toEqual([]);
        for (const id of ITEM_IDS) expect(resOf(s, id), `${where} ${id}`).toBeGreaterThanOrEqual(-1e-6);
        for (const v of Object.values(s.piles)) expect(v, where).toBeGreaterThanOrEqual(-1e-6);
        for (const wips of Object.values(s.wip)) {
          for (const v of Object.values(wips)) {
            expect(v as number, where).toBeGreaterThanOrEqual(-1e-6);
            expect(v as number, where).toBeLessThanOrEqual(WIP_CAP + 1e-6);
          }
        }
        expect(s.feed.length, where).toBeLessThanOrEqual(FEED_MAX);
      };
      invariants('开局');
      for (let i = 0; i < 60; i++) {
        b.employ();
        b.keepWarehouseRoom();
        b.run(50);
        invariants(`第 ${i + 1} 段 50 时（t=${s.hours.toFixed(0)}）`);
      }
      const pop = Object.keys(s.people).length;
      console.log(
        `soak 结束 t=${s.hours.toFixed(0)}时  人口=${pop}/${housingCap(s)}（自举后 ${startPop}）  组织=${s.orgOrder.length}  ` +
          `民居=${s.buildings.house.length}  仓库=${s.buildings.warehouse.length}  铁剑=${resOf(s, 'sword').toFixed(1)}  ` +
          `铁锭=${resOf(s, 'ingot').toFixed(1)}  木炭=${resOf(s, 'charcoal').toFixed(1)}`,
      );
      expect(pop).toBeGreaterThan(10);
      expect(s.hours).toBeGreaterThanOrEqual(3000);
    },
    90000,
  );
});
