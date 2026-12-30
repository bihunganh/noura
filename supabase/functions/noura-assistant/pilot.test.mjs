import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createPilot, isReadPlan} from './pilot.mjs';

const url = 'https://wuhxwgbhioooibquvbrt.supabase.co';
const config = {enabled:true,url,publishable:'sb_publishable_fixture',providerKey:'mock-only'};
const plan = ['question','meal','sum','range'];
function ask(tokens=plan, authorization='Bearer fixture', signal) {
  return new Request('https://example.invalid/',{
    method:'POST', headers:{authorization,'content-type':'application/json'},
    body:JSON.stringify({version:1,tokens}), signal
  });
}

function fixture({checks=['allowed','reserved','allowed'], status=200, controller}={}) {
  const trace=[];
  const send=async (address,opts) => {
    assert.equal(opts.redirect,'error');
    if(address===url+'/rest/v1/rpc/m5_assistant_admit_v2'){
      assert.equal(opts.headers.authorization,'Bearer fixture');
      assert.equal(opts.headers.apikey,config.publishable);
      assert.equal(Object.hasOwn(opts.headers,'x-goog-api-key'),false);
      const body=JSON.parse(opts.body);
      assert.deepEqual(Object.keys(body),['p_reserve']);
      trace.push(body.p_reserve?'reserve':'check');
      const result=checks.shift();
      if(result==='abort'){controller.abort();return Response.json('reserved');}
      if(result==='offline') throw Error('private transport details');
      return result instanceof Response ? result : Response.json(result);
    }
    assert.equal(address,'https://generativelanguage.googleapis.com/v1beta/interactions');
    assert.equal(opts.headers['x-goog-api-key'],config.providerKey);
    assert.equal(Object.hasOwn(opts.headers,'authorization'),false);
    assert.equal(opts.body.includes('fixture'),false);
    trace.push('classify');
    return Response.json({status:'completed',steps:[{type:'model_output',content:[
      {type:'text',text:'{"intent":"nutrition"}'}]}]},{status});
  };
  return {trace,run:createPilot({...config,send})};
}

test('Disabled or unbound pilot never touches transport',async()=>{
  let calls=0;
  for(const override of [{enabled:false},{url:url+'/'},{publishable:'unknown'},{providerKey:''}]){
    const result=await createPilot({...config,...override,send:()=>calls++})(ask());
    assert.equal(result.status,503);
  }
  assert.equal(calls,0);
});
test('An explicit live session, one admission and postcheck are required',async()=>{
  const {run,trace}=fixture();
  const r=await run(ask());
  assert.equal(r.status,200);
  assert.deepEqual(await r.json(),{version:1,intent:'nutrition'});
  assert.deepEqual(trace,['check','reserve','classify','check']);
});
test('No bearer, no membership, no quota, malformed response and lost session',async()=>{
  for(const [auth,checks,code,count] of [
    ['',[],401,0],['Bearer fixture',['denied'],403,1],['Bearer fixture',['allowed','quota'],429,2],
    ['Bearer fixture',['allowed','true'],503,2],
    ['Bearer fixture',['allowed',new Response('hidden',{status:403})],403,2],
    ['Bearer fixture',['allowed','reserved','denied'],403,4],
    ['Bearer fixture',['allowed','denied'],403,2],
    ['Bearer fixture',['allowed','allowed'],503,2],
    ['Bearer fixture',[true],503,1],
    ['Bearer fixture',[new Response('hidden',{status:401})],401,1],
  ]){
    const {run,trace}=fixture({checks});
    const r=await run(ask(plan,auth));
    assert.equal(r.status,code);
    assert.equal(trace.length,count);
    assert.equal((await r.text()).includes('nutrition'),false);
    assert.equal(r.headers.get('cache-control'),'no-store');
  }
});
test('Pilot allows only ordered, nonrepeating Review question tokens',async()=>{
  for(const tokens of [['meal','add'],['question','meal','meal','range'],
    ['question','meal','average','sum','range'],['question','training','set','range']]){
    const {run,trace}=fixture();
    assert.equal((await run(ask(tokens))).status,422);
    assert.deepEqual(trace,['check']);
  }
  for(const topic of ['meal','training','record','measurement','milestone','describe']){
    assert.ok(isReadPlan(['question',topic,'sum','average','compare','missing','range']));
  }
});
test('Abort during admission prevents provider dispatch',async()=>{
  const controller=new AbortController();
  const {run,trace}=fixture({checks:['allowed','abort'],controller});
  assert.notEqual((await run(ask(plan,'Bearer fixture',controller.signal))).status,200);
  assert.deepEqual(trace,['check','reserve']);
});
test('Provider quota leaves one reservation and never retries',async()=>{
  const {run,trace}=fixture({status:429});
  assert.equal((await run(ask())).status,429);
  assert.deepEqual(trace,['check','reserve','classify']);
});
for (const checks of [['offline'],['allowed','offline'],['allowed','reserved','offline']]) {
  test('Gate transport failure at step '+checks.length+' is not a login failure',async()=>{
    const {run,trace}=fixture({checks:[...checks]});
    const reply=await run(ask());
    assert.equal(reply.status,503);
    assert.deepEqual(await reply.json(),{error:'unavailable'});
    assert.equal(trace.filter(t=>t==='classify').length,checks.length===3?1:0);
  });
}
test('Provider rejection never masquerades as expired app login',async()=>{
  for (const status of [401,403]){
    const {run}=fixture({status});
    assert.equal((await run(ask())).status,503);
  }
});
test('Static pilot SQL is inert, constrained and ordered',()=>{
  const sql=readFileSync(new URL('../../proposals/m5_admission_v02.sql',import.meta.url),'utf8');
  assert.match(sql,/rollback;\s*$/);
  assert.doesNotMatch(sql,/insert into noura_m5_budget\.(pilot|participant)/i);
  assert.equal(sql.match(/enable row level security/g).length,3);
  assert.equal(sql.match(/return 'quota'/g).length,2);
  assert.equal(sql.match(/return 'denied'/g).length,4);
  assert.match(sql,/if not p_reserve then return 'allowed'/);
  assert.match(sql,/return 'reserved'/);
  let last=-1;
  for(const marker of ['where singleton for update','where actor=u for update','noura_progress_api.owner() is distinct',
      'if not p_reserve','cfg.used>=cfg.total_cap','>=cfg.minute_cap','set used=used+1','insert into noura_m5_budget.minute_slot']){
    assert.ok(sql.indexOf(marker)>last);
    last=sql.indexOf(marker);
  }
});
