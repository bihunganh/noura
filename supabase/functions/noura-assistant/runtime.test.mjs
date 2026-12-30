import { test } from 'node:test';
import assert from 'node:assert/strict';
import { runtimeHandler } from './runtime.mjs';

const base = {
  NOURA_M5_PILOT: 'approved-v1',
  SUPABASE_URL: 'https://wuhxwgbhioooibquvbrt.supabase.co',
  SUPABASE_PUBLISHABLE_KEYS: '{"default":"sb_publishable_fixture","backup":"sb_publishable_other"}',
  NOURA_M5_GEMINI: 'fake-only',
};

async function probe(overrides) {
  const reads = [], requests = [];
  const env = { ...base, ...overrides };
  const handler = runtimeHandler(name => {
    reads.push(name);
    return env[name];
  }, async (url, options) => {
    requests.push({ url, headers: options.headers });
    return Response.json('denied');
  });
  const response = await handler(new Request('https://example.invalid', {
    method: 'POST', headers: { authorization: 'Bearer fixture', 'content-type': 'application/json' },
    body: JSON.stringify({version: 1, tokens: ['question', 'meal', 'range']}),
  }));
  assert.equal(reads.some(key => /SERVICE_ROLE|SECRET_KEYS/.test(key)), false);
  assert.doesNotMatch(await response.text(), /fixture|fake-only|publishable/);
  return { status: response.status, reads, requests };
}

test('Disabled without explicit approval, no other environment lookups', async () => {
  const actual = await probe({ NOURA_M5_PILOT: undefined });
  assert.deepEqual(actual, { status: 503, reads: ['NOURA_M5_PILOT'], requests: [] });
});

test('Only explicit public key or default hosted public key reaches caller check', async () => {
  for (const key of [undefined, 'sb_publishable_specific']) {
    const {status, requests} = await probe({ NOURA_M5_PUBLISHABLE: key });
    assert.equal(status, 403);
    assert.equal(requests.length, 1);
    assert.equal(requests[0].url, base.SUPABASE_URL + '/rest/v1/rpc/m5_assistant_admit_v2');
    assert.equal(requests[0].headers.apikey, key ?? 'sb_publishable_fixture');
    assert.equal(requests[0].headers.authorization, 'Bearer fixture');
    assert.equal(requests[0].headers['x-goog-api-key'], undefined);
  }
});

test('Invalid explicit key never falls through, broken or non-public key ring stays closed', async () => {
  for (const bad of [
    { NOURA_M5_PUBLISHABLE: '' }, { NOURA_M5_PUBLISHABLE: 'sb_secret_no' },
    { SUPABASE_URL: 'https://example.invalid' }, { NOURA_M5_GEMINI: '' },
    ...[undefined, 'null', '[]', '{', '{"backup":"sb_publishable_other"}',
        '{"default":"sb_secret_no"}', '{"default":["sb_publishable_array"]}']
      .map(SUPABASE_PUBLISHABLE_KEYS => ({ SUPABASE_PUBLISHABLE_KEYS })),
  ]) {
    const {status, requests} = await probe(bad);
    assert.equal(status, 503);
    assert.equal(requests.length, 0);
  }
});
