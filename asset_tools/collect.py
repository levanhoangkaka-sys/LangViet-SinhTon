#!/usr/bin/env python3
"""Download a curated redistributable CC0 collection. No private login or paid API."""
import concurrent.futures,hashlib,html,http.cookiejar,io,json,os,re,struct,sys,time,zipfile
from pathlib import Path,PurePosixPath
from urllib.parse import urljoin,urlparse,urlencode,unquote
from urllib.request import Request,build_opener,HTTPCookieProcessor,urlopen
ROOT=Path(sys.argv[1]).resolve()
for d in ['00_docs','00_licenses','01_characters','02_skins','02_gear','03_animations','04_weapons','04_items','05_vehicles','06_environment','07_ui','08_audio','09_pbr','10_vfx']:
    (ROOT/d).mkdir(parents=True,exist_ok=True)
RECORDS=[];FAILURES=[];SEEN={}
UA='LangVietSurvivalAssets/1.0 (curated CC0 downloads; Powered by Poly Haven)'
def fetch(url,data=None,opener=None,headers=None):
    for attempt in range(3):
        try:
            req=Request(url,data=data,headers={'User-Agent':UA,**(headers or {})})
            with (opener.open(req,timeout=100) if opener else urlopen(req,timeout=100)) as r:
                buf=r.read(350_000_001)
            if len(buf)>350_000_000: raise ValueError('File exceeds curated per-file size limit')
            return buf
        except Exception:
            if attempt==2:raise
            time.sleep(2+attempt*3)
def js(url):return json.loads(fetch(url))
def save(rel,data,sourceId,url=None,expected=None):
    digest=hashlib.sha256(data).hexdigest()
    if expected and digest!=expected:raise ValueError('SHA256 mismatch '+rel)
    p=ROOT/rel;p.parent.mkdir(parents=True,exist_ok=True)
    # Reuse exact duplicates via manifest aliases. Never break internal glTF dependencies.
    if digest in SEEN and p.suffix.lower() in ['.glb','.ogg','.wav','.mp3']:
        RECORDS.append({'path':rel,'alias_of':SEEN[digest],'sourceId':sourceId,'sha256':digest,'bytes':len(data),'url':url})
        return SEEN[digest]
    p.write_bytes(data);SEEN[digest]=rel
    RECORDS.append({'path':rel,'sourceId':sourceId,'sha256':digest,'bytes':len(data),'url':url})
    return rel
def run(label,fn):
    try:return fn()
    except Exception as e:
        FAILURES.append({'source':label,'error':str(e)})
        print('DOWNLOAD_FAILED',label,type(e).__name__,str(e)[:220],flush=True)
def extract(data,folder,sourceId,allow=None):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        bad=z.testzip()
        if bad:raise ValueError('Corrupt ZIP '+bad)
        files=[i for i in z.infolist() if not i.is_dir()]
        if sum(i.file_size for i in files)>900_000_000:raise ValueError('Archive expands over limit')
        count=0
        for i in files:
            parts=PurePosixPath(i.filename.replace('\\','/')).parts
            if '..' in parts or i.filename.startswith('/') or any(p.startswith('.') for p in parts):continue
            if allow and not allow(i.filename):continue
            rel=folder+'/'+str(PurePosixPath(*parts))
            save(rel,z.read(i),sourceId);count+=1
        if not count:raise ValueError('No allowed asset files in ZIP')
        print('EXTRACTED',sourceId,count,'files',flush=True)
        return [i.filename for i in files]
SOURCES={
 'tevy':{'author':'tevy','license':'CC0-1.0','source':'https://tevy.dev/models','license_url':'https://tevy.dev/docs','evidence':'Everything is CC0; self-hosting and modification permitted. Individual metadata carries CC0-1.0 and file checksums.'},
 'polyhaven':{'author':'Poly Haven and credited contributing artists','license':'CC0-1.0','source':'https://polyhaven.com','license_url':'https://polyhaven.com/license','evidence':'All downloadable assets are CC0. Powered by Poly Haven.'},
 'ara-cc0':{'author':'Josh Ola / Ara contributors; MakeHuman: Data Collection AB, Joel Palmius, Jonas Hauquier','license':'CC0-1.0; MIT for generator and procedural animation code','source':'https://github.com/TuriaArt/3d-gen-TU/tree/3d78dcad462feeeb64db7fe667a7c34105a10a45','license_url':'https://github.com/TuriaArt/3d-gen-TU/blob/3d78dcad462feeeb64db7fe667a7c34105a10a45/scripts/ASSETS_LICENSE.txt','evidence':'Pinned procedural-only fork; no CMU or Mixamo downloads.'},
 'mint-parachute':{'author':'Mint','license':'CC0-1.0','source':'https://mint.gg/free-3d-models/ram-air-skydiving-parachute','license_url':'https://mint.gg/free-3d-models/ram-air-skydiving-parachute','evidence':'Maker dedicates mesh and embedded textures to CC0; existing download, no generation credits used. AI-generated static prop.'},
 'original-project':{'author':'Lang Viet Sinh Ton project','license':'CC0-1.0','source':'https://github.com/levanhoangkaka-sys/LangViet-SinhTon/tree/assets-collection-20261216/asset_tools','evidence':'Original generated sample layouts and assembly; underlying third-party licenses retained.'}
}
wanted={
'02_gear':['hiking-backpack','canvas-backpack-bedroll'],
'04_weapons':['assault-rifle','service-pistol','pump-shotgun','ammo-can','tactical-flashlight'],
'04_items':['first-aid-kit','water-bottle','energy-drink-can'],
'05_vehicles':['family-sedan','pickup-truck','suv','sport-motorcycle','motor-scooter','military-transport'],
'06_environment/buildings':['village-house','village-shop','abandoned-warehouse','abandoned-fuel-station','apartment-room','adobe-house'],
'06_environment/modular':['interior-door-wall-2-m','interior-partition-wall-1-m','interior-partition-wall-2-m','interior-wall-corner-post','interior-arch-wall-2-m','oak-interior-staircase','wooden-interior-door'],
'06_environment/nature':['bamboo-clump','young-bamboo-clump','banana-plant','grass-clump','granite-boulder','broken-granite-boulder','limestone-boulder-small'],
}
catalog=js('https://tevy.dev/models.json')
models=catalog['models'];lookup={m['slug']:m for m in models if not m.get('deprecated')}
# Supplement carefully scoped useful categories, with strict caps rather than a full site mirror.
for folder,pattern,cap in [
('06_environment/modular',r'^(?:timber|plaster|brick).*(?:wall|floor|roof|window)',8),
('06_environment/roads',r'^(?:road-|asphalt-road|street-lamp|rural-bus-stop|concrete-barrier)',7),
('06_environment/furniture',r'^(?:wooden-table|wooden-chair|fabric-armchair|painted-bookshelf|single-bed|dining-table|kitchen-cabinet|sofa)',7),
('06_environment/nature',r'^(?:palm-tree|mango-tree|oak-tree|aspen|bracken-fern|fern-|shrub-)',5),
('02_gear',r'^(?:combat-helmet|tactical-vest|ballistic-|military-helmet)',3),
('04_items',r'^(?:bandage|medical|energy-drink|water-bottle)',3),
('04_weapons/accessories',r'^(?:scope|rifle-scope|red-dot|suppressor|bullet|cartridge|grenade|smoke-grenade)',6)
]:
    extra=[m['slug'] for m in models if re.search(pattern,m['slug']) and not m.get('deprecated')][:cap]
    wanted.setdefault(folder,[]).extend(x for x in extra if x not in wanted.get(folder,[]))
selected=[];missing=[]
for folder,slugs in wanted.items():
    for slug in dict.fromkeys(slugs):
        if slug in lookup:selected.append((folder,lookup[slug]))
        else:missing.append(slug)
(ROOT/'00_docs/tevy-selected-metadata.json').write_text(json.dumps([m for _,m in selected],indent=2))
(ROOT/'00_docs/catalog-gaps.json').write_text(json.dumps(missing,indent=2))
def model(task):
    folder,m=task
    if m.get('license')!='CC0-1.0':raise ValueError('Unapproved license '+m['slug'])
    for f in m['files']:
        if f.get('lod',0)>2:continue
        url=urljoin('https://tevy.dev',f['path'])
        data=fetch(url)
        if len(data)!=f['bytes'] or data[:4]!=b'glTF':raise ValueError('Bad GLB size/header '+url)
        save(folder+'/'+m['slug']+'/LOD'+str(f.get('lod',0))+'.glb',data,'tevy',url,f.get('sha256'))
    print('MODEL_OK',m['slug'],flush=True)
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
    list(pool.map(lambda t:run(t[1]['slug'],lambda:model(t)),selected))
print('TEVY_DONE',len(selected),'models',flush=True)
# Use original 2K PBR files, normal maps in OpenGL convention and separate roughness.
textures=['aerial_grass_rock','asphalt_02','brown_mud_leaves_01','red_brick_03','roof_tiles_14','concrete_wall_008','wood_planks_grey','grass_path_2','rusty_metal_04']
def texture(asset):
    meta=js('https://api.polyhaven.com/files/'+asset)
    for channel,aliases in [('basecolor',['Diffuse','diff','BaseColor']),('normal',['nor_gl','NormalGL']),('roughness',['Rough','rough','Roughness'])]:
        node=next((meta[k] for k in meta if k.lower() in [a.lower() for a in aliases]),None)
        if not node:raise ValueError('Required PBR channel missing: '+channel)
        entry=next((node[r][fmt] for r in ['2k','1k'] for fmt in ['jpg','png'] if fmt in node.get(r,{})),None)
        if not entry:raise ValueError('No 1K/2K map')
        data=fetch(entry['url'])
        if entry.get('md5') and hashlib.md5(data).hexdigest()!=entry['md5']:raise ValueError('MD5 mismatch')
        save('09_pbr/'+asset+'/'+channel+Path(urlparse(entry['url']).path).suffix,data,'polyhaven',entry['url'])
    print('PBR_OK',asset,flush=True)
for a in textures:run('polyhaven:'+a,lambda a=a:texture(a))
for a in ['kloppenheim_06_puresky','overcast_soil_puresky']:
    def sky(a=a):
        meta=js('https://api.polyhaven.com/files/'+a);entry=meta['hdri']['2k']['hdr'];data=fetch(entry['url'])
        if entry.get('md5') and hashlib.md5(data).hexdigest()!=entry['md5']:raise ValueError('HDR checksum')
        save('10_vfx/lighting/'+a+'.hdr',data,'polyhaven',entry['url'])
    run('sky:'+a,sky)
def itch(page,sourceId,folder,name_pattern,extensions):
    cj=http.cookiejar.CookieJar();op=build_opener(HTTPCookieProcessor(cj))
    s=fetch(page,opener=op).decode()
    if not re.search(r'CC0|Creative Commons Zero',s,re.I):raise ValueError('Page lacks expected CC0 declaration')
    tok=re.search(r'<meta[^>]*name="csrf_token"[^>]*(?:value|content)="([^"]+)"',s)
    if not tok:raise ValueError('No anonymous download token')
    r=json.loads(fetch(page+'/download_url',urlencode({'csrf_token':tok.group(1)}).encode(),op,{'Referer':page,'X-Requested-With':'XMLHttpRequest'}))
    durl=r.get('url')
    if not durl:raise ValueError('No free download offered')
    s2=fetch(durl,opener=op).decode()
    tok2=re.search(r'<meta[^>]*name="csrf_token"[^>]*(?:value|content)="([^"]+)"',s2)
    rows=re.findall(r'data-upload_id="(\d+)"(.{0,1800}?)</div></div>',s2)
    rows=[(uid,row) for uid,row in rows if re.search(name_pattern,html.unescape(row),re.I)]
    if not rows:raise ValueError('No matching free file')
    uid=rows[0][0]
    payload=urlencode({'csrf_token':tok2.group(1) if tok2 else tok.group(1),'key':urlparse(durl).path.rsplit('/',1)[-1]}).encode()
    res=json.loads(fetch(page+'/file/'+uid,payload,op,{'Referer':durl,'X-Requested-With':'XMLHttpRequest'}))
    if not res.get('url'):raise ValueError('No file URL')
    data=fetch(res['url'],opener=op)
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        names=z.namelist();print('ITCH_CONTENTS',sourceId,names[:25],flush=True)
        candidates=[n for n in names if n.lower().endswith(extensions)]
        # Avoid engine-specific duplicates. Prefer one GLB set; otherwise one FBX set.
        if '.glb' in extensions and any(n.lower().endswith('.glb') for n in candidates):
            candidates=[n for n in candidates if n.lower().endswith('.glb')]
            godot=[n for n in candidates if 'godot' in n.lower()]
            if godot:candidates=godot
            non_root=[n for n in candidates if not re.search(r'with.?root|root.?motion|rootmotion',n,re.I)]
            if non_root:candidates=non_root
        keep=set(candidates)
        if not keep:raise ValueError('No expected model/audio formats')
        extract(data,folder,sourceId,lambda n:n in keep or bool(re.search(r'(?:licen[sc]e|readme|credit).*\.txt$',n,re.I)))
    SOURCES[sourceId]={'author':'Quaternius / Gonzalo Furnier' if 'quaternius' in page else 'Stein Games','license':'CC0-1.0','source':page,'license_url':page,'evidence':'Free download only; author page explicitly identifies the asset license as CC0.'}
for slug,key in [('universal-animation-library','ual1'),('universal-animation-library-2','ual2')]:
    page='https://quaternius.itch.io/'+slug
    run(key,lambda page=page,key=key:itch(page,key,'03_animations/'+key,r'\[Standard\]',('.glb','.fbx')))
def kenney(slug,folder,extensions):
    page='https://kenney.nl/assets/'+slug;s=fetch(page).decode()
    if 'CC0' not in s:raise ValueError('No CC0 license on author page')
    links=re.findall(r'href=["\']([^"\']+)["\']',s)
    links=[urljoin(page,html.unescape(l)) for l in links if '.zip' in l.lower()]
    if not links:
        follow=[urljoin(page,html.unescape(l)) for l in re.findall(r'(?:data-download|data-url|data-src)=["\']([^"\']+)["\']',s)]
        links=[l for l in follow if '.zip' in l.lower()]
    if not links:raise ValueError('No direct ZIP link on author page')
    data=fetch(links[0])
    extract(data,folder,'kenney-'+slug,lambda n:n.lower().endswith(extensions) or bool(re.search(r'(?:licen[sc]e|readme|credit).*\.txt$',n,re.I)))
    SOURCES['kenney-'+slug]={'author':'Kenney','license':'CC0-1.0','source':page,'license_url':page,'evidence':'Asset page and included license identify CC0.'}
for slug,folder,ext in [('impact-sounds','08_audio/footsteps_impacts',('.ogg','.wav')),('interface-sounds','08_audio/interface',('.ogg','.wav')),('ui-pack','07_ui/kenney_elements',('.png','.svg','.xml')),('particle-pack','10_vfx/particles',('.png',))]:
    run('kenney:'+slug,lambda slug=slug,folder=folder,ext=ext:kenney(slug,folder,ext))
def oga(slug,key,folder):
    page='https://opengameart.org/content/'+slug;s=fetch(page).decode()
    if not re.search(r'CC0|publicdomain/zero',s,re.I):raise ValueError('CC0 license not present')
    author=re.search(r'/users/[^"]+">([^<]+)</a>',s)
    links=re.findall(r'href=["\']([^"\']+)["\']',s)
    links=list(dict.fromkeys(urljoin(page,html.unescape(l)) for l in links if '/sites/default/files/' in l and re.search(r'\.(zip|wav|ogg|mp3)(?:\?|$)',l,re.I)))
    if not links:raise ValueError('No audio download')
    for l in links[:4]:
        data=fetch(l);name=Path(unquote(urlparse(l).path)).name
        if name.lower().endswith('.zip'):extract(data,folder,key,lambda n:n.lower().endswith(('.wav','.ogg','.mp3','.txt')))
        else:save(folder+'/'+name,data,key,l)
    SOURCES[key]={'author':html.unescape(author.group(1)) if author else 'See original author page','license':'CC0-1.0','source':page,'license_url':page,'evidence':'License marker checked on original asset page.'}
for slug,key,folder in [('the-free-firearm-sound-library','oga-firearms','08_audio/weapons'),('racing-car-engine-sound-loops','oga-car-engine','08_audio/vehicles'),('forest-ambience','oga-forest','08_audio/environment'),('rain-and-thunder','oga-rain','08_audio/environment/rain')]:
    run(key,lambda slug=slug,key=key,folder=folder:oga(slug,key,folder))
def parachute():
    page=SOURCES['mint-parachute']['source'];s=fetch(page).decode()
    if 'CC0' not in s:raise ValueError('No CC0 declaration')
    urls=re.findall(r'https://cdn\.mint\.gg/owned-artifacts/[a-f0-9]+',s)
    if not urls:raise ValueError('No original GLB link')
    data=fetch(urls[0])
    if data[:4]!=b'glTF':raise ValueError('Not GLB')
    save('05_vehicles/parachute/ram_air_static.glb',data,'mint-parachute',urls[0])
run('parachute',parachute)
(ROOT/'00_docs/downloads.json').write_text(json.dumps(RECORDS,indent=2))
(ROOT/'00_docs/download-failures.json').write_text(json.dumps(FAILURES,indent=2))
(ROOT/'00_docs/sources.json').write_text(json.dumps(SOURCES,indent=2))
(ROOT/'00_licenses/CC0-LINK.txt').write_text('CC0 1.0 Universal\nhttps://creativecommons.org/publicdomain/zero/1.0/\nhttps://creativecommons.org/publicdomain/zero/1.0/legalcode\n')
print('DOWNLOAD_SUMMARY',len(RECORDS),'records',len(FAILURES),'source failures',sum(r['bytes'] for r in RECORDS if not r.get('alias_of')),'bytes',flush=True)
if sum(1 for r in RECORDS if r['path'].endswith('.glb'))<40:raise RuntimeError('Insufficient real 3D content')
