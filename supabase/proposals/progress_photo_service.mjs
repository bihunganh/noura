// Offline-built product composition. No env/key loading, listener, deployment,
// scheduling, schema changes or default activation. Existing pinned sources stay.
import {createProgressMediaHost} from './progress_media_host.mjs';
import {createProgressPrivateRpcFetch} from './progress_media_private_rpc.mjs';
import {createPinnedPhotoNormalizer} from './progress_photo_normalizer_port.mjs';
import {createProgressPhotoErasurePorts} from './progress_photo_erasure_ports.mjs';

const fail = () => { throw new Error('PRIVATE_MEDIA_UNAVAILABLE'); };
export function createProgressPhotoService({fetch, connect, publicKey, serverKey,
  normalizer, normalize:trustedNormalize, approvedBuildSha256, admit, admitWorker, verifyProviderContract,
  isEnabled = () => false, databaseRole = 'service_role', wallNow, monotonicNow}) {
  if (typeof admit !== 'function' || typeof admitWorker !== 'function' ||
      typeof verifyProviderContract !== 'function' || typeof isEnabled !== 'function') fail();
  const enabled = () => { try { return isEnabled() === true; } catch (_) { return false; } };
  const wire = createProgressPrivateRpcFetch({fetch, connect, serverKey, isEnabled:enabled, databaseRole});
  if (trustedNormalize !== undefined && typeof trustedNormalize !== 'function') fail();
  const normalize = trustedNormalize ?? createPinnedPhotoNormalizer(normalizer);
  const handle = createProgressMediaHost({fetch:wire, publicKey, serverKey,
    normalize, approvedBuildSha256, admit, isEnabled:enabled, wallNow, monotonicNow});
  const erasure = createProgressPhotoErasurePorts({fetch:wire, serverKey, verifyProviderContract, monotonicNow});
  const worker = async (args, dispatch) => {
    if (!enabled() || !(args?.signal instanceof AbortSignal) || args.signal.aborted) fail();
    const abort = new AbortController(), stop = () => abort.abort();
    let permit, released = false, listener;
    const release = () => {
      if (released || typeof permit !== 'function') return; released = true;
      try { const p = permit(); if (p?.catch) void p.catch(() => {}); } catch (_) { /* Redacted. */ }
    };
    const active = () => { if (!enabled() || abort.signal.aborted) fail(); };
    args.signal.addEventListener('abort', stop, {once:true});
    const timer = setTimeout(stop, 15000);
    const stopped = new Promise((_, reject) => { listener = () => reject(new Error('PRIVATE_MEDIA_UNAVAILABLE')); abort.signal.addEventListener('abort', listener, {once:true}); });
    const call = async work => { active(); const v = await Promise.race([Promise.resolve().then(() => { active(); return work(); }), stopped]); active(); return v; };
    if (args.signal.aborted) stop();
    try {
      // Trusted worker identity/capacity is supplied by server infrastructure,
      // never a user principal/header, fabricated provider proof or timer.
      const pending = Promise.resolve().then(() => { active(); return admitWorker({signal:abort.signal, operation:'photo-erasure-worker', ownerId:args.ownerId, photoId:args.photoId, commandId:args.commandId}); });
      void pending.then(late => { permit = late; if (abort.signal.aborted || !enabled()) release(); }, () => {});
      permit = await call(() => pending);
      if (typeof permit !== 'function') fail();
      return await call(() => (dispatch ? erasure.eraseOnce({...args, signal:abort.signal}) : erasure.reconcile({...args, signal:abort.signal})));
    } catch (_) { fail(); }
    finally { clearTimeout(timer); args.signal.removeEventListener('abort', stop); abort.signal.removeEventListener('abort', listener); stop(); release(); }
  };
  // Physical delete is NOT mounted as an HTTP route. No automatic job discovery,
  // dispatch, retries, credential collection or activation is introduced.
  return Object.freeze({handle, eraseOnce:args => worker(args, true), reconcileErasure:args => worker(args, false)});
}
