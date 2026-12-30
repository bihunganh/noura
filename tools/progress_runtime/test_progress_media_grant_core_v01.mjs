import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createMediaGrantCore,parseGrantRequest,mediaGrantProtocol,createMediaGrantServerPorts,createMediaGrantHandler} from '../../supabase/proposals/progress_media_grant_core_v01.mjs';
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
const owner=id(1),session=id(2),photo=id(3),nonce=id(4);
const request=()=>({protocol:mediaGrantProtocol,photo_id:photo,expected_version:2,request_nonce:nonce});
const input=()=>({method:'POST',path:'/functions/v1/progress-media/grant',contentType:'application/json',authorization:'Bearer synthetic.jwt.signature',bodyText:JSON.stringify(request())});
function fixture(){
 const calls=[];let clock=0;let saved;
 const who=()=>({kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:owner,sessionId:session,jwtExpiresAt:4102444800,issuer:origin+'/auth/v1',audience:'authenticated',signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false});
 const decision=args=>({kind:'NOURA_MEDIA_READ_AUTHORIZATION_V1',ownerId:args.principal.ownerId,sessionId:args.principal.sessionId,photoId:args.photoId,version:args.expectedVersion,grantId:args.grantId,requestNonce:args.requestNonce,userEligible:true,sessionCurrent:true,profileEligible:true,photoState:'ready',ttlMs:60000,remainingMs:60000,objectKey:`${owner}/${photo}.jpg`,normalizationVersion:'noura-jpeg-stripped-v1',storedBytes:100,width:10,height:20,contentSha256:'a'.repeat(64),proofSha256:args.proofSha256});
 const ports={monotonicNow:()=>clock,verifyPrincipal:async()=>{calls.push('auth');return who();},mintGrant:async args=>{calls.push('mint');saved=args;return decision(args);},authorizeGrant:async args=>{calls.push('read-authorize');return decision(args);}};
 return {ports,calls,decision,who,setClock:v=>clock=v,getSaved:()=>saved};
}
test('grant issues secret once, DB sees hash only and no path/capability URL leaks',async()=>{
 const f=fixture(),r=await createMediaGrantCore(f.ports)(input());assert.equal(r.status,200);
 const body=JSON.parse(r.body),saved=f.getSaved();assert.match(body.grant_secret,/^[0-9a-f]{64}$/);assert.equal(saved.proofSha256,createHash('sha256').update(body.grant_secret).digest('hex'));assert.equal('secret' in saved,false);
 assert.deepEqual(f.calls,['auth','mint','auth','read-authorize']);assert.equal(body.owner_id,owner);assert.equal(body.photo_id,photo);assert.equal(body.version,2);assert.equal(body.remaining_ms,60000);
 assert.equal(r.body.includes('/storage/'),false);assert.equal(r.body.includes('objectKey'),false);assert.equal(r.headers['cache-control'],'no-store, private, max-age=0');
});
test('no default trusted ports or environment credential fallback',()=>assert.throws(()=>createMediaGrantCore({})));
for(const field of ['owner_id','session_id','grant_id','grant_secret','ttl','object_key','url'])test('client cannot supply authority '+field,async()=>{
 const f=fixture(),i=input();i.bodyText=JSON.stringify({...request(),[field]:'untrusted'});const r=await createMediaGrantCore(f.ports)(i);assert.equal(r.status,400);assert.equal(f.calls.length,0);
});
test('decoded duplicate JSON key is rejected before Auth',()=>{
 assert.throws(()=>parseGrantRequest(JSON.stringify(request()).replace('"photo_id":','"photo_id":"'+photo+'","photo_\\u0069d":')));
});
test('unverified identity cannot mint',async()=>{
 const f=fixture();f.ports.verifyPrincipal=async()=>({...f.who(),signatureVerified:false});assert.equal((await createMediaGrantCore(f.ports)(input())).status,401);assert.equal(f.getSaved(),undefined);
});
for(const field of ['ownerId','sessionId','photoId','version','proofSha256','normalizationVersion','photoState'])test('DB mint descriptor drift '+field+' denies publication',async()=>{
 const f=fixture();f.ports.mintGrant=async args=>({...f.decision(args),[field]:'wrong'});const r=await createMediaGrantCore(f.ports)(input());assert.equal(r.status,404);assert.equal(r.body.includes('grant_secret'),false);
});
test('final session revocation or changed version does not return capability',async()=>{
 const f=fixture();f.ports.authorizeGrant=async args=>({...f.decision(args),sessionCurrent:false});const r=await createMediaGrantCore(f.ports)(input());assert.equal(r.status,404);assert.equal(r.body.includes('grant_secret'),false);
});
test('full DB duration deducted; final bigger TTL cannot extend first budget',async()=>{
 const f=fixture();f.ports.mintGrant=async args=>{f.setClock(100);return {...f.decision(args),remainingMs:500};};
 f.ports.authorizeGrant=async args=>{f.setClock(300);return {...f.decision(args),remainingMs:60000};};
 const r=await createMediaGrantCore(f.ports)(input());assert.equal(JSON.parse(r.body).remaining_ms,200);
});
test('spent budget and uncertain mint never retry or expose raw errors',async()=>{
 for(const uncertain of [false,true]){
  const f=fixture();let count=0;f.ports.mintGrant=async args=>{count++;if(uncertain)throw new Error('SECRET_TOKEN');f.setClock(60001);return f.decision(args);};
  const r=await createMediaGrantCore(f.ports)(input());assert.notEqual(r.status,200);assert.equal(count,1);assert.equal(r.body.includes('SECRET'),false);assert.equal(r.body.includes('grant_secret'),false);
 }
});
test('aborted request has no later publication or further dispatch',async()=>{
 const f=fixture(),abort=new AbortController();abort.abort();const r=await createMediaGrantCore(f.ports)({...input(),signal:abort.signal});assert.equal(r.status,503);assert.equal(f.calls.length,0);
});
test('native handler refuses alternate route, GET and oversized body before ports',async()=>{
 const f=fixture(),handler=createMediaGrantHandler(f.ports);
 for(const req of [new Request(origin+'/functions/v1/progress-media/grant'),new Request(origin+'/functions/v1/progress-media/grant?secret=x',{method:'POST',headers:{'content-type':'application/json'},body:'{}'}),new Request(origin+'/functions/v1/progress-media/grant',{method:'POST',headers:{'content-type':'application/json'},body:'x'.repeat(4097)})])assert.notEqual((await handler(req)).status,200);
 assert.equal(f.calls.length,0);
});
test('service mint adapter has fixed RPC/delegated fields, no bearer secret or plaintext proof',async()=>{
 let seen;
 const ports=createMediaGrantServerPorts({publicKey:'sb_publishable_synthetic',serverKey:'sb_secret_synthetic',bucket:'progress-private',fetch:async(url,options)=>{
  seen={url,options};return new Response('null');
 }});
 const args={principal:{ownerId:owner,sessionId:session,jwtExpiresAt:4102444800},photoId:photo,expectedVersion:2,grantId:id(5),proofSha256:'a'.repeat(64),requestNonce:nonce,signal:new AbortController().signal};
 await ports.mintGrant(args);assert.equal(seen.url,origin+'/rest/v1/rpc/mint_progress_media_grant_v01');assert.equal(seen.options.headers.apikey,'sb_secret_synthetic');assert.equal(seen.options.headers.authorization,undefined);assert.equal(seen.options.redirect,'manual');assert.equal(JSON.parse(seen.options.body).p_jwt_exp,4102444800);assert.equal(seen.options.body.includes('grant_secret'),false);
});
