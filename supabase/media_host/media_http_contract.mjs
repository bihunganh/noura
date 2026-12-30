// Shared Web-API contract for the Node entry and future Edge relay. No IO.
export const mediaOrigin='https://wuhxwgbhioooibquvbrt.supabase.co';
export const mediaPrefix='/functions/v1/progress-media/';
const names=['read','grant','upload','reconcile','delete','delete-status'];
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export const privateHeaders={'cache-control':'no-store, private, max-age=0',pragma:'no-cache',expires:'0',vary:'Authorization','x-content-type-options':'nosniff'};
export const privateError=status=>new Response('{"error":"private_media_unavailable"}',{status,headers:{...privateHeaders,'content-type':'application/json'}});
export function mediaRequestContract(request){
  const deny=status=>{const e=new Error('PRIVATE_MEDIA_UNAVAILABLE');e.status=status;throw e;};
  const u=new URL(request.url),route=u.pathname.slice(mediaPrefix.length),h=request.headers;
  if(u.origin!==mediaOrigin||!u.pathname.startsWith(mediaPrefix)||!names.includes(route)||u.search||u.hash||u.username||u.password)deny(404);
  if(request.method!=='POST')deny(405);
  const authorization=h.get('authorization');
  if(typeof authorization!=='string'||authorization.length>16384||!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization))deny(401);
  if(h.has('content-encoding')&&h.get('content-encoding')!=='identity')deny(400);
  const json=route==='read'||route==='grant',upload=route==='upload',deleting=route.startsWith('delete');
  const maxInput=json?4096:upload?10485760:0;
  if(h.get('content-type')!==(json?'application/json':'application/octet-stream'))deny(400);
  const length=h.get('content-length');
  if(length!==null&&(!/^(0|[1-9][0-9]*)$/.test(length)||Number(length)>maxInput||upload&&Number(length)===0))deny(413);
  const allowed=new Set(['authorization','content-type','content-length']);
  if(!json){
    for(const key of ['x-noura-photo-protocol','x-noura-photo-id','x-noura-request-id','x-noura-user-confirmed'])allowed.add(key);
    if(deleting)for(const key of ['x-noura-photo-version','x-noura-command-id'])allowed.add(key);
    if(upload)for(const key of ['x-noura-photo-date','x-noura-timezone','x-noura-preference-version'])allowed.add(key);
    if(h.get('x-noura-photo-protocol')!==(deleting?'noura-progress-photo-delete-v1':'noura-progress-photo-upload-v1')||!uuid.test(h.get('x-noura-photo-id')??'')||!uuid.test(h.get('x-noura-request-id')??'')||h.get('x-noura-user-confirmed')!=='true')deny(400);
    if(deleting&&(!uuid.test(h.get('x-noura-command-id')??'')||!/^([1-9][0-9]*)$/.test(h.get('x-noura-photo-version')??'')||Number(h.get('x-noura-photo-version'))>2147483645))deny(400);
  }
  for(const key of h.keys())if(key.startsWith('x-noura-')&&!allowed.has(key))deny(400);
  const headers=new Headers();for(const key of allowed)if(h.has(key))headers.set(key,h.get(key));
  return {route,headers,maxInput,expectedInput:length===null?null:Number(length),maxOutput:route==='read'?5242880:4096};
}

export function boundedForwardBody(body,{limit,expected=null,active,abort,onEnd=()=>{}}){
  const reader=body?.getReader();let count=0,finished=!reader,controller;
  const cancel=()=>{try{const p=reader?.cancel();if(p?.catch)void p.catch(()=>{});}catch(_){/* Redacted. */}};
  if(!reader)return {stream:undefined,cancel,finished:()=>finished};
  const stream=new ReadableStream({start(c){controller=c;},async pull(c){
    try{
      active();const part=await reader.read();active();
      if(part.done){if(expected!==null&&count!==expected)throw new Error('PRIVATE_MEDIA_UNAVAILABLE');finished=true;c.close();onEnd();return;}
      if(!(part.value instanceof Uint8Array)||part.value.byteLength>limit-count)throw new Error('PRIVATE_MEDIA_UNAVAILABLE');
      count+=part.value.byteLength;c.enqueue(part.value);
    }catch(_){try{c.error(new Error('PRIVATE_MEDIA_UNAVAILABLE'));}catch(_e){/* Closed. */}cancel();abort();onEnd();}
  },cancel(){cancel();abort();onEnd();}},{highWaterMark:0});
  return {stream,cancel(){try{controller?.error(new Error('PRIVATE_MEDIA_UNAVAILABLE'));}catch(_){/* Closed. */}cancel();},finished:()=>finished};
}
