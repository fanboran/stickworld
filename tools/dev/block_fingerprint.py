#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""单块几何指纹：把全部单块壳体卡各装配一次，逐行打出「几何没动」的可比对指纹。

buildings.py 依赖 bpy，必须在 Blender 里跑（仓库根下执行）：

  "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
      -P tools/dev/block_fingerprint.py | grep '^\\[fp\\]' > stick-world/temp/fp_before.txt

核对对象 = `shells.SHELL_SAMPLES` + `shells.SHELL_STREET` 的每个组合（材质 × 宽度档 × 层数 ×
开口），各 `shells.assemble_shell` 一次。每行一张卡：
    [fp] <卡名> v=<顶点数> f=<面数> m=<材质槽名序列> bb=<包围盒六数> vh=<顶点云摘要> sh=<卡规格摘要>
  * v / f / m / bb   顶点数、面数、材质槽名序列（按首次出现序）、世界包围盒 (x0, x1, y0, y1, z0, z1)；
  * vh               顶点云摘要：全部顶点坐标量化到 0.1 px 后排序取哈希——块内部的构件挪了位置
                     （顶点数、面包围盒都没变）也会变；
  * sh               卡规格摘要（`assemble_shell` 返回的 spec 整体）——烘卡元数据动了也会变。
末行 `[fp] DONE <行数>`。两份输出逐行相同 = 单块的几何与卡规格都没动。

为什么不能拿 PNG 比：卡带 TAA 烘焙噪声，重烘即改字节（blender_proto.py 头注）。
为什么不能拿网格逐面比：`buildings.bevel_faces` 对 BMVert 取 set（按对象地址散列），倒角面
的面序与部分面的材质槽号同进程连建两遍都会变（PB-2 回执）——实测**逐材质槽面数**每次跑都
不一样（倒角面继承的槽号在漂），所以指纹只取与面序、槽号无关的量：计数、槽名序、包围盒、
顶点云、卡规格。

环境变量：`FP_SET=all|samples|matrix`（缺省 all）。
（退出码用 os._exit：Blender 后台模式会吞掉 sys.exit 的码。）
"""
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..", "blender_buildings")))
import buildings as B  # noqa: E402
import shells as S  # noqa: E402

#: 与烘卡入口同口径（blender_proto.py 在装配前置 False）；`build_block` 不调 `plinth()`，置不置结果相同
B.PLINTH_ENABLED = False


def _digest(parts):
    h = hashlib.sha1()
    for p in parts:
        h.update(repr(p).encode("utf-8"))
        h.update(b"\n")
    return h.hexdigest()[:10]


def fingerprint(ob, spec):
    """一行指纹的各个字段（见模块头注）。"""
    me = ob.data
    names = [m.name if m else "" for m in me.materials]
    # 顶点云：世界坐标量化到 0.1 px，带重数排序——与面序、顶点序都无关
    mw = ob.matrix_world
    cloud = sorted((round((mw @ v.co).x, 1), round((mw @ v.co).y, 1), round((mw @ v.co).z, 1))
                   for v in me.vertices)
    bb = B.measure(ob)
    return {
        "v": len(me.vertices), "f": len(me.polygons), "m": "|".join(names),
        "bb": "%.1f,%.1f,%.1f,%.1f,%.1f,%.1f" % (bb["x"][0], bb["x"][1], bb["y"][0],
                                                bb["y"][1], bb["z"][0], bb["z"][1]),
        "vh": _digest(cloud),
        "sh": _digest([json.dumps(spec, sort_keys=True, ensure_ascii=False, default=str)]),
    }


def items(which):
    """要装配的组合：按卡名去重，保持 SHELL_SAMPLES 在前、SHELL_STREET 在后。"""
    rows = list(S.SHELL_SAMPLES) + list(S.SHELL_STREET)
    if which == "samples":
        rows = list(S.SHELL_SAMPLES)
    elif which == "matrix":
        rows = list(S.SHELL_STREET)
    out, seen = [], set()
    for row in rows:
        name = S.shell_name(row[0], row[2], row[1], row[3])
        if name not in seen:
            seen.add(name)
            out.append(row)
    return out


def main():
    which = os.environ.get("FP_SET", "all").strip().lower() or "all"
    if which not in ("all", "samples", "matrix"):
        print("[fp] FAIL 未知 FP_SET=%s（只认 all / samples / matrix）" % which)
        sys.stdout.flush()
        os._exit(2)
    n = 0
    for (mat, wc, fc, op) in items(which):
        name = S.shell_name(mat, fc, wc, op)
        try:
            ob, spec = S.assemble_shell(mat, wc, fc, op)
        except Exception as exc:               # 装配失败也要留一行，diff 才看得见
            print("[fp] %s ERROR %s: %s" % (name, type(exc).__name__, exc))
            n += 1
            continue
        fp = fingerprint(ob, spec)
        print("[fp] %-44s v=%-6d f=%-6d m=[%s] bb=(%s) vh=%s sh=%s"
              % (name, fp["v"], fp["f"], fp["m"], fp["bb"], fp["vh"], fp["sh"]))
        me = ob.data
        bpy_data_remove(ob, me)
        n += 1
    print("[fp] DONE %d" % n)
    sys.stdout.flush()
    os._exit(0)


def bpy_data_remove(ob, me):
    """装配完即删对象与网格（材质走 buildings.material 缓存，留着复用）。"""
    import bpy
    bpy.data.objects.remove(ob)
    if me.users == 0:
        bpy.data.meshes.remove(me)


main()
