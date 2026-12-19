// Offline, synthetic fixtures only. Never print utterances, transcripts or provider output.
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {validateVoicePlan} from '../../supabase/functions/noura-assistant/voice_plan.mjs';

export const cases = JSON.parse(readFileSync(new URL('./cases.json', import.meta.url), 'utf8'));
const empty = {spoken_name:null, quantity:null, unit:null, sets:null, reps:null, weight_kg:null, load_mode:null};
export function expected({id, simple, items, ...plan}) {
  return {...plan, items: items.map(({catalog, ...fields}) => ({...empty, ...fields}))};
}
const normalize = text => typeof text === 'string'
  ? text.normalize('NFC').toLowerCase().replace(/[.,!?](?!\d)/gu, '').replace(/\s+/gu, ' ').trim()
  : null;

export function score(run) {
  if (!['gemini-3.5-flash-lite','vosk-model-small-vn-0.4'].includes(run?.engine) ||
      run.source !== 'synthetic' || !Array.isArray(run.attempts) || run.attempts.length !== cases.length)
    throw Error('Expected one complete synthetic run');
  const metrics = {};
  const latencies = [];
  const byId = new Map(run.attempts.map(a => [a.id, a]));
  if (new Set(run.attempts.map(a => a.sha256)).size !== cases.length)
    throw Error('Each utterance requires a distinct audio fixture');
  function tally(metric, ok) {
    const value = metrics[metric] ??= {correct:0, total:0};
    value.total++;
    if (ok) value.correct++;
  }
  for (const sample of cases) {
    const attempt = byId.get(sample.id);
    if (!attempt || typeof attempt.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(attempt.sha256) ||
        !(Number.isFinite(attempt.ms) && attempt.ms >= 0) ||
        !Object.hasOwn(attempt, 'plan') || !Array.isArray(attempt.catalog))
      throw Error('Invalid or missing attempt ' + sample.id);
    latencies.push(attempt.ms);
    const gold = expected(sample);
    const {version, ...raw} = attempt.plan ?? {};
    const plan = version === 1 ? validateVoicePlan(raw) : null;
    const rows = plan?.items ?? [];
    const sameSize = !!plan && rows.length === gold.items.length;
    const fieldsMatch = (actual, wanted, key) => key === 'spoken_name'
      ? normalize(actual?.spoken_name) === normalize(wanted.spoken_name)
      : actual?.[key] === wanted[key];
    tally('transcript', normalize(raw.transcript) === normalize(gold.transcript));
    let allItems = sameSize;
    for (const [i, wanted] of gold.items.entries()) {
      const actual = rows[i];
      allItems &&= Object.keys(empty).every(key => fieldsMatch(actual, wanted, key));
      for (const key of Object.keys(empty)) {
        if (wanted[key] === null) continue;
        const metric = key === 'spoken_name' ? (gold.intent === 'log_food' ? 'food_name' : 'exercise_name') : key;
        tally(metric, fieldsMatch(actual, wanted, key));
      }
    }
    if (gold.intent === 'log_food' && gold.items.length > 1) tally('multiple_foods', allItems);
    const mapped = sameSize && attempt.catalog.length === sample.items.length &&
      sample.items.every((item,i) => attempt.catalog[i] === item.catalog);
    if (sample.items.length) tally('catalog', mapped);
    const exact = mapped && allItems && ['intent','meal','date_reference'].every(k => plan[k] === gold[k]) &&
      plan.needs_clarification.length === gold.needs_clarification.length &&
      gold.needs_clarification.every(k => plan.needs_clarification.includes(k));
    if (sample.items.length) tally('first_draft', exact);
    else tally('abstention', exact);
    if (sample.simple) tally('simple_first_draft', exact);
  }
  latencies.sort((a,b) => a-b);
  const percentile = p => latencies[Math.ceil(p * latencies.length) - 1];
  return {engine:run.engine,source:run.source,metrics,latency_ms:{p50:percentile(.5),p95:percentile(.95)}};
}

export function evaluate(runs) {
  if (runs.length < 1 || runs.length > 2) throw Error('Supply one or two runs');
  const reports = runs.map(score);
  if (runs.length === 2) {
    const [a,b] = runs;
    const manifest = new Map(a.attempts.map(r => [r.id, r.sha256]));
    if (a.engine === b.engine || !b.attempts.every(r => manifest.get(r.id) === r.sha256))
      throw Error('Comparison requires different engines with identical audio');
  }
  return reports;
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const inputs = process.argv.slice(2).map(file => JSON.parse(readFileSync(file, 'utf8')));
    console.log(JSON.stringify(evaluate(inputs), null, 2));
  } catch {
    console.error('Expected complete synthetic trials. Check the manifest, schema and paired audio hashes.');
    process.exitCode = 1;
  }
}
