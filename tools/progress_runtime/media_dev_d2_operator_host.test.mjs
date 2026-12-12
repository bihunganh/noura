import test from 'node:test';
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {readFile,access} from 'node:fs/promises';
import {randomUUID} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import {createMetadataSession,start} from './media_dev_d2_operator_host.mjs';

const environment={SystemRoot:'C:\\Windows',WINDIR:'C:\\Windows',SystemDrive:'C:'};
function child(code){return spawn('C:/Python314/python.exe',['-B','-u','-c',code],{env:environment,windowsHide:true,stdio:['pipe','pipe','ignore']});}

test('persistent stdin survives two separate awaited metadata calls',async()=>{
  const p=child('import sys,json; print(json.dumps({"ready":True,"key_input":False,"DEV_calls":0}),flush=True)\nfor line in sys.stdin:\n c=json.loads(line); print(json.dumps({"action":c["action"],"DEV_calls":0}),flush=True)');
  const session=createMetadataSession(p);await session.ready;
  assert.equal((await session.call({action:'status'})).action,'status');
  assert.equal((await session.call({action:'close'})).action,'close');
  session.end();
});

test('child exits without output rather than opening an automatic retry',async()=>{
  const session=createMetadataSession(child('raise SystemExit(2)'));
  await assert.rejects(session.ready,/PRESERVE_NO_RETRY/);assert.equal(session.ended,true);
});

test('timeout closes input and never respawns',async()=>{
  const p=child('import sys,json; print(json.dumps({"ready":True}),flush=True); sys.stdin.read()');
  const session=createMetadataSession(p,{timeoutMs:1000});await session.ready;
  await assert.rejects(session.call({action:'status'}),/PRESERVE_NO_RETRY/);
  assert.equal(session.ended,true);
});

test('an accidental credential field or argument is never sent',async()=>{
  const p=child('import sys,json; print(json.dumps({"ready":True}),flush=True); sys.stdin.read()');
  const session=createMetadataSession(p);await session.ready;
  await assert.rejects(session.call({action:'status',apikey:'sb_secret_SYNTHETIC'}));
  session.end();
});

test('provider-key-looking child output is discarded before presentation',async()=>{
  const p=child('print(\'{"jwt_secret":"SYNTHETIC_PRIVATE_CANARY"}\',flush=True)');
  const session=createMetadataSession(p);await assert.rejects(session.ready,/PRESERVE_NO_RETRY/);
});

test('invalid run ID cannot launch an operator',async()=>{
  await assert.rejects(start('SYNTHETIC_NOT_A_RUN_UUID'));
});

test('real fixed operator cannot open a console or claim without owner authorization',async()=>{
  const root=fileURLToPath(new URL('../../',import.meta.url));
  const env=JSON.parse(await readFile(path.join(root,'docs/m3/PROGRESS_M3_DEV_D2_OPERATING_ENV_20261210.json'),'utf8'));
  const id=randomUUID();
  const grant=path.join(env.LOCALAPPDATA,'NouraAI/validation/m3-d2-authorizations',id+'.json');
  const claim=path.join(env.LOCALAPPDATA,'NouraAI/validation/m3-d2-console',id);
  await assert.rejects(access(grant));await assert.rejects(access(claim));
  await assert.rejects(start(id),/PRESERVE_NO_RETRY/);
  await assert.rejects(access(claim));await assert.rejects(start(id),/PRESERVE_NO_RETRY/);
});
