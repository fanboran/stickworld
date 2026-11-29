# -*- coding: utf-8 -*-
"""shell_materials.py —— 材质族表（纯数据，不进 Blender，可在 Blender 之外单测）。

`SHELL_MATERIALS` 是壳体与组合块的材质唯一真相源：墙 / 屋顶 / 木骨 / 窗形 / 层高 / 层数范围 /
建造消耗按材质族取值。块生成器（`block.build_block`）与单块壳体入口（`shells.assemble_shell`）
从这里取行；组合器（`compose.validate`）的合法性「每块层数 ≤ 材质上限」「上轻下重」也读这里，
所以本文件只放数据，不 import 任何要 Blender 的模块。

四族材质的外观识别（同宽并排必须一眼可辨）：
* thatch 茅草：无石勒脚、做旧抹灰编壁 + 木柱木骨、低平茅草顶；只允许 1 层。
* wood 木板：深色石勒脚 + 底层横向木板；上层抹灰填充的露明木骨、前挑（jetty）、木瓦顶。
* stone 石：厚墙（wt 28）+ 白石隅石/腰线、窄窗、石板顶；层数 2~4。
* brick 砖：红砖墙 + 白石腰线/隅石、陶瓦顶；层数 2~5。
"""

#: 墙体/屋顶/木骨按材质族取值。`storeys` 是逐层净高（从地面层起），层数变体取前 n 段。
#: `build_materials` 是建造消耗（设计 §二 的提案基准，静态按材质；L2/经济侧按层数校准）。
SHELL_MATERIALS = {
    "thatch": dict(
        max_floors=1, min_floors=1,
        walls="plaster_old", roof="thatch", frame="timber",
        win_frame="timber", win_layout="single",
        footing=None, footing_h=0.0, wt=16.0,
        storeys=(205.0,), rise=96.0,
        win_ground="cottage_square", win_upper="cottage_square",
        win_scale=1.0, upper_win_scale=1.0,
        quoins=None, belt=None, jetty=0.0,
        # 墙 = 做旧抹灰的编壁（木骨间填灰泥）：与草顶拉开明度，整栋不再读成一只草筐
        walls_upper="plaster_old",
        roof_thickness=18.0, roof_cap=(34.0, 14.0), roof_board=10.0,
        build_materials={"timber": 8, "thatch": 6},
        desc="木柱+编笆 / 茅草顶",
    ),
    "wood": dict(
        max_floors=3, min_floors=1,
        walls="plank_wall", roof="shingle", frame="timber",
        win_frame="timber", win_layout="single",
        footing="stone_dark", footing_h=16.0, wt=20.0,
        storeys=(205.0, 200.0, 200.0), rise=112.0,
        win_ground="town_cross", win_upper="town_cross",
        win_scale=1.0, upper_win_scale=1.0,
        quoins=None, belt="timber", jetty=26.0,
        # 上层 = 抹灰填充的露明木骨（挑台）：底层横木板留住「木纹」，上层靠明暗骨架出木构味。
        # 灰泥的色由块说了算（块 spec 的 `plaster`，七色见 plaster_colors.py）：这里的 walls_upper
        # 是缺省色 cream；外挑 26 px（约 34 cm）——二层比一层凸出，上宽下轻的半木轮廓
        walls_upper="plaster",
        roof_thickness=14.0, roof_cap=(30.0, 14.0), roof_board=9.0,
        build_materials={"plank": 8, "stone": 2, "nail": 1},
        desc="木板墙+石勒脚 / 木瓦顶",
    ),
    "stone": dict(
        max_floors=4, min_floors=2,
        walls="stone", roof="slate", frame=None,
        # 窗框用细白石：与灰石墙同料的框在成图里和墙分不开，读不出窗洞的边
        win_frame="white_stone", win_layout="stone",
        footing="stone_dark", footing_h=22.0, wt=28.0,
        storeys=(215.0, 205.0, 205.0, 205.0), rise=110.0,
        win_ground="stone_arch", win_upper="stone_arch",
        win_scale=0.95, upper_win_scale=0.9,
        quoins="white_stone", belt="white_stone", jetty=0.0,
        roof_thickness=14.0, roof_cap=(28.0, 12.0), roof_board=8.0,
        build_materials={"stone": 10, "lime": 2},
        desc="石墙+灰浆 / 石板顶",
    ),
    "brick": dict(
        max_floors=5, min_floors=2,
        walls="brick", roof="tile", frame=None,
        win_frame="timber", win_layout="single",
        footing="stone_dark", footing_h=20.0, wt=24.0,
        storeys=(220.0, 205.0, 205.0, 205.0, 205.0), rise=118.0,
        win_ground="brick_arch", win_upper="brick_arch",
        win_scale=1.0, upper_win_scale=0.95,
        quoins="white_stone", belt="white_stone", jetty=0.0,
        roof_thickness=15.0, roof_cap=(30.0, 15.0), roof_board=9.0,
        build_materials={"brick": 10, "tile": 4, "lime": 2},
        desc="红砖墙+白石腰线 / 陶瓦顶",
    ),
}

#: 上轻下重的材质权重（装配器设计 §四；19 §5.6）：垂直堆叠的块自下而上权重不增——
#: 茅草 1 < 木 2 < 石 3 = 砖 3。
MATERIAL_WEIGHT = {"thatch": 1, "wood": 2, "stone": 3, "brick": 3}
