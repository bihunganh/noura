// Offline deployment reference. Bind a reviewed HTTPS VM origin explicitly in
// the future deployment change. No credentials; deployment config MUST retain
// verify_jwt=true. This reference stays disabled even if copied as-is.
import {createPhotoEdgeRelay} from './edge_relay.mjs';
const approvedVmOrigin: string | null = null;
const relay = approvedVmOrigin === null ? null : createPhotoEdgeRelay({
  upstreamOrigin: approvedVmOrigin,
  fetch: globalThis.fetch.bind(globalThis),
  isEnabled: () => false,
});
Deno.serve((request: Request) => relay === null
  ? new Response('{"error":"private_media_unavailable"}', {status:503,headers:{'content-type':'application/json','cache-control':'no-store, private, max-age=0'}})
  : relay(request));
