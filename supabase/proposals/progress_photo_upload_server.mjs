// Explicit server composition. No key/environment loading, listener or calls at
// construction. normalize is a trusted bounded decoder, not a client callback.
import {createProgressPhotoUploadCore} from './progress_photo_upload_core.mjs';
import {createProgressMediaServerPorts,boundedBody} from './progress_media_server_adapters_v01.mjs';
import {createProgressPhotoJobPorts,createProgressMediaArtifactPorts} from './progress_media_artifact_ports.mjs';
const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const fail=()=>{throw new Error('PRIVATE_PHOTO_UNAVAILABLE');};

function flatJson(bytes) {
 const text=new TextDecoder('utf-8',{fatal:true}).decode(bytes).trim();
 if(text==='null')return null;
 let pos=0;const value=Object.create(null),ws=()=>{while(/[ \r\n\t]/.test(text[pos]??'')&&pos<text.length)pos++;};
 const take=c=>{ws();if(text[pos++]!==c)fail();};
 const pair=/"([A-Za-z_][A-Za-z0-9_]*)"\s*:\s*("[^"\\\x00-\x1f]*"|[1-9][0-9]*)/y;
 take('{');ws();while(text[pos]!=='}') {pair.lastIndex=pos;const m=pair.exec(text);if(!m||Object.hasOwn(value,m[1]))fail();value[m[1]]=JSON.parse(m[2]);pos=pair.lastIndex;ws();if(text[pos]!==',')break;pos++;ws();if(text[pos]==='}')fail();}
 take('}');ws();if(pos!==text.length)fail();
 if(Object.keys(value).sort().join(',')!=='content_sha256,height,intent_version,kind,normalization_version,normalizer_build_sha256,owner_id,photo_id,policy_version,state,stored_bytes,version,width')fail();
 return Object.freeze(value);
}
export function createProgressPhotoUploadServer({fetch,publicKey,serverKey,normalize,approvedBuildSha256,wallNow,monotonicNow}) {
 const base=createProgressMediaServerPorts({fetch,publicKey,serverKey,bucket:'progress-private',wallNow,monotonicNow});
 const portsFor=principal=>{
  const jobs=createProgressPhotoJobPorts({fetch,serverKey,principal});
  const artifacts=createProgressMediaArtifactPorts({fetch,serverKey,claimUpload:jobs.claimUpload,monotonicNow});
  async function lookupJob({photoId,signal}) {
   let response,bytes;
   try {
    if(signal.aborted)fail();
    response=await fetch(origin+'/rest/v1/rpc/lookup_progress_photo_upload',{method:'POST',headers:{apikey:serverKey,'content-type':'application/json','content-profile':'noura_media_api','accept-profile':'noura_media_api','cache-control':'no-store'},body:JSON.stringify({p_owner:principal.ownerId,p_session:principal.sessionId,p_exp:principal.jwtExpiresAt,p_photo:photoId}),signal,redirect:'manual',credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'});
    if(signal.aborted || response.status!==200 || response.redirected || response.headers.has('location') || response.headers.has('set-cookie') || (response.headers.has('content-encoding')&&response.headers.get('content-encoding')!=='identity') || response.headers.get('content-type')?.split(';')[0]!=='application/json')fail();
    bytes=await boundedBody(response,4096,signal);if(signal.aborted)fail();return flatJson(bytes);
   } finally {bytes?.fill(0);try{await response?.body?.cancel();}catch(_){/* Never expose provider body. */}}
  }
  return Object.freeze({...jobs,...artifacts,lookupJob});
 };
 return createProgressPhotoUploadCore({verifyPrincipal:base.verifyPrincipal,normalize,portsFor,approvedBuildSha256,monotonicNow});
}
