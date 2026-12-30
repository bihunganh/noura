// One authenticated WAV -> one transcription. No storage, retries or business actions.
import {reply, failure} from './handler.mjs';

const models = ['whisper-large-v3', 'whisper-large-v3-turbo'];
const prompts = {
  'food-v1': 'Tiếng Việt về thực phẩm và khẩu phần: cơm trắng, ức gà, trứng luộc, phở bò, bún chả, khoai lang, yến mạch, whey protein, gam, ký, lạng, bát, chén, quả, hộp, muỗng.',
  'workout-v1': 'Tiếng Việt về tập gym: Bench Press, Squat, Deadlift, Dumbbell Curl, Lat Pulldown, Leg Press, kilogram, ký, set, rep, lần, hiệp.',
};
const maxBytes = 44 + 32000 * 20;
const tooLarge = () => reply(413, {error: 'size'});

// Never allocate based on an untrusted content length. Enforce the limit on chunked bodies too.
async function boundedBody(message, limit, signal) {
  if (!message.body) return new Uint8Array();
  const reader = message.body.getReader();
  const bytes = new Uint8Array(limit);
  const stop = () => { reader.cancel().catch(() => {}); };
  signal.addEventListener('abort', stop, {once: true});
  try {
    let offset = 0;
    for (;;) {
      signal.throwIfAborted();
      const {done, value} = await reader.read();
      signal.throwIfAborted();
      if (done) return bytes.subarray(0, offset);
      if (offset + value.length > limit) {
        stop();
        bytes.fill(0);
        return null;
      }
      bytes.set(value, offset);
      offset += value.length;
    }
  } catch (error) {
    bytes.fill(0);
    throw error;
  } finally {
    signal.removeEventListener('abort', stop);
    reader.releaseLock();
  }
}

// Require a canonical 44-byte header. Additional metadata chunks are intentionally unsupported.
function wavIssue(bytes) {
  if (bytes.length < 8044 || bytes.length % 2) return 'schema';
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
  const u32 = offset => view.getUint32(offset, true);
  const u16 = offset => view.getUint16(offset, true);
  if (u32(0) !== 0x46464952 || u32(4) !== bytes.length - 8 ||
      u32(8) !== 0x45564157 || u32(12) !== 0x20746d66 || u32(16) !== 16 ||
      u16(20) !== 1 || u16(22) !== 1 || u32(24) !== 16000 || u32(28) !== 32000 ||
      u16(32) !== 2 || u16(34) !== 16 || u32(36) !== 0x61746164 ||
      u32(40) !== bytes.length - 44) return 'schema';
  for (let i = 44; i < bytes.length; i += 2) {
    if (Math.abs(view.getInt16(i, true)) >= 64) return null;
  }
  return 'silence';
}

async function transcribe(send, key, model, prompt, bytes, signal) {
  const body = new FormData();
  body.append('file', new Blob([bytes], {type: 'audio/wav'}), 'speech.wav');
  body.append('model', model);
  body.append('language', 'vi');
  body.append('temperature', '0');
  body.append('response_format', 'json');
  if (prompt) body.append('prompt', prompt);

  signal.throwIfAborted();
  const response = await send('https://api.groq.com/openai/v1/audio/transcriptions', {
    method: 'POST', signal, redirect: 'error', headers: {Authorization: 'Bearer ' + key}, body,
  });
  if (response.status !== 200) {
    await response.body?.cancel().catch(() => {});
    throw Object.assign(new Error(), {status: response.status});
  }
  const raw = await boundedBody(response, 16384, signal);
  if (!raw) throw Error();
  try {
    const data = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(raw));
    // Groq's json response usually omits model. If present, require the requested ID.
    if (typeof data?.text !== 'string' || 'error' in data ||
        ('model' in data && data.model !== model)) throw Error();
    const transcript = data.text.trim();
    if (transcript.length > 500 || /[\p{C}\p{Zl}\p{Zp}]/u.test(transcript)) throw Error();
    return transcript;
  } finally { raw.fill(0); }
}

export function groqVoice({send, key, model = 'whisper-large-v3', promptMode = 'off'}) {
  if (typeof key !== 'string' || !/^[!-~]{1,1024}$/.test(key) ||
      !models.includes(model) || !['off', 'on'].includes(promptMode)) return null;
  return async (request, {authenticate, gate, deadline}) => {
    if (request.method !== 'POST') return reply(405, {error: 'method'});
    const context = request.headers.get('x-noura-voice');
    if (!Object.hasOwn(prompts, context)) return reply(403, {error: 'denied'});
    if (request.headers.has('content-encoding')) return reply(415, {error: 'type'});
    if (Number(request.headers.get('content-length')) > maxBytes) return tooLarge();
    let bytes;
    try {
      const session = await authenticate(request.headers.get('authorization'));
      if (!session) return reply(401, {error: 'session'});
      deadline.throwIfAborted();
      bytes = await boundedBody(request, maxBytes, deadline);
      if (!bytes) return tooLarge();
      const problem = wavIssue(bytes);
      if (problem) return reply(422, {error: problem});
      if (!await gate(true)) return reply(429, {error: 'quota'});
      deadline.throwIfAborted();
      const prompt = promptMode === 'on' ? prompts[context] : null;
      const transcript = await transcribe(send, key, model, prompt, bytes, deadline);
      deadline.throwIfAborted();
      await gate(false);
      deadline.throwIfAborted();
      if (!transcript || !/[\p{L}\p{N}]/u.test(transcript) || transcript === prompt) {
        return reply(422, {error: 'silence'});
      }
      return reply(200, {version: 1, transcript, model});
    } catch (error) { return failure(error); }
    finally { bytes?.fill(0); }
  };
}
