// Synthetic policy/byte framing tests only. No JWT, DB, Storage or HTTP listener.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPrivateMediaReadCore,parseMediaReadBody,mediaReadProtocol,normalizedPhotoVersion} from '../../supabase/proposals/progress_media_read_core_v01.mjs';

const owner='618d36e7-fbef-4ae2-91f4-48f05e3e9a1e';
const other='5effae06-c2c7-4d3a-b9fe-bec8f25ee050';
const session='00000000-0000-0000-0000-000000000001';
const photo='00000000-0000-0000-0000-000000000002';
const grant='00000000-0000-0000-0000-000000000003';
const nonce='00000000-0000-0000-0000-000000000004';
const secret='ab'.repeat(32);
const digest=x=>createHash('sha256').update(x).digest('hex');
// SOI/EOI framing, not a valid decoded JPEG or normalization/EXIF proof.
const jpeg=()=>Uint8Array.from([255,216,1,2,255,217]);
const body=()=>({protocol:mediaReadProtocol,photo_id:photo,expected_version:1,
  grant_id:grant,grant_secret:secret,request_nonce:nonce});
const input=()=>({method:'POST',path:'/functions/v1/progress-media/read',contentType:'application/json',
  authorization:'Bearer synthetic.jwt.signature',bodyText:JSON.stringify(body())});
const identity=()=>({kind:'VERIFIED_NOURA_PRINCIPAL_V1',ownerId:owner,sessionId:session,
  issuer:'https://wuhxwgbhioooibquvbrt.supabase.co/auth/v1',audience:'authenticated',
  signatureVerified:true,expiryVerified:true,userEligible:true,anonymous:false,jwtExpiresAt:4102444800});
const authorization=()=>({kind:'NOURA_MEDIA_READ_AUTHORIZATION_V1',ownerId:owner,sessionId:session,
  photoId:photo,version:1,grantId:grant,requestNonce:nonce,userEligible:true,sessionCurrent:true,profileEligible:true,
  photoState:'ready',ttlMs:60000,remainingMs:60000,proofSha256:digest(secret),
  objectKey:`${owner}/${photo}.jpg`,normalizationVersion:normalizedPhotoVersion,
  storedBytes:6,width:8,height:8,contentSha256:digest(jpeg())});

function fixture() {
  const seen=[];const transferred=[];let clock=0;
  const ports={monotonicNow:()=>clock,
    verifyPrincipal:async()=>{seen.push('verify');return identity();},
    authorizeGrant:async(args)=>{seen.push('authorize');assert.equal(args.principal.ownerId,owner);
      assert.equal(args.principal.jwtExpiresAt,4102444800);
      assert.equal(args.proofSha256,digest(secret));assert.equal(args.photoId,photo);
      assert.equal('grantSecret' in args,false);return authorization();},
    readNormalizedObject:async({descriptor})=>{seen.push('object');
      assert.equal(descriptor.objectKey,`${owner}/${photo}.jpg`);
      const b=jpeg();transferred.push(b);return b;}};
  return {ports,seen,transferred,setClock:v=>{clock=v;}};
}

test('mandatory trusted adapters have no default fake or credential fallback',()=>{
  assert.throws(()=>createPrivateMediaReadCore({}),/MEDIA_SERVER_PORTS_REQUIRED/);
});

test('two fresh authorization checks; exact bounded bytes, no-store and no paths/secrets',async()=>{
  const f=fixture();const core=createPrivateMediaReadCore(f.ports);
  const r=await core(input());assert.equal(r.status,200);assert.deepEqual(r.body,jpeg());
  assert.deepEqual(f.seen,['verify','authorize','object','verify','authorize']);
  assert.ok(f.transferred.every(b=>b.every(x=>x===0)));
  assert.equal(r.headers['cache-control'],'no-store, private, max-age=0');
  assert.equal(r.headers['vary'],'Authorization');assert.equal(r.headers['x-noura-request-nonce'],nonce);
  assert.equal(r.headers['x-noura-photo-version'],'1');
  assert.equal(JSON.stringify(r).includes(secret),false);
  assert.equal(JSON.stringify(r).includes(`${owner}/`),false);
  assert.equal(Object.keys(r.headers).some(x=>/url|location|cookie/i.test(x)),false);
  await core(input());assert.equal(f.seen.filter(x=>x==='verify').length,4);
});

for (const field of ['owner_id','bucket','object_key','url','ttl_ms','clock','service_role']) {
  test(`client cannot add authority field ${field}`,async()=>{
    const f=fixture(),i=input();i.bodyText=JSON.stringify({...body(),[field]:'forbidden'});
    const r=await createPrivateMediaReadCore(f.ports)(i);
    assert.equal(r.status,400);assert.deepEqual(f.seen,[]);
  });
}

test('strict flat JSON rejects duplicates, escaped duplicates, trailing input and nested objects',()=>{
  const valid=JSON.stringify(body());
  for (const bad of [valid.replace('"protocol":','"protocol":"duplicate","protocol":'),
    valid.replace('"protocol":','"\\u0070rotocol":"duplicate","protocol":'),
    valid+'{}','\u00a0'+valid,valid.replace('"expected_version":1','"expected_version":{}'),
    valid.slice(0,-1)+',}',JSON.stringify({...body(),grant_secret:'not-a-proof'}),
    JSON.stringify({...body(),expected_version:0}),'x'.repeat(4097)]) {
    assert.throws(()=>parseMediaReadBody(bad));
  }
  assert.equal(parseMediaReadBody(' \r\n'+valid+'\t').photo_id,photo);
});

for (const [key,value] of [['signatureVerified',false],['expiryVerified',false],['userEligible',false],['jwtExpiresAt',0],
  ['anonymous',true],['issuer','https://other.invalid/auth/v1'],['audience','service_role']]) {
  test(`unverified/ineligible principal ${key} cannot reach object store`,async()=>{
    const f=fixture();f.ports.verifyPrincipal=async()=>({...identity(),[key]:value});
    const r=await createPrivateMediaReadCore(f.ports)(input());
    assert.equal(r.status,401);assert.equal(f.seen.includes('object'),false);
  });
}

for (const [key,value] of [['ownerId',other],['sessionId',grant],['photoId',nonce],['version',2],
  ['grantId',nonce],['requestNonce',photo],['proofSha256','00'.repeat(32)],['userEligible',false],['sessionCurrent',false],
  ['profileEligible',false],['photoState','delete_pending'],['photoState','deleted'],['photoState','processing'],
  ['ttlMs',60001],['remainingMs',0],['remainingMs',60001],['objectKey',`${other}/${photo}.jpg`],
  ['objectKey','https://attacker.invalid/object'],['normalizationVersion','client-claimed'],
  ['storedBytes',5242881],['width',2049],['height',0]]) {
  test(`grant/photo guard denies ${key}=${value}`,async()=>{
    const f=fixture();f.ports.authorizeGrant=async()=>({...authorization(),[key]:value});
    const r=await createPrivateMediaReadCore(f.ports)(input());
    assert.equal(r.status,404);assert.equal(f.seen.includes('object'),false);
  });
}

test('same generic denial for wrong owner and missing photo, no enumeration body',async()=>{
  const f=fixture();f.ports.authorizeGrant=async()=>null;
  const missing=await createPrivateMediaReadCore(f.ports)(input());
  f.ports.authorizeGrant=async()=>({...authorization(),ownerId:other});
  const foreign=await createPrivateMediaReadCore(f.ports)(input());
  assert.equal(foreign.status,missing.status);assert.equal(foreign.body,missing.body);
});

for (const mutation of ['owner','session','expiry','user','profile','state','version','digest','proof']) {
  test(`final guard catches ${mutation} change during object fetch`,async()=>{
    const f=fixture();let reads=0,checks=0;
    f.ports.verifyPrincipal=async()=>({...identity(),...(++checks===2 && mutation==='owner'?{ownerId:other}:{}),
      ...(checks===2 && mutation==='session'?{sessionId:grant}:{}),
      ...(checks===2 && mutation==='expiry'?{jwtExpiresAt:4102444801}:{})});
    f.ports.authorizeGrant=async()=>({...authorization(),...(++reads===2?{
      ...(mutation==='user'?{userEligible:false}:{}),...(mutation==='profile'?{profileEligible:false}:{}),...(mutation==='state'?{photoState:'delete_pending'}:{}),
      ...(mutation==='version'?{version:2}:{}),...(mutation==='digest'?{contentSha256:'ff'.repeat(32)}:{}),
      ...(mutation==='proof'?{proofSha256:'00'.repeat(32)}:{})}: {})});
    const r=await createPrivateMediaReadCore(f.ports)(input());assert.notEqual(r.status,200);
    assert.ok(f.transferred.every(b=>b.every(x=>x===0)));
  });
}

test('deadline never extended by a later larger remaining value; no wall-clock comparison',async()=>{
  const f=fixture();let count=0;
  f.ports.authorizeGrant=async()=>({...authorization(),remainingMs:++count===1?100:60000});
  const original=f.ports.readNormalizedObject;
  f.ports.readNormalizedObject=async(args)=>{const b=await original(args);f.setClock(101);return b;};
  const r=await createPrivateMediaReadCore(f.ports)(input());assert.equal(r.status,404);
  assert.ok(f.transferred[0].every(x=>x===0));
});

test('digest, actual size and JPEG framing are checked before publishing',async()=>{
  for (const b of [Uint8Array.from([255,216,3,4,255,217]),jpeg().slice(0,4),Uint8Array.from([1,2,3,4,5,6])]) {
    const f=fixture();f.ports.readNormalizedObject=async()=>b;
    const r=await createPrivateMediaReadCore(f.ports)(input());assert.equal(r.status,404);
    assert.ok(b.every(x=>x===0));
  }
});

test('error object is never formatted or returned',async()=>{
  const f=fixture();f.ports.authorizeGrant=async()=>{throw {toString(){throw Error('SECRET');}};};
  const r=await createPrivateMediaReadCore(f.ports)(input());assert.equal(r.status,503);
  assert.equal(r.body,'{"error":"private_media_unavailable"}');
});

test('abort while owned object read is pending clears its late payload, no publish/retry',async()=>{
  const f=fixture();let release,entered;
  const started=new Promise(resolve=>{entered=resolve;});
  const later=new Promise(resolve=>{release=resolve;});
  f.ports.readNormalizedObject=async()=>{f.seen.push('object');entered();return later;};
  const abort=new AbortController(),i={...input(),signal:abort.signal};
  const response=createPrivateMediaReadCore(f.ports)(i);await started;abort.abort();
  assert.equal((await response).status,503);
  const bytes=jpeg();release(bytes);await later;await new Promise(resolve=>queueMicrotask(resolve));
  assert.ok(bytes.every(x=>x===0));assert.equal(f.seen.filter(x=>x==='object').length,1);
});

test('wrong method/path/no bearer rejected without verifier/store',async()=>{
  for (const patch of [{method:'GET'},{path:'/storage/v1/object/sign/x'},{authorization:''},
    {path:'/functions/v1/progress-media/read?token=secret'},{contentType:'text/plain'}]) {
    const f=fixture();const r=await createPrivateMediaReadCore(f.ports)({...input(),...patch});
    assert.notEqual(r.status,200);assert.deepEqual(f.seen,[]);
  }
});

test('monotonic regression fails closed and clears a transferred buffer',async()=>{
  const f=fixture();f.setClock(10);const original=f.ports.readNormalizedObject;
  f.ports.readNormalizedObject=async(args)=>{const b=await original(args);f.setClock(0);return b;};
  const r=await createPrivateMediaReadCore(f.ports)(input());
  assert.equal(r.status,503);assert.ok(f.transferred[0].every(x=>x===0));
});

test('already aborted caller never invokes trusted verifier or storage port',async()=>{
  const f=fixture(),stop=new AbortController();stop.abort();
  const r=await createPrivateMediaReadCore(f.ports)({...input(),signal:stop.signal});
  assert.equal(r.status,503);assert.deepEqual(f.seen,[]);
});
