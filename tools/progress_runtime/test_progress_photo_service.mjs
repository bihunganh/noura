import assert from 'node:assert/strict';
import test from 'node:test';
import net from 'node:net'; import tls from 'node:tls'; import dns from 'node:dns';
import {createProgressPhotoService} from '../../supabase/proposals/progress_photo_service.mjs';
const no=()=>{throw new Error('NO_NETWORK');};net.connect=no;net.createConnection=no;tls.connect=no;dns.lookup=no;globalThis.fetch=no;
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',hex='a'.repeat(64);
const deferred=()=>{let resolve;const promise=new Promise(r=>{resolve=r;});return{promise,resolve};};
const tick=()=>new Promise(r=>setImmediate(r));
function fixture(patch={}){
  const f={enabled:true,io:0,releases:0};
  const config={fetch:()=>{f.io++;no();},connect:()=>{f.io++;no();},publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',
    normalizer:{pythonExecutable:'C:/Synthetic/python.exe',expectedPythonSha256:hex,expectedWorkerSha256:hex,expectedCapsuleSha256:hex},approvedBuildSha256:hex,
    admit:async()=>()=>{},admitWorker:async()=>null,verifyProviderContract:no,isEnabled:()=>f.enabled,...patch};
  f.service=createProgressPhotoService(config);return f;
}
test('default service gate denies all six SDK routes and worker before IO',async()=>{
  const f=fixture({isEnabled:undefined});assert.equal(f.io,0);
  for(const route of ['grant','read','upload','reconcile','delete','delete-status']){
    const r=await f.service.handle(new Request(origin+'/functions/v1/progress-media/'+route,{method:'POST'}));assert.equal(r.status,503);await r.body.cancel();
  }
  await assert.rejects(f.service.eraseOnce({signal:new AbortController().signal}),{message:'PRIVATE_MEDIA_UNAVAILABLE'});assert.equal(f.io,0);
});
test('mandatory shared admission and provider authority have no permissive fallback',()=>{
  for(const name of ['admit','admitWorker','verifyProviderContract'])assert.throws(()=>fixture({[name]:undefined}));
});
test('worker admission denial never queries or erases and cannot leak errors',async()=>{
  const f=fixture({admitWorker:async()=>{throw new Error('RAW_SECRET_PROVIDER');}});
  await assert.rejects(f.service.eraseOnce({signal:new AbortController().signal}),{message:'PRIVATE_MEDIA_UNAVAILABLE'});assert.equal(f.io,0);
});
test('cancel waiting for worker admission: return promptly, release late permit once, no dispatch',async()=>{
  const entered=deferred(),done=deferred(),abort=new AbortController();let f;
  f=fixture({admitWorker:async()=>{entered.resolve();await done.promise;return()=>{f.releases++;};}});
  const p=f.service.eraseOnce({signal:abort.signal});await entered.promise;abort.abort();await assert.rejects(p);
  done.resolve();await tick();assert.equal(f.releases,1);assert.equal(f.io,0);
});
test('gate closes during worker admission: late capacity released before any DB/Storage',async()=>{
  const entered=deferred(),done=deferred();let f;
  f=fixture({admitWorker:async()=>{entered.resolve();await done.promise;return()=>{f.releases++;};}});
  const p=f.service.reconcileErasure({signal:new AbortController().signal});await entered.promise;f.enabled=false;done.resolve();await assert.rejects(p);
  assert.equal(f.releases,1);assert.equal(f.io,0);
});
test('whole worker budget includes pending admission, with no late dispatch',async t=>{
  t.mock.timers.enable({apis:['setTimeout']});const entered=deferred(),done=deferred();let f;
  f=fixture({admitWorker:async()=>{entered.resolve();await done.promise;return()=>{f.releases++;};}});
  const p=f.service.eraseOnce({signal:new AbortController().signal});await entered.promise;const rejected=assert.rejects(p);t.mock.timers.tick(15000);await rejected;
  done.resolve();await tick();assert.equal(f.releases,1);assert.equal(f.io,0);
});
test('worker API is not reachable through the client HTTP handler',async()=>{
  const f=fixture();for(const route of ['erase-once','complete','worker','delete/worker']){
    const r=await f.service.handle(new Request(origin+'/functions/v1/progress-media/'+route,{method:'POST'}));assert.equal(r.status,404);await r.body.cancel();
  }assert.equal(f.io,0);
});
