# -*- coding: utf-8 -*-
"""layer_materials.py —— 块按层混材的逐层材质合成（纯 Python，不进 Blender，可单测）。

设计依据：`docs/技术/架构/建筑管线/块组合装配器.md` §2.1（块字段 `materials`）、§四（上轻下重）
与 `docs/设计/系统/19-建筑规制与模块化拼接.md` §5.6「按层能混，规矩只有一条：上轻下重」。

块 spec 的可选字段 `materials`（自下而上的材质名列表，长度 = `storeys`）不写就是现状：整块一种
材质。写了则本文件把「一层一种材质」合成为块生成器要的那份取数视图（`plan`）：

逐层取法
    * 层高取该层材质 `storeys` 里「同料连续段内的序号」那一段，超出取末段——
      [stone, wood, wood] ＝ 215 / 205 / 200（stone.storeys[0] / wood.storeys[0] / wood.storeys[1]）。
      为什么按连续段而不是按总层序号：wood 的 `storeys` 是「首层 / 标准层 / 标准层」，
      一段木楼从木层的第 0 段算起，重复两次木层才用到第 1、2 段；拿总层序号取会把石层的
      215 段算进木层。
    * 墙 / 木骨 / 窗形与缩放取该层材质：地面层 `walls` + `win_ground` + `win_scale`，上层
      `walls_upper` + `win_upper` + `upper_win_scale`（块生成器直接把逐层行传给
      `_upper_storey` / `window_row`，不再各写一份）。
    * 布窗疏密（`alternate`）也跟该层材质的 `win_layout`：石层隔间开、木层每间开——上层木骨与
      窗位才和纯木楼一致。

整块取法
    * 墙厚 `wt`、勒脚 `footing` / `footing_h`、地面层墙与窗：取最底层（块生成器直接吃传进来的
      `m`，即最底层材质那一行）。
    * 屋顶（`rise` / `roof` / `roof_thickness` / `roof_cap` / `roof_board`）、山墙填材
      （`walls_upper`）与山墙木骨（`frame`）、山墙窗框：取最顶层。
    * 腰线：每个上层取**下一层**（楼板下那一层）的 `belt`——换材处压一道重料的腰线（石上木压
      白石腰线）；下一层没有腰线（茅草）才取本层的。腰线的高 / 外扩跟着给料的那一行走
      （`belt_h` / `belt_out`，只有乱石琢石族写了这两个键；没写的行不带键，缺省 14 / 5 不变）。
    * 外挑 `jetty`：所有上层共用一个常数，取各层 `jetty` 的最大值。木层之上压非木层（木 8 挑、
      石 0 挑）会在这里被拉平成一个常数，视觉上说不通（退台 / 悬挑石墙），所以
      `violation` 单独禁止「木层之上压非木层」。
    * 隅石 `quoins`：只砌到「从地面数起连续的重料（石 / 砖）段」的顶，料取该重料层的 `quoins`
      （石上木：隅石止于石层顶，其上由白石腰线收头）。地面层不是重料就没有隅石。

合法性（`violation`，供 `compose.validate` 与块生成器共用同一份规则）
    每项在材质表里、长度 = 层数；权重自下而上不增（`MATERIAL_WEIGHT`：茅草 1 < 木 2 < 石 3 =
    砖 3）；木层之上只有木层；总层数 ≤ 各层 `max_floors` 的最大值、≥ 各层 `min_floors` 的最小值
    ——混材块不要求某一种料单独凑够它的最少层数（「一层石头二层木头」合法）。

为什么不并进 `shell_materials.py`：那张表是「一种材质一行」的数据，本文件是「多行怎么合成
一层一材」的规则；单测要直接打逐层取法，放独立文件才能不进 Blender 跑。
"""

import shell_materials

#: 重料（砌石活的材质）：隅石只砌到从地面数起连续的重料段顶
HEAVY_MATERIALS = ("stone", "brick", "rubble")


def expand(materials, floors):
    """逐层材质候选（自下而上）→ 长度 = 块层数的逐层列表。

    层数多于候选长度时**末层材质重复到顶**（3 层的 ["stone", "wood"] ＝ 石 / 木 / 木）；
    候选比层数长就截到层数（自下而上取前几层）。空列表直接报错，不静默当成单料。
    """
    mats = list(materials)
    if not mats:
        raise ValueError("逐层材质是空列表（不写 materials 才是单料块）")
    floors = int(floors)
    if len(mats) >= floors:
        return mats[:floors]
    return mats + [mats[-1]] * (floors - len(mats))


def _rows(materials, base_m, base_name):
    """逐层材质名 → 逐层材质行。`base_name` 那一层用调用方传进来的 `base_m`（不另取表行）。"""
    rows = []
    for name in materials:
        if name == base_name and base_m is not None:
            rows.append(base_m)
            continue
        row = shell_materials.SHELL_MATERIALS.get(name)
        if row is None:
            raise ValueError("逐层材质 %r 不在材质表里" % (name,))
        rows.append(row)
    return rows


def storey_heights(materials, base_m=None, base_name=None):
    """逐层层高（自下而上）：该层材质 `storeys` 里同料连续段内序号那一段，超出取末段。

    块生成器与 `block.eave_height`（组合器算贴建邻块墙顶）共用这一份取法，不各算一遍。
    空列表返回空表（单料块由调用方走 `m["storeys"][:floors]`）。
    """
    mats = list(materials or ())
    if not mats:
        return []
    rows = _rows(mats, base_m, base_name)
    heights = []
    run_start = 0
    for i, name in enumerate(mats):
        if i > 0 and name != mats[i - 1]:
            run_start = i
        segs = rows[i]["storeys"]
        heights.append(segs[min(i - run_start, len(segs) - 1)])
    return heights


def roof_row(row, roof_mat=None):
    """屋顶取数行：`roof_mat` 写了就换掉行里的屋面**料**，没写原样返回（同一个行对象）。

    屋顶四项 / 山墙填材 / 山墙木骨取最顶层材质行（`plan` 的 `roof_row`）。块 spec 的可选
    字段 `roof_mat` 只换屋面材质（如铜绿顶）：起坡 / 厚度 / 压顶 / 封檐板仍跟顶层材质——
    铜绿是屋面料，不是一种材质族，不另开一份行。写了时返回浅拷贝：材质表行是唯一真相源，
    一次块施工不能把换料写回表里、污染后续块。
    """
    if not roof_mat:
        return row
    out = dict(row)
    out["roof"] = roof_mat
    return out


def plan(materials, floors, base_m, base_name=None, roof_mat=None):
    """块 spec 的逐层材质 → 块生成器的取数视图；没写或全层同料返回 None（走单料老路径）。

    返回 dict：
        materials    逐层材质名（tuple，长度 = floors）
        layer_rows   逐层材质行（tuple；第 0 层 = 传进来的 `base_m`）
        storeys      逐层层高（tuple，px）
        wt / footing / footing_h   最底层（块生成器的地面层与勒脚用它）
        jetty        各层 `jetty` 的最大值（所有上层的常数外挑）
        roof_row     最顶层（屋顶四项 / 山墙填材 / 山墙木骨取它）；`roof_mat` 给了就换屋面料
                     （`roof_row()` 的浅拷贝，不写＝顶层行本身）
        quoins       连续重料段的隅石料（地面层不是重料则 None）
        quoins_h     连续重料段的高度（相对勒脚顶；None = 没有重料段）
        belt_row(i)  第 i 层（i ≥ 1）地面处那道腰线的取数行：下一层有腰线用下一层，没有才本层
        build_materials / max_floors / min_floors / desc  卡规格（`shells.shell_spec`）要的整块字段
        win_ground / win_frame / rise / roof_thickness   卡规格要的窗形与屋顶字段
    """
    if not materials:
        return None
    mats = list(materials)
    floors = int(floors)
    if len(mats) != floors:
        raise ValueError("逐层材质 %d 项 ≠ 块层数 %d（materials 自下而上、每层一项）"
                         % (len(mats), floors))
    if not all(isinstance(name, str) for name in mats):
        raise ValueError("逐层材质只认材质名字符串，收到 %r" % (mats,))
    if base_name is not None and mats[0] != base_name:
        raise ValueError("逐层材质的第一项 %r 不是块的 material %r（底料）"
                         % (mats[0], base_name))
    # 全层同料＝单料块：归一走 `material`（不进卡名）。instantiate 已归一，这里是二道保险。
    if all(name == mats[0] for name in mats):
        return None
    rows = _rows(mats, base_m, base_name)
    storeys = storey_heights(mats, base_m, base_name)
    bottom, top = rows[0], rows[-1]

    quoins, quoins_h = None, None
    if mats[0] in HEAVY_MATERIALS and bottom["quoins"]:
        quoins = bottom["quoins"]
        quoins_h = 0.0
        for i, name in enumerate(mats):
            # 重料段止于第一行「不配隅石」的层（乱石琢石是重料但不出隅石）：石砖上压乱石时隅石只到乱石层脚下
            if name not in HEAVY_MATERIALS or not rows[i]["quoins"]:
                break
            quoins_h += storeys[i]

    build_materials = {}
    for row in rows:
        for mat_name, count in row["build_materials"].items():
            build_materials[mat_name] = build_materials.get(mat_name, 0) + count
    descs = []
    for row in rows:
        if not descs or descs[-1] != row["desc"]:
            descs.append(row["desc"])

    def belt_row(i):
        """第 i 层地面处腰线的取数行：下一层（i-1）的 belt，没有才本层（i）的。

        给料的那一行若写了 `belt_h` / `belt_out` / `belt_side_out`，一并带上（高与外扩跟着料走）；
        没写就不带这些键。"""
        src = rows[i - 1] if rows[i - 1]["belt"] else rows[i]
        belt = src["belt"] or rows[i]["belt"]
        out = {"belt": belt}
        for key in ("belt_h", "belt_out", "belt_side_out"):
            if key in src:
                out[key] = src[key]
        return out

    return {
        "materials": tuple(mats),
        "layer_rows": tuple(rows),
        "storeys": tuple(storeys),
        "wt": bottom["wt"],
        "footing": bottom["footing"],
        "footing_h": bottom["footing_h"],
        "jetty": max(row["jetty"] for row in rows),
        "roof_row": roof_row(top, roof_mat),
        "quoins": quoins,
        "quoins_h": quoins_h,
        "belt_row": belt_row,
        # 卡规格（`shells.shell_spec`）要的整块字段
        "build_materials": build_materials,
        "max_floors": max(row["max_floors"] for row in rows),
        "min_floors": min(row["min_floors"] for row in rows),
        "desc": " / ".join(descs),
        "win_ground": bottom["win_ground"],
        "win_frame": top["win_frame"],
        "rise": top["rise"],
        "roof_thickness": top["roof_thickness"],
    }


def violation(materials, floors, material=None):
    """逐层材质的合法性（空串 = 合规）；`compose.validate` 的规制条与块生成器共用。

    规则见模块头注「合法性」；`material` 传了则要求 `materials[0]` 与它一致（底料＝块的
    material，块生成器的地面层按它取数）。单料块的查法不在这里——规制条对单料块一字未改。
    """
    if not isinstance(materials, (list, tuple)):
        return "materials 只认列表（自下而上的材质名），收到 %r" % (materials,)
    if not all(isinstance(name, str) for name in materials):
        return "逐层材质只认材质名字符串，收到 %r" % (materials,)
    unknown = next((name for name in materials
                    if name not in shell_materials.SHELL_MATERIALS), None)
    if unknown is not None:
        return "逐层材质 %r 不在材质表里" % (unknown,)
    if not isinstance(floors, int) or isinstance(floors, bool):
        return "层数 %r 不是整数" % (floors,)
    if len(materials) != floors:
        return "逐层材质 %d 项 ≠ 块层数 %d（自下而上每层一项）" % (len(materials), floors)
    if material is not None and materials[0] != material:
        return ("逐层材质的第一项 %r 不是块的 material %r（底料）"
                % (materials[0], material))
    weights = [shell_materials.MATERIAL_WEIGHT[name] for name in materials]
    for i in range(1, len(weights)):
        if weights[i] > weights[i - 1]:
            return ("自下而上第 %d 层 %r（权重 %d）重于第 %d 层 %r（权重 %d）——上轻下重"
                    % (i + 1, materials[i], weights[i], i, materials[i - 1],
                       weights[i - 1]))
    for i, name in enumerate(materials):
        if name != "wood":
            continue
        above = next((other for other in materials[i + 1:] if other != "wood"), None)
        if above is not None:
            return ("自下而上第 %d 层是木（外挑层），其上还压了非木层 %r"
                    "——木层之上只能压木层" % (i + 1, above))
    max_f = max(shell_materials.SHELL_MATERIALS[name]["max_floors"] for name in materials)
    min_f = min(shell_materials.SHELL_MATERIALS[name]["min_floors"] for name in materials)
    if not (min_f <= floors <= max_f):
        return ("总层数 %d 不在各层材质层数范围的 [%d, %d] 里"
                % (floors, min_f, max_f))
    return ""


def card_material_segment(block):
    """组合卡的材质段：混材块写 `<底料>-<顶料>`（如 stone-wood），单料块就是 `material`。

    底料 / 顶料取 `materials` 的首尾（中间层不进卡名）；不带 `materials` 的块原样返回
    `material`——既有卡名一个字不变。
    """
    mats = block.get("materials")
    if mats:
        return "%s-%s" % (mats[0], mats[-1])
    return block.get("material")
