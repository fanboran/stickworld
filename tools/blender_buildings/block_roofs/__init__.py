# -*- coding: utf-8 -*-
"""block_roofs —— 块生成器（`block.build_block`）的屋顶子域：`docs/技术/架构/建筑管线/块组合装配器.md`
§2.1 屋顶词表的四种屋顶，按 `spec["roof"]` 分派：
* `eave`（檐口朝街）的敞开块直接走 `buildings.roof_gable`——单块壳体卡的既有做法，一笔不动；
* `eave` 且块 spec 写了 `roof_shape="round"`（茅草）→ `round_eave`（胖拱截面 + 垂坠草须，PB-12g）；
* `eave` 且有贴建侧（`spec["closed"]`）→ `eave_joined`（屋面）+ `gable_end`（贴建侧的山墙不开洞）；
* `gable`（山墙朝街）→ `gable_front`；
* `stepped`（阶梯山墙，红砖 + 白隅石）→ `stepped_front`：前山墙砌成一列自下而上收窄的砖阶，
  每级压白石，屋面同 `gable`；
* `shed`（单坡）→ `shed_line`（定屋面线）→ `shed_shell`（墙顶顺坡收口）→ `shed_frame`（前脸木骨）
  → `shed_roof`。

一种屋顶一个文件，做法与缘由写在各自文件的头注；`kit.py` 是共用常量与小工具。`block.py` 只认包名
（`import block_roofs as R`），函数在包的这一层转出。坐标约定同 `buildings.py`：正面朝 -Y、+Z 向上；
`s = +1` 表示低侧 / 敞开侧在 +X（右），`-1` 在左。
"""

from .eave import eave_joined, gable_end
from .gable import gable_front
from .round import round_eave
from .shed import shed_frame, shed_line, shed_roof, shed_shell
from .stepped import (CAP_H_MAX, CAP_H_MIN, LIFT_MAX, LIFT_MIN, QUOIN_RHYTHMS,
                      STEP_EDGE, STEPS_MAX, STEPS_MIN, TAPER_MAX, TAPER_MIN,
                      TOP_FRAC_MAX, TOP_FRAC_MIN, stepped_front)

__all__ = ["eave_joined", "gable_end", "gable_front", "round_eave", "shed_line",
           "shed_shell", "shed_frame", "shed_roof",
           "stepped_front", "STEP_EDGE",
           "STEPS_MIN", "STEPS_MAX", "TOP_FRAC_MIN", "TOP_FRAC_MAX",
           "LIFT_MIN", "LIFT_MAX", "TAPER_MIN", "TAPER_MAX",
           "CAP_H_MIN", "CAP_H_MAX", "QUOIN_RHYTHMS"]
