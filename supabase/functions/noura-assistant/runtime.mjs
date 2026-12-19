// Hosted Supabase supplies the public key ring. Only the default publishable
// key is eligible. Do not enumerate keys or fall back to a privileged client.
import { createPilot } from './pilot.mjs';

export function runtimeHandler(read, send) {
  const disabled = () => new Response(null, {
    status: 503, headers: { 'Cache-Control': 'no-store' },
  });
  try {
    if (read('NOURA_M5_PILOT') !== 'approved-v1') return disabled;
    let publishable = read('NOURA_M5_PUBLISHABLE');
    if (publishable === undefined) {
      const keys = JSON.parse(read('SUPABASE_PUBLISHABLE_KEYS') ?? '{}');
      if (!keys || typeof keys !== 'object' || Array.isArray(keys) ||
          !Object.hasOwn(keys, 'default')) return disabled;
      publishable = keys.default;
    }
    if (typeof publishable !== 'string' || !/^sb_publishable_[a-zA-Z0-9_-]+$/.test(publishable)) {
      return disabled;
    }
    return createPilot({
      enabled: true,
      url: read('SUPABASE_URL'),
      publishable,
      providerKey: read('NOURA_M5_GEMINI'),
      // Model and vocabulary are server choices only. An old audio pilot flag stays closed.
      groq: read('NOURA_M6_VOICE') === 'groq-v1' ? {
        key: read('GROQ_API_KEY'),
        model: read('NOURA_M6_VOICE_MODEL'),
        promptMode: read('NOURA_M6_VOICE_PROMPT') ?? 'on',
      } : null,
      send,
    });
  } catch {
    return disabled;
  }
}
