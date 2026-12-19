import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createInference} from '../../supabase/proposals/m5_topic_provider_v02.mjs';
import {isReadPlan} from '../../supabase/functions/noura-assistant/pilot.mjs';
import {assistantHandler} from '../../supabase/functions/noura-assistant/handler.mjs';

const topics = {
  meal: 'nutrition', training: 'workout', record: 'records',
  measurement: 'measurements', milestone: 'photos', describe: 'analyze',
};
const plan = ['question', 'meal', 'range'];
function mock(answer) {
  const calls = [];
  const infer = createInference({
    model: 'gemini-3.5-flash-lite', key: 'fixture-only',
    async send(url, options) {
      assert.equal(url, 'https://generativelanguage.googleapis.com/v1beta/interactions');
      assert.equal(options.headers['Api-Revision'], '2026-05-20');
      assert.equal(options.redirect, 'error');
      const body = JSON.parse(options.body);
      calls.push(body);
      assert.equal(body.store, false);
      assert.equal(options.body.includes('fixture-only'), false);
      assert.deepEqual(body.response_format.schema.properties.intent.enum,
        [...Object.values(topics), 'clarify', 'refuse']);
      return Response.json({status: 'completed', steps: [{type: 'model_output',
        content: [{type: 'text', text: JSON.stringify(answer)}]}]});
    },
  });
  return {calls, infer};
}

for (const [token, intent] of Object.entries(topics)) {
  test('complete Review topic and all ordered modifier sets: ' + token, async () => {
    const {calls, infer} = mock({intent});
    for (let mask = 0; mask < 16; mask++) {
      const modifiers = ['sum', 'average', 'compare', 'missing'].filter((_, i) => mask & (1 << i));
      const tokens = ['question', token, ...modifiers, 'range'];
      assert.ok(isReadPlan(tokens));
      assert.deepEqual(await infer(tokens), {version: 1, intent});
      const input = calls.at(-1).input;
      assert.ok(input.includes(token + ' -> ' + intent));
      assert.match(input, /range means the selection is complete/);
      assert.match(input, /topic alone is a complete request/);
      assert.ok(input.endsWith('Tokens: ' + tokens.join(' ')));
    }
    assert.equal(calls.length, 16);
  });
}

test('rejects action tokens, data and malformed plans before any transport', async () => {
  const {calls, infer} = mock({intent: 'nutrition'});
  for (const tokens of [
    ['add', 'meal'], ['question', 'meal', 'add', 'range'],
    ['question', 'meal', '150', 'range'], ['question', 'meal', 'today'],
    ['question', 'meal', 'missing', 'sum', 'range'],
    ['question', 'meal', 'sum', 'sum', 'range'],
    ['question', 'meal', 'training', 'range'], ['question', 'toString', 'range'],
    ['question', ['meal'], 'range'], ['question', 'private text', 'range'],
  ]) await assert.rejects(infer(tokens));
  assert.equal(calls.length, 0);
});

test('model cannot return a mutation or extra fields', async () => {
  for (const answer of [{intent:'food'}, {intent:'workingSet'}, {intent:'weight'},
    {intent:'nutrition', owner:'A'}, {intent:'nutrition', value:195}, null]) {
    await assert.rejects(mock(answer).infer(plan));
  }
});

for (const [intent, status] of [['clarify', 200], ['refuse', 200], ['nutrition', 200], ['workout', 502]]) {
  test('handler preserves real result or rejects a conflicting suggestion: ' + intent, async () => {
    const {calls, infer} = mock({intent});
    const run = assistantHandler({
      authenticate: async () => ({current: () => true}), admit: async () => true,
      infer, acceptPlan: isReadPlan,
    });
    const response = await run(new Request('https://example.invalid/', {
      method: 'POST', headers: {'Content-Type': 'application/json', authorization: 'Bearer fixture'},
      body: JSON.stringify({version: 1, tokens: plan}),
    }));
    assert.equal(calls.length, 1);
    assert.equal(response.status, status);
    if (status === 200) assert.deepEqual(await response.json(), {version: 1, intent});
  });
}
