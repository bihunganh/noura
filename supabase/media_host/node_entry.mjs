// Explicit loopback HTTP entry for a TLS reverse proxy. Never auto-listens,
// loads credentials, changes gates or exports worker methods to HTTP.
import {createServer} from 'node:http';
import {Readable} from 'node:stream';
import {once} from 'node:events';
import {mediaOrigin,mediaPrefix,mediaRequestContract,privateError,boundedForwardBody} from './media_http_contract.mjs';
export function createMediaNodeEntry({handle,isEnabled=()=>false}){
  if(typeof handle!=='function'||typeof isEnabled!=='function')throw new Error('PRIVATE_MEDIA_UNAVAILABLE');
  const activeRequests=new Set();let closed=false;
  const drain=out=>new Promise((resolve,reject)=>{
    const clear=()=>{out.removeListener('drain',ok);out.removeListener('close',bad);out.removeListener('error',bad);};
    const ok=()=>{clear();resolve();},bad=()=>{clear();reject(new Error('PRIVATE_MEDIA_UNAVAILABLE'));};
    out.once('drain',ok);out.once('close',bad);out.once('error',bad);
  });
  const enabled=()=>{try{return !closed&&isEnabled()===true;}catch(_){return false;}};
  const server=createServer({maxHeaderSize:24576,requestTimeout:15000,headersTimeout:5000,keepAliveTimeout:1000},async(incoming,outgoing)=>{
    const abort=new AbortController(),stop=()=>abort.abort();let timer,input,result,reader,finished=false;
    const finish=()=>{if(finished)return;finished=true;clearTimeout(timer);activeRequests.delete(stop);incoming.removeListener('aborted',stop);outgoing.removeListener('close',stop);abort.signal.removeEventListener('abort',cancel);input?.cancel();stop();};
    const cancel=()=>{input?.cancel();try{void reader?.cancel().catch(()=>{});}catch(_){/* Closed. */}if(!outgoing.writableEnded)outgoing.destroy();};
    const active=()=>{if(!enabled()||abort.signal.aborted)throw new Error('PRIVATE_MEDIA_UNAVAILABLE');};
    activeRequests.add(stop);incoming.once('aborted',stop);outgoing.once('close',stop);abort.signal.addEventListener('abort',cancel,{once:true});timer=setTimeout(stop,15000);
    try{
      if(!enabled()){result=privateError(503);}
      else{
        const paths=['read','grant','upload','reconcile','delete','delete-status'].map(x=>mediaPrefix+x);
        if(!paths.includes(incoming.url)){result=privateError(404);}
        else if(incoming.method!=='POST'){result=privateError(405);}
        else{
          const headers=new Headers(),seen=new Set();
          for(let i=0;i<incoming.rawHeaders.length;i+=2){const key=incoming.rawHeaders[i].toLowerCase();if((key==='authorization'||key==='content-length'||key==='content-type'||key.startsWith('x-noura-'))&&seen.has(key))throw Object.assign(new Error('PRIVATE_MEDIA_UNAVAILABLE'),{status:400});seen.add(key);headers.append(key,incoming.rawHeaders[i+1]);}
          const canonical=mediaOrigin+incoming.url;
          const head=new Request(canonical,{method:incoming.method,headers});
          const spec=mediaRequestContract(head);
          input=boundedForwardBody(Readable.toWeb(incoming),{limit:spec.maxInput,expected:spec.expectedInput,active,abort:stop});
          const request=new Request(canonical,{method:'POST',headers:spec.headers,body:input.stream,signal:abort.signal,duplex:'half'});
          let listener;const stopped=new Promise((_,reject)=>{listener=()=>reject(new Error('PRIVATE_MEDIA_UNAVAILABLE'));abort.signal.addEventListener('abort',listener,{once:true});});
          const pending=Promise.resolve().then(()=>{active();return handle(request);});
          void pending.then(late=>{if(abort.signal.aborted||!enabled())try{void late.body?.cancel().catch(()=>{});}catch(_){/* Redacted. */}},()=>{});
          try{result=await Promise.race([pending,stopped]);active();}finally{abort.signal.removeEventListener('abort',listener);}
          if(result.status===200&&!input.finished())throw new Error('PRIVATE_MEDIA_UNAVAILABLE');
        }
      }
      outgoing.writeHead(result.status,Object.fromEntries(result.headers));
      if(result.body){reader=result.body.getReader();while(true){if(abort.signal.aborted)throw new Error('PRIVATE_MEDIA_UNAVAILABLE');const part=await reader.read();if(part.done)break;if(!outgoing.write(part.value))await drain(outgoing);}}
      outgoing.end();
    }catch(e){
      if(!outgoing.headersSent&&!outgoing.destroyed){const error=privateError([400,401,404,405,413].includes(e?.status)?e.status:503);outgoing.writeHead(error.status,Object.fromEntries(error.headers));outgoing.end(await error.text());}
      else outgoing.destroy();
    }finally{try{await reader?.cancel();}catch(_){/* Closed. */}finish();}
  });
  server.maxConnections=16;server.maxRequestsPerSocket=2;
  return Object.freeze({
    async listenLoopback(port=0){if(closed||!Number.isInteger(port)||port<0||port>65535)throw new Error('PRIVATE_MEDIA_UNAVAILABLE');server.listen(port,'127.0.0.1');await once(server,'listening');return Object.freeze({host:'127.0.0.1',port:server.address().port});},
    async close(){closed=true;for(const stop of activeRequests)stop();server.closeAllConnections();if(server.listening)await new Promise(resolve=>server.close(resolve));},
    toJSON:()=>({kind:'PrivateMediaLoopbackEntry',redacted:true}),
  });
}
