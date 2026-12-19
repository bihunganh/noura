// Inject transport only from an approved authenticated Edge entrypoint.
// Provider requests contain only the controlled token sequence.
const allowed = new Set('sum average compare describe missing meal training record measurement milestone add set amount date range current question'.split(' '));
const names='nutrition workout records measurements photos analyze food workingSet weight clarify refuse'.split(' ');
export function createInference({send,key,model}) {
 if (!key || model!=='gemini-3.5-flash-lite'||typeof send!=='function') throw Error('Provider unavailable');
 return async (tokens,signal)=>{
  if(!Array.isArray(tokens)||!tokens.length||tokens.length>16||!tokens.every(x=>allowed.has(x)))throw Error('Invalid tokens');
  const body={model,store:false,
   input:'Classify one Vietnamese diary request represented by ordered semantic tokens. Choose clarify if ambiguous. Never output values or commands. Use food, workingSet or weight only with add. Tokens: '+tokens.join(' '),
   response_format:{type:'text',mime_type:'application/json',schema:{type:'object',properties:{intent:{type:'string',enum:names}},required:['intent'],additionalProperties:false}}};
  const response=await send('https://generativelanguage.googleapis.com/v1beta/interactions',{
   method:'POST',signal,redirect:'error',headers:{'x-goog-api-key':key,'Content-Type':'application/json','Api-Revision':'2026-05-20'},body:JSON.stringify(body)});
  if(!response.ok)throw Object.assign(Error('Provider unavailable'),{status:response.status});
  const payload=await response.json(),last=payload.steps?.at(-1);
  if(payload.status!=='completed'||last?.type!=='model_output'||last.content?.length!==1||last.content[0].type!=='text')throw Error('Incomplete');
  const parsed=JSON.parse(last.content[0].text);
  if(Object.keys(parsed).length!==1||!names.includes(parsed.intent))throw Error('Invalid result');
  return {version:1,intent:parsed.intent};
 };
}
