"""Original modular environment kit. Run in Blender background mode.
Meshes are combined by material, with real roof-tile geometry and bevels.
This starter kit is independent of the current iOS game build.
"""
import bpy
import math
import random
import sys
from pathlib import Path
from mathutils import Vector, Matrix, Quaternion
from collections import defaultdict

OUT=Path(sys.argv[sys.argv.index("--")+1])
OUT.mkdir(parents=True,exist_ok=True)
rng=random.Random(27341)
groups=defaultdict(lambda: ([],[]))
palette={
    "stone":((.39,.36,.31,1),.85),
    "mortar":((.63,.60,.51,1),.92),
    "wood":((.19,.105,.057,1),.85),
    "tile_dark":((.26,.075,.036,1),.83),
    "tile_mid":((.43,.13,.055,1),.88),
    "tile_light":((.52,.19,.09,1),.86),
    "moss":((.14,.21,.075,1),.96),
    "stem":((.25,.34,.105,1),.78),
    "node":((.18,.23,.075,1),.85),
    "leaf":((.15,.31,.055,1),.86),
    "leaf_light":((.26,.40,.095,1),.80),
    "soil":((.23,.17,.105,1),.95),
}
def add_mesh(key, vertices, faces):
    vv,ff=groups[key]
    base=len(vv)
    vv.extend(vertices)
    ff.extend(tuple(base+i for i in f) for f in faces)
def box(key,pos,size,angle=0):
    x,y,z=size
    rot=Matrix.Rotation(angle,3,'Y')
    coords=[(-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1),(-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)]
    p=Vector(pos)
    verts=[tuple(p+rot@Vector((a*x/2,b*y/2,c*z/2))) for a,b,c in coords]
    add_mesh(key,verts,[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)])
def tube(key,start,end,r1,r2,n=10):
    a,b=Vector(start),Vector(end)
    axis=(b-a).normalized()
    side=axis.cross(Vector((0,0,1)))
    if side.length<.001: side=axis.cross(Vector((1,0,0)))
    side.normalize(); up=axis.cross(side).normalized()
    vertices=[]
    for p,r in [(a,r1),(b,r2)]:
        for i in range(n):
            t=2*math.pi*i/n
            vertices.append(tuple(p+r*(side*math.cos(t)+up*math.sin(t))))
    faces=[tuple(reversed(range(n))),tuple(range(n,2*n))]
    faces.extend((i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n))
    add_mesh(key,vertices,faces)
def leaf(start,end,width,key):
    a,b=Vector(start),Vector(end)
    d=b-a
    side=d.cross(Vector((0,0,1)))
    if side.length<.001: side=Vector((1,0,0))
    side.normalize()
    mid=a+d*.48
    tip=a+d*.8+Vector((0,0,width*.45))
    add_mesh(key,[tuple(a),tuple(mid-side*width),tuple(tip),tuple(mid+side*width),tuple(b)],[(0,1,2),(0,2,3),(1,4,2),(2,4,3)])
def roof(width,depth,height,rise):
    # Roof ridge along Y, two slopes, overlapping terracotta tiles.
    half=width/2
    slope=math.atan2(rise,half)
    slant=math.hypot(rise,half)
    rows=max(3,int(slant/.38)); cols=max(3,int(depth/.38))
    for side in (-1,1):
        for row in range(rows):
            u=(row+.5)/rows
            for col in range(cols):
                yy=-depth/2+(col+.5)*depth/cols
                x=side*u*half
                z=height+rise*(1-u)
                key=rng.choice(["tile_dark","tile_mid","tile_mid","tile_light"])
                box(key,(x,yy,z),(slant/rows*1.22,depth/cols*1.11,.052),side*slope)
        box("wood",(side*half,0,height-.045),(.12,depth+.1,.14))
    for i in range(cols):
        yy=-depth/2+(i+.5)*depth/cols
        tube("tile_mid",(0,yy-depth/cols*.55,height+rise+.06),(0,yy+depth/cols*.55,height+rise+.06),.12,.12,10)
def gate():
    for x in (-2.05,2.05):
        box("stone",(x,0,.16),(.9,.90,.32))
        box("mortar",(x,0,.37),(.71,.72,.14))
        for i in range(12):
            z=.52+i*.232
            box("stone",(x,0,z),(.57,.57,.222))
            if i in (2,7,10):
                box("mortar",(x,0,z+.115),(.65,.65,.075))
        box("mortar",(x,0,3.31),(.83,.82,.22))
        box("wood",(x,0,3.55),(.64,.64,.3))
    box("wood",(0,0,3.70),(4.7,.54,.35))
    box("mortar",(0,0,4.01),(4.8,1.0,.27))
    roof(2.15,5.35,4.23,.85)
    # Rotate the roof as a unit around Z to align its ridge across the entrance.
    # Only tile and roof-edge material geometry is rotated; the gate beam stays.
    for key in ("tile_dark","tile_mid","tile_light"):
        v,f=groups[key]
        v[:]=[(-y,x,z) for x,y,z in v]
    box("wood",(0,-.32,3.36),(2.3,.12,.37))
    for _ in range(38):
        x=rng.choice((-2.05,2.05))+rng.uniform(-.25,.25)
        box("moss",(x,-.291,rng.uniform(.15,.65)),(rng.uniform(.025,.09),.016,rng.uniform(.03,.12)))
def tiled_roof():
    roof(7.6,6.3,0.05,1.65)
def bamboo():
    for k in range(7):
        x,y=rng.uniform(-.38,.38),rng.uniform(-.38,.38)
        h=rng.uniform(4.2,6.3)
        lean=(rng.uniform(-.58,.58),rng.uniform(-.58,.58))
        steps=12
        for s in range(steps):
            a=s/steps; b=(s+1)/steps
            pa=(x+lean[0]*a*a,y+lean[1]*a*a,h*a)
            pb=(x+lean[0]*b*b,y+lean[1]*b*b,h*b)
            r=.052*(1-a*.60)
            tube("stem",pa,pb,r,r*.96,10)
            ring=(pa[0],pa[1],pa[2]+.025)
            tube("node",pa,ring,r*1.10,r*1.09,10)
            if s>=5 and s%2==1:
                for t in range(3):
                    theta=rng.uniform(0,math.tau)
                    branch=Vector(pa)+Vector((math.cos(theta)*.65,math.sin(theta)*.65,.25))
                    tube("stem",pa,branch,.014,.006,6)
                    for j in range(5):
                        base=Vector(pa).lerp(branch,.30+j*.13)
                        theta2=theta+rng.uniform(-1.2,1.2)
                        tip=base+Vector((math.cos(theta2)*rng.uniform(.18,.42),math.sin(theta2)*.33,rng.uniform(-.15,.12)))
                        leaf(base,tip,.042,rng.choice(("leaf","leaf_light")))
def rice():
    box("soil",(0,0,-.025),(2,2,.05))
    for i in range(8):
        for j in range(8):
            x=-.875+i*.25+rng.uniform(-.035,.035)
            y=-.875+j*.25+rng.uniform(-.035,.035)
            for blade in range(7):
                a=rng.uniform(0,math.tau)
                height=rng.uniform(.27,.51)
                tip=(x+math.cos(a)*.14,y+math.sin(a)*.14,height)
                leaf((x,y,.006),tip,.018,rng.choice(("leaf","leaf_light")))
def export(name,maker):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    groups.clear()
    maker()
    for key,(verts,faces) in groups.items():
        if not verts: continue
        mesh=bpy.data.meshes.new(key)
        mesh.from_pydata(verts,[],faces); mesh.update()
        mesh.validate(verbose=False)
        obj=bpy.data.objects.new(key,mesh); bpy.context.collection.objects.link(obj)
        material=bpy.data.materials.new(key); material.use_nodes=True
        shader=material.node_tree.nodes.get("Principled BSDF")
        shader.inputs["Base Color"].default_value=palette[key][0]
        shader.inputs["Roughness"].default_value=palette[key][1]
        material.diffuse_color=palette[key][0]
        mesh.materials.append(material)
        bpy.context.view_layer.objects.active=obj;obj.select_set(True)
        if key in ("stone","mortar","wood","tile_dark","tile_mid","tile_light"):
            bevel=obj.modifiers.new("Edge wear","BEVEL");bevel.width=.008;bevel.segments=1
            bpy.ops.object.modifier_apply(modifier=bevel.name)
        obj.select_set(False)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+".glb")),export_format="GLB")
    print("Exported", name, flush=True)
if __name__=="__main__":
    for name,maker in [("village_gate",gate),("terracotta_roof",tiled_roof),("bamboo_cluster",bamboo),("rice_patch",rice)]:
        export(name,maker)
