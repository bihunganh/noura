import assert from 'node:assert/strict';
import test from 'node:test';
import http from 'node:http'; import net from 'node:net';
import {readFileSync} from 'node:fs';
import {createPhotoEdgeRelay} from '../../supabase/media_host/edge_relay.mjs';
import {createMediaNodeEntry} from '../../supabase/media_host/node_entry.mjs';
import {createProgressPrivateRpcFetch} from '../../supabase/proposals/progress_media_private_rpc.mjs';
import {createLinuxPhotoNormalizer} from '../../supabase/media_host/linux_normalizer.mjs';
const nativeFetch=globalThis.fetch,connect=net.Socket.prototype.connect;
net.Socket.prototype.connect=function(...args){const v=Array.isArray(args[0])?args[0][0]:args[0];const h=typeof v==='object'?v.host:args[1];assert.equal(h,'127.0.0.1','NO_REMOTE_SOCKET');return connect.apply(this,args);};
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',upstream='https://media.fixture.invalid',prefix='/functions/v1/progress-media/';
const id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`,token='Bearer aaaa.bbbb.cccc';
const deferred=()=>{let resolve;const promise=new Promise(r=>{resolve=r;});return{promise,resolve};};
const flush=()=>new Promise(r=>setImmediate(r));
function headers(route){return {authorization:token,'content-type':['read','grant'].includes(route)?'application/json':'application/octet-stream',...(['read','grant'].includes(route)?{}:{'x-noura-photo-protocol':route.startsWith('delete')?'noura-progress-photo-delete-v1':'noura-progress-photo-upload-v1','x-noura-photo-id':id(1),'x-noura-request-id':id(2),'x-noura-user-confirmed':'true',...(route==='upload'?{'x-noura-photo-date':'2026-12-10','x-noura-timezone':'UTC','x-noura-preference-version':'1'}:{}),...(route.startsWith('delete')?{'x-noura-command-id':id(3),'x-noura-photo-version':'3'}:{})})};}
function request(route='upload',{body,extra={},signal,url=origin+prefix+route,method='POST'}={}){return new Request(url,{method,headers:{...headers(route),...extra},body:body??(route==='upload'?new Uint8Array([1,2,3]):['read','grant'].includes(route)?'{}':undefined),signal,duplex:'half'});}
const json=()=>new Response('{"synthetic_transport_ack":true}',{headers:{'content-type':'application/json'}});
function image(body=new Uint8Array([255,216,255,217]),ms=60000){return new Response(body,{headers:{'content-type':'image/jpeg','x-noura-media-protocol':'noura-progress-media-read-v1','x-noura-media-budget-ms':String(ms),'x-noura-request-nonce':id(2),'x-noura-photo-id':id(1),'x-noura-photo-version':'3'}});}
const consume=async r=>{const b=await r.arrayBuffer();return b;};
test('Edge module has no constructor IO; default gate closed before dispatch',async()=>{
  let calls=0;const f=createPhotoEdgeRelay({upstreamOrigin:upstream,fetch:async()=>{calls++;return json();}});
  for(const route of ['read','grant','upload','reconcile','delete','delete-status']){const r=await f(request(route));assert.equal(r.status,503);await consume(r);}assert.equal(calls,0);
});
for(const route of ['read','grant','upload','reconcile','delete','delete-status'])test('Edge preserves fixed route/protocol but strips untrusted forwarding headers: '+route,async()=>{
  let calls=0;const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async(url,o)=>{
    calls++;assert.equal(url,upstream+prefix+route);assert.equal(o.headers.get('authorization'),token);assert.equal(o.headers.get('x-forwarded-host'),null);assert.equal(o.headers.get('cookie'),null);assert.equal(o.headers.get('apikey'),null);assert.equal(o.redirect,'manual');assert.equal(o.cache,'no-store');if(o.body)await new Response(o.body).arrayBuffer();return route==='read'?image():json();
  }});
  const r=await relay(request(route,{extra:{'x-forwarded-host':'evil.invalid',cookie:'private=1',apikey:'not-forwarded'}}));assert.equal(r.status,200);assert.match(r.headers.get('cache-control'),/no-store/);if(route==='read')assert.equal(r.headers.get('x-noura-photo-version'),'3');await consume(r);assert.equal(calls,1);
});
test('Edge rejects worker/unknown/foreign/query/method/header injection without fetch',async()=>{
  let calls=0;const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async()=>{calls++;return json();}});
  for(const r of [request('erase-once'),request('upload',{url:'https://other.invalid'+prefix+'upload'}),request('upload',{url:origin+prefix+'upload?role=x'}),request('upload',{method:'PUT'}),request('upload',{extra:{'x-noura-database-role':'postgres'}}),request('upload',{extra:{'content-encoding':'gzip'}})]){const v=await relay(r);assert.notEqual(v.status,200);await consume(v);}assert.equal(calls,0);
});
test('10MiB exact upload streams to EOF; 10MiB+1 declared fails before fetch',async()=>{
  let bytes=0,calls=0;const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async(_,o)=>{calls++;bytes=(await new Response(o.body).arrayBuffer()).byteLength;return json();}});
  const r=await relay(request('upload',{body:new Uint8Array(10485760),extra:{'content-length':'10485760'}}));assert.equal(r.status,200);await consume(r);assert.equal(bytes,10485760);
  const denied=await relay(request('upload',{body:new Uint8Array(1),extra:{'content-length':'10485761'}}));assert.equal(denied.status,413);await consume(denied);assert.equal(calls,1);
});
test('chunked oversize errors rather than EOF; no synthetic upstream ACK accepted',async()=>{
  let eof=false,pulls=0;const body=new ReadableStream({pull(c){if(pulls++===0)c.enqueue(new Uint8Array(10485760));else{c.enqueue(new Uint8Array(1));c.close();}}},{highWaterMark:0});
  const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async(_,o)=>{await new Response(o.body).arrayBuffer();eof=true;return json();}});
  const r=await relay(request('upload',{body}));assert.notEqual(r.status,200);await consume(r);assert.equal(eof,false);
});
test('no early200 while request body is unread',async()=>{
  const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async()=>json()});const r=await relay(request());assert.equal(r.status,503);await consume(r);
});
test('request cancellation interrupts pending upload stream without retry',async()=>{
  const entered=deferred(),abort=new AbortController();let cancelled=0,calls=0;
  const body=new ReadableStream({pull(c){entered.resolve();c.enqueue(new Uint8Array([1]));return new Promise(()=>{});},cancel(){cancelled++;}},{highWaterMark:0});
  const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async(_,o)=>{calls++;await new Response(o.body).arrayBuffer();return json();}});
  const pending=relay(request('upload',{body,signal:abort.signal}));await entered.promise;abort.abort();const r=await pending;assert.equal(r.status,503);await consume(r);assert.equal(calls,1);assert.equal(cancelled,1);
});
test('response cancellation revokes stream and cancels private upstream body',async()=>{
  let cancelled=0;const abort=new AbortController();const body=new ReadableStream({pull(c){c.enqueue(new Uint8Array([255]));},cancel(){cancelled++;}},{highWaterMark:0});
  const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async(_,o)=>{await new Response(o.body).arrayBuffer();return image(body);}});
  const r=await relay(request('read',{signal:abort.signal})),reader=r.body.getReader();await reader.read();abort.abort();await assert.rejects(reader.read());assert.equal(cancelled,1);
});
test('whole15s timeout returns promptly even if upstream ignores abort; late body discarded',async t=>{
  t.mock.timers.enable({apis:['setTimeout']});const entered=deferred(),done=deferred();let cancelled=0,calls=0;
  const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async()=>{calls++;entered.resolve();return done.promise;}});
  const pending=relay(request());await entered.promise;t.mock.timers.tick(15000);const r=await pending;assert.equal(r.status,503);await consume(r);
  done.resolve(new Response(new ReadableStream({cancel(){cancelled++;}}),{headers:{'content-type':'application/json'}}));await flush();assert.equal(cancelled,1);assert.equal(calls,1);
});
test('read budget and monotonic reversal cannot renew streamed image validity',async()=>{
  let now=0;const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,monotonicNow:()=>now,fetch:async(_,o)=>{await new Response(o.body).arrayBuffer();return image(undefined,10);}});
  const r=await relay(request('read'));assert.equal(r.status,200);now=11;await assert.rejects(r.arrayBuffer());
  now=20;const other=await relay(request('read'));now=19;await assert.rejects(other.arrayBuffer());
});
test('upstream raw errors/redirect/cookie never cross relay',async()=>{
  for(const make of [()=>new Response('RAW SECRET',{status:500}),()=>new Response('RAW SECRET',{status:302,headers:{location:'https://evil.invalid'}}),()=>new Response('RAW SECRET',{headers:{'content-type':'application/json','set-cookie':'secret=raw'}})]){
    const relay=createPhotoEdgeRelay({upstreamOrigin:upstream,isEnabled:()=>true,fetch:async()=>make()}),r=await relay(request('read'));assert.equal(r.status,503);assert.deepEqual(await r.json(),{error:'private_media_unavailable'});
  }
});
test('Node loopback entry canonicalizes origin and rejects unknown worker route',async()=>{
  let calls=0;const entry=createMediaNodeEntry({isEnabled:()=>true,handle:async req=>{calls++;assert.equal(new URL(req.url).origin,origin);assert.equal(req.headers.get('x-forwarded-host'),null);await req.arrayBuffer();return json();}}),address=await entry.listenLoopback();
  try{
    const r=await nativeFetch(`http://127.0.0.1:${address.port}`+prefix+'upload',{method:'POST',headers:{...headers('upload'),'x-forwarded-host':'evil.invalid'},body:new Uint8Array([1,2,3])});assert.equal(r.status,200);await consume(r);
    const denied=await nativeFetch(`http://127.0.0.1:${address.port}`+prefix+'erase-once',{method:'POST'});assert.equal(denied.status,404);await consume(denied);assert.equal(calls,1);
  }finally{await entry.close();}
});
test('Node closed entry performs no service/Auth call; duplicate auth rejected',async()=>{
  let calls=0;const closed=createMediaNodeEntry({handle:async()=>{calls++;return json();}}),a=await closed.listenLoopback();
  try{const r=await nativeFetch(`http://127.0.0.1:${a.port}`+prefix+'upload',{method:'POST',headers:headers('upload'),body:new Uint8Array([1])});assert.equal(r.status,503);await consume(r);assert.equal(calls,0);}finally{await closed.close();}
  const open=createMediaNodeEntry({isEnabled:()=>true,handle:async()=>{calls++;return json();}}),b=await open.listenLoopback();
  try{
    const status=await new Promise((resolve,reject)=>{const req=http.request({host:'127.0.0.1',port:b.port,path:prefix+'upload',method:'POST',headers:['Authorization',token,'Authorization',token,'Content-Type','application/octet-stream']},res=>{res.resume();res.once('end',()=>resolve(res.statusCode));});req.on('error',reject);req.end();});assert.equal(status,400);assert.equal(calls,0);
  }finally{await open.close();}
});
test('deployment reference keeps verify_jwt=true, no implicit worker exposure',()=>{
  const text=readFileSync(new URL('../../supabase/media_host/edge-function.config.toml',import.meta.url),'utf8');assert.match(text,/verify_jwt\s*=\s*true/);assert.ok(!text.includes('verify_jwt = false'));
});
test('dedicated bridge authority also forbids gateway physical delete and worker upload/Auth',async()=>{
  let sends=0;const url=origin+'/storage/v1/object/progress-private/'+id(1)+'/'+id(2)+'.jpg';
  for(const [role,method,path] of [['noura_media_gateway_runtime','DELETE',url],['noura_media_erasure_runtime','POST',url],['noura_media_erasure_runtime','GET',origin+'/auth/v1/user']]){
    const wire=createProgressPrivateRpcFetch({databaseRole:role,serverKey:'sb_secret_SYNTHETIC',isEnabled:()=>true,connect:()=>assert.fail(),fetch:()=>{sends++;assert.fail();}});
    await assert.rejects(wire(path,{method,signal:new AbortController().signal}));
  }assert.equal(sends,0);
});
test('Linux capsule port stays closed without file/process IO; Windows never executes Linux',async()=>{
  const normalize=createLinuxPhotoNormalizer({capsuleRoot:process.cwd(),capsuleSha256:'a'.repeat(64)});
  await assert.rejects(normalize({inputBytes:new Uint8Array([1]),signal:new AbortController().signal}),{message:'PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE'});
  if(process.platform!=='linux')await assert.rejects(createLinuxPhotoNormalizer({capsuleRoot:process.cwd(),capsuleSha256:'a'.repeat(64),isEnabled:()=>true})({inputBytes:new Uint8Array([1]),signal:new AbortController().signal}));
});
