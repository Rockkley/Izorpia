import bpy

def link(obj,col):
    for c in list(obj.users_collection):c.objects.unlink(obj)
    col.objects.link(obj);return obj

def material(name,color,rough=.8,metal=0):
    m=bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.diffuse_color=(*color,1);m.use_nodes=True
    p=m.node_tree.nodes.get("Principled BSDF")
    if p:p.inputs["Base Color"].default_value=(*color,1);p.inputs["Roughness"].default_value=rough;p.inputs["Metallic"].default_value=metal
    return m

def weighted(obj,name,bone,rig,col,mat,bevel=0):
    obj.name=name
    if mat:obj.data.materials.append(mat)
    group=obj.vertex_groups.new(name=bone)
    if obj.data.vertices:group.add([v.index for v in obj.data.vertices],1,"REPLACE")
    mod=obj.modifiers.new("Izorpia armature","ARMATURE");mod.object=rig
    obj.parent=rig;obj.matrix_parent_inverse=rig.matrix_world.inverted()
    if bevel:
        b=obj.modifiers.new("Rounded edges","BEVEL");b.width=bevel;b.segments=2
        obj.modifiers.new("Weighted normals","WEIGHTED_NORMAL")
    return link(obj,col)

def cube(name,dims,loc,bone,rig,col,mat,bevel=.02):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc);o=bpy.context.object;o.dimensions=dims
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    return weighted(o,name,bone,rig,col,mat,bevel)

def ball(name,scale,loc,bone,rig,col,mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=18,ring_count=12,radius=1,location=loc)
    o=bpy.context.object;o.scale=scale;bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    for p in o.data.polygons:p.use_smooth=True
    return weighted(o,name,bone,rig,col,mat,0)

def make_rig(col):
    bpy.ops.object.armature_add(enter_editmode=True,location=(0,0,0));rig=bpy.context.object
    rig.name="Izorpia_Player_Rig";rig.data.name="Izorpia_Player_Skeleton"
    edit=rig.data.edit_bones
    for b in list(edit):edit.remove(b)
    spec={
    "root":((0,0,.04),(0,0,.92),None),"pelvis":((0,0,.82),(0,0,1.08),"root"),
    "spine":((0,0,1.0),(0,0,1.60),"pelvis"),"head":((0,0,1.55),(0,0,1.92),"spine"),
    "upper_arm.L":((.22,0,1.49),(.39,0,1.21),"spine"),"lower_arm.L":((.39,0,1.21),(.47,0,.99),"upper_arm.L"),"hand.L":((.47,0,.99),(.48,0,.89),"lower_arm.L"),
    "upper_arm.R":((-.22,0,1.49),(-.39,0,1.21),"spine"),"lower_arm.R":((-.39,0,1.21),(-.47,0,.99),"upper_arm.R"),"hand.R":((-.47,0,.99),(-.48,0,.89),"lower_arm.R"),
    "upper_leg.L":((.13,0,.94),(.14,0,.53),"pelvis"),"lower_leg.L":((.14,0,.53),(.14,0,.15),"upper_leg.L"),"foot.L":((.14,0,.16),(.14,-.24,.10),"lower_leg.L"),
    "upper_leg.R":((-.13,0,.94),(-.14,0,.53),"pelvis"),"lower_leg.R":((-.14,0,.53),(-.14,0,.15),"upper_leg.R"),"foot.R":((-.14,0,.16),(-.14,-.24,.10),"lower_leg.R")}
    made={}
    for name,(head,tail,parent) in spec.items():
        b=edit.new(name);b.head=head;b.tail=tail
        if parent:b.parent=made[parent];b.use_connect=False
        made[name]=b
    bpy.ops.object.mode_set(mode="OBJECT");rig.show_in_front=True;rig.data.display_type="OCTAHEDRAL"
    return link(rig,col)

def build_character(col):
    rig=make_rig(col)
    skin=material("Player skin",(.55,.34,.24),.72);shirt=material("Player teal jacket",(.055,.19,.20))
    trim=material("Player jacket piping",(.17,.31,.29));pants=material("Player charcoal trousers",(.075,.09,.105))
    leather=material("Player leather boots",(.105,.065,.045),.66);hair=material("Player dark hair",(.055,.045,.04))
    eyes=material("Player eyes",(.018,.022,.02),.36);brass=material("Player brass details",(.5,.33,.13),.42,.55)
    cube("Player_Pelvis",(.47,.30,.30),(0,0,.91),"pelvis",rig,col,pants,.06)
    cube("Player_Torso",(.57,.33,.65),(0,0,1.32),"spine",rig,col,shirt,.09)
    cube("Player_JacketHem",(.59,.345,.10),(0,-.005,1.04),"spine",rig,col,trim,.02)
    ball("Player_Neck",(.115,.12,.14),(0,0,1.62),"head",rig,col,skin)
    ball("Player_Head",(.245,.225,.29),(0,0,1.80),"head",rig,col,skin)
    ball("Player_Hair",(.255,.235,.17),(0,.015,1.99),"head",rig,col,hair)
    ball("Player_Nose",(.045,.07,.055),(0,-.215,1.79),"head",rig,col,skin)
    for s in (-1,1):
        ball("Player_Eye_"+str(s),(.022,.018,.025),(s*.09,-.207,1.85),"head",rig,col,eyes)
        ball("Player_Ear_"+str(s),(.045,.04,.07),(s*.235,0,1.79),"head",rig,col,skin)
        ball("Player_Shoulder_"+str(s),(.17,.18,.18),(s*.27,0,1.48),"spine",rig,col,trim)
        side="L" if s>0 else "R"
        ball("Player_UpperArm_"+side,(.105,.115,.25),(s*.335,0,1.34),"upper_arm."+side,rig,col,shirt)
        ball("Player_LowerArm_"+side,(.085,.095,.22),(s*.43,0,1.10),"lower_arm."+side,rig,col,trim)
        ball("Player_Hand_"+side,(.085,.075,.09),(s*.47,-.005,.96),"hand."+side,rig,col,skin)
        ball("Player_Thigh_"+side,(.125,.14,.255),(s*.14,0,.72),"upper_leg."+side,rig,col,pants)
        ball("Player_Shin_"+side,(.095,.11,.235),(s*.14,0,.34),"lower_leg."+side,rig,col,pants)
        cube("Player_Boot_"+side,(.21,.34,.16),(s*.14,-.075,.105),"foot."+side,rig,col,leather,.04)
        cube("Player_BootSole_"+side,(.22,.35,.045),(s*.14,-.075,.035),"foot."+side,rig,col,brass,.01)
    cube("Player_CrossbodyBag",(.19,.16,.22),(-.24,.15,1.19),"spine",rig,col,leather,.035)
    return rig,list(col.objects)
