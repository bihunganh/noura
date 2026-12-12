// Private database bridge for the existing service adapters. No listener,
// credential loading, schema exposure, role provisioning or construction IO.
const origin = 'https://wuhxwgbhioooibquvbrt.supabase.co';
const actor = 'p_owner:uuid,p_session:uuid,p_exp:bigint,p_photo:uuid';
const grant = 'p_owner:uuid,p_session:uuid,p_jwt_exp:bigint,p_photo:uuid,p_version:integer,p_grant:uuid,p_proof_sha256:text,p_request_nonce:uuid';
const artifact = ',p_expected_version:integer,p_stored_bytes:integer,p_width:integer,p_height:integer,p_sha256:text,p_normalizer_build:text,p_policy:text';
const target = 'p_owner:uuid,p_photo:uuid,p_command:uuid';
const signatures = Object.freeze({
  authorize_progress_media_read_v01: grant,
  mint_progress_media_grant_v01: grant,
  reserve_progress_photo_upload: actor + ',p_day:date,p_timezone:text,p_preference:integer',
  begin_progress_photo_processing: actor + ',p_expected_version:integer',
  claim_progress_photo_upload_fenced: actor + ',p_expected_version:integer,p_sha256:text,p_stored_bytes:integer,p_width:integer,p_height:integer,p_build:text,p_policy:text',
  acknowledge_progress_photo_writer: 'p_owner:uuid,p_photo:uuid,p_intent:uuid',
  publish_progress_photo_job_artifact: actor + artifact,
  lookup_progress_photo_upload: actor,
  request_progress_photo_erasure: actor + ',p_expected_version:integer,p_command:uuid,p_confirmed:boolean',
  lookup_progress_photo_erasure_for_actor: actor + ',p_expected_version:integer,p_command:uuid',
  lookup_progress_photo_erasure: target,
  claim_progress_photo_erasure: target + ',p_attempt:uuid',
  complete_progress_photo_erasure: target + ',p_attempt:uuid,p_witness:uuid',
});
const fail = () => { throw new Error('PRIVATE_MEDIA_UNAVAILABLE'); };
const need = value => { if (!value) fail(); };
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

function parameters(body, signature) {
  need(typeof body === 'string' && Buffer.byteLength(body, 'utf8') <= 4096);
  // Flat internal protocol: duplicates, escaped field names, nested values and
  // unknown fields are rejected, rather than silently merged by JSON.parse.
  let at = 0;
  const value = Object.create(null), ws = () => { while (/[ \r\n\t]/.test(body[at] ?? '!')) at++; };
  const token = () => {
    ws(); const re = /"(?:[^"\\\u0000-\u001f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"|-?(?:0|[1-9][0-9]*)|true|false|null/y;
    re.lastIndex = at; const match = re.exec(body); need(match); at = re.lastIndex;
    return JSON.parse(match[0]);
  };
  ws(); need(body[at++] === '{'); ws();
  if (body[at] !== '}') while (true) {
    const key = token(); need(typeof key === 'string' && !Object.hasOwn(value, key));
    ws(); need(body[at++] === ':'); value[key] = token(); ws();
    if (body[at] !== ',') break; at++;
  }
  need(body[at++] === '}'); ws(); need(at === body.length);
  const fields = signature.split(',').map(x => x.split(':'));
  need(Object.keys(value).sort().join(',') === fields.map(x => x[0]).sort().join(','));
  return fields.map(([key, type]) => {
    const v = value[key];
    if (type === 'uuid') need(typeof v === 'string' && uuid.test(v));
    else if (type === 'integer' || type === 'bigint') need(Number.isSafeInteger(v) && v > 0 && v <= (type === 'integer' ? 2147483647 : 253402300799));
    else if (type === 'boolean') need(typeof v === 'boolean');
    else if (type === 'date') need(typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v));
    else need(typeof v === 'string' && v.length > 0 && v.length <= 128 && !/[\u0000-\u001f\u007f]/.test(v));
    return v;
  });
}

/// connect({signal}) supplies an EXCLUSIVE, TLS-verified server DB connection.
/// Standard query({text,values}) and release(destroy:boolean) client contract.
/// No default connector or embedded password; no client-supplied SQL or role.
/// Shared admission/ingress remain mandatory at the existing host boundary.
export function createProgressPrivateRpcFetch({fetch, connect, serverKey, isEnabled = () => false, databaseRole = 'service_role'}) {
  need(typeof fetch === 'function' && typeof connect === 'function' && typeof isEnabled === 'function');
  need(['service_role','noura_media_gateway_runtime','noura_media_erasure_runtime'].includes(databaseRole));
  need(typeof serverKey === 'string' && serverKey.length <= 8192 && /^sb_secret_[A-Za-z0-9_-]+$/.test(serverKey));
  const enabled = () => { try { return isEnabled() === true; } catch (_) { return false; } };
  return async (input, options) => {
    need(enabled() && typeof input === 'string' && options?.signal instanceof AbortSignal && !options.signal.aborted);
    const url = new URL(input);
    need(url.origin === origin && !url.search && !url.hash && !url.username && !url.password);
    if (!url.pathname.startsWith('/rest/')) {
      const auth = url.pathname === '/auth/v1/user' && options.method === 'GET';
      const object = /^\/storage\/v1\/object\/(?:authenticated\/)?progress-private\/[0-9a-f-]{36}\/[0-9a-f-]{36}\.jpg$/.test(url.pathname) && ['GET', 'POST', 'DELETE'].includes(options.method);
      need(auth || object);
      if (databaseRole === 'noura_media_gateway_runtime') need(auth || object && options.method !== 'DELETE');
      if (databaseRole === 'noura_media_erasure_runtime') need(object && options.method !== 'POST');
      return fetch(input, options);
    }
    const name = url.pathname.slice('/rest/v1/rpc/'.length);
    need(url.pathname === '/rest/v1/rpc/' + name && Object.hasOwn(signatures, name));
    const workerCall = ['lookup_progress_photo_erasure','claim_progress_photo_erasure','complete_progress_photo_erasure'].includes(name);
    if (databaseRole === 'noura_media_gateway_runtime') need(!workerCall);
    if (databaseRole === 'noura_media_erasure_runtime') need(workerCall);
    const headers = new Headers(options.headers);
    need(options.method === 'POST' && options.redirect === 'manual' && options.credentials === 'omit' && options.cache === 'no-store');
    need(headers.get('apikey') === serverKey && !headers.has('authorization') && headers.get('content-type') === 'application/json' && headers.get('content-profile') === 'noura_media_api' && headers.get('accept-profile') === 'noura_media_api');
    const signature = signatures[name], values = parameters(options.body, signature);
    const fields = signature.split(',').map(x => x.split(':'));
    const text = 'SELECT noura_media_api.' + name + '(' + fields.map(([key, type], i) => key + ' => $' + (i + 1) + '::' + type).join(',') + ')::text AS result';
    const abort = new AbortController(), stop = () => abort.abort();
    let client, released = false, listener;
    const release = destroy => {
      if (!client || released) return;
      released = true;
      try { const p = client.release(destroy); if (p?.catch) void p.catch(() => {}); } catch (_) { /* Redacted. */ }
    };
    const active = () => need(enabled() && !abort.signal.aborted);
    const onAbort = () => release(true);
    options.signal.addEventListener('abort', stop, {once:true});
    abort.signal.addEventListener('abort', onAbort, {once:true});
    const timer = setTimeout(stop, 15000);
    const stopped = new Promise((_, reject) => { listener = () => reject(new Error('PRIVATE_MEDIA_UNAVAILABLE')); abort.signal.addEventListener('abort', listener, {once:true}); });
    const call = async work => { active(); const value = await Promise.race([Promise.resolve().then(() => { active(); return work(); }), stopped]); active(); return value; };
    if (options.signal.aborted) stop();
    try {
      const pending = Promise.resolve().then(() => { active(); return connect({signal:abort.signal}); });
      void pending.then(late => {
        client = late;
        if (abort.signal.aborted || !enabled()) release(true);
      }, () => {});
      client = await call(() => pending);
      need(client && typeof client.query === 'function' && typeof client.release === 'function');
      await call(() => client.query({text:'BEGIN', values:[]}));
      await call(() => client.query({text:'SET LOCAL ROLE ' + databaseRole + "; SET LOCAL search_path = pg_catalog; SET LOCAL statement_timeout = '14000ms'; SET LOCAL lock_timeout = '2000ms'; SET LOCAL idle_in_transaction_session_timeout = '15000ms'", values:[]}));
      const rows = await call(() => client.query({text, values}));
      need(rows?.rowCount === 1 && rows.rows?.length === 1 && Object.keys(rows.rows[0]).join(',') === 'result');
      const scalar = rows.rows[0].result;
      // ::text preserves SQL NULL as the driver's null, not the string "null".
      // JSON-returning APIs are nullable; the writer acknowledgement is boolean
      // and must never gain a nullable contract from this transport mapping.
      const raw = scalar === null && name !== 'acknowledge_progress_photo_writer' ? 'null' : scalar;
      need(typeof raw === 'string' && Buffer.byteLength(raw, 'utf8') <= 8192);
      const parsed = JSON.parse(raw); need(parsed === null || typeof parsed === 'object' && !Array.isArray(parsed) || typeof parsed === 'boolean');
      // Publication/commit failure is UNKNOWN, never retried. Original SDK
      // durable intent and lookup remain the recovery authority.
      await call(() => client.query({text:'COMMIT', values:[]}));
      release(false);
      return new Response(raw, {status:200, headers:{'content-type':'application/json','cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0','x-content-type-options':'nosniff'}});
    } catch (_) { release(true); fail(); }
    finally { clearTimeout(timer); options.signal.removeEventListener('abort', stop); abort.signal.removeEventListener('abort', listener); abort.signal.removeEventListener('abort', onAbort); values.fill(null); }
  };
}
