"""Loopback-only immutable, noncredential D2 account binding collector.

No passwords, bearer/refresh tokens, arbitrary files, or business RPCs accepted.
Run directory and run UUID come from the local operator, never request input.
"""
import argparse
import datetime
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import threading
import uuid

PROJECT = 'wuhxwgbhioooibquvbrt'
ORIGIN = 'http://127.0.0.1:8894'
ROOT_KEYS = {'binding_version', 'target_project', 'run_id', 'purpose', 'owners',
             'timezone_iana', 'explicit_test_use_confirmed'}


def canonical_uuid(value):
    return isinstance(value, str) and str(uuid.UUID(value)) == value


def validate(value, run_id):
    try:
        if not isinstance(value, dict) or set(value) != ROOT_KEYS:
            raise ValueError()
        if (type(value['binding_version']) is not int or value['binding_version'] != 2
                or value['target_project'] != PROJECT or value['run_id'] != run_id
                or not canonical_uuid(run_id)
                or value['purpose'] != 'm2-d2-d3-runtime'
                or value['timezone_iana'] != 'Asia/Ho_Chi_Minh'
                or value['explicit_test_use_confirmed'] is not True):
            raise ValueError()
        owners = value['owners']
        if (not isinstance(owners, dict) or set(owners) != {'A', 'B'}
                or not all(canonical_uuid(v) for v in owners.values())
                or owners['A'] == owners['B']):
            raise ValueError()
    except (ValueError, AttributeError, TypeError):
        raise ValueError('Invalid noncredential account binding') from None
    return value


def persist(directory, value, run_id):
    validate(value, run_id)
    destination = directory / 'accounts.binding.json'
    try:
        with destination.open('x', encoding='utf8') as stream:
            json.dump({'binding': value,
                       'recorded_at': datetime.datetime.now(datetime.timezone.utc).isoformat()},
                      stream, ensure_ascii=False, indent=2)
        return 201
    except FileExistsError:
        previous = json.loads(destination.read_text(encoding='utf8'))
        if previous['binding'] != value:
            raise ValueError('Existing run binding is immutable') from None
        return 200


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run-dir', type=Path, required=True)
    parser.add_argument('--run-id', required=True)
    args = parser.parse_args()
    if not canonical_uuid(args.run_id):
        raise ValueError('Invalid run UUID')
    directory = args.run_dir.resolve()
    directory.mkdir(parents=True, exist_ok=True)
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # Never log submitted fields or request headers.

        def _reply(self, status, value):
            self.send_response(status)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Access-Control-Allow-Origin', ORIGIN)
            self.send_header('Vary', 'Origin')
            self.end_headers()
            self.wfile.write(json.dumps(value).encode('utf8'))

        def do_OPTIONS(self):
            if self.headers.get('Origin') != ORIGIN or self.path != '/binding':
                self._reply(403, {'error': 'Origin denied'})
                return
            self.send_response(204)
            self.send_header('Access-Control-Allow-Origin', ORIGIN)
            self.send_header('Access-Control-Allow-Methods', 'POST')
            self.send_header('Access-Control-Allow-Headers', 'Content-Type')
            self.end_headers()

        def do_POST(self):
            if (self.path != '/binding' or self.headers.get('Origin') != ORIGIN
                    or self.headers.get_content_type() != 'application/json'):
                self._reply(403, {'error': 'Request denied'})
                return
            try:
                length = int(self.headers.get('Content-Length', '0'))
                if not 0 < length <= 4096:
                    raise ValueError()
                value = json.loads(self.rfile.read(length))
                with lock:
                    status = persist(directory, value, args.run_id)
                self._reply(status, {'run_id': args.run_id, 'target_project': PROJECT})
            except (ValueError, KeyError, TypeError, OSError):
                self._reply(409, {'error': 'Binding unavailable or conflicts with run'})

    print('Binding collector ready on loopback:8895; no credential capture.', flush=True)
    ThreadingHTTPServer(('127.0.0.1', 8895), Handler).serve_forever()


if __name__ == '__main__':
    main()
