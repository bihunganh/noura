// Server-only typed connector. No environment/credential file loading, retries,
// listener or default activation. pg and its transitive sources are lock-pinned.
import pg from 'pg';
import {createHash, X509Certificate} from 'node:crypto';
import {checkServerIdentity} from 'node:tls';

const project = 'wuhxwgbhioooibquvbrt';
const roles = new Set(['noura_media_gateway_runtime', 'noura_media_erasure_runtime']);
const fail = () => { throw new Error('PRIVATE_DB_UNAVAILABLE'); };
const need = v => { if (!v) fail(); };
const exact = (v, keys) => v && typeof v === 'object' && Object.keys(v).sort().join(',') === keys;

export function createMediaDbTlsConnector({endpoint, role, caPem, caSha256, password,
  max, isEnabled = () => false, ...unknown}) {
  need(Object.keys(unknown).length === 0 && roles.has(role) && typeof isEnabled === 'function');
  // pg has ambient defaults even for some false/empty config values. The
  // runtime must launch with the documented environment whitelist, not let
  // PGOPTIONS/PGPASSWORD/PGSSLMODE silently supply connection authority.
  need(!Object.keys(process.env).some(k => /^PG/i.test(k)) && process.env.NODE_TLS_REJECT_UNAUTHORIZED !== '0');
  need(exact(endpoint, 'database,host,kind,mode,port,project_ref,user'));
  need(endpoint.kind === 'NOURA_REVIEWED_DB_ENDPOINT_V1' && endpoint.project_ref === project && endpoint.database === 'postgres');
  need(typeof endpoint.host === 'string' && endpoint.host === endpoint.host.toLowerCase());
  if (endpoint.mode === 'direct') need(endpoint.host === `db.${project}.supabase.co` && endpoint.user === role);
  else need(endpoint.mode === 'session' && /^[a-z0-9-]+(?:\.[a-z0-9-]+)*\.pooler\.supabase\.com$/.test(endpoint.host) && endpoint.user === `${role}.${project}`);
  need(Number.isInteger(endpoint.port) && endpoint.port > 0 && endpoint.port <= 65535);
  need(typeof password === 'string' && password.length > 0 && password.length <= 1024 && !/[\x00\r\n]/.test(password));
  need(typeof caPem === 'string' && Buffer.byteLength(caPem) <= 16384 && /^[0-9a-f]{64}$/.test(caSha256));
  need(createHash('sha256').update(caPem, 'utf8').digest('hex') === caSha256);
  need((caPem.match(/-----BEGIN CERTIFICATE-----/g) ?? []).length === 1);
  let cert; try { cert = new X509Certificate(caPem); } catch (_) { fail(); }
  const now = Date.now();
  need(cert.ca && Date.parse(cert.validFrom) <= now && now < Date.parse(cert.validTo));
  const limit = role === 'noura_media_gateway_runtime' ? 4 : 1;
  max ??= limit; need(Number.isInteger(max) && max > 0 && max <= limit);
  const target = Object.freeze({...endpoint});
  let secret = password, closing, closed = false, unhealthy = false, pending = 0;
  const leases = new Set();
  const enabled = () => { try { return !closed && !unhealthy && isEnabled() === true; } catch (_) { return false; } };
  // Explicit fields prevent ambient PG* connection defaults and URL sslmode
  // parsing from changing the trust boundary. No query pipelining/prepared name.
  const pool = new pg.Pool({host:target.host, port:target.port, database:'postgres', user:target.user,
    password:() => { if (secret === null) fail(); return secret; },
    ssl:{ca:caPem, rejectUnauthorized:true, servername:target.host, minVersion:'TLSv1.2'},
    application_name:'noura_m3_media', options:' ', client_encoding:'UTF8', sslnegotiation:'postgres',
    max, min:0, idleTimeoutMillis:10000, connectionTimeoutMillis:3000,
    maxLifetimeSeconds:300, allowExitOnIdle:false, pipeline:false});
  pool.on('error', () => { unhealthy = true; }); // Never log provider/error text.

  async function connect({signal} = {}) {
    need(enabled() && signal instanceof AbortSignal && !signal.aborted && pending < max);
    pending++;
    const abort = new AbortController(), stop = () => abort.abort();
    let held, released = false, listener, acquiring;
    const release = (destroy = true) => {
      if (!held || released) return;
      released = true; leases.delete(release);
      try { held.release(destroy); } catch (_) { /* Redacted; never re-release. */ }
    };
    const active = () => need(enabled() && !abort.signal.aborted);
    signal.addEventListener('abort', stop, {once:true});
    const timer = setTimeout(stop, 3000);
    const stopped = new Promise((_, reject) => {
      listener = () => { release(true); reject(new Error('PRIVATE_DB_UNAVAILABLE')); };
      abort.signal.addEventListener('abort', listener, {once:true});
    });
    void stopped.catch(() => {});
    if (signal.aborted) stop();
    try {
      acquiring = pool.connect();
      void acquiring.then(client => {
        pending--;
        held = client;
        if (abort.signal.aborted || !enabled()) release(true);
      }, () => { pending--; });
      held = await Promise.race([acquiring, stopped]); active();
      const stream = held.connection?.stream;
      need(stream?.encrypted === true && stream.authorized === true);
      need(checkServerIdentity(target.host, stream.getPeerCertificate(true)) === undefined);
      let inflight = 0;
      const leaseRelease = destroy => {
        if (typeof destroy !== 'boolean') { release(true); fail(); }
        leases.delete(leaseRelease); release(destroy || inflight > 0);
      };
      leases.add(leaseRelease);
      return Object.freeze({
        async query(q) {
          need(!released && enabled() && exact(q, 'text,values') && typeof q.text === 'string' && Array.isArray(q.values));
          inflight++;
          try {
            const result = await held.query({text:q.text, values:q.values});
            need(!released && enabled()); return result;
          } catch (_) { fail(); }
          finally { inflight--; }
        },
        release:leaseRelease,
        toJSON:() => ({kind:'PrivateDbLease', redacted:true}),
      });
    } catch (_) { release(true); fail(); }
    finally {
      if (!acquiring) pending--;
      clearTimeout(timer); signal.removeEventListener('abort', stop);
      abort.signal.removeEventListener('abort', listener);
    }
  }
  function close() {
    if (closing) return closing;
    closed = true; secret = null;
    for (const release of [...leases]) release(true);
    closing = pool.end().catch(() => { fail(); });
    return closing;
  }
  return Object.freeze({connect, close,
    toJSON:() => ({kind:'NouraMediaDbTlsConnector', enabled:false, redacted:true})});
}
