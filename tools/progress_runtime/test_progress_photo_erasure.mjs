import test from 'node:test';
import assert from 'node:assert/strict';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createProgressPhotoErasurePorts} from '../../supabase/proposals/progress_photo_erasure_ports.mjs';
const forbidden=()=>{throw new Error('NETWORK_FORBIDDEN');};net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;dns.lookup=forbidden;globalThis.fetch=forbidden;
const uid=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`,origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const contract={origin,bucket:'progress-private',private:true,type:'STANDARD',versioning:'DISABLED',privileged_unmasked_read:true,read_after_delete:'STRONG_UNCACHED',exclusive_fenced_writers:true};
const signal=()=>new AbortController().signal;
const args=()=>({ownerId:uid(1),photoId:uid(2),commandId:uid(3),signal:signal()});
const json=(v,status=200,headers={})=>new Response(JSON.stringify(v),{status,headers:{'content-type':'application/json',...headers}});
function fixture(options={}){
 const calls=[],j={owner_id:uid(1),photo_id:uid(2),command_id:uid(3),state:'delete_pending',version:4,tombstone_version:4,writer_settled:true,attempt_id:null,overdue:false,...options.job};
 let authorityChecks=0,now=0;
 const fetch=async(url,o)=>{
  calls.push({url,method:o.method});assert.equal(new URL(url).origin,origin);assert.equal(o.headers.apikey,'sb_secret_SYNTHETIC');assert.equal(o.redirect,'manual');assert.equal(o.cache,'no-store');assert.equal(o.credentials,'omit');
  if(url.includes('/rest/v1/rpc/')){
   const name=url.split('/').at(-1),body=JSON.parse(o.body);
   if(name==='lookup_progress_photo_erasure')return json(j);
   if(name==='claim_progress_photo_erasure'){
    const fresh=j.attempt_id===null&&j.writer_settled&&j.state==='delete_pending';if(fresh)j.attempt_id=body.p_attempt;return json({...j,dispatch_allowed:fresh});
   }
   if(name==='complete_progress_photo_erasure'){assert.equal(body.p_attempt,j.attempt_id);j.state='deleted';j.version++;return json(j);}
   if(name==='request_progress_photo_erasure'){
    return json({owner_id:body.p_owner,photo_id:body.p_photo,command_id:body.p_command,tombstone_version:body.p_expected_version+1,state:'delete_pending'});
   }
   throw new Error('UNEXPECTED_RPC');
  }
  if(o.method==='DELETE'){if(options.deleteError)throw new Error('RAW_PROVIDER_SECRET_NEVER_LEAVE_PORT');return json({message:'deleted'});}
  return options.probe?options.probe(o):json({code:'NoSuchKey',statusCode:'404'},400);
 };
 const make=()=>createProgressPhotoErasurePorts({fetch,serverKey:'sb_secret_SYNTHETIC',monotonicNow:()=>now,verifyProviderContract:async()=>{authorityChecks++;return options.authority?options.authority(authorityChecks):{...contract};}});
 return {ports:make(),make,calls,j,setNow:value=>{now=value;},counts:()=>({deletes:calls.filter(x=>x.method==='DELETE').length,completes:calls.filter(x=>x.url.endsWith('/complete_progress_photo_erasure')).length,authorityChecks})};
}
for(const status of [400,404])test(`exact semantic NoSuchKey404 at HTTP${status} can complete`,async()=>{
 const f=fixture({probe:()=>json({code:'NoSuchKey',statusCode:404},status)});assert.equal((await f.ports.eraseOnce(args())).outcome,'DELETED');assert.equal(f.counts().deletes,1);assert.equal(f.counts().completes,1);
});
for(const [name,probe] of [
 ['HTTP400 alone',()=>json({message:'not found'},400)],
 ['NoSuchBucket',()=>json({code:'NoSuchBucket',statusCode:404},400)],
 ['HTTP400 lacking semantic status',()=>json({code:'NoSuchKey'},400)],
 ['permission status',()=>json({code:'NoSuchKey',statusCode:404},403)],
 ['conflicting semantic status',()=>json({code:'NoSuchKey',statusCode:403},404)],
 ['conflicting error code',()=>json({code:'NoSuchKey',error:'AccessDenied',statusCode:404},404)],
 ['legacy generic error',()=>json({error:'not_found',statusCode:404},404)],
 ['object still exists',()=>new Response(new Uint8Array([1,2]),{headers:{'content-type':'image/jpeg'}})],
 ['redirect',()=>json({code:'NoSuchKey'},404,{location:'https://elsewhere.invalid'})],
 ['cookie',()=>json({code:'NoSuchKey'},404,{'set-cookie':'private=value'})],
 ['encoding',()=>json({code:'NoSuchKey'},404,{'content-encoding':'gzip'})],
 ['unknown fields',()=>json({code:'NoSuchKey',privatePayload:'ignored?'},404)],
 ['duplicate code',()=>new Response('{"code":"AccessDenied","code":"NoSuchKey"}',{status:404,headers:{'content-type':'application/json'}})],
 ['escaped duplicate',()=>new Response('{"code":"NoSuchKey","co\\u0064e":"NoSuchKey"}',{status:404,headers:{'content-type':'application/json'}})],
 ['nested body',()=>json({code:'NoSuchKey',message:{raw:'private'}},404)],
 ['oversized body',()=>json({code:'NoSuchKey',message:'x'.repeat(4096)},404)],
 ['invalid UTF8',()=>new Response(new Uint8Array([255]),{status:404,headers:{'content-type':'application/json'}})],
])test(`${name} cannot certify absence`,async()=>{
 const f=fixture({probe});assert.equal((await f.ports.eraseOnce(args())).outcome,'DELETE_PENDING');assert.equal(f.counts().completes,0);
});
for(const [name,delta] of [
 ['versioning unknown',{versioning:undefined}],['versioning suspended',{versioning:'SUSPENDED'}],['versioning enabled',{versioning:'ENABLED'}],
 ['RLS-masked read',{privileged_unmasked_read:false}],['public bucket',{private:false}],['unfenced writers',{exclusive_fenced_writers:false}],
 ['weak consistency',{read_after_delete:'EVENTUAL'}],['wrong project',{origin:'https://other.invalid'}],['wrong bucket',{bucket:'other'}],['nonstandard bucket',{type:'ANALYTICS'}],
])test(`${name} denies Storage dispatch/completion`,async()=>{
 const f=fixture({authority:async()=>({...contract,...delta})});assert.equal((await f.ports.eraseOnce(args())).outcome,'DELETE_PENDING');assert.equal(f.counts().deletes,0);assert.equal(f.counts().completes,0);
});
test('provider contract changes after absence: no completion',async()=>{
 const f=fixture({authority:n=>({...contract,versioning:n>=3?'SUSPENDED':'DISABLED'})});assert.equal((await f.ports.eraseOnce(args())).outcome,'DELETE_PENDING');assert.equal(f.counts().completes,0);
});
test('pending upload writer causes zero Storage calls',async()=>{
 const f=fixture({job:{writer_settled:false}});assert.equal((await f.ports.eraseOnce(args())).reason,'WRITER_UNSETTLED');assert.ok(f.calls.every(x=>x.url.includes('/rest/')));assert.equal(f.counts().authorityChecks,0);
});
test('unknown delete is never resent, including a new worker',async()=>{
 const f=fixture({deleteError:true,probe:()=>{throw new Error('RAW_PROVIDER_SECRET');}});
 assert.equal((await f.ports.eraseOnce(args())).outcome,'DELETE_PENDING');assert.equal((await f.make().eraseOnce(args())).outcome,'DELETE_PENDING');assert.equal((await f.make().reconcile(args())).outcome,'DELETE_PENDING');assert.equal(f.counts().deletes,1);
});
test('missing attempt: reconcile never creates a dispatch permission',async()=>{
 const f=fixture();assert.equal((await f.ports.reconcile(args())).reason,'NO_DELETE_ATTEMPT');assert.equal(f.counts().deletes,0);
});
test('witness is opaque, single use, bound to issuing backend instance',async()=>{
 const f=fixture({job:{attempt_id:uid(4)}});const witness=await f.ports.verifyAbsent(args());
 assert.deepEqual(JSON.parse(JSON.stringify(witness)),{kind:'PrivatePhotoAbsenceWitness',redacted:true});
 await assert.rejects(f.make().completeVerified({witness,signal:signal()}),/PRIVATE_PHOTO_ERASURE_UNCONFIRMED/);
 await assert.rejects(f.ports.completeVerified({witness:{},signal:signal()}));
 assert.equal((await f.ports.completeVerified({witness,signal:signal()})).outcome,'DELETED');await assert.rejects(f.ports.completeVerified({witness,signal:signal()}));assert.equal(f.counts().completes,1);
});
for(const time of [-1,15000,NaN])test(`stale/backward witness clock ${time} cannot complete`,async()=>{
 const f=fixture({job:{attempt_id:uid(4)}}),witness=await f.ports.verifyAbsent(args());f.setNow(time);await assert.rejects(f.ports.completeVerified({witness,signal:signal()}));assert.equal(f.counts().completes,0);
});
test('abort drops an arriving response before SQL completion',async()=>{
 const abort=new AbortController(),f=fixture({probe:()=>{abort.abort();return json({code:'NoSuchKey'},404);}});
 assert.equal((await f.ports.eraseOnce({...args(),signal:abort.signal})).outcome,'DELETE_PENDING');assert.equal(f.counts().completes,0);
});
test('unconfirmed, anonymous and cross-owner requests never call RPC',async()=>{
 const p={kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:uid(1),sessionId:uid(5),jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
 const f=fixture();for(const delta of [{confirmed:false},{ownerId:uid(9)},{principal:{...p,anonymous:true}},{principal:{...p,signatureVerified:false}}])await assert.rejects(f.ports.requestConfirmed({...args(),principal:p,expectedVersion:3,confirmed:true,...delta}));assert.equal(f.calls.length,0);
});
test('request binds verified actor, explicit confirmation, original version and command',async()=>{
 const p={kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:uid(1),sessionId:uid(5),jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
 const f=fixture();assert.equal((await f.ports.requestConfirmed({...args(),principal:p,expectedVersion:3,confirmed:true})).tombstone_version,4);assert.equal(f.calls.length,1);
});
