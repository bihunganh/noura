import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createServer} from 'node:http';
import {gzipSync} from 'node:zlib';
import {createPhotoReadHandler,origin} from './handler.mjs';
const owner='00000000-0000-0000-0000-000000000001',photo='00000000-0000-0000-0000-000000000003';
const image=new Uint8Array([255,216,20,30,255,217]);
const digest=createHash('sha256').update(image).digest('hex');
const row={photo_id:photo,owner_id:owner,proof_scope:'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE',
 state:'ready',version:3,object_present:true,object_verified:true,writer_settled:true,delete_command:null,
 stored_bytes:image.length,content_sha256:digest};
function request(body={owner_id:owner,photo_id:photo},options={}) {
 return new Request(origin+'/functions/v1/noura-progress-photo-read', {method:'POST',
 headers:{authorization:'Bearer synthetic.user.jwt','content-type':'application/json'},body:JSON.stringify(body),...options});
}
function setup(edit=()=>{}) {
 const calls=[];
 const handler=createPhotoReadHandler({baseUrl:origin,publicKey:'public-synthetic',serviceKey:'server-only-synthetic',fetcher:async(url,options)=>{
  calls.push({url,options});assert.equal(options.redirect,'manual');assert.equal(options.cache,'no-store');assert.equal(options.credentials,'omit');
  const n=calls.length;const fake=await edit(n,url,options);if(fake)return fake;
  if(n===2){assert.match(url,/\/storage\/v1\/object\/authenticated\/progress-private\//);assert.equal(options.headers.Authorization,'Bearer server-only-synthetic');return new Response(image.slice(),{headers:{'content-type':'image/jpeg'}});}
  assert.equal(options.headers.Authorization,'Bearer synthetic.user.jwt');assert.equal(options.headers.apikey,'public-synthetic');
  assert.match(url,/\/rest\/v1\/rpc\/edge_photo_inspect$/);assert.deepEqual(JSON.parse(options.body),{p_photo:photo});
  return Response.json(row);
 }});return {handler,calls};
}
test('success rechecks same user/session/gate metadata around bounded admin read; never exposes credentials/URL',async()=>{
 const {handler,calls}=setup();const res=await handler(request());assert.equal(res.status,200);assert.equal(calls.length,3);
 assert.deepEqual(new Uint8Array(await res.arrayBuffer()),image);assert.equal(res.headers.get('cache-control'),'private, no-store, max-age=0');
 assert.equal(res.headers.get('cdn-cache-control'),'no-store');assert.equal(res.headers.get('x-noura-photo-sha256'),digest);
 assert.equal(res.headers.get('x-noura-photo-version'),'3');assert.equal(res.headers.has('location'),false);assert.equal(res.headers.has('set-cookie'),false);
});
for(const first of [null,{...row,owner_id:photo},{...row,state:'delete_pending'},{...row,object_verified:false},{...row,version:4}]){
 test('bad/unowned/unready first witness never gets privileged bytes '+JSON.stringify(first),async()=>{
  const {handler,calls}=setup(n=>n===1?Response.json(first):null);assert.equal((await handler(request())).status,403);assert.equal(calls.length,1);
 });
}
for(const at of [1,3]) test('revoked/closed/missing session at witness '+at+' returns no image',async()=>{
 const {handler,calls}=setup(n=>n===at?Response.json({raw:'private token must not escape'},{status:403}):null);
 const response=await handler(request());assert.equal(response.status,403);assert.equal(calls.length,at);
 assert.equal(await response.text(),'{"error":"Private photo unavailable"}');
});
for(const changed of [{...row,content_sha256:'a'.repeat(64)},{...row,stored_bytes:20},{...row,state:'deleted'}]){
 test('mid-read replacement/delete/metadata change fails closed '+JSON.stringify(changed),async()=>{
  const {handler,calls}=setup(n=>n===3?Response.json(changed):null);const response=await handler(request());assert.equal(response.status,403);assert.equal(calls.length,3);
 });
}
for(const bad of [new Response(image,{status:302,headers:{location:'https://example.invalid/private'}}),
 new Response(image,{headers:{'content-type':'image/jpeg','content-length':'5242881'}}),
 new Response(new Uint8Array([255,216,1,2,255,217]),{headers:{'content-type':'image/jpeg'}}),
 new Response(image,{headers:{'content-type':'image/png'}})]){
 test('hostile Storage response never returned '+bad.status+' '+JSON.stringify([...bad.headers]),async()=>{
  const {handler,calls}=setup(n=>n===2?bad:null);assert.equal((await handler(request())).status,403);assert.equal(calls.length,2);
 });
}
test('advertised short but chunked oversized body cancelled, no final witness',async()=>{
 const {handler,calls}=setup(n=>n===2?new Response(new ReadableStream({start(c){c.enqueue(new Uint8Array(5242881));c.close();}}),{headers:{'content-type':'image/jpeg'}}):null);
 assert.equal((await handler(request())).status,403);assert.equal(calls.length,2);
});
for(const body of [{photo_id:photo,owner_id:owner,url:'https://example.invalid'}, {photo_id:'../other',owner_id:owner},[],null]){
 test('malformed target/SSRF never dispatched '+JSON.stringify(body),async()=>{const {handler,calls}=setup();assert.equal((await handler(request(body))).status,403);assert.equal(calls.length,0);});
}
test('anonymous/wrong method/query/cookie/aborted request dispatches nothing',async()=>{
 for(const req of [request(undefined,{headers:{'content-type':'application/json'}}),new Request(origin+'/functions/v1/noura-progress-photo-read'),
 new Request(origin+'/functions/v1/noura-progress-photo-read?q=private',{method:'POST',headers:{authorization:'Bearer synthetic.user.jwt','content-type':'application/json'},body:'{}'}),
 request(undefined,{headers:{authorization:'Bearer synthetic.user.jwt','content-type':'application/json',cookie:'private'}})]) {
  const {handler,calls}=setup();assert.equal((await handler(req)).status,403);assert.equal(calls.length,0);
 }
 const {handler,calls}=setup();const c=new AbortController();c.abort();assert.equal((await handler(request(undefined,{signal:c.signal}))).status,403);assert.equal(calls.length,0);
});
test('revocation while a body is waiting cancels reader promptly',async()=>{
 const entered=Promise.withResolvers();const c=new AbortController();
 const {handler,calls}=setup(n=>n===2?new Response(new ReadableStream({start(){entered.resolve();}}),{headers:{'content-type':'image/jpeg'}}):null);
 const future=handler(request(undefined,{signal:c.signal}));await entered.promise;c.abort();
 assert.equal((await future).status,403);assert.equal(calls.length,2);
});
test('missing or cross-project server config stays closed',async()=>{
 for(const config of [{baseUrl:origin,publicKey:'x'},{baseUrl:'https://other.invalid',publicKey:'x',serviceKey:'y'}]){
  let count=0;const handler=createPhotoReadHandler({...config,fetcher:()=>{count++;throw Error('must not call');}});
  assert.equal((await handler(request())).status,503);assert.equal(count,0);
 }
});

test('diagnostics contain only fixed enums, never a parser error or response data',async()=>{
 const reports=[];
 const handler=createPhotoReadHandler({baseUrl:origin,publicKey:'public-synthetic',serviceKey:'server-only-synthetic',diagnostic:x=>reports.push(x),
  fetcher:async()=>new Response('private bearer must not be logged')});
 assert.equal((await handler(request())).status,403);
 assert.deepEqual(reports,[{stage:'witness_parse',code:'unavailable'}]);
});
test('unknown response encoding is classified without consuming or logging its body',async()=>{
 const reports=[];
 const handler=createPhotoReadHandler({baseUrl:origin,publicKey:'public-synthetic',serviceKey:'server-only-synthetic',diagnostic:x=>reports.push(x),
  fetcher:async()=>new Response('private',{headers:{'content-encoding':'unsupported'}})});
 assert.equal((await handler(request())).status,403);
 assert.deepEqual(reports,[{stage:'first_witness_body',code:'encoded_body'}]);
});
test('incoming set-cookie is rejected without logging its content',async()=>{
 const reports=[];
 const handler=createPhotoReadHandler({baseUrl:origin,publicKey:'public-synthetic',serviceKey:'server-only-synthetic',diagnostic:x=>reports.push(x),
  fetcher:async()=>{throw Error('must not fetch');}});
 const req=request(undefined,{headers:{authorization:'Bearer synthetic.user.jwt','content-type':'application/json','set-cookie':'never-log-this'}});
 assert.equal((await handler(req)).status,403);
 assert.deepEqual(reports,[{stage:'request',code:'cookie_header'}]);
});
test('trusted upstream cookies are discarded and never forwarded to client or later fetches',async()=>{
 const {handler,calls}=setup(n=>n===2?new Response(image,{headers:{'content-type':'image/jpeg','set-cookie':'never-forward-this'}}):Response.json(row,{headers:{'set-cookie':'never-forward-this'}}));
 const response=await handler(request());assert.equal(response.status,200);assert.equal(response.headers.has('set-cookie'),false);
 assert.ok(calls.every(x=>x.options.credentials==='omit' && !Object.keys(x.options.headers).some(k=>k.toLowerCase()==='cookie')));
 assert.deepEqual(new Uint8Array(await response.arrayBuffer()),image);
});
test('real native Fetch decoded gzip and wire length mismatch remain bounded with exact final SHA',async()=>{
 let requests=0;
 const server=createServer((req,res)=>{
  requests++;assert.equal(req.headers.cookie,undefined);
  const payload=req.url==='/rpc'?Buffer.from(JSON.stringify(row)):Buffer.from(image);
  const wire=gzipSync(payload);
  res.writeHead(200,{'Content-Type':req.url==='/rpc'?'application/json':'image/jpeg','Content-Encoding':'gzip','Content-Length':String(wire.length),'Set-Cookie':'synthetic-not-forwarded'});res.end(wire);
 });
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 try {
  const port=server.address().port;
  const handler=createPhotoReadHandler({baseUrl:origin,publicKey:'public-synthetic',serviceKey:'server-only-synthetic',fetcher:(url,options)=>{
   assert.ok(url.startsWith(origin));assert.equal(options.credentials,'omit');
   return fetch(`http://127.0.0.1:${port}/${url.includes('/rpc/')?'rpc':'object'}`,options);
  }});
  const response=await handler(request());assert.equal(response.status,200);assert.equal(requests,3);
  assert.deepEqual(new Uint8Array(await response.arrayBuffer()),image);assert.equal(response.headers.get('x-noura-photo-sha256'),digest);
  assert.equal(response.headers.has('set-cookie'),false);assert.equal(response.headers.has('content-encoding'),false);
 } finally {server.closeAllConnections();await new Promise(resolve=>server.close(resolve));}
});
test('decoded compressed body over limit fails even when advertised wire length is tiny',async()=>{
 const {handler,calls}=setup(n=>n===2?new Response(new Uint8Array(5242881),{headers:{'content-type':'image/jpeg','content-encoding':'gzip','content-length':'8'}}):null);
 assert.equal((await handler(request())).status,403);assert.equal(calls.length,2);
});
