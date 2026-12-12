// Test process only: explicitly synthetic, loopback listener, RAM metadata.
import http from 'node:http';import readline from 'node:readline';
import net from 'node:net';import tls from 'node:tls';import dns from 'node:dns';
import {createProgressPhotoDeleteRequestHandler,createProgressPhotoErasureClientPorts} from '../../supabase/proposals/progress_photo_erasure_client_http.mjs';
if(process.argv[2]!=='--synthetic-local')throw new Error('SYNTHETIC_TEST_ONLY');
const forbidden=()=>{throw new Error('NO_OUTBOUND_NETWORK');};net.connect=forbidden;net.createConnection=forbidden;tls.connect=forbidden;globalThis.fetch=forbidden;
// Node's listener resolves even literal IPs through lookup. Resolve ONLY the
// known listener address locally, without DNS; every outbound connect is denied.
dns.lookup=(host,options,callback)=>{if(host!=='127.0.0.1')forbidden();const cb=typeof options==='function'?options:callback;queueMicrotask(()=>cb(null,'127.0.0.1',4));};
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',uid=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const principal={kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:uid(1),sessionId:uid(2),jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false};
let row=null,lose=true,requests=0,lookups=0;
const fetch=async(url,o)=>{
 const b=JSON.parse(o.body);if(b.p_owner!==principal.ownerId||b.p_session!==principal.sessionId)throw new Error('BAD_ACTOR');let result=null;
 if(url===origin+'/rest/v1/rpc/request_progress_photo_erasure'){
  requests++;if(row!==null)throw new Error('NO_REPLAY');row={photo:b.p_photo,command:b.p_command,expected:b.p_expected_version,state:'delete_pending'};
  result={owner_id:principal.ownerId,photo_id:row.photo,command_id:row.command,tombstone_version:row.expected+1,state:row.state};
 }else if(url===origin+'/rest/v1/rpc/lookup_progress_photo_erasure_for_actor'){
  lookups++;if(row&&row.photo===b.p_photo&&row.command===b.p_command&&row.expected===b.p_expected_version)result={kind:'NOURA_PHOTO_ERASURE_LOOKUP_V1',owner_id:principal.ownerId,photo_id:row.photo,command_id:row.command,expected_version:row.expected,state:row.state,version:row.expected+(row.state==='deleted'?2:1),absence_verified:row.state==='deleted'};
 }else throw new Error('NO_WORKER_STORAGE_OR_AUTH_ROUTE');
 return new Response(JSON.stringify(result),{headers:{'content-type':'application/json'}});
};
const handler=createProgressPhotoDeleteRequestHandler({verifyPrincipal:async()=>principal,admit:async()=>()=>{},portsFor:p=>createProgressPhotoErasureClientPorts({fetch,serverKey:'sb_secret_SYNTHETIC',principal:p})});
const server=http.createServer(async(req,res)=>{try{
 const chunks=[];for await(const chunk of req){chunks.push(chunk);if(chunks.reduce((n,c)=>n+c.length,0)>1)throw new Error('EMPTY_ONLY');}
 const body=Buffer.concat(chunks);const result=await handler(new Request(origin+req.url,{method:req.method,headers:req.headers,...(body.length?{body}:{} )}));
 if(req.url==='/functions/v1/progress-media/delete'&&lose){lose=false;res.destroy();return;}
 res.writeHead(result.status,Object.fromEntries(result.headers));res.end(Buffer.from(await result.arrayBuffer()));
 }catch(_){res.writeHead(503,{'content-type':'application/json','cache-control':'no-store'});res.end('{"error":"synthetic_unavailable"}');}});
await new Promise(r=>server.listen(0,'127.0.0.1',r));console.log(JSON.stringify({kind:'SYNTHETIC_READY',port:server.address().port}));
const lines=readline.createInterface({input:process.stdin});for await(const line of lines){
 if(line==='complete'){if(row)row.state='deleted';console.log(JSON.stringify({kind:'SYNTHETIC_COMPLETED'}));}
 else if(line==='stats')console.log(JSON.stringify({kind:'SYNTHETIC_STATS',requests,lookups,worker_calls:0,DEV_Auth_Storage_calls:0,command:row?.command}));
 else if(line==='stop')break;
 else throw new Error('UNKNOWN_CONTROL');
}
await new Promise(r=>server.close(r));
