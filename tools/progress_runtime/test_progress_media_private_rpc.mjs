import assert from 'node:assert/strict';
import test from 'node:test';
import net from 'node:net';
import tls from 'node:tls';
import dns from 'node:dns';
import {readFileSync} from 'node:fs';
import {createProgressPrivateRpcFetch} from '../../supabase/proposals/progress_media_private_rpc.mjs';
const forbidden = () => { throw new Error('NO_NETWORK'); };
net.connect = forbidden; net.createConnection = forbidden; tls.connect = forbidden; dns.lookup = forbidden; globalThis.fetch = forbidden;
const origin = 'https://wuhxwgbhioooibquvbrt.supabase.co', key = 'sb_secret_SYNTHETIC';
const id = n => `00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const deferred = () => { let resolve; const promise = new Promise(r => { resolve = r; }); return {promise, resolve}; };
const tick = () => new Promise(r => setImmediate(r));
function fixture({connect, query, gate = true, result = 'null'} = {}) {
  const f = {calls:[], releases:[], forwarded:[], enabled:gate};
  f.client = {release:destroy => f.releases.push(destroy), query:async q => {
    f.calls.push({text:q.text, values:[...q.values]});
    if (query) return query(q, f);
    return q.text.startsWith('SELECT ') ? {rowCount:1, rows:[{result}]} : {};
  }};
  f.build = patch => createProgressPrivateRpcFetch({fetch:async (...a) => { f.forwarded.push(a); return new Response('forward'); }, connect:connect ?? (async () => f.client), serverKey:key, isEnabled:() => f.enabled, ...patch});
  f.options = (body = {p_owner:id(1),p_session:id(2),p_exp:4102444800,p_photo:id(3)}, extra = {}) => ({method:'POST', headers:{apikey:key,'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api'}, body:JSON.stringify(body), signal:new AbortController().signal, redirect:'manual', credentials:'omit', cache:'no-store', ...extra});
  f.url = origin + '/rest/v1/rpc/lookup_progress_photo_upload';
  return f;
}
test('default gate: no IO at construction; closed request performs zero connect/HTTP', async () => {
  const f = fixture(); const wire = f.build({isEnabled:undefined});
  assert.deepEqual(f.calls, []); await assert.rejects(wire(f.url, f.options()), /PRIVATE_MEDIA_UNAVAILABLE/);
  assert.deepEqual(f.calls, []); assert.deepEqual(f.forwarded, []); assert.deepEqual(f.releases, []);
});
test('private RPC uses service transaction and positional typed values, never PostgREST', async () => {
  const f = fixture({result:'{"state":"processing"}'}), r = await f.build()(f.url, f.options());
  assert.equal(r.status, 200); assert.match(r.headers.get('cache-control'), /no-store/);
  assert.deepEqual(await r.json(), {state:'processing'}); assert.deepEqual(f.forwarded, []);
  assert.equal(f.calls[0].text, 'BEGIN'); assert.match(f.calls[1].text, /^SET LOCAL ROLE service_role;/);
  assert.match(f.calls[1].text, /statement_timeout = '14000ms'/); assert.match(f.calls[1].text, /lock_timeout = '2000ms'/);
  assert.equal(f.calls[2].text, 'SELECT noura_media_api.lookup_progress_photo_upload(p_owner => $1::uuid,p_session => $2::uuid,p_exp => $3::bigint,p_photo => $4::uuid)::text AS result');
  assert.deepEqual(f.calls[2].values, [id(1),id(2),4102444800,id(3)]);
  assert.equal(f.calls[3].text, 'COMMIT'); assert.deepEqual(f.releases, [false]);
});
test('SQL injection in bounded text stays a parameter; all identifiers are fixed', async () => {
  const f = fixture(), body = {p_owner:id(1),p_session:id(2),p_exp:4102444800,p_photo:id(3),p_day:'2026-12-10',p_timezone:"UTC'; DROP SCHEMA public; --",p_preference:1};
  await f.build()(origin+'/rest/v1/rpc/reserve_progress_photo_upload', f.options(body));
  assert.ok(!f.calls[2].text.includes(body.p_timezone)); assert.equal(f.calls[2].values[5],body.p_timezone);
});
for (const name of ['claim_progress_photo_upload','publish_progress_media_artifact_v01','require_service','to_json','../private/read']) test('withdrawn/unsafe RPC denied: '+name, async () => {
  const f = fixture(); await assert.rejects(f.build()(origin+'/rest/v1/rpc/'+name, f.options()));
  assert.deepEqual(f.calls, []); assert.deepEqual(f.forwarded, []);
});
test('wrong key/profile/method/options cannot reach DB or HTTP', async () => {
  const f = fixture(); const ordinary = f.options();
  for (const patch of [{method:'GET'},{redirect:'follow'},{cache:'default'},{credentials:'include'}, {headers:{...ordinary.headers,apikey:'sb_secret_WRONG'}},{headers:{...ordinary.headers,'content-profile':'public'}},{headers:{...ordinary.headers,authorization:'Bearer token'}}]) {
    await assert.rejects(f.build()(f.url,{...ordinary,...patch}));
  }
  assert.deepEqual(f.calls, []); assert.deepEqual(f.forwarded, []);
});
test('flat parser rejects duplicate/escaped duplicate/extra/missing/nested/unsafe parameters', async () => {
  const f = fixture(), ordinary = f.options(), b = JSON.parse(ordinary.body);
  const bodies = [ordinary.body.replace('"p_owner":', '"p_owner":"'+id(9)+'","p_owner":'), ordinary.body.replace('"p_owner":', '"p_own\\u0065r":"'+id(9)+'","p_owner":'),JSON.stringify({...b,admin:true}),JSON.stringify({...b,p_exp:null}),JSON.stringify({...b,p_exp:9007199254740992}),JSON.stringify({...b,p_owner:{id:id(1)}}),JSON.stringify({...b,p_owner:'x'}),ordinary.body+',{}',ordinary.body.slice(0,-1)+',}', 'x'.repeat(4097)];
  for (const body of bodies) await assert.rejects(f.build()(f.url,{...ordinary,body}));
  assert.deepEqual(f.calls, []);
});
for (const result of ['[1]','7','"secret"','{bad', ' '.repeat(8193)]) test('unusable DB result destroys connection without COMMIT: '+result.slice(0,10), async () => {
  const f = fixture({result}); await assert.rejects(f.build()(f.url,f.options()),/PRIVATE_MEDIA_UNAVAILABLE/);
  assert.deepEqual(f.releases,[true]); assert.ok(!f.calls.some(q => q.text==='COMMIT'));
});
test('commit error is redacted unknown; never retried or released to pool', async () => {
  const f = fixture({query:async q => { if(q.text==='COMMIT')throw new Error('PASSWORD RAW DB ERROR'); return q.text.startsWith('SELECT ')?{rowCount:1,rows:[{result:'null'}]}:{}; }});
  await assert.rejects(f.build()(f.url,f.options()), {message:'PRIVATE_MEDIA_UNAVAILABLE'});
  assert.equal(f.calls.filter(q => q.text==='COMMIT').length,1); assert.deepEqual(f.releases,[true]);
});
test('abort destroys active query once and suppresses late commit', async () => {
  const entered=deferred(), done=deferred(), abort=new AbortController();
  const f=fixture({query:async q => {if(q.text.startsWith('SELECT ')){entered.resolve();await done.promise;return {rowCount:1,rows:[{result:'null'}]};}return {};}});
  const p=f.build()(f.url,f.options(undefined,{signal:abort.signal}));await entered.promise;abort.abort();
  await assert.rejects(p,/PRIVATE_MEDIA_UNAVAILABLE/);done.resolve();await tick();
  assert.deepEqual(f.releases,[true]);assert.ok(!f.calls.some(q=>q.text==='COMMIT'));
});
test('late connection after abort is destroyed exactly once, never queried', async () => {
  const entered=deferred(), done=deferred(), abort=new AbortController();let f;
  f=fixture({connect:async()=>{entered.resolve();await done.promise;return f.client;}});
  const p=f.build()(f.url,f.options(undefined,{signal:abort.signal}));await entered.promise;abort.abort();
  await assert.rejects(p);done.resolve();await tick();assert.deepEqual(f.releases,[true]);assert.deepEqual(f.calls,[]);
});
test('gate closes while connecting: destroy and no query', async () => {
  const entered=deferred(), done=deferred();let f;f=fixture({connect:async()=>{entered.resolve();await done.promise;return f.client;}});
  const p=f.build()(f.url,f.options());await entered.promise;f.enabled=false;done.resolve();await assert.rejects(p);
  assert.deepEqual(f.releases,[true]);assert.deepEqual(f.calls,[]);
});
test('whole 15s budget expires during connection, including a non-cooperative connector', async t => {
  t.mock.timers.enable({apis:['setTimeout']});const entered=deferred(),done=deferred();let f;
  f=fixture({connect:async()=>{entered.resolve();await done.promise;return f.client;}});
  const p=f.build()(f.url,f.options());await entered.promise;const rejected=assert.rejects(p);t.mock.timers.tick(15000);await rejected;
  done.resolve();await tick();assert.deepEqual(f.releases,[true]);assert.deepEqual(f.calls,[]);
});
test('only existing fixed Auth/object paths can be forwarded; private schemas never sent to REST',async()=>{
  const f=fixture();const signal=new AbortController().signal;
  for(const [path,method] of [['/auth/v1/user','GET'],[`/storage/v1/object/authenticated/progress-private/${id(1)}/${id(3)}.jpg`,'GET'],[`/storage/v1/object/progress-private/${id(1)}/${id(3)}.jpg`,'POST']])await f.build()(origin+path,{signal,method});
  assert.equal(f.forwarded.length,3);
  for(const path of ['https://other.invalid/auth/v1/user',origin+'/rest/v1/photos',origin+'/auth/v1/token',origin+'/storage/v1/bucket',origin+'/auth/v1/user?x=1'])await assert.rejects(f.build()(path,{signal,method:'GET'}));
  assert.equal(f.forwarded.length,3);assert.deepEqual(f.calls,[]);
});
test('all bridge SQL signatures resolve to exactly pinned D2 API types; retired calls absent',async()=>{
  const sql=readFileSync(new URL('../../supabase/proposals/progress_media_dev_d2_bundle.sql',import.meta.url),'utf8');
  const source=readFileSync(new URL('../../supabase/proposals/progress_media_private_rpc.mjs',import.meta.url),'utf8');
  const names=[...source.matchAll(/^  ([a-z0-9_]+): /gm)].map(x=>x[1]);assert.equal(names.length,13);
  for(const name of names){assert.ok(sql.includes('CREATE FUNCTION noura_media_api.'+name+'('),name);}
  // Full typed statements are exercised against local PostgreSQL in the
  // separate integration harness; this check alone is not SQL/runtime proof.
});
