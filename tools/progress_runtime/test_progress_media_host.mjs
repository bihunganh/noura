import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createProgressMediaHost} from '../../supabase/proposals/progress_media_host.mjs';
const no=()=>{throw new Error('OFFLINE_NETWORK_FORBIDDEN');};net.connect=no;net.createConnection=no;tls.connect=no;dns.lookup=no;globalThis.fetch=no;
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const owner=id(1),session=id(2),photo=id(3),grant=id(4),nonce=id(5),secret='ab'.repeat(32);
const hash=b=>createHash('sha256').update(b).digest('hex'),jpeg=()=>Uint8Array.from([255,216,1,2,255,217]);
const json=(v,status=200)=>new Response(JSON.stringify(v),{status,headers:{'content-type':'application/json'}});
const deferred=()=>{let resolve;const promise=new Promise(r=>resolve=r);return {promise,resolve};};
const flush=()=>new Promise(r=>setImmediate(r));
const bearer=(extra={})=>'Bearer '+Buffer.from('{"alg":"ES256"}').toString('base64url')+'.'+Buffer.from(JSON.stringify({sub:owner,session_id:session,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',is_anonymous:false,exp:4102444800,...extra})).toString('base64url')+'.synthetic';
function body(route){return {protocol:route==='read'?'noura-progress-media-read-v1':'noura-progress-media-grant-v1',photo_id:photo,expected_version:3,request_nonce:nonce,...(route==='read'?{grant_id:grant,grant_secret:secret}:{})};}
function request(route='read',options={}) {
  const binary=!['read','grant'].includes(route),deletion=route.startsWith('delete');
  return new Request(options.url??origin+'/functions/v1/progress-media/'+route,{method:options.method??'POST',headers:{authorization:bearer(),'content-type':binary?'application/octet-stream':'application/json',...(binary?{'x-noura-photo-protocol':deletion?'noura-progress-photo-delete-v1':'noura-progress-photo-upload-v1','x-noura-photo-id':photo,'x-noura-request-id':nonce,'x-noura-user-confirmed':'true',...(deletion?{'x-noura-photo-version':'3','x-noura-command-id':id(6)}:{}),...(route==='upload'?{'x-noura-photo-date':'2026-12-10','x-noura-timezone':'UTC','x-noura-preference-version':'1'}:{})}:{}),...options.headers},body:options.raw??(binary?new Uint8Array(route==='upload'?[1,2]:[]):JSON.stringify({...body(route),...options.body})),signal:options.signal,duplex:'half'});
}
function fixture(options={}) {
  const f={enabled:true,now:0,calls:[],operations:[],releases:0,normalizations:0,auth:0,objects:0};
  const descriptor=b=>({kind:'NOURA_MEDIA_READ_AUTHORIZATION_V1',ownerId:b.p_owner,sessionId:b.p_session,photoId:b.p_photo,version:b.p_version,grantId:b.p_grant,requestNonce:b.p_request_nonce,userEligible:true,sessionCurrent:true,profileEligible:true,photoState:'ready',ttlMs:60000,remainingMs:options.remainingMs??60000,proofSha256:b.p_proof_sha256,objectKey:`${b.p_owner}/${b.p_photo}.jpg`,normalizationVersion:'noura-jpeg-stripped-v1',storedBytes:jpeg().length,width:8,height:8,contentSha256:hash(jpeg())});
  const config={publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',approvedBuildSha256:'a'.repeat(64),wallNow:()=>Date.UTC(2026,11,10),monotonicNow:()=>f.now,isEnabled:()=>f.enabled,normalize:async()=>{f.normalizations++;throw new Error('SYNTHETIC_INVALID_IMAGE');},admit:async args=>{f.operations.push(args.operation);await options.admit?.(args);return options.denyAdmission?null:()=>{f.releases++;if(options.releaseThrows)throw new Error('RAW_RELEASE');};},fetch:async(url,o)=>{
    f.calls.push(url);assert.equal(o.redirect,'manual');assert.equal(o.cache,'no-store');assert.equal(o.credentials,'omit');assert.ok(o.signal instanceof AbortSignal);
    if(url.endsWith('/auth/v1/user')){f.auth++;if(options.rejectAuth||options.revokeAfterObject&&f.objects)return json({error:'RAW_AUTH'},401);const c=JSON.parse(Buffer.from(o.headers.authorization.split('.')[1],'base64url').toString());return json({id:c.sub,is_anonymous:false});}
    assert.equal(o.headers.apikey,'sb_secret_SYNTHETIC');assert.equal(o.headers.authorization,undefined);
    const b=typeof o.body==='string'?JSON.parse(o.body):null;await options.before?.(url,b,f);
    if(url.endsWith('/mint_progress_media_grant_v01')||url.endsWith('/authorize_progress_media_read_v01')){const d=descriptor(b);options.change?.(d,f);return json(d);}
    if(url.endsWith('/lookup_progress_photo_upload')||url.endsWith('/lookup_progress_photo_erasure_for_actor')||url.endsWith('/request_progress_photo_erasure'))return json(null);
    assert.equal(url,origin+`/storage/v1/object/authenticated/progress-private/${owner}/${photo}.jpg`);assert.equal(o.method,'GET');f.objects++;return new Response(jpeg(),{headers:{'content-type':'image/jpeg'}});
  }};
  return {...f,state:f,config,build:patch=>createProgressMediaHost({...config,...patch})};
}
async function consume(response){try{return await response.json();}finally{try{await response.body?.cancel();}catch(_){/* Already consumed. */}}}

test('host has no construction IO; default closed gate denies all six SDK routes before credentials',async()=>{
  const f=fixture(),h=f.build({isEnabled:undefined});assert.deepEqual(f.state.calls,[]);
  for(const route of ['read','grant','upload','reconcile','delete','delete-status']){const r=await h(request(route));assert.equal(r.status,503);await consume(r);}
  assert.deepEqual(f.state.calls,[]);assert.deepEqual(f.state.operations,[]);
  assert.throws(()=>f.build({admit:undefined}));
});
for(const route of ['read','grant'])test(route+' admission precedes body/SQL; two Auth checks only, capacity held until body consumed',async()=>{
  const f=fixture(),r=await f.build()(request(route));assert.equal(r.status,200);assert.equal(f.state.auth,2);assert.deepEqual(f.state.operations,[route==='read'?'media-read':'media-grant']);assert.equal(f.state.releases,0);assert.match(r.headers.get('cache-control'),/no-store/);
  if(route==='read')assert.deepEqual(new Uint8Array(await r.arrayBuffer()),jpeg());
  else {const b=await r.json();assert.match(b.grant_secret,/^[0-9a-f]{64}$/);assert.equal(b.owner_id,owner);assert.ok(!JSON.stringify(b).includes('/storage/'));}
  assert.equal(f.state.releases,1);
});
for(const route of ['read','grant'])test(route+' admission denial consumes no request bytes and sends no service RPC',async()=>{
  const f=fixture({denyAdmission:true});let chunks=0;
  const raw=new ReadableStream({pull(c){chunks++;c.enqueue(new TextEncoder().encode(JSON.stringify(body(route))));c.close();}},{highWaterMark:0});
  const r=await f.build()(request(route,{raw}));assert.equal(r.status,429);await consume(r);assert.equal(chunks,0);assert.equal(f.state.calls.length,1);assert.equal(f.state.releases,0);
});
for(const route of ['read','grant'])test(route+' body cancellation releases once without exposing secret in error',async()=>{
  const f=fixture({releaseThrows:true}),r=await f.build()(request(route));assert.equal(r.status,200);assert.equal(f.state.releases,0);await r.body.cancel();assert.equal(f.state.releases,1);
});
test('returned unread image remains counted; closing host gate before first pull rejects bytes and releases',async()=>{
  const f=fixture(),r=await f.build()(request());assert.equal(f.state.releases,0);f.state.enabled=false;await assert.rejects(r.arrayBuffer(),/PRIVATE_MEDIA_UNAVAILABLE/);assert.equal(f.state.releases,1);
});
test('client abort after response creation cancels body and releases once',async()=>{
  const f=fixture(),abort=new AbortController(),r=await f.build()(request('read',{signal:abort.signal}));assert.equal(f.state.releases,0);abort.abort();await assert.rejects(r.arrayBuffer(),/PRIVATE_MEDIA_UNAVAILABLE/);assert.equal(f.state.releases,1);
});
test('15-second whole-request budget also covers an unread response',async t=>{
  t.mock.timers.enable({apis:['setTimeout']});const f=fixture();const r=await f.build()(request());assert.equal(f.state.releases,0);t.mock.timers.tick(15000);await assert.rejects(r.arrayBuffer(),/PRIVATE_MEDIA_UNAVAILABLE/);assert.equal(f.state.releases,1);
});
test('read capability remaining budget is not renewed by waiting for body consumption',async()=>{
  const f=fixture({remainingMs:10}),r=await f.build()(request());assert.equal(r.headers.get('x-noura-media-budget-ms'),'10');f.state.now=11;await assert.rejects(r.arrayBuffer(),/PRIVATE_MEDIA_UNAVAILABLE/);assert.equal(f.state.releases,1);
});
test('capability budget timer releases unread response before whole-request timeout',async t=>{
  t.mock.timers.enable({apis:['setTimeout']});const f=fixture({remainingMs:10}),r=await f.build()(request());assert.equal(f.state.releases,0);t.mock.timers.tick(10);await assert.rejects(r.arrayBuffer(),/PRIVATE_MEDIA_UNAVAILABLE/);assert.equal(f.state.releases,1);
});
test('backward monotonic clock cannot emit buffered private image',async()=>{
  const f=fixture(),r=await f.build()(request());f.state.now=-1;await assert.rejects(r.arrayBuffer(),/PRIVATE_MEDIA_UNAVAILABLE/);assert.equal(f.state.releases,1);
});
test('late admission after cancel releases permit without body/RPC work',async()=>{
  const entered=deferred(),done=deferred(),abort=new AbortController(),f=fixture({admit:async()=>{entered.resolve();await done.promise;}});
  const p=f.build()(request('grant',{signal:abort.signal}));await entered.promise;abort.abort();assert.equal((await p).status,503);done.resolve();await flush();assert.equal(f.state.releases,1);assert.equal(f.state.calls.length,1);
});
test('cancellation while Auth ignores abort returns promptly; late Auth cannot admit',async()=>{
  const entered=deferred(),done=deferred(),abort=new AbortController(),f=fixture(),original=f.config.fetch;
  f.config.fetch=async(...args)=>{entered.resolve();await done.promise;return original(...args);};
  const p=f.build()(request('grant',{signal:abort.signal}));await entered.promise;abort.abort();assert.equal((await p).status,503);done.resolve();await flush();assert.deepEqual(f.state.operations,[]);
});
test('revocation after object read denies image response; permit released',async()=>{
  const f=fixture({revokeAfterObject:true}),r=await f.build()(request());assert.notEqual(r.status,200);assert.equal(f.state.objects,1);assert.equal(f.state.releases,1);assert.deepEqual(await consume(r),{error:'private_media_unavailable'});
});
test('cross-owner authorization descriptor cannot return image or grant',async()=>{
  for(const route of ['read','grant']){const f=fixture({change:d=>{d.ownerId=id(9);}}),r=await f.build()(request(route));assert.notEqual(r.status,200);assert.equal(f.state.objects,0);assert.equal(f.state.releases,1);await consume(r);}
});
for(const route of ['upload','reconcile','delete','delete-status'])test(route+' delegates existing write core and mandatory shared admission',async()=>{
  const f=fixture(),r=await f.build()(request(route));assert.equal(r.status,200);assert.ok(['REJECTED','UNRESOLVED'].includes((await consume(r)).outcome));assert.deepEqual(f.state.operations,[route.startsWith('delete')?'photo-delete':'photo-upload']);assert.equal(f.state.releases,1);assert.equal(f.state.normalizations,route==='upload'?1:0);
});
for(const route of ['read','grant'])test(route+' malformed JSON/header/authority fails without service mutation',async()=>{
  for(const extra of [{raw:'{"duplicate":true,"duplicate":false}'},{body:{owner_id:id(8)}},{headers:{'content-encoding':'gzip'}},{headers:{'content-length':'4097'}}]){const f=fixture(),r=await f.build()(request(route,extra));assert.notEqual(r.status,200);assert.equal(f.state.objects,0);assert.ok(f.state.calls.every(x=>x.endsWith('/user')));await consume(r);}
});
test('unknown worker path, foreign origin/query/method cannot touch any port',async()=>{
  for(const extra of [{url:origin+'/functions/v1/progress-media/erase-once'},{url:'https://other.invalid/functions/v1/progress-media/read'},{url:origin+'/functions/v1/progress-media/read?proof=x'},{method:'PUT'}]){const f=fixture(),r=await f.build()(request('read',extra));assert.ok([404,405].includes(r.status));await consume(r);assert.deepEqual(f.state.calls,[]);assert.deepEqual(f.state.operations,[]);}
});
test('pre-aborted, expired and anonymous requests never reach admission/DB',async()=>{
  const a=new AbortController();a.abort();for(const extra of [{signal:a.signal},{headers:{authorization:bearer({exp:1})}},{headers:{authorization:bearer({is_anonymous:true})}}]){const f=fixture(),r=await f.build()(request('read',extra));assert.notEqual(r.status,200);await consume(r);assert.deepEqual(f.state.operations,[]);assert.ok(f.state.calls.every(x=>x.endsWith('/user')));}
});
