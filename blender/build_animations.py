import math
import bpy

BONES=["root","pelvis","spine","head","upper_arm.L","lower_arm.L","hand.L","upper_arm.R","lower_arm.R","hand.R","upper_leg.L","lower_leg.L","foot.L","upper_leg.R","lower_leg.R","foot.R"]

def neutral():
    return {n:(0,0,0) for n in BONES}

def pose(rig,frame,values):
    v=neutral();v.update(values)
    for name,rot in v.items():
        b=rig.pose.bones.get(name)
        if b is None:raise RuntimeError("Missing animation bone: "+name)
        b.rotation_mode="XYZ";b.rotation_euler=rot
        b.keyframe_insert(data_path="rotation_euler",frame=frame,group=name)

def action(rig,name,keys,loop=True):
    if rig.animation_data is None:rig.animation_data_create()
    rig.animation_data.action=None
    a=bpy.data.actions.new(name);rig.animation_data.action=a
    for frame,values in keys:pose(rig,frame,values)
    if loop:
        for curve in a.fcurves:
            mod=curve.modifiers.new("CYCLES");mod.mode_before="REPEAT";mod.mode_after="REPEAT"
    track=rig.animation_data.nla_tracks.new();track.name=name
    strip=track.strips.new(name,int(a.frame_range[0]),a);strip.name=name;strip.blend_type="REPLACE"
    rig.animation_data.action=None
    return a

def build_animations(rig):
    action(rig,"Idle",[(1,{"spine":(.015,0,0),"head":(0,0,-.012)}),(13,{"spine":(-.015,0,0),"head":(0,0,.012)}),(25,{"spine":(.015,0,0),"head":(0,0,-.012)})])
    walk=[
    (1,{"upper_leg.L":(.48,0,0),"upper_leg.R":(-.48,0,0),"lower_leg.L":(-.12,0,0),"lower_leg.R":(.24,0,0),"upper_arm.L":(-.34,0,0),"upper_arm.R":(.34,0,0)}),
    (7,{"lower_leg.L":(.16,0,0),"lower_leg.R":(.16,0,0)}),
    (13,{"upper_leg.L":(-.48,0,0),"upper_leg.R":(.48,0,0),"lower_leg.L":(.24,0,0),"lower_leg.R":(-.12,0,0),"upper_arm.L":(.34,0,0),"upper_arm.R":(-.34,0,0)}),
    (19,{"lower_leg.L":(.16,0,0),"lower_leg.R":(.16,0,0)}),
    (25,{"upper_leg.L":(.48,0,0),"upper_leg.R":(-.48,0,0),"lower_leg.L":(-.12,0,0),"lower_leg.R":(.24,0,0),"upper_arm.L":(-.34,0,0),"upper_arm.R":(.34,0,0)})]
    action(rig,"Walk",walk)
    run=[
    (1,{"upper_leg.L":(.92,0,0),"upper_leg.R":(-.92,0,0),"lower_leg.L":(-.22,0,0),"lower_leg.R":(.48,0,0),"upper_arm.L":(-.70,0,0),"upper_arm.R":(.70,0,0),"spine":(.06,0,0)}),
    (7,{"lower_leg.L":(.35,0,0),"lower_leg.R":(.35,0,0)}),
    (13,{"upper_leg.L":(-.92,0,0),"upper_leg.R":(.92,0,0),"lower_leg.L":(.48,0,0),"lower_leg.R":(-.22,0,0),"upper_arm.L":(.70,0,0),"upper_arm.R":(-.70,0,0),"spine":(.06,0,0)}),
    (19,{"lower_leg.L":(.35,0,0),"lower_leg.R":(.35,0,0)}),
    (25,{"upper_leg.L":(.92,0,0),"upper_leg.R":(-.92,0,0),"lower_leg.L":(-.22,0,0),"lower_leg.R":(.48,0,0),"upper_arm.L":(-.70,0,0),"upper_arm.R":(.70,0,0),"spine":(.06,0,0)})]
    action(rig,"Run",run)
    turn=[(1,{"root":(0,0,0)}),(7,{"root":(0,0,math.pi*.25)}),(13,{"root":(0,0,math.pi*.5)}),(19,{"root":(0,0,math.pi*.75)}),(25,{"root":(0,0,math.pi)})]
    action(rig,"Turn_180",turn,False)
    for b in rig.pose.bones:b.rotation_mode="XYZ";b.rotation_euler=(0,0,0)
    return ["Idle","Walk","Run","Turn_180"]
