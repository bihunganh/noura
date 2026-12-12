// Target-Linux capsule port. No constructor IO or implicit activation; the
// existing artifact verifier and Python decoder/policy remain authoritative.
import {spawn} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {isAbsolute,join} from 'node:path';
import {createHash} from 'node:crypto';
import {verifyNormalizedArtifact} from '../proposals/progress_media_artifact_ports.mjs';
const fail=()=>{throw new Error('PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE');};
const need=v=>{if(!v)fail();};
const sha=b=>createHash('sha256').update(b).digest('hex');
export function createLinuxPhotoNormalizer({capsuleRoot,capsuleSha256,isEnabled=()=>false}){
  need(typeof capsuleRoot==='string'&&isAbsolute(capsuleRoot)&&/^[0-9a-f]{64}$/.test(capsuleSha256)&&typeof isEnabled==='function');
  const enabled=()=>{try{return isEnabled()===true;}catch(_){return false;}};
  return async({inputBytes,signal})=>{
    need(enabled()&&process.platform==='linux'&&process.arch==='x64'&&signal instanceof AbortSignal&&!signal.aborted&&inputBytes instanceof Uint8Array&&inputBytes.length>0&&inputBytes.length<=10485760);
    const abort=new AbortController(),stop=()=>abort.abort();let child,encoded,size=0;const chunks=[],input=Uint8Array.from(inputBytes);
    signal.addEventListener('abort',stop,{once:true});if(signal.aborted)stop();const timer=setTimeout(stop,15000);
    const active=()=>need(enabled()&&!abort.signal.aborted);
    try{
      const raw=await readFile(join(capsuleRoot,'capsule.json'),{signal:abort.signal});need(sha(raw)===capsuleSha256);const manifest=JSON.parse(raw);need(manifest.kind==='NOURA_LINUX_PHOTO_CAPSULE_V1');
      for(const name of ['python/bin/python3.14','worker/linux_normalize.py','worker/media_normalize_v01.py']){active();need(sha(await readFile(join(capsuleRoot,name),{signal:abort.signal}))===manifest.files_sha256[name]);}
      active();child=spawn(join(capsuleRoot,'python/bin/python3.14'),['-I','-S','-B',join(capsuleRoot,'worker/linux_normalize.py'),'--worker'],{env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'},stdio:['pipe','pipe','ignore']});
      await new Promise((resolve,reject)=>{
        let bad=false;const kill=()=>{bad=true;child.kill('SIGKILL');};abort.signal.addEventListener('abort',kill,{once:true});if(abort.signal.aborted)kill();
        child.on('error',()=>{bad=true;});child.stdin.on('error',()=>{bad=true;});child.stdout.on('error',kill);
        child.stdout.on('data',chunk=>{if(bad||chunk.length>5242880+4104-size){chunk.fill(0);kill();return;}chunks.push(Buffer.from(chunk));size+=chunk.length;chunk.fill(0);});
        child.on('close',code=>{abort.signal.removeEventListener('abort',kill);if(bad||code!==0||abort.signal.aborted)reject(new Error('PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE'));else resolve();});
        const head=Buffer.alloc(4);head.writeUInt32BE(input.length);child.stdin.write(head);child.stdin.end(input);
      });
      active();need(size>=8);encoded=Buffer.concat(chunks,size);const n=encoded.readUInt32BE(0);need(n<=4096&&n+8<=size);
      const descriptor=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(encoded.subarray(4,4+n))),length=encoded.readUInt32BE(4+n);need(length===size-8-n&&descriptor.normalizer_build_sha256===capsuleSha256);
      const jpeg=Uint8Array.from(encoded.subarray(8+n));try{const checked=verifyNormalizedArtifact(jpeg,descriptor);active();return {descriptor:checked,jpegBytes:jpeg};}catch(_){jpeg.fill(0);fail();}
    }catch(_){fail();}
    finally{clearTimeout(timer);signal.removeEventListener('abort',stop);stop();input.fill(0);encoded?.fill(0);for(const chunk of chunks)chunk.fill(0);}
  };
}
