// Composition only: explicit typed inputs, closed by default, no key/env load,
// automatic listener, worker scheduling, deploy or retry.
import {createMediaDbTlsConnector} from './db_tls_connector.mjs';
import {createMediaHostAuthority} from './authority_ports.mjs';
import {createProgressPhotoService} from '../proposals/progress_photo_service.mjs';
import {createMediaNodeEntry} from './node_entry.mjs';
import {runPhotoErasureBatch} from './photo_erasure_batch.mjs';
export function createPhotoHostRuntime({gatewayDb,workerDb,fetch,publicKey,serverKey,normalize,approvedBuildSha256,verifyProviderContract,isEnabled=()=>false}){
  if(typeof isEnabled!=='function'||typeof normalize!=='function')throw new Error('PRIVATE_MEDIA_UNAVAILABLE');
  let closed=false,dbClosed=false;
  const enabled=()=>{try{return !closed&&isEnabled()===true;}catch(_){return false;}};
  const dbEnabled=()=>{try{return !dbClosed&&isEnabled()===true;}catch(_){return false;}};
  const build=(config,role,max)=>{
    if(!config||Object.keys(config).sort().join(',')!=='caPem,caSha256,endpoint,password')throw new Error('PRIVATE_MEDIA_UNAVAILABLE');
    return createMediaDbTlsConnector({...config,role,max,isEnabled:dbEnabled});
  };
  const g=build(gatewayDb,'noura_media_gateway_runtime',4),w=build(workerDb,'noura_media_erasure_runtime',1);
  const ga=createMediaHostAuthority({connector:g,role:'noura_media_gateway_runtime',isEnabled:enabled});
  const wa=createMediaHostAuthority({connector:w,role:'noura_media_erasure_runtime',isEnabled:enabled});
  const common={fetch,publicKey,serverKey,normalize,approvedBuildSha256,verifyProviderContract,isEnabled:enabled};
  const deny=()=>{throw new Error('PRIVATE_MEDIA_UNAVAILABLE');};
  const gateway=createProgressPhotoService({...common,connect:g.connect,databaseRole:'noura_media_gateway_runtime',admit:ga.admit,admitWorker:deny});
  const worker=createProgressPhotoService({...common,normalize:deny,connect:w.connect,databaseRole:'noura_media_erasure_runtime',admit:deny,admitWorker:wa.admitWorker});
  const entry=createMediaNodeEntry({handle:gateway.handle,isEnabled:enabled});
  return Object.freeze({
    listenLoopback:entry.listenLoopback,
    runBatch:options=>runPhotoErasureBatch({...options,authority:wa,service:worker,isEnabled:enabled}),
    async close(){closed=true;await entry.close();await Promise.allSettled([ga.close(),wa.close()]);dbClosed=true;await Promise.allSettled([g.close(),w.close()]);},
    toJSON:()=>({kind:'NouraPrivatePhotoHostRuntime',redacted:true}),
  });
}
