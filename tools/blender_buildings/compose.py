# -*- coding: utf-8 -*-
"""块组合器：实例化 + 摆放（纯 Python，不进 Blender）。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §二（模型）、§三（算法第 1~3 步）。
- instantiate(recipe, variant, name)：算法第 1 步——配方块 → 确定的块 dict 列表；
- place(blocks) / frontage(placement)：算法第 2~3 步——落成摆放表、量临街总面宽。
合法性校验与体量级断言是后续步骤，不在这里。

确定性是硬要求：同一配方、同一名字、同一变体号，输出逐字段相同；不同变体号有差异。
实现方式：每个块、每个字段各用一个独立随机源（种子 = 名字|块序号|字段名|变体号）。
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

#: bay_cells 字段缺省时的取值池（19 §三：每开间 6/7/8 格）
_BAY_CELLS_CHOICES = (6, 7, 8)


def _is_range_int(value) -> bool:
    """是否是「纯 int」（bool 是 int 的子类，摘出去，不进范围取值分支）。"""
    return isinstance(value, int) and not isinstance(value, bool)


def _rng(name: str, block_index: int, field: str, variant: int) -> random.Random:
    """字段级独立随机源：种子 = 名字|块序号|字段名|变体号。"""
    return random.Random("%s|%d|%s|%d" % (name, block_index, field, variant))


def _resolve_scalar(value, rng: random.Random):
    """单个「范围或选项」取定值。

    标量（bool/int/float/str）原样；2 元组且两元素都是 int 视为闭区间取 randint；
    其余元组视为候选集取 choice（如 roof=("gable", "eave")）。
    """
    if isinstance(value, (bool, int, float, str)):
        return value
    if isinstance(value, tuple):
        if len(value) == 2 and _is_range_int(value[0]) and _is_range_int(value[1]):
            return rng.randint(value[0], value[1])
        return rng.choice(value)
    # 配方字段只该是标量或元组；校验是后续任务，这里未知类型原样带过兜底
    return value


def _resolve_ground(block_index: int, value: list, bays: int, name: str, variant: int) -> list:
    """ground（首层逐开间开口列表）逐元素取定，再按 bays 补齐/截断。

    元素是 str 原样；是元组则按 ground<下标> 种子取 choice；
    长度不足 bays 用 "win" 补齐，超出 bays 截断到 bays。
    """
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
            out[field] = _resolve_scalar(value, _rng(name, block_index, field, variant))
        if "ground" in spec:
            out["ground"] = _resolve_ground(block_index, spec["ground"], out["bays"], name, variant)
        if "bay_cells" not in out:
            out["bay_cells"] = _rng(name, block_index, "bay_cells", variant).choice(_BAY_CELLS_CHOICES)
        out["width"] = out["bays"] * out["bay_cells"]
        out.setdefault("role", "main")
        out.setdefault("rel", "abut")
        out["index"] = block_index
        blocks.append(out)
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
