import {readFileSync,writeFileSync,readdirSync,statSync} from 'node:fs';
import {join,relative} from 'node:path';
import {NodeIO} from '@gltf-transform/core';
import {ALL_EXTENSIONS} from '@gltf-transform/extensions';
import {MeshoptDecoder} from 'meshoptimizer';
import validator from 'gltf-validator';
const root=process.argv[2],reports=[];
await MeshoptDecoder.ready;
const io=new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({'meshopt.decoder':MeshoptDecoder});
const walk=d=>readdirSync(d).flatMap(n=>statSync(join(d,n)).isDirectory()?walk(join(d,n)):[join(d,n)]);
for(const p of walk(root).filter(p=>p.endsWith('.glb'))){
 const b=readFileSync(p);
 const doc=await io.read(p);
 for(const a of doc.getRoot().listAccessors()){
  const data=a.getArray();if(!data)continue;
  for(let i=0;i<data.length;i++)if(!Number.isFinite(data[i]))throw new Error('Non-finite accessor '+p);
 }
 const r=await validator.validateBytes(new Uint8Array(b),{uri:relative(root,p),maxIssues:60});
 reports.push({path:relative(root,p),errors:r.issues.numErrors,warnings:r.issues.numWarnings,messages:r.issues.messages});
}
writeFileSync(join(root,'00_docs/gltf_validator.json'),JSON.stringify(reports,null,2));
const errors=reports.filter(r=>r.errors);
console.log('GLTF_VALIDATION',reports.length,'files',errors.length,'with errors');
if(errors.length){console.log(JSON.stringify(errors));process.exit(1);}
