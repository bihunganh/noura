import assert from 'node:assert/strict';
import test from 'node:test';
import net from 'node:net'; import tls from 'node:tls'; import dns from 'node:dns';
import {createProgressPrivateRpcFetch} from '../../supabase/proposals/progress_media_private_rpc.mjs';
import {createProgressPhotoWriteRequestHandler} from '../../supabase/proposals/progress_photo_write_server.mjs';
const no=()=>{throw new Error('NO_NETWORK');};net.connect=no;net.createConnection=no;tls.connect=no;dns.lookup=no;globalThis.fetch=no;
const origin='https://wuhxwgbhioooibquvbrt.supabase.co',id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const owner=id(1),session=id(2),photo=id(3),command=id(4),key='sb_secret_SYNTHETIC';
const actor={p_owner:owner,p_session:session,p_exp:4102444800,p_photo:photo,p_expected_version:3,p_command:command};
function fixture(mode='null'){
  const state={sql:[],releases:[],auth:0};
  const job={kind:'NOURA_PHOTO_ERASURE_LOOKUP_V1',owner_id:owner,photo_id:photo,command_id:command,expected_version:3,state:mode==='pending'?'delete_pending':'deleted',version:mode==='pending'?4:5,absence_verified:mode!=='pending'&&mode!=='bad-proof'};
  const fetch=async(url)=>{assert.equal(url,origin+'/auth/v1/user');state.auth++;return new Response(JSON.stringify({id:owner,is_anonymous:false}),{headers:{'content-type':'application/json'}});};
  const wire=createProgressPrivateRpcFetch({fetch,serverKey:key,isEnabled:()=>true,connect:async()=>({
    release:destroy=>state.releases.push(destroy),query:async q=>{
      state.sql.push(q.text);
      if(!q.text.startsWith('SELECT '))return {};
      if(mode==='error')throw new Error('RAW DB SECRET');
      const result=mode==='null'?null:JSON.stringify(job);
      return {rowCount:mode==='zero'?0:mode==='two'?2:1,rows:mode==='zero'?[]:mode==='two'?[{result},{result}]:[{result,...(mode==='shape'?{extra:1}:{})}]};
    },
  })});
  const request=()=>{
    const bearer='Bearer '+Buffer.from('{"alg":"HS256"}').toString('base64url')+'.'+Buffer.from(JSON.stringify({sub:owner,session_id:session,exp:4102444800,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',is_anonymous:false})).toString('base64url')+'.c2ln';
    return new Request(origin+'/functions/v1/progress-media/delete-status',{method:'POST',headers:{authorization:bearer,'content-type':'application/octet-stream','x-noura-photo-protocol':'noura-progress-photo-delete-v1','x-noura-photo-id':photo,'x-noura-photo-version':'3','x-noura-command-id':command,'x-noura-request-id':id(5),'x-noura-user-confirmed':'true'}});
  };
  const handler=createProgressPhotoWriteRequestHandler({fetch:wire,serverKey:key,publicKey:'sb_publishable_SYNTHETIC',normalize:no,approvedBuildSha256:'a'.repeat(64),admit:async()=>()=>{}});
  return {state,wire,request,handler};
}
test('one successful SQL NULL row is JSON null at private RPC boundary',async()=>{
  const f=fixture();const r=await f.wire(origin+'/rest/v1/rpc/lookup_progress_photo_erasure_for_actor',{method:'POST',headers:{apikey:key,'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api'},body:JSON.stringify(actor),signal:new AbortController().signal,redirect:'manual',credentials:'omit',cache:'no-store'});
  assert.equal(r.status,200);assert.equal(await r.json(),null);assert.deepEqual(f.state.releases,[false]);
});
for(const mode of ['null','pending','deleted','bad-proof','error','zero','two','shape'])test('delete-status through private bridge: '+mode,async()=>{
  const f=fixture(mode),r=await f.handler(f.request()),value=await r.json();
  if(['null','pending','deleted'].includes(mode)){
    assert.equal(r.status,200);assert.equal(value.outcome,mode==='null'?'UNRESOLVED':mode==='pending'?'DELETE_PENDING':'DELETED');
    assert.equal(value.absence_verified,mode==='deleted');assert.equal(value.photo_id,photo);assert.equal(value.command_id,command);
    assert.equal(value.version,mode==='null'?undefined:mode==='pending'?4:5);
  }else{assert.equal(r.status,503);assert.deepEqual(value,{error:'private_photo_delete_unavailable'});}
  assert.equal(f.state.sql.filter(x=>x.startsWith('SELECT ')).length,1);
  assert.ok(f.state.sql.every(x=>!x.includes('request_progress_photo_erasure')&&!x.includes('claim_progress_photo_erasure')&&!x.includes('complete_progress_photo_erasure')));
  assert.ok(!JSON.stringify(value).includes('RAW DB SECRET'));
});
