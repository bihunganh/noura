import test from 'node:test';
import assert from 'node:assert/strict';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createProgressPhotoUploadRequestHandler} from '../../supabase/proposals/progress_photo_upload_http.mjs';
const no=()=>{throw new Error('NO_NETWORK_IN_OFFLINE_TEST');};net.connect=no;net.createConnection=no;tls.connect=no;dns.lookup=no;globalThis.fetch=no;
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const principal=()=>({kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:id(1),sessionId:id(2),jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false});
const deferred=()=>{let resolve;const promise=new Promise(r=>resolve=r);return {promise,resolve};};
function fixture() {
 const state={events:[],change:()=>{},who:principal(),releases:0,borrowed:null};
 const event=async(name,args,result)=>{state.events.push(name);await state.change(name,args);return result;};
 const handler=createProgressPhotoUploadRequestHandler({verifyPrincipal:a=>event('verify',a,state.who),admit:a=>event('admit',a,()=>{state.releases++;}),useCase:{submitConfirmed:a=>{state.borrowed=a.inputBytes;return event('submit',a,{outcome:'APPLIED',photoId:a.photoId,version:3});},reconcile:a=>event('reconcile',a,{outcome:'UNRESOLVED',photoId:a.photoId})}});
 return {state,handler};
}
function request({recovery=false,headers={},body,path,signal}={}) {
 const form=recovery?{}:{'x-noura-photo-date':'2026-12-09','x-noura-timezone':'UTC','x-noura-preference-version':'1'};
 return new Request(origin+(path??'/functions/v1/progress-media/'+(recovery?'reconcile':'upload')),{method:'POST',headers:{authorization:'Bearer e30.e30.c2ln','content-type':'application/octet-stream','x-noura-photo-protocol':'noura-progress-photo-upload-v1','x-noura-photo-id':id(3),'x-noura-request-id':id(9),'x-noura-user-confirmed':'true',...form,...headers},body:body??new Uint8Array(recovery?0:3),signal,duplex:'half'});
}
test('constructor requires real admission boundary and invokes no port',()=>{const {state}=fixture();assert.deepEqual(state.events,[]);assert.throws(()=>createProgressPhotoUploadRequestHandler({verifyPrincipal:()=>{},useCase:{submitConfirmed:()=>{},reconcile:()=>{}}}));});
test('SDK binary protocol verifies/admit before submit, binds envelope and clears raw buffer',async()=>{
 const {handler,state}=fixture(),r=await handler(request());assert.equal(r.status,200);assert.deepEqual(await r.json(),{protocol:'noura-progress-photo-upload-v1',owner_id:id(1),photo_id:id(3),request_id:id(9),outcome:'APPLIED',version:3});assert.deepEqual(state.events,['verify','admit','submit','verify']);assert.equal(state.releases,1);assert.ok(state.borrowed.every(x=>x===0));assert.match(r.headers.get('cache-control'),/no-store/);assert.equal(r.headers.get('x-content-type-options'),'nosniff');
});
test('recovery has no image/form fields, can return unresolved; no upload or retry',async()=>{const {handler,state}=fixture();const r=await handler(request({recovery:true}));assert.equal(r.status,200);assert.equal((await r.json()).outcome,'UNRESOLVED');assert.deepEqual(state.events,['verify','admit','reconcile','verify']);assert.equal(state.releases,1);});
for(const headers of [{'x-noura-owner-id':id(8)},{'x-noura-user-confirmed':'false'},{'x-noura-photo-id':'../spoof'},{'content-encoding':'gzip'},{'x-noura-request-id':'invalid'}])test('invalid SDK headers reject before all ports '+JSON.stringify(headers),async()=>{const {handler,state}=fixture();const r=await handler(request({headers}));assert.equal(r.status,400);assert.deepEqual(state.events,[]);assert.deepEqual(await r.json(),{error:'private_photo_unavailable'});});
for(const headers of [{'x-noura-photo-date':'2026-02-30'},{'x-noura-photo-date':'2101-01-01'},{'x-noura-preference-version':'0'},{'x-noura-timezone':'posix/Bad/Zone'},{'content-length':'10485761'}])test('bad body metadata cannot call use case '+JSON.stringify(headers),async()=>{
 const {handler,state}=fixture();const r=await handler(request({headers}));assert.ok([400,503].includes(r.status));assert.equal(state.events.includes('submit'),false);assert.equal(state.releases,1);
});
test('recovery rejects extra form metadata or nonempty image body',async()=>{for(const options of [{headers:{'x-noura-photo-date':'2026-12-09'}},{body:new Uint8Array([1])}]){const {handler,state}=fixture();const r=await handler(request({recovery:true,...options}));assert.notEqual(r.status,200);assert.equal(state.events.includes('reconcile'),false);}});
test('principal loss after write gives generic denial, never APPLIED envelope',async()=>{const {handler,state}=fixture();state.change=name=>{if(name==='submit')state.who=null;};const r=await handler(request());assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'private_photo_unavailable'});assert.equal(state.releases,1);});
test('admission denied before body/decoder',async()=>{let submits=0;const handler=createProgressPhotoUploadRequestHandler({verifyPrincipal:async()=>principal(),admit:async()=>null,useCase:{submitConfirmed:async()=>{submits++;},reconcile:async()=>{}}});assert.equal((await handler(request())).status,429);assert.equal(submits,0);});
test('late admission after cancellation releases capacity exactly once',async()=>{const entered=deferred(),done=deferred(),abort=new AbortController();let releases=0;const handler=createProgressPhotoUploadRequestHandler({verifyPrincipal:async()=>principal(),admit:async()=>{entered.resolve();await done.promise;return()=>releases++;},useCase:{submitConfirmed:async()=>assert.fail(),reconcile:async()=>assert.fail()}});const result=handler(request({signal:abort.signal}));await entered.promise;abort.abort();assert.equal((await result).status,503);done.resolve();await new Promise(r=>setImmediate(r));assert.equal(releases,1);});
test('untrusted origin/query/path deny; no Auth or redirect issued',async()=>{for(const url of [origin+'/functions/v1/progress-media/upload?x=y','https://other.invalid/functions/v1/progress-media/upload',origin+'/storage/v1/object/anything']){const {handler,state}=fixture();assert.equal((await handler(new Request(url,{method:'POST'}))).status,404);assert.deepEqual(state.events,[]);}});
for(const release of [()=>{throw new Error('PRIVATE_RELEASE_ERROR');},async()=>{throw new Error('PRIVATE_RELEASE_ERROR');}])test('admission cleanup errors cannot escape response or expose provider details',async()=>{
 const handler=createProgressPhotoUploadRequestHandler({verifyPrincipal:async()=>principal(),admit:async()=>release,useCase:{submitConfirmed:async()=>({outcome:'APPLIED',photoId:id(3),version:3}),reconcile:async()=>assert.fail()}});
 const result=await handler(request());assert.equal(result.status,200);assert.equal((await result.json()).outcome,'APPLIED');
 await new Promise(r=>setImmediate(r));
});
