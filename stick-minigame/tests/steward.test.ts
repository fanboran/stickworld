/* 长线管家补设备——在驻组织缺的软装要按兵装优先补上，空建筑先不装。 */

import { describe, expect, it } from 'vitest';
import { newGame } from '@/core';
import { nextInstall } from '@/core/guide/steward';

describe('管家补设备', () => {
  it('先装兵装线：木工房空着就排组装架，不碰空地', () => {
    const s = newGame(61);
    s.res.lumber = 200;
    s.res.iron_ore = 200;
    s.res.plank = 200;
    s.res.nail = 50;
    s.buildings.woodshop.push({ interior: {}, org: 1, storeys: 1 });
    s.buildings.weavery.push({ interior: {}, org: 2, storeys: 1 });
    // 空建筑不占施工队
    s.buildings.forge.push({ interior: {}, org: 0, storeys: 1 });
    const first = nextInstall(s);
    expect(first?.b).toBe('woodshop');
    expect(first?.item).toBe('assembly_rack');
    // 装完这一件，下一件轮到织坊的裁缝案（盾之后是甲）
    s.buildings.woodshop[0].interior.assembly_rack = true;
    s.buildings.woodshop[0].interior.workbench = true;
    s.buildings.woodshop[0].interior.rope_rack = true;
    s.buildings.woodshop[0].interior.lathe = true;
    s.buildings.woodshop[0].interior.bow_bench = true;
    s.buildings.woodshop[0].interior.arrow_bench = true;
    const second = nextInstall(s);
    expect(second?.b).toBe('weavery');
    expect(second?.item).toBe('tailor_table');
  });
});
