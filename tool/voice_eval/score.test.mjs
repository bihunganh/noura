import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {cases, expected, score, evaluate} from './score.mjs';
import {validateVoicePlan} from '../../supabase/functions/noura-assistant/voice_plan.mjs';

test('Reference cases validate as closed extraction plans, catalog keys stay local', () => {
  assert.ok(cases.length >= 30);
  assert.equal(new Set(cases.map(c => c.id)).size, cases.length);
  assert.equal(new Set(cases.map(c => c.transcript)).size, cases.length);
  const read = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
  const food = new Set([1,2,3].flatMap(n => {
    const data = JSON.parse(read('data/food_catalog/m6/batch_0' + n + '.json'));
    return [...data.retained ?? [], ...data.additions].map(item => item.catalog_key);
  }));
  const guides = read('lib/features/workout/application/workout_guide_data.dart');
  for (const sample of cases) {
    const plan = expected(sample);
    assert.deepEqual(validateVoicePlan(plan), {version:1,...plan}, sample.id);
    for (const item of sample.items) {
      if (sample.simple) assert.ok(item.catalog);
      if (item.catalog === null) continue;
      assert.ok(sample.intent === 'log_food' ? food.has(item.catalog) :
        guides.includes("'" + item.catalog + "': WorkoutGuide("), sample.id);
    }
  }
});

// Artificial answers test the scoring code only. No audio measurements.
function fixture(engine = 'gemini-3.5-flash-lite') {
  return {engine,source:'synthetic',attempts:cases.map((sample,i) => ({
    id:sample.id, sha256:createHash('sha256').update(sample.id).digest('hex'), ms:i+1,
    plan:{version:1,...expected(sample)}, catalog:sample.items.map(item => item.catalog),
  }))};
}
test('Scores split ASR, item extraction, mapping and first draft, retaining failures', () => {
  const run = fixture();
  const reference = score(run);
  assert.equal(reference.latency_ms.p95, Math.ceil(cases.length * .95));
  const first = run.attempts.find(a => a.id === 'V13');
  first.plan = null;
  first.catalog = [];
  run.attempts[2].plan.items[0].quantity++;
  run.attempts[3].plan.transcript += ' nhé';
  run.attempts[11].catalog = [null];
  const {metrics} = score(run);
  const misses = key => metrics[key].total - metrics[key].correct;
  assert.equal(misses('first_draft'), 3);
  assert.equal(misses('simple_first_draft'), 1);
  assert.equal(misses('multiple_foods'), 1);
  assert.equal(misses('quantity'), 2);
  assert.equal(misses('unit'), 1);
  assert.equal(misses('catalog'), 2);
  assert.equal(misses('transcript'), 2);
  assert.equal(misses('exercise_name'), 0);
  assert.doesNotMatch(JSON.stringify(metrics), /trứng|hít đất/);
});
test('No partial scores or cross-audio comparison', () => {
  const a = fixture();
  const b = fixture('vosk-model-small-vn-0.4');
  b.attempts.reverse();
  assert.equal(evaluate([a,b]).length,2);
  b.attempts[0].sha256 = '0'.repeat(64);
  assert.throws(() => evaluate([a,b]));
  assert.throws(() => evaluate([a,a]));
  assert.throws(() => score({...a,source:'human'}));
  b.attempts[0].sha256 = b.attempts[1].sha256;
  assert.throws(() => score(b));
  a.attempts.pop();
  assert.throws(() => score(a));
});
