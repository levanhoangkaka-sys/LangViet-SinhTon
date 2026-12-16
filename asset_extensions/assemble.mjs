import {Document,NodeIO} from '@gltf-transform/core';
import {ALL_EXTENSIONS} from '@gltf-transform/extensions';
import {mergeDocuments,unpartition,dedup,prune} from '@gltf-transform/functions';
import {MeshoptDecoder,MeshoptEncoder} from 'meshoptimizer';
import {readFileSync,writeFileSync,mkdirSync,existsSync,readdirSync} from 'node:fs';
import {join,resolve} from 'node:path';
const root=resolve(process.argv[2]);
await Promise.all([MeshoptDecoder.ready,MeshoptEncoder.ready]);
const io=new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({'meshopt.decoder':MeshoptDecoder,'meshopt.encoder':MeshoptEncoder});
const doc=new Document(),scene=doc.createScene('LangViet_96m_Demonstration');
doc.getRoot().setDefaultScene(scene);
Object.assign(doc.getRoot().getAsset(),{version:'2.0',generator:'LangViet asset assembly',copyright:'Scene assembly CC0. Assets: tevy CC0, Poly Haven CC0. See sources.json.'});
const buffer=doc.createBuffer('terrain');
const texture=(name,file)=>doc.createTexture(name).setImage(new Uint8Array(readFileSync(file))).setMimeType(file.endsWith('.png')?'image/png':'image/jpeg');
function material(name,id){
 const dir=join(root,'09_pbr',id),m=doc.createMaterial(name).setMetallicFactor(0).setRoughnessFactor(1);
 for(const [stem,setter] of [['basecolor','setBaseColorTexture'],['normal','setNormalTexture'],['roughness','setMetallicRoughnessTexture']]){
  const file=['.jpg','.png'].map(e=>join(dir,stem+e)).find(existsSync);if(file)m[setter](texture(name+'_'+stem,file));
 }
 return m;
}
const grass=material('Grass_2K','aerial_grass_rock'),asphalt=material('Road_2K','asphalt_02');
function surface(name,sizeX,sizeZ,steps,mat,height=(x,z)=>0,y=0){
 const pos=[],norm=[],uv=[],idx=[];
 for(let z=0;z<=steps;z++)for(let x=0;x<=steps;x++){
  const px=(x/steps-.5)*sizeX,pz=(z/steps-.5)*sizeZ,h=height(px,pz);
  const dx=(height(px+.1,pz)-height(px-.1,pz))/.2,dz=(height(px,pz+.1)-height(px,pz-.1))/.2,d=Math.hypot(dx,1,dz);
  pos.push(px,h+y,pz);norm.push(-dx/d,1/d,-dz/d);uv.push(px/4,pz/4);
 }
 for(let z=0;z<steps;z++)for(let x=0;x<steps;x++){const a=z*(steps+1)+x,b=a+steps+1;idx.push(a,b,a+1,a+1,b,b+1);}
 const acc=(n,t,a)=>doc.createAccessor(n).setBuffer(buffer).setType(t).setArray(a);
 const primitive=doc.createPrimitive().setAttribute('POSITION',acc(name+'_p','VEC3',new Float32Array(pos))).setAttribute('NORMAL',acc(name+'_n','VEC3',new Float32Array(norm))).setAttribute('TEXCOORD_0',acc(name+'_uv','VEC2',new Float32Array(uv))).setIndices(acc(name+'_i','SCALAR',new Uint32Array(idx))).setMaterial(mat);
 const mesh=doc.createMesh(name).addPrimitive(primitive),node=doc.createNode(name).setMesh(mesh);
 scene.addChild(node);return node;
}
const height=(x,z)=>{const t=Math.max(0,Math.min(1,(Math.max(Math.abs(x),Math.abs(z))-25)/20));return Math.sin(x*.11)*Math.cos(z*.13)*2.4*t*t*(3-2*t);};
surface('Terrain_96m',96,96,96,grass,height);
surface('Main_Road',6,48,1,asphalt,()=>0,.025);
const cache=new Map(),placements=[];
function copyNode(n){
 const c=doc.createNode(n.getName()).setMatrix(n.getMatrix()).setExtras({...n.getExtras()});
 if(n.getMesh())c.setMesh(n.getMesh());
 const w=n.getWeights();if(w?.length)c.setWeights(w);
 for(const ch of n.listChildren())c.addChild(copyNode(ch));
 return c;
}
async function instance(rel,name,xyz,ry=0){
 const file=join(root,rel);if(!existsSync(file))return null;
 if(!cache.has(rel)){
  const src=await io.read(file);
  for(const e of src.getRoot().listExtensionsUsed())if(e.extensionName==='EXT_meshopt_compression')e.dispose();
  const map=mergeDocuments(doc,src),wrap=doc.createNode('template_'+name);
  for(const s of src.getRoot().listScenes()){
   const target=map.get(s);
   for(const n of [...target.listChildren()]){target.removeChild(n);wrap.addChild(n);}
   target.dispose();
  }
  cache.set(rel,wrap);
 }
 const n=copyNode(cache.get(rel)).setName(name).setTranslation(xyz).setRotation([0,Math.sin(ry/2),0,Math.cos(ry/2)]);
 scene.addChild(n);placements.push({source:rel,name,translation:xyz,rotationY:ry});return n;
}
for(const [i,x,z] of [[0,-12,-13],[1,12,-13],[2,-12,12],[3,12,12]]){
 await instance('06_environment/buildings/apartment-room/LOD1.glb','Furnished_Room_'+i,[x,0,z],i%2?Math.PI:0);
}
for(const [i,x,z] of [[0,-27,-16],[1,27,-16],[2,-27,15],[3,27,15]]){
 await instance('06_environment/buildings/village-house/LOD1.glb','House_'+i,[x,height(x,z),z],i%2?Math.PI:0);
}
await instance('06_environment/buildings/village-shop/LOD1.glb','Shop',[0,0,22],Math.PI);
await instance('06_environment/buildings/abandoned-warehouse/LOD1.glb','Warehouse',[-27,height(-27,-33),-33]);
for(let i=0;i<16;i++){
 const angle=i*2.3999632297,x=Math.cos(angle)*(30+(i%3)*5),z=Math.sin(angle)*(30+(i%3)*5);
 await instance('06_environment/nature/bamboo-clump/LOD1.glb','Bamboo_'+i,[x,height(x,z),z]);
}
for(let i=0;i<24;i++){
 const x=(i%6-2.5)*12,z=(Math.floor(i/6)-1.5)*18;
 if(Math.abs(x)<5)continue;
 await instance('06_environment/nature/grass-clump/LOD2.glb','Grass_'+i,[x,height(x,z)+.02,z]);
}
for(const [i,x,z] of [[0,-35,28],[1,34,25],[2,31,-27]]){
 await instance('06_environment/nature/granite-boulder/LOD1.glb','Rock_'+i,[x,height(x,z),z]);
}
await instance('05_vehicles/family-sedan/LOD1.glb','Car',[-1.8,.03,-7]);
await instance('05_vehicles/motor-scooter/LOD1.glb','Scooter',[4,.03,9]);
let doors=0;
for(const n of [...doc.getRoot().listNodes()]){
 if(n.getName()==='door' && n.listParents().some(p=>p.propertyType==='Node') && !n.getName().startsWith('template')){
  // Only animate nodes that belong to the visible scene, not unused templates.
  let top=n,parents=top.listParents().filter(p=>p.propertyType==='Node');
  while(parents.length){top=parents[0];parents=top.listParents().filter(p=>p.propertyType==='Node');}
  if(!scene.listChildren().includes(top))continue;
  const rest=n.getRotation(),ang=Math.PI/2;
  const q=[rest[0]*Math.cos(ang/2)-rest[2]*Math.sin(ang/2),rest[1]*Math.cos(ang/2)+rest[3]*Math.sin(ang/2),rest[2]*Math.cos(ang/2)+rest[0]*Math.sin(ang/2),rest[3]*Math.cos(ang/2)-rest[1]*Math.sin(ang/2)];
  const input=doc.createAccessor().setBuffer(buffer).setType('SCALAR').setArray(new Float32Array([0,1]));
  const output=doc.createAccessor().setBuffer(buffer).setType('VEC4').setArray(new Float32Array([...rest,...q]));
  const sampler=doc.createAnimationSampler().setInput(input).setOutput(output).setInterpolation('LINEAR');
  const channel=doc.createAnimationChannel().setTargetNode(n).setTargetPath('rotation').setSampler(sampler);
  doc.createAnimation('door_'+doors+'_open').addSampler(sampler).addChannel(channel);doors++;
 }
}
await doc.transform(prune(),dedup(),unpartition());
const dir=join(root,'06_environment/maps');mkdirSync(dir,{recursive:true});
const output=join(dir,'village_96m_demo.glb');await io.write(output,doc);
const check=await io.read(output);
if(check.getRoot().listScenes().length!==1 || placements.length<30)throw new Error('Assembly validation failed');
writeFileSync(join(dir,'scene_recipe.json'),JSON.stringify({kind:'original assembly sample, not final battle royale gameplay map',license:'CC0-1.0',size_m:[96,96],terrain:'procedural original',underlyingAssets:['tevy CC0','Poly Haven CC0'],placements,animatedDoorCount:doors,iphoneBenchmark:'not performed'},null,2));
console.log('MAP_ASSEMBLED',placements.length,'placements',doors,'animated doors');
