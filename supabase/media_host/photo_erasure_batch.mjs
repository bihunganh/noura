// Explicit finite QA batch over existing DB jobs. No scheduler/new queue or
// caller-supplied owner/job list. Existing erasure core owns intent and proof.
const fail=()=>{throw new Error('PRIVATE_ERASURE_BATCH_UNAVAILABLE');};
const need=v=>{if(!v)fail();};
export async function runPhotoErasureBatch({authority,service,signal,maxJobs=2,maxPages=1,after=null,mode='dispatch',budgetMs=30000,isEnabled=()=>false}){
  need(authority&&typeof authority.listJobs==='function'&&service&&typeof service.eraseOnce==='function'&&typeof service.reconcileErasure==='function');
  need(signal instanceof AbortSignal&&Number.isInteger(maxJobs)&&maxJobs>=1&&maxJobs<=4&&Number.isInteger(maxPages)&&maxPages>=1&&maxPages<=2&&Number.isInteger(budgetMs)&&budgetMs>0&&budgetMs<=60000&&['dispatch','reconcile'].includes(mode));
  const enabled=()=>{try{return isEnabled()===true;}catch(_){return false;}};
  need(enabled()&&!signal.aborted);
  const abort=new AbortController(),stop=()=>abort.abort();let listener,pages=0,cursor=after;
  const results=[],seen=new Set();signal.addEventListener('abort',stop,{once:true});
  const stopped=new Promise((_,reject)=>{listener=()=>reject(new Error('PRIVATE_ERASURE_BATCH_UNAVAILABLE'));abort.signal.addEventListener('abort',listener,{once:true});});
  void stopped.catch(()=>{});
  const timer=setTimeout(stop,budgetMs);
  const active=()=>need(enabled()&&!abort.signal.aborted);
  const call=async work=>{active();const v=await Promise.race([Promise.resolve().then(()=>{active();return work();}),stopped]);active();return v;};
  if(signal.aborted)stop();
  try{
    while(pages<maxPages&&results.length<maxJobs){
      const jobs=await call(()=>authority.listJobs({after:cursor,limit:Math.min(16,maxJobs-results.length),signal:abort.signal}));pages++;
      need(Array.isArray(jobs)&&jobs.length<=maxJobs-results.length);if(jobs.length===0)break;
      for(const job of jobs){
        active();need(!seen.has(job.photoId));seen.add(job.photoId);
        let outcome='DELETE_PENDING',reason='OUTCOME_UNCONFIRMED',version;
        try{
          const result=await call(()=>(mode==='dispatch'?service.eraseOnce:service.reconcileErasure)({ownerId:job.ownerId,photoId:job.photoId,commandId:job.commandId,signal:abort.signal}));
          if(result?.outcome==='DELETED'&&result.photoId===job.photoId&&Number.isSafeInteger(result.version)&&result.version>=3){outcome='DELETED';reason=null;version=result.version;}
          else if(result?.outcome==='DELETE_PENDING'&&['WRITER_UNSETTLED','NO_DELETE_ATTEMPT','ABSENCE_UNCONFIRMED','JOB_UNAVAILABLE'].includes(result.reason))reason=result.reason;
        }catch(_){/* Unknown/denied/late result remains pending; never replay. */}
        results.push(Object.freeze({ownerId:job.ownerId,photoId:job.photoId,commandId:job.commandId,outcome,reason,...(version===undefined?{}:{version})}));
        cursor=Object.freeze({requestedAt:job.requestedAt,photoId:job.photoId});
        if(abort.signal.aborted||!enabled())break;
      }
      if(abort.signal.aborted||!enabled())break;
    }
    return Object.freeze({kind:'NOURA_FINITE_ERASURE_BATCH_V1',mode,pages,attempted:results.length,results:Object.freeze(results),cursor,stopped:abort.signal.aborted||!enabled()});
  }catch(_){fail();}
  finally{clearTimeout(timer);signal.removeEventListener('abort',stop);abort.signal.removeEventListener('abort',listener);stop();}
}
