import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import net from 'node:net';
import tls from 'node:tls';
import dns from 'node:dns';
import {createProgressMediaArtifactPorts,createProgressPhotoJobPorts,verifyNormalizedArtifact} from '../../supabase/proposals/progress_media_artifact_ports.mjs';

const forbidden=()=>{throw new Error('NETWORK_FORBIDDEN_IN_OFFLINE_TEST');};
net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;dns.lookup=forbidden;globalThis.fetch=forbidden;
const root=new URL('../../',import.meta.url);
const env=Object.fromEntries(Object.entries(process.env).filter(([key])=>['PATH','SYSTEMROOT','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA','SYSTEMDRIVE'].includes(key.toUpperCase())));
// Original exists ONLY in RAM. Run the actual pinned decoder's isolated worker;
// the child emits only a synthetic descriptor/normalized fixture, never a key.
const script=`import sys,io,json,base64
sys.path.insert(0,'supabase/proposals')
from media_normalize_v01 import normalize_in_worker
from PIL import Image,PngImagePlugin
image=Image.new('RGBA',(17,11),(30,80,130,120))
buf=io.BytesIO();meta=PngImagePlugin.PngInfo();meta.add_text('OriginalFilename','SYNTHETIC_PRIVATE_NAME');image.save(buf,format='PNG',pnginfo=meta)
d,jpeg=normalize_in_worker(buf.getvalue())
print(json.dumps({'descriptor':d,'jpeg':base64.b64encode(jpeg).decode()}))`;
const artifact=JSON.parse(execFileSync('python',['-B','-c',script],{cwd:root,env,windowsHide:true,timeout:25000,maxBuffer:8*1024*1024,stdio:['ignore','pipe','ignore']}).toString('utf8'));
const jpeg=()=>Uint8Array.from(Buffer.from(artifact.jpeg,'base64'));
const hash=b=>createHash('sha256').update(b).digest('hex');
const id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const owner=id(1),photo=id(2),session=id(3),origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const principal=()=>({kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:owner,sessionId:session,jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false});
const signal=()=>new AbortController().signal;
const args=()=>({ownerId:owner,photoId:photo,expectedVersion:2,normalized:{...artifact.descriptor},signal:signal()});
const errorCode=code=>e=>e?.code===code && e.message==='PRIVATE_PHOTO_ARTIFACT_UNAVAILABLE';
const deferred=()=>{let resolve;const promise=new Promise(r=>resolve=r);return {promise,resolve};};

function fixture() {
  const f={calls:[],claims:[],stored:null,now:0,uploadStatus:200,readStatus:200,publishStatus:200,uploadThrows:false,publishThrows:false,beforeClaim:null,beforeFetch:null,replyChange:()=>{},readChange:b=>b,rawReply:null};
  const ports=createProgressMediaArtifactPorts({serverKey:'sb_secret_SYNTHETIC',monotonicNow:()=>f.now,
    claimUpload:async t=>{f.claims.push({...t});await f.beforeClaim?.();return {kind:'DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1',ownerId:t.ownerId,photoId:t.photoId,expectedVersion:t.expectedVersion,contentSha256:t.descriptor.content_sha256,storedBytes:t.descriptor.stored_bytes,intentId:id(4),dispatchAllowed:true};},
    fetch:async(url,options)=>{
      f.calls.push({url,method:options.method});assert.equal(options.redirect,'manual');assert.equal(options.cache,'no-store');assert.equal(options.credentials,'omit');assert.equal(options.headers.apikey,'sb_secret_SYNTHETIC');assert.equal(options.headers.authorization,undefined);assert.ok(options.signal instanceof AbortSignal);await f.beforeFetch?.(url,options);
      if(options.method==='POST' && url.includes('/storage/v1/object/')) {
        assert.equal(f.claims.length,1);assert.equal(options.headers['x-upsert'],'false');assert.equal(options.headers['content-type'],'image/jpeg');assert.equal(url,`${origin}/storage/v1/object/progress-private/${owner}/${photo}.jpg`);
        f.stored=Uint8Array.from(options.body);if(f.uploadThrows)throw new Error('SYNTHETIC_SECRET_PROVIDER_ERROR');
        return new Response('DO_NOT_RETAIN_PROVIDER_BODY',{status:f.uploadStatus});
      }
      if(options.method==='GET') {
        assert.equal(url,`${origin}/storage/v1/object/authenticated/progress-private/${owner}/${photo}.jpg`);
        const bytes=f.readChange(Uint8Array.from(f.stored??jpeg()));
        return new Response(bytes,{status:f.readStatus,headers:{'content-type':'image/jpeg','content-length':String(bytes.length)}});
      }
      assert.equal(url,origin+'/rest/v1/rpc/publish_progress_photo_job_artifact');assert.equal(options.headers['content-profile'],'noura_media_api');assert.equal(options.headers['accept-profile'],'noura_media_api');
      const body=JSON.parse(options.body);assert.equal(body.p_owner,owner);assert.equal(body.p_session,session);assert.equal(body.p_photo,photo);assert.equal(body.p_expected_version,2);assert.equal(body.p_normalizer_build,artifact.descriptor.normalizer_build_sha256);assert.equal(body.p_sha256,artifact.descriptor.content_sha256);
      if(f.publishThrows)throw new Error('SYNTHETIC_SECRET_PROVIDER_ERROR');
      const saved={photo_id:photo,version:3,state:'ready',content_sha256:artifact.descriptor.content_sha256};f.replyChange(saved);
      return new Response(f.rawReply??JSON.stringify(saved),{status:f.publishStatus,headers:{'content-type':'application/json'}});
    }});
  return {...f,ports,state:f};
}

test('actual isolated normalizer output validates size/digest/dimensions and strips original metadata',()=>{
  const d=verifyNormalizedArtifact(jpeg(),artifact.descriptor);assert.equal(d.width,17);assert.equal(d.height,11);assert.equal(d.stored_bytes,jpeg().length);
  assert.equal(Buffer.from(jpeg()).includes(Buffer.from('SYNTHETIC_PRIVATE_NAME')),false);
  assert.throws(()=>verifyNormalizedArtifact(jpeg(),{...artifact.descriptor,width:18}));
});
test('constructor/import makes no call and requires explicit server-only key/fetch',()=>{
  const f=fixture();assert.equal(f.state.calls.length,0);assert.equal(f.state.claims.length,0);
  assert.throws(()=>createProgressMediaArtifactPorts({fetch:()=>{},serverKey:'sb_publishable_SYNTHETIC'}));
});
test('confirmed durable intent precedes immutable POST, full readback, then exact publish',async()=>{
  const {ports,state:f}=fixture();
  assert.equal((await ports.createImmutable({...args(),jpegBytes:jpeg()})).outcome,'UPLOAD_ACKNOWLEDGED_NOT_PUBLISHED');
  assert.equal(f.calls.length,1);
  const witness=await ports.verifyStored(args());assert.equal(f.calls.length,2);
  assert.equal(String(witness),'VerifiedProgressArtifact(redacted)');assert.deepEqual(JSON.parse(JSON.stringify(witness)),{kind:'VerifiedProgressArtifact',redacted:true});
  assert.equal((await ports.publishVerified({witness,principal:principal(),signal:signal()})).state,'ready');assert.deepEqual(f.calls.map(c=>c.method),['POST','GET','POST']);
});
test('missing durable-intent port refuses upload before any HTTP',async()=>{
  let calls=0;const ports=createProgressMediaArtifactPorts({fetch:async()=>{calls++;},serverKey:'sb_secret_SYNTHETIC'});
  await assert.rejects(ports.createImmutable({...args(),jpegBytes:jpeg()}),errorCode('UPLOAD_NOT_ADMITTED'));assert.equal(calls,0);
});
test('invalid/unconfirmed durable admission does not send',async()=>{
  for(const claimUpload of [async()=>null,async()=>({dispatchAllowed:true}),async()=>{throw new Error('SYNTHETIC_PROVIDER_ERROR');}]) {
    let calls=0;const ports=createProgressMediaArtifactPorts({fetch:async()=>{calls++;},serverKey:'sb_secret_SYNTHETIC',claimUpload});
    await assert.rejects(ports.createImmutable({...args(),jpegBytes:jpeg()}));assert.equal(calls,0);
  }
});
test('concurrent calls cannot dispatch twice while durable claim is pending',async()=>{
  const {ports,state:f}=fixture(),entered=deferred(),done=deferred();f.beforeClaim=async()=>{entered.resolve();await done.promise;};
  const first=ports.createImmutable({...args(),jpegBytes:jpeg()});await entered.promise;
  await assert.rejects(ports.createImmutable({...args(),jpegBytes:jpeg()}),errorCode('UPLOAD_NOT_ADMITTED'));done.resolve();await first;assert.equal(f.calls.length,1);assert.equal(f.claims.length,1);
});
test('caller buffer/descriptor mutation during admission cannot change uploaded bytes',async()=>{
  const {ports,state:f}=fixture(),input=args(),bytes=jpeg();f.beforeClaim=async()=>{bytes.fill(0);input.normalized.width=999;};
  await ports.createImmutable({...input,jpegBytes:bytes});assert.equal(hash(f.stored),artifact.descriptor.content_sha256);
});
test('lost upload acknowledgment is unknown, never retry/delete/publish; readback is separate',async()=>{
  const {ports,state:f}=fixture();f.uploadThrows=true;
  await assert.rejects(ports.createImmutable({...args(),jpegBytes:jpeg()}),errorCode('UPLOAD_UNCONFIRMED'));
  await assert.rejects(ports.createImmutable({...args(),jpegBytes:jpeg()}),errorCode('UPLOAD_NOT_ADMITTED'));
  assert.equal(f.calls.length,1);assert.equal(f.stored.length,jpeg().length);
  const witness=await ports.verifyStored(args());assert.equal(f.calls.length,2);assert.ok(witness);
});
for(const status of [400,401,403,409,429,500,503])test(`upload HTTP${status} is not success or absence proof`,async()=>{
  const {ports,state:f}=fixture();f.uploadStatus=status;
  await assert.rejects(ports.createImmutable({...args(),jpegBytes:jpeg()}),errorCode('UPLOAD_UNCONFIRMED'));assert.equal(f.calls.length,1);
});
test('mismatched/oversized/truncated/metadata-bearing readback never yields publication witness',async()=>{
  for(const change of [b=>{b[10]^=1;return b;},b=>b.subarray(0,b.length-1),b=>new Uint8Array(b.length+1)]) {
    const {ports,state:f}=fixture();f.readChange=change;
    await assert.rejects(ports.verifyStored(args()),errorCode('READBACK_UNCONFIRMED'));assert.equal(f.calls.length,1);
  }
  const bytes=jpeg();const injected=Buffer.concat([bytes.subarray(0,-2),Buffer.from([255,254,0,4,65,66]),bytes.subarray(-2)]);
  assert.throws(()=>verifyNormalizedArtifact(injected,{...artifact.descriptor,stored_bytes:injected.length,content_sha256:hash(injected)}));
});
test('read error/redirect refuses witness and makes no publish call',async()=>{
  for(const status of [302,400,401,403,404,500]) {
    const {ports,state:f}=fixture();f.readStatus=status;
    await assert.rejects(ports.verifyStored(args()),errorCode('READBACK_UNCONFIRMED'));assert.equal(f.calls.length,1);
  }
});
test('forged, foreign-issuer, wrong-owner and expired witnesses cannot publish',async()=>{
  const {ports,state:f}=fixture(),other=fixture().ports;
  await assert.rejects(ports.publishVerified({witness:{},principal:principal(),signal:signal()}));
  const witness=await ports.verifyStored(args());
  await assert.rejects(other.publishVerified({witness,principal:principal(),signal:signal()}));
  await assert.rejects(ports.publishVerified({witness,principal:{...principal(),ownerId:id(9)},signal:signal()}),errorCode('WITNESS_REJECTED'));
  f.now=15001;await assert.rejects(ports.publishVerified({witness,principal:principal(),signal:signal()}));assert.equal(f.calls.length,1);
});
test('wrong publication target or duplicate JSON cannot become ready',async()=>{
  for(const raw of [JSON.stringify({photo_id:id(9),version:3,state:'ready',content_sha256:artifact.descriptor.content_sha256}),`{"photo_id":"${photo}","version":3,"state":"failed","state":"ready","content_sha256":"${artifact.descriptor.content_sha256}"}`]) {
    const {ports,state:f}=fixture();f.rawReply=raw;const witness=await ports.verifyStored(args());
    await assert.rejects(ports.publishVerified({witness,principal:principal(),signal:signal()}),errorCode('PUBLISH_UNCONFIRMED'));assert.equal(f.calls.length,2);
  }
});
test('lost publish reply consumes witness; explicit new readback permits same-descriptor idempotent reconciliation',async()=>{
  const {ports,state:f}=fixture();f.publishThrows=true;const witness=await ports.verifyStored(args());
  await assert.rejects(ports.publishVerified({witness,principal:principal(),signal:signal()}),errorCode('PUBLISH_UNCONFIRMED'));
  await assert.rejects(ports.publishVerified({witness,principal:principal(),signal:signal()}),errorCode('WITNESS_REJECTED'));assert.equal(f.calls.length,2);
  f.publishThrows=false;const next=await ports.verifyStored(args());await ports.publishVerified({witness:next,principal:principal(),signal:signal()});assert.deepEqual(f.calls.map(c=>c.method),['GET','POST','GET','POST']);
});
test('abort during durable admission never dispatches an upload later',async()=>{
  const {ports,state:f}=fixture(),abort=new AbortController(),entered=deferred(),done=deferred();f.beforeClaim=async()=>{entered.resolve();await done.promise;};
  const result=ports.createImmutable({...args(),jpegBytes:jpeg(),signal:abort.signal});const rejected=assert.rejects(result);await entered.promise;abort.abort();await rejected;done.resolve();await new Promise(r=>setImmediate(r));assert.equal(f.calls.length,0);
});
test('invalid target, version, format or raw descriptor extension denied before admission/HTTP',async()=>{
  const {ports,state:f}=fixture();
  for(const change of [a=>a.ownerId='../other',a=>a.photoId='https://evil.invalid',a=>a.expectedVersion=0,a=>a.normalized.url='https://evil.invalid',a=>a.normalized.policy_version='UNAPPROVED']) {
    const value=args();change(value);await assert.rejects(ports.createImmutable({...value,jpegBytes:jpeg()}));
  }
  assert.equal(f.calls.length,0);assert.equal(f.claims.length,0);
});

test('job transport captures verified actor and cannot be retargeted by later object mutation',async()=>{
  const who=principal();let calls=0;
  const jobs=createProgressPhotoJobPorts({principal:who,serverKey:'sb_secret_SYNTHETIC',fetch:async(url,options)=>{
    calls++;const body=JSON.parse(options.body);assert.equal(body.p_owner,owner);assert.equal(body.p_session,session);assert.equal(options.headers.authorization,undefined);assert.equal(options.headers.apikey,'sb_secret_SYNTHETIC');
    return new Response(JSON.stringify({kind:'NOURA_PHOTO_UPLOAD_JOB_V1',owner_id:owner,photo_id:photo,date:'2026-12-09',timezone_snapshot:'UTC',version:1,state:'reserved',reservation_expires_at:'2026-12-09T12:00:00+00:00',reservation_usable:true,dispatch_claimed:false}),{headers:{'content-type':'application/json'}});
  }});
  who.ownerId=id(99);who.sessionId=id(98);
  const saved=await jobs.reserve({photoId:photo,date:'2026-12-09',timezone:'UTC',preferenceVersion:1,signal:signal()});assert.equal(saved.owner_id,owner);assert.equal(calls,1);
});
test('job transport refuses foreign owner claim and invalid date before RPC',async()=>{
  let calls=0;const jobs=createProgressPhotoJobPorts({principal:principal(),serverKey:'sb_secret_SYNTHETIC',fetch:async()=>{calls++;}});
  await assert.rejects(jobs.claimUpload({ownerId:id(99),photoId:photo,expectedVersion:2,descriptor:artifact.descriptor,signal:signal()}));
  await assert.rejects(jobs.reserve({photoId:photo,date:'2026-02-30',timezone:'UTC',preferenceVersion:1,signal:signal()}));assert.equal(calls,0);
});
test('unknown/redirect/malformed or duplicate job result cannot grant dispatch',async()=>{
  const good={kind:'DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1',ownerId:owner,photoId:photo,expectedVersion:2,contentSha256:artifact.descriptor.content_sha256,storedBytes:artifact.descriptor.stored_bytes,intentId:id(7),dispatchAllowed:true};
  for(const [status,raw] of [[400,'PRIVATE_BODY'],[302,'REDIRECT'],[200,JSON.stringify({...good,dispatchAllowed:'true'})],[200,'{"dispatchAllowed":false,"dispatchAllowed":true}']]) {
    let calls=0;const jobs=createProgressPhotoJobPorts({principal:principal(),serverKey:'sb_secret_SYNTHETIC',fetch:async()=>{calls++;return new Response(raw,{status,headers:{'content-type':'application/json'}});}});
    await assert.rejects(jobs.claimUpload({ownerId:owner,photoId:photo,expectedVersion:2,descriptor:artifact.descriptor,signal:signal()}));assert.equal(calls,1);
  }
});
test('null job result stays null; replay false is retained and never converted to permission',async()=>{
  const good={kind:'DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1',ownerId:owner,photoId:photo,expectedVersion:2,contentSha256:artifact.descriptor.content_sha256,storedBytes:artifact.descriptor.stored_bytes,intentId:id(7),dispatchAllowed:false};
  for(const raw of ['null',JSON.stringify(good)]) {
    const jobs=createProgressPhotoJobPorts({principal:principal(),serverKey:'sb_secret_SYNTHETIC',fetch:async()=>new Response(raw,{headers:{'content-type':'application/json'}})});
    const value=await jobs.claimUpload({ownerId:owner,photoId:photo,expectedVersion:2,descriptor:artifact.descriptor,signal:signal()});assert.equal(value?.dispatchAllowed??null,raw==='null'?null:false);
  }
});
test('readback cancellation cancels stream and cannot yield a witness',async()=>{
  let arrived,wasCancelled=false;const entered=deferred(),abort=new AbortController();
  const ports=createProgressMediaArtifactPorts({serverKey:'sb_secret_SYNTHETIC',fetch:async()=>new Response(new ReadableStream({start(controller){arrived=controller;entered.resolve();},cancel(){wasCancelled=true;}}),{headers:{'content-type':'image/jpeg'}})});
  const value=ports.verifyStored({...args(),signal:abort.signal});const rejected=assert.rejects(value);await entered.promise;arrived.enqueue(jpeg().subarray(0,10));abort.abort();await rejected;await new Promise(r=>setImmediate(r));assert.equal(wasCancelled,true);
});
