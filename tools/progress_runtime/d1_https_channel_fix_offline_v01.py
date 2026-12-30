"""D1v04 fixed routes + typed safe outcome; all live gates checked before socket."""
import http.client
import ipaddress
import ssl
import d1_channel_phase_offline_v01 as phase
from urllib.parse import urlsplit

import d1_https_diagnostic_v03 as diagnostic

shared=diagnostic.s
old=diagnostic.w
ROUTES=old.ROUTES;BUCKET=old.BUCKET;MGMT=old.MGMT;STORAGE=old.STORAGE
schemas=old.schemas;sanitize=old.sanitize;Stop=old.Stop;need=old.need
_REAL_TLS_FACTORY=http.client.HTTPSConnection
SYNTHETIC_KEYS={'management':'sbp_FAKE_6653f7',
                'storage':'sb_secret_FAKE_6653f7'}


class Wire:
    def __init__(self,keys,*,test_origin=None):
        need(keys==SYNTHETIC_KEYS or keys=={'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'})
        import d1_header_input_offline_v01 as header
        need(header.check_keys(keys)['accepted'])
        need(set(keys)=={'management','storage'})
        need(all(type(v) is str and len(v)<=4096 and not any(c.isspace() for c in v) for v in keys.values()))
        need(keys['management'].startswith('sbp_') and keys['storage'].startswith('sb_secret_'))
        self.keys=dict(keys);self.test_origin=test_origin;self.used=set()
        if test_origin is not None:self.test_endpoint()

    def test_endpoint(self):
        u=urlsplit(self.test_origin)
        need(u.scheme=='http' and u.username is None and u.password is None and not u.path and not u.query and not u.fragment and u.port)
        need(str(ipaddress.ip_address(u.hostname)) in ('127.0.0.1','::1'))
        need(self.keys=={'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'})
        return u.hostname,u.port

    def dispatch(self,slot):
        # Admission errors cannot be dressed up as an HTTP observation.
        try:
            need(slot in ROUTES and slot not in self.used)
            if self.test_origin is None:
                import d1_deployment_channel_fix_offline_v01 as controller
                try:p=controller.check_package()
                except Exception:raise phase.ChannelRejected('SOURCE','SOURCE_REJECTED') from None
                controller.permit(p,postflight=slot in controller.POST)
                b=controller.Broker.open(p,postflight=slot in controller.POST)
                import d1_private_input_channel_fix_offline_v01 as bridge
                bridge.require_dynamic_binding(b);request_hash=b.request_hash(slot)
                need(not (b.root/'assessment.json').exists() and not (b.root/(slot+'.reply.json')).exists() and not (b.root/(slot+'.rejected.json')).exists())
                if slot not in controller.POST:need(not b.stopped())
                if slot=='BUCKET_CREATE':b.mutation_gate(slot)
                need(http.client.HTTPSConnection is not _REAL_TLS_FACTORY)  # Offline constructor injection required.
                controller.write(b.root/(slot+'.https-sent.json'),{'slot':slot,'request_sha256':request_hash})
            else:self.test_endpoint()
            self.used.add(slot)
        except phase.ChannelRejected:raise
        except Exception:raise Stop() from None
        method,host,path=ROUTES[slot]
        headers={'Cache-Control':'no-store','Content-Type':'application/json'}
        headers.update({'Authorization':'Bearer '+self.keys['management']} if host==MGMT else {'apikey':self.keys['storage']})
        body=shared.canonical(BUCKET) if slot=='BUCKET_CREATE' else None
        source='FIXED_TLS' if self.test_origin is None else 'NUMERIC_LOOPBACK'
        try:
            if self.test_origin is not None:
                address,port=self.test_endpoint();connection=http.client.HTTPConnection(address,port,timeout=15)
                headers['X-Synthetic-Upstream']=host
            else:connection=http.client.HTTPSConnection(host,443,timeout=15,context=ssl.create_default_context())
        except Exception as error:
            o=diagnostic.observation(slot,source);o.update(phase='CONNECT',code=diagnostic.exception_code(error),slot_consumed=True)
            return diagnostic.validate_result(slot,{'diagnostic':o,'summary':None},source)
        return diagnostic.observe(slot,connection,source,headers,body)

    def clear(self):self.keys.clear()
