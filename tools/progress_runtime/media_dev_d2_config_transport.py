"""D2 operating adapter: never hash a full secret-bearing config response.

The immutable observer sees selected non-secret fields only. Full configuration
parity is compared in worker RAM, exported as a boolean, then cleared on close.
"""
from copy import deepcopy
import http.client
import io
import json
import math
import os
import re
import ssl

import media_dev_d2_channel as c


class SelectedResponse:
    status = 200
    def __init__(self, value): self.data = io.BytesIO(c.canonical(value))
    def read(self, count): return self.data.read(count)
    def getheader(self, name, default=None): return 'application/json' if name.lower() == 'content-type' else default


def select_response(response, slot, cache, parity):
    if not slot.startswith(('REST_CONFIG', 'STORAGE_CONFIG')) or response.status != 200: return response
    c.need(response.getheader('Content-Type', '').split(';')[0].strip() == 'application/json')
    raw = response.read(65537); c.need(type(raw) is bytes and len(raw) <= 65536)
    value = c.decode(raw); c.need(type(value) is dict)
    kind = slot.rsplit('_', 1)[0]
    if slot.endswith('_PRE'): cache[kind] = deepcopy(value)
    else: parity[kind] = value == cache[kind] if kind in cache else None
    if kind == 'REST_CONFIG':
        selected = {'db_schema': value['db_schema'], 'db_extra_search_path': value.get('db_extra_search_path', '')}
        c.need(all(type(v) is str for v in selected.values()))
    else:
        # Include no unknown capability/configuration fields in the observer hash.
        selected = {'fileSizeLimit': value['fileSizeLimit'], 'migrationVersion': value['migrationVersion'],
                    'capabilities': {'object_versioning': value['capabilities']['object_versioning']}}
        c.need(type(selected['fileSizeLimit']) is int and type(selected['migrationVersion']) is str
               and type(selected['capabilities']['object_versioning']) is bool)
    return SelectedResponse(selected)


class ConfigTLS(http.client.HTTPSConnection):
    def __init__(self, host, slot, cache, parity):
        super().__init__(host, 443, timeout=15, context=ssl.create_default_context())
        self.slot, self.cache, self.parity = slot, cache, parity
    def getresponse(self): return select_response(super().getresponse(), self.slot, self.cache, self.parity)


class SyntheticConnection:
    def __init__(self, original, slot, cache, parity): self.original, self.slot, self.cache, self.parity = original, slot, cache, parity
    def connect(self): return self.original.connect()
    def request(self, *args): return self.original.request(*args)
    def close(self): return self.original.close()
    def getresponse(self): return select_response(self.original.getresponse(), self.slot, self.cache, self.parity)


class OperatingWorker(c.PrivateWorker):
    """Only the HTTP seam differs; STATUS/BIND/CLOSE retain the pinned core."""
    def __init__(self, *args, operating_check, **kwargs):
        self.config_cache, self.config_parity = {}, {}
        self.operating_check = operating_check
        c.need(callable(operating_check))
        super().__init__(*args, **kwargs)

    def clear(self):
        with self.lock:
            self.config_cache.clear(); self.config_parity.clear()
            super().clear()

    def collect(self, *args, **kwargs):
        self.operating_check()
        c.need(not any(e['action'] == 'STOP' for e in self.j.events()))
        return super().collect(*args, **kwargs)

    def admission(self, **kwargs):
        self.operating_check()
        return super().admission(**kwargs)

    def handle(self, packet, observed_peer_pid):
        try:
            self.operating_check()
            body = c.verify(packet, self.seal)
            if body.get('command') != 'HTTP': return super().handle(packet, observed_peer_pid)
            with self.lock:
                c.need(set(body) == {'kind', 'claim_sha256', 'controller_pid', 'nonce', 'command', 'payload'})
                c.need(body['kind'] == 'D2_PRIVATE_CONTROL_V01' and body['claim_sha256'] == c.digest(self.j.claim()))
                c.need(type(observed_peer_pid) is int and observed_peer_pid == self.controller_pid == body['controller_pid'])
                c.need(type(body['nonce']) is str and re.fullmatch('[0-9a-f]{32}', body['nonce'])
                       and body['nonce'] not in self.nonces and len(self.nonces) < 64)
                payload = body['payload']; c.need(type(payload) is dict and set(payload) == {'slot'})
                slot = payload['slot']; c.need(slot in c.HTTP)
                self.nonces.add(body['nonce'])
                post_only = slot in c.POST and any(e['action'] == 'STOP' for e in self.j.events())
                c.need(self.state == 'BOUND' or (self.state == 'READY' and post_only))
                self.admission(post=slot in c.POST)
                c.need(slot not in self.j.records())
                request = c.package.request_arguments(slot, self.j.source_root)
                def admit(sha, selected):
                    self.operating_check(); self.admission(post=slot in c.POST)
                    if slot not in c.POST: c.need(not any(e['action'] == 'STOP' for e in self.j.events()))
                    if slot == 'BUCKET_CREATE':
                        records = self.j.records()
                        c.need(all(0 <= (self.j.wall()-c.stamp(records[s]['at'])).total_seconds() <= 300 for s in c.SLOTS[:6]))
                        for s in ('NAMESPACE_PRE', 'AUDIT_PRE'):
                            c.need(0 <= (self.j.wall()-c.stamp(records[s]['summary']['observed_at'])).total_seconds() <= 300)
                    return sha == self.j.manifest_sha and selected == slot
                def record(sha, selected, actual):
                    events = self.j.events()
                    c.need(any(e['action'] == 'INTENT' and e['data'] == {'slot': slot, 'request_sha256': c.digest(request)} for e in events))
                    c.need(not any(e['action'] == 'DISPATCH' and e['data']['slot'] == slot for e in events))
                    c.need(actual == request and admit(sha, selected))
                    self.j.append('DISPATCH', {'slot': slot, 'request_sha256': c.digest(request)}, post=slot in c.POST, expected=events)
                    return True
                args = request['arguments']
                headers = {'Cache-Control': 'no-store', 'Content-Type': 'application/json'}
                headers.update({'Authorization': 'Bearer '+self.keys['management']} if args['host'] == 'api.supabase.com' else {'apikey': self.keys['storage']})
                if self.j.grant['mode'] == 'SYNTHETIC':
                    connection = SyntheticConnection(self.factory(slot), slot, self.config_cache, self.config_parity)
                    source = 'SIMULATED'
                else:
                    c.need(self.factory is None)
                    connection = ConfigTLS(args['host'], slot, self.config_cache, self.config_parity)
                    source = 'FIXED_TLS'
                try:
                    observation = c.https.observe(slot, connection, headers, source=source, admit=admit,
                        record_intent=record, root=self.j.source_root)
                finally: headers.clear()
                self.operating_check(); self.admission(post=slot in c.POST)
                existing = observation['existing_observation']
                o = existing['transport'] if slot.startswith('BUCKET_') and slot != 'BUCKET_CREATE' else existing
                accepted = o['diagnostic']['accepted'] is True
                if slot == 'BUCKET_PRE': accepted = observation['D2_missing_bucket_prerequisite'] is True
                if slot.startswith(('REST_CONFIG', 'STORAGE_CONFIG')):
                    observation['safe_config_projection'] = 'SELECTED_NON_SECRET_FIELDS_V01'
                    observation['full_config_unchanged_in_RAM'] = self.config_parity.get(slot.rsplit('_', 1)[0]) if slot.endswith('_POST') else None
                self.j.record(slot, 'OBSERVED' if accepted else 'UNVERIFIED', observation, verified=slot.endswith('_PRE') and accepted)
                return self.reply(body, {'state': self.state, 'slot': slot, 'outcome_durable': True, **c.FLAGS})
        except BaseException:
            try: self.j.stop('CHANNEL_REJECTED')
            except Exception: pass
            self.clear(); raise c.Rejected() from None
