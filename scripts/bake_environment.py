"""Bake original Blender environment geometry into the tested native mobile format."""
import bpy, math, random, sys, json, hashlib
from pathlib import Path
from mathutils import Vector
import numpy as np
from PIL import Image
art=Path(sys.argv[sys.argv.index("--")+1]).resolve()
out=art/"Environment";out.mkdir(exist_ok=True)
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"devtools"))
import village_kit as k
rng=random.Random(3703)
k.palette.update({"leaf_dark":((.12,.25,.045,1),.9),"clay":((.54,.23,.10,1),.85),"concrete":((.66,.65,.59,1),.9)})
def banana():
    for i in range(7):k.tube("stem",(0,0,i*.32),(0,0,(i+1)*.32),.15,.14,10)
    for i in range(10):
        a=i*2.399;d=Vector((math.cos(a),math.sin(a),0));side=Vector((-d.y,d.x,0));v=[];f=[]
        for j in range(9):
            t=j/8;p=d*(.10+1.95*t)+Vector((0,0,2.20+.68*math.sin(t*math.pi)-.5*t*t))
            w=.30*math.sin(math.pi*t)+.015
            v.extend([p-side*w-Vector((0,0,.04)),p+Vector((0,0,.06)),p+side*w-Vector((0,0,.04))])
            if j:
                n=(j-1)*3;f.extend([(n,n+3,n+4,n+1),(n+1,n+4,n+5,n+2)])
        k.add_mesh(rng.choice(("leaf","leaf_light","leaf_dark")),v,f)
def tree():
    k.tube("wood",(0,0,0),(0,0,4.5),.30,.14,12)
    for i in range(12):
        a=i*2.399;start=Vector((0,0,rng.uniform(2.2,3.7)));tip=Vector((math.cos(a)*rng.uniform(1,2),math.sin(a)*rng.uniform(1,2),rng.uniform(4.1,5.9)))
        k.tube("wood",start,tip,.075,.02,7)
        for j in range(7):
            b=start.lerp(tip,.3+j*.10);q=a+rng.uniform(-1.4,1.4);end=b+Vector((math.cos(q)*.8,math.sin(q)*.8,.3))
            k.tube("wood",b,end,.016,.005,5)
            for _ in range(12):
                p=b.lerp(end,rng.random());q2=rng.uniform(0,math.tau)
                k.leaf(p,p+Vector((math.cos(q2)*.5,math.sin(q2)*.5,rng.uniform(-.2,.25))),rng.uniform(.09,.17),rng.choice(("leaf","leaf_light","leaf_dark")))
def bush():
    for i in range(28):
        a=rng.uniform(0,math.tau);p=Vector((math.cos(a)*.6,math.sin(a)*.6,rng.uniform(.25,.9)))
        for j in range(6):
            q=rng.uniform(0,math.tau);k.leaf(p*.5,p+Vector((math.cos(q)*.27,math.sin(q)*.27,.15)),.13,rng.choice(("leaf","leaf_light","leaf_dark")))
def fence():
    k.box("stone",(0,0,.20),(3.8,.28,.4))
    for x in (-1.82,1.82):k.box("mortar",(x,0,.65),(.33,.33,1.3));k.box("stone",(x,0,1.33),(.42,.42,.10))
    for i in range(13):k.box("wood",(-1.65+i*.275,0,.83),(.12,.085,.83))
    for z in (.55,1.12):k.box("wood",(0,0,z),(3.6,.12,.08))
def jar():
    prof=[(.01,0),(.24,.03),(.39,.18),(.43,.44),(.36,.71),(.24,.82),(.26,.90),(.20,.92),(.17,.85),(.23,.76),(.31,.55),(.29,.20),(.02,.10)]
    n=20;v=[(r*math.cos(i*math.tau/n),r*math.sin(i*math.tau/n),h) for r,h in prof for i in range(n)]
    f=[(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i) for j in range(len(prof)-1) for i in range(n)];k.add_mesh("clay",v,f)
def pole():
    k.tube("concrete",(0,0,0),(0,0,6),.16,.10,10)
    k.box("wood",(0,0,5.8),(1.4,.09,.10))
    for x in (-.58,0,.58):k.tube("stone",(x,0,5.8),(x,0,6.08),.055,.045,8)
def rice_field():
    k.rice()
def export(name,maker):
    k.groups.clear();maker()
    dest=out/name;dest.mkdir(exist_ok=True);v=[];uv=[];materials=[];triangles=0
    for i,(key,(verts,faces)) in enumerate(k.groups.items()):
        if not faces:continue
        mesh=bpy.data.meshes.new(name+key);mesh.from_pydata(verts,[],faces);mesh.update();mesh.validate();mesh.calc_loop_triangles()
        indices=[];cache={}
        for tri in mesh.loop_triangles:
            normal=tri.normal
            for j in tri.vertices:
                p=mesh.vertices[j].co
                xyz=(p.x,p.z,-p.y);n=(normal.x,normal.z,-normal.y)
                axis=max(range(3),key=lambda a:abs(n[a]))
                st=(xyz[0],xyz[2]) if axis==1 else (xyz[0],xyz[1]) if axis==2 else (xyz[2],xyz[1])
                st=(st[0]/1.3,st[1]/1.3)
                token=tuple(round(x,5) for x in xyz+n+st)
                if token not in cache:cache[token]=len(v);v.append(xyz+n);uv.append(st)
                indices.append(cache[token])
        bpy.data.meshes.remove(mesh)
        if not indices:continue
        color=k.palette[key][0]
        texture="roof" if key.startswith("tile_") else {"stone":"plaster","mortar":"plaster","wood":"wood","concrete":"plaster"}.get(key)
        fn=f"mat{i}.idx";np.asarray(indices,dtype="<u4").tofile(dest/fn)
        triangles+=len(indices)//3
        materials.append({"indices":fn,"count":len(indices),"texture":"@"+texture if texture else None,"color":list(color)})
    assert 0<len(v)<=25000 and 0<triangles<=30000,(name,len(v),triangles)
    np.asarray(v,dtype="<f4").tofile(dest/"idle0.bin");np.asarray(uv,dtype="<f4").tofile(dest/"uv.bin")
    spec={"version":1,"vertexCount":len(v),"triangles":triangles,"materials":materials,"clips":{"idle":{"duration":1,"frames":["idle0.bin"]}}}
    (dest/"mesh.json").write_text(json.dumps(spec))
    print("ENV",name,len(v),triangles,flush=True)
for name,maker in [("roof",k.tiled_roof),("gate",k.gate),("bamboo",k.bamboo),("rice",rice_field),("banana",banana),("tree",tree),("bush",bush),("fence",fence),("jar",jar),("pole",pole)]:export(name,maker)
# Pre-tone-map the real CC0 HDR sky to low-cost cube faces.
try:
    im=bpy.data.images.load(str(art/"sky.hdr"));w,h=im.size
    raw=np.empty(w*h*4,np.float32);im.pixels.foreach_get(raw);raw=raw.reshape(h,w,4)[::-1,:,:3]
    N=512;u=(np.arange(N)+.5)*2/N-1;xx,yy=np.meshgrid(u,u);one=np.ones_like(xx)
    for i,(x,y,z) in enumerate([(one,-yy,-xx),(-one,-yy,xx),(xx,one,yy),(xx,-one,-yy),(xx,-yy,one),(-xx,-yy,-one)]):
        r=np.sqrt(x*x+y*y+z*z);phi=np.arctan2(z,x);theta=np.arccos(np.clip(y/r,-1,1))
        sx=((phi/(2*np.pi)+.5)*w).astype(int)%w;sy=np.minimum(h-1,(theta/np.pi*h).astype(int))
        px=np.maximum(np.nan_to_num(raw[sy,sx],nan=0,posinf=10,neginf=0),0)*.75;px=np.power(px/(1+px),1/2.2)
        Image.fromarray(np.clip(px*255,0,255).astype(np.uint8)).save(out/f"sky{i}.jpg",quality=92)
except Exception as e:print("LDR sky fallback:",repr(e))
manifest={str(p.relative_to(out)):{"bytes":p.stat().st_size,"sha256":hashlib.sha256(p.read_bytes()).hexdigest()} for p in out.rglob("*") if p.is_file() and p.name!="manifest.json"}
(out/"manifest.json").write_text(json.dumps(manifest))
print("Environment",len(manifest),"files",sum(x["bytes"] for x in manifest.values()),flush=True)
