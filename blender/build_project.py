import argparse,json,sys
from pathlib import Path
import bpy
sys.path.insert(0,str(Path(__file__).resolve().parent))
from build_environment import build_environment
from build_characters import build_character
from build_animations import build_animations
from export_assets import export_glb

def main():
    args=sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    parser=argparse.ArgumentParser();parser.add_argument("--output-dir",default="build/blender");opt=parser.parse_args(args)
    out=Path(opt.output_dir).resolve();out.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    for c in list(bpy.data.collections):
        if c.users==0:bpy.data.collections.remove(c)
    scene=bpy.context.scene
    scene.render.engine="BLENDER_EEVEE_NEXT" if bpy.app.version>=(4,2,0) else "BLENDER_EEVEE"
    scene.render.resolution_x=1280;scene.render.resolution_y=720;scene.render.resolution_percentage=100
    scene.render.fps=30;scene.frame_start=1;scene.frame_end=25
    scene.unit_settings.system="METRIC";scene.unit_settings.scale_length=1
    env=bpy.data.collections.new("IZORPIA_ENVIRONMENT");scene.collection.children.link(env)
    chars=bpy.data.collections.new("IZORPIA_CHARACTERS");scene.collection.children.link(chars)
    env_objs=build_environment(env);rig,char_objs=build_character(chars);clips=build_animations(rig)
    scene.frame_set(1)
    bpy.ops.object.select_all(action="DESELECT")
    blend=out/"Izorpia_Asset_Source.blend";bpy.ops.wm.save_as_mainfile(filepath=str(blend))
    env_info=export_glb(out/"environment.glb",env_objs,False)
    char_info=export_glb(out/"character.glb",char_objs,True)
    all_info=export_glb(out/"izorpia_scene.glb",list(scene.objects),True)
    missing=sorted(set(clips)-set(char_info["animation_names"]))
    if missing:raise RuntimeError("Missing animation clips in GLB: "+", ".join(missing))
    report={"project":"Izorpia","blender_version":bpy.app.version_string,"source":blend.name,
    "coordinates":{"units":"metres","up":"Z","forward":"-Y","game_ground_mapping":"X/Z -> Blender X/Y"},
    "environment":{"object_count":len(env_objs),"house_count":12,"streetlamp_count":8,"tree_count":8,"glb":env_info},
    "character":{"rig":rig.name,"height_metres":2.05,"animations":clips,"glb":char_info},
    "combined_scene":all_info}
    (out/"generated_manifest.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print("IZORPIA_BLENDER_BUILD_OK");print(json.dumps(report,indent=2))

if __name__=="__main__":main()
