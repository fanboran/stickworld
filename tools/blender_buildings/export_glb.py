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
    try:
        # 把单位写进顶点，避免导入后建筑节点带有隐式缩放。
        obj.data.transform(Matrix.Scale(1.0 / library.PX_PER_M, 4))
        obj.data.update()
        bpy.context.view_layer.update()
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        file = folder / f"{name}_w{width}.glb"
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
        return record
    finally:
        mesh = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.meshes.remove(mesh)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--catalog", action="store_true", help="导出装配库 PROBE_LIST 的所有样例")
    parser.add_argument("models", nargs="*", type=parse_model)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.catalog == bool(args.models):
        parser.error("指定建筑列表或 --catalog，二选一")
    if args.catalog:
        args.models = list(dict.fromkeys(library.PROBE_LIST))
    if len(set(args.models)) != len(args.models):
        parser.error("同一建筑与格数组合只能指定一次")
    args.out.mkdir(parents=True, exist_ok=True)
    # 沿用库内预览色与金属度，避免将 Blender 专用节点树静默导成白材质。
    library.set_material_resolver(library._flat_pbr)
    records = [export_one(args.out, *model) for model in args.models]
    (args.out / "buildings.json").write_text(json.dumps(records, indent=2), encoding="utf8")


if __name__ == "__main__":
    main()
