// Thin persistent-stdin adapter for the existing Node REPL host. No key input,
// grant issuer, provider client, retry, or private-console output forwarding.
import {spawn} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import path from 'node:path';

const root=fileURLToPath(new URL('../../',import.meta.url));
const packetFile='docs/m3/PROGRESS_M3_DEV_D2_OPERATING_PACKET_20261210.json';
const envFile='docs/m3/PROGRESS_M3_DEV_D2_OPERATING_ENV_20261210.json';
const selfFile='tools/progress_runtime/media_dev_d2_operator_host.mjs';
const entryFile='tools/progress_runtime/media_dev_d2_console.py';
const usedRuns=new Set();
const fail=()=>new Error('D2_OPERATOR_HOST_STOP_PRESERVE_NO_RETRY');
const need=x=>{if(!x)throw fail();};
const actions=new Set(['connect','status','bind','request','mcp-outcome','http','assess','finish','close']);

function safeOutput(value,depth=0){
  need(depth<24);
  if(typeof value==='string')need(!/(?:sbp_|sb_secret_)[A-Za-z0-9_-]+/.test(value));
  if(value&&typeof value==='object')for(const [k,v] of Object.entries(value)){
    need(!['apikey','authorization','jwt_secret','management','storage','password'].includes(k.toLowerCase()));
    safeOutput(v,depth+1);
  }
  return value;
}

export function createMetadataSession(child,{timeoutMs=45000}={}){
  need(child?.stdin&&child?.stdout&&Number.isFinite(timeoutMs)&&timeoutMs>0);
  let buffer='',ended=false,busy=false,waiter=null;
  const queued=[];
  const stop=()=>{
    if(ended)return;
    ended=true;buffer='';queued.length=0;
    if(waiter){clearTimeout(waiter.timer);waiter.reject(fail());waiter=null;}
    child.stdin.end();
  };
  child.stdin.on('error',stop);child.on('error',stop);child.on('exit',stop);
  child.stdout.setEncoding('utf8');
  child.stdout.on('data',chunk=>{
    if(ended)return;
    try{
      buffer+=chunk;need(Buffer.byteLength(buffer,'utf8')<=32768);
      let at;
      while((at=buffer.indexOf('\n'))>=0){
        const line=buffer.slice(0,at);buffer=buffer.slice(at+1);
        const value=safeOutput(JSON.parse(line));need(value&&typeof value==='object'&&!Array.isArray(value));
        if(waiter){const w=waiter;waiter=null;clearTimeout(w.timer);w.resolve(value);}
        else{need(queued.length<1);queued.push(value);}
      }
    }catch{stop();}
  });
  const next=()=>new Promise((resolve,reject)=>{
    if(queued.length){resolve(queued.shift());return;}
    if(ended){reject(fail());return;}
    need(waiter===null);
    const timer=setTimeout(stop,timeoutMs);
    waiter={resolve,reject,timer};
  });
  const ready=next();
  return {
    ready,
    async call(command){
      need(!ended&&!busy&&command&&typeof command==='object'&&actions.has(command.action));
      const allowed=command.action==='mcp-outcome'?['action','slot','observation']:
        ['request','http'].includes(command.action)?['action','slot']:
        ['assess','finish'].includes(command.action)?['action','manual_signoff']:['action'];
      need(Object.keys(command).every(k=>allowed.includes(k)));
      const raw=JSON.stringify(command);need(Buffer.byteLength(raw,'utf8')<=2097151);
      busy=true;
      try{child.stdin.write(raw+'\n');return await next();}
      catch{stop();throw fail();}finally{busy=false;}
    },
    end(){child.stdin.end();},
    get ended(){return ended;},
  };
}

export async function start(runId){
  need(typeof runId==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(runId));
  need(!usedRuns.has(runId));usedRuns.add(runId);
  const packet=JSON.parse(await readFile(path.join(root,packetFile),'utf8'));
  need(packet.execution_authorized===false&&packet.input_collection_authorized===false);
  for(const name of [selfFile,envFile,entryFile]){
    const data=await readFile(path.join(root,name));need(createHash('sha256').update(data).digest('hex')===packet.source_sha256[name]);
  }
  const environment=JSON.parse(await readFile(path.join(root,envFile),'utf8'));
  const allowed=new Set(['SystemDrive','SystemRoot','WINDIR','TEMP','TMP','PATH','PATHEXT','LOCALAPPDATA','APPDATA','USERPROFILE',
    'HOMEDRIVE','HOMEPATH','COMSPEC','ProgramData','ProgramFiles','ProgramFiles(x86)','ProgramW6432','CommonProgramFiles',
    'CommonProgramFiles(x86)','CommonProgramW6432','PSModulePath','PYTHONIOENCODING']);
  need(Object.entries(environment).every(([k,v])=>allowed.has(k)&&typeof v==='string'&&!/[\0\r\n]/.test(v)));
  // Never inherit the REPL process environment, credentials, proxy or NODE flags.
  const child=spawn('C:/Python314/python.exe',['-B','-u',path.join(root,entryFile),'--operate','--run-id',runId],
    {cwd:root,env:environment,windowsHide:true,stdio:['pipe','pipe','ignore']});
  const session=createMetadataSession(child);
  await session.ready;
  return session;
}
