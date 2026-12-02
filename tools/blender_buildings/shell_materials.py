# -*- coding: utf-8 -*-
"""shell_materials.py —— 材质族表（纯数据，不进 Blender，可在 Blender 之外单测）。

`SHELL_MATERIALS` 是壳体与组合块的材质唯一真相源：墙 / 屋顶 / 木骨 / 窗形 / 层高 / 层数范围 /
建造消耗按材质族取值。块生成器（`block.build_block`）与单块壳体入口（`shells.assemble_shell`）
从这里取行；组合器（`compose.validate`）的合法性「每块层数 ≤ 材质上限」「上轻下重」也读这里，
所以本文件只放数据，不 import 任何要 Blender 的模块。

四族材质的外观识别（同宽并排必须一眼可辨）：
* thatch 茅草：无石勒脚、做旧抹灰编壁 + 木柱木骨、低平茅草顶；只允许 1 层。
* wood 木板：深色石勒脚 + 底层横向木板；上层抹灰填充的露明木骨、前挑（jetty）、木瓦顶。
* stone 石砖：厚墙（wt 28）+ 白石隅石/腰线、窄窗、石板顶；层数 2~4。方石料、错缝的**石砖砌体**，
  是与乱石琢石混排的点缀类型。
* brick 砖：红砖墙 + 白石腰线/隅石/窗框/券石/窗台、陶瓦顶（配方可按变体换筒瓦 `pantile`）；层数 2~5。
  窗与门框取白石（同 stone 族）：红砖墙上的同料砖券、深木框都读不出洞边。
* rubble 乱石琢石：**城镇主流**（19 §5.7）。米黄近方形大石的主墙 + 蓝灰小石的腰线 / 勒脚 / 檐口压条，
  石板顶（配方可按变体换石片顶 `stone_slab`）；不出隅石；层数 1~4。墙与腰线是贴图材质（`materials.MASONRY_TEX`，
  贴图取自创始人给的砖石材质样例，手绘平涂风）。窗框用深木框、券石/窗台用蓝灰石（与腰线同料）——同料框在浅米墙上
  读不出窗洞的边（同 stone 族「白石框」的道理）。
* greenhouse 玻璃花房：锻铁骨架 + 铅条玻璃（墙与顶都是 leaded 玻璃、骨架全是铁件），
  低窗台铁框大铅条玻璃窗；单层或两层。不是砌体，重量同木（2）——玻璃与铁，比砖石轻。

材质行里「只有部分族才写」的可选键（没写 = 既有做法，逐一见 `block.py` / `block_trim.py` / `block_openings.py`）：
* `belt_h` / `belt_out` / `belt_side_out`   腰线的高、正面外扩、侧面外扩（缺省 14 / 5 / 上限 5 px；
  侧面外扩的带顶在烘卡俯角下读成贴着墙边的竖带，不出隅石的族给 0）；
* `footing_side_out`       勒脚的侧面外扩（缺省 5 px；道理同上，乱石琢石给 0）；
* `cornice` / `cornice_h` 檐口压条的料与高：墙顶与屋顶之间一道薄带，出屋顶前落笔（缺省不出）；
* `rake`                  山墙压顶的料（山墙朝街的屋顶用；缺省回落 `quoins`）；
* `win_lintel` / `win_trim` / `win_sill` / `win_lip`  窗的楣石 / 洞外压边 / 窗台 / 窗台薄唇的料
  （缺省取窗规格表 `WINDOW_SPEC` 里的写法）；
* `door_sill`             门槛石的料（缺省 `stone`）；
* `chimney_mat` / `chimney_cap`  烟囱柱身 / 压顶的料（缺省按材质名分：茅草 `stone_dark`、其余 `brick` + 白石压顶）；
* `pilaster`              壁柱的料（缺省：砖石宿主白石、木宿主木料）。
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
        # 窗框白石（与 stone 族同口径）：砖砌立面用白石框 + 白石券 / 窗台，与红砖墙拉开；
        # 木框在红砖上读成一条深色贴边，门框也跟着换成白石（石造立面的门框取 win_frame）
        win_frame="white_stone", win_layout="single",
        footing="stone_dark", footing_h=20.0, wt=24.0,
        storeys=(220.0, 205.0, 205.0, 205.0, 205.0), rise=118.0,
        win_ground="brick_arch", win_upper="brick_arch",
        win_scale=1.0, upper_win_scale=0.95,
        quoins="white_stone", belt="white_stone", jetty=0.0,
        roof_thickness=15.0, roof_cap=(30.0, 15.0), roof_board=9.0,
        build_materials={"brick": 10, "tile": 4, "lime": 2},
        desc="红砖墙+白石腰线 / 陶瓦顶",
    ),
    # 乱石琢石（城镇主流，19 §5.7）：主墙 = 样例材质 A（暖米白石灰岩，一张贴图 2.45 米 → 每层约 49 cm、
    # 块宽 34~83 cm），腰线 / 勒脚 / 檐口压条 / 山墙压顶 = 材质 B（蓝灰挑檐扁石）。尺度换算
    # 1 px ≈ 1.31 cm：腰线 66 px = 0.86 米、外扩 17 px = 22 厘米；檐口压条 10 px = 0.14 米；勒脚 9 px = 12 厘米。
    "rubble": dict(
        max_floors=4, min_floors=1,
        walls="limestone", roof="slate", frame=None,
        # 窗框深木、券石/窗台用蓝灰石（与腰线同料）：同料石框贴在浅米墙上读不出洞边
        # （stone 族用白石框是同一个道理）；拱形几何不动，只换料
        win_frame="timber", win_layout="stone",
        win_ground="stone_arch", win_upper="stone_arch",
        win_lintel="bluestone", win_trim="bluestone",
        win_sill="bluestone", win_lip="bluestone",
        door_sill="bluestone",
        footing="bluestone", footing_h=9.0, footing_side_out=0.0, wt=28.0,
        # 层高 = 楼板到楼板：腰线（66）挂在下一层顶部，其下要装得下整扇拱窗（窗台 62 + 矩形段 77 +
        # 拱头 37 = 176）再留余量 → 66 + 176 + 15 = 257；首层比标准层高 10（同石砖族 215 / 205 的关系）
        storeys=(267.0, 257.0, 257.0, 257.0), rise=110.0,
        win_scale=0.95, upper_win_scale=0.9,
        quoins=None, belt="bluestone", belt_h=66.0, belt_out=17.0, belt_side_out=0.0, jetty=0.0,
        rake="bluestone", cornice="bluestone", cornice_h=10.0,
        # 烟囱通体主墙同料、蓝灰压顶（样例塔顶烟囱的做法）；壁柱蓝灰石（与窗台/腰线同料）
        chimney_mat="limestone", chimney_cap="bluestone", pilaster="bluestone",
        roof_thickness=14.0, roof_cap=(28.0, 12.0), roof_board=8.0,
        build_materials={"stone": 10, "lime": 2},
        desc="乱石琢石+蓝灰腰线 / 石板顶",
    ),
    # 玻璃花房 / 炼金温室（PB-12f）：**锻铁骨架 + 铅条玻璃**。墙与顶都是 leaded 玻璃
    # （`glass_lead`：菱形铅条分格、透光），木骨换成 `iron`——竖棂 / 横带 / 斜撑全是铁件；
    # 窗是整开间的大铅条玻璃（`WINDOW_SPEC["greenhouse"]`：低窗台、铁框铁窗台、4×5 分格）。
    # 玻璃顶的檐口不做瓦当：屋面料的压顶 / 封檐 / 望板按行的 `roof_cap_mat` / `roof_under`
    # 走铁件（`block.build_block` 透传给 `buildings.roof_gable` / `roof_gable_y`）。
    # 层高比民居高一档（240 / 226）：温室要高窗台以上的净空，单层也不显矮。
    "greenhouse": dict(
        max_floors=2, min_floors=1,
        walls="glass_lead", roof="glass_roof", frame="iron",
        win_frame="iron", win_layout="single",
        footing="stone_dark", footing_h=14.0, wt=10.0,
        storeys=(240.0, 226.0), rise=96.0,
        win_ground="greenhouse", win_upper="greenhouse",
        win_scale=1.0, upper_win_scale=0.88,
        quoins=None, belt="iron", jetty=0.0,
        walls_upper="glass_lead",
        roof_thickness=10.0, roof_cap=(24.0, 10.0), roof_board=8.0,
        roof_cap_mat="iron", roof_under="iron",
        build_materials={"iron": 8, "glass": 6, "stone": 2},
        desc="锻铁骨架+铅条玻璃 / 玻璃顶",
    ),
}

#: 上轻下重的材质权重（装配器设计 §四；19 §5.6）：垂直堆叠的块自下而上权重不增——
#: 茅草 1 < 木 2 = 玻璃花房 2 < 乱石琢石 3 = 石砖 3 = 砖 3。
MATERIAL_WEIGHT = {"thatch": 1, "wood": 2, "greenhouse": 2, "stone": 3, "brick": 3, "rubble": 3}
