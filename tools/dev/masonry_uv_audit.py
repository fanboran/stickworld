# -*- coding: utf-8 -*-
"""masonry_uv_audit.py —— 砌体 V 拟合的 UV 审计（Blender 后台跑，工装）。

做什么：把全部单块壳体卡各装配一次，按**材质槽**收集 loop UV（排序后哈希），逐槽打一行
`[uv] <卡> <槽> <digest> <loop 数>`。两个用途：

1. **非砖/非乱石槽逐项不变**：带 `course_fit.ALIGN=False` 再跑一遍，两份输出逐行比对——
   只有 brick / limestone 槽允许不同，其余槽（timber / white_stone / bluestone / glass …）
   必须逐项相同。
2. **拟合确实生效**：brick / limestone 槽的 digest 在两份输出里必须不同（关掉对齐后
   仍有差异才说明对齐路径真的改了 V；全同 = 拟合没跑到）。

跑法（仓库根 / 工位根）：

    "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
        -P tools/dev/masonry_uv_audit.py | grep '^\\[uv\\]' > temp/uv_on.txt
    "…blender.exe" -b --factory-startup --python-expr \
        "import sys;sys.path.insert(0,'tools/blender_buildings');import course_fit as CF;CF.ALIGN=False" \
        -P tools/dev/masonry_uv_audit.py | grep '^\\[uv\\]' > temp/uv_off.txt
    diff temp/uv_on.txt temp/uv_off.txt

为什么是工装：`block_fingerprint.py` 只记几何 / 材质槽 / 卡规格，**不含 UV**——V 拟合
改的正是 UV，几何指纹全同不能证明「非目标材质的 UV 没动」；逐槽 UV 摘要是这条门禁的
唯一证据（AGENTS「工位按 AI 的最优操作方式改造」）。
"""
import hashlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..", "blender_buildings")))
import buildings as B          # noqa: E402
import shells as S             # noqa: E402

B.PLINTH_ENABLED = False

TARGET = ("brick", "limestone")


def _is_target(slot):
    """`_fit_masonry` 会把 limestone 槽改名为 limestone_w<档>——两种都算目标槽。"""
    return slot in TARGET or slot.startswith("limestone_w")


def _cards():
    """与 `block_fingerprint.items` 同口径：SHELL_SAMPLES 在前、SHELL_STREET 在后，按卡名去重。"""
    out, seen = [], set()
    for row in list(S.SHELL_SAMPLES) + list(S.SHELL_STREET):
        name = S.shell_name(row[0], row[2], row[1], row[3])
        if name in seen:
            continue
        seen.add(name)
        out.append(row)
    return out


#: 只审计「大面」：倒角面（bevel）的材质槽号在同一进程连建两遍都会漂
#: （`block_fingerprint.py` 头注的实测结论），小面会把槽摘要搅浑；墙 / 屋顶 / 窗洞
#: 这些大面才是判「非目标材质 UV 没动」的证据。面积单位 = 世界 px²。
MIN_AREA = 200.0


def _slot_digest(bm, uv_layer, mat_index):
    """[(顶点坐标, uv)] 排序后哈希——与面序 / 顶点序 / 倒角面归属都无关。"""
    vals = []
    for f in bm.faces:
        if f.material_index != mat_index:
            continue
        if f.calc_area() < MIN_AREA:
            continue
        for lp in f.loops:
            uv = lp[uv_layer].uv
            co = lp.vert.co
            vals.append((round(co.x, 3), round(co.y, 3), round(co.z, 3),
                         round(uv.x, 6), round(uv.y, 6)))
    vals.sort()
    h = hashlib.sha1()
    for x, y, z, u, v in vals:
        h.update(("%.3f,%.3f,%.3f,%.6f,%.6f;" % (x, y, z, u, v)).encode("ascii"))
    return h.hexdigest()[:12], len(vals)


def main():
    import bmesh
    n = 0
    for row in _cards():
        name = S.shell_name(row[0], row[2], row[1], row[3])
        ob, _spec = S.assemble_shell(*row)
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        uvl = bm.loops.layers.uv.active
        if uvl is None:
            print("[uv] %s NO_UV" % name)
            bm.free()
            continue
        for i, mat in enumerate(ob.data.materials):
            slot = mat.name if mat else ""
            digest, loops = _slot_digest(bm, uvl, i)
            print("[uv] %-42s %-16s %s %d %s"
                  % (name, slot, digest, loops, "<TARGET>" if _is_target(slot) else ""))
        bm.free()
        n += 1
    print("[uv] DONE %d cards" % n)
    sys.stdout.flush()
    os._exit(0)


main()
