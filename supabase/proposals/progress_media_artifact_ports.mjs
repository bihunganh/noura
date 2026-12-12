// Server-side product ports only. No listener, environment/key loading, launcher,
// Storage bucket creation, automatic retry, SQL deployment or app activation.
import {createHash} from 'node:crypto';
import {boundedBody} from './progress_media_server_adapters_v01.mjs';

const origin = 'https://wuhxwgbhioooibquvbrt.supabase.co';
const bucket = 'progress-private';
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const hex = /^[0-9a-f]{64}$/;
const digest = value => createHash('sha256').update(value).digest('hex');
const witnesses = new WeakMap();
const codes = new Set(['INPUT_REJECTED', 'UPLOAD_NOT_ADMITTED', 'UPLOAD_UNCONFIRMED',
  'READBACK_UNCONFIRMED', 'PUBLISH_UNCONFIRMED', 'WITNESS_REJECTED', 'JOB_UNCONFIRMED']);
export class ProgressArtifactFailure extends Error {
  constructor(code) { super('PRIVATE_PHOTO_ARTIFACT_UNAVAILABLE'); this.code = codes.has(code) ? code : 'INPUT_REJECTED'; }
}
const fail = code => { throw new ProgressArtifactFailure(code); };
const need = (ok, code = 'INPUT_REJECTED') => { if (!ok) fail(code); };
class VerifiedArtifact {
  toString() { return 'VerifiedProgressArtifact(redacted)'; }
  toJSON() { return {kind: 'VerifiedProgressArtifact', redacted: true}; }
}

function descriptor(raw) {
  need(raw && typeof raw === 'object' && !Array.isArray(raw));
  need(Object.keys(raw).sort().join(',') === 'content_sha256,height,normalization_version,normalizer_build_sha256,policy_version,stored_bytes,width');
  need(raw.normalization_version === 'noura-jpeg-stripped-v1' && raw.policy_version === 'noura-photo-proposal-v01');
  need(hex.test(raw.content_sha256) && hex.test(raw.normalizer_build_sha256));
  need(Number.isSafeInteger(raw.stored_bytes) && raw.stored_bytes >= 4 && raw.stored_bytes <= 5242880);
  need(['width','height'].every(k => Number.isSafeInteger(raw[k]) && raw[k] >= 1 && raw[k] <= 2048));
  return Object.freeze({...raw});
}

// Defense in depth, NOT a replacement for the pinned full decoder/normalizer.
// Accept the normalizer's baseline single-scan RGB JPEG framing only, strip no
// bytes here, and reject metadata even if it occurs after entropy data.
export function verifyNormalizedArtifact(bytes, raw) {
  const d = descriptor(raw);
  need(bytes instanceof Uint8Array && bytes.length === d.stored_bytes && digest(bytes) === d.content_sha256);
  need(bytes[0] === 255 && bytes[1] === 216 && bytes.at(-2) === 255 && bytes.at(-1) === 217);
  let at = 2, frame = false, scan = false;
  while (at < bytes.length - 2) {
    need(bytes[at++] === 255);
    while (bytes[at] === 255) at++;
    const marker = bytes[at++];
    need(!scan && [0xe0,0xdb,0xc0,0xc4,0xda].includes(marker));
    need(at + 2 <= bytes.length);
    const length = bytes[at] * 256 + bytes[at + 1];
    need(length >= 2 && at + length <= bytes.length - 2);
    if (marker === 0xe0) need(length === 16 && Buffer.from(bytes.subarray(at+2,at+7)).equals(Buffer.from('JFIF\0')));
    if (marker === 0xc0) {
      need(!frame && length === 17 && bytes[at+2] === 8 && bytes[at+7] === 3);
      need(bytes[at+3]*256+bytes[at+4] === d.height && bytes[at+5]*256+bytes[at+6] === d.width);
      frame = true;
    }
    at += length;
    if (marker === 0xda) {
      need(frame && length === 12); scan = true;
      // No second scan/APP/COM marker or appended payload after the first EOI.
      while (at < bytes.length - 2) {
        if (bytes[at++] !== 255) continue;
        while (bytes[at] === 255) at++;
        const escaped = bytes[at++];
        need(escaped === 0 || (escaped >= 0xd0 && escaped <= 0xd7));
      }
    }
  }
  need(frame && scan && at === bytes.length - 2);
  return d;
}

function target(ownerId, photoId, expectedVersion, raw) {
  need(typeof ownerId === 'string' && uuid.test(ownerId) && typeof photoId === 'string' && uuid.test(photoId));
  need(Number.isSafeInteger(expectedVersion) && expectedVersion >= 1 && expectedVersion < 2147483647);
  return Object.freeze({ownerId, photoId, expectedVersion, descriptor: descriptor(raw)});
}
function active(signal) { need(signal instanceof AbortSignal && !signal.aborted); }
function sameIntent(claim, t) {
  return claim?.kind === 'DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1' &&
    claim.ownerId === t.ownerId && claim.photoId === t.photoId &&
    claim.expectedVersion === t.expectedVersion && claim.contentSha256 === t.descriptor.content_sha256 &&
    claim.storedBytes === t.descriptor.stored_bytes && uuid.test(claim.intentId) && claim.dispatchAllowed === true;
}
async function discard(response) { try { await response?.body?.cancel(); } catch (_) { /* No provider message. */ } }

function publicationReceipt(bytes) {
  const text=new TextDecoder('utf-8',{fatal:true}).decode(bytes);
  // Flat fixed protocol: reject duplicate/escaped keys and unused JSON values.
  let at=0; const out=Object.create(null);
  const ws=()=>{while(at<text.length && /[ \r\n\t]/.test(text[at]))at++;};
  const take=c=>{ws();need(text[at++]===c);};
  take('{');ws();
  const pair=/"([A-Za-z_][A-Za-z0-9_]*)"\s*:\s*("[^"\\\x00-\x1f]*"|[1-9][0-9]*|true|false)/y;
  while(text[at]!=='}') {
    pair.lastIndex=at;const m=pair.exec(text);need(m && !Object.hasOwn(out,m[1]));
    out[m[1]]=JSON.parse(m[2]);at=pair.lastIndex;ws();
    if(text[at]!==',')break;at++;ws();need(text[at]!=='}');
  }
  take('}');ws();need(at===text.length);return out;
}

// Transport for the additive service-only job SQL. Actor MUST come from the
// existing trusted server verifier, not a client body or decoded-only claims.
// SQL independently checks live actor/config and commits intent before reply.
export function createProgressPhotoJobPorts({fetch,serverKey,principal}) {
  need(typeof fetch==='function' && typeof serverKey==='string' && serverKey.length<=8192 && /^sb_secret_[A-Za-z0-9_-]+$/.test(serverKey));
  need(principal?.kind==='VERIFIED_NOURA_PRINCIPAL_V1' && uuid.test(principal.ownerId) && uuid.test(principal.sessionId) &&
    principal.signatureVerified===true && principal.expiryVerified===true && principal.userEligible===true && principal.anonymous===false &&
    principal.issuer===origin+'/auth/v1' && principal.audience==='authenticated' && Number.isSafeInteger(principal.jwtExpiresAt) && principal.jwtExpiresAt>0);
  const actor=Object.freeze({p_owner:principal.ownerId,p_session:principal.sessionId,p_exp:principal.jwtExpiresAt});
  async function call(name,fields,outer) {
    return boundedOperation(outer,15000,async signal=>{
      let response,bytes;
      try {
        response=await fetch(`${origin}/rest/v1/rpc/${name}`,{method:'POST',headers:{apikey:serverKey,'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api','cache-control':'no-store'},body:JSON.stringify({...actor,...fields}),signal,redirect:'manual',credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'});
        active(signal);need(response.status===200 && !response.redirected && !response.headers.has('location') && !response.headers.has('set-cookie') &&
          (!response.headers.has('content-encoding') || response.headers.get('content-encoding')==='identity') && response.headers.get('content-type')?.split(';')[0]==='application/json');
        bytes=await boundedBody(response,4096,signal);active(signal);
        if(new TextDecoder('utf-8',{fatal:true}).decode(bytes).trim()==='null')return null;
        return publicationReceipt(bytes);
      }catch(_){throw new ProgressArtifactFailure('JOB_UNCONFIRMED');}
      finally{bytes?.fill(0);await discard(response);}
    },'JOB_UNCONFIRMED');
  }
  const shape=(value,fields)=>value && Object.keys(value).sort().join(',')===fields;
  async function reserve({photoId,date,timezone,preferenceVersion,signal}) {
    need(uuid.test(photoId) && typeof date==='string' && /^\d{4}-\d{2}-\d{2}$/.test(date));
    const day=Date.parse(date+'T00:00:00Z');need(Number.isFinite(day) && new Date(day).toISOString().slice(0,10)===date && date>='1900-01-01' && date<='2100-12-31');
    need(typeof timezone==='string' && timezone.length<=160 && (timezone==='UTC' || /^[A-Za-z_]+(?:\/[A-Za-z0-9_+.-]+)+$/.test(timezone)) && Number.isSafeInteger(preferenceVersion) && preferenceVersion>0);
    const value=await call('reserve_progress_photo_upload',{p_photo:photoId,p_day:date,p_timezone:timezone,p_preference:preferenceVersion},signal);
    if(value===null)return null;
    need(shape(value,'date,dispatch_claimed,kind,owner_id,photo_id,reservation_expires_at,reservation_usable,state,timezone_snapshot,version') &&
      value.kind==='NOURA_PHOTO_UPLOAD_JOB_V1' && value.owner_id===actor.p_owner && value.photo_id===photoId && value.date===date && value.timezone_snapshot===timezone &&
      Number.isSafeInteger(value.version) && value.version>0 && value.version<=2147483647 &&
      ['reserved','uploading','processing','ready','failed','delete_pending','deleted'].includes(value.state) &&
      typeof value.dispatch_claimed==='boolean' && typeof value.reservation_usable==='boolean' && typeof value.reservation_expires_at==='string' && value.reservation_expires_at.length<=64 && Number.isFinite(Date.parse(value.reservation_expires_at)),'JOB_UNCONFIRMED');
    return Object.freeze({...value});
  }
  async function beginProcessing({photoId,expectedVersion,signal}) {
    need(uuid.test(photoId) && Number.isSafeInteger(expectedVersion) && expectedVersion>0 && expectedVersion<2147483647);
    const value=await call('begin_progress_photo_processing',{p_photo:photoId,p_expected_version:expectedVersion},signal);
    if(value===null)return null;
    need(shape(value,'kind,owner_id,photo_id,state,version') && value.kind==='NOURA_PHOTO_PROCESSING_V1' && value.owner_id===actor.p_owner && value.photo_id===photoId && value.state==='processing' && value.version===expectedVersion+1,'JOB_UNCONFIRMED');
    return Object.freeze({...value});
  }
  async function claimUpload({ownerId,photoId,expectedVersion,descriptor:raw,signal}) {
    need(ownerId===actor.p_owner);const t=target(ownerId,photoId,expectedVersion,raw),d=t.descriptor;
    const value=await call('claim_progress_photo_upload',{p_photo:photoId,p_expected_version:expectedVersion,p_sha256:d.content_sha256,p_stored_bytes:d.stored_bytes,p_width:d.width,p_height:d.height,p_build:d.normalizer_build_sha256,p_policy:d.policy_version},signal);
    if(value===null)return null;
    need(shape(value,'contentSha256,dispatchAllowed,expectedVersion,intentId,kind,ownerId,photoId,storedBytes') && typeof value.dispatchAllowed==='boolean' && sameIntent({...value,dispatchAllowed:true},t),'JOB_UNCONFIRMED');
    return Object.freeze({...value});
  }
  return Object.freeze({reserve,beginProcessing,claimUpload});
}

async function boundedOperation(outer,budget,work,code) {
  active(outer);need(Number.isFinite(budget) && budget>0 && budget<=15000);
  const abort=new AbortController(),stop=()=>abort.abort();
  outer.addEventListener('abort',stop,{once:true});if(outer.aborted)stop();
  let listener;
  const cancelled=new Promise((_,reject)=>{listener=()=>reject(new ProgressArtifactFailure(code));abort.signal.addEventListener('abort',listener,{once:true});if(abort.signal.aborted)listener();});
  const timer=setTimeout(stop,Math.ceil(budget));
  try { return await Promise.race([Promise.resolve().then(()=>work(abort.signal)),cancelled]); }
  finally {clearTimeout(timer);outer.removeEventListener('abort',stop);abort.signal.removeEventListener('abort',listener);stop();}
}

/// claimUpload is a mandatory trusted BACKEND durable pre-dispatch port for
/// createImmutable. No default/in-memory substitute exists. Its implementation,
/// quota/reservation and live authorization are NOT supplied by this module.
/// Readback/publish can be used to reconcile an already-written processing job;
/// neither resends upload. Caller must have validated the existing processing
/// job, verified normalizer build, actor/session and explicit confirmation.
export function createProgressMediaArtifactPorts({fetch, serverKey, claimUpload = null, monotonicNow = () => performance.now()}) {
  need(typeof fetch === 'function' && typeof monotonicNow === 'function');
  need(typeof serverKey === 'string' && serverKey.length <= 8192 && /^sb_secret_[A-Za-z0-9_-]+$/.test(serverKey));
  need(claimUpload === null || typeof claimUpload === 'function');
  const issuer = Object.freeze({}), attempted = new Set();
  const objectPath = t => `${bucket}/${t.ownerId}/${t.photoId}.jpg`;
  async function send(path, options, signal) {
    active(signal);
    return fetch(origin+path, {...options, signal, redirect:'manual', credentials:'omit', cache:'no-store', referrerPolicy:'no-referrer'});
  }
  function responseOk(response, statuses) {
    return response && statuses.includes(response.status) && !response.redirected &&
      !response.headers.has('location') && !response.headers.has('set-cookie') &&
      (!response.headers.has('content-encoding') || response.headers.get('content-encoding') === 'identity');
  }
  async function createImmutable({ownerId,photoId,expectedVersion,normalized,jpegBytes,signal}) {
    const t = target(ownerId,photoId,expectedVersion,normalized); active(signal);
    verifyNormalizedArtifact(jpegBytes,t.descriptor);
    need(claimUpload !== null, 'UPLOAD_NOT_ADMITTED');
    const key = objectPath(t); need(!attempted.has(key),'UPLOAD_NOT_ADMITTED');
    attempted.add(key); // Also rejects overlapping calls; NOT a durable ledger.
    const owned = Uint8Array.from(jpegBytes);
    let response;
    try {
      const claim = await claimUpload({...t, signal});
      active(signal); need(sameIntent(claim,t),'UPLOAD_NOT_ADMITTED');
      // Recheck owned bytes after asynchronous durable admission.
      verifyNormalizedArtifact(owned,t.descriptor);
      response = await send(`/storage/v1/object/${key}`, {method:'POST',headers:{apikey:serverKey,'content-type':'image/jpeg','x-upsert':'false','cache-control':'no-store'},body:owned},signal);
      active(signal); need(responseOk(response,[200,201]),'UPLOAD_UNCONFIRMED');
      return Object.freeze({outcome:'UPLOAD_ACKNOWLEDGED_NOT_PUBLISHED'});
    } catch (e) {
      if (e instanceof ProgressArtifactFailure && e.code === 'UPLOAD_NOT_ADMITTED') throw e;
      throw new ProgressArtifactFailure('UPLOAD_UNCONFIRMED');
    } finally { owned.fill(0); await discard(response); }
  }
  async function verifyStored({ownerId,photoId,expectedVersion,normalized,signal}) {
    const t = target(ownerId,photoId,expectedVersion,normalized); active(signal);
    const started = monotonicNow(); need(Number.isFinite(started));
    let response, bytes;
    try {
      response = await send(`/storage/v1/object/authenticated/${objectPath(t)}`, {method:'GET',headers:{apikey:serverKey,'accept-encoding':'identity','cache-control':'no-store'}},signal);
      active(signal); need(responseOk(response,[200]) && response.headers.get('content-type') === 'image/jpeg');
      bytes = await boundedBody(response,t.descriptor.stored_bytes,signal);
      verifyNormalizedArtifact(bytes,t.descriptor); active(signal);
      const now=monotonicNow(); need(Number.isFinite(now) && now>=started && now-started<15000);
      const witness = Object.freeze(new VerifiedArtifact());
      witnesses.set(witness,{issuer,target:t,started,used:false});
      return witness;
    } catch (_) { throw new ProgressArtifactFailure('READBACK_UNCONFIRMED'); }
    finally { bytes?.fill(0); await discard(response); }
  }
  async function publishVerified({witness,principal,signal}) {
    active(signal);
    const held=witnesses.get(witness), now=monotonicNow();
    need(held && held.issuer===issuer && !held.used && Number.isFinite(now) && now>=held.started && now-held.started<15000,'WITNESS_REJECTED');
    const t=held.target,d=t.descriptor;
    need(principal?.kind==='VERIFIED_NOURA_PRINCIPAL_V1' && principal.ownerId===t.ownerId &&
      typeof principal.sessionId==='string' && uuid.test(principal.sessionId) &&
      principal.signatureVerified===true && principal.expiryVerified===true && principal.userEligible===true && principal.anonymous===false &&
      principal.issuer===origin+'/auth/v1' && principal.audience==='authenticated' &&
      Number.isSafeInteger(principal.jwtExpiresAt) && principal.jwtExpiresAt>0,'WITNESS_REJECTED');
    held.used=true; // Unknown publish is reconciled; never reuse this ticket.
    let response, bytes;
    try {
      response=await send('/rest/v1/rpc/publish_progress_photo_job_artifact',{method:'POST',headers:{apikey:serverKey,'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api','cache-control':'no-store'},body:JSON.stringify({p_owner:t.ownerId,p_session:principal.sessionId,p_exp:principal.jwtExpiresAt,p_photo:t.photoId,p_expected_version:t.expectedVersion,p_stored_bytes:d.stored_bytes,p_width:d.width,p_height:d.height,p_sha256:d.content_sha256,p_normalizer_build:d.normalizer_build_sha256,p_policy:d.policy_version})},signal);
      active(signal); need(responseOk(response,[200]) && response.headers.get('content-type')?.split(';')[0]==='application/json');
      bytes=await boundedBody(response,4096,signal);
      const saved=publicationReceipt(bytes);
      need(saved && Object.keys(saved).sort().join(',')==='content_sha256,photo_id,state,version' &&
        saved.photo_id===t.photoId && saved.version===t.expectedVersion+1 && saved.state==='ready' && saved.content_sha256===d.content_sha256);
      const settled=monotonicNow(); need(Number.isFinite(settled) && settled>=now && settled-held.started<15000); active(signal);
      return Object.freeze({...saved});
    } catch (_) { throw new ProgressArtifactFailure('PUBLISH_UNCONFIRMED'); }
    finally { bytes?.fill(0); await discard(response); }
  }
  return Object.freeze({
    createImmutable: args=>boundedOperation(args.signal,15000,signal=>createImmutable({...args,signal}),'UPLOAD_UNCONFIRMED'),
    verifyStored: args=>boundedOperation(args.signal,15000,signal=>verifyStored({...args,signal}),'READBACK_UNCONFIRMED'),
    publishVerified: async args=>{
      const held=witnesses.get(args.witness),now=monotonicNow();
      need(held && held.issuer===issuer && !held.used && Number.isFinite(now) && now>=held.started && now-held.started<15000,'WITNESS_REJECTED');
      return boundedOperation(args.signal,Math.min(15000,15000-(now-held.started)),signal=>publishVerified({...args,signal}),'PUBLISH_UNCONFIRMED');
    },
  });
}
