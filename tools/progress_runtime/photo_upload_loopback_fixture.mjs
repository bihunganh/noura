// TEST ONLY. Candidate HTTP adapter on loopback. Synthetic verifier/use case;
// not JWT, backend persistence, normalization or Storage acceptance evidence.
import assert from 'node:assert/strict';
import http from 'node:http';
import {Readable} from 'node:stream';
import {createProgressPhotoUploadRequestHandler} from '../../supabase/proposals/progress_photo_upload_http.mjs';
assert.equal(process.env.NOURA_PHOTO_SYNTHETIC_FIXTURE,'1');
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
let photoId=null,uploads=0;
const handler=createProgressPhotoUploadRequestHandler({verifyPrincipal:async({authorization})=>{assert.equal(authorization,'Bearer e30.e30.c2ln');return {kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:'00000000-0000-0000-0000-000000000001',sessionId:'00000000-0000-0000-0000-000000000002',jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};},admit:async()=>()=>{},useCase:{submitConfirmed:async input=>{assert.equal(uploads,0);uploads++;photoId=input.photoId;assert.deepEqual([...input.inputBytes],[137,80,78,71]);return {photoId,outcome:'UNRESOLVED'};},reconcile:async input=>{assert.equal(uploads,1);assert.equal(input.photoId,photoId);assert.equal(input.inputBytes,undefined);return {photoId,outcome:'APPLIED',version:3};}}});
const server=http.createServer(async(req,res)=>{
 const abort=new AbortController();req.on('aborted',()=>abort.abort());res.on('close',()=>{if(!res.writableEnded)abort.abort();});
 try {
  const request=new Request(origin+req.url,{method:req.method,headers:req.headers,body:Readable.toWeb(req),duplex:'half',signal:abort.signal});
  const result=await handler(request);res.writeHead(result.status,Object.fromEntries(result.headers));res.end(Buffer.from(await result.arrayBuffer()));
 }catch(_){res.writeHead(503,{'content-type':'application/json','cache-control':'no-store'});res.end('{"error":"synthetic_fixture_failed"}');}
});
server.listen(0,'127.0.0.1',()=>{process.stdout.write(JSON.stringify({port:server.address().port})+'\n');});
let stopping=false;
function stop(){if(stopping)return;stopping=true;server.close();server.closeAllConnections();}
process.stdin.on('data',stop);process.stdin.on('end',stop);setTimeout(stop,30000).unref();
