// Offline only. Real installed API client; synthetic fetch and denied sockets.
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createHash } from 'node:crypto';
import { registerHooks, stripTypeScriptTypes, syncBuiltinESMExports } from 'node:module';
import vm from 'node:vm';
import net from 'node:net';
import tls from 'node:tls';
import dns from 'node:dns';
import http from 'node:http';
import https from 'node:https';

async function replay() {
  let blockedNetworkAttempts = 0;
  const deny = () => { blockedNetworkAttempts++; throw new Error('OFFLINE_SOCKET_DENIED'); };
  net.Socket.prototype.connect = deny;
  tls.connect = deny;
  dns.lookup = deny;
  dns.resolve = deny;
  dns.promises.lookup = deny;
  http.request = deny;
  https.request = deny;
  syncBuiltinESMExports();
  const loaded = new Set();
  registerHooks({resolve(specifier, context, nextResolve) {
    const resolved = nextResolve(specifier, context);
    if (resolved.url.startsWith('file:')) loaded.add(fileURLToPath(resolved.url));
    return resolved;
  }});
  const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const packagePath = path.join(repo, 'docs/m3/PROGRESS_M3_D1_V07_RETRY1_PREPARED_PACKAGE_20261209.json');
  const packageBytes = await fs.readFile(packagePath);
  const prepared = JSON.parse(packageBytes);
  const digest = bytes => createHash('sha256').update(bytes).digest('hex');
  for (const [name, sha] of Object.entries(prepared.launcher_toolchain_sha256)) {
    assert.equal(digest(await fs.readFile(name)), sha);
  }
  const sdk = Object.keys(prepared.launcher_toolchain_sha256).find(x => x.endsWith('chunk-437OMWI7.js'));
  assert.ok(sdk);
  const sourceMap = sdk + '.map';
  const serverMap = path.resolve(path.dirname(sdk), '../../mcp-utils/dist/index.js.map');
  const serializerBytes = await fs.readFile(serverMap);
  assert.equal(digest(serializerBytes), 'ef24594965eb336671a7af2f6f3485244c11b5442d705901199319c3bb5552b0');
  const map = JSON.parse(serializerBytes);
  const index = map.sources.findIndex(x => x.endsWith('/src/server.ts'));
  assert.ok(index >= 0);
  const source = map.sourcesContent[index];
  const start = source.lastIndexOf('function enumerateError(');
  assert.ok(start >= 0);
  const enumerateSource = source.slice(start).trim();
  assert.ok(enumerateSource.endsWith('}'));
  const javascript = stripTypeScriptTypes(enumerateSource, {mode: 'strip'});
  const enumerate = vm.runInNewContext('(' + javascript + ')', Object.create(null), {timeout: 1000});
  let scenario;
  let fakeFetchCalls = 0;
  const requests = [];
  globalThis.fetch = async request => {
    fakeFetchCalls++;
    const url = new URL(request.url);
    assert.equal(url.origin, 'https://noura-mcp-offline.invalid');
    assert.equal(url.pathname, '/v1/projects/offlineproject00000000');
    assert.equal(request.method, 'GET');
    assert.equal(request.headers.get('authorization'), 'Bearer SYNTHETIC_OFFLINE_NEVER_REAL');
    requests.push({method: request.method, path: url.pathname, synthetic_origin: true});
    if (scenario.throw) throw new TypeError('fetch failed');
    return new Response(JSON.stringify(scenario.body), {
      status: scenario.status,
      headers: {'content-type': 'application/json'},
    });
  };
  const actual = await import(pathToFileURL(sdk).href);
  const api = actual.a({accessToken: 'SYNTHETIC_OFFLINE_NEVER_REAL', apiUrl: 'https://noura-mcp-offline.invalid'});
  const cases = [];
  const message = 'Failed to check user auth status';
  for (const status of [400, 401, 403, 429, 500, 503]) {
    scenario = {status, body: {message}};
    const before = fakeFetchCalls;
    let captured;
    try { await api.account.getProject('offlineproject00000000'); }
    catch (error) { captured = error; }
    assert.ok(captured);
    assert.equal(fakeFetchCalls - before, 1);
    assert.equal(captured.status, status);
    const serialized = JSON.parse(JSON.stringify(enumerate(captured)));
    assert.deepEqual(Object.keys(serialized).sort(), ['message', 'name']);
    assert.equal(serialized.status, undefined);
    if (status === 401) assert.match(serialized.message, /^Unauthorized\./);
    else assert.deepEqual(serialized, {name: 'Error', message});
    cases.push({synthetic_status: status, original_status: captured.status, retained: serialized});
  }
  assert.deepEqual(cases.find(x => x.synthetic_status === 403).retained,
    cases.find(x => x.synthetic_status === 500).retained);
  scenario = {status: 200, body: {id: 'offlineproject00000000'}};
  assert.deepEqual(await api.account.getProject('offlineproject00000000'), scenario.body);
  scenario = {throw: true};
  let transport;
  try { await api.account.getProject('offlineproject00000000'); }
  catch (error) { transport = JSON.parse(JSON.stringify(enumerate(error))); }
  assert.deepEqual(transport, {name: 'TypeError', message: 'fetch failed'});
  const unlocated = JSON.parse(JSON.stringify(enumerate(Object.assign(new Error(message), {status: 599, request_id: 'SYNTHETIC', cause: 'SYNTHETIC_PRIVATE_CANARY'}))));
  assert.deepEqual(unlocated, {name: 'Error', message});
  assert.equal(blockedNetworkAttempts, 0);
  assert.throws(() => net.connect(443, 'noura-mcp-offline.invalid'), /OFFLINE_SOCKET_DENIED/);
  assert.equal(blockedNetworkAttempts, 1);
  const references = new Map();
  for (const name of [...loaded, packagePath, sourceMap, serverMap]) references.set(name, digest(await fs.readFile(name)));
  return {
    kind: 'ACTUAL_PINNED_API_CLIENT_FAKE_FETCH_AND_EXTRACTED_SERIALIZER',
    tests_passed: 10,
    cases,
    success_control: true,
    transport_control: transport,
    arbitrary_status_request_id_cause_discarded: true,
    identical_403_500_retained_error: true,
    fake_fetch_calls: fakeFetchCalls,
    fake_requests: requests,
    actual_network_calls: 0,
    network_guard_self_test_blocked: 1,
    real_key_input: false,
    Auth: 0,
    DEV_requests: 0,
    mutation_allowed: false,
    exact_remote_root_cause_proven: false,
    references_sha256: Object.fromEntries(references),
  };
}

if (process.argv.includes('--self-test')) {
  console.log(JSON.stringify(await replay()));
} else {
  console.log(JSON.stringify({status: 'OFFLINE_REPLAY_NOT_STARTED', DEV_requests: 0, real_key_input: false}));
}
