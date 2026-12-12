// Invoked ONLY by the new disposable local PG harness. Real SQL; RAM Storage.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createProgressFencedPhotoPorts,createProgressPhotoErasurePorts} from '../../supabase/proposals/progress_photo_erasure_ports.mjs';
import {createProgressPhotoUploadCore} from '../../supabase/proposals/progress_photo_upload_core.mjs';
const forbidden=()=>{throw new Error('NO_NETWORK');};net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;dns.lookup=forbidden;globalThis.fetch=forbidden;
assert.equal(process.env.NOURA_SYNTHETIC_LOCAL_PG,'1');const port=process.env.NOURA_SYNTHETIC_LOCAL_PG_PORT;assert.match(port,/^[0-9]{1,5}$/);
const data=JSON.parse(readFileSync(0,'utf8')),uid=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const {owner,session}=data,d=data.descriptor,jpeg=Uint8Array.from(Buffer.from(data.jpeg,'base64'));
const pg='C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin/psql.exe';
const query=sql=>execFileSync(pg,['-X','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',port,'-U','postgres','-d','postgres'],{input:sql,env:process.env,windowsHide:true,timeout:10000,encoding:'utf8'}).trim();
const literal=v=>{if(v===null)return 'NULL';if(typeof v==='boolean')return v?'true':'false';if(typeof v==='number'){assert.ok(Number.isSafeInteger(v));return String(v);}assert.equal(typeof v,'string');assert.match(v,/^[A-Za-z0-9_:/.-]+$/);return `'${v}'`;};
const names=new Set(['reserve_progress_photo_upload','begin_progress_photo_processing','claim_progress_photo_upload_fenced','acknowledge_progress_photo_writer','publish_progress_photo_job_artifact','lookup_progress_photo_upload','request_progress_photo_erasure','lookup_progress_photo_erasure','claim_progress_photo_erasure','complete_progress_photo_erasure']);
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const principal={kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:owner,sessionId:session,jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
const contract={origin,bucket:'progress-private',private:true,type:'STANDARD',versioning:'DISABLED',privileged_unmasked_read:true,read_after_delete:'STRONG_UNCACHED',exclusive_fenced_writers:true};
const stored=new Map(),calls=[],checks=[],mark=name=>checks.push({name,status:'PASS'});
let pauseUpload=null,uploadStarted=null,loseUpload=false,loseDelete=false,loseProbe=false,loseComplete=false;
const json=value=>new Response(JSON.stringify(value),{status:200,headers:{'content-type':'application/json'}});
const rawFetch=async(url,o)=>{
 calls.push({url,method:o.method});assert.equal(new URL(url).origin,origin);assert.equal(o.redirect,'manual');assert.equal(o.credentials,'omit');assert.equal(o.cache,'no-store');assert.equal(o.headers.apikey,'sb_secret_SYNTHETIC');
 if(url.includes('/rest/v1/rpc/')){
  const name=url.split('/').at(-1);assert.ok(names.has(name));const fields=JSON.parse(o.body);assert.ok(Object.keys(fields).every(k=>/^p_[a-z_0-9]+$/.test(k)));
  const raw=query('SET ROLE service_role;SELECT noura_media_api.'+name+'('+Object.entries(fields).map(([k,v])=>k+'=>'+literal(v)).join(',')+');');
  if(name==='complete_progress_photo_erasure'&&loseComplete){loseComplete=false;throw new Error('SYNTHETIC_LOST_SQL_REPLY');}
  return json(raw===''?null:raw==='t'?true:raw==='f'?false:JSON.parse(raw));
 }
 const photo=new URL(url).pathname.split('/').at(-1).slice(0,-4);assert.match(photo,/^[0-9a-f-]{36}$/);
 if(o.method==='POST'){
  assert.equal(o.headers['x-upsert'],'false');assert.equal(stored.has(photo),false);
  assert.equal(query(`SELECT count(*) FROM noura_media_private.photo_writer_fences WHERE photo_id='${photo}' AND acknowledged_at IS NULL;`),'1');
  uploadStarted?.();if(pauseUpload)await pauseUpload;
  stored.set(photo,Uint8Array.from(o.body));if(loseUpload){loseUpload=false;throw new Error('SYNTHETIC_LOST_UPLOAD_ACK');}return json({});
 }
 if(o.method==='DELETE'){stored.delete(photo);if(loseDelete){loseDelete=false;throw new Error('SYNTHETIC_LOST_DELETE_REPLY');}return json({message:'Successfully deleted'});}
 assert.equal(o.method,'GET');assert.ok(url.includes('/object/authenticated/'));
 if(loseProbe){loseProbe=false;throw new Error('SYNTHETIC_LOST_PROBE_REPLY');}
 if(stored.has(photo))return new Response(stored.get(photo),{headers:{'content-type':'image/jpeg'}});
 return new Response(JSON.stringify({code:'NoSuchKey',statusCode:'404',message:'Synthetic missing'}),{status:400,headers:{'content-type':'application/json'}});
};
const fetch=async(url,o)=>{try{return await rawFetch(url,o);}catch(e){if(!String(e.message).startsWith('SYNTHETIC_'))console.error(e.stack);throw e;}};
const signal=()=>new AbortController().signal;
const upload=()=>createProgressFencedPhotoPorts({fetch,serverKey:'sb_secret_SYNTHETIC',principal});
const erasure=()=>createProgressPhotoErasurePorts({fetch,serverKey:'sb_secret_SYNTHETIC',verifyProviderContract:async()=>({...contract})});
const args=n=>({ownerId:owner,photoId:uid(n),commandId:uid(n+200),signal:signal()});
const request=(n,v=2)=>({...args(n),principal,expectedVersion:v,confirmed:true});
async function prepare(n,day){const p=upload();assert.ok(await p.reserve({photoId:uid(n),date:day,timezone:'UTC',preferenceVersion:1,signal:signal()}));assert.equal((await p.beginProcessing({photoId:uid(n),expectedVersion:1,signal:signal()})).version,2);return p;}
const artifact=n=>({ownerId:owner,photoId:uid(n),expectedVersion:2,normalized:d,jpegBytes:jpeg,signal:signal()});
// A real committed pre-dispatch fence while the old Storage POST is still live.
const up=await prepare(103,'2026-12-09');let start,release;
const started=new Promise(r=>start=r);pauseUpload=new Promise(r=>release=r);uploadStarted=start;
const pendingUpload=up.createImmutable(artifact(103));await started;
const e=erasure();assert.equal((await e.requestConfirmed(request(103))).state,'delete_pending');
const before=calls.filter(x=>x.url.includes('/storage/')).length;
assert.equal((await e.eraseOnce(args(103))).reason,'WRITER_UNSETTLED');assert.equal(calls.filter(x=>x.url.includes('/storage/')).length,before);mark('tombstone during in-flight POST: no delete/probe/quota release until writer settles');
release();await pendingUpload;pauseUpload=null;uploadStarted=null;
assert.equal(query(`SELECT state||':'||version FROM noura_progress_private.photos WHERE id='${uid(103)}';`),'delete_pending:3');
const deleted103=await erasure().eraseOnce(args(103));assert.equal(deleted103.outcome,'DELETED',JSON.stringify({deleted103,last:calls.slice(-7),job:query('SELECT row_to_json(j) FROM noura_media_private.photo_erasure_jobs j;')}));assert.equal(stored.has(uid(103)),false);mark('late upload 2xx settles fence after tombstone; exact object deletion and semantic absence complete actual SQL');
assert.equal(query(`SELECT state||':'||version FROM noura_progress_private.photos WHERE id='${uid(103)}';`),'deleted:4');mark('deleted version advances only after verified absence');
const delCount=()=>calls.filter(x=>x.method==='DELETE').length;
const count=delCount();assert.equal((await erasure().eraseOnce(args(103))).outcome,'DELETED');assert.equal(delCount(),count);mark('replacement worker replay never dispatches DELETE twice');
assert.equal((await e.requestConfirmed(request(103))).state,'deleted');mark('original command replay binds original expected version');

// Fill date quota; pending deletion never releases, positive proof does.
const up4=await prepare(104,'2026-12-10');await up4.createImmutable(artifact(104));
const up5=await prepare(105,'2026-12-10');await up5.createImmutable(artifact(105));
const up6=await prepare(106,'2026-12-10');loseUpload=true;await assert.rejects(up6.createImmutable(artifact(106)));
assert.equal(await upload().reserve({photoId:uid(107),date:'2026-12-10',timezone:'UTC',preferenceVersion:1,signal:signal()}),null);mark('three occupied intents deny a fourth reservation');
await e.requestConfirmed(request(106));assert.equal((await e.eraseOnce(args(106))).reason,'WRITER_UNSETTLED');
assert.equal(await upload().reserve({photoId:uid(107),date:'2026-12-10',timezone:'UTC',preferenceVersion:1,signal:signal()}),null);mark('lost upload ACK never settles on timeout or tombstone; quota remains occupied');
await e.requestConfirmed(request(104));loseDelete=true;loseProbe=true;
assert.equal((await e.eraseOnce(args(104))).outcome,'DELETE_PENDING');assert.equal(stored.has(uid(104)),false);const oldDeletes=delCount();
assert.equal((await erasure().reconcile(args(104))).outcome,'DELETED');assert.equal(delCount(),oldDeletes);mark('lost DELETE and probe reply recover via explicit GET only, across worker replacement');
assert.ok(await upload().reserve({photoId:uid(107),date:'2026-12-10',timezone:'UTC',preferenceVersion:1,signal:signal()}));mark('quota released only after atomic deleted plus absence_verified_at');

// Ready photo grants are revoked by the actual tombstone transaction.
const witness=await up5.verifyStored({ownerId:owner,photoId:uid(105),expectedVersion:2,normalized:d,signal:signal()});
assert.equal((await up5.publishVerified({witness,principal,signal:signal()})).state,'ready');
const grantFields=`'${owner}','${session}',4102444800,'${uid(105)}',3,'${uid(805)}','${'a'.repeat(64)}','${uid(905)}'`;
assert.notEqual(query('SET ROLE service_role;SELECT noura_media_api.mint_progress_media_grant_v01('+grantFields+');'),'');
await e.requestConfirmed(request(105,3));
assert.equal(query('SET ROLE service_role;SELECT noura_media_api.authorize_progress_media_read_v01('+grantFields+');'),'');
assert.equal(query(`SELECT revoked_at IS NOT NULL FROM noura_media_private.read_grants WHERE photo_id='${uid(105)}';`),'t');mark('tombstone revokes minted grant and denies actual authorize SQL before physical erase');
// User session may end AFTER authorized tombstone; worker settlement continues.
query(`UPDATE auth.sessions SET not_after=now()-interval '1 second' WHERE id='${session}';`);
loseComplete=true;assert.equal((await e.eraseOnce(args(105))).outcome,'DELETE_PENDING');
assert.equal((await erasure().reconcile(args(105))).outcome,'DELETED');mark('lost completion reply resolves from durable job after logout, without new Auth or DELETE');
query(`UPDATE auth.sessions SET not_after=NULL WHERE id='${session}';`);

// No upload ever granted: absence is still read-verified, never inferred.
const noUpload=upload();assert.ok(await noUpload.reserve({photoId:uid(108),date:'2026-12-11',timezone:'UTC',preferenceVersion:1,signal:signal()}));
await e.requestConfirmed(request(108,1));assert.equal((await e.eraseOnce(args(108))).outcome,'DELETED');mark('never-dispatched reservation uses tombstone fence and real absence probe before completion');

// Legacy dispatch was granted by pre-delta code: no fence may be synthesized.
await prepare(109,'2026-12-12');
query(`UPDATE noura_media_private.photo_upload_jobs SET intent_id='${uid(709)}',intent_version=2,content_sha256='${d.content_sha256}',stored_bytes=${d.stored_bytes},width=${d.width},height=${d.height},normalizer_build_sha256='${d.normalizer_build_sha256}',policy_version='${d.policy_version}',dispatched_at=now() WHERE photo_id='${uid(109)}';`);
await e.requestConfirmed(request(109));const legacyStart=calls.length;
assert.equal((await e.eraseOnce(args(109))).reason,'WRITER_UNSETTLED');assert.ok(calls.slice(legacyStart).every(x=>!x.url.includes('/storage/')));mark('legacy unknown writer is quarantined with zero Storage attempts, never backfilled as settled');
assert.equal(query(`SELECT count(*) FROM noura_media_private.photo_writer_fences WHERE photo_id='${uid(109)}';`),'0');
// Actual existing product core requires ALL six ports, including lookupJob.
const core=createProgressPhotoUploadCore({verifyPrincipal:async()=>principal,normalize:async()=>({descriptor:d,jpegBytes:Uint8Array.from(jpeg)}),portsFor:p=>createProgressFencedPhotoPorts({fetch,serverKey:'sb_secret_SYNTHETIC',principal:p}),approvedBuildSha256:d.normalizer_build_sha256});
const form={authorization:'Bearer c3lu.c3lu.c3lu',userConfirmed:true,photoId:uid(110),date:'2026-12-13',timezone:'UTC',preferenceVersion:1,inputBytes:Uint8Array.from([1]),signal:signal()};
assert.equal((await core.submitConfirmed(form)).outcome,'APPLIED');mark('unchanged actual upload core composes all fenced ports and publishes using real SQL');
const postsBefore=calls.filter(x=>x.url.includes('/storage/')&&x.method==='POST').length;
assert.equal((await core.reconcile({...form,signal:signal()})).outcome,'APPLIED');assert.equal(calls.filter(x=>x.url.includes('/storage/')&&x.method==='POST').length,postsBefore);
await e.requestConfirmed(request(110,3));assert.equal((await e.eraseOnce(args(110))).outcome,'DELETED');mark('actual core lookup/reconcile does not resend upload; subsequent confirmed deletion proves absence');
assert.ok(calls.every(x=>!x.url.includes('/auth/')&&!x.url.includes('/bucket')&&!x.url.includes('/sign/')));mark('zero Auth, bucket, signing or provisioning routes');
jpeg.fill(0);for(const bytes of stored.values())bytes.fill(0);stored.clear();
console.log(JSON.stringify({status:'PASS',checks,simulated_deletes:delCount(),DEV_Auth_Storage_calls:0}));
