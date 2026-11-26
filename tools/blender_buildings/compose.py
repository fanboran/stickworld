# -*- coding: utf-8 -*-
"""块组合器·实例化：按变体号把配方里的「范围/选项」取成定值。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §二（模型）、§三（算法第 1 步）。
本文件只做「实例化」一步：配方块 → 确定的块 dict 列表；摆放 / 量总面宽 / 合法性校验
是算法的后续步骤，不在这里。

确定性是硬要求：同一配方、同一名字、同一变体号，输出逐字段相同；不同变体号有差异。
实现方式：每个块、每个字段各用一个独立随机源（种子 = 名字|块序号|字段名|变体号）。
为什么每字段独立种子——字段之间互不串流：改配方里任何一个字段的取值范围，
不会挪动其它字段的随机结果；新增字段也不扰动老字段。这样变体差异均匀铺开，
且配方迭代后「同一个变体号只改了被改字段的取法」，方便逐变体排查。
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
