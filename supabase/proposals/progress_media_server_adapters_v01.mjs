// OFFLINE-BUILT ADAPTERS. No listener, environment key load, deployment or calls
// at import/construction. An explicit server composition must supply fetch+keys.
import {createPrivateMediaReadCore,normalizedPhotoVersion} from './progress_media_read_core_v01.mjs';
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const fail=()=>{throw new Error('PRIVATE_MEDIA_UNAVAILABLE');};
const need=ok=>{if(!ok)fail();};

export async function boundedBody(response,limit,signal) {
  need(signal instanceof AbortSignal && !signal.aborted && Number.isSafeInteger(limit) && limit>0);
  const length=response.headers.get('content-length');
  if(length!==null)need(/^(0|[1-9][0-9]*)$/.test(length) && Number(length)<=limit);
  need(response.body && response.body.getReader);
  const reader=response.body.getReader();const chunks=[];let size=0;
  const started=performance.now();
  const stop=()=>{void reader.cancel().catch(()=>{});};
  signal.addEventListener('abort',stop,{once:true});
  try {
    while(true){
      need(!signal.aborted && performance.now()-started<15000);const {done,value}=await reader.read();need(!signal.aborted && performance.now()-started<15000);
      if(done)break;
      need(value instanceof Uint8Array && value.byteLength<=limit-size);
      chunks.push(Uint8Array.from(value));size+=value.byteLength;
    }
    need(length===null || Number(length)===size);
    const out=new Uint8Array(size);let at=0;
    for(const chunk of chunks){out.set(chunk,at);at+=chunk.length;}
    return out;
  } finally {
    signal.removeEventListener('abort',stop);stop();
    for(const chunk of chunks)chunk.fill(0);
    reader.releaseLock();
  }
}

export function createProgressMediaServerPorts({fetch,publicKey,serverKey,bucket,wallNow=()=>Date.now(),monotonicNow}) {
  need(typeof fetch==='function' && typeof wallNow==='function');
  need(typeof publicKey==='string' && /^sb_publishable_[A-Za-z0-9_-]+$/.test(publicKey));
  need(typeof serverKey==='string' && /^sb_secret_[A-Za-z0-9_-]+$/.test(serverKey));
  // Technical bucket/RPC/schema names are proposed; nothing is provisioned here.
  need(bucket==='progress-private');
  async function one(path,options,limit,signal) {
    need(signal instanceof AbortSignal && !signal.aborted);
    const response=await fetch(origin+path,{...options,signal,redirect:'manual',credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'});
    if(signal.aborted || response.status!==200 || response.redirected || response.headers.has('location')) {
      void response.body?.cancel().catch(()=>{});fail();
    }
    need(!response.headers.has('content-encoding') || response.headers.get('content-encoding')==='identity');
    const bytes=await boundedBody(response,limit,signal);
    return bytes;
  }
  async function json(path,options,signal,limit=65536) {
    const bytes=await one(path,options,limit,signal);
    try {return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes));}
    finally {bytes.fill(0);}
  }
  async function verifyPrincipal({authorization,signal}) {
    need(typeof authorization==='string' && authorization.length<=16384 && /^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization));
    // getUser validates the bearer on the fixed trusted Auth service. Claims
    // are NEVER trusted merely because they decode, nor from user_metadata.
    const user=await json('/auth/v1/user',{method:'GET',headers:{authorization,apikey:publicKey}},signal);
    try {
    const token=authorization.slice(7);const parts=token.split('.');
    const header=JSON.parse(Buffer.from(parts[0],'base64url').toString('utf8'));
    const claims=JSON.parse(Buffer.from(parts[1],'base64url').toString('utf8'));
    const now=wallNow();need(Number.isFinite(now));
    need(['HS256','RS256','ES256','EdDSA'].includes(header.alg));
    need(uuid.test(claims.sub) && uuid.test(claims.session_id) && claims.iss===origin+'/auth/v1' && claims.aud==='authenticated' && claims.role==='authenticated' && claims.is_anonymous===false);
    need(Number.isSafeInteger(claims.exp) && Number.isSafeInteger(claims.exp*1000) && claims.exp*1000>now);
    need(user?.id===claims.sub && user.is_anonymous===false && user.deleted_at==null && user.banned_until==null);
    return {kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:claims.sub,sessionId:claims.session_id,jwtExpiresAt:claims.exp,issuer:claims.iss,audience:claims.aud,signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
    } catch (_) {return null;} // Core maps an ineligible principal to uniform401.
  }
  async function authorizeGrant({principal,photoId,expectedVersion,grantId,proofSha256,requestNonce,signal}) {
    need(uuid.test(principal?.ownerId) && uuid.test(principal?.sessionId) && Number.isSafeInteger(principal.jwtExpiresAt));
    need(uuid.test(photoId) && uuid.test(grantId) && uuid.test(requestNonce) && /^[0-9a-f]{64}$/.test(proofSha256) && Number.isSafeInteger(expectedVersion) && expectedVersion>0);
    // NEW service-only RPC contract, not an existing deployed/public grant.
    // Server must recheck live user/session/profile/JWT expiry AFTER waits.
    return json('/rest/v1/rpc/authorize_progress_media_read_v01',{method:'POST',headers:{apikey:serverKey,'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api'},body:JSON.stringify({p_owner:principal.ownerId,p_session:principal.sessionId,p_jwt_exp:principal.jwtExpiresAt,p_photo:photoId,p_version:expectedVersion,p_grant:grantId,p_proof_sha256:proofSha256,p_request_nonce:requestNonce})},signal,8192);
  }
  async function readNormalizedObject({descriptor,signal}) {
    need(uuid.test(descriptor?.ownerId) && uuid.test(descriptor.photoId) && descriptor.objectKey===`${descriptor.ownerId}/${descriptor.photoId}.jpg` && descriptor.normalizationVersion===normalizedPhotoVersion);
    need(Number.isSafeInteger(descriptor.storedBytes) && descriptor.storedBytes>=4 && descriptor.storedBytes<=5*1024*1024);
    return one(`/storage/v1/object/authenticated/${bucket}/${descriptor.ownerId}/${descriptor.photoId}.jpg`,{method:'GET',headers:{apikey:serverKey,'accept-encoding':'identity'}},descriptor.storedBytes,signal);
  }
  return Object.freeze({verifyPrincipal,authorizeGrant,readNormalizedObject,...(monotonicNow?{monotonicNow}:{})});
}

const errorResponse=status=>new Response(JSON.stringify({error:'private_media_unavailable'}),{status,headers:{'content-type':'application/json','cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0',vary:'Authorization','x-content-type-options':'nosniff'}});

/// Explicit Request/Response adapter, not a listener or deployed function export.
export function createProgressMediaRequestHandler(ports) {
  const core=createPrivateMediaReadCore(ports);
  return async request=>{
    const abort=new AbortController();const stop=()=>abort.abort();
    request.signal.addEventListener('abort',stop,{once:true});
    if(request.signal.aborted)abort.abort();
    const timer=setTimeout(stop,15000);
    try {
      const url=new URL(request.url);
      if(request.method!=='POST')return errorResponse(405);
      if(url.origin!==origin || url.pathname!=='/functions/v1/progress-media/read' || url.search || url.hash || url.username || url.password)return errorResponse(404);
      if(request.headers.get('content-type')!=='application/json')return errorResponse(400);
      if(request.headers.has('content-encoding') && request.headers.get('content-encoding')!=='identity')return errorResponse(400);
      const raw=await boundedBody(request,4096,abort.signal);
      let body;
      try {body=new TextDecoder('utf-8',{fatal:true}).decode(raw);}finally{raw.fill(0);}
      const value=await core({method:request.method,path:url.pathname,contentType:request.headers.get('content-type'),authorization:request.headers.get('authorization'),bodyText:body,signal:abort.signal});
      return new Response(value.body,{status:value.status,headers:value.headers});
    } catch (_) {return errorResponse(400);}
    finally {clearTimeout(timer);request.signal.removeEventListener('abort',stop);abort.abort();}
  };
}
