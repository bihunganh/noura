import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createPinnedPhotoNormalizer} from '../../supabase/proposals/progress_photo_normalizer_port.mjs';
import {createProgressPhotoWriteRequestHandler} from '../../supabase/proposals/progress_photo_write_server.mjs';

const no=()=>{throw new Error('OFFLINE_NETWORK_FORBIDDEN');};net.connect=no;net.createConnection=no;tls.connect=no;dns.lookup=no;globalThis.fetch=no;
const root=new URL('../../',import.meta.url),hash=b=>createHash('sha256').update(b).digest('hex');
const env=Object.fromEntries(Object.entries(process.env).filter(([k])=>['PATH','SYSTEMROOT','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA','SYSTEMDRIVE'].includes(k.toUpperCase())));
const seed=JSON.parse(execFileSync('python',['-B','-c',`import sys,io,json,base64
sys.path.insert(0,'supabase/proposals')
from media_normalize_v01 import normalize_in_worker
from PIL import Image
b=io.BytesIO();Image.new('RGB',(21,13),'green').save(b,format='PNG')
d,j=normalize_in_worker(b.getvalue())
print(json.dumps({'original':base64.b64encode(b.getvalue()).decode(),'jpeg':base64.b64encode(j).decode(),'descriptor':d,'python':sys.executable}))`],{cwd:root,env,windowsHide:true,timeout:25000,maxBuffer:8*1024*1024,stdio:['ignore','pipe','ignore']}).toString());
const capsule=readFileSync(new URL('docs/m3/PROGRESS_M3_NORMALIZER_CODEC_CAPSULE_20261207.json',root));
const normalize=createPinnedPhotoNormalizer({pythonExecutable:seed.python,expectedPythonSha256:JSON.parse(capsule).Python_sha256,expectedWorkerSha256:hash(readFileSync(new URL('supabase/proposals/media_normalize_v01.py',root))),expectedCapsuleSha256:hash(capsule)});
const uid=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`,origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const owner=uid(1),session=uid(2),photo=uid(3),command=uid(5);
function bearer(extra={}){return 'Bearer '+Buffer.from('{"alg":"HS256"}').toString('base64url')+'.'+Buffer.from(JSON.stringify({sub:owner,session_id:session,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',is_anonymous:false,exp:4102444800,...extra})).toString('base64url')+'.c2ln';}
const json=(v,status=200)=>new Response(JSON.stringify(v),{status,headers:{'content-type':'application/json'}});
const deferred=()=>{let resolve;const promise=new Promise(r=>resolve=r);return {promise,resolve};};
function fixture(options={}) {
  const s={calls:[],events:[],stored:null,claimed:false,acked:false,ready:false,deletion:null,admitted:0,released:0,normalizations:0,auth:0};
  const fetch=async(url,o)=>{
    const name=url.split('/').at(-1);s.calls.push({url,method:o.method});s.events.push(name);
    assert.equal(new URL(url).origin,origin);assert.equal(o.redirect,'manual');assert.equal(o.credentials,'omit');assert.equal(o.cache,'no-store');
    if(name==='user') {s.auth++;assert.equal(o.headers.apikey,'sb_publishable_SYNTHETIC');if(options.authDenied||options.revokeAfterRequest&&s.deletion)return json({error:'RAW_PRIVATE_AUTH'},401);return json({id:options.wrongUser?uid(8):owner,is_anonymous:false});}
    assert.equal(o.headers.apikey,'sb_secret_SYNTHETIC');assert.equal(o.headers.authorization,undefined);
    const b=typeof o.body==='string'?JSON.parse(o.body):null;
    if(b){assert.equal(b.p_owner,owner);if(b.p_session!==undefined)assert.equal(b.p_session,session);}
    await options.onCall?.(name,o,s);
    if(name==='reserve_progress_photo_upload')return json({kind:'NOURA_PHOTO_UPLOAD_JOB_V1',owner_id:owner,photo_id:photo,date:'2026-12-10',timezone_snapshot:'UTC',state:s.claimed?'processing':'reserved',version:s.claimed?2:1,reservation_expires_at:'2099-01-01T00:00:00Z',reservation_usable:true,dispatch_claimed:s.claimed});
    if(name==='begin_progress_photo_processing')return json({kind:'NOURA_PHOTO_PROCESSING_V1',owner_id:owner,photo_id:photo,state:'processing',version:2});
    if(name==='claim_progress_photo_upload_fenced') {const fresh=!s.claimed;s.claimed=true;return json({kind:'DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1',ownerId:owner,photoId:photo,expectedVersion:2,contentSha256:seed.descriptor.content_sha256,storedBytes:seed.descriptor.stored_bytes,intentId:uid(4),dispatchAllowed:fresh});}
    if(name==='acknowledge_progress_photo_writer'){assert.ok(s.stored);assert.equal(b.p_intent,uid(4));s.acked=true;if(options.loseAck)throw new Error('RAW_PRIVATE_ACK');return json(true);}
    if(name==='lookup_progress_photo_upload')return json(options.missingUpload?null:{kind:'NOURA_PHOTO_UPLOAD_LOOKUP_V1',owner_id:owner,photo_id:photo,state:s.ready?'ready':'processing',version:s.ready?3:2,intent_version:2,...seed.descriptor});
    if(name==='publish_progress_photo_job_artifact'){s.ready=true;return json({photo_id:photo,state:'ready',version:3,content_sha256:seed.descriptor.content_sha256});}
    if(name==='request_progress_photo_erasure'){assert.equal(b.p_expected_version,3);assert.equal(b.p_command,command);assert.equal(b.p_confirmed,true);s.deletion='delete_pending';if(options.loseDelete)throw new Error('RAW_PRIVATE_DELETE');return json({owner_id:owner,photo_id:photo,command_id:command,tombstone_version:4,state:s.deletion});}
    if(name==='lookup_progress_photo_erasure_for_actor')return json(s.deletion===null?null:{kind:'NOURA_PHOTO_ERASURE_LOOKUP_V1',owner_id:owner,photo_id:photo,command_id:command,expected_version:3,state:s.deletion,version:s.deletion==='deleted'?5:4,absence_verified:s.deletion==='deleted'});
    assert.ok(url.includes('/storage/v1/object/'),'unexpected '+name);
    assert.equal(o.headers['x-upsert'],o.method==='POST'?'false':undefined);
    if(o.method==='POST'){assert.ok(s.claimed);s.stored=Uint8Array.from(o.body);if(options.loseUpload)throw new Error('RAW_PRIVATE_UPLOAD');return json({});}
    assert.equal(o.method,'GET');return new Response(s.stored,{headers:{'content-type':'image/jpeg'}});
  };
  const config={fetch,publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',normalize:async a=>{s.normalizations++;return normalize(a);},approvedBuildSha256:seed.descriptor.normalizer_build_sha256,wallNow:()=>Date.UTC(2026,11,10),admit:async a=>{s.admitted++;s.events.push(a.operation);if(options.denyAdmission)return null;await options.admit?.(a);return()=>{s.released++;};}};
  return {s,config,build:()=>createProgressPhotoWriteRequestHandler(config)};
}
function request(route='upload',options={}) {
  const deletion=route.startsWith('delete'),upload=route==='upload';
  const h={authorization:bearer(),'content-type':'application/octet-stream','x-noura-photo-protocol':deletion?'noura-progress-photo-delete-v1':'noura-progress-photo-upload-v1','x-noura-photo-id':photo,'x-noura-request-id':uid(9),'x-noura-user-confirmed':'true',...(deletion?{'x-noura-photo-version':'3','x-noura-command-id':command}:{}),...(upload?{'x-noura-photo-date':'2026-12-10','x-noura-timezone':'UTC','x-noura-preference-version':'1'}:{}),...options.headers};
  return new Request(options.url??origin+'/functions/v1/progress-media/'+route,{method:options.method??'POST',headers:h,body:options.body??new Uint8Array(upload?Buffer.from(seed.original,'base64'):[]),signal:options.signal,duplex:'half'});
}

test('composition constructs without IO; mandatory admission and approved decoder build fail closed',()=>{
  const f=fixture();assert.equal(typeof f.build(),'function');assert.deepEqual(f.s.calls,[]);
  for(const patch of [{admit:undefined},{normalize:undefined},{approvedBuildSha256:'bad'},{serverKey:'sb_publishable_WRONG'}])assert.throws(()=>createProgressPhotoWriteRequestHandler({...f.config,...patch}));
  assert.deepEqual(f.s.calls,[]);
});
test('SDK upload through actual decoder/verifier/ports fences before Storage and ACK before publish',async()=>{
  const f=fixture(),handler=f.build(),r=await handler(request());assert.equal(r.status,200);assert.equal((await r.json()).outcome,'APPLIED');
  assert.ok(f.s.events.indexOf('photo-upload')<f.s.events.indexOf('reserve_progress_photo_upload'));
  assert.ok(f.s.events.indexOf('claim_progress_photo_upload_fenced')<f.s.events.indexOf(photo+'.jpg'));
  assert.ok(f.s.events.indexOf('acknowledge_progress_photo_writer')<f.s.events.indexOf('publish_progress_photo_job_artifact'));
  assert.equal(f.s.normalizations,1);assert.equal(f.s.acked,true);assert.equal(f.s.released,1);assert.equal(hash(f.s.stored),seed.descriptor.content_sha256);
  assert.ok(f.s.calls.every(x=>!x.url.endsWith('/claim_progress_photo_upload')&&!x.url.includes('/bucket')&&!x.url.includes('/sign/')));
});
for(const route of ['reconcile','delete-status'])test(route+' missing status is unresolved without dispatch or normalization',async()=>{
  const f=fixture({missingUpload:true}),r=await f.build()(request(route));assert.equal(r.status,200);assert.equal((await r.json()).outcome,'UNRESOLVED');assert.equal(f.s.normalizations,0);assert.equal(f.s.released,1);
  assert.ok(f.s.calls.every(x=>x.url.endsWith('/user')||x.url.endsWith(route==='reconcile'?'/lookup_progress_photo_upload':'/lookup_progress_photo_erasure_for_actor')));
});
test('lost upload response is not ACKed; replacement host recovery only reads/publishes and never uploads twice',async()=>{
  const f=fixture({loseUpload:true});assert.equal((await (await f.build()(request())).json()).outcome,'UNRESOLVED');assert.equal(f.s.acked,false);const before=f.s.calls.length;
  assert.equal((await (await f.build()(request('reconcile'))).json()).outcome,'APPLIED');assert.ok(f.s.calls.slice(before).every(x=>x.url.endsWith('/user')||x.url.endsWith('/lookup_progress_photo_upload')||x.method==='GET'||x.url.endsWith('/publish_progress_photo_job_artifact')));
  assert.equal(f.s.calls.filter(x=>x.url.includes('/storage/')&&x.method==='POST').length,1);assert.equal(f.s.acked,false);
  // Readback can publish, but cannot prove a previously unknown writer settled.
  // The separate erasure worker will continue to quarantine that writer.
});
test('lost writer ACK remains unresolved and never grants a second upload',async()=>{
  const f=fixture({loseAck:true});assert.equal((await (await f.build()(request())).json()).outcome,'UNRESOLVED');assert.equal(f.s.ready,false);
  assert.equal((await (await f.build()(request())).json()).outcome,'UNRESOLVED');assert.equal(f.s.calls.filter(x=>x.url.includes('/storage/')&&x.method==='POST').length,1);
});
test('confirmed delete is tombstone only; verified later status never invokes worker/Storage',async()=>{
  const f=fixture(),h=f.build();let r=await h(request('delete'));assert.equal((await r.json()).outcome,'DELETE_PENDING');f.s.deletion='deleted';r=await h(request('delete-status'));assert.equal((await r.json()).outcome,'DELETED');assert.equal(f.s.released,2);
  assert.ok(f.s.calls.every(x=>x.url.endsWith('/user')||x.url.endsWith('/request_progress_photo_erasure')||x.url.endsWith('/lookup_progress_photo_erasure_for_actor')));
});
test('lost tombstone reply keeps durable outcome and status-only recovery does not replay request',async()=>{
  const f=fixture({loseDelete:true});const r=await f.build()(request('delete'));assert.equal(r.status,503);assert.equal((await r.text()).includes('RAW_PRIVATE'),false);
  assert.equal((await (await f.build()(request('delete-status'))).json()).outcome,'DELETE_PENDING');assert.equal(f.s.calls.filter(x=>x.url.endsWith('/request_progress_photo_erasure')).length,1);
});
for(const url of [origin+'/functions/v1/progress-media/erase-once',origin+'/functions/v1/progress-media/complete',origin+'/functions/v1/progress-media/read',origin+'/functions/v1/progress-media/upload?debug=1','https://other.invalid/functions/v1/progress-media/upload'])test('unknown/foreign route denies before credentials/admission: '+new URL(url).pathname,async()=>{
  const f=fixture(),r=await f.build()(request('upload',{url}));assert.equal(r.status,404);assert.deepEqual(f.s.calls,[]);assert.equal(f.s.admitted,0);assert.match(r.headers.get('cache-control'),/no-store/);
});
for(const route of ['upload','reconcile','delete','delete-status'])test(route+' cannot bypass mandatory admission or send body to decoder',async()=>{
  const f=fixture({denyAdmission:true}),r=await f.build()(request(route));assert.notEqual(r.status,200);assert.equal(f.s.normalizations,0);assert.equal(f.s.calls.length,1);assert.equal(f.s.released,0);
});
for(const options of [{authDenied:true},{wrongUser:true}])test('Auth rejection cannot touch service RPC or admission '+JSON.stringify(options),async()=>{
  const f=fixture(options),r=await f.build()(request('delete'));assert.notEqual(r.status,200);assert.equal(f.s.admitted,0);assert.equal(f.s.calls.length,1);
});
test('anonymous/expired bearer cannot admit or dispatch despite synthetic Auth success',async()=>{
  for(const claims of [{is_anonymous:true},{exp:1},{session_id:'invalid'},{iss:'https://other.invalid/auth/v1'}]){const f=fixture(),r=await f.build()(request('delete',{headers:{authorization:bearer(claims)}}));assert.notEqual(r.status,200);assert.equal(f.s.admitted,0);assert.equal(f.s.calls.length,1);}
});
test('late admission after cancel releases once without SQL/normalization',async()=>{
  const entered=deferred(),done=deferred(),abort=new AbortController(),f=fixture({admit:async()=>{entered.resolve();await done.promise;}});
  const p=f.build()(request('upload',{signal:abort.signal}));await entered.promise;abort.abort();assert.equal((await p).status,503);done.resolve();await new Promise(r=>setImmediate(r));assert.equal(f.s.released,1);assert.equal(f.s.normalizations,0);assert.equal(f.s.calls.length,1);
});
test('pre-aborted request and owner-spoof header dispatch nothing',async()=>{
  const abort=new AbortController();abort.abort();for(const extra of [{signal:abort.signal},{headers:{'x-noura-owner-id':uid(8)}}]){const f=fixture();assert.notEqual((await f.build()(request('delete',extra))).status,200);assert.deepEqual(f.s.calls,[]);}
});
test('revocation after tombstone preserves mutation but denies success disclosure',async()=>{
  const f=fixture({revokeAfterRequest:true}),r=await f.build()(request('delete'));assert.equal(r.status,503);assert.equal(f.s.deletion,'delete_pending');assert.equal(f.s.released,1);assert.equal((await r.text()).includes('DELETE_PENDING'),false);
});
test('canceled upload cannot ACK or publish a late successful Storage result',async()=>{
  const entered=deferred(),done=deferred(),abort=new AbortController();
  const f=fixture({onCall:async(name,o)=>{if(name===photo+'.jpg'&&o.method==='POST'){entered.resolve();await done.promise;}}});
  const p=f.build()(request('upload',{signal:abort.signal}));await entered.promise;abort.abort();assert.equal((await p).status,503);done.resolve();await new Promise(r=>setImmediate(r));
  assert.ok(f.s.stored);assert.equal(f.s.acked,false);assert.equal(f.s.ready,false);assert.equal(f.s.released,1);
});
test('concurrent A/B status requests keep per-request verified actor/target with no shared principal',async()=>{
  const entered=deferred(),done=deferred(),seen=[];
  const fetch=async(url,o)=>{
    if(url.endsWith('/user')){const c=JSON.parse(Buffer.from(o.headers.authorization.split('.')[1],'base64url').toString());return json({id:c.sub,is_anonymous:false});}
    assert.ok(url.endsWith('/lookup_progress_photo_erasure_for_actor'));const b=JSON.parse(o.body);seen.push(b);
    if(b.p_owner===owner){entered.resolve();await done.promise;}
    return json(null);
  };
  const h=createProgressPhotoWriteRequestHandler({fetch,publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',normalize,approvedBuildSha256:seed.descriptor.normalizer_build_sha256,wallNow:()=>Date.UTC(2026,11,10),admit:async()=>()=>{}});
  const a=h(request('delete-status'));await entered.promise;
  const b=await h(request('delete-status',{headers:{authorization:bearer({sub:uid(7),session_id:uid(8)}),'x-noura-photo-id':uid(6)}}));assert.equal((await b.json()).owner_id,uid(7));done.resolve();assert.equal((await (await a).json()).owner_id,owner);
  assert.deepEqual(seen.map(x=>[x.p_owner,x.p_session,x.p_photo]),[[owner,session,photo],[uid(7),uid(8),uid(6)]]);
});
