import {createPhotoReadHandler} from './handler.mjs';

// Platform-injected server environment only. Never request/export these values
// into Flutter, tool output, logs or deployment source. No SDK/dependency fetch.
Deno.serve(createPhotoReadHandler({
  baseUrl: Deno.env.get('SUPABASE_URL'),
  publicKey: Deno.env.get('SUPABASE_ANON_KEY'),
  serviceKey: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
  diagnostic: ({stage,code}) => console.info(`NOURA_READ_DENIED ${stage} ${code}`),
}));
