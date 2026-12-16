#!/usr/bin/env python3
"""Fill verified gaps in the downloaded collection without mirroring entire catalogs."""
import hashlib,html,json,re,shutil,struct,sys,time
from pathlib import Path
from urllib.request import Request,urlopen
from urllib.parse import urljoin
ROOT=Path(sys.argv[1]).resolve()
sources=json.loads((ROOT/'00_docs/sources.json').read_text());records=json.loads((ROOT/'00_docs/downloads.json').read_text())
failures=json.loads((ROOT/'00_docs/download-failures.json').read_text())
def get(u):
    for a in range(3):
        try:
            with urlopen(Request(u,headers={'User-Agent':'LangVietAssets/1.0 (curated free downloads)'}),timeout=75) as r:return r.read()
        except Exception:
            if a==2:raise
            time.sleep(a+2)
def save(rel,b,src,url,expected=None):
    h=hashlib.sha256(b).hexdigest()
    if expected and h!=expected:raise ValueError('Checksum mismatch')
    if rel.endswith('.glb'):
        if b[:4]!=b'glTF' or struct.unpack_from('<I',b,8)[0]!=len(b):raise ValueError('Bad GLB')
    p=ROOT/rel;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b)
    records.append({'path':rel,'sourceId':src,'sha256':h,'bytes':len(b),'url':url})
def run(key,fn):
    try:fn()
    except Exception as e:failures.append({'source':key,'error':str(e)});print('SUPPLEMENT_FAILED',key,type(e).__name__,str(e)[:160],flush=True)
# Remove irrelevant catalog-prefix matches from the initial road/modular selection.
removed=[]
for p in list((ROOT/'06_environment').rglob('*')):
    if p.is_dir() and (p.name.startswith('brick-sewer-') or p.name in ['road-bicycle','road-roller','road-worker']):
        removed.append(p.relative_to(ROOT).as_posix());shutil.rmtree(p)
records=[r for r in records if not any(r['path'].startswith(x+'/') for x in removed)]
models=json.loads(get('https://tevy.dev/models.json'))['models'];by={m['slug']:m for m in models}
for slug in ['nordic-house-wall','nordic-house-wall-door','nordic-house-wall-window','nordic-house-wall-half','plaster-ceiling-panel','plaster-ceiling-panel-flush-light']:
    def pull(slug=slug):
        m=by[slug];assert m['license']=='CC0-1.0'
        for f in m['files']:
            u=urljoin('https://tevy.dev',f['path']);b=get(u)
            assert len(b)==f['bytes']
            save('06_environment/modular/'+slug+'/LOD'+str(f['lod'])+'.glb',b,'tevy',u,f['sha256'])
    run(slug,pull)
# CC BY 4.0 permits public redistribution with attribution.
page='https://vinish.dev/free-3d-models/ammo-scopes-and-attachments'
def attachments():
    s=get(page).decode()
    if not re.search(r'CC BY 4\.0|Attribution 4\.0',s):raise ValueError('CC BY 4.0 declaration missing')
    keys=list(dict.fromkeys(re.findall(r'data-key="(ammo-scopes-and-attachments/[^"]+)"',s)))
    if not keys:raise ValueError('Author page has no model entries')
    sources['vinish-attachments']={'author':'vinish.dev','license':'CC-BY-4.0','source':page,'license_url':'https://creativecommons.org/licenses/by/4.0/','evidence':'Original maker page permits use, modification and sharing with attribution. asset.copyright preserved.','required_credit':'Ammo, Scopes and Attachments by vinish.dev (https://vinish.dev/free-3d-models/ammo-scopes-and-attachments), CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Unmodified source files.'}
    for key in keys:
        u='https://vinish-models.pages.dev/'+key+'.glb'
        b=get(u)
        if b[:4]!=b'glTF':raise ValueError('Author download is not GLB')
        n=struct.unpack_from('<I',b,12)[0];j=json.loads(b[20:20+n])
        copyright=j.get('asset',{}).get('copyright','')
        if 'vinish' not in copyright.lower():raise ValueError('Original maker copyright missing')
        save('04_weapons/attachments/'+key.split('/')[-1]+'.glb',b,'vinish-attachments',u)
        print('ATTACHMENT',key,len(b),flush=True)
    (ROOT/'00_licenses/VINISH_CREDITS.txt').write_text(sources['vinish-attachments']['required_credit']+'\nCredit must appear in the game credits. Preserve this notice and note any future modifications.\n')
run('vinish-attachments',attachments)
def bandage():
    page='https://mint.gg/free-3d-models/elastic-bandage-roll';s=get(page).decode()
    if 'CC0' not in s:raise ValueError('No CC0 dedication')
    urls=re.findall(r'https://cdn\.mint\.gg/owned-artifacts/[a-f0-9]+',s)
    if not urls:raise ValueError('No author GLB')
    sources['mint-bandage']={'author':'Mint','license':'CC0-1.0','source':page,'license_url':page,'evidence':'Maker releases existing static model and textures under CC0. AI-generated. Must be scaled to actual medical-prop dimensions.'}
    save('04_items/bandage/elastic_bandage_static.glb',get(urls[0]),'mint-bandage',urls[0])
run('mint-bandage',bandage)
# Verify licenses in the actual OGA license field and retain the creators, not just the uploader.
for slug,key,authors in [
('the-free-firearm-sound-library','oga-firearms','Ben Jaszczak, Brian Nelson, Kevin Heras, Matthew Nanney'),
('racing-car-engine-sound-loops','oga-car-engine','domasx2'),
('forest-ambience','oga-forest','TinyWorlds')]:
    def audit(slug=slug,key=key,authors=authors):
        page='https://opengameart.org/content/'+slug;s=get(page).decode()
        license_field=re.search(r'field-name-field-art-licenses(.*?)(?:field-name-collect|field-name-favorites|field-name-body)',s,re.S)
        if not license_field or 'creativecommons.org/publicdomain/zero/1.0' not in license_field.group(1):
            raise ValueError('CC0 not confirmed in actual license field')
        sources[key]={'author':authors,'license':'CC0-1.0','source':page,'license_url':page,'evidence':'CC0 confirmed inside field-name-field-art-licenses on the original upload.'}
        if key=='oga-car-engine':
            links=list(dict.fromkeys(re.findall(r'https://opengameart.org/sites/default/files/loop_[0-9]+[.]wav',s)))
            for u in links:
                rel='08_audio/vehicles/'+u.rsplit('/',1)[-1]
                if not (ROOT/rel).exists():save(rel,get(u),key,u)
    run(key,audit)
for name,url in [('CC0-1.0.txt','https://creativecommons.org/publicdomain/zero/1.0/legalcode.txt'),('CC-BY-4.0.txt','https://creativecommons.org/licenses/by/4.0/legalcode.txt')]:
    run(name,lambda name=name,url=url:save('00_licenses/'+name,get(url),'original-project',url))
(ROOT/'00_docs/removed-unneeded.json').write_text(json.dumps(removed,indent=2))
(ROOT/'00_docs/sources.json').write_text(json.dumps(sources,indent=2))
(ROOT/'00_docs/downloads.json').write_text(json.dumps(records,indent=2))
(ROOT/'00_docs/download-failures.json').write_text(json.dumps(failures,indent=2))
print('SUPPLEMENT_DONE',len(records),'records',flush=True)
