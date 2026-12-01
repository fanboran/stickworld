# -*- coding: utf-8 -*-
"""composed.py —— Blender 侧组合施工：把块组合器的摆放表落成一栋楼，`build_composition(comp)`。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §三末段（Blender 侧）、§五（命名与元数据）。
五种关系（abut / attach / front / crown / recess）全部照摆放表施工，位置一律由纯函数
`placement.placement_of` 换算（格 → 像素、关系 → dx / dy / dz），本文件自己不算位置。

施工步骤
    1. 按 `placement.construction_order` 逐块施工——宿主先于依赖块（主导块左边的 abut 翼楼在
       摆放表里排在主导块之前，照表序直接建会先碰到「宿主还没落位」）；
    2. 逐块 `block.build_block(spec, m, tier_for(摆放表 w, 开间数), chimney=False)`——组合块不
       自动给烟囱，烟囱由配方的挂点表决定（部件挂载批次按表挂）；role="porch" 的柱廊门厅走
       `porch.build_porch`（密列柱 + 檐部 + 单坡屋面，不现实墙），role="canopy" 的开敞结构走
       `canopy.build_canopy`（柱列 + 屋顶，无墙）。块宽一律取摆放表的 `w`
       （`front` 块的宽是宿主一个开间宽，配方块自己的 width 不参与）。逐层混材的块把
       `materials` 原样带进块 spec（逐层取法在 `block.py` / `layer_materials.py`）；
    3. 平移走 `placement_of` 的 (dx, dy, dz)：临街面齐平——abut / crown / recess 的前墙外皮对到
       宿主前墙外皮；front 背面贴宿主前脸；attach 前脸贴宿主后脸；crown / recess 抬到宿主墙顶；
    4. 部件（`attach.attach_parts`）用独立 `Builder` 画成另一个对象（坐标已是组合坐标，不再平移）；
    5. 各块对象与部件对象用 `bpy.ops.object.join` 合成一个对象，材质槽去重并核对无重复。
返回 (object, spec)：spec = `shells.shell_spec`（主导块的实做事实，宽度取总面宽）+ 组合字段
（recipe / variant / blocks / built / parts）。`built` 逐块带 `{index, spec, dx, dy, dz, closed,
shed_side, x0, w}`（dz 供挂在 crown 上的部件抬到塔顶）。

摆放事实怎么传给块生成器
    块生成器只认单块，邻块带来的三件事由这里按摆放表算好、写进块 spec：
      closed      贴建侧：那一侧与邻块共用墙——屋面的山墙端收檐（`block_roofs.eave` 头注），
                   勒脚 / 腰线 / 隅石在那一侧不外扩（`block_trim` 头注）；只判**同排同层**
                   （row 与 z_base 都相同）的零缝相接，叠在屋顶上的 crown 不与地面邻块算贴建；
      shed_side   单坡低侧朝离主导块远的一端（主导块自己单坡时朝没有邻块的一端，都有或都没有则朝右）；
      shed_cap    单坡高压边不高于贴建邻块的墙顶（`block.eave_height`）——再高就穿邻块屋面。
"""

import bpy
from mathutils import Matrix

import attach
import block
import buildings as B
import canopy
import layer_materials as LM
import placement
import porch
import shells as S
from compose import card_name
from shell_materials import SHELL_MATERIALS
from tiers import tier_for

CELL = block.CELL      # 1 格 = 32 px；摆放表的 x0 / w 单位是格


def _placement_rows(comp):
    """摆放表的全部行（原位；施工次序另由 `placement.construction_order` 排）。"""
    rows = list(comp["blocks"])
    if not rows:
        raise ValueError("build_composition：摆放表是空的")
    return rows


def _placement_facts(rows):
    """逐块的摆放事实 `{块 index: {closed, shed_side, shed_cap}}`（含义见模块头注）。"""
    main = next((r for r in rows if r["block"].get("role") == "main"), None)
    if main is None:
        raise ValueError("build_composition：摆放表里没有 role=='main' 的主导块")
    facts = dict((r["block"]["index"], {"closed": [], "shed_side": None, "shed_cap": None})
                 for r in rows)
    # 贴建：同排同层、x 零缝相接的两块互为贴建侧。分组与配对走 `placement.zero_seam_pairs`
    # ——crown 块随宿主落在 row 0、x0 在宿主内部，直接拿摆放表的输出序取相邻项会把宿主与
    # 右侧 abut 翼楼这对真正的共墙隔开。
    for a, b in placement.zero_seam_pairs(rows):
        facts[a["block"]["index"]]["closed"].append("right")
        facts[b["block"]["index"]]["closed"].append("left")
    for r in rows:
        blk = r["block"]
        if blk.get("roof", "eave") != "shed":
            continue
        fact = facts[blk["index"]]
        closed = fact["closed"]
        if r is main:
            # 主导块自己单坡：低侧朝没有邻块的一端
            low = ("right" if "left" in closed and "right" not in closed
                   else "left" if "right" in closed and "left" not in closed else "right")
        else:
            low = "right" if r["x0"] > main["x0"] else "left"
        fact["shed_side"] = low
        high = "left" if low == "right" else "right"
        if high not in closed:
            continue
        nb = next((q for q in rows if (q["x0"] + q["w"] == r["x0"] if high == "left"
                                       else r["x0"] + r["w"] == q["x0"])), None)
        if nb is not None:
            fact["shed_cap"] = block.eave_height(nb["block"], SHELL_MATERIALS[nb["block"]["material"]])
    return facts


def _dedupe_slots(ob):
    """合成后的材质槽按名去重（同名只留第一个数据块，面的槽号跟着改），再核对无重复；返回槽名序列。"""
    me = ob.data
    mats = list(me.materials)
    seen, uniq, remap = {}, [], []
    for mt in mats:
        key = mt.name if mt is not None else ""
        if key not in seen:
            seen[key] = len(uniq)
            uniq.append(mt)
        remap.append(seen[key])
    if len(uniq) != len(mats):
        idx = [remap[p.material_index] for p in me.polygons]
        me.materials.clear()
        for mt in uniq:
            me.materials.append(mt)
        for p, i in zip(me.polygons, idx):
            p.material_index = i
    names = [mt.name for mt in me.materials if mt is not None]
    if len(names) != len(set(names)):
        raise RuntimeError("合成后材质槽有重复：%s" % ", ".join(names))
    return names


def _drop(objs):
    """删掉一组块对象与各自的网格（施工失败时收尾；材质走 `buildings.material` 的缓存，不动）。"""
    for o in objs:
        me = o.data
        if o.name in bpy.data.objects:
            bpy.data.objects.remove(o)
        if me.users == 0:
            bpy.data.meshes.remove(me)


def _join(objs, name):
    """各块对象合成一个对象：第一个块作活动对象，其余并进去；改名、材质槽去重。"""
    for other in bpy.context.view_layer.objects:
        other.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = objs[0]
    ob.name = name
    ob.data.name = name + "_mesh"
    return ob


def _block_record(row):
    """cards.json 的逐块条目：材质 / 层数 / 开间 / 落位（§五 的 `blocks`）。

    混材块多带 `materials`（逐层材质，自下而上）——经济侧按层建房间、城市侧查料都读它；
    单料块不出这个键，既有卡元数据保持原样。写了灰泥色的块多带 `plaster`（同理，缺省不出）。"""
    blk = row["block"]
    out = {"material": blk["material"], "floors": int(blk["storeys"]),
           "bays": int(blk["bays"]), "x0": row["x0"], "w": row["w"], "rel": row["rel"]}
    if blk.get("materials"):
        out["materials"] = list(blk["materials"])
    if blk.get("plaster"):
        out["plaster"] = blk["plaster"]       # 灰泥色（七色之一）；缺省色的块不出这个键
    if blk.get("peeled"):
        out["peeled"] = True                  # 上层灰泥剥落；不剥落的块不出这个键
    if blk.get("entrance"):
        out["entrance"] = blk["entrance"]     # 入口变体（center / left / right）；没写这个字段的块不出这个键
    return out


def build_composition(comp, recipe=None, variant=0):
    """摆放表 → (object, spec)。

    `comp` = `compose.compose(recipe, variant)` 的返回值 `{blocks, frontage, parts}`；组合器的返回值
    不带配方名与变体号，卡名要用，所以经 `recipe`（配方 dict 或配方名）、`variant` 传进来。
    开口后缀取配方的 `opening`，没给按 door_win。"""
    rows = _placement_rows(comp)
    facts = _placement_facts(rows)
    main = next(r for r in rows if r["block"].get("role") == "main")
    if isinstance(recipe, dict):
        name, opening = recipe.get("name", ""), recipe.get("opening", S.DEFAULT_OPENING)
    else:
        name, opening = (recipe or ""), S.DEFAULT_OPENING
    # 材质段取主块的：混材块是 `<底料>-<顶料>`（如 stone-wood），单料块就是材质名——
    # 既有组合卡名一个字不变（`layer_materials.card_material_segment`）。
    mat = LM.card_material_segment(main["block"])
    frontage = int(comp["frontage"])
    card = card_name(mat, name, variant, frontage, opening)

    objs, by_index = [], {}
    try:
        # 宿主先行：左翼楼在摆放表里排在主导块之前，但它的宿主是主导块
        for r in placement.construction_order(rows):
            blk = r["block"]
            m = SHELL_MATERIALS[blk["material"]]
            fact = facts[blk["index"]]
            role = blk.get("role", "main")
            spec = {
                "name": "%s_b%d" % (card, blk["index"]),
                "material": blk["material"],
                # 块宽取摆放表的 w（front 块 = 宿主一个开间宽），不取配方块自己的 width
                "width_cells": int(r["w"]), "bays": int(blk["bays"]),
                "storeys": int(blk["storeys"]), "ground": list(blk["ground"]),
                "upper": blk.get("upper") or ("alternate" if m["win_layout"] == "stone"
                                              else "per_bay"),
                "roof": blk.get("roof", "eave"), "role": role,
                "closed": tuple(fact["closed"]),
            }
            if blk.get("materials"):
                # 逐层材质原样传给块生成器（逐层取法在 block / layer_materials）
                spec["materials"] = list(blk["materials"])
            if blk.get("roof_mat"):
                # 屋顶料覆盖（配方的可选字段）原样传给块生成器；不写＝走材质行的现行屋顶。
                # 轮转里 None 的变体在实例化时就不带这个键（`compose.instantiate`）。
                spec["roof_mat"] = blk["roof_mat"]
            if blk.get("roof_shape"):
                # 屋顶形制（round = 圆润厚重茅草，PB-12g）：原样传给块生成器；不写＝现行截面
                spec["roof_shape"] = blk["roof_shape"]
            if blk.get("plaster"):
                # 灰泥色原样传给块生成器（上层 / 山墙那面灰泥墙换色，几何不动；见 plaster_colors）
                spec["plaster"] = blk["plaster"]
            if blk.get("peeled"):
                spec["peeled"] = True          # 上层灰泥剥落（换剥落灰泥材质，几何不动）
            if blk.get("win_group"):
                # 窗组（一开间并排几扇）：块生成器首层只在 win 开间成组、上层逐开间成组
                spec["win_group"] = int(blk["win_group"])
            # 阶梯山墙的族内多样性轴（只写在 roof="stepped" 的块上；不写＝模块缺省阶梯）
            for key in ("step_count", "step_top", "step_lift", "step_taper",
                        "quoin_rhythm", "cap_t"):
                if blk.get(key) is not None:
                    spec[key] = blk[key]
            if fact["shed_side"] is not None:
                spec["shed_side"] = fact["shed_side"]
                spec["shed_cap"] = fact["shed_cap"]
            # 先按摆放表算出本块的平移量（宿主已在上文落位），再出几何——换算抛错时不留孤儿对象
            dx, dy, dz = placement.placement_of(r, by_index)
            tier = tier_for(r["w"], blk["bays"])
            if role == "porch":
                ob, bs = porch.build_porch(spec, m, tier)   # 柱廊门厅：不现实墙
            elif role == "canopy":
                ob, bs = canopy.build_canopy(spec, m, tier)  # 开敞结构：柱列 + 屋顶，无墙
            else:
                ob, bs = block.build_block(spec, m, tier, chimney=False)
            ob.data.transform(Matrix.Translation((dx, dy, dz)))
            objs.append(ob)
            by_index[blk["index"]] = {
                "index": blk["index"], "spec": bs, "dx": dx, "dy": dy, "dz": dz,
                "closed": tuple(fact["closed"]), "shed_side": fact["shed_side"],
                "x0": r["x0"], "w": r["w"],
            }   # shed_side：部件挂单坡屋顶算坡面用；dz：挂在 crown 上的部件抬到塔顶
    except Exception:
        _drop(objs)                            # 施工失败：已经出了的块对象清掉，不留半栋
        raise
    built = [by_index[r["block"]["index"]] for r in rows]   # 输出序 = 摆放表序（spec / cards.json 读）

    # 部件：独立 Builder 出成一个对象，坐标已是组合坐标（不再平移），随 _join 并进本栋
    parts = []
    try:
        pb = B.Builder(card + "_parts")
        parts = attach.attach_parts(pb, comp, built, CELL)
        # 全部挂点都没画成（如整栋没有部件）就不出空对象；to_object 自己释放 bmesh
        pob = pb.to_object() if pb.mat_names else None
    except Exception:
        _drop(objs)
        raise
    if pob is not None:
        objs.append(pob)

    try:
        ob = _join(objs, card)
        slot_names = _dedupe_slots(ob)
    except Exception:
        _drop(objs)
        raise
    spec = S.shell_spec(mat, frontage, opening, built[rows.index(main)]["spec"], card=card,
                        segment=False)
    spec.update({
        "composed": True,
        "recipe": name,
        "variant": int(variant),
        "blocks": [_block_record(r) for r in rows],
        # 逐块的实做事实与平移量：部件挂载按挂点表施工时用（坐标 = 块内坐标 + dx / dy / dz）
        "built": built,
        # 部件实做表（挂点表原样 + 每项实做后的坐标 / 没画的原因，见 `attach.plan`）
        "parts": parts,
        "material_slots": slot_names,
    })
    return ob, spec
