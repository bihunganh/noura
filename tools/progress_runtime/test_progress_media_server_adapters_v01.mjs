import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {boundedBody,createProgressMediaServerPorts,createProgressMediaRequestHandler} from '../../supabase/proposals/progress_media_server_adapters_v01.mjs';
import {normalizedPhotoVersion,mediaReadProtocol} from '../../supabase/proposals/progress_media_read_core_v01.mjs';
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const owner='618d36e7-fbef-4ae2-91f4-48f05e3e9a1e';
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
const session=id(1),photo=id(2),grant=id(3),nonce=id(4),secret='ab'.repeat(32);
const digest=x=>createHash('sha256').update(x).digest('hex');
const jpeg=()=>Uint8Array.from([255,216,1,2,255,217]);
const claims=()=>({sub:owner,session_id:session,exp:4102444800,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',is_anonymous:false});
// Unsigned synthetic JWT: fake Auth service in this test only. Does NOT prove
// JWT signature validation/real getUser, DB/session guard or Storage access.
const jwt=(c=claims(),alg='ES256')=>Buffer.from(JSON.stringify({alg})).toString('base64url')+'.'+Buffer.from(JSON.stringify(c)).toString('base64url')+'.synthetic';
const input=()=>({protocol:mediaReadProtocol,photo_id:photo,expected_version:1,grant_id:grant,grant_secret:secret,request_nonce:nonce});
const authorization=()=>({kind:'NOURA_MEDIA_READ_AUTHORIZATION_V1',ownerId:owner,sessionId:session,photoId:photo,version:1,grantId:grant,requestNonce:nonce,userEligible:true,sessionCurrent:true,profileEligible:true,photoState:'ready',ttlMs:60000,remainingMs:60000,proofSha256:digest(secret),objectKey:`${owner}/${photo}.jpg`,normalizationVersion:normalizedPhotoVersion,storedBytes:6,width:8,height:8,contentSha256:digest(jpeg())});
function fixture(){
 const calls=[];let authCalls=0,rpcCalls=0;
 const f={calls,user:{id:owner,is_anonymous:false},authStatus:200,changeDecision:()=>{},object:jpeg(),objectStatus:200};
 f.ports=createProgressMediaServerPorts({publicKey:'sb_publishable_synthetic',serverKey:'sb_secret_synthetic',bucket:'progress-private',wallNow:()=>1800000000000,monotonicNow:()=>0,fetch:async(url,options)=>{
  calls.push({url,options});assert.equal(options.redirect,'manual');assert.equal(options.cache,'no-store');assert.equal(options.credentials,'omit');assert.ok(options.signal instanceof AbortSignal);
  if(url===origin+'/auth/v1/user'){authCalls++;return new Response(JSON.stringify(f.user),{status:f.authStatus});}
  // Modern secret keys must be apikey-only. They are not JWT bearers.
  assert.equal(options.headers.apikey,'sb_secret_synthetic');assert.equal(options.headers.authorization,undefined);
  if(url===origin+'/rest/v1/rpc/authorize_progress_media_read_v01'){
   rpcCalls++;const body=JSON.parse(options.body);assert.equal(body.p_owner,owner);assert.equal(body.p_session,session);assert.equal(body.p_jwt_exp,4102444800);assert.equal(body.p_proof_sha256,digest(secret));assert.equal(options.headers['accept-profile'],'noura_media_api');
   const value=authorization();f.changeDecision(value,rpcCalls);return new Response(JSON.stringify(value));
  }
  assert.equal(url,origin+`/storage/v1/object/authenticated/progress-private/${owner}/${photo}.jpg`);
  return new Response(f.object,{status:f.objectStatus,headers:{'content-length':String(f.object.length)}});
 }});
 f.counts=()=>({auth:authCalls,rpc:rpcCalls});return f;
}
const request=(body=JSON.stringify(input()),path='/functions/v1/progress-media/read',token=jwt())=>new Request(origin+path,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},body});

test('explicit production ports constructed without calls; no default fetch/key/bucket',()=>{
 const f=fixture();assert.equal(f.calls.length,0);assert.throws(()=>createProgressMediaServerPorts({}),/PRIVATE_MEDIA/);
});
test('server adapters compose with frozen core: two Auth/two DB checks and one fixed object read',async()=>{
 const f=fixture();const result=await createProgressMediaRequestHandler(f.ports)(request());
 assert.equal(result.status,200);assert.deepEqual(new Uint8Array(await result.arrayBuffer()),jpeg());
 assert.deepEqual(f.counts(),{auth:2,rpc:2});assert.equal(f.calls.length,5);
 assert.equal(result.headers.get('cache-control'),'no-store, private, max-age=0');
 assert.equal([...result.headers].some(([k,v])=>/secret|storage\/|http/.test(v)),false);
});
for(const change of [c=>c.iss='https://evil.invalid/auth/v1',c=>c.sub=id(9),c=>c.aud='anon',c=>c.role='service_role',c=>c.exp=1,c=>c.is_anonymous=true,c=>c.session_id='not-a-session']){
 test('verified Auth endpoint does not waive strict JWT issuer/subject/audience/session/expiry rules: '+change.toString(),async()=>{
  const f=fixture(),c=claims();change(c);const response=await createProgressMediaRequestHandler(f.ports)(request(undefined,undefined,jwt(c)));
  assert.equal(response.status,401);assert.equal(f.calls.length,1);assert.equal(f.counts().rpc,0);
 });
}
for(const status of [401,403,429,503])test('Auth HTTP '+status+' never reaches service DB or object and does not retry',async()=>{
 const f=fixture();f.authStatus=status;const result=await createProgressMediaRequestHandler(f.ports)(request());assert.equal(result.status,503);assert.equal(f.calls.length,1);
});
test('untrusted anonymous/deleted/banned user rejected despite JWT shape',async()=>{
 for(const patch of [{is_anonymous:true},{deleted_at:'2026-12-07'},{banned_until:'2099-01-01'}]){
  const f=fixture();Object.assign(f.user,patch);const result=await createProgressMediaRequestHandler(f.ports)(request());assert.equal(result.status,401);assert.equal(f.calls.length,1);
 }
});
for(const path of ['/functions/v1/progress-media/read?cap=secret','/functions/v1/progress-media/read#fragment','/storage/v1/object/private','/functions/v1/progress-media/read/'])test('handler denies alternate route '+path+' before any port',async()=>{
 const f=fixture();const result=await createProgressMediaRequestHandler(f.ports)(request(undefined,path));assert.equal(result.status,404);assert.equal(f.calls.length,0);
});
test('oversized body, invalid UTF8 and duplicate client body keys are rejected before Auth',async()=>{
 for(const body of ['x'.repeat(4097),'{'+'"photo_id":"'+photo+'",'+JSON.stringify(input()).slice(1),Uint8Array.from([255])]){
  const f=fixture();const result=await createProgressMediaRequestHandler(f.ports)(request(body));assert.equal(result.status,400);assert.equal(f.calls.length,0);
 }
});
test('delete_pending or profile revocation at final DB guard prevents publication',async()=>{
 const f=fixture();f.changeDecision=(value,count)=>{if(count===2)value.photoState='delete_pending';};
 const result=await createProgressMediaRequestHandler(f.ports)(request());assert.equal(result.status,404);assert.equal(f.calls.length,5);assert.equal(await result.text(),JSON.stringify({error:'private_media_unavailable'}));
});
test('wrong descriptor owner denied before Storage request',async()=>{
 const f=fixture();f.changeDecision=v=>v.ownerId=id(9);const result=await createProgressMediaRequestHandler(f.ports)(request());assert.equal(result.status,404);assert.equal(f.calls.length,2);
});
test('oversized object stream denied before allocation of next chunk',async()=>{
 const f=fixture();f.object=Uint8Array.from([1,2,3,4,5,6,7]);const result=await createProgressMediaRequestHandler(f.ports)(request());assert.equal(result.status,503);assert.equal(f.calls.length,3);
});
test('object redirect is refused, never followed and never copied into response',async()=>{
 const f=fixture();f.objectStatus=302;const result=await createProgressMediaRequestHandler(f.ports)(request());assert.equal(result.status,503);assert.equal(f.calls.length,3);
});
test('aborted streaming body is canceled and cannot publish',async()=>{
 const abort=new AbortController();let controller,cancelled=false;
 const body=new ReadableStream({start(c){controller=c;},cancel(){cancelled=true;}});
 const result=boundedBody(new Response(body),5,abort.signal);controller.enqueue(new Uint8Array([1]));abort.abort();
 await assert.rejects(result,/PRIVATE_MEDIA/);assert.equal(cancelled,true);
});
test('lying content length and limit overflow are denied with bounded copies',async()=>{
 for(const response of [new Response(new Uint8Array([1,2]),{headers:{'content-length':'1'}}),new Response(new Uint8Array(10))]){
  await assert.rejects(boundedBody(response,5,new AbortController().signal),/PRIVATE_MEDIA/);
 }
});
test('no inbound GET or API key-as-bearer can enter authorization',async()=>{
 const f=fixture(),handler=createProgressMediaRequestHandler(f.ports);
 assert.equal((await handler(new Request(origin+'/functions/v1/progress-media/read'))).status,405);
 assert.equal((await handler(request(undefined,undefined,'sb_publishable_synthetic'))).status,401);assert.equal(f.calls.length,0);
});
