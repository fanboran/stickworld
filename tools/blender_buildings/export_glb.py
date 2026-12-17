"""Blender 后台导出米制建筑与源包围盒，供 Godot 校验轴向与尺度。

blender -b --factory-startup --python-exit-code 1 -P tools/blender_buildings/export_glb.py -- \
    --out temp/m0_mesh house:8 townhouse:12 smithy1:8
"""
import argparse
import json
import sys
from pathlib import Path

import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildings as library


def parse_model(value):
    name, _, width = value.partition(":")
    if name not in library.ASSEMBLERS or not width.isdecimal() or int(width) < 1:
        raise argparse.ArgumentTypeError(f"需要建筑名:格数，收到 {value}")
    return name, int(width)


def export_one(folder, name, width):
    options = {"walkable": True} if name == "house" else {}
    obj, spec = library.ASSEMBLERS[name](width, **options)
    return write_mesh(folder, f"{name}_w{width}", obj, spec)


def export_furniture(folder):
    """独立陈设网格以地板中心为原点。沿入口侧留出整条过道。"""
    import props
    import interiors
    u = library.PX_PER_M
    b = library.Builder("house_w12_furniture")
    interiors._bed(b, -0.62*u, 2.67*u, 0, head=-1)
    props.chest(b, 0.83*u, 2.6*u, 0, w=66, d=44, h=40)
    # 地毯嵌入地板，仅抬高表面几毫米，避免将边缘做成门槛。
    interiors._rug(b, 0, 0, -1.8, 148, 179, mat="cloth_blue")
    interiors._rug(b, 0, 0, -1.6, 139, 170, mat="cloth_ochre")
    interiors._rug(b, 0, 0, -1.4, 133, 164, mat="cloth_blue")
    props.table(b, 0, 0, 0, w=112, d=66, h=58, mat="wood_dark")
    props.book_stack(b, -0.38*u, 0, 58, w=22, h=14, n=3)
    props.candle_glass(b, 0.38*u, 0.12*u, 58, h=24)
    for side in (-1, 1):
        props.stool(b, side * 0.26*u, side * 0.83*u, 0, r=17, h=35)
    props.barrel(b, 1.83*u, -2.67*u, 0, r=21, h=58)
    props.crate_stack(b, 1.21*u, -2.78*u, 0, s=32, h=30, n=2)
    return write_mesh(folder, "house_w12_furniture", b.to_object(), {})


def write_mesh(folder, stem, obj, spec):
    try:
        # 把单位写进顶点，避免导入后建筑节点带有隐式缩放。
        obj.data.transform(Matrix.Scale(1.0 / library.PX_PER_M, 4))
        obj.data.update()
        bpy.context.view_layer.update()
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        file = folder / f"{stem}.glb"
        # Blender 正立面朝 -Y，glTF 右手坐标映射为 (X, Z, -Y)。
        points = [(x, z, -y) for x, y, z in obj.bound_box]
        result = bpy.ops.export_scene.gltf(
            filepath=str(file), export_format="GLB", use_selection=True,
            export_yup=True, export_materials="EXPORT", export_normals=True,
            export_cameras=False, export_lights=False)
        if "FINISHED" not in result or not file.is_file():
            raise RuntimeError(f"导出失败 {file}")
        record = dict(file=file.name, minimum=list(map(min, zip(*points))),
                    maximum=list(map(max, zip(*points))),
                    triangles=sum(len(p.vertices) - 2 for p in obj.data.polygons),
                    materials=len(obj.data.materials))
        if "wall_thickness" in spec:
            record["room"] = {key: spec[key] / library.PX_PER_M for key in
                              ("depth", "wall_thickness", "plinth_h", "door_x", "eave_h")}
            record["room"]["opening"] = [v / library.PX_PER_M for v in spec["door"]]
        return record
    finally:
        mesh = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.meshes.remove(mesh)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--furnish", action="store_true", help="为 house:12 另导出室内陈设")
    parser.add_argument("--catalog", action="store_true", help="导出装配库 PROBE_LIST 的所有样例")
    parser.add_argument("models", nargs="*", type=parse_model)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.catalog == bool(args.models):
        parser.error("指定建筑列表或 --catalog，二选一")
    if args.catalog:
        args.models = list(dict.fromkeys(library.PROBE_LIST))
    if len(set(args.models)) != len(args.models):
        parser.error("同一建筑与格数组合只能指定一次")
    if args.furnish and ("house", 12) not in args.models:
        parser.error("--furnish 需要 house:12")
    args.out.mkdir(parents=True, exist_ok=True)
    # 沿用库内预览色与金属度，避免将 Blender 专用节点树静默导成白材质。
    library.set_material_resolver(library._flat_pbr)
    records = [export_one(args.out, *model) for model in args.models]
    if args.furnish:
        home = records[args.models.index(("house", 12))]
        home["furniture"] = export_furniture(args.out)
        # 门轴在左侧，门板和碰撞共用门洞参数。
        w, h = [v * library.PX_PER_M for v in home["room"]["opening"]]
        leaf = library.Builder("house_w12_leaf")
        library.door_leaf(leaf, w / 2, 0, 0, w, h, 5, "wood_dark", 3, True)
        home["leaf"] = write_mesh(args.out, "house_w12_leaf", leaf.to_object(), {})
    (args.out / "buildings.json").write_text(json.dumps(records, indent=2), encoding="utf8")


if __name__ == "__main__":
    main()
