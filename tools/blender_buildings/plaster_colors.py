# -*- coding: utf-8 -*-
"""plaster_colors.py —— 暖色灰泥七色与剥落灰泥的色表 / 取数视图（纯 Python，不进 Blender，可单测）。

半木粉墙的上层是「抹灰填充的露明木骨」：木族材质行（`shell_materials.SHELL_MATERIALS["wood"]`）的
`walls_upper="plaster"` 给灰泥面，木骨 `frame="timber"` 给深黑褐的梁柱。一城的木楼全是同一种奶白
灰泥，读作「一种楼复制了满街」——所以灰泥面出七种暖色，由块 spec 的可选字段 `plaster` 挑：

    cream 奶白（现行色，缺省）/ butter 鹅黄 / ochre 淡赭 / apricot 奶油杏 /
    rose 褪色粉橘 / terracotta 陶土红 / sand 暖米白

七色是数据不是七个材质行的拷贝：材质行只说「上层是灰泥填充」，哪一种灰泥由块说了算——
`upper_row` 把材质行的 `walls_upper` 换成该色的材质名，其余取数（层高 / 木骨 / 窗形）原样，
所以换色不动几何、不动木骨。

色值口径
    * 六个有色灰泥的色值是 sRGB 十六进制（8 位），进节点图前转线性（`PLASTER_LINEAR`）——
      Blender 的颜色口吃线性值，直接塞 sRGB 会整体发白；
    * `cream` 的真相是 `materials._b_plaster` 现行的线性底色 (0.700, 0.645, 0.498)，**原样抄在这里、
      不由十六进制反算**：缺省路径（块不写 `plaster`）走的仍是 `plaster` 这个 key，它的节点图
      必须与加七色之前逐一相同——底色常量差一个最低位，指纹就变。

剥落灰泥（`stucco`）取同一张色表的任一色当灰泥面，缺口露出底料砖或石：key 的拼法见
`stucco_key`，节点图在 `materials_plaster.py`。
"""

#: 七色的次序（轮转候选与并排样板都按它排）：由浅到暖
PLASTER_NAMES = ("cream", "butter", "ochre", "apricot", "rose", "terracotta", "sand")

#: 缺省色 = 现行色：块不写 `plaster` 与写 `plaster="cream"` 出同一张卡
PLASTER_DEFAULT = "cream"

#: sRGB 色值（8 位十六进制）。cream 没有规格色值——它就是现行线性底色，见 `PLASTER_LINEAR`；
#: `srgb_hex` 给出它的反算近似值，只用于样板标注
PLASTER_SRGB = {
    "cream": None,
    "butter": "EFD9A0",
    "ochre": "E6C79A",
    "apricot": "F3D6B4",
    "rose": "EBB99C",
    "terracotta": "D9976F",
    "sand": "EFE4CF",
}

#: 色名 → (中文叫法)
PLASTER_LABEL = {
    "cream": "奶白", "butter": "鹅黄", "ochre": "淡赭", "apricot": "奶油杏",
    "rose": "褪色粉橘", "terracotta": "陶土红", "sand": "暖米白",
}

#: 材质表里灰泥填充墙的材质名（wood 行的 `walls_upper`）；thatch 的 `plaster_old` 是另一个名字，不换
PLASTER_WALL = "plaster"


def srgb_to_linear(v):
    """sRGB 分量（0~255）→ 线性分量（IEC 61966-2-1 的分段式指数）。"""
    x = float(v) / 255.0
    return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4


def linear_to_srgb(x):
    """线性分量（0~1）→ sRGB 分量（0~255，取整）；只给样板标注反算 cream 的近似色号。"""
    x = max(0.0, min(1.0, float(x)))
    s = 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1.0 / 2.4) - 0.055
    return int(round(s * 255.0))


def _linear(hex_text):
    r, g, b = (int(hex_text[i:i + 2], 16) for i in (0, 2, 4))
    return (srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b))


#: 色名 → 线性 RGB（节点图里直接当底色常量）。cream 抄 `materials._b_plaster` 的现行底色
PLASTER_LINEAR = {"cream": (0.700, 0.645, 0.498)}
PLASTER_LINEAR.update((name, _linear(PLASTER_SRGB[name]))
                      for name in PLASTER_NAMES if PLASTER_SRGB[name])


def srgb_hex(color):
    """色名 → sRGB 色号（大写十六进制）。cream 是由线性底色反算的近似值（标注用，不是规格）。"""
    if PLASTER_SRGB[color]:
        return PLASTER_SRGB[color]
    return "%02X%02X%02X" % tuple(linear_to_srgb(c) for c in PLASTER_LINEAR[color])


def plaster_material(color):
    """灰泥色名 → 材质名：缺省色就是现行 `plaster`（走缺省 key，节点图一字不差），其余 `plaster_<色名>`。"""
    if color == PLASTER_DEFAULT:
        return PLASTER_WALL
    return PLASTER_WALL + "_" + color


#: 有色灰泥的材质名（不含缺省色），次序同 `PLASTER_NAMES`
COLORED_MATERIALS = tuple(plaster_material(name) for name in PLASTER_NAMES
                          if name != PLASTER_DEFAULT)


def material_for(plaster, peeled=False):
    """块的上层灰泥最终用的材质名：`peeled` 为真走剥落灰泥（`stucco_key`，砖底——暖色灰泥墙的斑驳处露砖
    是缺省读法），否则走整幅的有色灰泥；缺省色 + 不剥落 = 现行 `plaster`。"""
    color = plaster or PLASTER_DEFAULT
    return stucco_key(color, "brick") if peeled else plaster_material(color)


def peel_violation(value):
    """块 spec 的 `peeled` 字段合法性（空串 = 合规）：不写 / None / 布尔才合规（组合器与块生成器共用）。"""
    if value is None or isinstance(value, bool):
        return ""
    return "peeled 只认布尔（True = 上层灰泥剥落），收到 %r" % (value,)


def violation(value):
    """块 spec 的 `plaster` 字段合法性（空串 = 合规）：不写 / None / 七色之一才合规。

    组合器（`compose.validate`）与块生成器（`block.build_block`）共用这一份——组合器放行的
    变体必须建得出来，色名拼错不等到 Blender 侧才炸。"""
    if value is None:
        return ""
    if not isinstance(value, str):
        return "plaster 只认色名字符串，收到 %r" % (value,)
    if value not in PLASTER_NAMES:
        return "plaster 色名 %r 不在七色里（%s）" % (value, " / ".join(PLASTER_NAMES))
    return ""


def upper_row(row, plaster, peeled=False):
    """上层 / 山墙取数用的材质行视图：把该行的 `walls_upper` 换成该块该用的灰泥材质名（`material_for`）。

    返回**同一个对象**（不是拷贝）的三种情况——块生成器拿到的仍是原来的行、同样的值、同样的
    调用次序，缺省卡的材质槽序与面序不变：
      * 这一行上层本来就不是灰泥填充（石 / 砖 / 茅草的 `plaster_old`）——`plaster` / `peeled` 只管灰泥面，
        不去改别种墙；
      * 算出来仍是缺省材质 `plaster`（没写色也没剥落，或写的就是缺省色且不剥落）。
    其余情况给一份额外的浅拷贝，只动 `walls_upper` 一个键：层高 / 木骨 / 窗形照旧读原值。"""
    if row.get("walls_upper") != PLASTER_WALL:
        return row
    name = material_for(plaster, peeled)
    if name == PLASTER_WALL:
        return row
    out = dict(row)
    out["walls_upper"] = name
    return out


# ---------------------------------------------------------------- 剥落灰泥的 key
#: 剥落灰泥露出底料的两种取法
STUCCO_SUBSTRATES = ("brick", "stone")


def stucco_key(color=PLASTER_DEFAULT, sub="brick"):
    """剥落灰泥的材质 key：`stucco[_<色名>][_stone]`。

    缺省组合（缺省色 + 砖底）就是光秃秃的 `stucco`；其余色接在后面；底料是石时再加 `_stone`
    （砖底不写后缀——暖色灰泥墙的斑驳处露砖是设计的缺省读法）。`color` / `sub` 不在表里直接报错。"""
    if color not in PLASTER_NAMES:
        raise ValueError("stucco 的灰泥色 %r 不在七色里（%s）" % (color, " / ".join(PLASTER_NAMES)))
    if sub not in STUCCO_SUBSTRATES:
        raise ValueError("stucco 的底料 %r 只认 %s" % (sub, " / ".join(STUCCO_SUBSTRATES)))
    key = "stucco" + ("" if color == PLASTER_DEFAULT else "_" + color)
    return key + ("_stone" if sub == "stone" else "")


def stucco_keys():
    """全部剥落灰泥 key（七色 × 砖 / 石两种底料，共 14 个），次序：先砖底七色、后石底七色。"""
    out = []
    for sub in STUCCO_SUBSTRATES:
        out += [stucco_key(color, sub) for color in PLASTER_NAMES]
    return out


def slot_presence(anchor_diag, has_third, pick):
    """3 米见方格里四个 1.5 米槽位各自有没有缺口（返回 4 个 0/1，次序：左下 / 右下 / 左上 / 右上）。

    「2~3 处」是硬口径，不能靠抛硬币凑期望：每格先取一条对角线上的两个槽位**必有**缺口
    （`anchor_diag` 0 = 左下 + 右上，1 = 右下 + 左上）——保底 2 处；另一条对角线的两个槽位里
    再按 `pick` 取一个（0 = 靠下那个，1 = 靠上那个），成不成立看 `has_third`——有它就是 3 处。
    槽位边长 1.5 米，缺口半径加上抖动出不了 0.75 米的半格，所以格与格之间既不重叠也不打架。
    `materials_plaster.b_stucco` 的节点图逐槽走的是同一个式子（max(保底, 第三处 × 选中)）：
    保底项——左下 / 右上两槽是 `1 − anchor_diag`，右下 / 左上两槽是 `anchor_diag`；
    第三处项——靠下一排两槽是 `1 − pick`，靠上一排两槽是 `pick`。"""
    out = []
    for s in range(4):
        anchor = (1.0 - anchor_diag) if s in (0, 3) else anchor_diag
        third = (1.0 - pick) if s in (0, 1) else pick
        out.append(max(anchor, has_third * third))
    return tuple(out)
