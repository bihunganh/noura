import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import net from 'node:net';
import tls from 'node:tls';
import dns from 'node:dns';
import {createPinnedPhotoNormalizer} from '../../supabase/proposals/progress_photo_normalizer_port.mjs';
import {createProgressPhotoUploadCore} from '../../supabase/proposals/progress_photo_upload_core.mjs';
import {createProgressPhotoUploadServer} from '../../supabase/proposals/progress_photo_upload_server.mjs';
const forbidden=()=>{throw new Error('OFFLINE_NETWORK_FORBIDDEN');};
net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;dns.lookup=forbidden;globalThis.fetch=forbidden;
const root=new URL('../../',import.meta.url),hash=x=>createHash('sha256').update(x).digest('hex');
const env=Object.fromEntries(Object.entries(process.env).filter(([k])=>['PATH','SYSTEMROOT','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA','SYSTEMDRIVE'].includes(k.toUpperCase())));
const seed=JSON.parse(execFileSync('python',['-B','-c',`import sys,io,json,base64
sys.path.insert(0,'supabase/proposals')
from media_normalize_v01 import normalize_in_worker
from PIL import Image,PngImagePlugin
b=io.BytesIO();i=Image.new('RGB',(21,13),'green');m=PngImagePlugin.PngInfo();m.add_text('OriginalFilename','SYNTHETIC_PRIVATE_NAME');i.save(b,format='PNG',pnginfo=m)
d,j=normalize_in_worker(b.getvalue())
print(json.dumps({'original':base64.b64encode(b.getvalue()).decode(),'jpeg':base64.b64encode(j).decode(),'descriptor':d,'python':sys.executable}))`],{cwd:root,env,windowsHide:true,timeout:25000,maxBuffer:8*1024*1024,stdio:['ignore','pipe','ignore']}).toString());
const capsule=readFileSync(new URL('docs/m3/PROGRESS_M3_NORMALIZER_CODEC_CAPSULE_20261207.json',root));
const pins={pythonExecutable:seed.python,expectedPythonSha256:JSON.parse(capsule).Python_sha256,expectedWorkerSha256:hash(readFileSync(new URL('supabase/proposals/media_normalize_v01.py',root))),expectedCapsuleSha256:hash(capsule)};
const decoder=createPinnedPhotoNormalizer(pins),original=()=>Uint8Array.from(Buffer.from(seed.original,'base64')),jpeg=()=>Uint8Array.from(Buffer.from(seed.jpeg,'base64'));
const id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',owner=id(1),session=id(2),photo=id(3);
const who=()=>({kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:owner,sessionId:session,jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false});
const signal=()=>new AbortController().signal,authorization='Bearer e30.e30.c2ln';
const input=()=>({authorization,photoId:photo,date:'2026-12-09',timezone:'UTC',preferenceVersion:1,userConfirmed:true,inputBytes:original(),signal:signal()});
const deferred=()=>{let resolve;const promise=new Promise(r=>resolve=r);return {promise,resolve};};
function fixture() {
 const f={events:[],now:0,who:who(),normalizer:async()=>({descriptor:seed.descriptor,jpegBytes:jpeg()}),change:()=>{},throws:null};
 const event=async(name,args,result)=>{f.events.push(name);await f.change(name,args);if(f.throws===name)throw new Error('SYNTHETIC_SECRET_PROVIDER_ERROR');return result;};
 const ports={reserve:a=>event('reserve',a,{owner_id:owner,photo_id:photo,date:a.date,timezone_snapshot:a.timezone,reservation_usable:true,dispatch_claimed:false,state:'reserved',version:1}),beginProcessing:a=>event('begin',a,{owner_id:owner,photo_id:photo,state:'processing',version:2}),createImmutable:a=>event('upload',a,{}),lookupJob:a=>event('lookup',a,{kind:'NOURA_PHOTO_UPLOAD_LOOKUP_V1',owner_id:owner,photo_id:photo,state:'processing',version:2,intent_version:2,...seed.descriptor}),verifyStored:a=>event('readback',a,{}),publishVerified:a=>event('publish',a,{photo_id:photo,state:'ready',version:3,content_sha256:seed.descriptor.content_sha256})};
 const core=createProgressPhotoUploadCore({approvedBuildSha256:seed.descriptor.normalizer_build_sha256,monotonicNow:()=>f.now,verifyPrincipal:async a=>event('auth',a,f.who),normalize:async a=>{f.events.push('normalize');return f.normalizer(a);},portsFor:()=>ports});
 return {f,ports,core};
}

test('actual pinned decoder bridge strips metadata; caller buffer unchanged; import makes no request',async()=>{
 const raw=original(),before=hash(raw),result=await decoder({inputBytes:raw,signal:signal()});
 assert.equal(hash(raw),before);assert.deepEqual(result.descriptor,seed.descriptor);assert.equal(hash(result.jpegBytes),seed.descriptor.content_sha256);
 assert.equal(Buffer.from(result.jpegBytes).includes(Buffer.from('SYNTHETIC_PRIVATE_NAME')),false);result.jpegBytes.fill(0);
});
test('bridge rejects changed worker/capsule/Python pin before decode',async()=>{
 for(const key of ['expectedPythonSha256','expectedWorkerSha256','expectedCapsuleSha256'])await assert.rejects(createPinnedPhotoNormalizer({...pins,[key]:'a'.repeat(64)})({inputBytes:original(),signal:signal()}),/PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE/);
});
test('bridge rejects malformed image and pre-cancel without returning bytes',async()=>{
 await assert.rejects(decoder({inputBytes:new Uint8Array([1,2,3]),signal:signal()}));const a=new AbortController();a.abort();await assert.rejects(decoder({inputBytes:original(),signal:a.signal}));
});
test('confirmed submit runs exact ordered flow and only returns applied after publication',async()=>{
 const {core,f}=fixture(),raw=input();assert.deepEqual(await core.submitConfirmed(raw),{outcome:'APPLIED',photoId:photo,version:3});
 assert.deepEqual(f.events,['auth','normalize','auth','reserve','begin','upload','readback','auth','publish']);assert.notEqual(raw.inputBytes[0],0);
});
for(const change of [x=>x.userConfirmed=false,x=>x.inputBytes=new Uint8Array(),x=>x.inputBytes=new Uint8Array(10485761),x=>x.date='2026-02-30',x=>x.date='2101-01-01',x=>x.photoId='../other',x=>x.authorization='sb_secret_SYNTHETIC'])test('invalid/unconfirmed input rejects without any port call: '+change.toString(),async()=>{
 const {core,f}=fixture(),value=input();change(value);assert.equal((await core.submitConfirmed(value)).outcome,'REJECTED');assert.deepEqual(f.events,[]);
});
test('normalization failure cannot consume quota or reserve',async()=>{const {core,f}=fixture();f.normalizer=async()=>{throw new Error('PRIVATE_BODY');};assert.equal((await core.submitConfirmed(input())).outcome,'REJECTED');assert.deepEqual(f.events,['auth','normalize']);});
test('wrong build rejects before reservation',async()=>{const {core,f}=fixture();f.normalizer=async()=>({descriptor:{...seed.descriptor,normalizer_build_sha256:'b'.repeat(64)},jpegBytes:jpeg()});assert.equal((await core.submitConfirmed(input())).outcome,'REJECTED');assert.deepEqual(f.events,['auth','normalize']);});
test('input mutation across await cannot alter snapshot bytes or logical date',async()=>{
 const {core,f}=fixture(),value=input();let captured;
 f.change=async name=>{if(name==='auth'){value.date='2001-01-01';value.inputBytes.fill(0);}};
 f.normalizer=async a=>{captured=hash(a.inputBytes);return {descriptor:seed.descriptor,jpegBytes:jpeg()};};
 assert.equal((await core.submitConfirmed(value)).outcome,'APPLIED');assert.equal(captured,hash(original()));
});
test('same owner new session after decode prevents all writes',async()=>{
 const {core,f}=fixture();f.normalizer=async()=>{f.who={...who(),sessionId:id(20)};return {descriptor:seed.descriptor,jpegBytes:jpeg()};};
 assert.equal((await core.submitConfirmed(input())).outcome,'REJECTED');assert.deepEqual(f.events,['auth','normalize','auth']);
});
for(const stage of ['reserve','begin','upload','readback','publish'])test('unknown '+stage+' retains unresolved; no automatic retry or delete',async()=>{
 const {core,f}=fixture();f.throws=stage;const reply=await core.submitConfirmed(input());assert.equal(reply.outcome,'UNRESOLVED');assert.equal(f.events.filter(x=>x===stage).length,1);assert.equal(JSON.stringify(reply).includes('SECRET'),false);assert.equal(f.events.includes('lookup'),false);
});
test('recovery skips decoder/reserve/begin/upload; lookup precedes readback and publication',async()=>{
 const {core,f}=fixture();assert.equal((await core.reconcile({authorization,photoId:photo,userConfirmed:true,signal:signal()})).outcome,'APPLIED');assert.deepEqual(f.events,['auth','lookup','readback','auth','publish']);
});
test('lookup null is unresolved, not safe retry or absence',async()=>{const {core,f,ports}=fixture();ports.lookupJob=a=>{f.events.push('lookup');return null;};assert.equal((await core.reconcile(input())).outcome,'UNRESOLVED');assert.deepEqual(f.events,['auth','lookup']);});
test('lookup for foreign owner cannot read or publish',async()=>{const {core,f,ports}=fixture();const prior=ports.lookupJob;ports.lookupJob=async a=>({...await prior(a),owner_id:id(25)});assert.equal((await core.reconcile(input())).outcome,'UNRESOLVED');assert.deepEqual(f.events,['auth','lookup']);});
test('logout after readback blocks publish',async()=>{const {core,f}=fixture();f.change=async name=>{if(name==='readback')f.who=null;};assert.equal((await core.submitConfirmed(input())).outcome,'UNRESOLVED');assert.equal(f.events.includes('publish'),false);});
test('request deadline includes elapsed work, not a fresh budget per port',async()=>{const {core,f}=fixture();f.change=async name=>{if(name==='readback')f.now=15000;};assert.equal((await core.submitConfirmed(input())).outcome,'UNRESOLVED');assert.equal(f.events.includes('publish'),false);});
test('late decoder completion after cancellation clears its output without writes',async()=>{
 const {core,f}=fixture(),entered=deferred(),done=deferred(),a=new AbortController(),output=jpeg();f.normalizer=async()=>{entered.resolve();await done.promise;return {descriptor:seed.descriptor,jpegBytes:output};};
 const result=core.submitConfirmed({...input(),signal:a.signal});await entered.promise;a.abort();assert.equal((await result).outcome,'REJECTED');done.resolve();await new Promise(r=>setImmediate(r));assert.ok(output.every(x=>x===0));assert.deepEqual(f.events,['auth','normalize']);
});

test('server composition drives real verifier/job/artifact ports with actual decoder; lost ack then lookup-only recovery',async()=>{
 const claims={sub:owner,session_id:session,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',is_anonymous:false,exp:4102444800};
 const bearer='Bearer '+Buffer.from('{"alg":"HS256"}').toString('base64url')+'.'+Buffer.from(JSON.stringify(claims)).toString('base64url')+'.c2ln';
 const state={routes:[],stored:null,claim:false,ready:false,uploads:0,lookupRaw:null};
 const fetch=async(url,o)=>{
  state.routes.push(url);assert.equal(o.redirect,'manual');assert.equal(o.cache,'no-store');assert.equal(o.credentials,'omit');
  const json=x=>new Response(JSON.stringify(x),{status:200,headers:{'content-type':'application/json'}});
  if(url.endsWith('/auth/v1/user')){assert.equal(o.headers.authorization,bearer);return json({id:owner,is_anonymous:false});}
  assert.equal(o.headers.apikey,'sb_secret_SYNTHETIC');assert.equal(o.headers.authorization,undefined);
  const body=o.body && typeof o.body==='string'?JSON.parse(o.body):null;
  if(body){assert.equal(body.p_owner,owner);assert.equal(body.p_session,session);}
  if(url.endsWith('/reserve_progress_photo_upload'))return json({kind:'NOURA_PHOTO_UPLOAD_JOB_V1',owner_id:owner,photo_id:photo,date:'2026-12-09',timezone_snapshot:'UTC',state:state.claim?'processing':'reserved',version:state.claim?2:1,reservation_expires_at:'2099-01-01T00:00:00Z',reservation_usable:true,dispatch_claimed:state.claim});
  if(url.endsWith('/begin_progress_photo_processing'))return json({kind:'NOURA_PHOTO_PROCESSING_V1',owner_id:owner,photo_id:photo,state:'processing',version:2});
  if(url.endsWith('/claim_progress_photo_upload')){const fresh=!state.claim;state.claim=true;return json({kind:'DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1',ownerId:owner,photoId:photo,expectedVersion:2,contentSha256:seed.descriptor.content_sha256,storedBytes:seed.descriptor.stored_bytes,intentId:id(4),dispatchAllowed:fresh});}
  if(url.endsWith('/lookup_progress_photo_upload'))return state.lookupRaw===null?json({kind:'NOURA_PHOTO_UPLOAD_LOOKUP_V1',owner_id:owner,photo_id:photo,state:state.ready?'ready':'processing',version:state.ready?3:2,intent_version:2,...seed.descriptor}):new Response(state.lookupRaw,{status:200,headers:{'content-type':'application/json'}});
  if(url.endsWith('/publish_progress_photo_job_artifact')){state.ready=true;return json({photo_id:photo,state:'ready',version:3,content_sha256:seed.descriptor.content_sha256});}
  if(o.method==='POST'){assert.equal(state.claim,true);assert.equal(o.headers['x-upsert'],'false');state.uploads++;state.stored=Uint8Array.from(o.body);throw new Error('SYNTHETIC_LOST_ACK');}
  assert.equal(o.method,'GET');return new Response(state.stored,{status:200,headers:{'content-type':'image/jpeg','content-length':String(state.stored.length)}});
 };
 const build=()=>createProgressPhotoUploadServer({fetch,publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',normalize:decoder,approvedBuildSha256:seed.descriptor.normalizer_build_sha256,wallNow:()=>Date.UTC(2026,11,9)});
 const core=build();assert.equal(state.routes.length,0);assert.equal((await core.submitConfirmed({...input(),authorization:bearer})).outcome,'UNRESOLVED');assert.equal(state.uploads,1);
 const before=state.routes.length;assert.equal((await build().reconcile({...input(),authorization:bearer})).outcome,'APPLIED');assert.equal(state.uploads,1);assert.equal(state.ready,true);
 assert.ok(state.routes.slice(before).every(x=>!['reserve_progress_photo_upload','begin_progress_photo_processing','claim_progress_photo_upload'].some(y=>x.endsWith(y))));
 assert.ok(state.routes.every(x=>!x.includes('/sign/')&&!x.includes('/bucket')));
 state.lookupRaw='{"kind":"NOURA_PHOTO_UPLOAD_LOOKUP_V1","kind":"OTHER"}';assert.equal((await build().reconcile({...input(),authorization:bearer})).outcome,'UNRESOLVED');assert.equal(state.uploads,1);
});
