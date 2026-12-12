"""Fixed-route D1v3 HTTPS adapter. No network at import/construction.

Modern Management PAT + Storage secret stay in RAM. Only prepared CLI worker
may use live transport after owner start. Tests use numeric loopback only.
"""
import http.client
import ipaddress
import ssl
from urllib.parse import urlsplit

import sr2_activation_v2 as shared

PROJECT = 'wuhxwgbhioooibquvbrt'
MGMT = 'api.supabase.com'
STORAGE = PROJECT+'.supabase.co'
BUCKET = {'id':'progress-private','name':'progress-private','type':'STANDARD',
          'public':False,'file_size_limit':5242880,'allowed_mime_types':['image/jpeg'],
          'versioning_status':'DISABLED'}
ROUTES = {
 'REST_CONFIG_PRE':('GET',MGMT,f'/v1/projects/{PROJECT}/postgrest'),
 'REST_CONFIG_POST':('GET',MGMT,f'/v1/projects/{PROJECT}/postgrest'),
 'STORAGE_CONFIG_PRE':('GET',MGMT,f'/v1/projects/{PROJECT}/config/storage'),
 'STORAGE_CONFIG_POST':('GET',MGMT,f'/v1/projects/{PROJECT}/config/storage'),
 'BUCKET_PRE':('GET',STORAGE,'/storage/v1/bucket/progress-private'),
 'BUCKET_VERIFY':('GET',STORAGE,'/storage/v1/bucket/progress-private'),
 'BUCKET_POST':('GET',STORAGE,'/storage/v1/bucket/progress-private'),
 'BUCKET_CREATE':('POST',STORAGE,'/storage/v1/bucket'),
}


class Stop(Exception):
    def __init__(self): super().__init__('D1_HTTPS_STOP_REDACTED_NO_RETRY')


def need(ok):
    if not ok:raise Stop()


def schemas(value):
    import re
    need(type(value) is str and bool(value.strip()))
    result=[x.strip() for x in value.split(',')]
    need(len(result)==len(set(result)) and all(re.fullmatch('[a-z_][a-z0-9_]*',x) for x in result))
    need(not {'noura_media_api','noura_media_private'}&set(result))
    return result


def sanitize(slot,status,raw):
    need(slot in ROUTES)
    if slot=='BUCKET_PRE' and status==404:return {'status':404,'bucket':None}
    need(status==200 and type(raw) is dict)
    if slot.startswith('REST_CONFIG'):
        exposed=schemas(raw['db_schema'])
        extra=schemas(raw['db_extra_search_path']) if raw.get('db_extra_search_path','').strip() else []
        # JWT secret may be returned by provider; never include raw config in a
        # receipt/output. Full hash detects other changes without disclosing it.
        return {'status':200,'schemas':exposed,'extra_search_path':extra,'config_sha256':shared.sha(shared.canonical(raw))}
    if slot.startswith('STORAGE_CONFIG'):
        need(type(raw['fileSizeLimit']) is int and raw['fileSizeLimit']>=5242880)
        need(raw['capabilities']['object_versioning'] is True)
        need(type(raw['migrationVersion']) is str and bool(raw['migrationVersion']))
        return {'status':200,'object_versioning':True,'file_size_limit':raw['fileSizeLimit'],
                'migration_version':raw['migrationVersion'],'config_sha256':shared.sha(shared.canonical(raw))}
    if slot=='BUCKET_CREATE':
        need(raw=={'name':'progress-private'})
        return {'status':200,'name':'progress-private'}
    expected={k:v for k,v in BUCKET.items() if k!='type'}
    need(all(k in raw and raw[k]==v for k,v in expected.items()) and raw['public'] is False
         and type(raw['file_size_limit']) is int)
    # Current GET bucket route may omit type/lifecycle. Do not invent them;
    # exact STANDARD/null lifecycle is separately verified in SQL catalog.
    if 'type' in raw:need(raw['type']=='STANDARD')
    return {'status':200,'bucket':expected}


class Wire:
    def __init__(self,keys,*,test_origin=None):
        need(set(keys)=={'management','storage'})
        need(keys['management'].startswith('sbp_') and keys['storage'].startswith('sb_secret_'))
        need(all(type(v) is str and len(v)<=4096 and not any(c.isspace() for c in v) for v in keys.values()))
        self.keys=dict(keys);self.test_origin=test_origin;self.used=set()
        if test_origin:
            u=urlsplit(test_origin)
            need(u.scheme=='http' and u.username is None and u.password is None and not u.path and
                 not u.query and not u.fragment and u.port and str(ipaddress.ip_address(u.hostname)) in ('127.0.0.1','::1'))
            need(keys=={'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'})

    def dispatch(self,slot):
        try:return self._dispatch(slot)
        except Exception:raise Stop() from None

    def _dispatch(self,slot):
        need(slot in ROUTES and slot not in self.used)
        if not self.test_origin:
            # Late import avoids a cycle. This check happens before every socket.
            import d1_deployment_v03_retry1 as controller
            p=controller.check_package();controller.permit(p,postflight=slot.endswith('POST'))
            broker=controller.Broker.open(p,postflight=slot.endswith('POST'))
            request_hash=broker.request_hash(slot)
            need(not (broker.root/'assessment.json').exists())
            need(not (broker.root/(slot+'.reply.json')).exists() and not (broker.root/(slot+'.rejected.json')).exists())
            if slot not in controller.POST:need(not broker.stopped())
            if slot=='BUCKET_CREATE':broker.mutation_gate(slot)
            controller.write(broker.root/(slot+'.https-sent.json'),{'slot':slot,'request_sha256':request_hash})
        self.used.add(slot)
        method,host,path=ROUTES[slot]
        headers={'Cache-Control':'no-store','Content-Type':'application/json'}
        if host==MGMT:headers['Authorization']='Bearer '+self.keys['management']
        else:headers['apikey']=self.keys['storage']
        body=shared.canonical(BUCKET) if slot=='BUCKET_CREATE' else None
        if self.test_origin:
            u=urlsplit(self.test_origin);connection=http.client.HTTPConnection(u.hostname,u.port,timeout=15)
            headers['X-Synthetic-Upstream']=host
        else:connection=http.client.HTTPSConnection(host,443,timeout=15,context=ssl.create_default_context())
        try:
            connection.request(method,path,body,headers)
            response=connection.getresponse()
            if slot=='BUCKET_PRE' and response.status==404:return sanitize(slot,404,None)
            need(response.status==200 and response.getheader('Content-Type','').split(';')[0].strip()=='application/json')
            data=response.read(65537);need(len(data)<=65536)
            return sanitize(slot,response.status,shared.decode(data))
        except Exception:raise Stop() from None
        finally:connection.close()

    def clear(self):self.keys.clear()
