import test from 'node:test';import assert from 'node:assert/strict';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createProgressPhotoDeleteRequestHandler,createProgressPhotoErasureClientPorts} from '../../supabase/proposals/progress_photo_erasure_client_http.mjs';
const forbidden=()=>{throw new Error('NETWORK_FORBIDDEN');};net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;dns.lookup=forbidden;globalThis.fetch=forbidden;
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',uid=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const principal={kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:uid(1),sessionId:uid(2),jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
const t={photoId:uid(3),commandId:uid(4),expectedVersion:3},signal=()=>new AbortController().signal;
function fixture(options={}){
 let state=null,verifies=0,admits=0,releases=0;const calls=[];
 const fetch=async(url,o)=>{
  calls.push(url);assert.equal(o.redirect,'manual');assert.equal(o.credentials,'omit');assert.equal(o.headers.apikey,'sb_secret_SYNTHETIC');assert.ok(!Object.hasOwn(o.headers,'authorization'));
  const b=JSON.parse(o.body);assert.equal(b.p_owner,principal.ownerId);assert.equal(b.p_session,principal.sessionId);assert.equal(b.p_photo,t.photoId);assert.equal(b.p_command,t.commandId);assert.equal(b.p_expected_version,3);
  let result;
  if(url.endsWith('/request_progress_photo_erasure')){
   assert.equal(b.p_confirmed,true);state='delete_pending';if(options.loseRequest)throw new Error('RAW_SENSITIVE_ERROR');
   result={owner_id:principal.ownerId,photo_id:t.photoId,command_id:t.commandId,tombstone_version:4,state};
  }else{
   assert.ok(url.endsWith('/lookup_progress_photo_erasure_for_actor'));
   result=state===null?null:{kind:'NOURA_PHOTO_ERASURE_LOOKUP_V1',owner_id:principal.ownerId,photo_id:t.photoId,command_id:t.commandId,expected_version:3,state,version:state==='deleted'?5:4,absence_verified:state==='deleted'};
  }
  const json=options.rawLookup&&url.endsWith('/lookup_progress_photo_erasure_for_actor')?options.rawLookup:JSON.stringify(options.mutate?.(result,url)??result);
  return new Response(json,{headers:{'content-type':'application/json'}});
 };
 const handler=createProgressPhotoDeleteRequestHandler({verifyPrincipal:async()=>{verifies++;return options.principal?options.principal(verifies):principal;},admit:async()=>{admits++;return ()=>{releases++;if(options.releaseThrows)throw new Error('RAW_CLEANUP_ERROR');};},portsFor:p=>createProgressPhotoErasureClientPorts({fetch,serverKey:'sb_secret_SYNTHETIC',principal:p})});
 return {handler,calls,complete:()=>{state='deleted';},counts:()=>({verifies,admits,releases}),state:()=>state};
}
function request({lookup=false,path,headers={},body,method='POST',abort}={}){
 return new Request(path??origin+'/functions/v1/progress-media/'+(lookup?'delete-status':'delete'),{method,headers:{authorization:'Bearer e30.e30.c2ln','content-type':'application/octet-stream','x-noura-photo-protocol':'noura-progress-photo-delete-v1','x-noura-photo-id':t.photoId,'x-noura-photo-version':'3','x-noura-command-id':t.commandId,'x-noura-request-id':uid(9),'x-noura-user-confirmed':'true',...headers},...(body===undefined?{}:{body}),...(abort?{signal:abort.signal}:{})});
}
test('confirmed request only tombstones; lookup alone cannot schedule physical delete',async()=>{
 const f=fixture();let response=await f.handler(request());assert.equal(response.status,200);let value=await response.json();assert.equal(value.outcome,'DELETE_PENDING');assert.equal(value.absence_verified,false);assert.equal(value.version,4);
 f.complete();response=await f.handler(request({lookup:true}));value=await response.json();assert.equal(value.outcome,'DELETED');assert.equal(value.version,5);assert.equal(value.absence_verified,true);
 assert.equal(f.calls.filter(x=>x.endsWith('/request_progress_photo_erasure')).length,1);assert.ok(f.calls.every(x=>x.includes('/rest/v1/rpc/')&&!x.includes('/storage/')));assert.equal(f.counts().releases,2);
});
test('missing lookup is unresolved with no request/create/worker call',async()=>{
 const f=fixture(),r=await f.handler(request({lookup:true})),v=await r.json();assert.equal(v.outcome,'UNRESOLVED');assert.equal(v.absence_verified,false);assert.ok(!('version'in v));assert.equal(f.state(),null);assert.equal(f.calls.length,1);
});
test('lost committed tombstone response recovers with status only, same command',async()=>{
 const f=fixture({loseRequest:true});assert.equal((await f.handler(request())).status,503);assert.equal(f.state(),'delete_pending');
 assert.equal((await (await f.handler(request({lookup:true}))).json()).outcome,'DELETE_PENDING');f.complete();assert.equal((await (await f.handler(request({lookup:true}))).json()).outcome,'DELETED');assert.equal(f.calls.filter(x=>x.endsWith('/request_progress_photo_erasure')).length,1);
});
for(const [name,patch] of [
 ['owner header',{headers:{'x-noura-owner-id':uid(8)}}],['unconfirmed',{headers:{'x-noura-user-confirmed':'false'}}],['bad version',{headers:{'x-noura-photo-version':'2147483646'}}],['bad key',{headers:{'x-noura-command-id':'private'}}],['body',{body:'x'}],['foreign origin',{path:'https://other.invalid/functions/v1/progress-media/delete'}],['worker path',{path:origin+'/functions/v1/progress-media/erase-once'}],['query',{path:origin+'/functions/v1/progress-media/delete?q=1'}],['compression',{headers:{'content-encoding':'gzip'}}],['duplicate nonce',{headers:{'x-noura-request-id':uid(9)+','+uid(9)}}],
])test(`${name} rejected without SQL mutation`,async()=>{const f=fixture(),r=await f.handler(request(patch));assert.equal(r.status,503);assert.equal(f.calls.length,0);assert.ok((await r.text()).includes('private_photo_delete_unavailable'));});
for(const [name,mutate] of [
 ['cross owner',v=>v&&({...v,owner_id:uid(8)})],['cross command',v=>v&&({...v,command_id:uid(8)})],['wrong version',v=>v&&({...v,version:99})],['state without proof',v=>v&&({...v,absence_verified:false})],['wrong expected',v=>v&&({...v,expected_version:2})],
])test(`${name} cannot claim deletion`,async()=>{const f=fixture({mutate:(v,url)=>url.endsWith('/lookup_progress_photo_erasure_for_actor')?mutate(v):v});f.complete();assert.equal((await f.handler(request({lookup:true}))).status,503);});
for(const raw of ['{"kind":"NOURA_PHOTO_ERASURE_LOOKUP_V1","kind":"NOURA_PHOTO_ERASURE_LOOKUP_V1"}','{"state":{"private":"raw"}}','{"state":"deleted"}'+ ' '.repeat(4096),'[]'])test('malformed lookup cannot complete: '+raw.length,async()=>{const f=fixture({rawLookup:raw});f.complete();assert.equal((await f.handler(request({lookup:true}))).status,503);});
test('owner/session change during reply denies post-response disclosure',async()=>{const f=fixture({principal:n=>n===1?principal:{...principal,sessionId:uid(8)}});const r=await f.handler(request());assert.equal(r.status,503);assert.equal(f.state(),'delete_pending');assert.equal(f.counts().releases,1);});
test('anonymous principal cannot access any SQL',async()=>{const f=fixture({principal:()=>({...principal,anonymous:true})});assert.equal((await f.handler(request())).status,503);assert.equal(f.calls.length,0);});
test('aborted request denies calls; no-store and no sensitive error response',async()=>{const f=fixture(),abort=new AbortController();abort.abort();const r=await f.handler(request({abort}));assert.equal(r.status,503);assert.equal(f.calls.length,0);assert.match(r.headers.get('cache-control'),/no-store/);assert.equal((await r.text()).includes('RAW_'),false);});
test('cleanup errors do not escape successful status',async()=>{const f=fixture({releaseThrows:true});assert.equal((await f.handler(request({lookup:true}))).status,200);assert.equal(f.counts().releases,1);});
