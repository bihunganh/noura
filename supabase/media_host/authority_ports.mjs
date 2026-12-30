// Small DB-backed admission/job-source ports, not a queue or scheduler.
import {randomUUID} from 'node:crypto';
const gateway='noura_media_gateway_runtime',worker='noura_media_erasure_runtime';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const fail=()=>{throw new Error('PRIVATE_HOST_AUTHORITY_UNAVAILABLE');};
const need=v=>{if(!v)fail();};
const shape=(v,keys)=>v&&typeof v==='object'&&Object.keys(v).sort().join(',')===keys;
const time=v=>typeof v==='string'&&v.length<=40&&/^\d{4}-\d{2}-\d{2}T/.test(v)&&Number.isFinite(Date.parse(v));
export function createMediaHostAuthority({connector,role,isEnabled=()=>false}){
  need(connector&&typeof connector.connect==='function'&&[gateway,worker].includes(role)&&typeof isEnabled==='function');
  let closed=false;
  const releases=new Set(),held=new Set();
  const enabled=()=>{try{return !closed&&isEnabled()===true;}catch(_){return false;}};
  async function transaction(name,types,values,parent,cleanup=false){
    need((cleanup||enabled())&&parent instanceof AbortSignal&&!parent.aborted);
    const abort=new AbortController(),stop=()=>abort.abort();let client,released=false,listener;
    const release=destroy=>{if(client&&!released){released=true;client.release(destroy);}};
    const active=()=>need(!abort.signal.aborted&&(cleanup||enabled()));
    parent.addEventListener('abort',stop,{once:true});
    const stopped=new Promise((_,reject)=>{listener=()=>{release(true);reject(new Error('PRIVATE_HOST_AUTHORITY_UNAVAILABLE'));};abort.signal.addEventListener('abort',listener,{once:true});});
    void stopped.catch(()=>{});
    const timer=setTimeout(stop,3000);
    const call=async fn=>{active();const value=await Promise.race([Promise.resolve().then(()=>{active();return fn();}),stopped]);active();return value;};
    if(parent.aborted)stop();
    try{
      const pending=connector.connect({signal:abort.signal});
      void pending.then(late=>{client=late;if(abort.signal.aborted||!cleanup&&!enabled())release(true);},()=>{});
      client=await call(()=>pending);
      await call(()=>client.query({text:'BEGIN',values:[]}));
      await call(()=>client.query({text:'SET LOCAL ROLE '+role+"; SET LOCAL search_path=pg_catalog; SET LOCAL statement_timeout='2000ms'; SET LOCAL lock_timeout='1000ms'; SET LOCAL idle_in_transaction_session_timeout='3000ms'",values:[]}));
      const text='SELECT noura_media_api.'+name+'('+types.map((type,i)=>'$'+(i+1)+'::'+type).join(',')+') AS result';
      const result=await call(()=>client.query({text,values}));
      need(result?.rowCount===1&&result.rows?.length===1&&shape(result.rows[0],'result'));
      await call(()=>client.query({text:'COMMIT',values:[]}));release(false);return result.rows[0].result;
    }catch(_){release(true);fail();}
    finally{clearTimeout(timer);parent.removeEventListener('abort',stop);abort.signal.removeEventListener('abort',listener);}
  }
  async function admitCommon({ownerId,sessionId=null,exp=null,photoId=null,commandId=null,normalizing=false,signal}){
    need(enabled()&&typeof ownerId==='string'&&uuid.test(ownerId));
    // The existing service releases permits asynchronously. A finite batch
    // must let this authority's bounded cleanup settle before competing for
    // its one worker connection. This waits for cleanup, never replays a job.
    await Promise.allSettled([...releases]);
    need(enabled()&&signal instanceof AbortSignal&&!signal.aborted);
    const id=randomUUID(),isWorker=role===worker;
    const value=await transaction('admit_progress_media_host',['uuid','uuid','uuid','bigint','uuid','uuid','boolean','boolean'],[id,ownerId,sessionId,exp,photoId,commandId,isWorker,normalizing],signal);
    if(value===null)return null;
    need(shape(value,'kind,lease_id,owner_id,remaining_ms')&&value.kind==='NOURA_MEDIA_HOST_PERMIT_V1'&&value.lease_id===id&&value.owner_id===ownerId&&value.remaining_ms===15000);
    let used=false;
    const release=()=>{
      if(used)return;used=true;held.delete(release);
      // A late/unknown cleanup only concerns this exact capacity nonce. It
      // never settles a writer, changes a photo, or retries user commands.
      const p=transaction('release_progress_media_host',['uuid'],[id],new AbortController().signal,true).then(()=>{},()=>{});
      releases.add(p);void p.finally(()=>releases.delete(p));return p;
    };
    held.add(release);return release;
  }
  async function admit({principal,operation,signal}){
    need(role===gateway&&['media-read','media-grant','photo-upload','photo-delete'].includes(operation));
    need(principal?.kind==='VERIFIED_NOURA_PRINCIPAL_V1'&&principal.signatureVerified===true&&principal.expiryVerified===true&&principal.userEligible===true&&principal.anonymous===false&&
      typeof principal.sessionId==='string'&&uuid.test(principal.sessionId)&&Number.isSafeInteger(principal.jwtExpiresAt)&&principal.jwtExpiresAt>0);
    return admitCommon({ownerId:principal.ownerId,sessionId:principal.sessionId,exp:principal.jwtExpiresAt,normalizing:operation==='photo-upload',signal});
  }
  async function admitWorker({ownerId,photoId,commandId,operation,signal}){
    need(role===worker&&operation==='photo-erasure-worker'&&[ownerId,photoId,commandId].every(v=>typeof v==='string'&&uuid.test(v)));
    return admitCommon({ownerId,photoId,commandId,signal});
  }
  async function listJobs({after=null,limit=16,signal}){
    need(role===worker&&Number.isInteger(limit)&&limit>=1&&limit<=16);
    need(after===null||shape(after,'photoId,requestedAt')&&uuid.test(after.photoId)&&time(after.requestedAt));
    const rows=await transaction('scan_progress_photo_erasure_jobs',['timestamptz','uuid','integer'],[after?.requestedAt??null,after?.photoId??null,limit],signal);
    need(Array.isArray(rows)&&rows.length<=limit);const seen=new Set();
    return Object.freeze(rows.map(row=>{
      need(shape(row,'command_id,owner_id,photo_id,requested_at')&&[row.owner_id,row.photo_id,row.command_id].every(v=>typeof v==='string'&&uuid.test(v))&&time(row.requested_at)&&!seen.has(row.photo_id));seen.add(row.photo_id);
      return Object.freeze({ownerId:row.owner_id,photoId:row.photo_id,commandId:row.command_id,requestedAt:row.requested_at});
    }));
  }
  async function close(){closed=true;for(const release of [...held])release();await Promise.allSettled([...releases]);}
  return Object.freeze({admit,admitWorker,listJobs,close,toJSON:()=>({kind:'PrivateHostAuthority',redacted:true})});
}
