// Offline core. No service credentials, tools or arbitrary provider text.
// Dependencies must be installed by a reviewed runtime entrypoint.
const vocabulary = new Set('sum average compare describe missing meal training record measurement milestone add set amount date range current question'.split(' '));
const requirements = new Map(Object.entries({
 nutrition:['meal'],workout:['training'],records:['record'], measurements:['measurement'],photos:['milestone'],analyze:['describe'],food:['add','meal'],workingSet:['add','set'],weight:['add','measurement'],clarify:[],refuse:[]
}));
function closed(value, field) {
 return value !== null && typeof value==='object' && !Array.isArray(value)
  && Object.keys(value).length===2 && Object.hasOwn(value,field) && value.version===1;
}
export function reply(status,body) {
 return Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
}
// Distinguish a caller decision from transport errors and upstream API errors.
export class CallerDenied extends Error {
  constructor(status) { super(); this.status=status; }
}
export function failure(error) {
  if (error instanceof CallerDenied) {
    return error.status===403 ? reply(403,{error:'denied'}) : reply(401,{error:'session'});
  }
  return error?.status===429 ? reply(429,{error:'quota'}) : reply(503,{error:'unavailable'});
}
export function assistantHandler({authenticate,admit,infer,acceptPlan=()=>true,timeoutMs=8000}) {
 return async request=>{
  if(request.method!=='POST') return reply(405,{error:'method'});
  if(!/^application\/json(?:;|$)/i.test(request.headers.get('content-type')??''))return reply(415,{error:'type'});
  let session;
  try {session=await authenticate(request.headers.get('authorization'));}catch(error){return failure(error);}
  if(!session?.current?.())return reply(401,{error:'session'});
  let input;
  try{
   const reader=request.body.getReader(),bytes=new Uint8Array(1024);
   let offset=0;
   for(;;){
    const {done,value}=await reader.read();
    if(done)break;
    if(offset+value.length>bytes.length){await reader.cancel();return reply(413,{error:'size'});}
    bytes.set(value,offset);offset+=value.length;
   }
   input=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes.subarray(0,offset)));
  }catch{return reply(400,{error:'json'});}
  if(!closed(input,'tokens')||!Array.isArray(input.tokens)||!input.tokens.length||
   input.tokens.length>16||input.tokens.some(v=>!vocabulary.has(v)))return reply(422,{error:'schema'});
  const tokens=Object.freeze([...input.tokens]);
  if (!acceptPlan(tokens)) return reply(422,{error:'schema'});
  let timer;
  const abort=new AbortController();
  try{
   if(!session.current())return reply(401,{error:'session'});
   if(await admit(session)!==true)return reply(429,{error:'quota'});
   if(!session.current())return reply(401,{error:'session'});
   const result=await Promise.race([infer(tokens,abort.signal),new Promise((_,reject)=>{
    timer=setTimeout(()=>{abort.abort();reject(new Error());},timeoutMs);
   })]);
   if(!session.current())return reply(401,{error:'session'});
   if(!closed(result,'intent') || !requirements.get(result.intent)?.every(t=>tokens.includes(t)))return reply(502,{error:'invalid_plan'});
   return reply(200,{version:1,intent:result.intent});
  }catch(e){return failure(e);}
  finally {clearTimeout(timer);}
 };
}
