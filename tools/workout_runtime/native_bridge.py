"""Ephemeral native-test bridge; reject credential/proof fields before persistence."""
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

ROOT = Path(os.environ['NOURA_M2_NATIVE_DIR']).resolve()
RUN = json.loads((ROOT / 'native-config.json').read_text(encoding='utf-8'))['NOURA_WORKOUT_RUN_ID']


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, status, value):
        body = json.dumps(value).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        phase = (ROOT / 'phase.txt').read_text().strip()
        if self.path == f'/{RUN}/config':
            saved = ROOT / 'seed-journal.json'
            self.reply(200, dict(phase=phase, run_id=RUN,
                                seed=json.loads(saved.read_text()) if saved.exists() else None,
                                edge=json.loads((ROOT / 'edge-journal.json').read_text()) if (ROOT / 'edge-journal.json').exists() else None))
        elif self.path in [f'/{RUN}/credentials/A', f'/{RUN}/credentials/B']:
            role = self.path[-1]
            self.reply(200, dict(email=os.environ[f'NOURA_M2_{role}_EMAIL'],
                                 password=os.environ[f'NOURA_M2_{role}_PASSWORD']))
        else:
            self.reply(404, {})

    def do_POST(self):
        phase = (ROOT / 'phase.txt').read_text().strip()
        if phase not in ('seed', 'verify', 'edge', 'recover'):
            return self.reply(409, {})
        size = int(self.headers.get('Content-Length', '0'))
        if not 0 < size <= 65536:
            return self.reply(400, {})
        body = self.rfile.read(size)
        try:
            value = json.loads(body)
            # Check every depth before opening any start/journal/result file.
            # Confirmation capabilities are forbidden even without a token/proof child.
            def safe(v):
                if isinstance(v, dict):
                    return all(not any(w in k.lower() for w in ('password', 'token', 'authorization', 'proof', 'confirmation')) and safe(x) for k, x in v.items())
                if isinstance(v, list):
                    return all(safe(x) for x in v)
                return isinstance(v, (str, int, float, bool, type(None)))
            if not safe(value):
                raise ValueError()
        except (ValueError, TypeError):
            return self.reply(400, {})
        if self.path == f'/{RUN}/start':
            try:
                with (ROOT / f'{phase}-started.json').open('x') as f:
                    json.dump(value, f)
            except FileExistsError:
                return self.reply(409, dict(error='Reconcile existing native run; no blind retry'))
        elif self.path == f'/{RUN}/journal':
            (ROOT / f'{phase}-journal.json').write_text(json.dumps(value, indent=2), encoding='utf-8')
        elif self.path == f'/{RUN}/result':
            try:
                with (ROOT / f'{phase}-result.json').open('x') as f:
                    json.dump(value, f, indent=2)
            except FileExistsError:
                return self.reply(409, {})
        else:
            return self.reply(404, {})
        self.reply(200, dict(saved=True))


if __name__ == '__main__':
    server = HTTPServer(('127.0.0.1', int(os.environ.get('NOURA_M2_NATIVE_PORT', '8898'))), Handler)
    if server.server_port != 8898:
        print(server.server_port, flush=True)
    server.serve_forever()
