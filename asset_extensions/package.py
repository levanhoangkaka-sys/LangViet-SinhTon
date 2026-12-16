#!/usr/bin/env python3
"""Audit actual bytes, build truthful coverage report, then one ZIP."""
import collections,hashlib,json,os,re,shutil,struct,sys,zipfile
from pathlib import Path
from PIL import Image
ROOT=Path(sys.argv[1]).resolve();OUT=Path(sys.argv[2]).resolve()
for stale in ['SHA256SUMS.txt','00_docs/manifest.json']:
    (ROOT/stale).unlink(missing_ok=True)
sources=json.loads((ROOT/'00_docs/sources.json').read_text())
records=json.loads((ROOT/'00_docs/downloads.json').read_text())
errors=json.loads((ROOT/'00_docs/download-failures.json').read_text())
# Unknown sources cannot enter the public redistribution package.
for r in records:
    if r['sourceId'] not in sources and not r.get('alias_of'):
        p=ROOT/r['path']
        if p.exists():p.unlink()
        errors.append({'source':r['sourceId'],'error':'Incomplete provenance; removed from ZIP: '+r['path']})
ui=ROOT/'07_ui/original_layouts';ui.mkdir(parents=True,exist_ok=True)
screens={
'login':[('LANG VIET SINH TON',140,220,56),('DANG NHAP',140,430,24),('TIEP TUC',140,520,26)],
'lobby':[('LANG VIET',100,100,42),('NHAN VAT',120,740,22),('KHO DO',340,740,22),('BAT DAU',1440,720,42)],
'inventory':[('KHO DO',120,110,40),('TRANG PHUC',100,220,24),('VU KHI',380,220,24),('TRANG BI',700,220,24)],
'mode_select':[('CHON CHE DO',110,110,40),('SINH TON',160,410,28),('DON / DOI / TO DOI',160,470,22),('XAC NHAN',1450,740,30)],
'minimap':[('N',1570,90,24),('VUNG AN TOAN',1400,360,20)],
'combat_hud':[('CON 32',110,75,22),('HA 0',300,75,22),('30 / 120',1220,735,36),('HP',900,825,20)]
}
for name,texts in screens.items():
    bg='<rect width="1920" height="900" fill="#10191d"/>' if name not in ['minimap','combat_hud'] else ''
    shapes=''
    if name=='inventory':
        shapes=''.join(f'<rect x="{100+(i%6)*180}" y="{280+(i//6)*170}" width="156" height="145" rx="8" fill="#1b292f" stroke="#61726d"/>' for i in range(18))
    if name in ['minimap','combat_hud']:
        shapes+='<rect x="1460" y="80" width="280" height="240" rx="12" fill="#132624" fill-opacity=".82" stroke="#b1c5b2"/><circle cx="1600" cy="200" r="76" fill="none" stroke="#d5e7d0" stroke-width="3"/><path d="M1590 208L1600 184L1610 208Z" fill="#e9c265"/>'
    if name=='combat_hud':
        shapes+='<circle cx="200" cy="670" r="92" fill="#15232a" fill-opacity=".3" stroke="#c8d6c9" stroke-opacity=".6" stroke-width="3"/><circle cx="1680" cy="650" r="64" fill="#223336" fill-opacity=".55" stroke="#e3c467" stroke-width="4"/><circle cx="960" cy="450" r="4" fill="#f1f2df"/><path d="M940 450h12M968 450h12M960 430v12M960 458v12" stroke="#f1f2df" stroke-width="2"/><rect x="800" y="840" width="330" height="14" rx="7" fill="#d5e9d3"/>'
    s='<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="900" viewBox="0 0 1920 900"><title>Lang Viet '+name+' original layout</title>'+bg+shapes
    s+=''.join(f'<text x="{x}" y="{y}" font-family="sans-serif" font-size="{z}" fill="#e8ece2">{t}</text>' for t,x,y,z in texts)
    s+='</svg>';(ui/(name+'.svg')).write_text(s)
(ui/'layout_spec.json').write_text(json.dumps({'license':'CC0-1.0','kind':'original editable UI layout assets, not a working login/account system','reference_size':[1920,900],'orientation':'landscape','safe_area':'Apply actual iOS safeAreaInsets at runtime; do not bake notch offsets','minimum_touch_target_points':44,'screens':list(screens)},indent=2))
(ROOT/'10_vfx/weather_profiles.json').write_text(json.dumps({'license':'CC0-1.0','kind':'engine-neutral starter settings; implement particles and shader in chosen engine','profiles':{'clear':{'fog_density':0.002,'rain_rate':0},'overcast':{'fog_density':0.008,'rain_rate':0},'rain':{'fog_density':0.012,'rain_rate':250,'max_visible_particles':512,'wind_m_s':3},'smoke':{'billboard':True,'max_particles':48,'depth_fade':True},'muzzle_flash':{'lifetime_s':0.045,'max_particles':2}},'note':'Particle sprites may be 512px; this is intentional and not upscaled to inflate storage.'},indent=2))
(ROOT/'00_licenses/original-project-CC0.txt').write_text('Original layouts, assembly and settings made for Lang Viet Sinh Ton are dedicated to CC0 1.0 Universal. Third-party asset and tool licenses remain as listed in sources.json and 00_licenses.\n')
audits=[]
for p in sorted(ROOT.rglob('*.glb')):
    data=p.read_bytes()
    magic,version,total=struct.unpack_from('<4sII',data,0)
    if magic!=b'glTF' or version!=2 or total!=len(data):raise RuntimeError('Invalid GLB header '+str(p))
    n,typ=struct.unpack_from('<II',data,12)
    if typ!=0x4e4f534a:raise RuntimeError('GLB JSON missing')
    doc=json.loads(data[20:20+n])
    for buf in doc.get('buffers',[]):
        if buf.get('uri') and not buf['uri'].startswith('data:') and not (p.parent/buf['uri']).exists():raise RuntimeError('Missing external buffer '+str(p))
    tris=0
    for mesh in doc.get('meshes',[]):
        for prim in mesh.get('primitives',[]):
            c=doc.get('accessors',[])[prim['indices']]['count'] if 'indices' in prim else doc['accessors'][prim['attributes']['POSITION']]['count']
            mode=prim.get('mode',4)
            tris+=c//3 if mode==4 else max(0,c-2) if mode in [5,6] else 0
    mats=doc.get('materials',[])
    images=[]
    bin_offset=20+n+8
    for im in doc.get('images',[]):
        info={'mime':im.get('mimeType'),'uri':im.get('uri')}
        try:
            if 'bufferView' in im:
                view=doc['bufferViews'][im['bufferView']];b=data[bin_offset+view.get('byteOffset',0):bin_offset+view.get('byteOffset',0)+view['byteLength']]
                if b[:12]==b'\xabKTX 20\xbb\r\n\x1a\n':info['size']=list(struct.unpack_from('<II',b,20))
                else:
                    import io
                    z=Image.open(io.BytesIO(b));info['size']=list(z.size)
        except Exception as e:info['dimension_audit_note']=type(e).__name__
        images.append(info)
    audits.append({'path':p.relative_to(ROOT).as_posix(),'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),'triangles_from_accessors':tris,'meshes':len(doc.get('meshes',[])),'skins':len(doc.get('skins',[])),'joints':max([len(s['joints']) for s in doc.get('skins',[])]+[0]),'animations':[a.get('name','unnamed') for a in doc.get('animations',[])],'materials':len(mats),'materials_with_normal':sum('normalTexture' in m for m in mats),'materials_with_roughness_texture':sum('metallicRoughnessTexture' in m.get('pbrMetallicRoughness',{}) for m in mats),'images':images,'extensions_required':doc.get('extensionsRequired',[])})
if len([a for a in audits if a['path'].startswith('01_characters/') and a['skins']>0])<4:raise RuntimeError('Default male/female rigged LODs missing')
default_anims=[a for a in audits if 'ara_procedural' in a['path']]
if not default_anims or len(default_anims[0]['animations'])<15:raise RuntimeError('Procedural animation library missing')
(ROOT/'00_docs/glb_audit.json').write_text(json.dumps(audits,indent=2))
for p in ROOT.rglob('*.png'):
    with Image.open(p) as im:im.verify()
for p in ROOT.rglob('*.jpg'):
    with Image.open(p) as im:im.verify()
counts=collections.Counter()
for p in ROOT.rglob('*'):
    if p.is_file():counts[p.relative_to(ROOT).parts[0]]+=1
all_anim_names=sorted({n for a in audits for n in a['animations']})
# Detect remaining whole-file duplicates without deleting dependent texture paths.
duplicate_groups={}
for p in ROOT.rglob('*'):
    if p.is_file() and p.suffix.lower() in ['.glb','.wav','.ogg','.mp3']:
        digest=hashlib.sha256(p.read_bytes()).hexdigest();duplicate_groups.setdefault(digest,[]).append(p.relative_to(ROOT).as_posix())
(ROOT/'00_docs/duplicate-audit.json').write_text(json.dumps([{'sha256':h,'paths':ps} for h,ps in duplicate_groups.items() if len(ps)>1],indent=2))
def found(pattern):return [n for n in all_anim_names if re.search(pattern,n,re.I)]
coverage={
'default_characters':{'status':'included','male_and_female':'rigged; LOD0 medium and LOD1 low; default models separate from skins'},
'skins':{'status':'included','note':'male/female soldier and survivor full replacement skins; not a runtime clothing swap system'},
'gear':{'status':'partial','note':'backpacks and included skin helmet/vest; fit and rig separate gear to character before shipping'},
'animations':{k:{'matches':found(p),'status':'included' if found(p) else 'missing'} for k,p in {'walk':'walk','run':'run|sprint|jog','jump':'jump','crouch':'crouch','prone':'prone|crawl|lying','aim':'aim','fire':'fire|shoot','reload':'reload','pickup':'pick.?up|pick.?object','parachute':'parachut|skydiv|free.?fall'}.items()},
'weapons':{'status':'included_as_assets','note':'modern rifle/pistol/shotgun, moving parts, CC BY attachments if recovery succeeded; examine actual inventory and fit attachment sockets'},
'vehicles':{'status':'included','note':'cars, motorcycle/scooter, transport plane; moving-node pivots, three LODs; parachute is static and needs deployment animation'},
'environment':{'status':'partial','note':'modular interiors, door pivots, houses, roads/nature/props; assembly sample if present; not a finished battle-royale gameplay map'},
'ui':{'status':'included_as_assets','note':'Kenney components if download succeeded plus six editable original SVG layout templates; no backend or engine bindings'},
'audio':{'status':'see_download_report','note':'real firearm, footsteps, vehicle and environment files are counted from actual payloads; review remaining download failures'},
'pbr_vfx':{'status':'included_as_assets','note':'2K PBR basecolor/normal/roughness, HDR lighting; sprites/settings do not constitute a complete effects system'},
'iphone_optimization':{'status':'not_device_tested','note':'source LODs and texture sizes audited; select LOD1/LOD2, stream chunks, bake lighting; profile on real iPhones'}
}
(ROOT/'00_docs/coverage.json').write_text(json.dumps(coverage,indent=2))
(ROOT/'00_docs/animation_names.json').write_text(json.dumps(all_anim_names,indent=2))
(ROOT/'00_docs/download-failures.json').write_text(json.dumps(errors,indent=2))
summary={'name':'LangViet-SinhTon-Free-Assets-20261216','date':'2026-12-16','glb_files':len(audits),'rigged_glb_files':sum(a['skins']>0 for a in audits),'unique_animation_names':len(all_anim_names),'folder_file_counts':dict(counts),'download_failures':errors,'assets_are_not_an_iphone_performance_benchmark':True,'external_source_licenses':sources}
(ROOT/'00_docs/summary.json').write_text(json.dumps(summary,indent=2))
readme="""# Làng Việt Sinh Tồn — Bộ tài nguyên miễn phí (16/12/2026)

Đây là file tài nguyên thực tế, có nguồn và giấy phép; chưa phải một game hay bản đồ Battle Royale hoàn chỉnh. Mục tiêu là nguyên liệu cho hướng đồ họa chân thực. Chưa có bằng chứng bộ này đạt chất lượng PUBG Mobile hoặc đạt FPS cụ thể trên iPhone.

## Cấu trúc

- 01_characters/default: nam/nữ mặc định có rig, LOD0 và LOD1.
- 02_skins: skin soldier/survivor nam/nữ, tách khỏi nhân vật mặc định.
- 02_gear: đồ đeo riêng; cần căn vị trí, skin weight và kiểm tra clipping.
- 03_animations: chuyển động GLB, bộ procedural chung cho nhân vật; các bộ Quaternius cần retarget.
- 04_weapons và 04_items: súng, bộ phận chuyển động, hộp đạn, vật phẩm.
- 05_vehicles: xe/xe máy/máy bay có các node chuyển động; dù tĩnh riêng.
- 06_environment: nhà, nội thất, cửa có pivot, thiên nhiên, đường phố, scene mẫu nếu có.
- 07_ui: thành phần giao diện và 6 layout SVG gốc có thể sửa.
- 08_audio: âm thanh thực tế tải được từ từng nguồn.
- 09_pbr: map màu, normal OpenGL, roughness 2K từ Poly Haven.
- 10_vfx: HDR ánh sáng, particle sprites và thiết lập thời tiết mẫu.
- 00_docs: nguồn, checksum, danh mục, thông số GLB, báo cáo thiếu.
- 00_licenses: giấy phép của tài nguyên và công cụ.

## Mở file và dùng trên mobile

Model tevy dùng EXT_meshopt_compression và KHR_texture_basisu (KTX2). Chọn loader có hỗ trợ hoặc giải nén/chuyển texture bằng công cụ miễn phí trước khi đưa vào engine. GLB của nhân vật Ara dùng texture thường. Không coi mọi GLB là mở trực tiếp được bằng mọi bản Blender/SceneKit. Folder 00_docs/glb_audit.json ghi các extension yêu cầu của từng file.

LOD0 dùng cho cận cảnh; LOD1/LOD2 cho gameplay và khoảng xa. Nhiều bộ phận chỉ còn ở LOD cao. Các file LOD là các mức khác nhau, không phải file rác. Quyết định LOD/draw call/texture phải dựa trên thử nghiệm thiết bị. Texture particle/UI có thể dưới 1K để tiết kiệm; không upscale cho tăng dung lượng.

Nhân vật Ara được xuất từ fork procedural có commit cố định. Chuyển động được tạo bằng code; không gắn nhãn motion capture. Skin được xuất như nhân vật thay thế hoàn chỉnh, chưa phải các áo/quần tháo lắp thời gian thực.

## Giấy phép và phạm vi

Tài nguyên tải vào ZIP dùng CC0 hoặc CC BY 4.0; công cụ Ara và code chuyển động giữ thông báo MIT. Phụ kiện Vinish phải ghi công tác giả trong credits của game theo 00_licenses/VINISH_CREDITS.txt; giữ thông báo và nêu rõ mọi thay đổi. Nguồn, tác giả và điều kiện từng nhóm ở sources.json. Không có file PUBG trích xuất. Mixamo và Fab Standard không được đóng lại thành gói asset công khai; file từ các nguồn đó phải lấy trong tài khoản hợp lệ và chỉ chia sẻ theo điều khoản dành cho nhóm dự án. Sketchfab cần giấy phép cụ thể và quyền tải hợp lệ cho từng model.

Mọi lỗi nguồn và mục còn thiếu được ghi ở download-failures.json và coverage.json. Việc có model không thay thế các bước dựng material trong engine, retarget, IK tay cầm súng, va chạm, LOD switching, rig dù, âm thanh theo khoảng cách và tối ưu GPU.

Powered by Poly Haven — https://polyhaven.com
"""
(ROOT/'README_VI.md').write_text(readme)
# A byte manifest is derived from actual payloads; aliases are explicit and never imaginary files.
entries=[]
for p in sorted(ROOT.rglob('*')):
    if p.is_file():
        entries.append({'path':p.relative_to(ROOT).as_posix(),'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
(ROOT/'00_docs/manifest.json').write_text(json.dumps(entries,indent=2))
checks=[]
for p in sorted(ROOT.rglob('*')):
    if p.is_file() and p.name!='SHA256SUMS.txt':checks.append(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.relative_to(ROOT).as_posix())
(ROOT/'SHA256SUMS.txt').write_text('\n'.join(checks)+'\n')
OUT.parent.mkdir(parents=True,exist_ok=True)
with zipfile.ZipFile(OUT,'w',zipfile.ZIP_DEFLATED,compresslevel=6,allowZip64=True) as z:
    for p in sorted(ROOT.rglob('*')):
        if p.is_file():z.write(p,ROOT.name+'/'+p.relative_to(ROOT).as_posix())
with zipfile.ZipFile(OUT) as z:
    bad=z.testzip()
    if bad:raise RuntimeError('Final ZIP corrupt: '+bad)
digest=hashlib.sha256(OUT.read_bytes()).hexdigest()
summary['zip_bytes']=OUT.stat().st_size;summary['zip_sha256']=digest;summary['zip_entries']=len(checks)+1
(Path(str(OUT)+'.sha256')).write_text(digest+'  '+OUT.name+'\n')
print('FINAL_SUMMARY',json.dumps(summary),flush=True)
Path(OUT.parent/'release-summary.json').write_text(json.dumps(summary,indent=2))
