# -*- coding: utf-8 -*-
"""materials_plaster.py —— 暖色灰泥的有色六色 + 剥落灰泥 `stucco` 的节点图构建器与登记表。

`materials.py` 的注册表（`_BUILDERS` / `ORDER` / `OBJ_VAR` / `EDGE_WEAR` / `AGE` / `FEATURES`）是
按「一轮追加一段」长起来的；本轮（PB-12a）的条目全部收在本文件，`materials.py` 里只留一段登记
（`_BUILDERS.update(...)` 等）——既有 65 key 的构建代码与表项一行不动，指纹逐一相同。

色表与 key 的拼法在 `plaster_colors.py`（纯 Python，可单测）。本文件的构建器只在被调用时才
`import materials`（要用它的 `_b_plaster` / `_b_brick` / `_b_bluestone` 与换算入口），所以本文件可以
在 `materials.py` 顶部被导入而不成环。

两类 key
    plaster_<色名>   有色灰泥六色：`materials._b_plaster(base=该色的线性值)`——抹刀痕 / 砂粒 /
                     片状剥落 / 细裂全是现行奶白的那一套，只换底色。缺省色 cream 不另立 key，
                     它就是现行的 `plaster`。
    stucco[…]       剥落灰泥：灰泥面取七色之一，3 米见方内 2~3 处不规则缺口露出底料（砖 / 石），
                     缺口边缘一圈极细的厚涂亮边。`b_stucco` 的头注写了缺口场怎么摆。
"""
import functools

import plaster_colors as PC

#: 有色灰泥的逐体色变 / 倒角磨白 / 做旧登记：与 `plaster` 同参数（`materials.OBJ_VAR['plaster']` 等
#: 的同一组数）——换的只是底色，磨白与色变的幅度不该跟着变
_PLASTER_OBJ_VAR = (0.032, 0.045)
_PLASTER_EDGE_WEAR = ((0.520, 0.400, 0.300), 0.45, None)
_PLASTER_AGE = dict(splash=0.58, mud=(0.302, 0.252, 0.184), moss=(0.168, 0.190, 0.092),
                    rain=0.055, h=0.45)
#: 与 `materials.FEATURES['plaster']` 同一张特征尺寸表（含登记循环追加的倒角磨白带）
_PLASTER_FEATURES = [("砂粒", 2.5), ("灰浆厚薄斑", 12.0), ("抹刀弧", 30.0), ("剥落片", 25.0),
                     ("细裂", 2.0), ("近地溅泥带", 45.0), ("雨渍", 55.0), ("倒角磨白带", 3.7)]
#: 剥落灰泥的特征尺寸：缺口直径 32~76 cm 是过 25% 门禁的粗读层；亮边 1.5 cm ≈ 1.1 px@游戏 1:1
_STUCCO_FEATURES = [("缺口直径", 50.0), ("3 米格", 300.0), ("厚涂亮边", 1.5), ("缺口内暗圈", 4.0),
                    ("砂粒", 2.5), ("灰浆厚薄斑", 12.0), ("抹刀弧", 30.0), ("倒角磨白带", 3.7)]


def _materials():
    """构建时才取 `materials`（它的 `_b_plaster` / `_b_brick` / `_b_bluestone` 与换算入口）。"""
    import materials as M
    return M


def b_colored_plaster(color):
    """有色灰泥的构建器：现行 `_b_plaster` 换底色，做旧层 / 逐体色变按本 key 查表。"""
    def build(b, gi, bsdf):
        M = _materials()
        return M._b_plaster(b, gi, bsdf, base=PC.PLASTER_LINEAR[color], key=PC.plaster_material(color))
    return build


def _length(b, x, y):
    """sqrt(x² + y²)。`B.vop('LENGTH')` 取 outputs[0] 会拿到停用的 Vector 口（整面黑的来源，
    见 `materials_masonry.NodeKit.pyth` 的注），这里按名字取 Value。"""
    n = b.nd('ShaderNodeVectorMath', operation='LENGTH')
    b._in(n.inputs[0], b.vec(x, y, 0.0))
    return n.outputs['Value']


def _mix_normal(b, fac, a, c):
    """两个世界空间法线按 fac 插值后归一化（fac 0 → a，1 → c）。

    `ShaderNodeMix` 的向量口不靠下标取：八个输入口里只有 Factor / A / B 三个对当前数据类型是
    enabled 的，按 enabled 过滤后依次就是它们。缺口里用底料自己的法线（砖缝 / 石缝的起伏），
    灰泥面下只留两成——底料的起伏隔着灰泥隐约透出来，但不喧宾夺主。"""
    n = b.nd('ShaderNodeMix', data_type='VECTOR')
    ins = [s for s in n.inputs if s.enabled]
    outs = [s for s in n.outputs if s.enabled]
    b._in(ins[0], fac)
    b._in(ins[1], a)
    b._in(ins[2], c)
    nrm = b.nd('ShaderNodeVectorMath', operation='NORMALIZE')
    b._in(nrm.inputs[0], outs[0])
    return nrm.outputs[0]


def b_stucco(b, gi, bsdf, color=PC.PLASTER_DEFAULT, sub="brick", debug=None):
    """剥落灰泥：暖色灰泥面 + 3 米见方内 2~3 处不规则缺口露出底料，缺口边缘一圈极细的厚涂亮边。

    `debug` 给一个 dict 时，把缺口场的中间量（有向距离 / 缺口掩码 / 亮边等插口）填进去——
    样板脚本把某个掩码直接接到颜色口，就能单看缺口场长什么样。材质本体不走这条路。

    缺口场（UV 单位，1 UV = 0.42 m）
        * 3 米格，每格四个 1.5 米槽位；哪些槽位有缺口走 `plaster_colors.slot_presence`
          （保底对角线 2 处 + 第三处成不成立另掷），哈希取自格坐标——确定性、同格同样；
        * 缺口心 = 槽位中心 + 逐槽抖动（±22 cm），半径 16~38 cm，每处随机沿水平或竖直伸 0~5 成；
          轮廓加两级噪声扰动（9 cm 主起伏 + 2 cm 细碎）——正圆斑读作「补丁贴纸」，扰动后才像
          成片剥落；
        * `Wear` 是缺口大小的旋钮：≤ 0.15 没有缺口（新抹的墙），0.5（缺省）是规格的样子，
          1.0 再大六成——同一个 key 出得来「新房 / 旧房」两档。
    灰泥面 = `materials._b_plaster` 的抹刀痕 / 砂粒 / 厚薄斑三层（不带它自带的片状剥落——
    剥落在这里是大缺口，露的是真底料，不是中性灰浆）；底料直接调 `materials._b_brick` /
    `_b_bluestone` 的整幅节点——缺口里看到的砖与蓝灰小石，和旁边真砖墙 / 腰线是同一份纹理。
    亮边 = 缺口外沿约 1.5 cm 的一圈提亮 + 微隆（厚涂的灰泥断口），靠 Bump 的台阶让上沿暗、
    下沿亮——凹进去的口子本来就这样受光。"""
    M = _materials()
    wear = gi.outputs['Wear']
    u, v = M._uv(b, gi)
    base = PC.PLASTER_LINEAR[color]

    # ---- 灰泥面（同 plaster 的三层，只做明度）
    trowel = b.noise(b.vec(b.mul(u, 0.9), b.mul(v, 2.6), 3.0), 1.0, 4.0, 0.6)
    arc = b.noise(b.vec(b.mul(u, 0.55), b.mul(v, 4.5), 17.0), 1.0, 3.0, 0.75)
    paddle = b.mixf(0.45, trowel, arc)
    col = b.mul_c(base, b.lin(paddle, 0.22, 0.82, 0.842, 1.150))
    grain = b.noise(b.vec(b.mul(u, 13.0), b.mul(v, 13.0), 5.0), 1.0, 3.0, 0.6)
    col = b.mul_c(col, b.lin(grain, 0.22, 0.78, 0.905, 1.095))
    trow = b.noise(b.vec(b.mul(u, 1.6), b.mul(v, 7.0), 19.0), 1.0, 4.0, 0.6)
    col = b.mul_c(col, b.lin(trow, 0.30, 0.78, 0.912, 1.105))
    blob = b.noise(b.vec(b.mul(u, 3.4), b.mul(v, 3.4), 23.0), 1.0, 5.0, 0.55)
    col = b.mul_c(col, b.lin(blob, 0.25, 0.75, 0.888, 1.132))

    # ---- 缺口场
    cell = M.uv_m(3.0)                      # 3 米格
    slot = cell / 4.0                       # 槽位中心到格心：半格 = 0.75 米
    jit = M.uv_m(0.22)                      # 缺口心抖动上限
    r0, r1 = M.uv_cm(16.0), M.uv_cm(22.0)   # 半径 16~38 cm
    ix, iz = b.flr(b.div(u, cell)), b.flr(b.div(v, cell))
    cx, cz = b.mul(b.add(ix, 0.5), cell), b.mul(b.add(iz, 0.5), cell)
    # 轮廓扰动：两级噪声（9 cm / 2 cm），全体缺口共用——相邻缺口的边界才是连续的
    n1 = b.noise(b.vec(b.div(u, M.uv_cm(9.0)), b.div(v, M.uv_cm(9.0)), 401.0), 1.0, 3.0, 0.55)
    n2 = b.noise(b.vec(b.div(u, M.uv_cm(3.0)), b.div(v, M.uv_cm(3.0)), 409.0), 1.0, 2.0)
    warp = b.add(b.mul(b.lin(n1, 0.28, 0.72, -1.0, 1.0), M.uv_cm(9.0)),
                 b.mul(b.lin(n2, 0.28, 0.72, -1.0, 1.0), M.uv_cm(2.0)))
    diag = b.step(b.h2(ix, iz, 421.0), 0.5)         # 保底对角线
    has3 = b.lt(b.h2(ix, iz, 427.0), 0.7)           # 有没有第三处
    pick = b.step(b.h2(ix, iz, 431.0), 0.5)         # 第三处取哪一个
    # Wear → 半径倍率：≤ 0.15 为 0，0.5 为 1，1.0 为 1.6（分段线性，两段在 0.5 处接上）
    k_wear = b.mx(0.0, b.mn(b.sub(b.mul(wear, 2.0), 0.3),
                            b.add(1.0, b.mul(b.sub(wear, 0.5), 1.2))))
    sd = None
    dbg_slots = []
    for s, (sx, sz) in enumerate(((-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0))):
        # 槽位有没有缺口：同 plaster_colors.slot_presence（保底项 / 第三处项逐槽展开）
        anchor = b.sub(1.0, diag) if s in (0, 3) else diag
        third = b.sub(1.0, pick) if s in (0, 1) else pick
        present = b.mx(anchor, b.mul(has3, third))
        ox = b.mul(b.sub(b.h2(ix, iz, 441.0 + s), 0.5), 2.0 * jit)
        oz = b.mul(b.sub(b.h2(ix, iz, 451.0 + s), 0.5), 2.0 * jit)
        rad = b.mul(b.add(r0, b.mul(r1, b.h2(ix, iz, 461.0 + s))), k_wear)
        # 拉长：每处缺口随机沿水平或竖直方向伸 0~5 成（正圆斑读作「弹孔」，剥落多是顺着裂缝摊开的椭圆）
        stretch = b.div(1.0, b.add(0.7, b.mul(b.h2(ix, iz, 471.0 + s), 0.6)))
        along_x = b.step(b.h2(ix, iz, 481.0 + s), 0.5)
        kx = b.mixf(along_x, 1.0, stretch)
        kz = b.mixf(along_x, stretch, 1.0)
        dist = _length(b, b.mul(b.sub(u, b.add(cx, b.add(sx * slot, ox))), kx),
                       b.mul(b.sub(v, b.add(cz, b.add(sz * slot, oz))), kz))
        d_s = b.sub(b.add(dist, warp), rad)         # < 0 = 缺口里
        d_s = b.add(d_s, b.mul(b.sub(1.0, present), 10.0))   # 没有缺口的槽位推远
        sd = d_s if sd is None else b.mn(sd, d_s)
        dbg_slots.append((present, dist, rad, d_s))

    e = M.uv_cm(0.6)                                # 边缘柔化（约半像素@游戏 1:1）
    gap = b.sub(1.0, b.ss(sd, -e, e))               # 1 = 缺口里
    rim = b.mul(b.ss(sd, e, b.add(e, M.uv_cm(0.4))),
                b.sub(1.0, b.ss(sd, b.add(e, M.uv_cm(1.1)), b.add(e, M.uv_cm(1.7)))))
    inner = b.mul(b.ss(sd, -M.uv_cm(4.0), -e), gap)  # 缺口内靠边的一圈
    if debug is not None:
        # 调试样板的出口：中间量交给调用方（tools/dev 的样板脚本把某个掩码直接接到颜色口看）
        debug.update(sd=sd, gap=gap, rim=rim, inner=inner, k_wear=k_wear, warp=warp,
                     diag=diag, has3=has3, pick=pick, ix=ix, iz=iz, slots=dbg_slots)

    # ---- 底料：真砖 / 真石的整幅节点（同墙同纹理）
    # 石底取蓝灰小石贴图 bluestone：缺口半径 16~38 cm，一块就装得下两三排小石，读得出「石砌露出来了」。
    # 试过石砖 `_b_stone`（一方料石比缺口还大，只看得到两条深缝交叉成黑十字）和大石灰岩 `limestone`
    # （一块圆石填满缺口，读成一块灰白板），都不如小石。
    res = M._b_brick(b, gi, bsdf) if sub == "brick" else M._b_bluestone(b, gi, bsdf)
    # 凹进去：底料整体略压，靠边 4 cm 的一圈再压一档——缺口是坑，坑沿底下照不到天；压得再狠
    # （0.82 / 0.50）缺口就读成暗洞，看不出露的是什么
    sub_col = b.mul_c(res["color"], b.mixf(inner, 0.93, 0.70))
    col = b.mixc(gap, col, sub_col)
    col = b.mixc(b.mul(rim, 0.85), col, b.mul_c(base, (1.30, 1.28, 1.22)))   # 厚涂亮边

    # ---- 法线：灰泥面微起伏 → 缺口台阶（上沿暗下沿亮）→ 与底料法线按缺口混合
    h_face = b.add(0.75, b.mul(b.sub(paddle, 0.5), 0.42))
    h_face = b.add(h_face, b.mul(b.sub(grain, 0.5), 0.30))
    h_step = b.add(b.sub(1.0, gap), b.mul(rim, 0.25))
    n_step = b.bump(h_step, 0.90, M.uv_cm(1.5))
    n_face = b.bump(h_face, 0.30, M.uv_cm(1.5), normal=n_step)
    # 灰泥面下底料法线只留 6%：多了整面墙读成「刷了灰的砖墙」（砖层 / 石块满墙透出来），
    # 少了灰泥面是一张平板——留这一点是「厚灰泥盖着砌体」的起伏
    normal = _mix_normal(b, b.add(b.mul(gap, 0.94), 0.06), n_face, res["normal"])

    rough = b.add(b.lin(paddle, 0.0, 1.0, 0.86, 0.95), b.mul(grain, 0.03))
    rough = b.mixf(gap, rough, res["rough"])
    col = M._aged(b, u, v, col, PC.stucco_key(color, sub))
    return dict(color=col, rough=rough, normal=normal, spec=0.27)


def _desc(color, sub):
    return "剥落灰泥·%s（%s底）" % (PC.PLASTER_LABEL[color], "砖" if sub == "brick" else "石")


#: key → (构建器, 说明)，次序即登记次序：先有色灰泥六色，再砖底七色、石底七色
BUILDERS = {}
for _color in PC.PLASTER_NAMES:
    if _color != PC.PLASTER_DEFAULT:
        BUILDERS[PC.plaster_material(_color)] = (b_colored_plaster(_color),
                                                 "抹灰·" + PC.PLASTER_LABEL[_color])
for _sub in PC.STUCCO_SUBSTRATES:
    for _color in PC.PLASTER_NAMES:
        BUILDERS[PC.stucco_key(_color, _sub)] = (
            functools.partial(b_stucco, color=_color, sub=_sub), _desc(_color, _sub))

ORDER = tuple(BUILDERS)
#: 逐体色变（与 plaster 同幅度）：全部新 key
OBJ_VAR = dict((key, _PLASTER_OBJ_VAR) for key in ORDER)
#: 倒角磨白（与 plaster 同）：全部新 key
EDGE_WEAR = dict((key, _PLASTER_EDGE_WEAR) for key in ORDER)
#: 做旧层参数登记（做旧层现行下线，`materials.AGE_OFF`；重开时新 key 与 plaster 同参数）
AGE = dict((key, dict(_PLASTER_AGE)) for key in ORDER)
FEATURES = {}
for _key in ORDER:
    FEATURES[_key] = (list(_STUCCO_FEATURES) if _key.startswith("stucco")
                      else list(_PLASTER_FEATURES))
