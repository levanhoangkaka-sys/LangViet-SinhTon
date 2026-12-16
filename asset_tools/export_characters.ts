/**
 * Export project characters from pinned MIT/CC0 Ara fork.
 * No Mixamo downloads or CMU motion data are used.
 */
import {mkdirSync,writeFileSync,readFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {buildHuman} from '../src/core/human';
import {DEFAULT_PARAMS,PRESETS} from '../src/core/params';
import {nodeLibrary} from './node-assets';
import {planExport,runExport} from '../src/export';
import {exportGLB} from '../src/export/glb';
import {CLIPS} from '../src/core/anim/clips';
import {Animator} from '../src/core/anim/evaluate';
const out=resolve(process.argv[2]);
const lib=await nodeLibrary();
const credits={source:'https://github.com/TuriaArt/3d-gen-TU',commit:'3d78dcad462feeeb64db7fe667a7c34105a10a45',assetLicense:'CC0-1.0',generatorLicense:'MIT',note:'Generated from CC0 MakeHuman data; original procedural animations from this pinned fork. No motion-capture dataset.'};
const manifest:any[]=[];
let base:any;
for(const gender of [1,0]){
  const sex=gender?'male':'female';
  for(const kind of ['default','soldier','survivor']){
    for(const detail of ['medium','low']){
      const preset=kind==='soldier'?'The Soldier':kind==='survivor'?'The Wasteland Survivor':gender?'Athletic man':'Athletic woman';
      const name=sex+'_'+kind+'_'+(detail==='medium'?'LOD0':'LOD1');
      const params:any={...DEFAULT_PARAMS,...PRESETS[preset],name,gender,age:0.5,asian:0.8,african:0.05,caucasian:0.15,detail,rig:'game',faceBones:false,animations:false,weapon:'none',underwear:true,facialHair:'none'};
      if(kind==='default'){params.outfit='none';params.top='tank_top';params.bottom='fatigue_pants';params.shoes='combat_boots';params.accessories=[];params.garmentStyles={tank_top:{pattern:'solid',color:'#dedbd1'},fatigue_pants:{pattern:'khaki',color:'#52594d'}};}
      params.hair=gender?'buzz':'ponytail01';
      const ch=await buildHuman(lib,params);
      const plan=planExport(ch,{mode:'rigged',format:'glb',clips:[],packaging:'embedded',clipMesh:false,rootMotion:false,loopSuffix:false,weaponFile:'held'});
      const f=await runExport(lib,ch,plan);
      const category=kind==='default'?'01_characters/default/'+sex:'02_skins/'+kind+'/'+sex;
      const dir=join(out,category);mkdirSync(dir,{recursive:true});
      writeFileSync(join(dir,name+'.glb'),f.data);
      writeFileSync(join(dir,name+'.params.json'),JSON.stringify(params,null,2));
      manifest.push({path:category+'/'+name+'.glb',sourceId:'ara-cc0',...credits,gender:sex,role:kind==='default'?'default_character':'replacement_skin',detail,bones:ch.rig?.bones.length,height_m:ch.height});
      if(gender===1 && kind==='default' && detail==='medium')base=ch;
      console.log('CHARACTER',name,f.data.length,ch.rig?.bones.length);
    }
  }
}
const clips=CLIPS.filter(c=>!['Emotes'].includes(c.category)&& !['paddle_canoe','paddle_kayak','row_boat','ride_horse','ride_bicycle','drive_boat','sword_idle','sword_slash','sword_block','punch'].includes(c.id));
const animator=new Animator(base.rig);
const baked=clips.map(c=>({name:c.id,loop:c.loop,...animator.bake(c,30,{rootMotion:false})}));
const anim=exportGLB(base.mesh,'LangViet_Procedural_Animations',new Map(),base.rig,baked,{meshless:true});
const animdir=join(out,'03_animations/ara_procedural');
mkdirSync(animdir,{recursive:true});
writeFileSync(join(animdir,'humanoid_game_rig.glb'),anim);
writeFileSync(join(animdir,'clips.json'),JSON.stringify(clips.map(c=>({id:c.id,name:c.name,duration:c.duration,loop:c.loop,category:c.category})),null,2));
writeFileSync(join(out,'00_docs/characters-generated.json'),JSON.stringify(manifest,null,2));
mkdirSync(join(out,'00_licenses/ara'),{recursive:true});
writeFileSync(join(out,'00_licenses/ara/MIT.txt'),readFileSync('LICENSE'));
writeFileSync(join(out,'00_licenses/ara/MakeHuman_CC0.txt'),readFileSync('scripts/ASSETS_LICENSE.txt'));
console.log('ANIMATION_LIBRARY',clips.length,anim.length);
