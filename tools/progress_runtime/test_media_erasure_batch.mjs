import test from 'node:test';
import assert from 'node:assert/strict';
import {runPhotoErasureBatch} from '../../supabase/media_host/photo_erasure_batch.mjs';
const id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const job=n=>({ownerId:id(n),photoId:id(n+10),commandId:id(n+20),requestedAt:'2026-12-10T00:00:00.123456+00:00'});
const signal=()=>new AbortController().signal;
function config(patch={}){return {authority:{listJobs:async()=>[job(1)]},service:{eraseOnce:async()=>({outcome:'DELETE_PENDING',reason:'WRITER_UNSETTLED'}),reconcileErasure:async()=>({outcome:'DELETE_PENDING',reason:'ABSENCE_UNCONFIRMED'})},signal:signal(),isEnabled:()=>true,...patch};}
test('batch closed by default, finite bounds fail before discovery',async()=>{
  let calls=0;const c=config({authority:{listJobs:async()=>{calls++;return[];}}});
  await assert.rejects(runPhotoErasureBatch({...c,isEnabled:undefined}));
  for(const p of [{maxJobs:5},{maxPages:3},{budgetMs:60001},{mode:'retry'}])await assert.rejects(runPhotoErasureBatch({...c,...p}));assert.equal(calls,0);
});
test('finite DB source binds owner and same intent, preserves microsecond cursor',async()=>{
  const jobs=[job(1),job(2),job(3)],seen=[],pages=[];
  const c=config({maxJobs:2,maxPages:2,authority:{listJobs:async x=>{pages.push(x);return [jobs[pages.length-1]];}},service:{eraseOnce:async x=>{seen.push(x);return {outcome:'DELETE_PENDING',reason:'WRITER_UNSETTLED'};},reconcileErasure:async()=>assert.fail()}});
  const r=await runPhotoErasureBatch(c);assert.equal(r.attempted,2);assert.equal(pages.length,2);assert.deepEqual(pages[1].after,{photoId:jobs[0].photoId,requestedAt:jobs[0].requestedAt});
  assert.deepEqual(seen.map(({ownerId,photoId,commandId})=>({ownerId,photoId,commandId})),jobs.slice(0,2).map(({ownerId,photoId,commandId})=>({ownerId,photoId,commandId})));
  assert.ok(r.results.every(x=>x.outcome==='DELETE_PENDING'&&x.reason==='WRITER_UNSETTLED'));
});
test('unknown dispatch ACK stays pending; separate reconciliation uses original intent only',async()=>{
  let sends=0,lookups=0;const j=job(1),c=config({service:{eraseOnce:async x=>{assert.equal(x.commandId,j.commandId);sends++;throw Error('ACK_LOST');},reconcileErasure:async x=>{lookups++;assert.equal(x.commandId,j.commandId);return {outcome:'DELETE_PENDING',reason:'ABSENCE_UNCONFIRMED'};}}});
  const first=await runPhotoErasureBatch(c);assert.equal(first.results[0].reason,'OUTCOME_UNCONFIRMED');
  const second=await runPhotoErasureBatch({...c,mode:'reconcile'});assert.equal(second.results[0].outcome,'DELETE_PENDING');assert.equal(sends,1);assert.equal(lookups,1);
});
test('only matching trusted service DELETED survives; null/wrong/version remain pending',async()=>{
  for(const answer of [null,{outcome:'DELETED',photoId:id(99),version:3},{outcome:'DELETED',photoId:job(1).photoId,version:2},{outcome:'DELETED',photoId:job(1).photoId,version:3}]){
    const c=config();c.service.eraseOnce=async()=>answer;const r=await runPhotoErasureBatch(c);assert.equal(r.results[0].outcome,answer?.version===3&&answer.photoId===job(1).photoId?'DELETED':'DELETE_PENDING');
  }
});
test('cancellation during dispatch records pending and never starts next DB job',async()=>{
  const a=new AbortController();let calls=0;const c=config({signal:a.signal,authority:{listJobs:async()=>[job(1),job(2)]}});
  c.service.eraseOnce=async()=>{calls++;a.abort();return new Promise(()=>{});};const r=await runPhotoErasureBatch(c);assert.equal(r.attempted,1);assert.equal(r.stopped,true);assert.equal(r.results[0].outcome,'DELETE_PENDING');assert.equal(calls,1);
});
test('fake deadline bounds noncooperative writer; late applied result cannot replace pending',async t=>{
  t.mock.timers.enable({apis:['setTimeout']});let entered,done;const started=new Promise(r=>entered=r),pending=new Promise(r=>done=r),c=config({budgetMs:50});c.service.eraseOnce=async()=>{entered();return pending;};
  const run=runPhotoErasureBatch(c);await started;t.mock.timers.tick(50);const r=await run;assert.equal(r.stopped,true);assert.equal(r.results[0].outcome,'DELETE_PENDING');done({outcome:'DELETED',photoId:job(1).photoId,version:3});await Promise.resolve();assert.equal(r.results[0].outcome,'DELETE_PENDING');
});
