#!/usr/bin/env python3
"""Reproducible production-art bootstrap. Downloads public CC0 PBR maps.
No network is required by the installed game. A failed download fails CI
rather than silently publishing another low-poly package.
"""
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time
from urllib.request import Request, urlopen
from urllib.parse import urlparse

ROOT=Path(__file__).resolve().parent.parent
ART=ROOT/"LangViet"/"Art"
ART.mkdir(parents=True,exist_ok=True)
UA="LangVietSurvival/0.2 (offline game asset build; Powered by Poly Haven)"
TEXTURES={
    "grass":"aerial_grass_rock",
    "road":"asphalt_02",
    "earth":"brown_mud_leaves_01",
    "brick":"red_brick_03",
    "roof":"roof_tiles_14",
    "plaster":"concrete_wall_008",
    "wood":"wood_planks_grey",
    "path":"grass_path_2",
}
def get(url):
    host=urlparse(url).hostname
    if host!="api.polyhaven.com" and not (host and (host.endswith(".polyhaven.com") or host.endswith(".polyhaven.org"))):
        raise ValueError("Unexpected asset host: "+str(host))
    for attempt in range(3):
        try:
            with urlopen(Request(url,headers={"User-Agent":UA}),timeout=75) as response:
                return response.read()
        except Exception:
            if attempt==2: raise
            time.sleep(1+attempt*2)
def metadata(asset):
    return json.loads(get("https://api.polyhaven.com/files/"+asset))
def fetch_file(entry,target):
    md5=entry.get("md5")
    if target.exists() and (not md5 or hashlib.md5(target.read_bytes()).hexdigest()==md5):
        return
    data=get(entry["url"])
    if len(data)<1024: raise ValueError("Empty asset "+str(target))
    if md5 and hashlib.md5(data).hexdigest()!=md5: raise ValueError("Checksum mismatch "+str(target))
    if entry.get("size") and len(data)!=entry["size"]: raise ValueError("Size mismatch "+str(target))
    tmp=target.with_suffix(target.suffix+".part")
    tmp.write_bytes(data); tmp.replace(target)
    print(target.name,len(data),flush=True)
def select_map(data, asset, aliases):
    lookup={str(k).casefold():v for k,v in data.items()}
    for alias in aliases:
        channel=lookup.get(alias.casefold())
        if not isinstance(channel,dict):
            continue
        for resolution in ("2k","4k","8k"):
            entry=channel.get(resolution,{})
            if not isinstance(entry,dict):
                continue
            for fmt in ("jpg","jpeg"):
                file=entry.get(fmt)
                if isinstance(file,dict) and file.get("url"):
                    return file
    raise ValueError(f"{asset}: no suitable 2K+ JPEG for {aliases}; API keys: {sorted(data)}")
def texture(item):
    name,asset=item
    d=metadata(asset)
    print(f"Poly Haven {name}: {asset}, available maps={sorted(d)}",flush=True)
    channels=[("diff",("Diffuse","diff","Albedo","BaseColor")),
              ("nor",("nor_gl","NormalGL")),
              ("rough",("Rough","rough","Roughness"))]
    for dest,aliases in channels:
        entry=select_map(d,asset,aliases)
        fetch_file(entry,ART/(name+"_"+dest+".jpg"))
def character(name,detail,gender,seed,muscle):
    target=ART/(name+".glb")
    if target.exists() and target.stat().st_size>100000: return
    work=ROOT/"build_art"/name
    work.mkdir(parents=True,exist_ok=True)
    params={"kind":"ara-character","version":1,"preset":"The Soldier","params":{
        "name":name,"seed":seed,"gender":gender,"age":0.54,"asian":1,"african":0,"caucasian":0,
        "muscle":muscle,"weight":0.48,"height":0.51,"skin":"auto",
        "eyes":"darkbrown","hair":"buzz","facialHair":"none",
    }}
    spec=work/"character.json"; spec.write_text(json.dumps(params),encoding="utf-8")
    subprocess.run(["npx","-y","ara3d@0.28.0","export","--params",str(spec),
                    "--detail",detail,"--formats","glb","--weapon","rifle",
                    "--animations","idle,walk,run,shooter","--out",str(work)],check=True)
    models=list(work.glob("*.glb"))
    if len(models)!=1: raise RuntimeError("Expected one character GLB, found "+str(models))
    shutil.copy2(models[0],target)
    if target.read_bytes()[:4]!=b"glTF": raise ValueError("Invalid GLB "+name)
    print(target.name,target.stat().st_size,flush=True)
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
    list(pool.map(texture,TEXTURES.items()))
sky=metadata("kloppenheim_06_puresky")
fetch_file(sky["hdri"]["2k"]["hdr"],ART/"sky.hdr")
character("hero","high",1,1701,.65)
character("bot_a","low",1,1702,.55)
character("bot_b","low",0,1703,.48)
required=[name+"_"+k+".jpg" for name in TEXTURES for k in ("diff","nor","rough")]+["sky.hdr","hero.glb","bot_a.glb","bot_b.glb"]
manifest={n:{"bytes":(ART/n).stat().st_size,"sha256":hashlib.sha256((ART/n).read_bytes()).hexdigest()} for n in required}
(ART/"manifest.json").write_text(json.dumps(manifest,indent=2))
(ART/"CREDITS.txt").write_text(
    "Powered by Poly Haven — https://polyhaven.com — CC0 1.0.\n"
    "Characters generated by Ara 3D Gen (MIT) using MakeHuman CC0 assets.\n"
    "Motion capture from the CMU Graphics Lab Motion Capture Database (mocap.cs.cmu.edu), "
    "created with funding from NSF EIA-0196217. Free for use in products, no standalone resale.\n"
    "GLTFKit2 by Warren Moore, MIT; see project THIRD_PARTY.md.\n",encoding="utf-8")
shutil.copy2(ROOT/"licenses"/"GLTFKit2.txt", ART/"GLTFKit2-LICENSE.txt")
print("Art package:",sum(x["bytes"] for x in manifest.values()),"bytes,",len(manifest),"verified files")
