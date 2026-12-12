// Candidate SDK transport, not a listener/deployed endpoint. Mandatory trusted
// admission port must enforce host rate/concurrency policy before body/decoder.
import {boundedBody} from './progress_media_server_adapters_v01.mjs';
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const protocol='noura-progress-photo-upload-v1';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const noStore={'content-type':'application/json','cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0',vary:'Authorization','x-content-type-options':'nosniff'};
class Denied extends Error {constructor(status=400){super('PRIVATE_PHOTO_UNAVAILABLE');this.status=status;}}
const need=(value,status=400)=>{if(!value)throw new Denied(status);};
function releasePermit(release) {
 try {const pending=release?.();if(pending&&typeof pending.catch==='function')void pending.catch(()=>{});}catch(_){/* No provider exception escapes cleanup. */}
}
function who(p) {
 need(p?.kind==='VERIFIED_NOURA_PRINCIPAL_V1' && uuid.test(p.ownerId) && uuid.test(p.sessionId) && p.issuer===origin+'/auth/v1' && p.audience==='authenticated' && p.signatureVerified===true && p.expiryVerified===true && p.userEligible===true && p.anonymous===false && Number.isSafeInteger(p.jwtExpiresAt) && p.jwtExpiresAt>0,401);
 return Object.freeze({...p});
}
export function createProgressPhotoUploadRequestHandler({verifyPrincipal,admit,useCase}) {
 need(typeof verifyPrincipal==='function'&&typeof admit==='function'&&typeof useCase?.submitConfirmed==='function'&&typeof useCase?.reconcile==='function',503);
 return async request=>{
  const abort=new AbortController(),stop=()=>abort.abort();let release,raw;
  request.signal.addEventListener('abort',stop,{once:true});if(request.signal.aborted)stop();
  const timer=setTimeout(stop,15000);
  async function call(fn,args,lateCleanup=()=>{}) {
   need(!abort.signal.aborted,503);let listener;
   const cancel=new Promise((_,reject)=>{listener=()=>reject(new Denied(503));abort.signal.addEventListener('abort',listener,{once:true});if(abort.signal.aborted)listener();});
   let cleaned=false;const clean=value=>{if(!cleaned){cleaned=true;lateCleanup(value);}};
   const work=Promise.resolve().then(()=>{need(!abort.signal.aborted,503);return fn({...args,signal:abort.signal});});
   void work.then(value=>{if(abort.signal.aborted)clean(value);},()=>{});
   try{const value=await Promise.race([work,cancel]);if(abort.signal.aborted){clean(value);throw new Denied(503);}return value;}
   finally{abort.signal.removeEventListener('abort',listener);}
  }
  try {
   const u=new URL(request.url),upload=u.pathname==='/functions/v1/progress-media/upload';
   need(u.origin===origin && (upload||u.pathname==='/functions/v1/progress-media/reconcile')&&!u.search&&!u.hash&&!u.username&&!u.password,404);
   need(request.method==='POST',405);const h=request.headers;
   need(h.get('content-type')==='application/octet-stream'&&(!h.has('content-encoding')||h.get('content-encoding')==='identity'));
   const allowed=new Set(['x-noura-photo-protocol','x-noura-photo-id','x-noura-request-id','x-noura-user-confirmed',...(upload?['x-noura-photo-date','x-noura-timezone','x-noura-preference-version']:[])]);
   for(const key of h.keys())if(key.startsWith('x-noura-'))need(allowed.has(key));
   const photoId=h.get('x-noura-photo-id'),nonce=h.get('x-noura-request-id'),authorization=h.get('authorization');
   need(h.get('x-noura-photo-protocol')===protocol&&uuid.test(photoId)&&uuid.test(nonce)&&h.get('x-noura-user-confirmed')==='true');
   need(typeof authorization==='string'&&authorization.length<=16384&&/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization),401);
   const principal=who(await call(verifyPrincipal,{authorization}));
   release=await call(admit,{principal},value=>{if(typeof value==='function')releasePermit(value);});need(typeof release==='function',429);
   let form={};
   if(upload) {
    const date=h.get('x-noura-photo-date'),timezone=h.get('x-noura-timezone'),preference=h.get('x-noura-preference-version');
    need(typeof date==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(date)&&date>='1900-01-01'&&date<='2100-12-31'&&new Date(date+'T00:00:00Z').toISOString().slice(0,10)===date);
    need(typeof timezone==='string'&&timezone.length>0&&timezone.length<=128&&!timezone.startsWith('posix/')&&!timezone.startsWith('right/')&&/^(UTC|[A-Za-z_]+(?:\/[A-Za-z0-9_+.-]+)+)$/.test(timezone));
    need(typeof preference==='string'&&/^[1-9][0-9]*$/.test(preference)&&Number(preference)<=2147483647);
    form={date,timezone,preferenceVersion:Number(preference)};
   }
   if(request.body)raw=await call(({signal})=>boundedBody(request,upload?10485760:1,signal),{},value=>value?.fill(0));
   else raw=new Uint8Array(0);
   need(upload?raw.length>0:raw.length===0);
   const result=await call(upload?useCase.submitConfirmed:useCase.reconcile,{authorization,userConfirmed:true,photoId,...form,...(upload?{inputBytes:raw}:{})});
   need(result?.photoId===photoId&&['APPLIED','UNRESOLVED','REJECTED'].includes(result.outcome)&&(result.outcome==='APPLIED'?result.version===3:result.version===undefined),503);
   const again=who(await call(verifyPrincipal,{authorization}));
   need(again.ownerId===principal.ownerId&&again.sessionId===principal.sessionId&&again.jwtExpiresAt===principal.jwtExpiresAt,401);
   return new Response(JSON.stringify({protocol,owner_id:principal.ownerId,photo_id:photoId,request_id:nonce,outcome:result.outcome,...(result.outcome==='APPLIED'?{version:3}:{})}),{status:200,headers:noStore});
  } catch(error) {
   return new Response(JSON.stringify({error:'private_photo_unavailable'}),{status:error instanceof Denied?error.status:503,headers:noStore});
  } finally {
   clearTimeout(timer);request.signal.removeEventListener('abort',stop);stop();raw?.fill(0);
   releasePermit(release);
   try{void request.body?.cancel().catch(()=>{});}catch(_){/* Reader owns it. */}
  }
 };
}
