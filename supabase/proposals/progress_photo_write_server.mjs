// Offline server composition only: no listener, env/key loading or activation.
// Reuses the reviewed SDK HTTP protocols; NEVER exposes a physical erasure port.
import {createProgressMediaServerPorts} from './progress_media_server_adapters_v01.mjs';
import {createProgressPhotoUploadCore} from './progress_photo_upload_core.mjs';
import {createProgressPhotoUploadRequestHandler} from './progress_photo_upload_http.mjs';
import {createProgressFencedPhotoPorts} from './progress_photo_erasure_ports.mjs';
import {createProgressPhotoErasureClientPorts,createProgressPhotoDeleteRequestHandler} from './progress_photo_erasure_client_http.mjs';

const origin='https://wuhxwgbhioooibquvbrt.supabase.co';
const prefix='/functions/v1/progress-media/';
const headers={'content-type':'application/json','cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0',vary:'Authorization','x-content-type-options':'nosniff'};
const denied=()=>new Response('{"error":"private_photo_unavailable"}',{status:404,headers});

export function createProgressPhotoWriteRequestHandler({fetch,publicKey,serverKey,normalize,approvedBuildSha256,admit,wallNow,monotonicNow}) {
  // Mandatory trusted, cross-instance host rate/concurrency policy. There is
  // intentionally no permissive/default or process-local substitute here.
  if(typeof admit!=='function')throw new Error('PRIVATE_PHOTO_UNAVAILABLE');
  const base=createProgressMediaServerPorts({fetch,publicKey,serverKey,bucket:'progress-private',wallNow,monotonicNow});
  const upload=createProgressPhotoUploadCore({
    verifyPrincipal:base.verifyPrincipal,normalize,approvedBuildSha256,monotonicNow,
    portsFor:principal=>createProgressFencedPhotoPorts({fetch,serverKey,principal,monotonicNow}),
  });
  const admission=operation=>args=>admit({...args,operation});
  const uploading=createProgressPhotoUploadRequestHandler({verifyPrincipal:base.verifyPrincipal,admit:admission('photo-upload'),useCase:upload});
  const deleting=createProgressPhotoDeleteRequestHandler({verifyPrincipal:base.verifyPrincipal,admit:admission('photo-delete'),portsFor:principal=>createProgressPhotoErasureClientPorts({fetch,serverKey,principal})});
  // Route selection does no body/Auth/SQL/Storage work and accepts exact SDK
  // paths only. Recovery routes cannot reach createImmutable or worker APIs.
  return async request=>{
    try {
      const url=new URL(request.url);
      if(url.origin!==origin||url.search||url.hash||url.username||url.password||request.method!=='POST')return denied();
      if(url.pathname===prefix+'upload'||url.pathname===prefix+'reconcile')return await uploading(request);
      if(url.pathname===prefix+'delete'||url.pathname===prefix+'delete-status')return await deleting(request);
    }catch(_){/* No exception, provider body, image or secret is exposed. */}
    return denied();
  };
}
