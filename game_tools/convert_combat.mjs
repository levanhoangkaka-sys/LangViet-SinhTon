/**
 * Convert selected licensed static GLBs into the native SceneKit mesh format.
 * Offline only. Decodes meshopt + KTX2, preserves original material channels,
 * writes shared indexed meshes and finite-data bounds reports.
 */
import {NodeIO} from '@gltf-transform/core';
import {ALL_EXTENSIONS} from '@gltf-transform/extensions';
import {dequantize} from '@gltf-transform/functions';
import {MeshoptDecoder} from 'meshoptimizer';
import sharp from 'sharp';
import {mat3,vec3} from 'gl-matrix';
import {readFileSync,writeFileSync,mkdirSync,existsSync,mkdtempSync,rmSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
const [collectionArg,artArg]=process.argv.slice(2);
if(!collectionArg||!artArg)throw new Error('Usage: node convert_combat.mjs COLLECTION_ROOT ART_ROOT');
const collection=resolve(collectionArg),art=resolve(artArg),out=join(art,'CombatModels');
mkdirSync(out,{recursive:true});
await MeshoptDecoder.ready;
const io=new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({'meshopt.decoder':MeshoptDecoder});
const sources=JSON.parse(readFileSync(join(collection,'00_docs/sources.json'),'utf8'));
const downloads=JSON.parse(readFileSync(join(collection,'00_docs/downloads.json'),'utf8'));
const specs=[
 {key:'rifle',path:'04_weapons/assault-rifle/LOD1.glb',type:'weapon',length:.82,required:true},
 {key:'pistol',path:'04_weapons/service-pistol/LOD1.glb',type:'weapon',length:.23,required:true},
 {key:'shotgun',path:'04_weapons/pump-shotgun/LOD1.glb',type:'weapon',length:.94,required:true},
 {key:'ammo',path:'04_weapons/ammo-can/LOD1.glb',type:'prop',required:true},
 {key:'medkit',path:'04_items/first-aid-kit/LOD1.glb',type:'prop',required:true},
 {key:'backpack',path:'02_gear/hiking-backpack/LOD1.glb',type:'prop',required:true},
 {key:'scope',path:'04_weapons/attachments/rifle-scope.glb',type:'scope',required:false},
 {key:'furniture_sofa',path:'06_environment/furniture/sofa/LOD1.glb',type:'prop',required:false},
 {key:'furniture_table',path:'06_environment/furniture/dining-table/LOD1.glb',type:'prop',required:false},
 {key:'rock',path:'06_environment/nature/granite-boulder/LOD1.glb',type:'prop',required:false},
 {key:'bamboo_real',path:'06_environment/nature/bamboo-clump/LOD1.glb',type:'prop',required:false}
];
const reports=[],credits=new Set(),manifest={};
const hash=b=>createHash('sha256').update(b).digest('hex');
function write(path,bytes){writeFileSync(path,bytes);manifest[path.slice(out.length+1)]={bytes:bytes.byteLength,sha256:hash(bytes)};}
function floatBytes(values){const b=Buffer.alloc(values.length*4);values.forEach((v,i)=>b.writeFloatLE(v,i*4));return b;}
function uintBytes(values){const b=Buffer.alloc(values.length*4);values.forEach((v,i)=>b.writeUInt32LE(v,i*4));return b;}
function safeSource(s){
 const r=downloads.find(r=>r.path===s.path);
 if(!r)throw new Error('No per-file provenance: '+s.path);
 const source=sources[r.sourceId];if(!source)throw new Error('Unknown source '+r.sourceId);
 if(!/CC0|CC-BY-4.0/.test(source.license))throw new Error('Unapproved redistribution license '+source.license);
 const bytes=readFileSync(join(collection,s.path));
 if(hash(bytes)!==r.sha256)throw new Error('Source hash mismatch '+s.path);
 credits.add((source.required_credit || source.author+' — '+source.source+' — '+source.license).replace('Unmodified source files.','Native derivative; geometry and textures converted as described below.'));
 return {r,source};
}
function makeTangents(position,normal,uv,ids){
 const a=Array.from({length:position.getCount()},()=>vec3.create()),b=Array.from({length:position.getCount()},()=>vec3.create());
 if(uv)for(let k=0;k<ids.length;k+=3){
  const ns=ids.slice(k,k+3),p=ns.map(i=>position.getElement(i,[])),t=ns.map(i=>uv.getElement(i,[]));
  const e1=vec3.subtract(vec3.create(),p[1],p[0]),e2=vec3.subtract(vec3.create(),p[2],p[0]);
  const s1=t[1][0]-t[0][0],s2=t[2][0]-t[0][0],t1=t[1][1]-t[0][1],t2=t[2][1]-t[0][1],den=s1*t2-s2*t1;
  if(Math.abs(den)<1e-10)continue;
  const sd=vec3.scale(vec3.create(),vec3.subtract(vec3.create(),vec3.scale(vec3.create(),e1,t2),vec3.scale(vec3.create(),e2,t1)),1/den);
  const td=vec3.scale(vec3.create(),vec3.subtract(vec3.create(),vec3.scale(vec3.create(),e2,s1),vec3.scale(vec3.create(),e1,s2)),1/den);
  for(const i of ns){vec3.add(a[i],a[i],sd);vec3.add(b[i],b[i],td);}
 }
 return a.map((v,i)=>{
  const n=normal.getElement(i,[]);vec3.scaleAndAdd(v,v,n,-vec3.dot(n,v));
  if(vec3.length(v)<1e-8)vec3.cross(v,Math.abs(n[1])<.9?[0,1,0]:[1,0,0],n);
  vec3.normalize(v,v);const handed=vec3.dot(vec3.cross(vec3.create(),n,v),b[i])<0?-1:1;
  return [v[0],v[1],v[2],handed];
 });
}
for(const spec of specs){
 const input=join(collection,spec.path);
 if(!existsSync(input)){if(spec.required)throw new Error('Required real model missing: '+spec.path);continue;}
 const provenance=safeSource(spec),doc=await io.read(input);
 await doc.transform(dequantize());
 const folder=join(out,spec.key);mkdirSync(folder,{recursive:true});
 const positions=[],normals=[],uvs=[],tangents=[],materials=[],matIndex=new Map(),indices=[];
 let mirroredNodes=0;
 const scene=doc.getRoot().getDefaultScene()??doc.getRoot().listScenes()[0];
 if(!scene)throw new Error('Scene missing '+spec.path);
 const nodes=[];scene.traverse(n=>{if(n.getMesh())nodes.push(n);});
 for(const node of nodes){
  if(node.getSkin())throw new Error('Static importer refuses skinned data '+spec.path);
  const m=node.getWorldMatrix(),nm=mat3.create(),linear=mat3.fromMat4(mat3.create(),m),det=mat3.determinant(linear);if(!mat3.normalFromMat4(nm,m)||Math.abs(det)<1e-9)throw new Error('Singular node matrix');if(det<0)mirroredNodes++;
  for(const prim of node.getMesh().listPrimitives()){
   if(prim.getMode()!==4)throw new Error('Only triangle primitives supported');
   const p=prim.getAttribute('POSITION'),n=prim.getAttribute('NORMAL'),uv=prim.getAttribute('TEXCOORD_0'),tan=prim.getAttribute('TANGENT');
   if(!p||!n)throw new Error('Positions and normals required');
   const material=prim.getMaterial();
   let mi=matIndex.get(material);if(mi===undefined){mi=materials.length;matIndex.set(material,mi);materials.push(material);indices.push([]);}
   const offset=positions.length/3;
   const accessor=prim.getIndices(),ids=accessor?Array.from(accessor.getArray()):Array.from({length:p.getCount()},(_,i)=>i);
   if(ids.length%3)throw new Error('Nontriangle index count');
   const fallback=tan?null:makeTangents(p,n,uv,ids);
   for(let i=0;i<p.getCount();i++){
    const v=p.getElement(i,[]),vn=n.getElement(i,[]),vp=vec3.transformMat4(vec3.create(),v,m),normal=vec3.normalize(vec3.create(),vec3.transformMat3(vec3.create(),vn,nm));
    positions.push(...vp);normals.push(...normal);
    const st=uv?uv.getElement(i,[]):[0,0];uvs.push(st[0],st[1]);
    const t=tan?tan.getElement(i,[]):fallback[i],tv=vec3.transformMat3(vec3.create(),t,linear);
    vec3.scaleAndAdd(tv,tv,normal,-vec3.dot(tv,normal));vec3.normalize(tv,tv);
    tangents.push(tv[0],tv[1],tv[2],t[3]*(det<0?-1:1));
   }
   if(det<0)for(let i=0;i<ids.length;i+=3){const swap=ids[i+1];ids[i+1]=ids[i+2];ids[i+2]=swap;}
   for(const i of ids)indices[mi].push(i+offset);
  }
 }
 if(!positions.length||positions.length/3>85000||indices.flat().length/3>140000||materials.length>24)throw new Error('Native mobile model budget exceeded '+spec.key);
 const min=[Infinity,Infinity,Infinity],max=[-Infinity,-Infinity,-Infinity];
 for(let i=0;i<positions.length;i++) {if(!Number.isFinite(positions[i])||!Number.isFinite(normals[i]))throw new Error('Nonfinite geometry');const a=i%3;min[a]=Math.min(min[a],positions[i]);max[a]=Math.max(max[a],positions[i]);}
 const size=max.map((v,i)=>v-min[i]),cx=(min[0]+max[0])/2,cz=(min[2]+max[2])/2;
 if(size.some(v=>!Number.isFinite(v)||v>80))throw new Error('Unexpected model dimensions');
 // Tevy weapons face +Z. Game actors and held weapons face -Z.
 // Grip origin is set near the receiver; all transforms are uniform.
 const scale=spec.type==='weapon'?spec.length/size[2]:1;
 const gripY=min[1]+size[1]*.30,gripZ=min[2]+size[2]*.32;
 for(let i=0;i<positions.length;i+=3){
  let [x,y,z]=positions.slice(i,i+3);
  if(spec.type==='weapon'){positions[i]=-(x-cx)*scale;positions[i+1]=(y-gripY)*scale;positions[i+2]=-(z-gripZ)*scale;normals[i]*=-1;normals[i+2]*=-1;tangents[(i/3)*4]*=-1;tangents[(i/3)*4+2]*=-1;}
  else if(spec.type==='scope'){positions[i]=z-cz;positions[i+1]=y-min[1];positions[i+2]=-(x-cx);const nx=normals[i],tx=tangents[(i/3)*4];normals[i]=normals[i+2];normals[i+2]=-nx;tangents[(i/3)*4]=tangents[(i/3)*4+2];tangents[(i/3)*4+2]=-tx;}
  else {positions[i]=x-cx;positions[i+1]=y-min[1];positions[i+2]=z-cz;}
 }
 if(![...positions,...normals,...uvs,...tangents].every(Number.isFinite))throw new Error('Nonfinite native vertex payload');
 const vertexData=[];
 for(let i=0;i<positions.length;i+=3)vertexData.push(...positions.slice(i,i+3),...normals.slice(i,i+3));
 write(join(folder,'idle0.bin'),floatBytes(vertexData));write(join(folder,'uv.bin'),floatBytes(uvs));write(join(folder,'tangents.bin'),floatBytes(tangents));
 const scratch=mkdtempSync(join(tmpdir(),'langviet-ktx-')),textureCache=new Map();
 async function png(texture,channel){
  if(!texture)return null;
  const token=doc.getRoot().listTextures().indexOf(texture)+'-'+(channel??'rgba');if(textureCache.has(token))return textureCache.get(token);
  let bytes=Buffer.from(texture.getImage()??[]);if(!bytes.length)throw new Error('Empty source texture');
  if(texture.getMimeType()==='image/ktx2'){
   const source=join(scratch,token+'.ktx2'),target=join(scratch,token+'.png');writeFileSync(source,bytes);
   execFileSync(process.env.KTX_EXECUTABLE??'ktx',['extract','--transcode','rgba8',source,target],{stdio:['ignore','pipe','pipe']});bytes=readFileSync(target);
  }
  const raw=await sharp(bytes).resize({width:1024,height:1024,fit:'inside',withoutEnlargement:true}).raw({depth:'uchar'}).toBuffer({resolveWithObject:true});
  // Copy numeric data channels explicitly; never gamma-convert roughness or normal values.
  const rgba=Buffer.alloc(raw.info.width*raw.info.height*4);
  for(let pixel=0;pixel<raw.info.width*raw.info.height;pixel++){
   const at=pixel*raw.info.channels,to=pixel*4;
   if(channel!==undefined){const v=raw.data[at+Math.min(channel,raw.info.channels-1)];rgba[to]=v;rgba[to+1]=v;rgba[to+2]=v;rgba[to+3]=255;}
   else{const gray=raw.info.channels<3;rgba[to]=raw.data[at];rgba[to+1]=raw.data[at+(gray?0:1)];rgba[to+2]=raw.data[at+(gray?0:2)];rgba[to+3]=raw.info.channels===2?raw.data[at+1]:raw.info.channels===4?raw.data[at+3]:255;}
  }
  const data=await sharp(rgba,{raw:{width:raw.info.width,height:raw.info.height,channels:4}}).png({compressionLevel:9}).toBuffer();
  const filename='tex_'+token+'.png';write(join(folder,filename),data);textureCache.set(token,filename);return filename;
 }
 const mats=[];
 try {
  for(let i=0;i<materials.length;i++){
   const m=materials[i],idx=indices[i];if(!idx.length)throw new Error('Empty material group');
   write(join(folder,'mat'+i+'.idx'),uintBytes(idx));
   const normal=m?.getNormalTexture(),mr=m?.getMetallicRoughnessTexture();
   mats.push({indices:'mat'+i+'.idx',count:idx.length,texture:await png(m?.getBaseColorTexture()),normal:await png(normal),roughness:await png(mr,1),metalness:await png(mr,2),color:m?.getBaseColorFactor()??[1,1,1,1],metallicFactor:m?.getMetallicFactor()??0,roughnessFactor:m?.getRoughnessFactor()??1,physicallyBased:true,doubleSided:m?.getDoubleSided()??false});
  }
 }finally{rmSync(scratch,{recursive:true,force:true});}
 const meta={version:1,vertexCount:positions.length/3,triangles:indices.reduce((v,a)=>v+a.length/3,0),materials:mats,tangents:'tangents.bin',clips:{idle:{duration:1,frames:['idle0.bin']}}};
 write(join(folder,'mesh.json'),Buffer.from(JSON.stringify(meta)));
 reports.push({key:spec.key,path:spec.path,sourceSha256:provenance.r.sha256,source:provenance.source.source,license:provenance.source.license,sourceBounds:{min,max,size},vertexCount:meta.vertexCount,triangles:meta.triangles,materialCount:mats.length,mirroredNodes,nativeTransform:spec.type==='weapon'?'uniform scale; +Z to -Z; grip-centered':spec.type==='scope'?'long axis X to -Z; centered; base Y=0':'center X/Z; base Y=0',textureLimit:1024});
 console.log('NATIVE_MODEL',spec.key,meta.vertexCount,meta.triangles,mats.length);
}
if(reports.filter(r=>['rifle','pistol','shotgun','medkit'].includes(r.key)).length!==4)throw new Error('Required native combat models not produced');
write(join(out,'conversion_report.json'),Buffer.from(JSON.stringify(reports,null,2)));
write(join(out,'CREDITS.txt'),Buffer.from([...credits].join('\n')+'\nNative conversions: geometry transformed to engine coordinates; textures decoded/resized to RGBA PNG; metallic/roughness channels separated. Original source notices retained.\n'));
writeFileSync(join(out,'manifest.json'),JSON.stringify(manifest,null,2));
console.log('NATIVE_MODELS_DONE',reports.length,'models',Object.values(manifest).reduce((n,v)=>n+v.bytes,0),'bytes');
