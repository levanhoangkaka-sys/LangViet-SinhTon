#!/usr/bin/env python3
"""Bake original rigged soldiers into shared native SceneKit frame meshes."""
import io,json,struct,sys,hashlib
from pathlib import Path
import numpy as np
from PIL import Image
def bake(path,out):
    data=path.read_bytes(); magic,version,total,n,kind=struct.unpack_from('<4sIII4s',data)
    assert (magic,version,total,kind)==(b'glTF',2,len(data),b'JSON')
    d=json.loads(data[20:20+n]); bn,bkind=struct.unpack_from('<I4s',data,20+n)
    assert bkind==b'BIN\x00'; binary=memoryview(data)[28+n:28+n+bn]
    def view(i):
        v=d['bufferViews'][i]; o=v.get('byteOffset',0);return binary[o:o+v['byteLength']]
    def acc(i):
        a=d['accessors'][i];v=d['bufferViews'][a['bufferView']];assert 'sparse' not in a
        dtype=np.dtype({5126:'<f4',5125:'<u4',5123:'<u2',5121:'u1'}[a['componentType']]);c={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
        return np.ndarray((a['count'],c),dtype=dtype,buffer=view(a['bufferView']),offset=a.get('byteOffset',0),strides=(v.get('byteStride',dtype.itemsize*c),dtype.itemsize)).copy()
    mesh=d['meshes'][0];prims=mesh['primitives'];a=prims[0]['attributes'];pos=acc(a['POSITION']);normal=acc(a['NORMAL']);uv=acc(a['TEXCOORD_0']);joints=acc(a['JOINTS_0']).astype(int);weights=acc(a['WEIGHTS_0']);skin=d['skins'][0];ibm=acc(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
    materials={}
    for p in prims:
        mat=d['materials'][p['material']];name=mat.get('name','')
        if name in ('Mouth','Teeth','Tongue','Skin details','Eyebrows','Eyelashes','Buzz cut','Gunmetal','Polymer'):continue
        assert p['attributes']==a and p.get('mode',4)==4
        key=p['material'];idx=acc(p['indices']).ravel();assert idx.max()<len(pos) and len(idx)%3==0
        if key not in materials:materials[key]=[]
        materials[key].append(idx)
    allidx=np.concatenate([x for v in materials.values() for x in v]); used=np.unique(allidx); remap=np.full(len(pos),-1,dtype=np.int32);remap[used]=np.arange(len(used),dtype=np.int32)
    pos=pos[used];normal=normal[used];uv=uv[used];joints=joints[used];weights=weights[used];weights=weights/np.maximum(weights.sum(axis=1,keepdims=True),1e-10)
    assert len(pos)<85000 and len(allidx)//3<140000
    out.mkdir(parents=True,exist_ok=True)
    def write(n,v): (out/n).write_bytes(np.ascontiguousarray(v).tobytes())
    write('uv.bin',uv.astype('<f4')); specs=[]
    for key,indices in materials.items():
        mat=d['materials'][key];pbr=mat.get('pbrMetallicRoughness',{});color=pbr.get('baseColorFactor',[1,1,1,1]);n=f'mat{key}'
        idx=remap[np.concatenate(indices)].astype('<u4');write(n+'.idx',idx)
        tex=pbr.get('baseColorTexture');filename=None
        if tex:
            im=d['images'][d['textures'][tex['index']]['source']]
            image=Image.open(io.BytesIO(view(im['bufferView']))).convert('RGB');image.thumbnail((1024,1024),Image.Resampling.LANCZOS)
            image=Image.fromarray(np.clip(np.asarray(image,dtype=np.float32)*np.array(color[:3]),0,255).astype(np.uint8))
            filename=n+'.jpg';image.save(out/filename,quality=90)
        specs.append({'indices':n+'.idx','count':len(idx),'texture':filename,'color':color})
    nodes=d['nodes'];parents={child:i for i,x in enumerate(nodes) for child in x.get('children',[])}
    def transform(t,q,s):
        q=np.asarray(q,dtype=np.float64);q=q/np.linalg.norm(q);x,y,z,w=q
        r=np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
        m=np.eye(4);m[:3,:3]=r*np.asarray(s)[None,:];m[:3,3]=t;return m
    def sample(values,times,t,rot):
        if t<=times[0]:return values[0]
        if t>=times[-1]:return values[-1]
        k=np.searchsorted(times,t);f=(t-times[k-1])/max(times[k]-times[k-1],1e-9);x=values[k-1];y=values[k]
        if rot and np.dot(x,y)<0:y=-y
        v=x*(1-f)+y*f
        return v/np.linalg.norm(v) if rot else v
    base=[{k:np.array(node.get(k,default)) for k,default in [('translation',[0,0,0]),('rotation',[0,0,0,1]),('scale',[1,1,1])]} for node in nodes]
    def get_frame(channels,t):
        trs=[dict(v) for v in base]
        for j,field,times,values in channels:trs[j][field]=sample(values,times,t,field=='rotation')
        root=skin['skeleton'];trs[root]['translation']=trs[root]['translation'].copy();trs[root]['translation'][[0,2]]=base[root]['translation'][[0,2]]
        world={}
        def resolve(j):
            if j not in world:
                v=trs[j];m=transform(v['translation'],v['rotation'],v['scale']);world[j]=resolve(parents[j])@m if j in parents else m
            return world[j]
        matrices=np.array([resolve(j) for j in skin['joints']])@ibm
        p=np.zeros_like(pos);n=np.zeros_like(normal)
        for k in range(4):
            m=matrices[joints[:,k]];w=weights[:,k,None];p+=w*(np.einsum('nij,nj->ni',m[:,:3,:3],pos)+m[:,:3,3]);n+=w*np.einsum('nij,nj->ni',m[:,:3,:3],normal)
        n/=np.maximum(np.linalg.norm(n,axis=1,keepdims=True),1e-8)
        p[:,[0,2]]*=-1;n[:,[0,2]]*=-1
        hand=resolve(next(i for i,node in enumerate(nodes) if node.get('name')=='RightHand'))[:3,3].copy();hand[[0,2]]*=-1
        return p,n,hand
    clips={}; frames=[]
    for clip,name,num in [('idle','Idle',4),('walk','Walk',12),('run','Run',12),('armedIdle','Rifle idle (low ready)',4),('armedWalk','Rifle walk (aiming)',12),('armedRun','Rifle run',12),('fire','Rifle fire (single)',6),('reload','Rifle reload',18)]:
        anim=next(x for x in d['animations'] if x['name']==name);channels=[];duration=0
        for c in anim['channels']:
            field=c['target']['path']
            if field not in ('rotation','translation','scale'):continue
            s=anim['samplers'][c['sampler']];assert s.get('interpolation','LINEAR')=='LINEAR'
            times=acc(s['input']).ravel();values=acc(s['output']);duration=max(duration,float(times[-1]));channels.append((c['target']['node'],field,times,values))
        entries=[]
        for i in range(num):
            p,n,hand=get_frame(channels,duration*i/num);frames.append((p,n,hand));entries.append(f'{clip}{i}.bin')
        clips[clip]={'duration':max(.1,duration),'frames':entries}
    floor=float(frames[0][0][:,1].min());height=float(frames[0][0][:,1].max()-floor);scale=1.78/height
    assert .9<height<2.3,(height,floor)
    anchors={}
    for file,(p,n,hand) in zip([x for clip in clips.values() for x in clip['frames']],frames):
        p[:,1]-=floor;p*=scale;hand[1]-=floor;hand*=scale;anchors[file]=hand.tolist()
        assert np.isfinite(p).all() and np.isfinite(n).all() and abs(p).max()<4
        write(file,np.concatenate([p,n],axis=1).astype('<f4'))
    meta={'version':1,'vertexCount':len(pos),'triangles':len(allidx)//3,'materials':specs,'clips':clips,'anchors':anchors}
    (out/'mesh.json').write_text(json.dumps(meta,separators=(',',':')))
    print(path.name, len(pos),'vertices',len(allidx)//3,'triangles',len(frames),'frames',sum(x.stat().st_size for x in out.iterdir()),'bytes')
def main():
    art=Path(sys.argv[1]);out=art/'Mobile';out.mkdir(exist_ok=True)
    for name in ('bot_a','bot_b','hero'):bake(art/(name+'.glb'),out/name)
    files=sorted(x for x in out.rglob('*') if x.is_file() and x.name!='manifest.json');manifest={str(x.relative_to(out)):{'bytes':x.stat().st_size,'sha256':hashlib.sha256(x.read_bytes()).hexdigest()} for x in files}
    (out/'manifest.json').write_text(json.dumps(manifest,indent=2));print('Mobile asset count',len(manifest))
if __name__=='__main__':main()
