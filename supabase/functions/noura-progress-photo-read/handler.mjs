// No dependencies, durable state, private-data logging, signed URLs or caller-chosen fetch URL.
export const origin = 'https://wuhxwgbhioooibquvbrt.supabase.co';
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const proof = 'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE';
const maxImage = 5242880;
const headers = {
  'Cache-Control': 'private, no-store, max-age=0',
  'CDN-Cache-Control': 'no-store', 'Surrogate-Control': 'no-store',
  'Pragma': 'no-cache', 'Expires': '0', 'Vary': 'Authorization',
  'X-Content-Type-Options': 'nosniff',
};
const failure = (status = 403) => new Response('{"error":"Private photo unavailable"}', {
  status, headers: {...headers, 'Content-Type': 'application/json'},
});
class PhotoReadFault extends Error {
  constructor(code) { super('Private photo unavailable'); this.code=code; }
}
async function bounded(response, limit, signal, decodedFetch = false) {
  if (response.redirected || response.headers.has('location')) {
    await response.body?.cancel(); throw new PhotoReadFault('redirect_header');
  }
  // Native Fetch is stateless (credentials omit below). Upstream cookies are
  // discarded, never forwarded or used. Incoming requests retain strict checks.
  if (!decodedFetch && response.headers.has('set-cookie')) {
    await response.body?.cancel(); throw new PhotoReadFault('cookie_header');
  }
  // Fetch decodes these codings while retaining the original wire headers.
  // Bound the decoded stream; wire Content-Length cannot equal decoded length.
  const coding=response.headers.get('content-encoding')?.trim().toLowerCase();
  const decoded=decodedFetch && ['gzip','br','deflate'].includes(coding);
  if (coding && coding!=='identity' && !decoded) {
    await response.body?.cancel(); throw new PhotoReadFault('encoded_body');
  }
  const advertised = response.headers.get('content-length');
  if (advertised !== null && (!/^\d+$/.test(advertised) || Number(advertised) > limit)) {
    await response.body?.cancel(); throw new PhotoReadFault('advertised_length');
  }
  const chunks = []; let size = 0, result;
  const reader = response.body?.getReader();
  if (!reader) throw Error('Unavailable');
  const abortRead = () => { void reader.cancel().catch(() => {}); };
  signal.addEventListener('abort',abortRead,{once:true});
  try {
    while (true) {
      if (signal.aborted) throw Error('Unavailable');
      const {done, value} = await reader.read();
      if (done) break;
      // Own and later zero each retained copy, never retain a provider buffer.
      size += value.length;
      if (size > limit) throw Error('Unavailable');
      chunks.push(value.slice());
    }
    if (signal.aborted || (!decoded && advertised !== null && size !== Number(advertised))) throw new PhotoReadFault('length_or_abort');
    result = new Uint8Array(size); let offset = 0;
    for (const part of chunks) { result.set(part, offset); offset += part.length; }
    return result;
  } catch (error) { await reader.cancel().catch(() => {}); throw error instanceof PhotoReadFault ? error : new PhotoReadFault('stream_unavailable'); }
  finally { for (const part of chunks) part.fill(0); signal.removeEventListener('abort',abortRead); reader.releaseLock(); }
}
function ready(row, target) {
  return row && row.photo_id === target.photo_id && row.owner_id === target.owner_id &&
    row.proof_scope === proof && row.state === 'ready' && row.version === 3 &&
    row.object_verified === true && row.object_present === true && row.writer_settled === true &&
    row.delete_command === null && Number.isInteger(row.stored_bytes) && row.stored_bytes >= 4 &&
    row.stored_bytes <= maxImage && /^[0-9a-f]{64}$/.test(row.content_sha256);
}
export function createPhotoReadHandler({baseUrl, publicKey, serviceKey, fetcher = fetch, diagnostic = () => {}}) {
  const configured = baseUrl === origin && typeof publicKey === 'string' && publicKey.length > 0 &&
    typeof serviceKey === 'string' && serviceKey.length > 0 && serviceKey !== publicKey;
  let active = 0;
  return async function photoRead(req) {
    if (!configured) return failure(503);
    const url = new URL(req.url), authorization = req.headers.get('authorization') ?? '';
    if (req.method !== 'POST' || !['/noura-progress-photo-read','/functions/v1/noura-progress-photo-read'].includes(url.pathname) ||
        url.search || url.hash || !/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization) ||
        authorization.length > 16400 || req.headers.has('cookie') || req.headers.has('range') ||
        req.headers.get('content-type')?.split(';')[0] !== 'application/json') return failure();
    if (active >= 4) return failure(429);
    active++;
    const controller = new AbortController();
    const abort = () => controller.abort(); req.signal.addEventListener('abort', abort, {once:true});
    if (req.signal.aborted) controller.abort();
    const timeout = setTimeout(abort, 12000), signal = controller.signal;
    let input, bytes, stage='request', witnesses=0;
    const send = async (path, options) => {
      if (signal.aborted) throw Error('Unavailable');
      return await fetcher(origin + path, {...options, redirect:'manual', signal, cache:'no-store', credentials:'omit'});
    };
    try {
      input = await bounded(req, 256, signal);
      const target = JSON.parse(new TextDecoder('utf-8', {fatal:true}).decode(input));
      if (!target || Array.isArray(target) || Object.keys(target).sort().join(',') !== 'owner_id,photo_id' ||
          !uuid.test(target.owner_id) || !uuid.test(target.photo_id)) throw Error('Unavailable');
      const inspect = async () => {
        stage=++witnesses===1?'first_witness_fetch':'last_witness_fetch';
        const response = await send('/rest/v1/rpc/edge_photo_inspect', {
          method:'POST', headers:{Authorization:authorization, apikey:publicKey,
            'Content-Type':'application/json', 'Content-Profile':'noura_progress_api',
            'Accept-Profile':'noura_progress_api', 'Cache-Control':'no-store', 'Accept-Encoding':'identity'},
          body:JSON.stringify({p_photo:target.photo_id}),
        });
        if (response.status !== 200) { await response.body?.cancel(); throw Error('Unavailable'); }
        stage=witnesses===1?'first_witness_body':'last_witness_body';
        const raw = await bounded(response, 65536, signal, true);
        try {
          stage='witness_parse';
          const row = JSON.parse(new TextDecoder().decode(raw));
          stage='witness_ready';
          if (!ready(row,target)) throw new PhotoReadFault('witness_not_ready');
          return row;
        } finally { raw.fill(0); }
      };
      // PostgREST verifies the user JWT; RPC enforces live session/owner/gate and
      // the cutover barrier. Never trust a locally parsed claim as authorization.
      const before = await inspect();
      stage='object_fetch';
      const response = await send(`/storage/v1/object/authenticated/progress-private/${target.owner_id}/${target.photo_id}.jpg`, {
        method:'GET', headers:{Authorization:`Bearer ${serviceKey}`,apikey:serviceKey,
          'Cache-Control':'no-store', 'Accept-Encoding':'identity'},
      });
      if (response.status !== 200 || response.headers.get('content-type')?.split(';')[0] !== 'image/jpeg') {
        await response.body?.cancel(); throw Error('Unavailable');
      }
      stage='object_body';
      bytes = await bounded(response, maxImage, signal, true);
      stage='object_integrity';
      if (bytes.length !== before.stored_bytes || bytes[0] !== 255 || bytes[1] !== 216 ||
          bytes[bytes.length-2] !== 255 || bytes[bytes.length-1] !== 217) throw Error('Unavailable');
      const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)), b=>b.toString(16).padStart(2,'0')).join('');
      if (hash !== before.content_sha256) throw Error('Unavailable');
      const after = await inspect();
      if (after.content_sha256 !== hash || after.stored_bytes !== bytes.length || signal.aborted) throw Error('Unavailable');
      // Response copies the BufferSource. The local owned input/image copies are
      // zeroed in finally; no secure erasure of runtime/provider caches is claimed.
      return new Response(bytes, {status:200,headers:{...headers,'Content-Type':'image/jpeg',
        'Content-Length':String(bytes.length),'X-Noura-Photo-Version':'3','X-Noura-Photo-Sha256':hash}});
    } catch (error) {
      // Only compile-time stage/code enums. Never log exception messages,
      // requests, headers, target IDs, witness bodies or image bytes.
      try { diagnostic({stage,code:error instanceof PhotoReadFault?error.code:'unavailable'}); } catch {}
      return failure();
    }
    finally { input?.fill(0); bytes?.fill(0); clearTimeout(timeout); req.signal.removeEventListener('abort',abort); active--; }
  };
}
