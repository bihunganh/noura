// Portable Web APIs only. Future Edge deploy must keep verify_jwt=true.
// No environment/key load, JWT decoding, service-role authority or worker URL.
import {mediaOrigin,mediaPrefix,mediaRequestContract,privateError,privateHeaders,boundedForwardBody} from './media_http_contract.mjs';
export function createPhotoEdgeRelay({upstreamOrigin,fetch,isEnabled=()=>false,monotonicNow=()=>performance.now()}){
  const fail=()=>{throw new Error('PRIVATE_MEDIA_UNAVAILABLE');};
  if(typeof fetch!=='function'||typeof isEnabled!=='function'||typeof monotonicNow!=='function')fail();
  const u=new URL(upstreamOrigin);
  if(u.protocol!=='https:'||u.username||u.password||u.pathname!=='/'||u.search||u.hash||u.port||!/[a-z]/.test(u.hostname)||!u.hostname.includes('.')||u.hostname==='localhost'||u.origin===mediaOrigin)fail();
  const upstream=u.origin;
  const enabled=()=>{try{return isEnabled()===true;}catch(_){return false;}};
  return async request=>{
    if(!enabled())return privateError(503);
    const abort=new AbortController(),stop=()=>abort.abort();let timer,listener,input,output,response,transferred=false,done=false,last=-Infinity,started,until=Infinity;
    const active=()=>{const at=monotonicNow();if(!enabled()||abort.signal.aborted||!Number.isFinite(at)||at<last||started!==undefined&&at-started>=15000||at>=until)fail();last=at;return at;};
    const finish=()=>{if(done)return;done=true;clearTimeout(timer);request.signal.removeEventListener('abort',stop);abort.signal.removeEventListener('abort',onAbort);input?.cancel();stop();};
    const onAbort=()=>{input?.cancel();output?.cancel();finish();};
    request.signal.addEventListener('abort',stop,{once:true});abort.signal.addEventListener('abort',onAbort,{once:true});timer=setTimeout(stop,15000);
    const stopped=new Promise((_,reject)=>{listener=()=>reject(new Error('PRIVATE_MEDIA_UNAVAILABLE'));abort.signal.addEventListener('abort',listener,{once:true});});
    void stopped.catch(()=>{}); // Pre-abort may precede installation of the race.
    if(request.signal.aborted)stop();
    try{
      started=active();const spec=mediaRequestContract(request);
      input=boundedForwardBody(request.body,{limit:spec.maxInput,expected:spec.expectedInput,active,abort:stop});
      const pending=Promise.resolve().then(()=>{active();return fetch(upstream+mediaPrefix+spec.route,{method:'POST',headers:spec.headers,body:input.stream,signal:abort.signal,redirect:'manual',credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer',duplex:'half'});});
      void pending.then(late=>{if(abort.signal.aborted||!enabled())try{void late.body?.cancel().catch(()=>{});}catch(_){/* Redacted. */}},()=>{});
      response=await Promise.race([pending,stopped]);active();
      if(response.redirected||response.headers.has('location')||response.headers.has('set-cookie'))fail();
      if(response.status!==200){const status=[400,401,404,405,409,413,415,429,503].includes(response.status)?response.status:503;return privateError(status);}
      if(!input.finished())fail(); // No early success before entire request EOF.
      const type=response.headers.get('content-type'),length=response.headers.get('content-length');
      if(type?.split(';')[0]!== (spec.route==='read'?'image/jpeg':'application/json')||response.headers.has('content-encoding')&&response.headers.get('content-encoding')!=='identity'||length!==null&&(!/^(0|[1-9][0-9]*)$/.test(length)||Number(length)>spec.maxOutput))fail();
      const headers=new Headers({...privateHeaders,'content-type':type});
      if(length!==null)headers.set('content-length',length);
      if(spec.route==='read'){
        for(const key of ['x-noura-media-protocol','x-noura-request-nonce','x-noura-photo-id','x-noura-photo-version','x-noura-media-budget-ms']){const value=response.headers.get(key);if(value!==null)headers.set(key,value);}
        const ms=response.headers.get('x-noura-media-budget-ms');if(!/^[1-9][0-9]*$/.test(ms??'')||Number(ms)>60000)fail();until=started+Number(ms);active();
        clearTimeout(timer);timer=setTimeout(stop,Math.ceil(Math.min(started+15000,until)-last));
      }
      if(!response.body)fail();
      output=boundedForwardBody(response.body,{limit:spec.maxOutput,expected:length===null?null:Number(length),active,abort:stop,onEnd:finish});
      const result=new Response(output.stream,{status:200,headers});transferred=true;return result;
    }catch(e){return privateError([400,401,404,405,413].includes(e?.status)?e.status:503);}
    finally{
      abort.signal.removeEventListener('abort',listener);
      if(!transferred){try{void response?.body?.cancel().catch(()=>{});}catch(_){/* Redacted. */}output?.cancel();finish();}
    }
  };
}
