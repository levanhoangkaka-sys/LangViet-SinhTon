#!/usr/bin/env python3
import concurrent.futures,hashlib,html,http.cookiejar,io,json,os,re,struct,subprocess,sys,tempfile,time,zipfile
from pathlib import Path,PurePosixPath
from urllib.request import Request,urlopen,build_opener,HTTPCookieProcessor
from urllib.parse import urlencode,urljoin
ROOT=Path(sys.argv[1]).resolve();sources=json.loads((ROOT/'00_docs/sources.json').read_text());records=json.loads((ROOT/'00_docs/downloads.json').read_text());failures=json.loads((ROOT/'00_docs/download-failures.json').read_text());history=list(failures)
def get(u,data=None,op=None,headers=None):
    for a in range(3):
        try:
            req=Request(u,data=data,headers={'User-Agent':'LangVietAssets/1.0',**(headers or {})})
            with (op.open(req,timeout=90) if op else urlopen(req,timeout=90)) as r:return r.read()
        except Exception:
            if a==2:raise
            time.sleep(2+a*2)
def save(rel,b,key,url=None):
    p=ROOT/rel;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b)
    records.append({'path':rel,'sourceId':key,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'url':url})
def success(key):
    global failures
    failures=[e for e in failures if e['source']!=key]
def run(key,fn):
    try:fn();success(key)
    except Exception as e:failures.append({'source':key,'error':str(e)});print('RECOVERY_FAILED',key,type(e).__name__,str(e)[:150],flush=True)
def unpack(data,folder,key,choose):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        if z.testzip():raise ValueError('Corrupt source ZIP')
        selected=choose(z.namelist())
        if not selected:raise ValueError('No selected asset entries')
        for n in selected:
            p=PurePosixPath(n.replace('\\','/'))
            if p.is_absolute() or '..' in p.parts or n.endswith('/'):continue
            save(folder+'/'+p.as_posix(),z.read(n),key)
        print('RECOVERED',key,len(selected),flush=True)
def itch(slug,key):
    page='https://quaternius.itch.io/'+slug;op=build_opener(HTTPCookieProcessor(http.cookiejar.CookieJar()))
    s=get(page,op=op).decode()
    if 'CC0' not in s:raise ValueError('Author CC0 declaration missing')
    token=lambda s:re.search(r'<meta[^>]*name="csrf_token"[^>]*(?:value|content)="([^"]+)"',s).group(1)
    d=json.loads(get(page+'/download_url',urlencode({'csrf_token':token(s)}).encode(),op,{'Referer':page,'X-Requested-With':'XMLHttpRequest'}))
    s2=get(d['url'],op=op).decode()
    # Anonymous free downloads have no purchased download key.
    uid=re.search(r'data-upload_id="(\d+)"',s2).group(1)
    resp=json.loads(get(page+'/file/'+uid,urlencode({'csrf_token':token(s2)}).encode(),op,{'Referer':d['url'],'X-Requested-With':'XMLHttpRequest'}))
    data=get(resp['url'],op=op)
    def choose(names):
        glb=[n for n in names if n.lower().endswith('.glb')]
        if glb:
            godot=[n for n in glb if 'godot' in n.lower()]
            if godot:glb=godot
            noRoot=[n for n in glb if not re.search(r'with.?root|root.?motion|rootmotion',n,re.I)]
            if noRoot:glb=noRoot
            return glb+[n for n in names if re.search(r'(license|readme|credit).*\.txt$',n,re.I)]
        fbx=[n for n in names if n.lower().endswith('.fbx')]
        unity=[n for n in fbx if 'unity' in n.lower()]
        return unity or fbx
    sources[key]={'author':'Quaternius; Gonzalo Furnier where credited','license':'CC0-1.0','source':page,'license_url':page,'evidence':'Only the free Standard download was accessed; no purchase or paid Source/Pro files.'}
    unpack(data,'03_animations/'+key,key,choose)
for slug,key in [('universal-animation-library','ual1'),('universal-animation-library-2','ual2')]:run(key,lambda slug=slug,key=key:itch(slug,key))
kenney=[
('impact-sounds','https://kenney.nl/media/pages/assets/impact-sounds/87b4ddecda-1677589768/kenney_impact-sounds.zip','08_audio/footsteps_impacts',('.ogg','.wav')),
('interface-sounds','https://kenney.nl/media/pages/assets/interface-sounds/fa43c1dd4d-1677589452/kenney_interface-sounds.zip','08_audio/interface',('.ogg','.wav')),
('ui-pack','https://kenney.nl/media/pages/assets/ui-pack/f651646eab-1718203990/kenney_ui-pack.zip','07_ui/kenney_elements',('.png','.svg','.xml')),
('particle-pack','https://kenney.nl/media/pages/assets/particle-pack/f8fe0f8cb8-1677578741/kenney_particle-pack.zip','10_vfx/particles',('.png',))]
for slug,url,folder,extensions in kenney:
    def pull(slug=slug,url=url,folder=folder,extensions=extensions):
        key='kenney-'+slug
        sources[key]={'author':'Kenney','license':'CC0-1.0','source':'https://kenney.nl/assets/'+slug,'license_url':'https://kenney.nl/assets/'+slug,'evidence':'CC0 author page; direct free Continue without donating download; included license retained.'}
        unpack(get(url),folder,key,lambda names:[n for n in names if n.lower().endswith(extensions) or re.search(r'(?:license|readme|credit).*\.txt$',n,re.I)])
    run('kenney:'+slug,pull)
def guns():
    key='oga-firearms';page='https://opengameart.org/content/the-free-firearm-sound-library';s=get(page).decode()
    field=re.search(r'field-name-field-art-licenses(.*?)(?:field-name-collect|field-name-favorites)',s,re.S)
    if not field or 'creativecommons.org/publicdomain/zero/1.0' not in field.group(1):raise ValueError('CC0 license field unconfirmed')
    links=re.findall(r'href=["\']([^"\']+[.]7z)["\']',s)
    if not links:raise ValueError('No source 7z')
    url=urljoin(page,html.unescape(links[0]));data=get(url)
    sources[key]={'author':'Ben Jaszczak, Brian Nelson, Kevin Heras, Matthew Nanney','license':'CC0-1.0','source':page,'license_url':page,'evidence':'CC0 checked in original license field; subset selected from Prepared SFX Library.7z.'}
    with tempfile.TemporaryDirectory() as tmp:
        arc=Path(tmp)/'source.7z';arc.write_bytes(data);out=Path(tmp)/'data';out.mkdir()
        listing=subprocess.check_output(['7z','l','-slt',str(arc)],text=True)
        for line in listing.splitlines():
            if line.startswith('Path = ') and line[7:]!=str(arc):
                p=PurePosixPath(line[7:].replace('\\','/'))
                if p.is_absolute() or '..' in p.parts:raise ValueError('Unsafe archive path')
        subprocess.run(['7z','x','-y','-bso0','-bsp0','-o'+str(out),str(arc)],check=True)
        audio=sorted(p for p in out.rglob('*') if p.is_file() and not p.is_symlink() and p.suffix.lower() in ['.wav','.ogg','.mp3'])
        print('FIREARM_SOURCE',len(audio),'clips; sample paths:',[p.relative_to(out).as_posix() for p in audio[:12]],flush=True)
        counts={};kept=0
        for p in audio:
            group=p.parent.relative_to(out).as_posix()
            if counts.get(group,0)>=4 or kept>=100:continue
            b=p.read_bytes()
            if len(b)>5_000_000:continue
            save('08_audio/weapons/'+p.relative_to(out).as_posix(),b,key,url);counts[group]=counts.get(group,0)+1;kept+=1
        if kept<3:raise ValueError('Insufficient gun audio')
        print('FIREARM_SELECTED',kept,flush=True)
run('oga-firearms',guns)
(ROOT/'00_docs/download-attempt-history.json').write_text(json.dumps(history,indent=2))
(ROOT/'00_docs/download-failures.json').write_text(json.dumps(failures,indent=2))
(ROOT/'00_docs/downloads.json').write_text(json.dumps(records,indent=2))
(ROOT/'00_docs/sources.json').write_text(json.dumps(sources,indent=2))
print('RECOVERY_DONE',len(failures),'remaining failures',flush=True)
