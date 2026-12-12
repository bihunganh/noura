// OFFLINE SERVER CORE ONLY. No listener, Supabase client, keys, DB or Storage driver.
// Ports must be real trusted server adapters before any separate deployment.
import {createHash, timingSafeEqual} from 'node:crypto';

export const mediaReadProtocol = 'noura-progress-media-read-v1';
export const normalizedPhotoVersion = 'noura-jpeg-stripped-v1';
const projectIssuer = 'https://wuhxwgbhioooibquvbrt.supabase.co/auth/v1';
const maxBytes = 5 * 1024 * 1024;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const hex = /^[0-9a-f]{64}$/;
class Denied extends Error { constructor(status = 404) { super('MEDIA_UNAVAILABLE'); this.status = status; } }
const check = (ok, status = 404) => { if (!ok) throw new Denied(status); };
const hash = bytes => createHash('sha256').update(bytes).digest('hex');

// Flat JSON protocol, unique decoded keys. No owner/bucket/path/URL/clock/TTL field.
export function parseMediaReadBody(text) {
  check(typeof text === 'string' && Buffer.byteLength(text, 'utf8') <= 4096, 400);
  let pos = 0;
  const skip = () => { while (/[ \t\r\n]/.test(text[pos] ?? '') && pos < text.length) pos++; };
  const take = ch => { skip(); check(text[pos++] === ch, 400); };
  const str = /"(?:\\["\\/bfnrt]|\\u[0-9a-fA-F]{4}|[^"\\\x00-\x1f])*"/y;
  const num = /-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/y;
  const token = regex => { skip(); regex.lastIndex = pos; const m = regex.exec(text); check(m, 400); pos = regex.lastIndex; return JSON.parse(m[0]); };
  const out = Object.create(null);
  take('{'); skip();
  if (text[pos] !== '}') {
    while (true) {
      const key = token(str); check(!Object.hasOwn(out, key), 400); take(':'); skip();
      out[key] = text[pos] === '"' ? token(str) : token(num);
      skip(); if (text[pos] !== ',') break; pos++;
    }
  }
  take('}'); skip(); check(pos === text.length, 400);
  check(Object.keys(out).sort().join(',') === 'expected_version,grant_id,grant_secret,photo_id,protocol,request_nonce', 400);
  check(out.protocol === mediaReadProtocol && uuid.test(out.photo_id) && uuid.test(out.grant_id) && uuid.test(out.request_nonce), 400);
  check(Number.isInteger(out.expected_version) && out.expected_version >= 1 && out.expected_version <= 2147483647 && hex.test(out.grant_secret), 400);
  return Object.freeze(out);
}

function principal(value) {
  // These fields are OUTPUT of the mandatory verifier port, never body claims.
  check(value?.kind === 'VERIFIED_NOURA_PRINCIPAL_V1' && uuid.test(value.ownerId) && uuid.test(value.sessionId), 401);
  check(value.issuer === projectIssuer && value.audience === 'authenticated' &&
    value.signatureVerified === true && value.expiryVerified === true &&
    value.userEligible === true && value.anonymous === false &&
    Number.isSafeInteger(value.jwtExpiresAt) && value.jwtExpiresAt > 0, 401);
  // Preserve verified exp for DB recheck AFTER lock waits. The DB computes the
  // effective budget from grant/JWT/session deadlines on its own clock.
  return Object.freeze({ownerId:value.ownerId, sessionId:value.sessionId,jwtExpiresAt:value.jwtExpiresAt});
}

function decision(value, who, request, proofSha256) {
  check(value?.kind === 'NOURA_MEDIA_READ_AUTHORIZATION_V1');
  check(value.ownerId === who.ownerId && value.sessionId === who.sessionId &&
    value.photoId === request.photo_id && value.version === request.expected_version &&
    value.grantId === request.grant_id && value.requestNonce === request.request_nonce);
  check(value.userEligible === true && value.sessionCurrent === true && value.profileEligible === true && value.photoState === 'ready');
  check(Number.isInteger(value.ttlMs) && value.ttlMs > 0 && value.ttlMs <= 60000 &&
    Number.isInteger(value.remainingMs) && value.remainingMs > 0 && value.remainingMs <= value.ttlMs);
  check(hex.test(value.proofSha256) && timingSafeEqual(Buffer.from(value.proofSha256,'hex'), Buffer.from(proofSha256,'hex')));
  check(value.objectKey === `${who.ownerId}/${request.photo_id}.jpg` && value.normalizationVersion === normalizedPhotoVersion);
  check(Number.isInteger(value.storedBytes) && value.storedBytes >= 4 && value.storedBytes <= maxBytes &&
    Number.isInteger(value.width) && value.width > 0 && value.width <= 2048 &&
    Number.isInteger(value.height) && value.height > 0 && value.height <= 2048 && hex.test(value.contentSha256));
  // Copy/allowlist trusted descriptor before await; adapters cannot mutate it later.
  return Object.freeze(Object.fromEntries([
    'ownerId','sessionId','photoId','version','grantId','requestNonce','ttlMs','remainingMs',
    'objectKey','normalizationVersion','storedBytes','width','height','contentSha256','proofSha256',
  ].map(k => [k,value[k]])));
}

const headers = () => ({'cache-control':'no-store, private, max-age=0', 'pragma':'no-cache',
  'expires':'0', 'vary':'Authorization', 'x-content-type-options':'nosniff'});

/// Real JWT verification, live DB/session/grant checks, bounded Storage IO and
/// trusted normalization are REQUIRED ports, not implemented/mocked defaults.
/// Read-only core; grant creation/SQL/RLS/normalizer/deployment are separate work.
export function createPrivateMediaReadCore(ports) {
  for (const key of ['verifyPrincipal','authorizeGrant','readNormalizedObject']) {
    if (typeof ports?.[key] !== 'function') throw new TypeError('MEDIA_SERVER_PORTS_REQUIRED');
  }
  const clock = ports.monotonicNow ?? (() => performance.now());
  return async function read(input) {
    let bytes;
    const abort = new AbortController();
    const timeout = setTimeout(() => abort.abort(), 15000);
    const outerSignal = input?.signal instanceof AbortSignal ? input.signal : null;
    const stop = () => abort.abort();
    outerSignal?.addEventListener('abort', stop, {once:true});
    if (outerSignal?.aborted) abort.abort();
    let last = -Infinity;
    function tick() {
      const now = clock(); check(Number.isFinite(now) && now >= last, 503); last = now;
      check(!abort.signal.aborted, 503); return now;
    }
    async function call(fn, args, ownedBytes = false) {
      tick();
      let listener;
      const cancelled = new Promise((_,reject) => {
        listener = () => reject(new Denied(503));
        abort.signal.addEventListener('abort', listener, {once:true});
      });
      const pending = Promise.resolve().then(() => fn({...args,signal:abort.signal})).then(value => {
        if (abort.signal.aborted) {
          if (ownedBytes && value instanceof Uint8Array) value.fill(0);
          throw new Denied(503);
        }
        return value;
      });
      let value;
      try { value = await Promise.race([pending,cancelled]); tick(); return value; }
      catch (error) { if (ownedBytes && value instanceof Uint8Array) value.fill(0); throw error; }
      finally { abort.signal.removeEventListener('abort',listener); }
    }
    try {
      check(input?.method === 'POST', 405);
      check(input.contentType === 'application/json', 400);
      // No alternate paths, query-string capabilities or redirects in this core.
      check(input.path === '/functions/v1/progress-media/read', 404);
      check(typeof input.authorization === 'string' && /^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(input.authorization),401);
      const request = parseMediaReadBody(input.bodyText);
      const proofSha256 = hash(request.grant_secret);
      const started = tick();
      const who = principal(await call(ports.verifyPrincipal,{authorization:input.authorization}));
      const args = {principal:who, photoId:request.photo_id, expectedVersion:request.expected_version,
        grantId:request.grant_id, proofSha256, requestNonce:request.request_nonce};
      const beforeStart = tick();
      const before = decision(await call(ports.authorizeGrant,args),who,request,proofSha256);
      check(before.remainingMs - (tick()-beforeStart) > 0);
      // Adapter MUST bound streaming/download size before allocating this buffer.
      // It transfers ownership to core; no URL/bucket/path is taken from client.
      bytes = await call(ports.readNormalizedObject,{descriptor:before},true);
      check(bytes instanceof Uint8Array && bytes.length === before.storedBytes && bytes.length <= maxBytes);
      check(bytes[0]===255 && bytes[1]===216 && bytes.at(-2)===255 && bytes.at(-1)===217 && hash(bytes)===before.contentSha256);
      check(before.remainingMs - (tick()-beforeStart) > 0);
      const again = principal(await call(ports.verifyPrincipal,{authorization:input.authorization}));
      check(again.ownerId === who.ownerId && again.sessionId === who.sessionId && again.jwtExpiresAt === who.jwtExpiresAt);
      const afterStart = tick();
      const after = decision(await call(ports.authorizeGrant,args),again,request,proofSha256);
      const invariant = x => JSON.stringify(Object.fromEntries(Object.entries(x).filter(([k])=>k!=='remainingMs')));
      check(invariant(before) === invariant(after));
      // DB computes remainingMs from its OWN clock. Subtract full RPC durations;
      // never compare DB-issued wall timestamps with Edge/client wall clocks.
      const at = tick();
      const remaining = Math.floor(Math.min(before.remainingMs-(at-beforeStart), after.remainingMs-(at-afterStart)));
      check(remaining > 0 && remaining <= 60000 && at-started <= 15000);
      return {status:200,headers:{...headers(),'content-type':'image/jpeg',
        'x-noura-media-protocol':mediaReadProtocol,'x-noura-request-nonce':request.request_nonce,
        'x-noura-photo-id':request.photo_id,'x-noura-photo-version':String(request.expected_version),
        'x-noura-media-budget-ms':String(remaining)}, body:Uint8Array.from(bytes)};
    } catch (error) {
      // No error.toString(), console/logger, Authorization, proof or object path.
      const status = error instanceof Denied ? error.status : 503;
      return {status,headers:{...headers(),'content-type':'application/json'},
        body:JSON.stringify({error:'private_media_unavailable'})};
    } finally {
      clearTimeout(timeout); outerSignal?.removeEventListener('abort',stop);
      if (bytes instanceof Uint8Array) bytes.fill(0);
      abort.abort();
    }
  };
}
