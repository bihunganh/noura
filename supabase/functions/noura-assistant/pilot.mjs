// Candidate only. All I/O is injected. No implicit URL, credentials, logging or retry.
import { assistantHandler, CallerDenied, reply } from './handler.mjs';
import { createInference } from './provider.mjs';
import { groqVoice } from './voice.mjs';

const project = 'https://wuhxwgbhioooibquvbrt.supabase.co';
const topics = ['meal','training','record','measurement','milestone','describe'];
const modifiers = ['sum','average','compare','missing'];

export function isReadPlan(tokens) {
  if (tokens.length < 3 || tokens[0] !== 'question' ||
      !topics.includes(tokens[1]) || tokens.at(-1) !== 'range') return false;
  let index = -1;
  for (const token of tokens.slice(2,-1)) {
    const next = modifiers.indexOf(token);
    if (next <= index) return false;
    index = next;
  }
  return true;
}

function deny(status) {
  return Response.json({error:status === 401 ? 'session' : 'unavailable'},
    {status,headers:{'Cache-Control':'no-store'}});
}

export function createPilot({enabled, url, publishable, providerKey, send, groq}) {
  if (enabled !== true || url !== project || typeof send !== 'function' ||
      !/^sb_publishable_[a-zA-Z0-9_-]+$/.test(publishable ?? '')) return () => deny(503);
  // Isolate credentials and availability. Never route a failed call to the other provider.
  const infer = typeof providerKey === 'string' && providerKey.trim()
    ? createInference({send,key:providerKey,model:'gemini-3.5-flash-lite'}) : null;
  const voice = groq && groqVoice({...groq, send});
  return async request => {
    const audio = request.headers.get('content-type')?.toLowerCase() === 'audio/wav';
    if (audio ? !voice : !infer) return deny(503);
    if (!audio && request.headers.has('x-noura-voice')) return reply(415,{error:'type'});
    const deadline = AbortSignal.any([request.signal, AbortSignal.timeout(audio ? 15000 : 8000)]);
    let bearer;
    async function gate(reserve) {
      deadline.throwIfAborted();
      const response = await send(project + '/rest/v1/rpc/m5_assistant_admit_v2',{
        method:'POST',redirect:'error',signal:deadline,
        headers:{apikey:publishable,authorization:bearer,'Content-Type':'application/json'},
        body:JSON.stringify({p_reserve:reserve})
      });
      if (response.status === 401 || response.status === 403) throw new CallerDenied(response.status);
      if (response.status !== 200) throw Error();
      const result = await response.json();
      if (result === 'denied') throw new CallerDenied(403);
      if (reserve && result === 'quota') return false;
      if (result !== (reserve ? 'reserved' : 'allowed')) throw Error();
      return true;
    }
    // PostgREST validates the JWT. The security definer checks live caller
    // and pilot membership. The edge never derives identity from claims.
    async function authenticate(auth) {
      if (!/^Bearer [a-zA-Z0-9._-]{1,8192}$/.test(auth ?? '')) return null;
      bearer = auth;
      await gate(false);
      return {current:() => !deadline.aborted};
    }
    const handler = audio ? req => voice(req, {authenticate, gate, deadline}) : assistantHandler({
      authenticate,
      acceptPlan: isReadPlan,
      admit: () => gate(true),
      infer: async (tokens,signal) => {
        const combined = AbortSignal.any([deadline,signal]);
        combined.throwIfAborted();
        const output = await infer(tokens,combined);
        combined.throwIfAborted();
        await gate(false);
        return output;
      },
      timeoutMs:7000
    });
    if (deadline.aborted) return deny(503);
    let expire;
    try {
      return await Promise.race([handler(request),new Promise(resolve=>{
        expire = () => resolve(deny(503));
        deadline.addEventListener('abort',expire,{once:true});
      })]);
    } catch { return deny(503); }
    finally { deadline.removeEventListener('abort',expire); }
  };
}
