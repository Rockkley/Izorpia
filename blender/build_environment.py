import math, random
import bpy
from mathutils import Vector

def link(obj, col):
    for c in list(obj.users_collection): c.objects.unlink(obj)
    col.objects.link(obj)
    return obj

def mat(name, color, rough=.8, metal=0.0, emission=None):
    m=bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.diffuse_color=(*color,1); m.use_nodes=True
    p=m.node_tree.nodes.get("Principled BSDF")
    if p:
        p.inputs["Base Color"].default_value=(*color,1)
        p.inputs["Roughness"].default_value=rough
        p.inputs["Metallic"].default_value=metal
        if emission:
            for key in ("Emission Color","Emission"):
                if key in p.inputs: p.inputs[key].default_value=(*emission,1)
            if "Emission Strength" in p.inputs: p.inputs["Emission Strength"].default_value=1.8
    return m

def box(n,dims,loc,m,col,rot=(0,0,0),bevel=.02):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc)
    o=bpy.context.object; o.name=n; o.dimensions=dims; o.rotation_euler=rot
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    if m: o.data.materials.append(m)
    if bevel:
        b=o.modifiers.new("Soft edges","BEVEL"); b.width=min(bevel,min(dims)*.2); b.segments=2
        o.modifiers.new("Weighted normals","WEIGHTED_NORMAL")
    return link(o,col)

def sphere(n,scale,loc,m,col,seg=16):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg,ring_count=10,radius=1,location=loc)
    o=bpy.context.object; o.name=n; o.scale=scale
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    for p in o.data.polygons:p.use_smooth=True
    if m:o.data.materials.append(m)
    return link(o,col)

def cyl(n,r,depth,loc,m,col,verts=16):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts,radius=r,depth=depth,location=loc)
    o=bpy.context.object;o.name=n
    if m:o.data.materials.append(m)
    for p in o.data.polygons:
        if len(p.vertices)<=4:p.use_smooth=True
    b=o.modifiers.new("Edge bevel","BEVEL");b.width=min(.015,r*.25);b.segments=2
    o.modifiers.new("Weighted normals","WEIGHTED_NORMAL")
    return link(o,col)

def rp(cx,cy,x,y,a):
    return (cx+x*math.cos(a)-y*math.sin(a),cy+x*math.sin(a)+y*math.cos(a))

def house(i,s,col,wallm,roofm,wood,trim,glass,brick):
    x,y,w,d,a,h,style=s; p="House_%02d"%i
    z=.10
    box(p+"_Foundation",(w+.16,d+.16,.20),(x,y,z),brick,col,(0,0,a),.035)
    box(p+"_Walls",(w,d,h),(x,y,z+h/2),wallm[style],col,(0,0,a),.035)
    for sx in (-1,1):
        for sy in (-1,1):
            px,py=rp(x,y,sx*(w/2-.07),sy*(d/2-.07),a)
            box(p+"_Corner_%d_%d"%(sx,sy),(.12,.12,h+.02),(px,py,z+h/2),trim,col,(0,0,a),.014)
    fy=-d/2-.055
    dx,dy=rp(x,y,0,fy,a)
    box(p+"_Door",(.70,.10,1.18),(dx,dy,.70),wood,col,(0,0,a),.025)
    for sx in (-1,1):
        px,py=rp(x,y,sx*.39,fy-.045,a)
        box(p+"_DoorJamb_"+str(sx),(.075,.10,1.29),(px,py,.71),trim,col,(0,0,a),.01)
    px,py=rp(x,y,0,fy-.045,a)
    box(p+"_DoorLintel",(.86,.10,.075),(px,py,1.36),trim,col,(0,0,a),.01)
    sphere(p+"_Knob",(.035,.025,.035),rp(x,y,.22,fy-.09,a)+(.72,),trim,col,12)
    for wi,sx in enumerate((-.26,.26)):
        px,py=rp(x,y,sx*w,fy+.02,a); wz=min(1.25,h*.68)
        box(p+"_Window%d_Glass"%wi,(.56,.065,.60),(px,py,wz),glass,col,(0,0,a),.01)
        for side in (-1,1):
            qx,qy=rp(x,y,sx*w+side*.31,fy-.025,a)
            box(p+"_Window%d_Frame%d"%(wi,side),(.045,.075,.68),(qx,qy,wz),trim,col,(0,0,a),.006)
        qx,qy=rp(x,y,sx*w,fy-.025,a)
        box(p+"_Window%d_Sill"%wi,(.68,.10,.06),(qx,qy,wz-.35),trim,col,(0,0,a),.008)
        box(p+"_Window%d_Lintel"%wi,(.68,.10,.06),(qx,qy,wz+.35),trim,col,(0,0,a),.008)
    rise=.68; slope=math.atan2(rise,d/2); sl=math.sqrt((d/2)**2+rise**2)
    for side in (-1,1):
        qx,qy=rp(x,y,0,side*d/4,a)
        box(p+"_Roof_%d"%side,(w+.46,sl+.20,.15),(qx,qy,z+h+rise/2),roofm[style],col,(slope if side<0 else -slope,0,a),.025)
        ex,ey=rp(x,y,0,side*(d/2+.07),a)
        box(p+"_Eave_%d"%side,(w+.56,.13,.17),(ex,ey,z+h+.02),wood,col,(0,0,a),.015)
    qx,qy=rp(x,y,0,0,a)
    box(p+"_Ridge",(w+.5,.13,.14),(qx,qy,z+h+rise+.01),wood,col,(0,0,a),.015)
    cx,cy=rp(x,y,w*.27,d*.12,a)
    box(p+"_Chimney",(.40,.40,.80),(cx,cy,z+h+rise+.35),brick,col,(0,0,a),.03)
    qx,qy=rp(x,y,0,-d/2-.30,a)
    box(p+"_Canopy",(1.35,.55,.12),(qx,qy,1.50),roofm[style],col,(0,0,a),.02)

def build_environment(col):
    walls=[mat("Stucco limestone",(.60,.48,.35)),mat("Stucco sage",(.40,.47,.39)),mat("Stucco sandstone",(.68,.61,.48)),mat("Stucco terracotta",(.56,.35,.27))]
    roofs=[mat("Clay roof",(.31,.105,.065)),mat("Slate roof",(.16,.20,.21)),mat("Red clay roof",(.42,.16,.09)),mat("Dark concrete roof",(.23,.22,.19))]
    wood=mat("Weathered timber",(.17,.105,.065)); trim=mat("Ivory trim",(.79,.72,.59))
    glass=mat("Blue window glass",(.035,.095,.13),.22,.18); brick=mat("Old brick",(.35,.15,.105))
    grass=mat("Olive grass",(.16,.22,.13),.96); asphalt=mat("Dark asphalt",(.105,.12,.12),.93)
    sidewalk=mat("Aged concrete",(.39,.39,.35),.92); curb=mat("Concrete curb",(.48,.46,.40),.9)
    roadline=mat("Road markings",(.78,.75,.63)); iron=mat("Lamp iron",(.075,.095,.09),.38,.72)
    bulb=mat("Warm lamp glass",(1,.62,.23),.25,0,(1,.38,.08)); bark=mat("Tree bark",(.20,.12,.075))
    leaves=[mat("Foliage dark",(.12,.23,.13),.95),mat("Foliage light",(.20,.31,.16),.95)]
    stone=mat("Roadside stone",(.31,.32,.29),.96)
    box("World_Ground",(62,62,.26),(0,0,-.18),grass,col,bevel=0)
    box("Road_EastWest",(58,4.2,.12),(0,0,-.045),asphalt,col,bevel=0)
    box("Road_NorthSouth",(4.2,58,.13),(0,0,-.035),asphalt,col,bevel=0)
    for side in (-1,1):
        for axis in (-1,1):
            box("Sidewalk_H_%d_%d"%(side,axis),(58,.76,.17),(0,axis*2.5,-.005),sidewalk,col,bevel=0)
            box("Curb_H_%d_%d"%(side,axis),(58,.12,.22),(0,axis*2.08,.02),curb,col)
            box("Sidewalk_V_%d_%d"%(side,axis),(.76,58,.17),(axis*2.5,0,-.005),sidewalk,col,bevel=0)
            box("Curb_V_%d_%d"%(side,axis),(.12,58,.22),(axis*2.08,0,.02),curb,col)
    for i,x in enumerate(range(-24,25,4)):box("Road_Dash_%02d"%i,(1.55,.075,.015),(x,0,.025),roadline,col,bevel=0)
    specs=[
    (-10,-8,4.85,4.25,.02,1.62,0),(-4.2,-8,3.65,4.05,-.06,1.22,1),(4.2,-8,4.55,4.15,.15,1.43,2),(10,-8,3.85,5.05,-.03,1.76,3),
    (-10,8,4.25,5.10,-.16,1.48,2),(-4.2,8,4.75,3.80,.04,1.30,3),(4.2,8,3.75,4.65,-.20,1.58,0),(10,8,4.90,4.10,.08,1.38,1),
    (-15,0,4.95,4.35,.24,1.56,3),(15,0,3.95,5.15,-.18,1.66,2),(-10,-16,3.55,4.50,-.08,1.24,1),(10,16,4.65,3.75,.19,1.50,0)]
    for i,s in enumerate(specs):house(i,s,col,walls,roofs,wood,trim,glass,brick)
    lamps=[(-2.8,0),(2.8,0),(0,-3),(0,3),(-6.1,-13),(6.1,-13),(-6.1,13),(6.1,13)]
    for i,(x,y) in enumerate(lamps):
        p="StreetLamp_%02d"%i
        cyl(p+"_Foot",.22,.22,(x,y,.13),iron,col)
        cyl(p+"_Pole",.075,2.50,(x,y,1.43),iron,col)
        cyl(p+"_Collar",.12,.12,(x,y,2.48),iron,col)
        box(p+"_Arm",(.60,.07,.07),(x+.24,y,2.62),iron,col)
        sphere(p+"_Bulb",(.19,.15,.17),(x+.50,y,2.52),bulb,col)
        box(p+"_Cap",(.42,.34,.08),(x+.50,y,2.72),iron,col)
    trees=[(-21,-10,1),(21,-9,1.05),(-21,10,.95),(21,12,1.1),(-17,-19,.9),(17,19,.95),(-2,-21,.9),(2,21,1)]
    for i,(x,y,s) in enumerate(trees):
        p="Tree_%02d"%i
        cyl(p+"_Trunk",.16*s,1.55*s,(x,y,.78*s),bark,col,12)
        sphere(p+"_Canopy",( .78*s,.72*s,.70*s),(x,y,1.72*s),leaves[0],col)
        sphere(p+"_CrownL",(.54*s,.55*s,.62*s),(x-.42*s,y-.08*s,2.08*s),leaves[1],col)
        sphere(p+"_CrownR",(.56*s,.56*s,.64*s),(x+.40*s,y+.10*s,2.10*s),leaves[0],col)
    rng=random.Random(20261225)
    for i in range(16):
        x=rng.choice((-1,1))*rng.uniform(7.5,24); y=rng.choice((-1,1))*rng.uniform(6,24); s=rng.uniform(.18,.42)
        sphere("RoadsideRock_%02d"%i,(s*1.25,s,s*.72),(x,y,s*.45),stone,col,12)
    return list(col.objects)
