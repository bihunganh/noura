// Real loopback PG/TLS + synthetic local passwords/certificates. NO DEV/Auth.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {createHash, randomUUID} from 'node:crypto';
import net from 'node:net'; import tls from 'node:tls'; import dns from 'node:dns';
import {createMediaDbTlsConnector} from '../../supabase/media_host/db_tls_connector.mjs';
import {createProgressPrivateRpcFetch} from '../../supabase/proposals/progress_media_private_rpc.mjs';
import {createMediaHostAuthority} from '../../supabase/media_host/authority_ports.mjs';
import {createProgressPhotoService} from '../../supabase/proposals/progress_photo_service.mjs';
import {runPhotoErasureBatch} from '../../supabase/media_host/photo_erasure_batch.mjs';
import {createPhotoHostRuntime} from '../../supabase/media_host/host_runtime.mjs';
const seed=JSON.parse(readFileSync(0,'utf8'));
const host='db.wuhxwgbhioooibquvbrt.supabase.co',gateway='noura_media_gateway_runtime',worker='noura_media_erasure_runtime';
const id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`,sid=n=>`10000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const hash=x=>createHash('sha256').update(x).digest('hex');
const originalLookup=dns.lookup,originalConnect=net.Socket.prototype.connect;
let socketCalls=0;
dns.lookup=(name,options,callback)=>{
  if(typeof options==='function'){callback=options;options={};}
  assert.ok([host,'wrong.pooler.supabase.com','127.0.0.1'].includes(name),'NO_REMOTE_DNS');
  queueMicrotask(()=>options?.all?callback(null,[{address:'127.0.0.1',family:4}]):callback(null,'127.0.0.1',4));
};
net.Socket.prototype.connect=function(...args){
  const value=Array.isArray(args[0])?args[0][0]:args[0];
  const h=typeof value==='object'?value.host:typeof args[1]==='string'?args[1]:'localhost';
  assert.ok([host,'wrong.pooler.supabase.com','127.0.0.1'].includes(h),'NO_REMOTE_SOCKET');socketCalls++;
  return originalConnect.apply(this,args);
};
globalThis.fetch=()=>{throw new Error('NO_HTTP');};
const pg='C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin/psql.exe';
const admin=sql=>execFileSync(pg,['-X','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',String(seed.port),'-U','postgres','-d','postgres'],{input:sql,env:{...process.env,PGPASSWORD:seed.adminPassword,PGCONNECT_TIMEOUT:'5'},windowsHide:true,encoding:'utf8',timeout:10000,stdio:['pipe','pipe','ignore']}).trim();
const config=(role=gateway,patch={})=>({role,password:role===gateway?seed.gatewayPassword:seed.workerPassword,caPem:seed.caPem,caSha256:hash(seed.caPem),isEnabled:()=>true,endpoint:{kind:'NOURA_REVIEWED_DB_ENDPOINT_V1',mode:'direct',project_ref:'wuhxwgbhioooibquvbrt',host,port:seed.port,database:'postgres',user:role},...patch});
const connectors=[],build=(role,patch)=>{const c=createMediaDbTlsConnector(config(role,patch));connectors.push(c);return c;};
const signal=()=>new AbortController().signal,query=async(c,text,values=[])=>{
  const lease=await c.connect({signal:signal()});
  try{const v=await lease.query({text,values});lease.release(false);return v;}
  catch(e){lease.release(true);throw e;}
};
const tx=async(c,role,text,values=[])=>{
  const lease=await c.connect({signal:signal()});
  try{await lease.query({text:'BEGIN',values:[]});await lease.query({text:'SET LOCAL ROLE '+role,values:[]});const v=await lease.query({text,values});await lease.query({text:'COMMIT',values:[]});lease.release(false);return v;}
  catch(e){lease.release(true);throw e;}
};
const checks=[],mark=name=>checks.push({name,status:'PASS'});
try{
  const before=socketCalls,closed=build(gateway,{isEnabled:undefined});
  await assert.rejects(closed.connect({signal:signal()}),{message:'PRIVATE_DB_UNAVAILABLE'});assert.equal(socketCalls,before);mark('default-closed connector performs no socket/Auth/file IO');
  for(const patch of [{connectionString:'postgres://bad'},{ssl:{rejectUnauthorized:false}},{role:'postgres'},{caSha256:'0'.repeat(64)}])assert.throws(()=>createMediaDbTlsConnector(config(gateway,patch)),{message:'PRIVATE_DB_UNAVAILABLE'});
  process.env.PGOPTIONS='-c role=postgres';assert.throws(()=>createMediaDbTlsConnector(config()),{message:'PRIVATE_DB_UNAVAILABLE'});delete process.env.PGOPTIONS;mark('reject admin/URI/SSL overrides/ambient PG settings before connection');
  const g=build(gateway),w=build(worker);
  const proof=await query(g,'SELECT session_user, ssl FROM pg_stat_ssl WHERE pid=pg_backend_pid()');assert.equal(proof.rows[0].session_user,gateway);assert.equal(proof.rows[0].ssl,true);mark('actual PostgreSQL TLS handshake validates trusted CA and correct hostname');
  await assert.rejects(build(gateway,{caPem:seed.wrongCaPem,caSha256:hash(seed.wrongCaPem)}).connect({signal:signal()}),{message:'PRIVATE_DB_UNAVAILABLE'});mark('untrusted valid CA rejected before application SQL');
  const wrong={...config().endpoint,host:'wrong.pooler.supabase.com',mode:'session',user:gateway+'.wuhxwgbhioooibquvbrt'};
  await assert.rejects(build(gateway,{endpoint:wrong}).connect({signal:signal()}),{message:'PRIVATE_DB_UNAVAILABLE'});mark('hostname mismatch rejected despite trusted issuer');
  const denied=await g.connect({signal:signal()});await denied.query({text:'BEGIN',values:[]});await denied.query({text:'SET LOCAL ROLE '+gateway,values:[]});
  await assert.rejects(denied.query({text:'SELECT noura_media_api.lookup_progress_photo_upload($1,$2,$3,$4)',values:[id(1),sid(1),4102444800,id(99)]}),{message:'PRIVATE_DB_UNAVAILABLE'});denied.release(true);mark('backend gate false denies real dedicated-role function call');
  admin('UPDATE noura_media_private.runtime_config SET enabled=true;'); // LOCAL fixture only.
  const bundle=readFileSync(new URL('../../supabase/proposals/progress_media_dev_d2_bundle.sql',import.meta.url),'utf8');
  const apiNames=JSON.parse(readFileSync(new URL('../../docs/m3/PROGRESS_M3_PHOTO_HOST_REVIEW_PACKAGE_20261210.json',import.meta.url),'utf8')).API_role_matrix_proposed;
  const fnArgs=name=>bundle.match(new RegExp('CREATE FUNCTION noura_media_api\\.'+name+'\\(([\\s\\S]*?)\\)\\s*RETURNS'))[1].split(',').map(x=>x.trim().split(/\s+/));
  const fnQuery=name=>{const args=fnArgs(name);return {text:'SELECT noura_media_api.'+name+'('+args.map(([,type],i)=>'$'+(i+1)+'::'+type).join(',')+') AS result',values:args.map(([key,type])=>type==='uuid'?id(999):type==='boolean'?true:type==='date'?'2026-12-10':type==='text'?(key==='p_policy'?'noura-photo-proposal-v01':key==='p_timezone'?'UTC':'a'.repeat(64)):key==='p_exp'||key==='p_jwt_exp'?4102444800:1)};};
  for(const name of apiNames.gateway_existing_functions){const q=fnQuery(name);await tx(g,gateway,q.text,q.values);await assert.rejects(tx(w,worker,q.text,q.values),{message:'PRIVATE_DB_UNAVAILABLE'});}
  mark('gateway exact10 existing APIs execute; worker denied all10 including mint and upload');
  for(const name of apiNames.worker_existing_functions){const q=fnQuery(name);await tx(w,worker,q.text,q.values);await assert.rejects(tx(g,gateway,q.text,q.values),{message:'PRIVATE_DB_UNAVAILABLE'});}
  mark('worker exact3 existing APIs execute; gateway denied all3 including physical completion');
  for(const role of [gateway,worker]){
    const c=role===gateway?g:w;
    for(const bad of ['service_role','postgres'])await assert.rejects(query(c,'SET ROLE '+bad),{message:'PRIVATE_DB_UNAVAILABLE'});
    await assert.rejects(query(c,'SELECT * FROM noura_media_private.photo_erasure_jobs'),{message:'PRIVATE_DB_UNAVAILABLE'});
    await assert.rejects(query(c,'SELECT * FROM auth.sessions'),{message:'PRIVATE_DB_UNAVAILABLE'});
  }mark('neither role can SET ROLE admin/service_role or read media/auth tables');
  const admit=(c,role,owner,norm=false,workerJob=null,lease=randomUUID())=>tx(c,role,'SELECT noura_media_api.admit_progress_media_host($1,$2,$3,$4,$5,$6,$7,$8) AS result',[lease,id(owner),workerJob?null:sid(owner),workerJob?null:4102444800,workerJob?.photo??null,workerJob?.command??null,!!workerJob,norm]);
  const release=async(c,role,lease)=>tx(c,role,'SELECT noura_media_api.release_progress_media_host($1) AS result',[lease]);
  const g2=build(gateway),a1=(await admit(g,gateway,1)).rows[0].result,a2=(await admit(g2,gateway,1)).rows[0].result;assert.ok(a1&&a2);assert.equal((await admit(g,gateway,1)).rows[0].result,null);mark('owner cap2 enforced across independent connector/pool instances');
  const b1=(await admit(g,gateway,2)).rows[0].result,c1=(await admit(g2,gateway,3)).rows[0].result;assert.ok(b1&&c1);assert.equal((await admit(g,gateway,4)).rows[0].result,null);mark('global cap4 shared atomically across instances');
  for(const a of [a1,a2,b1,c1])await release(g,gateway,a.lease_id);
  const n1=(await admit(g,gateway,1,true)).rows[0].result;assert.ok(n1);assert.equal((await admit(g2,gateway,2,true)).rows[0].result,null);await release(g,gateway,n1.lease_id);mark('one decoder slot shared across instances, independent of owner count');
  for(let i=0;i<12;i++){const a=(await admit(g,gateway,5)).rows[0].result;assert.ok(a);await release(g,gateway,a.lease_id);}assert.equal((await admit(g2,gateway,5)).rows[0].result,null);mark('rate12/min shared after permit releases, not per process or operation label');
  const x=(await admit(g,gateway,2)).rows[0].result;assert.equal((await release(w,worker,x.lease_id)).rows[0].result,false);admin('UPDATE noura_media_private.runtime_config SET enabled=false;');assert.equal((await release(g,gateway,x.lease_id)).rows[0].result,true);mark('cleanup works after runtime closure; other role cannot release gateway lease');admin('UPDATE noura_media_private.runtime_config SET enabled=true;');
  // Source jobs are existing DB erasure metadata, not owner IDs from HTTP.
  admin(`INSERT INTO noura_progress_private.photos(id,owner_id,photo_date,timezone_snapshot,object_key,state,version) VALUES('${id(101)}','${id(6)}','2026-12-10','UTC','${id(6)}/${id(101)}.jpg','delete_pending',2),('${id(102)}','${id(6)}','2026-12-10','UTC','${id(6)}/${id(102)}.jpg','delete_pending',2);
  INSERT INTO noura_media_private.photo_erasure_jobs(photo_id,owner_id,command_id,requested_version,tombstone_version,requested_at) VALUES('${id(101)}','${id(6)}','${id(201)}',1,2,'2026-12-10T00:00:00.123456Z'),('${id(102)}','${id(6)}','${id(202)}',1,2,'2026-12-10T00:00:00.123457Z');`);
  const ga=createMediaHostAuthority({connector:g,role:gateway,isEnabled:()=>true}),wa=createMediaHostAuthority({connector:w,role:worker,isEnabled:()=>true});
  const jobs=await wa.listJobs({limit:1,signal:signal()});assert.equal(jobs.length,1);assert.equal(jobs[0].ownerId,id(6));assert.equal(jobs[0].photoId,id(101));assert.match(jobs[0].requestedAt,/123456/);
  const next=await wa.listJobs({limit:1,after:{photoId:jobs[0].photoId,requestedAt:jobs[0].requestedAt},signal:signal()});assert.equal(next[0].photoId,id(102));
  await assert.rejects(ga.listJobs({signal:signal()}));mark('real DB source binds job owner/command and keyset retains PostgreSQL microseconds; gateway scan denied');
  assert.equal(await wa.admitWorker({ownerId:id(1),photoId:id(101),commandId:id(201),operation:'photo-erasure-worker',signal:signal()}),null);
  assert.equal(await wa.admitWorker({ownerId:id(6),photoId:id(101),commandId:id(202),operation:'photo-erasure-worker',signal:signal()}),null);
  const permit=await wa.admitWorker({...jobs[0],operation:'photo-erasure-worker',signal:signal()});assert.equal(typeof permit,'function');
  const principal={kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:id(6),sessionId:sid(6),jwtExpiresAt:4102444800,signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
  const gp=await ga.admit({principal,operation:'media-read',signal:signal()});assert.equal(typeof gp,'function');assert.equal(await ga.admit({principal,operation:'media-grant',signal:signal()}),null);
  await permit();await gp();mark('worker and gateway share same owner cap; forged owner/command cannot obtain worker permit');
  const workerService=createProgressPhotoService({fetch:()=>{throw Error('NO_AUTH_STORAGE_HTTP');},connect:w.connect,publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',normalize:()=>assert.fail(),approvedBuildSha256:'a'.repeat(64),admit:()=>assert.fail(),admitWorker:wa.admitWorker,verifyProviderContract:()=>assert.fail(),databaseRole:worker,isEnabled:()=>true});
  const batch=await runPhotoErasureBatch({authority:wa,service:workerService,signal:signal(),maxJobs:2,maxPages:1,isEnabled:()=>true});
  assert.equal(batch.attempted,2);assert.ok(batch.results.every(x=>x.outcome==='DELETE_PENDING'&&x.reason==='WRITER_UNSETTLED'),JSON.stringify(batch));
  assert.equal(admin('SELECT count(*) FROM noura_media_private.photo_erasure_jobs WHERE attempt_id IS NOT NULL;'),'0');
  await Promise.all([ga.close(),wa.close()]);mark('finite batch composes real DB jobs/private worker RPC; unsettled writer stays pending with no Storage DELETE or new intent');
  for(const name of ['claim_photo_upload','publish_artifact'])assert.equal(admin(`SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='noura_media_private' AND p.proname='${name}' AND has_function_privilege('${gateway}',p.oid,'EXECUTE');`),'0');
  assert.equal(admin(`SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='noura_media_private' AND has_function_privilege('${gateway}',p.oid,'EXECUTE');`),'6');mark('gateway private helper EXECUTE exact6, no unfenced claim or legacy publish');
  const dbConfig=role=>{const c=config(role);return {endpoint:c.endpoint,caPem:c.caPem,caSha256:c.caSha256,password:c.password};};let io=0;
  const runtime=createPhotoHostRuntime({gatewayDb:dbConfig(gateway),workerDb:dbConfig(worker),fetch:()=>{io++;assert.fail();},publicKey:'sb_publishable_SYNTHETIC',serverKey:'sb_secret_SYNTHETIC',normalize:()=>assert.fail(),approvedBuildSha256:'a'.repeat(64),verifyProviderContract:()=>assert.fail()});
  await assert.rejects(runtime.runBatch({signal:signal()}));await runtime.close();assert.equal(io,0);mark('composed runtime stays closed without sockets/Auth/worker scheduling and has no worker HTTP handle');
  const q=fnQuery('lookup_progress_photo_upload'),states=[];let commits=0;
  const wire=createProgressPrivateRpcFetch({serverKey:'sb_secret_SYNTHETIC',databaseRole:gateway,isEnabled:()=>true,fetch:()=>{throw new Error('NO_HTTP');},connect:async args=>{
    const lease=await g.connect(args);return {query:async args=>{const value=await lease.query(args);if(args.text==='COMMIT'){commits++;throw new Error('SYNTHETIC_LOST_COMMIT_ACK');}return value;},release:destroy=>{states.push(destroy);lease.release(destroy);}};
  }});
  await assert.rejects(wire('https://wuhxwgbhioooibquvbrt.supabase.co/rest/v1/rpc/lookup_progress_photo_upload',{method:'POST',headers:{apikey:'sb_secret_SYNTHETIC','content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api'},body:JSON.stringify({p_owner:id(1),p_session:sid(1),p_exp:4102444800,p_photo:id(99)}),signal:signal(),redirect:'manual',credentials:'omit',cache:'no-store'}),{message:'PRIVATE_MEDIA_UNAVAILABLE'});assert.equal(commits,1);assert.deepEqual(states,[true]);mark('injected loss after real COMMIT is unknown, destroys lease and never retries');
  const slow=await g.connect({signal:signal()}),sleep=slow.query({text:'SELECT pg_sleep(2)',values:[]});slow.release(false);await assert.rejects(sleep,{message:'PRIVATE_DB_UNAVAILABLE'});mark('release(false) during an unsettled query destroys instead of reusing connection');
  // Actual TLS failures on local SSLRequest servers, not mocked validation.
  async function tlsFailure(kind){
    const sockets=new Set();const server=net.createServer(socket=>{
      sockets.add(socket);socket.on('close',()=>sockets.delete(socket));socket.on('error',()=>{});
      socket.once('data',data=>{assert.equal(data.readInt32BE(4),80877103);if(kind==='plain'){socket.end('N');return;}if(kind==='stall')return;
        socket.write('S');const secure=new tls.TLSSocket(socket,{isServer:true,secureContext:tls.createSecureContext({cert:readFileSync(seed.expiredCert),key:readFileSync(seed.expiredKey)})});secure.on('error',()=>{});
      });
    });await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
    const c=build(gateway,{endpoint:{...config().endpoint,port:server.address().port}});
    try{await assert.rejects(c.connect({signal:signal()}),{message:'PRIVATE_DB_UNAVAILABLE'});}finally{await c.close();for(const socket of sockets)socket.destroy();await new Promise(resolve=>server.close(resolve));}
  }
  await tlsFailure('expired');mark('expired leaf certificate rejected by actual TLS handshake');
  await tlsFailure('plain');mark('plaintext PostgreSQL listener rejected, no sslmode downgrade');
  await tlsFailure('stall');mark('unresponsive TLS negotiation bounded by actual3s connection timeout');
  assert.ok(!JSON.stringify(g).includes(seed.gatewayPassword));await g.close();await assert.rejects(g.connect({signal:signal()}));mark('closed connector cannot connect and serializes redacted');
  console.log(JSON.stringify({status:'PASS',checks,remote_calls:0}));
}finally{
  await Promise.allSettled(connectors.map(c=>c.close()));dns.lookup=originalLookup;net.Socket.prototype.connect=originalConnect;
}
