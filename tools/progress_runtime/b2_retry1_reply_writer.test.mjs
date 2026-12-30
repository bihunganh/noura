import assert from 'node:assert/strict';
import {test} from 'node:test';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {writeVerifiedJsonExclusive} from './b2_retry1_reply_writer.mjs';

test('UTF8 and escaped SQL CRLF/LF roundtrip is exact and hash-bound', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'noura-b2r1-io-'));
  try {
    const path = join(dir, 'synthetic.json');
    const frame = {kind:'SYNTHETIC_ONLY', text:'Tiến trình', sql:'SELECT 1;\r\nSELECT 2;\n'};
    const receipt = await writeVerifiedJsonExclusive(path, frame);
    const bytes = await readFile(path);
    assert.equal(receipt.status, 'VERIFIED_LOCAL_REPLY');
    assert.equal(receipt.sha256, createHash('sha256').update(bytes).digest('hex'));
    assert.equal(receipt.bytes, bytes.length);
    assert.deepEqual(JSON.parse(bytes), frame);
    await assert.rejects(writeVerifiedJsonExclusive(path, {changed:true}), {code:'EEXIST'});
    assert.deepEqual(await readFile(path), bytes);
  } finally { await rm(dir, {recursive:true}); }
});

test('failed/missing-path write never returns a success receipt', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'noura-b2r1-io-'));
  try {
    await assert.rejects(writeVerifiedJsonExclusive(join(dir,'absent','frame.json'), {synthetic:true}), {code:'ENOENT'});
    await assert.rejects(writeVerifiedJsonExclusive(join(dir,'frame.json'), undefined), /B2R1_FRAME_INVALID/);
  } finally { await rm(dir, {recursive:true}); }
});

test('cyclic or oversized input is rejected before creating a reply file', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'noura-b2r1-io-'));
  try {
    const cycle = {}; cycle.self=cycle;
    const path = join(dir,'frame.json');
    await assert.rejects(writeVerifiedJsonExclusive(path,cycle), TypeError);
    await assert.rejects(writeVerifiedJsonExclusive(path, 'x'.repeat(4*1024*1024)), /B2R1_FRAME_INVALID/);
    await assert.rejects(readFile(path), {code:'ENOENT'});
  } finally { await rm(dir, {recursive:true}); }
});
