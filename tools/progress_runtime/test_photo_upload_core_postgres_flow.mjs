// Invoked only by the disposable PG harness. Fake Auth/Storage, REAL job SQL.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createProgressPhotoUploadServer} from '../../supabase/proposals/progress_photo_upload_server.mjs';
import {createPinnedPhotoNormalizer} from '../../supabase/proposals/progress_photo_normalizer_port.mjs';
const forbidden=()=>{throw new Error('NO_NETWORK');};net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;dns.lookup=forbidden;globalThis.fetch=forbidden;
assert.equal(process.env.NOURA_SYNTHETIC_LOCAL_PG,'1');const port=process.env.NOURA_SYNTHETIC_LOCAL_PG_PORT;assert.match(port,/^[0-9]{1,5}$/);
const data=JSON.parse(readFileSync(0,'utf8')),root=new URL('../../',import.meta.url),hash=x=>createHash('sha256').update(x).digest('hex');
const {owner,session,photo}=data;for(const v of [owner,session,photo])assert.match(v,/^[0-9a-f-]{36}$/);
const pg='C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin/psql.exe';
const query=sql=>execFileSync(pg,['-X','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',port,'-U','postgres','-d','postgres'],{input:sql,env:process.env,windowsHide:true,timeout:10000,encoding:'utf8'}).trim();
const sqlValue=v=>{if(typeof v==='number'){assert.ok(Number.isSafeInteger(v));return String(v);}assert.equal(typeof v,'string');assert.match(v,/^[A-Za-z0-9_:/.-]+$/);return `'${v}'`;};
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const claims={sub:owner,session_id:session,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',is_anonymous:false,exp:4102444800};
const authorization='Bearer '+Buffer.from('{"alg":"HS256"}').toString('base64url')+'.'+Buffer.from(JSON.stringify(claims)).toString('base64url')+'.c2ln';
const capsule=readFileSync(new URL('docs/m3/PROGRESS_M3_NORMALIZER_CODEC_CAPSULE_20261207.json',root));
const normalize=createPinnedPhotoNormalizer({pythonExecutable:data.python,expectedPythonSha256:JSON.parse(capsule).Python_sha256,expectedWorkerSha256:hash(readFileSync(new URL('supabase/proposals/media_normalize_v01.py',root))),expectedCapsuleSha256:hash(capsule)});
let stored=null,uploads=0,loseUpload=true,losePublish=true;const routes=[];
const rpcFields={reserve_progress_photo_upload:['p_owner','p_session','p_exp','p_photo','p_day','p_timezone','p_preference'],begin_progress_photo_processing:['p_owner','p_session','p_exp','p_photo','p_expected_version'],claim_progress_photo_upload:['p_owner','p_session','p_exp','p_photo','p_expected_version','p_sha256','p_stored_bytes','p_width','p_height','p_build','p_policy'],lookup_progress_photo_upload:['p_owner','p_session','p_exp','p_photo'],publish_progress_photo_job_artifact:['p_owner','p_session','p_exp','p_photo','p_expected_version','p_stored_bytes','p_width','p_height','p_sha256','p_normalizer_build','p_policy']};
const fetch=async(url,o)=>{
 routes.push(url);assert.equal(o.redirect,'manual');assert.equal(o.credentials,'omit');
 if(url.endsWith('/auth/v1/user'))return new Response(JSON.stringify({id:owner,is_anonymous:false}),{status:200,headers:{'content-type':'application/json'}});
 if(url.includes('/rest/v1/rpc/')){
  const name=url.split('/').at(-1),keys=rpcFields[name];assert.ok(keys);const body=JSON.parse(o.body);assert.deepEqual(Object.keys(body).sort(),[...keys].sort());assert.equal(body.p_owner,owner);assert.equal(body.p_session,session);
  const result=query('SET ROLE service_role;SELECT noura_media_api.'+name+'('+keys.map(k=>sqlValue(body[k])).join(',')+');');
  if(name==='publish_progress_photo_job_artifact'&&losePublish){losePublish=false;throw new Error('SYNTHETIC_LOST_SQL_COMMIT_REPLY');}
  return new Response(result,{status:200,headers:{'content-type':'application/json'}});
 }
 if(o.method==='POST'){
  assert.equal(url,`${origin}/storage/v1/object/progress-private/${owner}/${photo}.jpg`);assert.equal(o.headers['x-upsert'],'false');assert.equal(query(`SELECT count(*) FROM noura_media_private.photo_upload_jobs WHERE photo_id='${photo}' AND intent_id IS NOT NULL;`),'1');assert.equal(stored,null);stored=Uint8Array.from(o.body);uploads++;
  if(loseUpload){loseUpload=false;throw new Error('SYNTHETIC_LOST_STORAGE_ACK');}
  return new Response('{}',{status:200});
 }
 assert.equal(url,`${origin}/storage/v1/object/authenticated/progress-private/${owner}/${photo}.jpg`);return new Response(stored,{status:200,headers:{'content-type':'image/jpeg','content-length':String(stored.length)}});
};
const build=()=>createProgressPhotoUploadServer({fetch,publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',normalize,approvedBuildSha256:data.descriptor.normalizer_build_sha256});
const request=()=>({authorization,userConfirmed:true,photoId:photo,date:'2026-12-09',timezone:'UTC',preferenceVersion:1,inputBytes:Uint8Array.from(Buffer.from(data.original,'base64')),signal:new AbortController().signal});
const checks=[],mark=name=>checks.push({name,status:'PASS'});
assert.equal((await build().submitConfirmed(request())).outcome,'UNRESOLVED');assert.equal(uploads,1);assert.equal(query(`SELECT state||':'||version FROM noura_progress_private.photos WHERE id='${photo}';`),'processing:2');mark('actual claim committed before one upload; lost ack stays unresolved processing');
const before=routes.length;
assert.equal((await build().reconcile(request())).outcome,'UNRESOLVED');assert.equal(query(`SELECT state||':'||version FROM noura_progress_private.photos WHERE id='${photo}';`),'ready:3');mark('lookup/readback publish committed but lost SQL reply never claims success');
assert.equal((await build().reconcile(request())).outcome,'APPLIED');assert.equal(uploads,1);assert.equal(query(`SELECT count(*) FROM noura_media_private.normalized_artifacts WHERE photo_id='${photo}';`),'1');mark('replacement core reconciles ready idempotently with one artifact and one upload');
assert.ok(routes.slice(before).every(x=>!['reserve_progress_photo_upload','begin_progress_photo_processing','claim_progress_photo_upload'].some(n=>x.endsWith(n))));mark('recovery has no reserve/begin/claim or upload dispatch');
assert.ok(routes.every(x=>!x.includes('/sign/')&&!x.includes('/bucket')));mark('no bucket/sign/delete path in product flow');
console.log(JSON.stringify({status:'PASS',checks,simulated_uploads:uploads,DEV_Auth_Storage_calls:0}));
