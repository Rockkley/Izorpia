import argparse
import sys
from pathlib import Path

import bpy
from mathutils import Vector

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from build_environment import build_environment
from export_assets import export_glb


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-dir", required=True)
    options = parser.parse_args(args)
    output_dir = Path(options.output_dir).resolve()
    output_dir.mkdir(parents=True, exist_ok=True)

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    collection = bpy.data.collections.new("IZORPIA_BLENDER_HOUSES")
    bpy.context.scene.collection.children.link(collection)
    environment_objects = build_environment(collection)

    report = []
    for house_index in range(12):
        prefix = "House_%02d_" % house_index
        objects = [obj for obj in environment_objects if obj.name.startswith(prefix)]
        if len(objects) != 28:
            raise RuntimeError("%s expected 28 Blender mesh objects, found %d" % (prefix, len(objects)))

        world_corners = [
            obj.matrix_world @ Vector(corner)
            for obj in objects
            for corner in obj.bound_box
        ]
        min_x = min(point.x for point in world_corners)
        max_x = max(point.x for point in world_corners)
        min_y = min(point.y for point in world_corners)
        max_y = max(point.y for point in world_corners)
        min_z = min(point.z for point in world_corners)
        offset = Vector((-((min_x + max_x) * 0.5), -((min_y + max_y) * 0.5), -min_z))

        for obj in objects:
            obj.location += offset
        bpy.context.view_layer.update()

        path = output_dir / ("House_%02d.glb" % house_index)
        info = export_glb(path, objects, False)

        for obj in objects:
            obj.location -= offset
        bpy.context.view_layer.update()

        report.append({
            "name": path.name,
            "objects": len(objects),
            "bytes": info["bytes"],
            "meshes": info["mesh_count"],
            "nodes": info["node_count"]
        })

    if len(report) != 12:
        raise RuntimeError("The Blender export did not produce all 12 house variants.")
    print("IZORPIA_BLENDER_HOUSES_EXPORTED")
    for item in report:
        print(item)


if __name__ == "__main__":
    main()
