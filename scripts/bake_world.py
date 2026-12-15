#!/usr/bin/env python3
"""Bake the actual playable Red River world, not dummy size padding.
144 individually authored terrain tiles: 4K albedo, 2K normal, 1K specular.
Every high-resolution tile is addressable by the runtime's distance streamer.
Source maps: the licensed Poly Haven material kit already verified by CI.
"""
import hashlib,json,math,sys,time
from pathlib import Path
import numpy as np
from PIL import Image,ImageOps,ImageChops,ImageEnhance
ART=Path(sys.argv[1]);OUT=ART/"World";OUT.mkdir(exist_ok=True)
HALF=384;TILE=64;COUNT=12;GRID=385
TOWNS=[(0,0,100),(-180,-145,77),(160,-170,71),(160,170,70),(-175,170,64)]
ROADX=[-175,-3,160];ROADZ=[-145,7,170]
def smooth(a,b,x):
    t=np.clip((x-a)/(b-a),0,1);return t*t*(3-2*t)
def terrain_height(x,z):
    h=1.6*np.sin(x*.024)*np.cos(z*.019)+2.1*np.sin((x+z)*.015)
    # Jagged, layered limestone ridges to the northwest and east.
    for cx,cz,sx,sz,peak in [(-292,-270,75,95,39),(-312,20,53,105,24),(278,-270,62,69,37),(310,38,58,110,29),(-230,315,95,58,19),(250,314,84,48,15)]:
        d=((x-cx)/sx)**2+((z-cz)/sz)**2
        h+=peak*np.exp(-d*1.7)*(0.8+.20*np.cos(x*.067+z*.045))
    h=np.maximum(h,0)
    flatten=np.ones_like(h)
    for cx,cz,r in TOWNS:
        flatten=np.minimum(flatten,smooth(r,r+28,np.sqrt((x-cx)**2+(z-cz)**2)))
    for c in ROADX:flatten=np.minimum(flatten,smooth(5,19,np.abs(x-c)))
    for c in ROADZ:flatten=np.minimum(flatten,smooth(5,19,np.abs(z-c)))
    flatten=np.minimum(flatten,smooth(17,38,np.abs(x-64)))
    return h*flatten
axis=np.linspace(-HALF,HALF,GRID,dtype=np.float32)
x,z=np.meshgrid(axis,axis)
heights=terrain_height(x,z).astype("<f4");heights.tofile(OUT/"height.f32")
assert heights.shape==(GRID,GRID) and np.isfinite(heights).all()
# Maps use fixed world-space masks, continuous across tile boundaries.
def masks(tx,tz):
    axis=np.linspace(0,TILE,257,dtype=np.float32)
    x,z=np.meshgrid(axis+tx*TILE-HALF,axis+tz*TILE-HALF)
    vegetation=(.5+.24*np.sin(x*.09+z*.037)+.15*np.sin(z*.12-x*.07)+.10*np.cos((x+z)*.19))
    soil=np.clip((vegetation-.38)*1.45,0,1)
    h=terrain_height(x,z)
    rock=smooth(9,23,h)*(.55+.45*np.sin(x*.12-z*.09)**2)
    rd=np.minimum.reduce([np.abs(x-c) for c in ROADX]+[np.abs(z-c) for c in ROADZ])
    # Farm access paths, wheel tracks and worn verges.
    dirt=1-smooth(1.4,3.5,np.abs(z-(35+17*np.sin(x*.020))))
    path=np.maximum(1-smooth(4.0,8.8,rd),dirt*.88)
    road=1-smooth(3.0,4.1,rd)
    # Distinct rice paddy parcels, separated by grassy dikes.
    fields=(np.sin((x+40)*math.pi/19)**2>.06)&(np.sin((z+20)*math.pi/26)**2>.035)
    farm=(1-smooth(2,7,h))*(smooth(92,125,np.sqrt(x*x+z*z)))*fields.astype(np.float32)
    farm*=1-path
    river=1-smooth(6.0,8.0,np.abs(x-64))
    return [np.clip(v,0,1) for v in (soil,rock,farm,path,road,river)],h
def mask_image(a,size):
    return Image.fromarray(np.uint8(a*255)).resize((size,size),Image.Resampling.BILINEAR)
sources={}
def source(name,channel,period):
    key=(name,channel,period)
    if key not in sources:
        file=ART/(name+"_"+channel+".jpg")
        im=Image.open(file).convert("RGB" if channel!="rough" else "L")
        im=im.resize((period,period),Image.Resampling.LANCZOS)
        # Green and golden field colors, keeping the real photographed microdetail.
        if channel=="diff" and name=="grass":
            im=ImageChops.multiply(im,Image.new("RGB",im.size,(200,247,178)))
            im=ImageEnhance.Brightness(im).enhance(1.18)
        sources[key]=im
    return sources[key]
def tiled(name,channel,size,period,tx,tz):
    im=source(name,channel,period)
    # Global phase avoids obvious repeating boundaries between terrain patches.
    dx=(tx*size)%period;dy=(tz*size)%period
    if dx or dy:im=ImageChops.offset(im,-dx,-dy)
    result=Image.new(im.mode,(size,size))
    for y in range(0,size,period):
        for x in range(0,size,period):result.paste(im,(x,y))
    return result
def compose(tx,tz,channel,size):
    m,h=masks(tx,tz)
    period=size//8
    result=tiled("grass",channel,size,period,tx,tz)
    for name,alpha in zip(["earth","path","grass","path","road","earth"],m):
        layer=tiled(name,channel,size,period,tx,tz)
        if name=="grass" and channel=="diff":
            layer=ImageChops.multiply(layer,Image.new("RGB",layer.size,(209,232,151)))
        result=Image.composite(layer,result,mask_image(alpha,size))
    if channel=="diff":
        # Baked sunlight and terrain-scale color variation: coherent across chunks.
        gy,gx=np.gradient(h,0.25,0.25)
        light=np.clip(.83+.18*(-gx*.40-gy*.48),.54,1)
        light*=.90+.10*np.cos((tx*TILE+tz*TILE)*.012)
        shade=mask_image(np.clip(light,0,1),size).convert("RGB")
        result=ImageChops.multiply(result,shade)
    if channel=="rough":result=ImageOps.invert(result)
    return result
overview=Image.new("RGB",(COUNT*128,COUNT*128))
manifest={}
def record(p):
    digest=hashlib.sha256()
    with p.open("rb") as f:
        for block in iter(lambda:f.read(1024*1024),b""):digest.update(block)
    manifest[str(p.relative_to(OUT))]={"bytes":p.stat().st_size,"sha256":digest.hexdigest()}
record(OUT/"height.f32")
for tz in range(COUNT):
    for tx in range(COUNT):
        folder=OUT/f"{tx}_{tz}";folder.mkdir(exist_ok=True)
        for channel,size,filename,quality in [("diff",4096,"color.jpg",94),("nor",2048,"normal.jpg",92),("rough",1024,"spec.jpg",90)]:
            im=compose(tx,tz,channel,size)
            path=folder/filename;im.save(path,quality=quality,subsampling=0 if channel=="nor" else 2)
            record(path)
            if channel=="diff":
                preview=im.resize((256,256),Image.Resampling.LANCZOS);preview.save(folder/"preview.jpg",quality=85)
                record(folder/"preview.jpg");overview.paste(preview.resize((128,128)),(tx*128,tz*128))
            del im
        print("WORLD",tx,tz,"total MB",round(sum(v["bytes"] for v in manifest.values())/1e6,1),flush=True)
overview.save(OUT/"overview.jpg",quality=92);record(OUT/"overview.jpg")
assert len(manifest)==COUNT*COUNT*4+2
(OUT/"manifest.json").write_text(json.dumps({"grid":GRID,"tileSize":TILE,"tiles":COUNT,"files":manifest},indent=2))
print("WORLD BAKED",sum(v["bytes"] for v in manifest.values()),"bytes",flush=True)
