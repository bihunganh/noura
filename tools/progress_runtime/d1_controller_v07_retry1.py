"""Persistent key-free D1v07 RETRY1 controller; binary JSON frames, no backend auto-run."""
import argparse
import os
import struct
import sys
import base64
import hashlib

import d1_private_input_v04_retry1 as bridge

d=bridge.d
MAX_FRAME=2097152


def read_exact(stream,size):
    parts=[]
    while size:
        part=stream.read(size)
        if not part:raise bridge.header.SafeError()
        parts.append(part);size-=len(part)
    return b''.join(parts)


def read_frame(stream):
    prefix=stream.read(4)
    if not prefix:return None
    if len(prefix)<4:prefix+=read_exact(stream,4-len(prefix))
    size=struct.unpack('!I',prefix)[0]
    d.need(0<size<=MAX_FRAME)
    return d.operating.recording.strict_json(read_exact(stream,size).decode('utf-8'))


def send_frame(stream,value):
    data=d.canonical(value);d.need(0<len(data)<=MAX_FRAME)
    stream.write(struct.pack('!I',len(data))+data);stream.flush()


class Controller:
    def __init__(self,p):
        d.check_package();self.p=p;self.context=bridge.Context(p)
        d.need(not d.root_for(p).exists() and not d.permit_path(p).exists())
        d.write(self.context.root/'controller-start-intent.json',bridge.signed({
            'kind':'D1V07R1_CONTROLLER_ONE_SHOT','controller_pid':os.getpid(),
            'input_claim_sha256':self.context.claim_sha,'package_sha256':d.digest(d.PACKAGE),
            'manifest_sha256':d.digest(d.MANIFEST),'automatic_retry':False},self.context.controller_seal))
        self.finished=False
        self.inbound=None

    def abort_stream(self):
        if self.inbound is not None:
            state=self.inbound
            try:d.Broker.open(self.p,postflight=state['slot'] in d.POST).reject(state['slot'])
            except Exception:pass
            finally:state['data'].clear();self.inbound=None

    def stream(self,message):
        action=message['action']
        try:
            if action=='ACCEPT_BEGIN':
                d.need(self.inbound is None and set(message)=={'action','slot','total_bytes','sha256'})
                slot=message['slot'];d.need(slot in d.SLOTS and slot not in d.wire.ROUTES)
                d.need(type(message['total_bytes']) is int and 0<message['total_bytes']<=MAX_FRAME)
                d.need(bridge.model.hex64(message['sha256']))
                d.check_package();b=d.Broker.open(self.p,postflight=slot in d.POST)
                request=b.request_hash(slot)
                d.need(not any((b.root/(slot+suffix)).exists() for suffix in ('.reply.json','.rejected.json')))
                self.inbound={'slot':slot,'total':message['total_bytes'],'sha256':message['sha256'],
                    'request_sha256':request,'sequence':0,'data':bytearray()}
                return {'status':'MCP_RAM_STREAM_STARTED','request_sha256':request}
            d.need(self.inbound is not None)
            state=self.inbound;bridge.execution_permit(self.p,postflight=state['slot'] in d.POST)
            if action=='ACCEPT_CHUNK':
                d.need(set(message)=={'action','request_sha256','sequence','data_b64'})
                d.need(message['request_sha256']==state['request_sha256'] and type(message['sequence']) is int
                    and message['sequence']==state['sequence'] and type(message['data_b64']) is str and len(message['data_b64'])<=43692)
                data=base64.b64decode(message['data_b64'],validate=True)
                d.need(0<len(data)<=32768 and len(state['data'])+len(data)<=state['total'])
                state['data'].extend(data);state['sequence']+=1
                return {'status':'MCP_RAM_CHUNK_ACCEPTED','sequence':message['sequence']}
            d.need(action=='ACCEPT_END' and set(message)=={'action','request_sha256'}
                and message['request_sha256']==state['request_sha256'])
            d.need(len(state['data'])==state['total'] and hashlib.sha256(state['data']).hexdigest()==state['sha256'])
            value=d.operating.recording.strict_json(bytes(state['data']).decode('utf-8'))
            d.check_package();b=d.Broker.open(self.p,postflight=state['slot'] in d.POST)
            d.need(b.request_hash(state['slot'])==state['request_sha256'])
            result=b.accept(state['slot'],value);state['data'].clear();self.inbound=None
            return result
        except Exception:
            self.abort_stream();raise

    def execute(self,message):
        d.need(type(message) is dict and type(message.get('action')) is str)
        action=message['action']
        if action in ('ACCEPT_BEGIN','ACCEPT_CHUNK','ACCEPT_END'):return self.stream(message)
        d.need(self.inbound is None)
        d.check_package()
        if action in ('BEGIN','READY','FINALIZE'):
            d.need(set(message)=={'action'})
            if action=='BEGIN':return bridge.begin(self.p)
            if action=='READY':return bridge.status(self.p)
            result=bridge.finalize(self.p);self.finished=True;return result
        if action in ('REQUEST','HTTP','UNKNOWN'):
            d.need(set(message)=={'action','slot'})
            slot=message['slot'];d.need(type(slot) is str and slot in d.SLOTS)
            if action=='REQUEST':
                d.need(slot not in d.wire.ROUTES)
                return d.Broker.open(self.p,postflight=slot in d.POST).request(slot)
            if action=='HTTP':
                d.need(slot in d.wire.ROUTES)
                return bridge.http_slot(self.p,slot)
            d.Broker.open(self.p,postflight=True).reject(slot)
            return {'status':'UNKNOWN_RECORDED_NO_RETRY'}
        if action=='ACCEPT':
            d.need(set(message)=={'action','slot','reply'})
            slot=message['slot'];d.need(type(slot) is str and slot in d.SLOTS and slot not in d.wire.ROUTES)
            return d.Broker.open(self.p,postflight=slot in d.POST).accept(slot,message['reply'])
        if action=='REVIEW_AUDIT':
            d.need(set(message)=={'action','review'})
            d.Broker.open(self.p).review(message['review'])
            return {'status':'SOURCE_REVIEW_RECORDED'}
        raise bridge.header.SafeError()

    def close(self):
        self.abort_stream()
        uncertain=(d.root_for(self.p)/'PROJECT_PRE.dispatched.json').exists()
        requested=False
        if not uncertain and not self.finished:
            try:bridge.close_worker(self.p);requested=True
            except Exception:pass
        d.write(self.context.root/'controller-exit.json',bridge.signed({
            'kind':'D1V07R1_CONTROLLER_EXIT','backend_intent_requires_postflight':uncertain,
            'assessment_finalized':self.finished,'pre_dispatch_close_requested':requested,
            'automatic_retry':False},self.context.controller_seal))


def serve(input_stream,output_stream):
    p=d.check_package();controller=Controller(p)
    send_frame(output_stream,{'ok':True,'result':{'status':'CONTROLLER_OPEN_NO_BACKEND',
        'run_id':p['planned_run_id'],'DEV_calls':0,'provider_keys_received':False,'runtime_gate':False}})
    try:
        while not controller.finished:
            message=read_frame(input_stream)
            if message is None:break
            try:result=controller.execute(message);response={'ok':True,'result':result}
            except Exception as error:
                if isinstance(error,bridge.phase.ChannelRejected):
                    code={'phase':error.phase,'code':error.code}
                else:code={'phase':'CONTROL','code':'REJECTED_PRESERVE_NO_RETRY'}
                response={'ok':False,'error':code,'automatic_retry':False}
            send_frame(output_stream,response)
    finally:controller.close()


def main(argv=None):
    parser=argparse.ArgumentParser();parser.add_argument('--serve',action='store_true');a=parser.parse_args(argv)
    if not a.serve:
        print('{"status":"PREPARED_KEY_FREE_CONTROLLER_NOT_STARTED","DEV_calls":0}');return 0
    try:serve(sys.stdin.buffer,sys.stdout.buffer);return 0
    except Exception:
        print('D1V07R1_CONTROLLER_STOP_REDACTED_PRESERVE_NO_RETRY',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
