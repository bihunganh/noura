"""Small read-only seam around the existing observer; no launcher or authority.

Caller owns admission, fixed TLS connection/socket timeout and credentials.
This module creates no connection, key prompt, claim or retry. Error projection
uses the SAME response; it never upgrades the historical observer's verdict.
Historical runners are not patched or automatically wired to this seam.
"""
import d1_https_diagnostic_v03 as existing
from d1_bucket_error_codec_offline_v01 import need, observe_bucket_error


def observe_bucket_read(slot, connection, source, headers):
    need(slot in {'BUCKET_PRE', 'BUCKET_POST'})
    need(source in {'SIMULATED', 'NUMERIC_LOOPBACK', 'FIXED_TLS'})
    projection = None
    sent = False

    class Connection:
        def connect(self):
            connection.connect()

        def request(self, method, path, body, request_headers):
            nonlocal sent
            need(not sent and method == 'GET' and body is None and
                 path == existing.w.ROUTES[slot][2])
            sent = True
            connection.request(method, path, body, request_headers)

        def getresponse(self):
            nonlocal projection
            response = connection.getresponse()
            if type(response.status) is int and 400 <= response.status <= 599:
                projection = observe_bucket_error(response, slot).record()
            return response

        def close(self):
            connection.close()

    transport = existing.observe(slot, Connection(), source, headers)
    return {'transport': transport, 'bucket_error': projection,
            'deployment_allowed': False, 'retry_allowed': False}
