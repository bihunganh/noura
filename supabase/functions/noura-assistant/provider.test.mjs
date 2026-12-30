import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createInference} from './provider.mjs';
test('interactions wire uses fixed endpoint, stateless schema, no user text',async()=>{
 let calls=0;
 const send=async(url,options)=>{
  calls++;assert.equal(url,'https://generativelanguage.googleapis.com/v1beta/interactions');
  const body=JSON.parse(options.body);assert.equal(body.store,false);
  assert.equal(body.input.endsWith('add meal'),true);
  assert.equal(body.response_format.mime_type,'application/json');
  return Response.json({status:'completed',steps:[{type:'model_output',content:[{type:'text',text:'{"intent":"food"}'}]}]});
 };
 const infer=createInference({send,key:'fixture-only',model:'gemini-3.5-flash-lite'});
 assert.deepEqual(await infer(['add','meal']),{version:1,intent:'food'});
 await assert.rejects(infer(['private prose']));assert.equal(calls,1);
});
test('no free text returned if JSON fails or contains authority',async()=>{
 for(const text of ['not json','{"intent":"food","owner":"A"}']){
  const infer=createInference({send:async()=>Response.json({status:'completed',steps:[{type:'model_output',content:[{type:'text',text}]}]}),key:'fixture-only',model:'gemini-3.5-flash-lite'});
  await assert.rejects(infer(['meal']));
 }
});
