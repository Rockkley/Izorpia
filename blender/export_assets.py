import json,struct
from pathlib import Path
import bpy

def verify_glb(path,require_animations=False):
    data=Path(path).read_bytes()
    if len(data)<24 or data[:4]!=b"glTF":raise RuntimeError("Invalid GLB: "+str(path))
    version,total=struct.unpack_from("<II",data,4)
    if version!=2 or total!=len(data):raise RuntimeError("Bad GLB header: "+str(path))
    size,kind=struct.unpack_from("<I4s",data,12)
    if kind!=b"JSON" or 20+size>len(data):raise RuntimeError("GLB JSON chunk missing: "+str(path))
    doc=json.loads(data[20:20+size].decode("utf-8").rstrip("\x00 "))
    meshes=doc.get("meshes",[]);nodes=doc.get("nodes",[]);anims=doc.get("animations",[])
    if not meshes or not nodes:raise RuntimeError("GLB has no meshes/nodes: "+str(path))
    if require_animations and not anims:raise RuntimeError("Character GLB has no animation clips.")
    return {"path":Path(path).name,"bytes":len(data),"mesh_count":len(meshes),"node_count":len(nodes),"animation_names":[a.get("name","unnamed") for a in anims]}

def export_glb(path,objects,animations=False):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    selected=[o for o in objects if o.name in bpy.data.objects]
    if not selected:raise RuntimeError("No objects to export: "+str(path))
    for o in selected:o.select_set(True)
    bpy.context.view_layer.objects.active=selected[0]
    props={p.identifier for p in bpy.ops.export_scene.gltf.get_rna_type().properties}
    opts={"filepath":str(path),"export_format":"GLB","use_selection":True,"export_animations":animations,"export_materials":"EXPORT","export_yup":True,"export_cameras":False,"export_lights":False}
    if animations and "export_animation_mode" in props:opts["export_animation_mode"]="NLA_TRACKS"
    if animations and "export_nla_strips" in props:opts["export_nla_strips"]=True
    if animations and "export_skins" in props:opts["export_skins"]=True
    bpy.ops.export_scene.gltf(**opts)
    return verify_glb(path,animations)
