// Offline-built grant issuer; no listener/environment/Storage or automatic calls.
import {createHash,randomBytes,randomUUID,timingSafeEqual} from 'node:crypto';
import {createProgressMediaServerPorts,boundedBody} from './progress_media_server_adapters_v01.mjs';
import {normalizedPhotoVersion} from './progress_media_read_core_v01.mjs';
export const mediaGrantProtocol='noura-progress-media-grant-v1';
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const hex=/^[0-9a-f]{64}$/;
class Denied extends Error {constructor(status=404){super('PRIVATE_MEDIA_UNAVAILABLE');this.status=status;}}
const need=(ok,status=404)=>{if(!ok)throw new Denied(status);};
const digest=x=>createHash('sha256').update(x).digest('hex');
const noStore=()=>({'cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0',vary:'Authorization','x-content-type-options':'nosniff','content-type':'application/json'});
export function parseGrantRequest(text){
 need(typeof text==='string' && Buffer.byteLength(text)<=4096,400);let pos=0;
 const ws=()=>{while(pos<text.length && /[ \r\n\t]/.test(text[pos]))pos++;};
 const char=c=>{ws();need(text[pos++]===c,400);};
 const str=/"(?:\\["\\/bfnrt]|\\u[0-9a-fA-F]{4}|[^"\\\x00-\x1f])*"/y;
 const num=/-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/y;
 const token=re=>{ws();re.lastIndex=pos;const m=re.exec(text);need(m,400);pos=re.lastIndex;return JSON.parse(m[0]);};
 const out=Object.create(null);char('{');ws();
 if(text[pos]!=='}')while(true){const key=token(str);need(!Object.hasOwn(out,key),400);char(':');ws();out[key]=token(text[pos]==='"'?str:num);ws();if(text[pos]!==',')break;pos++;}
 char('}');ws();need(pos===text.length && Object.keys(out).sort().join(',')==='expected_version,photo_id,protocol,request_nonce',400);
 need(out.protocol===mediaGrantProtocol && uuid.test(out.photo_id) && uuid.test(out.request_nonce) && Number.isInteger(out.expected_version) && out.expected_version>=1 && out.expected_version<=2147483647,400);
 return Object.freeze(out);
}
function principal(value){
 need(value?.kind==='VERIFIED_NOURA_PRINCIPAL_V1' && uuid.test(value.ownerId) && uuid.test(value.sessionId) && value.issuer===origin+'/auth/v1' && value.audience==='authenticated' && value.signatureVerified===true && value.expiryVerified===true && value.userEligible===true && value.anonymous===false && Number.isSafeInteger(value.jwtExpiresAt) && value.jwtExpiresAt>0,401);
 return Object.freeze({ownerId:value.ownerId,sessionId:value.sessionId,jwtExpiresAt:value.jwtExpiresAt});
}
function descriptor(value,who,request,grantId,proof){
 need(value?.kind==='NOURA_MEDIA_READ_AUTHORIZATION_V1' && value.ownerId===who.ownerId && value.sessionId===who.sessionId && value.photoId===request.photo_id && value.version===request.expected_version && value.grantId===grantId && value.requestNonce===request.request_nonce);
 need(value.userEligible===true && value.sessionCurrent===true && value.profileEligible===true && value.photoState==='ready');
 need(Number.isInteger(value.ttlMs) && value.ttlMs>0 && value.ttlMs<=60000 && Number.isInteger(value.remainingMs) && value.remainingMs>0 && value.remainingMs<=value.ttlMs);
 need(hex.test(value.proofSha256) && timingSafeEqual(Buffer.from(value.proofSha256,'hex'),Buffer.from(proof,'hex')));
 need(value.objectKey===`${who.ownerId}/${request.photo_id}.jpg` && value.normalizationVersion===normalizedPhotoVersion && Number.isInteger(value.storedBytes) && value.storedBytes>=4 && value.storedBytes<=5242880 && Number.isInteger(value.width) && value.width>0 && value.width<=2048 && Number.isInteger(value.height) && value.height>0 && value.height<=2048 && hex.test(value.contentSha256));
 return Object.freeze(Object.fromEntries(['ownerId','sessionId','photoId','version','grantId','requestNonce','ttlMs','remainingMs','objectKey','normalizationVersion','storedBytes','width','height','contentSha256','proofSha256'].map(k=>[k,value[k]])));
}
export function createMediaGrantCore(ports){
 need(['verifyPrincipal','mintGrant','authorizeGrant'].every(k=>typeof ports?.[k]==='function'),503);
 const clock=ports.monotonicNow??(()=>performance.now());
 return async input=>{
  const abort=new AbortController(),stop=()=>abort.abort();const timer=setTimeout(stop,15000);
  const outer=input?.signal instanceof AbortSignal?input.signal:null;outer?.addEventListener('abort',stop,{once:true});if(outer?.aborted)stop();
  let last=-Infinity;
  const tick=()=>{const now=clock();need(!abort.signal.aborted && Number.isFinite(now) && now>=last,503);last=now;return now;};
  async function call(fn,args){
   tick();let listener;
   const cancel=new Promise((_,reject)=>{listener=()=>reject(new Denied(503));abort.signal.addEventListener('abort',listener,{once:true});});
   try{const result=await Promise.race([Promise.resolve().then(()=>fn({...args,signal:abort.signal})),cancel]);tick();return result;}
   finally{abort.signal.removeEventListener('abort',listener);}
  }
  try{
   need(input?.method==='POST',405);need(input.path==='/functions/v1/progress-media/grant',404);need(input.contentType==='application/json',400);
   need(typeof input.authorization==='string' && input.authorization.length<=16384 && /^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(input.authorization),401);
   const request=parseGrantRequest(input.bodyText),started=tick();
   const who=principal(await call(ports.verifyPrincipal,{authorization:input.authorization}));
   const id=randomUUID(),secret=randomBytes(32).toString('hex'),proof=digest(secret);
   const args={principal:who,photoId:request.photo_id,expectedVersion:request.expected_version,grantId:id,proofSha256:proof,requestNonce:request.request_nonce};
   const beforeStart=tick();const before=descriptor(await call(ports.mintGrant,args),who,request,id,proof);
   const again=principal(await call(ports.verifyPrincipal,{authorization:input.authorization}));
   need(again.ownerId===who.ownerId && again.sessionId===who.sessionId && again.jwtExpiresAt===who.jwtExpiresAt);
   const afterStart=tick();const after=descriptor(await call(ports.authorizeGrant,args),who,request,id,proof);
   const invariant=d=>JSON.stringify(Object.fromEntries(Object.entries(d).filter(([k])=>k!=='remainingMs')));
   need(invariant(before)===invariant(after));const now=tick();
   const remaining=Math.floor(Math.min(before.remainingMs-(now-beforeStart),after.remainingMs-(now-afterStart)));
   need(remaining>0 && remaining<=60000 && now-started<15000);
   return {status:200,headers:noStore(),body:JSON.stringify({protocol:mediaGrantProtocol,owner_id:who.ownerId,photo_id:request.photo_id,version:request.expected_version,grant_id:id,grant_secret:secret,request_nonce:request.request_nonce,ttl_ms:before.ttlMs,remaining_ms:remaining})};
  }catch(error){return {status:error instanceof Denied?error.status:503,headers:noStore(),body:JSON.stringify({error:'private_media_unavailable'})};}
  finally{clearTimeout(timer);outer?.removeEventListener('abort',stop);stop();}
 };
}

export function createMediaGrantServerPorts(config){
 const base=createProgressMediaServerPorts(config);
 async function mintGrant({principal,photoId,expectedVersion,grantId,proofSha256,requestNonce,signal}){
  const response=await config.fetch(origin+'/rest/v1/rpc/mint_progress_media_grant_v01',{method:'POST',headers:{apikey:config.serverKey,'content-type':'application/json','accept-profile':'noura_media_api','content-profile':'noura_media_api'},body:JSON.stringify({p_owner:principal.ownerId,p_session:principal.sessionId,p_jwt_exp:principal.jwtExpiresAt,p_photo:photoId,p_version:expectedVersion,p_grant:grantId,p_proof_sha256:proofSha256,p_request_nonce:requestNonce}),signal,redirect:'manual',credentials:'omit',cache:'no-store'});
  if(signal.aborted || response.status!==200 || response.redirected || response.headers.has('location')){void response.body?.cancel().catch(()=>{});throw new Denied(503);}
  const bytes=await boundedBody(response,8192,signal);
  try{return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes));}finally{bytes.fill(0);}
 }
 return Object.freeze({...base,mintGrant});
}
export function createMediaGrantHandler(ports){
 const core=createMediaGrantCore(ports);
 return async request=>{
  const abort=new AbortController(),stop=()=>abort.abort();const timer=setTimeout(stop,15000);
  request.signal.addEventListener('abort',stop,{once:true});if(request.signal.aborted)stop();
  try{
   const u=new URL(request.url);
   need(u.origin===origin && u.pathname==='/functions/v1/progress-media/grant' && !u.search && !u.hash && !u.username && !u.password,404);
   need(request.method==='POST',405);need(request.headers.get('content-type')==='application/json',400);
   need(!request.headers.has('content-encoding') || request.headers.get('content-encoding')==='identity',400);
   const bytes=await boundedBody(request,4096,abort.signal);let text;
   try{text=new TextDecoder('utf-8',{fatal:true}).decode(bytes);}finally{bytes.fill(0);}
   const value=await core({method:request.method,path:u.pathname,contentType:'application/json',authorization:request.headers.get('authorization'),bodyText:text,signal:abort.signal});
   return new Response(value.body,{status:value.status,headers:value.headers});
  }catch(error){return new Response(JSON.stringify({error:'private_media_unavailable'}),{status:error instanceof Denied?error.status:400,headers:noStore()});}
  finally{clearTimeout(timer);request.signal.removeEventListener('abort',stop);stop();}
 };
}
