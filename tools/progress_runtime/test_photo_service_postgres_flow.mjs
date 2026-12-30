// TEST ONLY: persistent local psql session emulates a query/release driver.
// Production connector must use parameter binding + verified TLS; no psql/DB
// password collector or deployment mechanism is shipped by this test harness.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawn, execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import net from 'node:net'; import tls from 'node:tls'; import dns from 'node:dns';
import {createProgressPhotoService} from '../../supabase/proposals/progress_photo_service.mjs';
const forbidden = () => { throw new Error('NO_NETWORK'); };
net.connect = forbidden; net.createConnection = forbidden; tls.connect = forbidden; dns.lookup = forbidden; globalThis.fetch = forbidden;
assert.equal(process.env.NOURA_SYNTHETIC_LOCAL_PG,'1');
const port = process.env.NOURA_SYNTHETIC_LOCAL_PG_PORT; assert.match(port,/^[0-9]{1,5}$/);
const seed = JSON.parse(readFileSync(0,'utf8'));
const pg = 'C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin/psql.exe';
const pgArgs = ['-X','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',port,'-U','postgres','-d','postgres'];
const admin = text => execFileSync(pg,pgArgs,{input:text,env:process.env,windowsHide:true,timeout:10000,encoding:'utf8'}).trim();
const clients = new Set(), sqlCalls = [], releases = [];
const literal = v => v === null ? 'NULL' : typeof v === 'boolean' ? (v?'true':'false') : typeof v === 'number' ? (assert.ok(Number.isSafeInteger(v)),String(v)) : (assert.equal(typeof v,'string'),"'"+v.replaceAll("'","''")+"'");
async function connect() {
  const child = spawn(pg,pgArgs,{env:process.env,windowsHide:true,stdio:['pipe','pipe','pipe']}); clients.add(child);
  let buffer='', pending, serial=0, closed=false;
  const deny = () => { if(pending){pending.reject(new Error('SYNTHETIC_DB_DENIED'));pending=null;} };
  child.on('error',deny); child.on('close',()=>{closed=true;clients.delete(child);deny();}); child.stdin.on('error',deny);
  child.stderr.on('data',()=>{}); // Synthetic SQL error text is discarded, not exported.
  child.stdout.on('data',chunk=>{
    buffer=(buffer+chunk.toString('utf8')).replaceAll('\r\n','\n');
    if(pending && buffer.includes(pending.marker+'\n')){
      const rows=buffer.slice(0,buffer.indexOf(pending.marker+'\n')).trim();buffer=buffer.slice(buffer.indexOf(pending.marker+'\n')+pending.marker.length+1);
      const held=pending;pending=null;held.resolve(held.scalar?{rowCount:1,rows:[{result:rows||null}]}:{});
    }
  });
  return {
    query:({text,values})=>new Promise((resolve,reject)=>{
      if(closed||pending){reject(new Error('SYNTHETIC_DB_CLOSED'));return;}
      const marker='noura_query_end_'+(++serial);pending={marker,resolve,reject,scalar:text.startsWith('SELECT ')};sqlCalls.push(text);
      const command=values.length ? 'PREPARE noura_test AS '+text+';\nEXECUTE noura_test('+values.map(literal).join(',')+');\nDEALLOCATE noura_test;' : text+';';
      child.stdin.write(command+'\n\\echo '+marker+'\n');
    }),
    release:destroy=>{releases.push(destroy);if(destroy)child.kill();else child.stdin.end('\\q\n');},
  };
}
const uid=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',photo=uid(103),command=uid(301);
const hash=b=>createHash('sha256').update(b).digest('hex'),root=new URL('../../',import.meta.url);
const capsule=readFileSync(new URL('docs/m3/PROGRESS_M3_NORMALIZER_CODEC_CAPSULE_20261207.json',root));
const normalizer={pythonExecutable:seed.python,expectedPythonSha256:JSON.parse(capsule).Python_sha256,expectedWorkerSha256:hash(readFileSync(new URL('supabase/proposals/media_normalize_v01.py',root))),expectedCapsuleSha256:hash(capsule)};
const checks=[],mark=name=>checks.push({name,status:'PASS'}),stored=new Map();
let enabled=false,objects=0,deletes=0,auths=0,admissions=0,released=0,workerAdmits=0,workerReleases=0,providerProofs=0,loseDelete=false,loseUploadAck=false;
const json=(v,status=200)=>new Response(JSON.stringify(v),{status,headers:{'content-type':'application/json'}});
function bearer(owner=seed.owner,session=seed.session,extra={}){return 'Bearer '+Buffer.from('{"alg":"HS256"}').toString('base64url')+'.'+Buffer.from(JSON.stringify({sub:owner,session_id:session,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',is_anonymous:false,exp:4102444800,...extra})).toString('base64url')+'.c2ln';}
const fetch=async(url,o)=>{
  assert.equal(o.redirect,'manual');assert.equal(o.credentials,'omit');assert.equal(o.cache,'no-store');
  assert.ok(!url.includes('/rest/'),'private RPC MUST NOT reach PostgREST');
  if(url.endsWith('/auth/v1/user')){auths++;const c=JSON.parse(Buffer.from(o.headers.authorization.slice(7).split('.')[1],'base64url'));return json({id:c.sub,is_anonymous:c.is_anonymous});}
  assert.equal(o.headers.apikey,'sb_secret_SYNTHETIC');
  const path=url.replace('/authenticated/','/').slice((origin+'/storage/v1/object/').length);
  if(o.method==='POST'){objects++;assert.equal(o.headers['x-upsert'],'false');assert.ok(!stored.has(path));stored.set(path,Uint8Array.from(o.body));if(loseUploadAck)throw new Error('SYNTHETIC_LOST_UPLOAD_ACK');return json({});}
  if(o.method==='DELETE'){deletes++;stored.delete(path);if(loseDelete)throw new Error('SYNTHETIC_LOST_DELETE_RESPONSE');return json({});}
  assert.equal(o.method,'GET');const bytes=stored.get(path);return bytes?new Response(bytes,{headers:{'content-type':'image/jpeg'}}):json({code:'NoSuchKey',statusCode:'404',error:'NoSuchKey'},400);
};
const config={fetch,connect,publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',normalizer,approvedBuildSha256:seed.descriptor.normalizer_build_sha256,
  admit:async()=>{admissions++;return()=>{released++;};},admitWorker:async()=>{workerAdmits++;return()=>{workerReleases++;};},
  verifyProviderContract:async()=>{providerProofs++;return {origin,bucket:'progress-private',private:true,type:'STANDARD',versioning:'DISABLED',privileged_unmasked_read:true,read_after_delete:'STRONG_UNCACHED',exclusive_fenced_writers:true};}};
// The proof above describes only this RAM storage fixture. It is NOT evidence
// that hosted Storage provides this contract, nor shipped as a default.
const service=createProgressPhotoService({...config,isEnabled:()=>enabled});
function request(route,{authorization=bearer(),body,signal,photoId=photo,commandId=command}={}){
  const headers={authorization,'x-noura-request-id':uid(400+auths)};let data;
  if(route==='read'||route==='grant'){headers['content-type']='application/json';data=JSON.stringify(body);}
  else if(route.startsWith('delete')){Object.assign(headers,{'x-noura-photo-protocol':'noura-progress-photo-delete-v1','x-noura-photo-id':photoId,'x-noura-command-id':commandId,'x-noura-photo-version':'3','x-noura-user-confirmed':'true','content-type':'application/octet-stream'});}
  else{Object.assign(headers,{'x-noura-photo-protocol':'noura-progress-photo-upload-v1','x-noura-photo-id':photoId,'x-noura-user-confirmed':'true','content-type':'application/octet-stream',...(route==='upload'?{'x-noura-photo-date':seed.date,'x-noura-timezone':'UTC','x-noura-preference-version':'1'}:{})});data=route==='upload'?Buffer.from(seed.original,'base64'):undefined;}
  return new Request(origin+'/functions/v1/progress-media/'+route,{method:'POST',headers,body:data,signal});
}
async function parsed(route,options){const r=await service.handle(request(route,options));return {status:r.status,value:await r.json()};}
try {
  assert.equal(sqlCalls.length,0);assert.equal(auths,0);
  for(const route of ['read','grant','upload','reconcile','delete','delete-status'])assert.equal((await parsed(route)).status,503);
  await assert.rejects(service.eraseOnce({signal:new AbortController().signal}));assert.equal(sqlCalls.length,0);assert.equal(auths,0);mark('default closed six-route service and worker perform zero DB/Auth/Storage');
  enabled=true;
  const deny=await parsed('reconcile');assert.equal(deny.status,200);assert.equal(deny.value.outcome,'UNRESOLVED');assert.ok(releases.includes(true));mark('actual SQL runtime_config=false denies private RPC and destroys transaction; SDK preserves UNRESOLVED');
  admin('UPDATE noura_media_private.runtime_config SET enabled=true;');
  const up=await parsed('upload');assert.equal(up.status,200,JSON.stringify(up));assert.equal(up.value.outcome,'APPLIED');assert.equal(up.value.version,3);assert.equal(objects,1);mark('real pinned decode -> private SQL reservation/fenced upload/ack/readback/publication through HTTP');
  assert.equal(admin(`SELECT state||':'||version FROM noura_progress_private.photos WHERE id='${photo}';`),'ready:3');
  assert.equal((await parsed('reconcile')).value.outcome,'APPLIED');assert.equal(objects,1);mark('upload lookup recovers original photo without another Storage POST');
  const g=await parsed('grant',{body:{protocol:'noura-progress-media-grant-v1',photo_id:photo,expected_version:3,request_nonce:uid(501)}});assert.equal(g.status,200,JSON.stringify(g));
  const readBody={protocol:'noura-progress-media-read-v1',photo_id:photo,expected_version:3,request_nonce:uid(502),grant_id:g.value.grant_id,grant_secret:g.value.grant_secret};
  const r=await service.handle(request('read',{body:readBody}));assert.equal(r.status,200);assert.deepEqual(Buffer.from(await r.arrayBuffer()),Buffer.from(seed.jpeg,'base64'));mark('real private SQL grant + two authorization checks return exact normalized bytes');
  const b=await parsed('grant',{authorization:bearer(seed.other,seed.otherSession),body:{protocol:'noura-progress-media-grant-v1',photo_id:photo,expected_version:3,request_nonce:uid(503)}});assert.notEqual(b.status,200);mark('SQL ownership rejects B requesting A photo despite synthetically eligible Auth');
  const anon=await parsed('grant',{authorization:bearer(seed.owner,seed.session,{is_anonymous:true}),body:{protocol:'noura-progress-media-grant-v1',photo_id:photo,expected_version:3,request_nonce:uid(504)}});assert.notEqual(anon.status,200);mark('anonymous actor rejected before private grant SQL');
  admin(`UPDATE auth.sessions SET not_after=now()-interval '1 second' WHERE id='${seed.session}';`);
  const expired=await service.handle(request('read',{body:{...readBody,request_nonce:uid(505)}}));assert.notEqual(expired.status,200);await expired.body?.cancel();mark('live SQL session expiry rejects otherwise Auth-accepted read');
  admin(`UPDATE auth.sessions SET not_after=NULL WHERE id='${seed.session}';`);
  const noJob=await parsed('delete-status');assert.equal(noJob.status,200);assert.equal(noJob.value.outcome,'UNRESOLVED');assert.equal(noJob.value.absence_verified,false);assert.equal(deletes,0);mark('actual SQL NULL through bridge and HTTP is unresolved, never absence or delete replay');
  const del=await parsed('delete');assert.equal(del.value.outcome,'DELETE_PENDING',JSON.stringify(del));assert.equal(deletes,0);mark('HTTP confirmed deletion creates tombstone only, no public physical erasure');
  const stale=await service.handle(request('read',{body:{...readBody,request_nonce:uid(506)}}));assert.notEqual(stale.status,200);await stale.body?.cancel();mark('tombstone revokes previously issued grant');
  assert.equal((await parsed('delete-status')).value.outcome,'DELETE_PENDING');mark('actor status recovers durable original command without another confirmed mutation');
  const deniedWorker=await service.handle(new Request(origin+'/functions/v1/progress-media/erase-once',{method:'POST'}));assert.equal(deniedWorker.status,404);await deniedWorker.body?.cancel();assert.equal(deletes,0);mark('worker has no client HTTP route');
  loseDelete=true;const done=await service.eraseOnce({ownerId:seed.owner,photoId:photo,commandId:command,signal:new AbortController().signal});assert.equal(done.outcome,'DELETED');assert.equal(deletes,1);assert.equal(stored.size,0);assert.ok(providerProofs>=3);mark('server-only worker settles lost DELETE by exact NoSuchKey witness, no replay (RAM provider proof only)');
  const recovered=await parsed('delete-status');assert.equal(recovered.value.outcome,'DELETED');assert.equal(recovered.value.absence_verified,true);assert.equal(recovered.value.version,5);mark('SDK HTTP deletion status exposes verified completion from actual SQL');
  assert.equal((await service.reconcileErasure({ownerId:seed.owner,photoId:photo,commandId:command,signal:new AbortController().signal})).outcome,'DELETED');assert.equal(deletes,1);mark('worker reconcile of completed job never resends DELETE');
  assert.equal(admin(`SELECT retain_until>=absence_verified_at+interval '30 days' FROM noura_media_private.photo_erasure_jobs WHERE photo_id='${photo}';`),'t');mark('real SQL retention lower bound begins at verified absence');
  const unsettledPhoto=uid(104),unsettledCommand=uid(302);loseUploadAck=true;
  const unknownUpload=await parsed('upload',{photoId:unsettledPhoto});assert.equal(unknownUpload.value.outcome,'UNRESOLVED');assert.equal(objects,2);mark('lost Storage upload ACK retains original processing intent, no automatic POST retry');
  const pendingGrant=await parsed('grant',{body:{protocol:'noura-progress-media-grant-v1',photo_id:unsettledPhoto,expected_version:2,request_nonce:uid(507)}});assert.notEqual(pendingGrant.status,200);mark('processing photo cannot receive a read grant');
  const reconcileUpload=await parsed('reconcile',{photoId:unsettledPhoto});assert.equal(reconcileUpload.value.outcome,'APPLIED');assert.equal(objects,2);mark('readback reconciliation may publish original photo without resending upload or acknowledging unknown writer');
  assert.equal(admin(`SELECT acknowledged_at IS NULL FROM noura_media_private.photo_writer_fences WHERE photo_id='${unsettledPhoto}';`),'t');
  const pendingDelete=await parsed('delete',{photoId:unsettledPhoto,commandId:unsettledCommand});assert.equal(pendingDelete.value.outcome,'DELETE_PENDING');
  const blocked=await service.eraseOnce({ownerId:seed.owner,photoId:unsettledPhoto,commandId:unsettledCommand,signal:new AbortController().signal});assert.equal(blocked.outcome,'DELETE_PENDING');assert.equal(blocked.reason,'WRITER_UNSETTLED');assert.equal(deletes,1);mark('unsettled writer blocks physical deletion despite published photo, with no guessed settlement');
  const stillPending=await parsed('delete-status',{photoId:unsettledPhoto,commandId:unsettledCommand});assert.equal(stillPending.value.outcome,'DELETE_PENDING');assert.equal(stillPending.value.absence_verified,false);assert.equal(objects,2);mark('unknown writer status remains pending with original photo/command identity');
  assert.equal(admissions,released);assert.equal(workerAdmits,workerReleases);mark('host and worker release every shared-admission permit');
  enabled=false;const before=sqlCalls.length;assert.equal((await parsed('grant')).status,503);assert.equal(sqlCalls.length,before);mark('service gate closure blocks new SQL/Auth/Storage work');
  console.log(JSON.stringify({status:'PASS',checks,hosted_calls:0,fixture:'real loopback PG + pinned codec + synthetic Auth + RAM Storage, not real JWT/provider/Android'}));
} finally { for(const child of clients) child.kill(); }
