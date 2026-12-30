// Test-only bridge: actual local SQL + actual artifact/job ports + fake Storage.
// NOT PostgREST/JWT/DEV evidence and NOT an operator/execution entry point.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import net from 'node:net';
import tls from 'node:tls';
import dns from 'node:dns';
import {createProgressMediaArtifactPorts,createProgressPhotoJobPorts} from '../../supabase/proposals/progress_media_artifact_ports.mjs';

assert.equal(process.env.NOURA_SYNTHETIC_LOCAL_PG,'1');
const port=process.env.NOURA_SYNTHETIC_LOCAL_PG_PORT;assert.match(port,/^[1-9][0-9]{0,4}$/);assert.ok(Number(port)<=65535);
const forbidden=()=>{throw new Error('REMOTE_NETWORK_FORBIDDEN');};net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;dns.lookup=forbidden;globalThis.fetch=forbidden;
const input=JSON.parse(readFileSync(0,'utf8'));const bytes=Uint8Array.from(Buffer.from(input.jpeg,'base64'));
const uuid=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const owner=uuid(4),session=uuid(14),photo=uuid(1000),origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const principal={kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:owner,sessionId:session,jwtExpiresAt:Math.floor(Date.now()/1000)+300,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
const pg='C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin/psql.exe';
const env=Object.fromEntries(Object.entries(process.env).filter(([k])=>['PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA','PGPASSWORD'].includes(k.toUpperCase())));
env.PGCONNECT_TIMEOUT='5';env.PGAPPNAME='noura_photo_ports_sql_flow';
const query=sql=>execFileSync(pg,['-X','-h','127.0.0.1','-p',port,'-U','postgres','-d','postgres','-Atq','-v','ON_ERROR_STOP=1'],{input:sql,env,timeout:10000,windowsHide:true,stdio:['pipe','pipe','pipe']}).toString('utf8').trim();
const rpcNames=new Set(['reserve_progress_photo_upload','begin_progress_photo_processing','claim_progress_photo_upload','publish_progress_photo_job_artifact']);
const numeric=new Set(['p_exp','p_jwt_exp','p_expected_version','p_stored_bytes','p_width','p_height','p_preference']);
const allowed=new Set([...numeric,'p_owner','p_session','p_photo','p_day','p_timezone','p_sha256','p_build','p_normalizer_build','p_policy']);
let stored=null,uploadCount=0,rpcCount=0,dropUpload=true,dropPublish=true;
const routes=[];
const fetch=async(url,options)=>{
  routes.push({url,method:options.method});assert.equal(options.redirect,'manual');assert.equal(options.credentials,'omit');assert.equal(options.headers.apikey,'sb_secret_SYNTHETIC');assert.equal(options.headers.authorization,undefined);
  if(url.startsWith(origin+'/rest/v1/rpc/')) {
    const name=url.slice((origin+'/rest/v1/rpc/').length);assert.ok(rpcNames.has(name));
    const body=JSON.parse(options.body);const args=Object.entries(body).map(([key,value])=>{assert.ok(allowed.has(key));if(numeric.has(key)){assert.ok(Number.isSafeInteger(value));return `${key}=>${value}`;}assert.equal(typeof value,'string');return `${key}=>'${value.replaceAll("'","''")}'`;});
    rpcCount++;const result=query(`SET ROLE service_role;SELECT noura_media_api.${name}(${args.join(',')});`);
    if(name==='publish_progress_photo_job_artifact' && dropPublish){dropPublish=false;throw new Error('SYNTHETIC_LOST_AFTER_SQL_COMMIT');}
    return new Response(result,{status:200,headers:{'content-type':'application/json'}});
  }
  if(options.method==='POST') {
    assert.equal(url,`${origin}/storage/v1/object/progress-private/${owner}/${photo}.jpg`);assert.equal(options.headers['x-upsert'],'false');
    assert.equal(query(`SELECT count(*) FROM noura_media_private.photo_upload_jobs WHERE photo_id='${photo}' AND intent_id IS NOT NULL;`),'1');
    assert.equal(stored,null);stored=Uint8Array.from(options.body);uploadCount++;
    if(dropUpload){dropUpload=false;throw new Error('SYNTHETIC_LOST_UPLOAD_ACK');}
    return new Response('{}',{status:200});
  }
  assert.equal(options.method,'GET');assert.equal(url,`${origin}/storage/v1/object/authenticated/progress-private/${owner}/${photo}.jpg`);
  return new Response(stored,{status:200,headers:{'content-type':'image/jpeg','content-length':String(stored.length)}});
};
const jobs=createProgressPhotoJobPorts({fetch,serverKey:'sb_secret_SYNTHETIC',principal});
const signal=()=>new AbortController().signal;
const parameters=()=>({ownerId:owner,photoId:photo,expectedVersion:2,normalized:input.descriptor,signal:signal()});
const checks=[];
const mark=name=>checks.push({name,status:'PASS'});
const reserved=await jobs.reserve({photoId:photo,date:'2026-12-09',timezone:'UTC',preferenceVersion:1,signal:signal()});assert.equal(reserved.version,1);assert.equal(reserved.state,'reserved');mark('JS reserve decodes actual SQL contract');
const processing=await jobs.beginProcessing({photoId:photo,expectedVersion:1,signal:signal()});assert.equal(processing.version,2);mark('JS begin decodes actual SQL CAS');
const first=createProgressMediaArtifactPorts({fetch,serverKey:'sb_secret_SYNTHETIC',claimUpload:jobs.claimUpload});
await assert.rejects(first.createImmutable({...parameters(),jpegBytes:bytes}),e=>e.code==='UPLOAD_UNCONFIRMED');assert.equal(uploadCount,1);mark('actual committed SQL intent precedes fake Storage upload');
const replacement=createProgressMediaArtifactPorts({fetch,serverKey:'sb_secret_SYNTHETIC',claimUpload:jobs.claimUpload});
await assert.rejects(replacement.createImmutable({...parameters(),jpegBytes:bytes}),e=>e.code==='UPLOAD_NOT_ADMITTED');assert.equal(uploadCount,1);mark('replacement factory cannot resend a durable claimed upload');
const witness=await replacement.verifyStored(parameters());mark('explicit readback verifies actual normalizer bytes after lost upload reply');
await assert.rejects(replacement.publishVerified({witness,principal,signal:signal()}),e=>e.code==='PUBLISH_UNCONFIRMED');
assert.equal(query(`SELECT state||':'||version FROM noura_progress_private.photos WHERE id='${photo}';`),'ready:3');mark('lost publish reply leaves actual SQL commit ready without false client success');
await assert.rejects(replacement.publishVerified({witness,principal,signal:signal()}),e=>e.code==='WITNESS_REJECTED');mark('unknown publication witness cannot dispatch twice');
const recovery=await replacement.verifyStored(parameters());
const saved=await replacement.publishVerified({witness:recovery,principal,signal:signal()});assert.equal(saved.version,3);mark('new verified readback reconciles same-descriptor SQL publish idempotently');
assert.equal(query(`SELECT count(*) FROM noura_media_private.normalized_artifacts WHERE photo_id='${photo}';`),'1');mark('one artifact witness and unchanged ready version after reconciliation');
const replay=await jobs.claimUpload({ownerId:owner,photoId:photo,expectedVersion:2,descriptor:input.descriptor,signal:signal()});assert.equal(replay.dispatchAllowed,false);assert.equal(uploadCount,1);mark('ready durable job never re-grants Storage dispatch');
assert.ok(routes.every(r=>r.method!=='DELETE' && !r.url.includes('/auth/') && !r.url.includes('/sign/')));mark('no Auth, delete, direct signed URL or automatic cleanup route');
console.log(JSON.stringify({status:'PASS',checks,rpc_count:rpcCount,simulated_storage_writes:uploadCount,DEV_Auth_Storage_calls:0}));
