// Offline host composition, NOT a listener/deployment or an enabled runtime.
// No env/key load or IO at construction. Existing protocols/SQL stay unchanged.
import {createProgressMediaRequestHandler} from './progress_media_server_adapters_v01.mjs';
import {createMediaGrantServerPorts,createMediaGrantHandler} from './progress_media_grant_core_v01.mjs';
import {createProgressPhotoWriteRequestHandler} from './progress_photo_write_server.mjs';

const origin='https://wuhxwgbhioooibquvbrt.supabase.co',prefix='/functions/v1/progress-media/';
const routes=new Set(['read','grant','upload','reconcile','delete','delete-status']);
const headers={'content-type':'application/json','cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0',vary:'Authorization','x-content-type-options':'nosniff'};
const error=status=>new Response('{"error":"private_media_unavailable"}',{status,headers});
const fail=()=>{throw new Error('PRIVATE_MEDIA_UNAVAILABLE');};
const release=value=>{try{const p=value?.();if(p?.catch)void p.catch(()=>{});}catch(_){/* Redacted cleanup. */}};
const cancel=value=>{try{void value?.body?.cancel().catch(()=>{});}catch(_){/* Reader may own it. */}};

export function createProgressMediaHost({isEnabled=()=>false,admit,...config}) {
  if(typeof isEnabled!=='function'||typeof admit!=='function'||typeof config.fetch!=='function')fail();
  const now=config.monotonicNow??(()=>performance.now());if(typeof now!=='function')fail();
  const enabled=()=>{try{return isEnabled()===true;}catch(_){return false;}};
  const checked={...config,bucket:'progress-private',fetch:(url,options)=>{if(!enabled())fail();return config.fetch(url,options);}};
  const ports=createMediaGrantServerPorts(checked);
  const writes=createProgressPhotoWriteRequestHandler({...checked,admit:args=>{if(!enabled())fail();return admit(args);}});

  async function media(request,route) {
    const abort=new AbortController(),stop=()=>abort.abort();
    let timer,permit,reader,output,response,finished=false,transferred=false,last=-Infinity,started,readUntil=Infinity;
    const active=()=>{const at=now();if(abort.signal.aborted||!enabled()||!Number.isFinite(at)||at<last||started!==undefined&&at-started>=15000||at>=readUntil)fail();last=at;return at;};
    function finish() {
      if(finished)return;finished=true;clearTimeout(timer);
      request.signal.removeEventListener('abort',stop);
      abort.signal.removeEventListener('abort',onAbort);
      release(permit);permit=undefined;stop();
    }
    function onAbort() {
      try{output?.error(new Error('PRIVATE_MEDIA_UNAVAILABLE'));}catch(_){/* Already closed. */}
      try{void reader?.cancel().catch(()=>{});}catch(_){/* Already canceled. */}
      finish();
    }
    async function call(fn,args={},cleanup=()=>{}) {
      active();let listener,cleaned=false;
      const clean=value=>{if(!cleaned){cleaned=true;cleanup(value);}};
      const stopped=new Promise((_,reject)=>{listener=()=>reject(new Error('PRIVATE_MEDIA_UNAVAILABLE'));abort.signal.addEventListener('abort',listener,{once:true});if(abort.signal.aborted)listener();});
      const work=Promise.resolve().then(()=>{active();return fn({...args,signal:abort.signal});});
      void work.then(value=>{if(abort.signal.aborted||!enabled())clean(value);},()=>{});
      try{const value=await Promise.race([work,stopped]);try{active();}catch(e){clean(value);throw e;}return value;}
      finally{abort.signal.removeEventListener('abort',listener);}
    }
    abort.signal.addEventListener('abort',onAbort,{once:true});
    request.signal.addEventListener('abort',stop,{once:true});
    timer=setTimeout(stop,15000);if(request.signal.aborted)stop();
    try {
      started=active();const h=request.headers,length=h.get('content-length'),authorization=h.get('authorization');
      if(h.get('content-type')!=='application/json'||h.has('content-encoding')&&h.get('content-encoding')!=='identity'||length!==null&&(!/^(0|[1-9][0-9]*)$/.test(length)||Number(length)>4096))return error(400);
      if(typeof authorization!=='string'||authorization.length>16384||!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization))return error(401);
      const principal=await call(ports.verifyPrincipal,{authorization});
      if(principal?.kind!=='VERIFIED_NOURA_PRINCIPAL_V1')return error(401);
      Object.freeze(principal);
      permit=await call(admit,{principal,operation:route==='read'?'media-read':'media-grant'},release);
      if(typeof permit!=='function')return error(429);
      // Reuse THIS verified actor for the core's initial check only. Its final
      // Auth + SQL checks remain real calls; no extra third Auth request/cache.
      let initial=true;
      const verifyPrincipal=args=>{
        active();if(args.authorization!==authorization)fail();
        if(initial){initial=false;return principal;}
        return ports.verifyPrincipal(args);
      };
      const handler=(route==='read'?createProgressMediaRequestHandler:createMediaGrantHandler)({...ports,verifyPrincipal});
      const handlerStarted=active();
      response=await call(({signal})=>handler(new Request(request,{signal})),{},cancel);
      if(response.status!==200||!response.body){const rejected=response;response=undefined;return rejected;}
      if(route==='read'){
        const ms=response.headers.get('x-noura-media-budget-ms');
        if(!/^[1-9][0-9]*$/.test(ms??'')||Number(ms)>60000)fail();
        // Conservative: core already subtracts its RPC time. Do not restore
        // that time or extend validity while waiting for a body consumer.
        readUntil=handlerStarted+Number(ms);
      }
      active();reader=response.body.getReader();
      clearTimeout(timer);timer=setTimeout(stop,Math.ceil(Math.min(started+15000,readUntil)-last));
      // Keep capacity through actual response consumption, not just header
      // creation. HWM0 avoids prefetch before a consumer requests image bytes.
      const stream=new ReadableStream({
        start(controller){output=controller;},
        async pull(controller){
          try{active();const {done,value}=await reader.read();active();if(done){controller.close();finish();}else controller.enqueue(value);}
          catch(_){try{controller.error(new Error('PRIVATE_MEDIA_UNAVAILABLE'));}catch(_e){/* Closed. */}try{await reader.cancel();}catch(_e){/* Canceled. */}finish();}
        },
        async cancel(){try{await reader.cancel();}catch(_){/* Canceled. */}finally{finish();}},
      },{highWaterMark:0});
      const result=new Response(stream,{status:response.status,headers:response.headers});
      transferred=true;return result;
    }catch(_){return error(503);}
    finally{cancel(request);if(!transferred){cancel(response);try{void reader?.cancel().catch(()=>{});}catch(_){/* Already closed. */}finish();}}
  }

  return async request=>{
    try {
      const url=new URL(request.url),route=url.pathname.slice(prefix.length);
      if(url.origin!==origin||!url.pathname.startsWith(prefix)||!routes.has(route)||url.search||url.hash||url.username||url.password)return error(404);
      if(request.method!=='POST')return error(405);
      if(!enabled())return error(503);
      return await (route==='read'||route==='grant'?media(request,route):writes(request));
    }catch(_){return error(503);}
  };
}
