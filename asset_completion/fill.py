#!/usr/bin/env python3
import concurrent.futures,hashlib,html,io,json,re,sys,zipfile
from pathlib import Path,PurePosixPath
from urllib.request import Request,urlopen
ROOT=Path(sys.argv[1]).resolve();docs=ROOT/'00_docs'
sources=json.loads((docs/'sources.json').read_text());records=json.loads((docs/'downloads.json').read_text());fails=json.loads((docs/'download-failures.json').read_text())
def get(u):
    with urlopen(Request(u,headers={'User-Agent':'LangVietAssets/1.0 CC0 collection'}),timeout=60) as r:return r.read()
def save(rel,b,src,url):
    p=ROOT/rel;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b)
    records.append({'path':rel,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'sourceId':src,'url':url})
commit='34bbe8b525b5ceff3804915ea745532af11f6055'
tree=json.loads(get('https://api.github.com/repos/Mcamento8/open-game-sfx-index/git/trees/'+commit+'?recursive=1'))
seen=set(r['sha256'] for r in records if (ROOT/r['path']).exists());aliases=[]
for pack,folder in [('impact-sounds','08_audio/footsteps_impacts'),('interface-sounds','08_audio/interface')]:
    key='kenney-'+pack
    sources[key]={'author':'Kenney','license':'CC0-1.0','source':'https://kenney.nl/assets/'+pack,'license_url':'https://kenney.nl/assets/'+pack,'mirror':'https://github.com/Mcamento8/open-game-sfx-index/tree/'+commit,'evidence':'Original maker page states CC0. Independent mirror documents exact official upstream packs and retains CC0 origin; per-file Git blob hashes checked against pinned commit.'}
    files=[x for x in tree['tree'] if x.get('type')=='blob' and x['path'].startswith('audio/'+pack+'/') and x['path'].endswith('.ogg')]
    if not files:raise RuntimeError('No pinned CC0 mirror files')
    for item in files:
        url='https://raw.githubusercontent.com/Mcamento8/open-game-sfx-index/'+commit+'/'+item['path'];b=get(url)
        if hashlib.sha1(b'blob '+str(len(b)).encode()+b'\0'+b).hexdigest()!=item['sha']:raise RuntimeError('Mirror Git blob mismatch')
        if not b.startswith(b'OggS'):raise RuntimeError('Invalid OGG')
        rel=folder+'/'+Path(item['path']).name;digest=hashlib.sha256(b).hexdigest()
        if digest in seen:aliases.append({'omitted_duplicate':rel,'sha256':digest,'sourceId':key});continue
        save(rel,b,key,url);seen.add(digest)
    fails=[f for f in fails if f['source']!='kenney:'+pack]
    print('AUDIO_MIRROR_OK',pack,len(files),flush=True)
# Original Kenney upload on OGA provides the actual sprite archive.
page='https://opengameart.org/content/particle-pack-80-sprites'
try:
    s=get(page).decode();field=re.search(r'field-name-field-art-licenses(.*?)(?:field-name-collect|field-name-favorites)',s,re.S)
    if not field or 'creativecommons.org/publicdomain/zero/1.0' not in field.group(1):raise ValueError('Original upload CC0 not confirmed')
    links=list(dict.fromkeys(html.unescape(u) for u in re.findall(r'href=["\']([^"\']+\.zip)["\']',s) if '/sites/default/files/' in u))
    if not links:raise ValueError('No original sprite ZIP')
    data=get(links[0])
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        if z.testzip():raise ValueError('Corrupt source ZIP')
        names=[n for n in z.namelist() if n.lower().endswith('.png') and not '__MACOSX' in n]
        sources['kenney-particle-pack']={'author':'Kenney','license':'CC0-1.0','source':page,'license_url':page,'evidence':'Actual source archive from original Kenney OGA upload; CC0 verified in license field.'}
        for n in names:
            p=PurePosixPath(n.replace('\\','/'))
            if p.is_absolute() or '..' in p.parts:raise ValueError('Unsafe source path')
            save('10_vfx/particles/'+p.as_posix(),z.read(n),'kenney-particle-pack',links[0])
        print('PARTICLES_OK',len(names),flush=True)
    fails=[f for f in fails if f['source']!='kenney:particle-pack']
except Exception as e:fails.append({'source':'kenney-particle-oga','error':str(e)})
(docs/'dedup_audio_aliases.json').write_text(json.dumps(aliases,indent=2))
(docs/'sources.json').write_text(json.dumps(sources,indent=2));(docs/'downloads.json').write_text(json.dumps(records,indent=2));(docs/'download-failures.json').write_text(json.dumps(fails,indent=2))
print('COMPLETION_DONE',len(records),'real records',len(aliases),'byte-identical audio files omitted',flush=True)
