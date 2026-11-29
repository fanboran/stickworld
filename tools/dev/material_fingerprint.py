#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""材质节点图指纹：把 materials.py 每个注册 key 的节点图规范化转储，逐行打出可比对摘要。

materials.py 依赖 bpy，必须在 Blender 里跑（仓库根下执行）：

  "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
      -P tools/dev/material_fingerprint.py | grep '^\\[mfp\\]' > stick-world/temp/mfp_before.txt
  同上 ... -P tools/dev/material_fingerprint.py -- white_stone brick   # 只取点名的 key

每行一个 key：
    [mfp] <key> n=<节点数> l=<链接数> sha1=<节点图摘要>
末行 `[mfp] DONE <行数>`。两份输出逐行相同 = 这些材质的节点图**逐一相同**（节点类型与属性、
未链接输入口的默认值、连线拓扑、组接口），也就是着色器没变。给「只改某个材质、其余不动」的
批次当证据（PB-11a 石材质重做：white_stone / brick / tile_roof 改前改后同指纹）。

为什么不能拿渲染图比：EEVEE 采样带噪声，重渲即改字节；节点图才是材质的定义。
规范化的取舍：
  * 节点按创建序编号（`nodes` 集合即创建序），转储里写自动名（`Math.012`）——同一份构建代码
    逐节点对应时名字也逐一同， diff 为空是最强的「逐一相同」；
  * 只写会影响求值的属性与输入默认值，不写位置 / 颜色标签 / 折叠状态这类编辑器外观。

（退出码用 os._exit：Blender 后台模式会吞掉 sys.exit 的码。）
"""
import hashlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..", "blender_buildings")))

#: 编辑器外观 / 结构性属性，不影响求值，不进指纹
_SKIP_PROPS = {
    "name", "label", "location", "location_absolute", "width", "height", "dimensions",
    "color", "select", "hide", "mute", "parent", "internal_links", "inputs", "outputs",
    "use_custom_color", "show_options", "show_preview", "show_texture", "type",
    "warning_propagation", "bl_idname", "bl_label", "bl_description", "bl_icon",
    "bl_static_type", "bl_width_default", "bl_width_min", "bl_width_max", "bl_height_default",
    "bl_height_min", "bl_height_max", "rna_type",
}
_FLT = (int, float)


def _canon(v):
    """把 RNA 取到的值规范成可稳定 repr 的 Python 值（float32 转.double 后逐位一致才相同）。"""
    if isinstance(v, bool):
        return bool(v)
    if isinstance(v, _FLT):
        return repr(float(v))
    if isinstance(v, str):
        return v
    if hasattr(v, "__len__") and not isinstance(v, dict):
        return "[" + ",".join(_canon(x) for x in v) + "]"
    if hasattr(v, "__len__"):
        return "{" + ",".join("%s:%s" % (k, _canon(v[k])) for k in sorted(v.keys())) + "}"
    return repr(str(v))


def dump_group(ng):
    """节点图的规范化转储（多行文本）；节点按创建序，连线按 (起点, 终点) 排序。"""
    out = []
    try:
        for s in ng.interface.items_tree:
            out.append("if %s %s %s %s" % (s.item_type, getattr(s, "in_out", ""),
                                           s.name, _canon(getattr(s, "default_value", None))))
    except Exception as exc:                      # 接口读不出来也要留痕，diff 才看得见
        out.append("if ERROR %s: %s" % (type(exc).__name__, exc))
    nodes = list(ng.nodes)
    idx = {n: i for i, n in enumerate(nodes)}
    for n in nodes:
        props = []
        for p in n.bl_rna.properties:
            if p.identifier in _SKIP_PROPS or p.type in {"POINTER", "COLLECTION"}:
                continue
            try:
                val = getattr(n, p.identifier)
            except Exception:
                continue
            props.append("%s=%s" % (p.identifier, _canon(val)))
        ins = []
        for s in n.inputs:
            if s.is_linked:
                continue
            try:
                dv = s.default_value
            except Exception:
                continue
            if hasattr(dv, "__len__") and not isinstance(dv, str):
                dv = tuple(float(x) for x in dv)
            elif isinstance(dv, _FLT):
                dv = float(dv)
            ins.append("%s=%s" % (s.identifier, _canon(dv)))
        out.append("nd %d %s %s | %s" % (idx[n], n.name, " ".join(sorted(props)),
                                          " ".join(sorted(ins))))
    links = []
    for l in ng.links:
        links.append((idx[l.from_node], l.from_socket.identifier,
                      idx[l.to_node], l.to_socket.identifier))
    for a, b, c, d in sorted(links):
        out.append("lk %d.%s -> %d.%s" % (a, b, c, d))
    return out


def main():
    import materials as M
    keys = list(M.ORDER)
    if "--" in sys.argv:
        want = [a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("-")]
        if want:
            bad = [k for k in want if k not in M._BUILDERS]
            if bad:
                print("[mfp] FAIL 未知材质: %s" % ",".join(bad))
                sys.stdout.flush()
                os._exit(2)
            keys = want
    n = 0
    for k in keys:
        try:
            ng = M._get_group(k)
            lines = dump_group(ng)
        except Exception as exc:
            print("[mfp] %s ERROR %s: %s" % (k, type(exc).__name__, exc))
            n += 1
            continue
        sha = hashlib.sha1("\n".join(lines).encode("utf-8")).hexdigest()
        print("[mfp] %-14s n=%-4d l=%-4d sha1=%s" % (k, len(ng.nodes), len(ng.links), sha))
        n += 1
    print("[mfp] DONE %d" % n)
    sys.stdout.flush()
    os._exit(0)


main()
