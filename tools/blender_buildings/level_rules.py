# -*- coding: utf-8 -*-
"""level_rules.py —— 配方等级规制：主导块的开间数、奇偶、正门居中（19 §六）。

组合器合法性「规制」条的一部分（`compose.validate`），纯函数、不 import bpy——组合器在
Blender 之外跑，要能直接单测。规则三条（19 §六 等级表 + 「偶数与奇数」）：

    1. 主导块开间数落进配方的等级区间（`recipes.LEVEL_BAYS`：R0 1~2 / R1 2~3 / R2 3~5 /
       R3 5~7 / R4 7~14 / R5 14+）；
    2. `recipes.LEVEL_ODD_MIN`（R2）起主导块面宽必须是奇数开间——双开间只用于附属体与
       R0~R1；
    3. 主导块奇数开间时正门只有一处、落在正中开间 `bays // 2`（入口 = `ENTRANCE_KINDS`）。
       例外：配方的块写了 `entrance`（入口偏置变体，见 `compose.ENTRANCE_SPOTS`）——正门
       仍只许一处，但可落在偏置开间；奇偶与开间数两条不变。

为什么只查主导块：等级与面宽是建筑的身份（19 §六「主从」：附属体块低一级、矮 1~2 层），
附属体块的耳房、车马房可以双开间、门也可以偏——所以奇偶与入口两条不管附属块。
为什么等级从参数进来而不是读摆放表：等级写在配方上（`recipe["level"]`），摆放表里没有；
不带配方调 `compose.validate` 时这三条跳过（只查摆放表能证明的那几条）。
"""

import recipes

#: 入口开口种类（正门）：奇数开间时只许一处、落在正中开间。敞口（stall）与炉口（forge）
#: 是功能标识不是入口，不在此列
ENTRANCE_KINDS = ("door", "gate")


def main_block(placement: list[dict]):
    """摆放表里的主导块（`role == "main"`）。主从条在前保证恰好一个；找不到返回 None。"""
    return next((p["block"] for p in placement
                 if p.get("block", {}).get("role") == "main"), None)


def odd_required(level: str) -> bool:
    """该等级是否要求主导块奇数开间（`recipes.LEVEL_ODD_MIN` 起）。"""
    if level not in recipes.LEVEL_ORDER:
        return False
    return (recipes.LEVEL_ORDER.index(level)
            >= recipes.LEVEL_ORDER.index(recipes.LEVEL_ODD_MIN))


#: 允许双开间的低等级（`LEVEL_ODD_MIN` 之前的那些），错误信息里点名用
LOW_LEVELS = recipes.LEVEL_ORDER[:recipes.LEVEL_ORDER.index(recipes.LEVEL_ODD_MIN)]


def violation(placement: list[dict], recipe: dict) -> str:
    """三条各查一遍：空串 = 合规，否则一句原因（带块 index 与实际值，给人看）。"""
    name = recipe.get("name", "")
    level = recipe.get("level")
    if level not in recipes.LEVEL_BAYS:
        return ("配方 %r 的等级 %r 不在等级表 LEVEL_BAYS 里（%s）"
                % (name, level, "/".join(recipes.LEVEL_ORDER)))
    main = main_block(placement)
    if main is None:
        # 主从条已在前报「没有主导块」；这里兜底，不让等级规制静默放行
        return "配方 %r 没有主导块，等级规制无从判起" % name
    bays = main["bays"]

    lo, hi = recipes.LEVEL_BAYS[level]
    if not (lo <= bays <= hi):
        return ("主导块 index=%s 的开间数 %d 不在等级 %s 的 [%d, %d] 里"
                % (main["index"], bays, level, lo, hi))
    if odd_required(level) and bays % 2 == 0:
        return ("主导块 index=%s 是 %d 开间（偶数），等级 %s 起主导块须为奇数开间"
                "——双开间只用于附属体与 %s~%s"
                % (main["index"], bays, level, LOW_LEVELS[0], LOW_LEVELS[-1]))
    if bays % 2 == 1:
        entrances = [i for i, opening in enumerate(main.get("ground", ()))
                     if opening in ENTRANCE_KINDS]
        # 入口偏置变体：块的配方条目写了 entrance（`compose.instantiate` 据此移门）——仍须
        # 恰有一处入口，但允许不在正中。判定读配方的块条目（单一出处），不另立配方级开关。
        main_spec = next((b for b in recipe.get("blocks", ())
                          if b.get("role", "main") == "main"), None)
        varied = bool(main_spec and "entrance" in main_spec)
        if varied:
            if len(entrances) != 1:
                return ("主导块 index=%s 是 %d 开间（奇数）、入口偏置变体，正门须只有一处，"
                        "实际入口开间 %s（入口 = %s）"
                        % (main["index"], bays, entrances if entrances else "无",
                           "/".join(ENTRANCE_KINDS)))
        elif entrances != [bays // 2]:
            return ("主导块 index=%s 是 %d 开间（奇数），正门须只有一处、落在正中开间 %d，"
                    "实际入口开间 %s（入口 = %s）"
                    % (main["index"], bays, bays // 2,
                       entrances if entrances else "无", "/".join(ENTRANCE_KINDS)))
    return ""
