// Product use case, not a listener, deployment runner or enabled app endpoint.
import {verifyNormalizedArtifact} from './progress_media_artifact_ports.mjs';

const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const hex=/^[0-9a-f]{64}$/;
class Denied extends Error {constructor(){super('PRIVATE_PHOTO_UNAVAILABLE');}}
const need=ok=>{if(!ok)throw new Denied();};
function principal(p) {
  need(p?.kind==='VERIFIED_NOURA_PRINCIPAL_V1' && uuid.test(p.ownerId) && uuid.test(p.sessionId) &&
    p.issuer===origin+'/auth/v1' && p.audience==='authenticated' && p.signatureVerified===true &&
    p.expiryVerified===true && p.userEligible===true && p.anonymous===false && Number.isSafeInteger(p.jwtExpiresAt) && p.jwtExpiresAt>0);
  return Object.freeze({...p});
}
const same=(a,b)=>a.ownerId===b.ownerId && a.sessionId===b.sessionId && a.jwtExpiresAt===b.jwtExpiresAt;
const outcome=(name,id)=>Object.freeze({outcome:name,photoId:id});

export function createProgressPhotoUploadCore({verifyPrincipal,normalize,portsFor,approvedBuildSha256,monotonicNow=()=>performance.now()}) {
  need([verifyPrincipal,normalize,portsFor,monotonicNow].every(f=>typeof f==='function') && hex.test(approvedBuildSha256));
  async function run(input,recovery) {
    const abort=new AbortController(),stop=()=>abort.abort();
    const outer=input?.signal instanceof AbortSignal?input.signal:null;
    outer?.addEventListener('abort',stop,{once:true});if(outer?.aborted)stop();
    const timer=setTimeout(stop,15000);let last=-Infinity,started,raw,jpeg,phase='VALIDATION',photoId;
    const tick=()=>{const now=monotonicNow();need(!abort.signal.aborted && Number.isFinite(now) && now>=last && (started===undefined || now-started<15000));last=now;return now;};
    async function call(fn,args) {
      tick();let listener;
      const canceled=new Promise((_,reject)=>{listener=()=>reject(new Denied());abort.signal.addEventListener('abort',listener,{once:true});if(abort.signal.aborted)listener();});
      const work=Promise.resolve().then(()=>{tick();return fn({...args,signal:abort.signal});});
      // A decoder that settles after cancellation still relinquishes its bytes.
      void work.then(value=>{if(abort.signal.aborted && value?.jpegBytes instanceof Uint8Array)value.jpegBytes.fill(0);},()=>{});
      try {const result=await Promise.race([work,canceled]);tick();return result;}
      finally {abort.signal.removeEventListener('abort',listener);}
    }
    try {
      started=tick();
      need(outer && input.userConfirmed===true && typeof input.photoId==='string' && uuid.test(input.photoId));photoId=input.photoId;
      need(typeof input.authorization==='string' && input.authorization.length<=16384 && /^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(input.authorization));
      // Snapshot primitive metadata BEFORE the first await; never accept an owner,
      // object URL/path, descriptor or principal from a client body.
      const authorization=input.authorization;
      let form;
      if(!recovery) {
        need(typeof input.date==='string' && /^\d{4}-\d{2}-\d{2}$/.test(input.date) && input.date>='1900-01-01' && input.date<='2100-12-31');
        need(new Date(input.date+'T00:00:00Z').toISOString().slice(0,10)===input.date);
        need(typeof input.timezone==='string' && input.timezone.length>0 && input.timezone.length<=128 && Number.isSafeInteger(input.preferenceVersion) && input.preferenceVersion>0);
        need(input.inputBytes instanceof Uint8Array && input.inputBytes.length>0 && input.inputBytes.length<=10485760);
        raw=Uint8Array.from(input.inputBytes);
        form=Object.freeze({photoId,date:input.date,timezone:input.timezone,preferenceVersion:input.preferenceVersion});
      }
      const who=principal(await call(verifyPrincipal,{authorization}));
      const ports=portsFor(who);
      need(['reserve','beginProcessing','createImmutable','lookupJob','verifyStored','publishVerified'].every(k=>typeof ports?.[k]==='function'));
      let normalized,expectedVersion;
      if(recovery) {
        phase='LOOKUP';
        const job=await call(ports.lookupJob,{photoId});
        if(job===null)return outcome('UNRESOLVED',photoId); // NOT safe to resubmit.
        need(job?.kind==='NOURA_PHOTO_UPLOAD_LOOKUP_V1' && job.owner_id===who.ownerId && job.photo_id===photoId && ['processing','ready'].includes(job.state));
        need(Number.isSafeInteger(job.intent_version) && job.intent_version>=1 && job.intent_version<2147483647 && job.version===job.intent_version+(job.state==='ready'?1:0));
        expectedVersion=job.intent_version;
        normalized=Object.freeze({normalization_version:job.normalization_version,policy_version:job.policy_version,normalizer_build_sha256:job.normalizer_build_sha256,content_sha256:job.content_sha256,stored_bytes:job.stored_bytes,width:job.width,height:job.height});
        need(normalized.normalizer_build_sha256===approvedBuildSha256 && normalized.normalization_version==='noura-jpeg-stripped-v1' && normalized.policy_version==='noura-photo-proposal-v01' && hex.test(normalized.content_sha256) && Number.isSafeInteger(normalized.stored_bytes) && normalized.stored_bytes>=4 && normalized.stored_bytes<=5242880 && ['width','height'].every(k=>Number.isSafeInteger(normalized[k])&&normalized[k]>0&&normalized[k]<=2048));
      } else {
        phase='NORMALIZE';
        const value=await call(normalize,{inputBytes:raw});
        need(value?.jpegBytes instanceof Uint8Array);
        jpeg=Uint8Array.from(value.jpegBytes);value.jpegBytes.fill(0);
        normalized=verifyNormalizedArtifact(jpeg,value.descriptor);
        need(normalized.normalizer_build_sha256===approvedBuildSha256);
        // Normalization can take time. Revalidate the same bearer before any
        // reservation/write; SQL also locks/checks the live actor after waits.
        need(same(who,principal(await call(verifyPrincipal,{authorization}))));
        raw.fill(0);raw=null;
        phase='RESERVATION';
        const reservation=await call(ports.reserve,form);
        if(!reservation || reservation.owner_id!==who.ownerId || reservation.photo_id!==photoId || reservation.date!==form.date || reservation.timezone_snapshot!==form.timezone || !reservation.reservation_usable || reservation.dispatch_claimed || reservation.state!=='reserved')return outcome('UNRESOLVED',photoId);
        phase='PROCESSING';
        const processing=await call(ports.beginProcessing,{photoId,expectedVersion:reservation.version});
        need(processing?.owner_id===who.ownerId && processing.photo_id===photoId && processing.state==='processing' && processing.version===reservation.version+1);
        expectedVersion=processing.version;
        phase='UPLOAD';
        await call(ports.createImmutable,{ownerId:who.ownerId,photoId,expectedVersion,normalized,jpegBytes:jpeg});
        jpeg.fill(0);jpeg=null;
      }
      phase='READBACK';
      const witness=await call(ports.verifyStored,{ownerId:who.ownerId,photoId,expectedVersion,normalized});
      need(same(who,principal(await call(verifyPrincipal,{authorization}))));
      phase='PUBLISH';
      const saved=await call(ports.publishVerified,{witness,principal:who});
      need(saved?.photo_id===photoId && saved.state==='ready' && saved.version===expectedVersion+1 && saved.content_sha256===normalized.content_sha256);
      return Object.freeze({outcome:'APPLIED',photoId,version:saved.version});
    } catch (_) {
      // No raw exception/body, descriptor, token, path, key or image is returned.
      // Any post-reservation failure keeps the existing job/slot for explicit
      // lookup. Never delete, re-upload or infer absence from HTTP status here.
      return outcome(['RESERVATION','PROCESSING','UPLOAD','READBACK','PUBLISH','LOOKUP'].includes(phase)?'UNRESOLVED':'REJECTED',uuid.test(photoId??'')?photoId:null);
    } finally {clearTimeout(timer);outer?.removeEventListener('abort',stop);stop();raw?.fill(0);jpeg?.fill(0);}
  }
  return Object.freeze({submitConfirmed:input=>run(input,false),reconcile:input=>run(input,true)});
}
