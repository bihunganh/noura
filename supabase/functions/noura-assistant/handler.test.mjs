import {test} from 'node:test';
import assert from 'node:assert/strict';
import {assistantHandler} from './handler.mjs';
const ask=(payload={version:1,tokens:['meal','add']})=>new Request('https://example.invalid/',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(payload)});
const defaults={authenticate:async()=>({current:()=>true}),admit:async()=>true,infer:async tokens=>{assert.deepEqual(tokens,['meal','add']);return {version:1,intent:'food'};}};
const run=(over={},data)=>assistantHandler({...defaults,...over})(ask(data));
test('token enum only, no authority',async()=>{
 assert.deepEqual(await (await run()).json(),{version:1,intent:'food'});
 for(const data of [{version:1,tokens:['meal'],owner:'B'},{version:1,tokens:['free text']},{version:1,tokens:[]}]){
 assert.equal((await run({},data)).status,422);}
 assert.equal((await run({},'z'.repeat(1100))).status,413);
});
test('no provider until caller and quota verified',async()=>{
 let n=0;const infer=()=>n++;
 assert.equal((await run({authenticate:async()=>null,infer})).status,401);
 assert.equal((await run({admit:async()=>false,infer})).status,429);
 assert.equal(n,0);
});
test('reject invented actions, extra fields and cross-domain answers',async()=>{
 for(const out of [{version:1,intent:'execute'},{version:1,intent:'weight'},{version:1,intent:'food',id:1}]){
 assert.equal((await run({infer:async()=>out})).status,502);}
});
test('discard late answer and fail closed on timeout',async()=>{
 let live=true;
 assert.equal((await run({authenticate:async()=>({current:()=>live}),infer:async()=>{live=false;return {version:1,intent:'food'};}})).status,401);
 assert.equal((await run({timeoutMs:5,infer:()=>new Promise(()=>{})})).status,503);
 const response=await run({infer:async()=>{throw Error('sensitive test string');}});
 assert.equal(response.status,503);
 assert.equal((await response.text()).includes('sensitive'),false);
});
