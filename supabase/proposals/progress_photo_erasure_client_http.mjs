// OFFLINE CANDIDATE ONLY. No listener, environment/key load, worker dispatch,
// Auth calls at construction, SQL apply or runtime activation.
import {boundedBody} from './progress_media_server_adapters_v01.mjs';
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',protocol='noura-progress-photo-delete-v1';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const version=n=>Number.isSafeInteger(n)&&n>0&&n<=2147483645;
const need=ok=>{if(!ok)throw new Error('PRIVATE_PHOTO_DELETE_UNAVAILABLE');};
const active=s=>need(s instanceof AbortSignal&&!s.aborted);
const shape=(v,keys)=>v&&Object.keys(v).sort().join(',')===keys;
function who(p){
 need(p?.kind==='VERIFIED_NOURA_PRINCIPAL_V1'&&uuid.test(p.ownerId)&&uuid.test(p.sessionId)&&
 p.issuer===origin+'/auth/v1'&&p.audience==='authenticated'&&p.signatureVerified===true&&
 p.expiryVerified===true&&p.userEligible===true&&p.anonymous===false&&Number.isSafeInteger(p.jwtExpiresAt)&&p.jwtExpiresAt>0);
 return Object.freeze({...p});
}
function flat(bytes){
 const text=new TextDecoder('utf-8',{fatal:true}).decode(bytes);let at=0;const out=Object.create(null);
 const ws=()=>{while(/[ \r\n\t]/.test(text[at]??'!'))at++;};ws();if(text.slice(at).trim()==='null')return null;
 need(text[at++]==='{');ws();const pair=/"([a-z_]+)"\s*:\s*("[^"\\\x00-\x1f]*"|[1-9][0-9]*|true|false)/y;
 if(text[at]!=='}')while(true){pair.lastIndex=at;const m=pair.exec(text);need(m&&!Object.hasOwn(out,m[1]));out[m[1]]=JSON.parse(m[2]);at=pair.lastIndex;ws();if(text[at]!==',')break;at++;ws();need(text[at]!=='}');}
 need(text[at++]==='}');ws();need(at===text.length);return out;
}
const unresolved=t=>Object.freeze({...t,outcome:'UNRESOLVED',absenceVerified:false});

/// Service-only narrow composition. Actor MUST come from the existing trusted
/// verifier, not decoded claims/client fields. SQL separately verifies it live.
export function createProgressPhotoErasureClientPorts({fetch,serverKey,principal}){
 const p=who(principal);need(typeof fetch==='function'&&typeof serverKey==='string'&&serverKey.length<=8192&&/^sb_secret_[A-Za-z0-9_-]+$/.test(serverKey));
 const actor={p_owner:p.ownerId,p_session:p.sessionId,p_exp:p.jwtExpiresAt};
 const target=a=>{need(uuid.test(a.photoId)&&uuid.test(a.commandId)&&version(a.expectedVersion));return {photoId:a.photoId,commandId:a.commandId,expectedVersion:a.expectedVersion};};
 async function rpc(name,t,signal,extra={}){active(signal);let response,bytes;
  try{
   response=await fetch(origin+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:serverKey,'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api','cache-control':'no-store','accept-encoding':'identity'},body:JSON.stringify({...actor,p_photo:t.photoId,p_expected_version:t.expectedVersion,p_command:t.commandId,...extra}),signal,redirect:'manual',credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'});
   active(signal);need(response.status===200&&!response.redirected&&!response.headers.has('location')&&!response.headers.has('set-cookie')&&
    (!response.headers.has('content-encoding')||response.headers.get('content-encoding')==='identity')&&response.headers.get('content-type')?.split(';')[0]==='application/json');
   bytes=await boundedBody(response,4096,signal);active(signal);return flat(bytes);
  }catch(_){throw new Error('PRIVATE_PHOTO_DELETE_UNAVAILABLE');}
  finally{bytes?.fill(0);try{await response?.body?.cancel();}catch(_){/* No raw response retained. */}}
 }
 async function lookupConfirmed(args){
  const t=target(args),v=await rpc('lookup_progress_photo_erasure_for_actor',t,args.signal);
  if(v===null)return unresolved(t);
  need(shape(v,'absence_verified,command_id,expected_version,kind,owner_id,photo_id,state,version')&&
   v.kind==='NOURA_PHOTO_ERASURE_LOOKUP_V1'&&v.owner_id===p.ownerId&&v.photo_id===t.photoId&&v.command_id===t.commandId&&v.expected_version===t.expectedVersion&&
   (v.state==='deleted'?v.absence_verified===true&&v.version===t.expectedVersion+2:v.state==='delete_pending'&&v.absence_verified===false&&v.version===t.expectedVersion+1));
  return Object.freeze({...t,outcome:v.state==='deleted'?'DELETED':'DELETE_PENDING',version:v.version,absenceVerified:v.absence_verified});
 }
 async function requestConfirmed(args){
  need(args.userConfirmed===true);const t=target(args),v=await rpc('request_progress_photo_erasure',t,args.signal,{p_confirmed:true});
  if(v!==null)need(shape(v,'command_id,owner_id,photo_id,state,tombstone_version')&&v.owner_id===p.ownerId&&v.photo_id===t.photoId&&v.command_id===t.commandId&&v.tombstone_version===t.expectedVersion+1&&['delete_pending','deleted'].includes(v.state));
  // Even an ACK is not physical absence. Only the separately authorized lookup
  // may supply completed proof; unknown request replies throw, never replay.
  return lookupConfirmed({...t,signal:args.signal});
 }
 return Object.freeze({requestConfirmed,lookupConfirmed});
}

const headers={'content-type':'application/json','cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0',vary:'Authorization','x-content-type-options':'nosniff'};
function release(value){try{const f=value?.();if(f?.catch)void f.catch(()=>{});}catch(_){/* Sanitized cleanup. */}}

// Public CANDIDATE Request adapter. No Storage worker methods are reachable.
// admit is mandatory trusted host concurrency/rate policy. There is no default.
export function createProgressPhotoDeleteRequestHandler({verifyPrincipal,admit,portsFor}){
 need([verifyPrincipal,admit,portsFor].every(f=>typeof f==='function'));
 return async request=>{
  const abort=new AbortController(),stop=()=>abort.abort();let permit,raw;
  request.signal.addEventListener('abort',stop,{once:true});if(request.signal.aborted)stop();const timer=setTimeout(stop,15000);
  async function call(fn,args,cleanup=()=>{}){
   active(abort.signal);let listener,cleaned=false;
   const clean=v=>{if(!cleaned){cleaned=true;cleanup(v);}};
   const cancelled=new Promise((_,reject)=>{listener=()=>reject(new Error('PRIVATE_PHOTO_DELETE_UNAVAILABLE'));abort.signal.addEventListener('abort',listener,{once:true});if(abort.signal.aborted)listener();});
   const work=Promise.resolve().then(()=>{active(abort.signal);return fn({...args,signal:abort.signal});});void work.then(v=>{if(abort.signal.aborted)clean(v);},()=>{});
   try{const v=await Promise.race([work,cancelled]);if(abort.signal.aborted){clean(v);throw new Error('PRIVATE_PHOTO_DELETE_UNAVAILABLE');}return v;}
   finally{abort.signal.removeEventListener('abort',listener);}
  }
  try{
   const u=new URL(request.url),lookup=u.pathname==='/functions/v1/progress-media/delete-status';
   need(u.origin===origin&&(lookup||u.pathname==='/functions/v1/progress-media/delete')&&!u.search&&!u.hash&&!u.username&&!u.password&&request.method==='POST');
   const h=request.headers,allowed=new Set(['x-noura-photo-protocol','x-noura-photo-id','x-noura-photo-version','x-noura-command-id','x-noura-request-id','x-noura-user-confirmed']);
   for(const key of h.keys())if(key.startsWith('x-noura-'))need(allowed.has(key));
   const photoId=h.get('x-noura-photo-id'),commandId=h.get('x-noura-command-id'),nonce=h.get('x-noura-request-id'),v=h.get('x-noura-photo-version'),authorization=h.get('authorization');
   need(h.get('content-type')==='application/octet-stream'&&(!h.has('content-encoding')||h.get('content-encoding')==='identity')&&(!h.has('content-length')||h.get('content-length')==='0'));
   need(h.get('x-noura-photo-protocol')===protocol&&h.get('x-noura-user-confirmed')==='true'&&uuid.test(photoId)&&uuid.test(commandId)&&uuid.test(nonce)&&typeof v==='string'&&/^[1-9][0-9]*$/.test(v)&&version(Number(v)));
   need(typeof authorization==='string'&&authorization.length<=16384&&/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization));
   const principal=who(await call(verifyPrincipal,{authorization}));permit=await call(admit,{principal},release);need(typeof permit==='function');
   raw=request.body?await call(({signal})=>boundedBody(request,1,signal),{},v=>v?.fill(0)):new Uint8Array(0);need(raw.length===0);
   const ports=portsFor(principal);need(typeof ports?.requestConfirmed==='function'&&typeof ports?.lookupConfirmed==='function');
   const t={photoId,commandId,expectedVersion:Number(v)},result=await call(lookup?ports.lookupConfirmed:ports.requestConfirmed,{...t,userConfirmed:true});
   need(result?.photoId===photoId&&result.commandId===commandId&&result.expectedVersion===t.expectedVersion&&
    (result.outcome==='DELETED'?result.absenceVerified===true&&result.version===t.expectedVersion+2:
      result.outcome==='DELETE_PENDING'?result.absenceVerified===false&&result.version===t.expectedVersion+1:result.outcome==='UNRESOLVED'&&result.absenceVerified===false&&result.version===undefined));
   const again=who(await call(verifyPrincipal,{authorization}));need(again.ownerId===principal.ownerId&&again.sessionId===principal.sessionId&&again.jwtExpiresAt===principal.jwtExpiresAt);
   return new Response(JSON.stringify({protocol,owner_id:principal.ownerId,photo_id:photoId,command_id:commandId,expected_version:t.expectedVersion,request_id:nonce,outcome:result.outcome,absence_verified:result.absenceVerified,...(result.version===undefined?{}:{version:result.version})}),{headers});
  }catch(_){return new Response('{"error":"private_photo_delete_unavailable"}',{status:503,headers});}
  finally{clearTimeout(timer);request.signal.removeEventListener('abort',stop);stop();raw?.fill(0);release(permit);try{void request.body?.cancel().catch(()=>{});}catch(_){/* Reader owns it. */}}
 };
}
