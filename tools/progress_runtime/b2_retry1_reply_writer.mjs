// Local-only spool. No Supabase client, network, credentials or ledger mutation.
import {open, readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';

const digest = value => createHash('sha256').update(value).digest('hex');

/// Returns success only after exclusive creation, flush, close and byte readback.
/// The host must check the tool result AND this receipt before accept-admin.
/// A reset or failed write does not permit another connector request.
export async function writeVerifiedJsonExclusive(path, frame) {
  const encoded = JSON.stringify(frame);
  if (encoded === undefined || Buffer.byteLength(encoded) > 4 * 1024 * 1024) {
    throw new Error('B2R1_FRAME_INVALID');
  }
  const bytes = Buffer.from(encoded, 'utf8');
  const handle = await open(path, 'wx');
  try {
    await handle.writeFile(bytes);
    await handle.sync();
  } finally {
    await handle.close();
  }
  const actual = await readFile(path);
  if (!actual.equals(bytes)) throw new Error('B2R1_REPLY_READBACK_MISMATCH');
  JSON.parse(actual.toString('utf8'));
  return {status: 'VERIFIED_LOCAL_REPLY', bytes: actual.length, sha256: digest(actual)};
}
