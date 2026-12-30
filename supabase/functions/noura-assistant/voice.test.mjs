import {test} from 'node:test';
import assert from 'node:assert/strict';
import {runtimeHandler} from './runtime.mjs';
import {validateVoicePlan} from './voice_plan.mjs';

function tone(samples = 4000) {
  const bytes = Buffer.alloc(44 + 2 * samples);
  bytes.write('RIFF');
  bytes.writeUInt32LE(bytes.length - 8, 4);
  bytes.write('WAVEfmt ', 8);
  bytes.writeUInt32LE(16, 16);
  bytes.writeUInt16LE(1, 20);
  bytes.writeUInt16LE(1, 22);
  bytes.writeUInt32LE(16000, 24);
  bytes.writeUInt32LE(32000, 28);
  bytes.writeUInt16LE(2, 32);
  bytes.writeUInt16LE(16, 34);
  bytes.write('data', 36);
  bytes.writeUInt32LE(bytes.length - 44, 40);
  for (let i = 0; i < samples; ++i) bytes.writeInt16LE(Math.round(4000 * Math.sin(i / 6)), 44 + 2*i);
  return bytes;
}
const fixture = tone();
const egg = {spoken_name:'trứng',quantity:2,unit:'quả',sets:null,reps:null,weight_kg:null,load_mode:null};
const food = {transcript:'Sáng nay tôi ăn hai quả trứng',intent:'log_food',meal:'breakfast',
  date_reference:'today',items:[egg],needs_clarification:[]};
const env = {
  SUPABASE_URL:'https://wuhxwgbhioooibquvbrt.supabase.co', NOURA_M5_PILOT:'approved-v1',
  NOURA_M5_PUBLISHABLE:'sb_publishable_example', NOURA_M5_GEMINI:'example-key',
  NOURA_M6_VOICE:'groq-v1', GROQ_API_KEY:'mock-groq',
};
const full = 'whisper-large-v3', turbo = 'whisper-large-v3-turbo';
async function probe({bytes=fixture, headers={}, override={}, checks=['allowed','reserved','allowed'],
  response=Response.json({text: food.transcript}), controller=new AbortController()} = {}) {
  const trace = [], sent = [];
  const handle = runtimeHandler(k => ({...env,...override})[k], async (url, options) => {
    if (url === env.SUPABASE_URL + '/rest/v1/rpc/m5_assistant_admit_v2') {
      assert.equal(options.headers.authorization, 'Bearer fixture');
      assert.equal(options.headers.apikey, env.NOURA_M5_PUBLISHABLE);
      assert.equal(options.headers['x-goog-api-key'], undefined);
      assert.doesNotMatch(JSON.stringify(options.headers), /mock-groq/);
      assert.ok(['{"p_reserve":true}','{"p_reserve":false}'].includes(options.body));
      trace.push(JSON.parse(options.body).p_reserve ? 'reserve' : 'check');
      const next = checks.shift();
      if (next === 'abort') { controller.abort(); return Response.json('reserved'); }
      return Response.json(next);
    }
    trace.push('audio');
    sent.push({url,...options});
    return typeof response === 'function' ? response(options) : response;
  });
  const result = await handle(new Request('https://example.invalid', {
    method:'POST', body:bytes, signal:controller.signal,
    headers:{'content-type':'audio/wav',authorization:'Bearer fixture','x-noura-voice':'food-v1',...headers},
  }));
  assert.equal(result.headers.get('cache-control'), 'no-store');
  return {status:result.status, result, trace, sent};
}

test('Both WAV boundaries reach only the selected transcription model once after reservation', async () => {
  for (const [bytes, configured, model] of [[fixture, undefined, full], [tone(320000), turbo, turbo]]) {
    const {status, result, trace, sent} = await probe({
      bytes, override:{NOURA_M6_VOICE_MODEL:configured, NOURA_M5_GEMINI:undefined, NOURA_M6_VOICE_PROMPT:'off'},
      headers:{'x-noura-model':'wrong', 'x-noura-prompt':'private', 'x-noura-account':'private'},
      response:Response.json({text:'  '+food.transcript+'  ', x_groq:{id:'private'}, calories:900, intent:'save'}),
    });
    assert.equal(status, 200);
    assert.deepEqual(await result.json(), {version:1,transcript:food.transcript,model});
    assert.deepEqual(trace, ['check','reserve','audio','check']);
    const [request] = sent;
    assert.equal(request.url,'https://api.groq.com/openai/v1/audio/transcriptions');
    assert.equal(request.redirect, 'error');
    assert.equal(request.method,'POST');
    assert.deepEqual(request.headers, {Authorization:'Bearer mock-groq'});
    const body = request.body;
    assert.ok(body instanceof FormData);
    assert.deepEqual([...body.keys()], ['file','model','language','temperature','response_format']);
    assert.equal(body.get('model'), model);
    assert.equal(body.get('temperature'), '0');
    assert.equal(body.get('language'), 'vi');
    assert.equal(body.get('response_format'), 'json');
    const file = body.get('file');
    assert.equal(file.name,'speech.wav');
    assert.equal(file.type,'audio/wav');
    assert.deepEqual(Buffer.from(await file.arrayBuffer()),bytes);
  }
});
test('DEV defaults to Large V3 and the vocabulary of the active screen',async()=>{
  const {status,sent}=await probe();
  assert.equal(status,200);
  assert.equal(sent.length,1);
  assert.equal(sent[0].body.get('model'),full);
  assert.match(sent[0].body.get('prompt'),/ức gà/);
});
test('Only fixed server-enabled Vietnamese prompts, no custom prompt or duplicate requests', async () => {
  for (const [context, words] of [['food-v1',/ức gà/],['workout-v1',/Bench Press/]]) {
    const options = {headers:{'x-noura-voice':context, 'x-noura-prompt':'private'},
      override:{NOURA_M6_VOICE_PROMPT:'on'}};
    const {status, sent} = await probe(options);
    assert.equal(status,200);
    assert.equal(sent.length,1);
    const prompt = sent[0].body.get('prompt');
    assert.match(prompt,words);
    assert.doesNotMatch(prompt,/private|\d|fixture|example-key/);
    const echo = await probe({...options, response:Response.json({text:prompt})});
    assert.equal(echo.status,422);
  }
});
test('No pilot, no Groq opt-in, bad model, key or context leaves transport closed', async () => {
  for (const override of [{NOURA_M5_PILOT:''},{NOURA_M6_VOICE:undefined},
    {NOURA_M6_VOICE:'approved-synthetic-free-v1'},{NOURA_M6_VOICE_MODEL:'other'},
    {NOURA_M6_VOICE_PROMPT:'free text'}, {GROQ_API_KEY:undefined}, {GROQ_API_KEY:'\n'}]) {
    const {status,trace} = await probe({override});
    assert.equal(status,503);
    assert.deepEqual(trace,[]);
  }
  for (const [headers,code] of [[{'x-noura-voice':''},403],[{authorization:''},401],
    [{'x-noura-voice':'synthetic-v1'},403],[{'x-noura-voice':'toString'},403],
    [{'content-type':'application/json'},415],[{'content-type':'audio/mp3'},415],
    [{'content-encoding':'gzip'},415],[{'content-length':'640045'},413]]) {
    const {status,trace} = await probe({headers});
    assert.equal(status,code);
    assert.deepEqual(trace,[]);
  }
});
test('Malformed WAV, silence or oversized samples never reserve a slot',async () => {
  for (const [bytes,code,error] of [[tone(3999),422,'schema'],[tone(320001),413,'size'],
    [tone().fill(0,44),422,'silence'],
    ...[0,4,8,12,16,20,22,24,28,32,34,36,40].map(i => [tone().fill(255,i,i+1),422,'schema'])]) {
    const {status,result,trace} = await probe({bytes});
    assert.equal(status,code);
    assert.deepEqual(await result.json(),{error});
    assert.deepEqual(trace,['check']);
  }
});
test('Denied caller, quota, cancellation and revoked session suppress output',async () => {
  for (const [checks,code,calls] of [[['denied'],403,0],[['allowed','quota'],429,0],
    [['allowed','abort'],503,0],[['allowed','reserved','denied'],403,1]]) {
    const {status,result,sent} = await probe({checks});
    assert.equal(status,code);
    assert.equal(sent.length,calls);
    assert.doesNotMatch(await result.text(),/trứng|transcript/);
  }
});
test('Quota is distinct from login and malformed replies, no retry or raw error text',async () => {
  for (const [response,code] of [[new Response('private',{status:429}),429],
    [new Response('private',{status:401}),503],[new Response('private'.repeat(10000)),503],
    [new Response('private'),503],[Response.json({status:'failed'}),503],
    [Response.json({text:'private',model:turbo}),503],[Response.json({text:'private',error:'ignored'}),503],
    [Response.json({text:'t'.repeat(501)}),503],[Response.json({text:'private\u202ehello'}),503],
    [Response.json({text:'   '}),422],[Response.json({text:'...'}),422],
    [()=>{throw Error('private')},503]]) {
    const {status,result,sent} = await probe({response});
    assert.equal(status,code);
    assert.equal(sent.length,1);
    assert.deepEqual(await result.json(), {error:code === 429 ? 'quota' : code === 422 ? 'silence' : 'unavailable'});
  }
});
test('Cancellation during provider request aborts fetch and suppresses transcript',async () => {
  const controller = new AbortController();
  const {status, trace, result, sent} = await probe({controller, response:() => {
    controller.abort();
    return Response.json({text:'private'});
  }});
  assert.equal(status,503);
  assert.equal(sent[0].signal.aborted,true);
  assert.deepEqual(trace,['check','reserve','audio']);
  assert.deepEqual(await result.json(),{error:'unavailable'});
});

test('15 second deadline covers a stalled provider response body',async t => {
  const timer = new AbortController();
  const timeouts = t.mock.method(AbortSignal, 'timeout', () => timer.signal);
  let cancelled = false;
  const response = new Response(new ReadableStream({
    pull() { setImmediate(() => timer.abort()); },
    cancel() { cancelled = true; },
  }, {highWaterMark:0}));
  const {status,trace,result} = await probe({response});
  assert.equal(timeouts.mock.calls[0].arguments[0],15000);
  assert.equal(cancelled,true);
  assert.equal(status,503);
  assert.deepEqual(trace,['check','reserve','audio']);
  assert.deepEqual(await result.json(),{error:'unavailable'});
});

test('Text Review stays on Gemini with the Groq pilot enabled or misconfigured', async () => {
  for (const key of ['mock-groq',undefined]) {
    const checks = ['allowed','reserved','allowed'], targets = [];
    const handler = runtimeHandler(k=>({...env,GROQ_API_KEY:key})[k], async (url, options) => {
      if (url.startsWith(env.SUPABASE_URL+'/')) return Response.json(checks.shift());
      targets.push(url);
      assert.equal(options.headers['x-goog-api-key'],env.NOURA_M5_GEMINI);
      assert.doesNotMatch(JSON.stringify(options),/mock-groq|audio\/wav/);
      return Response.json({status:'completed',steps:[{type:'model_output',
        content:[{type:'text',text:'{"intent":"nutrition"}'}]}]});
    });
    const result = await handler(new Request('https://example.invalid', {
      method:'POST',headers:{authorization:'Bearer fixture','content-type':'application/json'},
      body:JSON.stringify({version:1,tokens:['question','meal','range']}),
    }));
    assert.deepEqual(await result.json(),{version:1,intent:'nutrition'});
    assert.deepEqual(targets,['https://generativelanguage.googleapis.com/v1beta/interactions']);
    assert.equal(checks.length,0);
  }
});

// Keep the earlier reference-plan tests for the offline score tool only.
test('Closed structure rejects unsupported data and fields from another intent',() => {
  for (const bad of [{unit:'cốc'},{quantity:0},{quantity:'2'},{quantity:Infinity},
    {reps:4},{spoken_name:'cơm'},{spoken_name:' '},{spoken_name:'trứng\u202e'}]) {
    assert.equal(validateVoicePlan({...food, items:[{...egg,...bad}]}),null);
  }
  for (const bad of [{items:[]},{intent:'save'},{date_reference:'tomorrow'},{meal:'bữa'},
    {items:Array(9).fill(egg)},{needs_clarification:['save']},{transcript:'a'.repeat(601)}]) {
    assert.equal(validateVoicePlan({...food,...bad}),null);
  }
});
test('Incomplete workout preserves decimals and side convention without doubling or inventing sets',() => {
  const row = {spoken_name:null,quantity:null,unit:null,sets:null,reps:8,weight_kg:62.5,load_mode:'per_side'};
  const plan = {...food,transcript:'Mỗi bên sáu mươi hai phẩy năm ký tám lần',intent:'log_workout',
    meal:null,date_reference:null,items:[row]};
  assert.deepEqual(validateVoicePlan(plan), {version:1,...plan,needs_clarification:['spoken_name']});
  for (const bad of [{weight_kg:10.123},{weight_kg:1001},{reps:1.1},{sets:0},{quantity:1}]) {
    assert.equal(validateVoicePlan({...plan,items:[{...row,...bad}]}),null);
  }
});
