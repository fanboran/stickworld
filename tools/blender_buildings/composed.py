# -*- coding: utf-8 -*-
"""composed.py —— Blender 侧组合施工：把块组合器的摆放表落成一栋楼，`build_composition(comp)`。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §三末段（Blender 侧）、§五（命名与元数据）。
本批只接临街排——摆放表里出现 row != 0 或 rel != "abut" 的块直接抛 NotImplementedError
（attach / front / crown / recess 由公建批次接）。

施工步骤
    1. 逐块 `block.build_block(spec, m, tier_for(宽, 开间), chimney=False)`——组合块不自动给
       烟囱，烟囱由配方的挂点表决定（部件挂载批次按表挂）；
    2. 按摆放表平移：x = (x0 + w/2) × CELL；临街面齐平——各块进深随宽度档而异，一律把前墙外皮
       对齐到主导块的前墙外皮，y 方向平移 −(D_main − D_i) / 2；
    3. 部件（`attach.attach_parts`）用独立 `Builder` 画成另一个对象（坐标已是组合坐标，不再平移）；
    4. 各块对象与部件对象用 `bpy.ops.object.join` 合成一个对象，材质槽去重并核对无重复。
返回 (object, spec)：spec = `shells.shell_spec`（主导块的实做事实，宽度取总面宽）+ 组合字段
（recipe / variant / blocks / built / parts）。

摆放事实怎么传给块生成器
    块生成器只认单块，邻块带来的三件事由这里按摆放表算好、写进块 spec：
      closed      贴建侧：那一侧与邻块共用墙——屋面的山墙端收檐（`block_roofs.eave` 头注），
                   勒脚 / 腰线 / 隅石在那一侧不外扩（`block_trim` 头注）；
      shed_side   单坡低侧朝离主导块远的一端（主导块自己单坡时朝没有邻块的一端，都有或都没有则朝右）；
      shed_cap    单坡高压边不高于贴建邻块的墙顶（`block.eave_height`）——再高就穿邻块屋面。
"""

import bpy
from mathutils import Matrix

import attach
import block
import buildings as B
import shells as S
from shell_materials import SHELL_MATERIALS
from tiers import tier_for

CELL = block.CELL      # 1 格 = 32 px；摆放表的 x0 / w 单位是格


def card_name(material, recipe, variant, width_cells, opening):
    """组合卡名：`shell_<主材质>_c_<配方名>_v<变体号>_w<总面宽格>_<开口>`（装配器设计 §五）。"""
    return "shell_%s_c_%s_v%d_w%d_%s" % (material, recipe, int(variant), int(width_cells), opening)


def _street_rows(comp):
    """摆放表的临街排列（x0 升序）；出现临街排以外或 abut 以外的块就抛 NotImplementedError。"""
    rows = list(comp["blocks"])
    if not rows:
        raise ValueError("build_composition：摆放表是空的")
    for row in rows:
        if row.get("row", 0) != 0 or row.get("rel") != "abut":
            raise NotImplementedError(
                "build_composition 目前只接临街排的 abut 块：块 index=%s row=%s rel=%s"
                "（attach / front / crown / recess 由公建批次接）"
                % (row["block"]["index"], row.get("row"), row.get("rel")))
    return sorted(rows, key=lambda r: r["x0"])


def _placement_facts(rows):
    """逐块的摆放事实 `{块 index: {closed, shed_side, shed_cap}}`（含义见模块头注）。"""
    main = next((r for r in rows if r["block"].get("role") == "main"), None)
    if main is None:
        raise ValueError("build_composition：摆放表里没有 role=='main' 的主导块")
    facts = dict((r["block"]["index"], {"closed": [], "shed_side": None, "shed_cap": None})
                 for r in rows)
    # 贴建：相邻两块零缝相接时，缝的两侧各记一个贴建侧
    for a, b in zip(rows, rows[1:]):
        if a["x0"] + a["w"] != b["x0"]:
            continue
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


def build_composition(comp, recipe=None, variant=0):
    """摆放表 → (object, spec)。

    `comp` = `compose.compose(recipe, variant)` 的返回值 `{blocks, frontage, parts}`；组合器的返回值
    不带配方名与变体号，卡名要用，所以经 `recipe`（配方 dict 或配方名）、`variant` 传进来。
    开口后缀取配方的 `opening`，没给按 door_win。"""
    rows = _street_rows(comp)
    facts = _placement_facts(rows)
    main = next(r for r in rows if r["block"].get("role") == "main")
    if isinstance(recipe, dict):
        name, opening = recipe.get("name", ""), recipe.get("opening", S.DEFAULT_OPENING)
    else:
        name, opening = (recipe or ""), S.DEFAULT_OPENING
    mat = main["block"]["material"]
    frontage = int(comp["frontage"])
    card = card_name(mat, name, variant, frontage, opening)
    D_main = tier_for(main["block"]["width"], main["block"]["bays"])["D"]

    objs, built = [], []
    try:
        for r in rows:
            blk = r["block"]
            m = SHELL_MATERIALS[blk["material"]]
            fact = facts[blk["index"]]
            spec = {
                "name": "%s_b%d" % (card, blk["index"]),
                "material": blk["material"],
                "width_cells": int(blk["width"]), "bays": int(blk["bays"]),
                "storeys": int(blk["storeys"]), "ground": list(blk["ground"]),
                "upper": blk.get("upper") or ("alternate" if m["win_layout"] == "stone"
                                              else "per_bay"),
                "roof": blk.get("roof", "eave"), "role": blk.get("role", "main"),
                "closed": tuple(fact["closed"]),
            }
            if fact["shed_side"] is not None:
                spec["shed_side"] = fact["shed_side"]
                spec["shed_cap"] = fact["shed_cap"]
            ob, bs = block.build_block(spec, m, tier_for(blk["width"], blk["bays"]),
                                       chimney=False)
            dx = (r["x0"] + r["w"] / 2.0) * CELL
            dy = -(D_main - bs["D"]) / 2.0      # 前墙外皮对齐到主导块的前墙外皮
            ob.data.transform(Matrix.Translation((dx, dy, 0.0)))
            objs.append(ob)
            built.append({"index": blk["index"], "spec": bs, "dx": dx, "dy": dy,
                          "closed": tuple(fact["closed"]), "shed_side": fact["shed_side"],
                          "x0": r["x0"], "w": r["w"]})   # shed_side：部件挂单坡屋顶算坡面用
    except Exception:
        _drop(objs)                            # 施工失败：已经出了的块对象清掉，不留半栋
        raise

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
        "blocks": [{"material": r["block"]["material"], "floors": int(r["block"]["storeys"]),
                    "bays": int(r["block"]["bays"]), "x0": r["x0"], "w": r["w"], "rel": r["rel"]}
                   for r in rows],
        # 逐块的实做事实与平移量：部件挂载按挂点表施工时用（坐标 = 块内坐标 + dx / dy）
        "built": built,
        # 部件实做表（挂点表原样 + 每项实做后的坐标 / 没画的原因，见 `attach.plan`）
        "parts": parts,
        "material_slots": slot_names,
    })
    return ob, spec
