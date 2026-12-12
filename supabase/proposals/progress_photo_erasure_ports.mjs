// Offline candidate, server-only. No listener, environment/key loading, retry,
// provisioning, timer-based settlement, app activation or deployment entrypoint.
import {randomUUID} from 'node:crypto';
import {boundedBody} from './progress_media_server_adapters_v01.mjs';
import {createProgressPhotoJobPorts,createProgressMediaArtifactPorts} from './progress_media_artifact_ports.mjs';

const origin='https://wuhxwgbhioooibquvbrt.supabase.co',bucket='progress-private';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const need=ok=>{if(!ok)throw new Error('PRIVATE_PHOTO_ERASURE_UNCONFIRMED');};
const active=signal=>need(signal instanceof AbortSignal&&!signal.aborted);
const version=v=>Number.isSafeInteger(v)&&v>0&&v<=2147483647;
const target=a=>{need(uuid.test(a?.ownerId)&&uuid.test(a.photoId)&&uuid.test(a.commandId));return {p_owner:a.ownerId,p_photo:a.photoId,p_command:a.commandId};};
async function discard(r){try{await r?.body?.cancel();}catch(_){/* Never retain provider text. */}}
const shape=(v,keys)=>v&&Object.keys(v).sort().join(',')===keys;
function principal(p){
 need(p?.kind==='VERIFIED_NOURA_PRINCIPAL_V1'&&uuid.test(p.ownerId)&&uuid.test(p.sessionId)&&
 p.signatureVerified===true&&p.expiryVerified===true&&p.userEligible===true&&p.anonymous===false&&
 p.issuer===origin+'/auth/v1'&&p.audience==='authenticated'&&Number.isSafeInteger(p.jwtExpiresAt)&&p.jwtExpiresAt>0);
 return {p_owner:p.ownerId,p_session:p.sessionId,p_exp:p.jwtExpiresAt};
}
// Flat bounded wire protocols: no duplicate (including escaped) keys, nested
// values, trailing payload, nonfinite/unsafe numbers, or silent field merging.
function flat(bytes){
 const text=new TextDecoder('utf-8',{fatal:true}).decode(bytes);let at=0;const out=Object.create(null);
 const ws=()=>{while(/[ \r\n\t]/.test(text[at]??'!'))at++;};
 const token=()=>{ws();const re=/"(?:[^"\\\u0000-\u001f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"|-?(?:0|[1-9][0-9]*)|true|false|null/y;re.lastIndex=at;const m=re.exec(text);need(m);at=re.lastIndex;const v=JSON.parse(m[0]);need(typeof v!=='number'||Number.isSafeInteger(v));return v;};
 ws();if(text.slice(at).trim()==='null')return null;need(text[at++]==='{');ws();
 if(text[at]!=='}')while(true){const key=token();need(typeof key==='string'&&!Object.hasOwn(out,key));ws();need(text[at++]===':');out[key]=token();ws();if(text[at]!==',')break;at++;}
 need(text[at++]==='}');ws();need(at===text.length);return out;
}
function transport({fetch,serverKey}){
 need(typeof fetch==='function'&&typeof serverKey==='string'&&serverKey.length<=8192&&/^sb_secret_[A-Za-z0-9_-]+$/.test(serverKey));
 const send=(path,options,signal)=>{active(signal);return fetch(origin+path,{...options,headers:{apikey:serverKey,'cache-control':'no-store','accept-encoding':'identity',...options.headers},signal,redirect:'manual',credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'});};
 const clean=r=>r&&!r.redirected&&!r.headers.has('location')&&!r.headers.has('set-cookie')&&(!r.headers.has('content-encoding')||r.headers.get('content-encoding')==='identity');
 async function rpc(name,fields,signal){let r,b;try{
  r=await send('/rest/v1/rpc/'+name,{method:'POST',headers:{'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api'},body:JSON.stringify(fields)},signal);
  active(signal);need(clean(r)&&r.status===200&&r.headers.get('content-type')?.split(';')[0]==='application/json');
  b=await boundedBody(r,4096,signal);active(signal);const text=new TextDecoder().decode(b).trim();
  return text==='true'?true:text==='false'?false:flat(b);
 }finally{b?.fill(0);await discard(r);}}
 return {rpc,send,clean};
}
async function bounded(signal,work){
 active(signal);const abort=new AbortController(),stop=()=>abort.abort();signal.addEventListener('abort',stop,{once:true});if(signal.aborted)stop();
 let listener;const cancel=new Promise((_,reject)=>{listener=()=>reject(new Error('PRIVATE_PHOTO_ERASURE_UNCONFIRMED'));abort.signal.addEventListener('abort',listener,{once:true});if(abort.signal.aborted)listener();});
 const timer=setTimeout(stop,15000);
 try{return await Promise.race([Promise.resolve().then(()=>work(abort.signal)),cancel]);}
 catch(_){throw new Error('PRIVATE_PHOTO_ERASURE_UNCONFIRMED');}
 finally{clearTimeout(timer);signal.removeEventListener('abort',stop);abort.signal.removeEventListener('abort',listener);stop();}
}

// Additive integration point for the EXISTING upload core's portsFor callback.
// Old SQL/ports stay byte-identical. Only this composition uses fenced claims.
export function createProgressFencedPhotoPorts({fetch,serverKey,principal:p,monotonicNow}){
 const actor=principal(p),wire=transport({fetch,serverKey}),claims=new Map();
 const jobs=createProgressPhotoJobPorts({serverKey,principal:p,fetch:(url,options)=>{
  const old=origin+'/rest/v1/rpc/claim_progress_photo_upload';
  return fetch(url===old?old+'_fenced':url,options);
 }});
 const artifacts=createProgressMediaArtifactPorts({fetch,serverKey,monotonicNow,claimUpload:async args=>{
  const c=await jobs.claimUpload(args);if(c?.dispatchAllowed===true)claims.set(c.photoId,c);return c;
 }});
 async function createImmutable(args){return bounded(args.signal,async signal=>{
  const result=await artifacts.createImmutable({...args,signal});const claim=claims.get(args.photoId);
  need(result?.outcome==='UPLOAD_ACKNOWLEDGED_NOT_PUBLISHED'&&claim?.ownerId===actor.p_owner);
  // Only AFTER Storage completed 2xx. Unknown replies/cancellation never settle.
  need(await wire.rpc('acknowledge_progress_photo_writer',{p_owner:actor.p_owner,p_photo:args.photoId,p_intent:claim.intentId},signal)===true);
  claims.delete(args.photoId);return result;
 });}
 async function lookupJob(args){return bounded(args.signal,async signal=>{
  need(uuid.test(args.photoId));const value=await wire.rpc('lookup_progress_photo_upload',{...actor,p_photo:args.photoId},signal);
  if(value===null)return null;
  need(shape(value,'content_sha256,height,intent_version,kind,normalization_version,normalizer_build_sha256,owner_id,photo_id,policy_version,state,stored_bytes,version,width')&&
   value.kind==='NOURA_PHOTO_UPLOAD_LOOKUP_V1'&&value.owner_id===actor.p_owner&&value.photo_id===args.photoId&&
   ['processing','ready'].includes(value.state)&&version(value.intent_version)&&value.intent_version<2147483647&&
   value.version===value.intent_version+(value.state==='ready'?1:0)&&
   value.normalization_version==='noura-jpeg-stripped-v1'&&value.policy_version==='noura-photo-proposal-v01'&&
   /^[0-9a-f]{64}$/.test(value.content_sha256)&&/^[0-9a-f]{64}$/.test(value.normalizer_build_sha256)&&
   Number.isSafeInteger(value.stored_bytes)&&value.stored_bytes>=4&&value.stored_bytes<=5242880&&
   ['width','height'].every(k=>Number.isSafeInteger(value[k])&&value[k]>0&&value[k]<=2048));
  return Object.freeze({...value});
 });}
 return Object.freeze({...jobs,...artifacts,lookupJob,createImmutable});
}

function job(v,t,claim=false){
 need(shape(v,claim?'attempt_id,command_id,dispatch_allowed,overdue,owner_id,photo_id,state,tombstone_version,version,writer_settled':'attempt_id,command_id,overdue,owner_id,photo_id,state,tombstone_version,version,writer_settled'));
 need(v.owner_id===t.p_owner&&v.photo_id===t.p_photo&&v.command_id===t.p_command&&version(v.tombstone_version)&&version(v.version)&&
 ['delete_pending','deleted'].includes(v.state)&&typeof v.writer_settled==='boolean'&&typeof v.overdue==='boolean'&&
 (v.attempt_id===null||uuid.test(v.attempt_id))&&(!claim||typeof v.dispatch_allowed==='boolean'));
 need(v.version===v.tombstone_version+(v.state==='deleted'?1:0)&&
  (v.state!=='deleted'||(v.writer_settled&&uuid.test(v.attempt_id))));return Object.freeze({...v});
}
const pending=reason=>Object.freeze({outcome:'DELETE_PENDING',reason});

export function createProgressPhotoErasurePorts({fetch,serverKey,verifyProviderContract,monotonicNow=()=>performance.now()}){
 const wire=transport({fetch,serverKey});need(typeof verifyProviderContract==='function'&&typeof monotonicNow==='function');
 const witnesses=new WeakMap();
 // MANDATORY trusted server deployment port, never a field from client JSON.
 // It must verify/hold the actual provider contract for this exact target:
 // private STANDARD bucket, NEVER-versioned DISABLED, privileged reads without
 // RLS masking, strong uncached read-after-delete, exclusive fenced writers.
 // There is deliberately NO production default or guessed versioning setting.
 async function authority(t,signal){
  const proof=await verifyProviderContract({origin,bucket,ownerId:t.p_owner,photoId:t.p_photo,signal});active(signal);
  need(shape(proof,'bucket,exclusive_fenced_writers,origin,private,privileged_unmasked_read,read_after_delete,type,versioning')&&
   proof.origin===origin&&proof.bucket===bucket&&proof.private===true&&proof.type==='STANDARD'&&proof.versioning==='DISABLED'&&
   proof.privileged_unmasked_read===true&&proof.read_after_delete==='STRONG_UNCACHED'&&proof.exclusive_fenced_writers===true);
 }
 async function requestConfirmed(args){return bounded(args.signal,async signal=>{
  const a=principal(args.principal);need(a.p_owner===args.ownerId&&args.confirmed===true&&version(args.expectedVersion)&&args.expectedVersion<=2147483645);
  const t=target(args),v=await wire.rpc('request_progress_photo_erasure',{...a,p_photo:t.p_photo,p_expected_version:args.expectedVersion,p_command:t.p_command,p_confirmed:true},signal);
  if(v===null)return null;
  need(shape(v,'command_id,owner_id,photo_id,state,tombstone_version')&&v.owner_id===a.p_owner&&v.photo_id===t.p_photo&&v.command_id===t.p_command&&v.tombstone_version===args.expectedVersion+1&&['delete_pending','deleted'].includes(v.state));
  return Object.freeze({...v});
 });}
 async function lookup(t,signal){const v=await wire.rpc('lookup_progress_photo_erasure',t,signal);return v===null?null:job(v,t);}
 async function absence(t,held,signal){
  const started=monotonicNow();need(Number.isFinite(started));await authority(t,signal);let r,b;
  try{
   r=await wire.send(`/storage/v1/object/authenticated/${bucket}/${t.p_owner}/${t.p_photo}.jpg`,{method:'GET'},signal);active(signal);
   need(wire.clean(r)&&[400,404].includes(r.status)&&r.headers.get('content-type')?.split(';')[0]==='application/json');
   b=await boundedBody(r,4096,signal);const error=flat(b);
   // Keep HTTP status distinct from semantic status. Generic NotFound,
   // NoSuchBucket, permission errors, tombstones/versioning are NOT absence.
   need(error&&Object.keys(error).every(k=>['code','statusCode','message','error'].includes(k))&&error.code==='NoSuchKey'&&
    (error.error===undefined||error.error==='NoSuchKey')&&
    (error.statusCode===undefined?(r.status===404):String(error.statusCode)==='404'));
   await authority(t,signal);const now=monotonicNow();need(Number.isFinite(now)&&now>=started&&now-started<15000);active(signal);
   const witness=Object.freeze({toJSON:()=>({kind:'PrivatePhotoAbsenceWitness',redacted:true})});
   witnesses.set(witness,{t,held,started,used:false});return witness;
  }finally{b?.fill(0);await discard(r);}
 }
 async function completeVerified({witness,signal}){
  const proof=witnesses.get(witness),now=monotonicNow();need(proof&&!proof.used&&Number.isFinite(now)&&now>=proof.started&&now-proof.started<15000);active(signal);proof.used=true;
  await authority(proof.t,signal);const checked=monotonicNow();need(Number.isFinite(checked)&&checked>=proof.started&&checked-proof.started<15000);
  const v=await wire.rpc('complete_progress_photo_erasure',{...proof.t,p_attempt:proof.held.attempt_id,p_witness:randomUUID()},signal);
  active(signal);need(v!==null);const done=job(v,proof.t);need(done.state==='deleted'&&done.attempt_id===proof.held.attempt_id&&done.writer_settled);
  return Object.freeze({outcome:'DELETED',photoId:proof.t.p_photo,version:done.version});
 }
 async function run(args,dispatch){
  try{return await bounded(args.signal,async signal=>{
   const t=target(args);let held;
   if(dispatch){const v=await wire.rpc('claim_progress_photo_erasure',{...t,p_attempt:randomUUID()},signal);held=v===null?null:job(v,t,true);}
   else held=await lookup(t,signal);
   if(!held)return pending('JOB_UNAVAILABLE');
   if(held.state==='deleted')return Object.freeze({outcome:'DELETED',photoId:t.p_photo,version:held.version});
   if(!held.writer_settled)return pending('WRITER_UNSETTLED');
   if(held.attempt_id===null)return pending('NO_DELETE_ATTEMPT');
   if(dispatch&&held.dispatch_allowed){
    await authority(t,signal);let response;
    try{response=await wire.send(`/storage/v1/object/${bucket}/${t.p_owner}/${t.p_photo}.jpg`,{method:'DELETE'},signal);}
    catch(_){active(signal);/* Unknown DELETE is probed, NEVER resent. */}
    finally{await discard(response);}
   }
   const witness=await absence(t,held,signal);return completeVerified({witness,signal});
  });}catch(_){return pending('ABSENCE_UNCONFIRMED');}
 }
 return Object.freeze({requestConfirmed,eraseOnce:args=>run(args,true),reconcile:args=>run(args,false),
  // Backend-only witness API for separately scheduled worker compositions.
  verifyAbsent:args=>bounded(args.signal,async signal=>{const t=target(args),held=await lookup(t,signal);need(held?.state==='delete_pending'&&held.writer_settled&&uuid.test(held.attempt_id));return absence(t,held,signal);}),
  completeVerified:args=>bounded(args.signal,signal=>completeVerified({...args,signal})),
  lookup:args=>bounded(args.signal,signal=>lookup(target(args),signal))});
}
