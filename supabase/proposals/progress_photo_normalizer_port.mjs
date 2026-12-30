// Bounded bridge to the EXISTING pinned Python worker. Windows/offline capsule;
// not a Linux/Edge deployment artifact. Original image stays in RAM and pipes.
import {spawn} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {isAbsolute} from 'node:path';
import {createHash} from 'node:crypto';
import {verifyNormalizedArtifact} from './progress_media_artifact_ports.mjs';
const worker=fileURLToPath(new URL('./media_normalize_v01.py',import.meta.url));
const capsule=fileURLToPath(new URL('../../docs/m3/PROGRESS_M3_NORMALIZER_CODEC_CAPSULE_20261207.json',import.meta.url));
const hash=x=>createHash('sha256').update(x).digest('hex');
const hex=/^[0-9a-f]{64}$/;
const fail=()=>{throw new Error('PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE');};
export function createPinnedPhotoNormalizer({pythonExecutable,expectedPythonSha256,expectedWorkerSha256,expectedCapsuleSha256}) {
 if(typeof pythonExecutable!=='string'||!isAbsolute(pythonExecutable)||![expectedPythonSha256,expectedWorkerSha256,expectedCapsuleSha256].every(x=>typeof x==='string'&&hex.test(x)))fail();
 return async ({inputBytes,signal})=>{
  if(!(signal instanceof AbortSignal)||signal.aborted||!(inputBytes instanceof Uint8Array)||inputBytes.length<1||inputBytes.length>10485760)fail();
  const abort=new AbortController(),stop=()=>abort.abort();signal.addEventListener('abort',stop,{once:true});if(signal.aborted)stop();
  const timer=setTimeout(stop,15000);let input=Uint8Array.from(inputBytes),child;const chunks=[];let size=0,encoded;
  try {
   for(const [path,expected] of [[pythonExecutable,expectedPythonSha256],[worker,expectedWorkerSha256],[capsule,expectedCapsuleSha256]]) {
    if(abort.signal.aborted)fail();const bytes=await readFile(path,{signal:abort.signal});if(hash(bytes)!==expected)fail();
   }
   if(abort.signal.aborted)fail();
   // No ambient provider keys/PYTHONPATH; no payload, key or filename in argv.
   const allow=new Set(['PATH','SYSTEMROOT','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA','SYSTEMDRIVE']);
   const env=Object.fromEntries(Object.entries(process.env).filter(([k])=>allow.has(k.toUpperCase())));
   child=spawn(pythonExecutable,['-B','-S',worker,'--worker'],{env,windowsHide:true,stdio:['pipe','pipe','ignore']});
   await new Promise((resolve,reject)=>{
    let failed=false;
    const kill=()=>{failed=true;child.kill();};
    abort.signal.addEventListener('abort',kill,{once:true});if(abort.signal.aborted)kill();
    child.on('error',()=>{failed=true;});child.stdin.on('error',()=>{failed=true;});child.stdout.on('error',kill);
    child.stdout.on('data',chunk=>{
     if(failed||chunk.length>5242880+4104-size){chunk.fill(0);kill();return;}
     chunks.push(Buffer.from(chunk));size+=chunk.length;chunk.fill(0);
    });
    child.on('close',code=>{abort.signal.removeEventListener('abort',kill);if(failed||code!==0||abort.signal.aborted)reject(new Error('PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE'));else resolve();});
    const header=Buffer.alloc(4);header.writeUInt32BE(input.length);child.stdin.write(header);child.stdin.end(input);
   });
   if(abort.signal.aborted||size<8)fail();
   encoded=Buffer.concat(chunks,size);const n=encoded.readUInt32BE(0);
   if(n>4096||n+8>size)fail();
   const descriptor=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(encoded.subarray(4,4+n)));
   const length=encoded.readUInt32BE(4+n);if(length!==size-8-n)fail();
   const jpeg=Uint8Array.from(encoded.subarray(8+n));
   try {const checked=verifyNormalizedArtifact(jpeg,descriptor);if(abort.signal.aborted)fail();return {descriptor:checked,jpegBytes:jpeg};}
   catch(_){jpeg.fill(0);fail();}
  } catch(_){fail();}
  finally {clearTimeout(timer);signal.removeEventListener('abort',stop);stop();input?.fill(0);encoded?.fill(0);for(const chunk of chunks)chunk.fill(0);}
 };
}
