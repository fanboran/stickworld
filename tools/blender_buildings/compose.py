# -*- coding: utf-8 -*-
"""块组合器：实例化 + 摆放 + 合法性校验（纯 Python，不进 Blender）。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §二（模型）、§三（算法第 1~5 步）、§四（七条合法性）。
- instantiate(recipe, variant, name)：算法第 1 步——配方块 → 确定的块 dict 列表；
- place(blocks) / frontage(placement)：算法第 2~3 步——落成摆放表、量临街总面宽。
- validate(placement, recipe=None)：算法第 4 步——七条合法性逐条判，第一处违例抛
  CompositionError；带了配方另查等级规制（`level_rules`：主导块开间数按等级、R2 起奇数
  开间、奇数开间的正门在正中一间）；
- anchor_parts(recipe, placement, variant, name)：算法第 5 步——部件挂点表（哪个部件挂在哪
  一块的第几个开间；细则见该函数 docstring）；
- compose(recipe, variant, name)：顶层组装，返回 {blocks, frontage, parts}；
- card_name(material, recipe, variant, width_cells, opening)：组合卡名（§五），材质段由
  `layer_materials.card_material_segment` 给（混材块 `<底料>-<顶料>`）。

按层混材：块的 `material` 候选取到 **list** ＝ 该块的逐层材质（自下而上），实例化时按
`storeys` 展开（末层重复到顶）、全层同料归一成 `material`；`validate` 的规制条对混材块查
`layer_materials.violation`（逐层上轻下重 / 木上只压木 / 层数范围并集），单料块的老查法一字不改。

灰泥色：块的可选字段 `plaster`（上层灰泥的色名，七色见 `plaster_colors`）。候选元组按变体号
取定一个色名（字段级独立随机源，不扰动别的字段）；主导块挑了色，没自己写的块都跟它——
一栋楼一种灰泥色。`validate` 查色名在七色里（`plaster_colors.violation`）。`peeled`（可选，布尔）=
上层灰泥剥落：该块的上层 / 山墙灰泥换剥落灰泥材质（色同 `plaster`），写法 `peeled=Rotate(None, True)`（轮到 None 的变体
不带这个键）；主导块剥落时没自己写的块也剥落。`validate` 查它是布尔（`plaster_colors.peel_violation`）。

入口偏置：块的可选字段 `entrance`（`center / left / right`）。`instantiate` 在这一步把首层
唯一一处门（door / gate）移到目标开间（与那一间的窗对调，见 `_entrance_shift` / `_entrance_bay`）——
入口不新增几何字段，块生成器照旧只认 `ground`。写了它的主导块在 `level_rules` 里改判
「正门恰一处、可偏置」，不再要求正中。

确定性是硬要求：同一配方、同一名字、同一变体号，输出逐字段相同；不同变体号有差异。
实现方式：每个块、每个字段各用一个独立随机源（种子 = 名字|块序号|字段名|变体号）；部件的
chance / count 同理，字段名带 part_ 前缀，与块的字段不共用种子。例外是 `recipes.Rotate`
的字段：按变体号轮转取值（不走随机流），用于需要结构性覆盖的变体轴（公建屋顶料）。
为什么每字段独立种子——字段之间互不串流：改配方里任何一个字段的取值范围，
不会挪动其它字段的随机结果；新增字段也不扰动老字段。这样变体差异均匀铺开，
且配方迭代后「同一个变体号只改了被改字段的取法」，方便逐变体排查。

place 的落位要点（细则按任务书与装配器设计 §2.2 关系表）：主导块（第一个
role=="main"）落 x0=0 / 临街排 / 地面；abut 块沿街贴排——带 side 的按 side 定侧，
不带 side 的落到与第一个带 side 块相反的一侧、全无 side 则一律排右，同侧按 index
从小到大、从贴近主导块往外依次排；attach 落宿主背后一排（row=1），按 align 在宿主
x 范围内取位；front 凸在宿主临街面之前（row=-1），占宿主第 bay 个开间、宽取宿主
开间宽；crown / recess 叠在宿主顶面（z_base = 宿主 z_base + 宿主层数）——crown 以
宿主居中且最宽 2 个开间，recess 让出宿主临街两端各一个开间。宿主一律按 index 查
「已落位」的行、取摆放后的值，落位次序＝主导块 → abut → attach/front →
crown/recess。全部落完后所有排统一平移使临街排最左端 x0=0；输出序＝临街排从左到
右，再按 row 从小到大（-1、1），同排按 x0。
"""

import random

# 同目录纯数据模块：材质表（规制条层数范围、上轻下重权重）、体量级表（compose 断言用）、
# 屋顶与部件词表（规制条 / 部件挂点表查拼写）、候选集类型（OneOf）、首层摆法规则（规制条，
# 与块生成器同一份）、配方等级规制（规制条，只查主导块）
import ground_rules
import layer_materials
import level_rules
import plaster_colors
from recipes import OneOf, PART_NAMES, ROOF_NAMES, ROOF_SHAPES, Rotate, SIZE_CLASS_CELLS
from shell_materials import MATERIAL_WEIGHT, SHELL_MATERIALS

#: bay_cells 字段缺省时的取值池（19 §三：每开间 6/7/8 格）
_BAY_CELLS_CHOICES = (6, 7, 8)

#: 入口的偏置取值（块的可选字段 `entrance`）：center 正中 / left 偏左 / right 偏右。
#: 目标开间由 `_entrance_bay` 按开间数给——偏置不是贴边：3 开间偏到端头、5/7 开间偏到
#: 邻中开间（bays // 4），立面仍读得出「有正门 + 有侧门」而不是门被挤到墙角。
ENTRANCE_SPOTS = ("center", "left", "right")


def _entrance_bay(target: str, bays: int) -> int:
    """入口目标开间：center = 正中；left / right = 两侧邻中开间（3 开间时为端头）。"""
    if target == "left":
        return bays // 4
    if target == "right":
        return bays - 1 - bays // 4
    return bays // 2


def _entrance_shift(ground: list, target: str, block_index: int) -> list:
    """把首层唯一一处门（door / gate）移到 `target` 开间：与目标开间的开口对调。

    入口位置不是几何字段（块生成器按 `ground` 布洞），所以入口变体在实例化这一步改
    `ground`；目标开间原本的开口（通常是窗）与门对调，开间数 / 门座数都不变。"""
    if target not in ENTRANCE_SPOTS:
        raise CompositionError(
            "违反规制：块 index=%d 的 entrance=%r 只认 %s"
            % (block_index, target, " / ".join(ENTRANCE_SPOTS)))
    entrances = [i for i, opening in enumerate(ground)
                 if opening in ("door", "gate")]
    if len(entrances) != 1:
        raise CompositionError(
            "违反规制：块 index=%d 写了 entrance=%r，首层须恰有一处门（door/gate），"
            "实际 %d 处" % (block_index, target, len(entrances)))
    i0 = entrances[0]
    tgt = _entrance_bay(target, len(ground))
    if i0 == tgt:
        return ground
    ground = list(ground)
    ground[i0], ground[tgt] = ground[tgt], ground[i0]
    return ground


def _is_range_int(value) -> bool:
    """是否是「纯 int」（bool 是 int 的子类，摘出去，不进范围取值分支）。"""
    return isinstance(value, int) and not isinstance(value, bool)


def _rng(name: str, block_index: int, field: str, variant: int) -> random.Random:
    """字段级独立随机源：种子 = 名字|块序号|字段名|变体号。"""
    return random.Random("%s|%d|%s|%d" % (name, block_index, field, variant))


def candidates(value):
    """一个配方字段的取值域（`instantiate` 与单测共用同一份口径）。

    候选集（`recipes.OneOf`）→ 候选值表；2 元 int 元组 → 闭区间的全值；标量
    （bool/int/float/str）→ 单值表；其余元组 → 候选值表；未知类型 → None
    （`_resolve_scalar` 原样带过兜底）。
    """
    if isinstance(value, OneOf):
        return list(value)
    if isinstance(value, (bool, int, float, str)):
        return [value]
    if isinstance(value, tuple):
        if len(value) == 2 and _is_range_int(value[0]) and _is_range_int(value[1]):
            return list(range(value[0], value[1] + 1))
        return list(value)
    return None


def _resolve_scalar(value, rng: random.Random):
    """单个「范围或选项」取定值：在取值域（`candidates`）里均匀取一个。

    取值域只有一个值的标量原样返回（不消耗随机流）；2 元 int 元组是闭区间，与原先的
    randint 走同一条 `_randbelow` 随机流，取到的值不变。
    """
    cands = candidates(value)
    if cands is None:
        return value
    if len(cands) == 1:
        return cands[0]
    return rng.choice(cands)


def card_name(material, recipe, variant, width_cells, opening):
    """组合卡名：`shell_<材质段>_c_<配方名>_v<变体号>_w<总面宽格>_<开口>`（装配器设计 §五）。

    `material` 是材质段：单料块就是材质名，混材块是 `<底料>-<顶料>`（如 stone-wood，见
    `layer_materials.card_material_segment`）。放在组合器这一侧（而不是要 bpy 的
    `composed.py`）：卡名是纯字符串拼装，组合器单测要能直接打。"""
    return "shell_%s_c_%s_v%d_w%d_%s" % (material, recipe, int(variant),
                                         int(width_cells), opening)


def _resolve_ground(block_index: int, value, bays: int, name: str, variant: int) -> list:
    """ground（首层逐开间开口列表）取定摆法，再逐元素取定、按 bays 补齐/截断。

    ground 写成 `{开间数: 摆法}` 时按本变体取到的 bays 查表——各开间数的摆法不同
    （奇数开间正门居中、两侧对称布窗；双开间门在一侧）；写成列表时整块共用一份摆法。
    摆法写出这个变体的 bays（配方开间数漏了档）直接报错，不静默套用别的开间数的摆法。
    元素是 str 原样；是元组则按 ground<下标> 种子取 choice；
    长度不足 bays 用 "win" 补齐，超出 bays 截断到 bays。
    """
    if isinstance(value, dict):
        if bays not in value:
            raise CompositionError(
                "违反规制：块 index=%d 的 ground 没有 bays=%d 的摆法（现写了开间数 %s）"
                % (block_index, bays, sorted(value)))
        value = value[bays]
    ground = []
    for i, item in enumerate(value):
        if isinstance(item, tuple):
            ground.append(_rng(name, block_index, "ground%d" % i, variant).choice(item))
        else:
            ground.append(item)
    if len(ground) < bays:
        ground.extend(["win"] * (bays - len(ground)))
    elif len(ground) > bays:
        ground = ground[:bays]
    return ground


def instantiate(recipe: dict, variant: int, name: str = "") -> list[dict]:
    """把配方实例化成确定的块列表（不摆放、不算总面宽、不抛「不合法」）。

    按 recipe["blocks"] 书写顺序逐块取定值；可选块（带 chance）可能整块缺席。
    每个输出块除取定字段外补四个字段：
      - width = bays * bay_cells（块的临街格宽）
      - role   缺省 "main"（主导块）
      - rel    缺省 "abut"（沿街排布）
      - index  ＝该块在配方 blocks 里的书写序号
    材质写 "main" 的块取主导块实例化后的材质（配楼 / 钟楼与主楼同料）。
    """
    blocks = []
    for block_index, spec in enumerate(recipe["blocks"]):
        # 可选块先掷 chance，不成立则整块不进结果（没有 chance 的块必有）。
        # 其余块的 index 仍取配方书写序号、不因本次变体掉了哪个可选块而重排——
        # index 表达「这块在配方里的身份」，部件挂点（parts 里 on="wing" 一类）
        # 靠它定位；重排会让同一配方的挂点指向随变体漂移。
        if "chance" in spec:
            keep = _rng(name, block_index, "chance", variant).random() < spec["chance"]
            if not keep:
                continue
        out = {}
        for field, value in spec.items():
            if field in ("chance", "ground"):
                # chance 只管去留，不是块的属性；ground 依赖 bays，见下
                continue
            if isinstance(value, Rotate):
                # 按变体号轮转（公建屋顶料 `roof_mat`）：确定性，不走字段随机流。轮转表里的
                # None = 该变体不写这个字段（块生成器按「没写」走现状），键也不进输出——
                # 轮转到现行屋顶的那一半变体与改动前的实例化结果逐字段相同。
                picked = value[variant % len(value)]
                if picked is not None:
                    out[field] = picked
                continue
            out[field] = _resolve_scalar(value, _rng(name, block_index, field, variant))
        # 逐层材质：候选取到 list ＝ 该块的逐层材质（自下而上），按 `storeys` 展开——层数多于
        # 候选长度时末层重复到顶。全层同料归一成 `material`（不进卡名、走单料路径）。
        mat = out.get("material")
        if isinstance(mat, list):
            mats = layer_materials.expand(mat, out["storeys"])
            out["material"] = mats[0]
            if any(m_name != mats[0] for m_name in mats):
                out["materials"] = mats
        if "ground" in spec:
            out["ground"] = _resolve_ground(block_index, spec["ground"], out["bays"], name, variant)
        # 入口偏置（可选字段 `entrance` = center / left / right）：实例化这一步改 `ground`，
        # 把首层唯一的门移到目标开间（见 `_entrance_shift`）。块生成器只认 ground，入口因此
        # 不需要额外的几何字段；`entrance` 留在块 dict 里供卡元数据与单测读。
        if "entrance" in spec and "ground" in out:
            out["ground"] = _entrance_shift(out["ground"], out.get("entrance"), block_index)
        if "bay_cells" not in out:
            out["bay_cells"] = _rng(name, block_index, "bay_cells", variant).choice(_BAY_CELLS_CHOICES)
        out["width"] = out["bays"] * out["bay_cells"]
        out.setdefault("role", "main")
        out.setdefault("rel", "abut")
        out["index"] = block_index
        blocks.append(out)
    # 材质写 "main" 的块跟主导块同材质：公建的配楼 / 钟楼要与主楼同料，各块独立取值会把
    # 一栋楼配成一边石一边砖。主导块自己写 "main" 不改（规制条会报材质不在材质表里）。
    # 主导块是混材时，配楼沿用同一份逐层材质、按自己的层数展开（同底料起铺、末层重复到顶）。
    main_block = next((b for b in blocks if b.get("role") == "main"), None)
    main_material = main_block.get("material") if main_block else None
    main_mats = main_block.get("materials") if main_block else None
    for out in blocks:
        if out.get("material") != "main" or main_material in (None, "main"):
            continue
        out["material"] = main_material
        if main_mats:
            mats = layer_materials.expand(main_mats, out["storeys"])
            if all(m_name == mats[0] for m_name in mats):
                out["material"] = mats[0]
                out.pop("materials", None)
            else:
                out["materials"] = mats
    # 灰泥色（plaster）：一栋楼一种色。主导块挑了色，没自己写 plaster 的块都跟它——翼楼 / 附属的
    # 灰泥山墙与主楼同色，不会主楼鹅黄、翼楼陶土红；块自己写了就用自己的（字段级独立随机源，
    # 同变体号恒定）。主导块没挑色时谁也不加这个键，既有配方的实例化结果不变。
    main_plaster = main_block.get("plaster") if main_block else None
    if main_plaster is not None:
        for out in blocks:
            out.setdefault("plaster", main_plaster)
    # 灰泥剥落同理：主楼剥落，翼楼的灰泥山墙不会是崭新的
    if main_block is not None and main_block.get("peeled"):
        for out in blocks:
            out.setdefault("peeled", True)
    return blocks


# ---------------------------------------------------------------------------
# 摆放与总面宽（装配器设计 §三第 2~3 步）。落位细则见文件头 docstring 与 §2.2 关系表。
# ---------------------------------------------------------------------------


def place(blocks: list[dict]) -> list[dict]:
    """把 instantiate 的块列表落成摆放表（只摆放，不校验合法性）。

    输出每项 {block, x0, w, row, z_base, rel, host}：block = 输入的块 dict 本身；
    x0 / w 单位＝格；row：0 = 临街排、1 = 后排、-1 = 临街面之前；z_base = 底面所在
    层序号（地面为 0）；host = 宿主块的 index，主导块自己为 None。
    """
    # 中间结果按块 index 存「已落位行」：非主导块的宿主取数全走这里，拿到的必然是
    # 摆放后的值（宿主自己可能先被 abut 排到负位、再随全表平移）。
    placed = {}

    def _put(block, x0, w, row, z_base, host, rel=None):
        # rel 缺省沿用块自带的值；只有主导块被规则强制成 "abut" 时才显式传入
        placed[block["index"]] = dict(block=block, x0=x0, w=w, row=row,
                                      z_base=z_base, host=host,
                                      rel=block["rel"] if rel is None else rel)

    # 1) 主导块：只认第一个 role=="main"（多 main 归后续批次的「主从」校验管）。
    main = next((b for b in blocks if b.get("role") == "main"), None)
    if main is None:
        raise ValueError("place：块列表里没有 role=='main' 的主导块")
    _put(main, x0=0, w=main["width"], row=0, z_base=0, host=None, rel="abut")

    # 2) abut：沿街贴排。带 side 的按 side；不带 side 的落到与第一个带 side 块相反的
    #    一侧（配方显式写了某侧，隐含的往另一边配平），全无 side 则一律右侧。
    abuts = [b for b in blocks if b is not main and b.get("rel") == "abut"]
    for b in abuts:
        side = b.get("side")
        if side is not None and side not in ("left", "right"):
            # side 拼错会被静默排错侧，宁可在此报清楚
            raise ValueError("place：块 index=%s 的 side=%r 只认 'left'/'right'"
                             % (b["index"], side))
    sided = [b for b in abuts if b.get("side") in ("left", "right")]
    default_side = "left" if sided and sided[0]["side"] == "right" else "right"
    # 每块的有效落侧：自带 left/right 用自带值，否则吃缺省落侧
    eff_side = {b["index"]: (b["side"] if b.get("side") in ("left", "right")
                             else default_side) for b in abuts}
    for side_name in ("left", "right"):
        # prev＝前一块（同侧首块的前一块＝主导块）；左侧往负向长，最后统一平移回 0 起
        prev = placed[main["index"]]
        for b in sorted((x for x in abuts if eff_side[x["index"]] == side_name),
                        key=lambda x: x["index"]):
            if side_name == "right":
                x0 = prev["x0"] + prev["w"]
            else:
                x0 = prev["x0"] - b["width"]
            _put(b, x0=x0, w=b["width"], row=0, z_base=0, host=main["index"])
            prev = placed[b["index"]]

    def _host_row(block):
        # 宿主＝块自带的 host（=宿主块的 index），没写默认主导块。指到不存在或尚未
        # 落位的 index 只在此报清楚；系统性合法性归后续批次的校验。
        host_index = block.get("host", main["index"])
        if host_index not in placed:
            raise ValueError("place：块 index=%s 的宿主 index=%s 不在已落位块里"
                             % (block["index"], host_index))
        return placed[host_index]

    # 3) attach：落宿主背后一排，在宿主 x 范围内按 align 取位。
    for b in (x for x in blocks if x.get("rel") == "attach"):
        host = _host_row(b)
        align = b.get("align", "center")
        if align == "left":
            x0 = host["x0"]
        elif align == "right":
            x0 = host["x0"] + host["w"] - b["width"]
        elif align == "center":
            x0 = host["x0"] + (host["w"] - b["width"]) // 2
        else:
            # align 拼错会落错位，同 side 一样在此报清楚
            raise ValueError("place：块 index=%s 的 align=%r 只认"
                             " 'left'/'center'/'right'" % (b["index"], align))
        _put(b, x0=x0, w=b["width"], row=1, z_base=0, host=host["block"]["index"])

    # 4) front：凸在宿主临街面之前，占宿主第 bay 个开间；宽取宿主开间宽（本块 width 不参与）。
    for b in (x for x in blocks if x.get("rel") == "front"):
        host = _host_row(b)
        bay = b.get("bay", host["block"]["bays"] // 2)  # 没点名开间就落中间开间
        _put(b, x0=host["x0"] + bay * host["block"]["bay_cells"],
             w=host["block"]["bay_cells"], row=-1, z_base=0,
             host=host["block"]["index"])

    # 5) crown / recess：叠宿主顶面（z_base = 宿主 z_base + 宿主层数、row 随宿主）。
    #    按 index 序处理，宿主可以是更早落位的 crown/recess（叠塔一类）。
    for b in sorted((x for x in blocks if x.get("rel") in ("crown", "recess")),
                    key=lambda x: x["index"]):
        host = _host_row(b)
        z_base = host["z_base"] + host["block"]["storeys"]
        if b["rel"] == "crown":
            # crown 是钟楼 / 穹顶一类的顶上件：最宽占 2 个开间、以宿主居中
            w = min(b["width"], 2 * host["block"]["bay_cells"])
            x0 = host["x0"] + (host["w"] - w) // 2
        elif host["block"]["bays"] >= 3:
            # recess 退台：让出宿主临街两端各一个开间，退出来的屋面做露台
            x0 = host["x0"] + host["block"]["bay_cells"]
            w = (host["block"]["bays"] - 2) * host["block"]["bay_cells"]
        else:
            # 宿主不足 3 开间，退台退化成与宿主等宽
            x0, w = host["x0"], host["w"]
        _put(b, x0=x0, w=w, row=host["row"], z_base=z_base,
             host=host["block"]["index"])

    # 6) 上面五类都没接着的块就是未知 rel，在这里兜底报错（信息带 rel 与块 index）。
    for b in blocks:
        if b["index"] not in placed:
            raise ValueError("place：块 index=%s 的 rel=%r 不在五种关系"
                             "（abut/attach/front/crown/recess）里"
                             % (b["index"], b.get("rel")))

    # 7) 整体平移：左侧 abut 先前落在负位；平移量＝负的临街排最左 x0，对所有排一致。
    shift = -min(p["x0"] for p in placed.values() if p["row"] == 0)
    for p in placed.values():
        p["x0"] += shift

    # 8) 输出序：临街排从左到右，再按 row 从小到大（-1、1），同排按 x0。
    #    临街排＝row==0 的全部行（crown/recess 随宿主落到 row==0 时也并入此组）。
    return sorted(placed.values(),
                  key=lambda p: (0 if p["row"] == 0 else 1, p["row"], p["x0"]))


def frontage(placement: list[dict]) -> int:
    """总面宽：临街排（row==0）最右端 max(x0+w) 到最左端 min(x0) 的格数。"""
    street = [p for p in placement if p["row"] == 0]
    return max(p["x0"] + p["w"] for p in street) - min(p["x0"] for p in street)


# ---------------------------------------------------------------------------
# 合法性校验与顶层 compose（装配器设计 §四、§三第 4~5 步）。
# 判定次序固定：承重 → 上轻下重 → 开敞结构 → 连通 → 主从 → 规制；每一条内部按 placement
# 的输出顺序逐块判。错误信息统一以「违反<条名>：」开头、带违例块的 index 与实际值。
# 「开敞结构」条排在连通之前：canopy 首层必然没有可通行开口，先判它自己那几条（层数 /
# 材质 / 关系 / 不能当宿主 / 首层不设开口），才不会被连通条笼统报成「没有可通行开口」。
# 「跨空有撑」条本批不实现——bridge 还没接（place 遇到 bridge 这个 rel 已先抛 ValueError）。
# ---------------------------------------------------------------------------


class CompositionError(ValueError):
    """组合不合法：七条合法性或体量级断言未过（信息以「违反<条名>：」开头）。"""


def _passable(block: dict) -> bool:
    """首层是否有可通行开口（连通条口径：door / gate / stall 任一；没有 ground 键＝没有）。"""
    return any(o in ("door", "gate", "stall") for o in block.get("ground", ()))


def _host_of(item: dict, placement: list[dict]):
    """摆放表项的宿主项：block["index"] == 本项 host 的那一项（找不到返回 None）。"""
    for other in placement:
        if other["block"]["index"] == item["host"]:
            return other
    return None


def _x_within(item: dict, host: dict) -> bool:
    """本项 x 范围 [x0, x0+w] ⊆ 宿主 x 范围（承重条共用判据）。"""
    return item["x0"] >= host["x0"] and item["x0"] + item["w"] <= host["x0"] + host["w"]


def _out_of_host(item: dict, host: dict) -> str:
    """承重条「x 范围超出宿主」的错误信息（attach/front/crown/recess 四种关系共用）。"""
    return ("违反承重：块 index=%s 的 x 范围 [%d, %d] 超出宿主 index=%s 的 [%d, %d]"
            % (item["block"]["index"], item["x0"], item["x0"] + item["w"],
               host["block"]["index"], host["x0"], host["x0"] + host["w"]))


def _bottom_weight(block: dict):
    """块的底料（权重, 料名）：混材块取 `materials` 第一项，单料块就是 `material`。"""
    mats = block.get("materials")
    name = mats[0] if mats else block.get("material")
    return MATERIAL_WEIGHT.get(name), name


def _top_weight(block: dict):
    """块的顶料（权重, 料名）：混材块取 `materials` 最后一项，单料块就是 `material`。

    crown / recess 落在宿主顶面上，接触面是宿主的**顶料**——宿主底料是石、顶料是木时，
    石塔压上去照样头重脚轻（混材块的上轻下重逐层规则只管块内，块与块之间看这一对）。"""
    mats = block.get("materials")
    name = mats[-1] if mats else block.get("material")
    return MATERIAL_WEIGHT.get(name), name


def validate(placement: list[dict], recipe: dict = None) -> None:
    """按装配器设计 §四逐条校验摆放表；第一处违例抛 CompositionError，全过正常返回。

    宿主一律按块 index 在摆放表里查（place 的输出保证依赖块的宿主必已落位）。
    `recipe` 给了才查等级规制（主导块开间数在配方的等级区间里、R2 起奇数开间、奇数开间的
    正门在正中一间）——等级写在配方上，摆放表里没有；直接对摆放表调 validate 的老用例
    不带配方，这三条跳过。
    """
    dependent = ("attach", "front", "crown", "recess")

    # ── 承重：attach / front 的 x 范围 ⊆ 宿主、宿主落在临街排地面上（row=0、
    #    z_base=0），front 另要求只有 1 层；crown / recess 的 x 范围 ⊆ 宿主、
    #    底面＝宿主顶面（z_base = 宿主 z_base + 宿主层数）。
    for item in placement:
        if item["rel"] not in dependent:
            continue
        host = _host_of(item, placement)
        if host is None:
            raise CompositionError("违反承重：块 index=%s 的宿主 index=%s 不在摆放表里"
                                   % (item["block"]["index"], item["host"]))
        if not _x_within(item, host):
            raise CompositionError(_out_of_host(item, host))
        if item["rel"] in ("attach", "front"):
            if host["row"] != 0 or host["z_base"] != 0:
                raise CompositionError(
                    "违反承重：块 index=%s 的宿主 index=%s 落在 row=%d、z_base=%d，"
                    "不在临街排地面上"
                    % (item["block"]["index"], host["block"]["index"],
                       host["row"], host["z_base"]))
            if item["rel"] == "front" and item["block"].get("storeys") != 1:
                raise CompositionError(
                    "违反承重：块 index=%s 是 front 关系、storeys=%r，只能 1 层"
                    % (item["block"]["index"], item["block"].get("storeys")))
        else:
            top = host["z_base"] + host["block"]["storeys"]
            if item["z_base"] != top:
                raise CompositionError(
                    "违反承重：块 index=%s 的 z_base=%d 不在宿主 index=%s 顶面上"
                    "（应为宿主 z_base %d + 层数 %d = %d）"
                    % (item["block"]["index"], item["z_base"], host["block"]["index"],
                       host["z_base"], host["block"]["storeys"], top))

    # ── 上轻下重：垂直堆叠（crown/recess）的材质权重不得重于宿主
    #    （茅草 1 < 木 2 < 石 3 = 砖 3）。权重查不到（材质未知）按违例处理——
    #    证明不了上轻下重，规制条还没轮到。
    for item in placement:
        if item["rel"] not in ("crown", "recess"):
            continue
        host = _host_of(item, placement)
        w_self, name_self = _bottom_weight(item["block"])
        w_host, name_host = _top_weight(host["block"])
        if w_self is None or w_host is None or w_self > w_host:
            raise CompositionError(
                "违反上轻下重：块 index=%s 材质 %r（权重 %r）不得重于宿主 index=%s "
                "材质 %r（权重 %r）"
                % (item["block"]["index"], name_self, w_self,
                   host["block"]["index"], name_host, w_host))

    # ── 开敞结构：canopy 只有柱与顶、没有墙（19 §5.5），规制与围合块不同——
    #    只能 1 层、材质只能是柱棚能做的茅草 / 木、关系只能沿街贴排（abut，本批不做
    #    front 与悬挑环台）、首层不设开口（没有墙就没有开口，ground 只能是 blank）、
    #    也不能当宿主：开敞的柱列承不住 attach / crown / recess 压在它上面（front 凸在
    #    它临街面前是站在地面上、不靠它承重，不在此列）。排在这一条：见上方次序说明。
    for item in placement:
        block = item["block"]
        if block.get("role") != "canopy":
            continue
        if block.get("storeys") != 1:
            raise CompositionError(
                "违反开敞结构：块 index=%s 是 canopy、storeys=%r，开敞棚只能 1 层"
                % (block["index"], block.get("storeys")))
        if block.get("material") not in ("thatch", "wood"):
            raise CompositionError(
                "违反开敞结构：块 index=%s 是 canopy、材质 %r，柱棚只能茅草 / 木"
                % (block["index"], block.get("material")))
        if item["rel"] != "abut":
            raise CompositionError(
                "违反开敞结构：块 index=%s 是 canopy、rel=%r，只能沿街贴排（abut）"
                % (block["index"], item["rel"]))
        if any(other["host"] == block["index"]
               and other["rel"] in ("attach", "crown", "recess")
               for other in placement):
            raise CompositionError(
                "违反开敞结构：块 index=%s 是 canopy、被别的块当宿主——开敞柱列承不住"
                " attach / crown / recess" % block["index"])
        if any(kind != "blank" for kind in block.get("ground", ())):
            raise CompositionError(
                "违反开敞结构：块 index=%s 是 canopy，首层不设开口（ground 只能是 blank，"
                "收到 %s）" % (block["index"], "/".join(block.get("ground", ())) or "空"))

    # ── 连通：可通行开口＝首层 door / gate / stall 任一。先查每个依赖块
    #    （attach/front/crown/recess）的宿主首层必须可通行；再查地面上的临街排
    #    （row==0 且 z_base==0，按 x0 从小到大）：连续无可通行开口的段长 ≥ 2 违例、
    #    整排只有一块且无可通行开口也违例，报段首块。
    for item in placement:
        if item["rel"] not in dependent:
            continue
        host_block = _host_of(item, placement)["block"]
        if not _passable(host_block):
            raise CompositionError(
                "违反连通：块 index=%s 的宿主 index=%s 首层没有可通行开口"
                "（door/gate/stall 任一）"
                % (item["block"]["index"], host_block["index"]))
    # 临街排只看**地面上的**块：crown / recess 的 row 随宿主（也是 0），但它们叠在屋顶上，
    # 不参与「沿街相邻」——按 x 排序时会把贴着主导块的翼楼隔开，凭空判出一段连续无开口。
    street = sorted((p for p in placement if p["row"] == 0 and p["z_base"] == 0),
                    key=lambda p: p["x0"])
    segment = []   # 当前连续「无可通行开口」段
    for item in street:
        if _passable(item["block"]):
            segment = []
            continue
        segment.append(item)
        if len(segment) >= 2:
            raise CompositionError(
                "违反连通：临街排从块 index=%s 起连续 %d 块没有可通行开口"
                "（door/gate/stall 任一）"
                % (segment[0]["block"]["index"], len(segment)))
    if len(street) == 1 and not _passable(street[0]["block"]):
        raise CompositionError(
            "违反连通：临街排只有块 index=%s，首层没有可通行开口（door/gate/stall 任一）"
            % street[0]["block"]["index"])

    # ── 主从：role=="main" 恰好一个（多于一个报第二个及之后的第一个，一个没有
    #    则整栋违例）。其余每块：tower 只要求 ≤ 2 开间；否则主导 ≥ 2 层时附属
    #    须矮至少 1 层，主导只有 1 层时附属同为 1 层且开间数更少——单层建筑靠
    #    面宽分主从（19 §六）。
    mains = [p for p in placement if p["block"].get("role") == "main"]
    if len(mains) > 1:
        raise CompositionError(
            "违反主从：块 index=%s 是第二个及之后的 role=main，主导块只能有一个"
            % mains[1]["block"]["index"])
    if not mains:
        raise CompositionError("违反主从：没有主导块")
    main = mains[0]["block"]
    for item in placement:
        block = item["block"]
        if block is main:
            continue
        if block.get("role") == "tower":
            if block["bays"] > 2:
                raise CompositionError(
                    "违反主从：块 index=%s 是 tower、bays=%d，只能 ≤ 2 开间"
                    % (block["index"], block["bays"]))
            continue
        if main["storeys"] >= 2:
            if block["storeys"] > main["storeys"] - 1:
                raise CompositionError(
                    "违反主从：块 index=%s storeys=%d 不比主导块 index=%s 矮"
                    "——主导块 %d 层时附属块须 ≤ %d 层"
                    % (block["index"], block["storeys"], main["index"],
                       main["storeys"], main["storeys"] - 1))
        elif main["storeys"] == 1:
            if block["storeys"] != 1 or block["bays"] >= main["bays"]:
                raise CompositionError(
                    "违反主从：主导块 index=%s 只有 1 层，块 index=%s 须同为 1 层"
                    "且开间更少（本块 storeys=%d、bays=%d，主导块 bays=%d）"
                    % (main["index"], block["index"], block["storeys"],
                       block["bays"], main["bays"]))

    # ── 规制：每一块（含主导块）——材质在材质表里、开间 6/7/8 格、层数落在该
    #    材质的层数范围；有窗＝首层 ground 里有 win，或 2 层以上且 upper 不是
    #    none（缺 upper 键按 per_bay 算）——role 是 porch / canopy 的块免查窗
    #    （开敞结构没有墙，没有墙就没有窗）；屋顶在词表里
    #    （缺 roof 键按 eave 算）。
    #    「部件等级 ≤ 配方等级」等公建配方（带等级的部件）接入后再加。
    for item in placement:
        block = item["block"]
        material = block.get("material")
        materials = block.get("materials")
        if not isinstance(material, str) or material not in SHELL_MATERIALS:
            raise CompositionError(
                "违反规制：块 index=%s 的材质 %r 不在材质表里" % (block["index"], material))
        if block.get("roof", "eave") not in ROOF_NAMES:
            raise CompositionError(
                "违反规制：块 index=%s 的屋顶 %r 不在词表 %s 里"
                % (block["index"], block.get("roof"), ROOF_NAMES))
        # 屋顶形制（可选字段 roof_shape）：词表里、且「round」只接檐口朝街的茅草顶——
        # 规则与块生成器同一份判据（`block.build_block` 的 roof_shape 校验），
        # 组合器放行的变体必须建得出来。
        shape = block.get("roof_shape")
        if shape is not None:
            if shape not in ROOF_SHAPES:
                raise CompositionError(
                    "违反规制：块 index=%s 的屋顶形制 %r 不在词表 %s 里"
                    % (block["index"], shape, ROOF_SHAPES))
            top_mat = (materials[-1] if materials else material)
            top_roof = SHELL_MATERIALS[top_mat]["roof"]
            if block.get("roof_mat"):
                top_roof = block["roof_mat"]
            if shape == "round" and (block.get("roof", "eave") != "eave"
                                     or top_roof != "thatch"):
                raise CompositionError(
                    "违反规制：块 index=%s 的 roof_shape='round' 只接檐口朝街的茅草顶"
                    "（收到 roof=%r、屋面料 %r）"
                    % (block["index"], block.get("roof", "eave"), top_roof))
        if block.get("bay_cells") not in (6, 7, 8):
            raise CompositionError(
                "违反规制：块 index=%s 的 bay_cells=%r 不在 (6, 7, 8) 里"
                % (block["index"], block.get("bay_cells")))
        # 首层摆法：块生成器与组合器读同一份规则（`ground_rules`）——组合器放行的变体
        # 必须建得出来，不等到 Blender 侧才炸。
        why = ground_rules.violation(block.get("ground", []), block["bays"],
                                     block["bay_cells"] * ground_rules.CELL_PX)
        if why:
            raise CompositionError(
                "违反规制：块 index=%s 的首层摆法不合规——%s" % (block["index"], why))
        row_m = SHELL_MATERIALS[material]
        storeys = block.get("storeys")
        if materials is None:
            # 单料块：查法一字不改（层数落在该材质自己的层数范围里）
            if not isinstance(storeys, int) or isinstance(storeys, bool) \
                    or not (row_m["min_floors"] <= storeys <= row_m["max_floors"]):
                raise CompositionError(
                    "违反规制：块 index=%s 的层数 %r 不在材质 %s 的 [%d, %d] 里"
                    % (block["index"], storeys, material,
                       row_m["min_floors"], row_m["max_floors"]))
        else:
            # 混材块：逐层材质（每项在表里、长度 = 层数、上轻下重、木上只压木、总层数落在
            # 各层材质层数范围的并集）——规则单一出处 `layer_materials.violation`，
            # 块生成器调同一份。混材块不要求某一种料单独凑够它的最少层数。
            why = layer_materials.violation(materials, storeys, material)
            if why:
                raise CompositionError(
                    "违反规制：块 index=%s 的逐层材质不合规——%s" % (block["index"], why))
        if block.get("role") not in ("porch", "canopy"):
            has_win = "win" in block.get("ground", ())
            upper_win = storeys >= 2 and block.get("upper", "per_bay") != "none"
            if not (has_win or upper_win):
                raise CompositionError(
                    "违反规制：块 index=%s 没有窗——首层 ground 里没有 win，"
                    "storeys=%d 也不到开上层窗的 2 层" % (block["index"], storeys))

    # ── 规制（灰泥色）：块写了 plaster 就得是七色之一。块生成器按同一份 `plaster_colors.violation`
    #    抛 ValueError——组合器放行的变体必须建得出来，色名拼错不等到 Blender 侧才炸
    for item in placement:
        why = plaster_colors.violation(item["block"].get("plaster"))
        if why:
            raise CompositionError(
                "违反规制：块 index=%s 的%s" % (item["block"]["index"], why))
        why = plaster_colors.peel_violation(item["block"].get("peeled"))
        if why:
            raise CompositionError(
                "违反规制：块 index=%s 的%s" % (item["block"]["index"], why))

    # ── 规制（配方等级，19 §六）：主导块的开间数落在配方的等级区间里、R2 起奇数开间、
    #    奇数开间的正门只有一处且落在正中一间（细则与「为什么只查主导块」见
    #    `level_rules`）。等级在配方上、不在摆放表上——不带配方调 validate 就跳过这三条。
    if recipe is not None:
        why = level_rules.violation(placement, recipe)
        if why:
            raise CompositionError("违反规制：配方 %r 的等级规制不合规——%s"
                                   % (recipe.get("name", ""), why))


# ---------------------------------------------------------------------------
# 部件挂点表（装配器设计 §三第 5 步、§2.3）。Blender 侧（attach.py）照这张表施工，
# 这里只定「哪个部件、挂在哪一块的第几个开间」，单位是格、不涉及像素。
# ---------------------------------------------------------------------------


def _spread(candidates: list, n: int) -> list:
    """从候选开间（升序）里等距取 n 个。

    n ≤ 0 取空；n ≥ 候选数全取；n = 1 取正中（偶数个取偏右的那个）；n ≥ 2 取首尾并等分。
    不掷随机——同一个 (候选, n) 永远同一组，部件的变体差异只来自 count 的取值。
    """
    if n <= 0:
        return []
    if n >= len(candidates):
        return list(candidates)
    if n == 1:
        return [candidates[len(candidates) // 2]]
    return [candidates[int(round(i * (len(candidates) - 1) / float(n - 1)))]
            for i in range(n)]


def _offers(block_spec: dict, opening: str) -> bool:
    """配方的块条目有没有可能开出某种开口（ground 元素是它，或候选元组里有它）。

    ground 按开间数分摆法（dict）时逐份摆法都要看：开间数不同摆法可以不同。
    """
    ground = block_spec.get("ground", ())
    layouts = ground.values() if isinstance(ground, dict) else (ground,)
    return any(item == opening or (isinstance(item, tuple) and opening in item)
               for layout in layouts for item in layout)


#: 挂在开间界线（两开间之间 / 两端）而不是开间里的部件：bay = 界线序号、x = 界线。
#: 界线部件不认 at——它不跟着哪个开口走。
EDGE_PARTS = ("pilasters",)


def anchor_parts(recipe: dict, placement: list, variant: int, name: str = "") -> list:
    """按配方 parts 生成部件挂点表，每项 {part, block, bay, opening, x}。

    block = 宿主块的 index、bay = 宿主块的首层开间序号、opening = 该开间的开口种类、
    x = 该开间中心的格坐标（原点 = 临街排最左端）。输出序 = 配方 parts 的书写序，
    同一部件按宿主在摆放表里的顺序、再按开间升序。

    逐条规则：
    - 配方写错就抛 CompositionError（「违反规制」）：part 不在部件词表里；on 不是配方里
      任何块的 role；写了 at 而该 role 的块在配方里不可能开出这种开口；界线部件写了 at；
      写了 rel 而该 role 的块没有这种关系。
    - chance：按变体号决定这个变体带不带这个部件。
    - 宿主 = 这个变体里 role == on 的每一块（同 role 多块则每块各挂一份）；可选块这个
      变体没出现，挂在它上面的部件跟着不出现。写了 rel 的只挂关系也是 rel 的那些块
      （同 role 的块关系不同——大教堂的西塔 abut 与交叉塔 crown 各挂各的顶帽）。
    - style：配方给部件写的样式（拱门的拱形、灯亭与顶帽的样式）原样带进挂点，Blender 侧
      照它取形；没写就不带这个键。
    - 开间：写了 at 取 ground == at 的开间，没写取全部开间。实例数：写了 at 默认每个
      候选开间一个，没写默认 1 个；count（定值或闭区间）改写它，少于候选数时等距取
      （`_spread`）。宿主没有候选开间（这个变体没开出那种开口）就不挂。
    - 界线部件（EDGE_PARTS）不挂开间、挂开间界线：bay = 界线序号（= 界线右侧那个开间
      的序号，末端界线 = bays）、x = 界线、opening = None；默认每条界线一根。
    """
    anchors = []
    for k, spec in enumerate(recipe.get("parts", ())):
        part = spec.get("part")
        if part not in PART_NAMES:
            raise CompositionError(
                "违反规制：配方 %r 的第 %d 个部件 part=%r 不在部件词表 %s 里"
                % (name, k, part, PART_NAMES))
        edge = part in EDGE_PARTS
        role = spec.get("on")
        specs = recipe["blocks"]
        if not any(b.get("role", "main") == role for b in specs):
            raise CompositionError(
                "违反规制：配方 %r 的第 %d 个部件 on=%r，配方里没有这个 role 的块"
                % (name, k, role))
        at = spec.get("at")
        if edge and at is not None:
            raise CompositionError(
                "违反规制：配方 %r 的第 %d 个部件 part=%r 挂在开间界线上，不认 at=%r"
                % (name, k, part, at))
        if at is not None and not any(b.get("role", "main") == role and _offers(b, at)
                                      for b in specs):
            raise CompositionError(
                "违反规制：配方 %r 的第 %d 个部件 at=%r，role=%r 的块不可能开出这种开口"
                % (name, k, at, role))
        rel = spec.get("rel")
        if rel is not None and not any(b.get("role", "main") == role and b.get("rel") == rel
                                       for b in specs):
            raise CompositionError(
                "违反规制：配方 %r 的第 %d 个部件 rel=%r，role=%r 的块没有这种关系"
                % (name, k, rel, role))
        if "chance" in spec and \
                _rng(name, k, "part_chance", variant).random() >= spec["chance"]:
            continue
        count = None
        if "count" in spec:
            count = _resolve_scalar(spec["count"], _rng(name, k, "part_count", variant))
        for item in placement:
            block = item["block"]
            if block.get("role") != role:
                continue
            if rel is not None and item.get("rel") != rel:
                continue
            ground = block.get("ground", [])
            if edge:
                candidates = list(range(block["bays"] + 1))
                default_n = len(candidates)        # 界线部件：每条界线各一根
            elif at is not None:
                candidates = [i for i, o in enumerate(ground) if o == at]
                default_n = len(candidates)        # 点名了开口：每个这种开间各挂一个
            else:
                candidates = list(range(block["bays"]))
                default_n = 1                      # 没点名：只挂正中一个
            n = default_n if count is None else count
            for bay in _spread(candidates, n):
                if edge:
                    x = item["x0"] + bay * block["bay_cells"]
                    opening = None
                else:
                    x = item["x0"] + (bay + 0.5) * block["bay_cells"]
                    opening = ground[bay] if bay < len(ground) else None
                anchor = {"part": part, "block": block["index"], "bay": bay,
                          "opening": opening, "x": x}
                if "style" in spec:              # 样式透传（拱形 / 灯亭 / 顶帽），没写不带键
                    anchor["style"] = spec["style"]
                anchors.append(anchor)
    return anchors


def compose(recipe: dict, variant: int, name: str = "") -> dict:
    """顶层组装（装配器设计 §三全五步）：实例化 → 摆放 → 合法性校验 → 体量级断言 → 部件挂点。

    name 为空串时取 recipe["name"]。返回 {"blocks": 摆放表, "frontage": 总面宽格数,
    "parts": 部件挂点表（anchor_parts；配方没写 parts 就是空表）}。
    """
    if not name:
        name = recipe.get("name", "")
    placement = place(instantiate(recipe, variant, name))
    validate(placement, recipe)
    # 体量级断言：配方必须点名在册体量级，总面宽必须落进它的格数闭区间——
    # 两处不过都算「违反体量级」，该配方没有这个变体。
    size = recipe.get("size")
    if size not in SIZE_CLASS_CELLS:
        raise CompositionError("违反体量级：配方 %r 的体量级 %r 不在体量级表里" % (name, size))
    total = frontage(placement)
    lo, hi = SIZE_CLASS_CELLS[size]
    if not (lo <= total <= hi):
        raise CompositionError(
            "违反体量级：总面宽 %d 格不在 %s 的 [%d, %d] 里" % (total, size, lo, hi))
    return {"blocks": placement, "frontage": total,
            "parts": anchor_parts(recipe, placement, variant, name)}
