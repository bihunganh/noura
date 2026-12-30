"""Pixel_7 only. Synthetic catalog + real local PostgreSQL + Android SQLite.
Run once with a fresh fooddev install. No access to the NOURA DEV package.
"""
from pathlib import Path
import json
import runpy
import socket
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "test/supabase"))
from progress_api_postgres_harness import ProgressPostgres, ROOT as BASE, BIN
from m5_continuous_local import fixtures, verify_inputs, digest, require

PACKAGE = 'com.example.noura.fooddev'
COMPONENT = PACKAGE + '/com.example.noura.MainActivity'
PORT = 'tcp:38765'
ADB = Path('C:/Android/Sdk/platform-tools/adb.exe')
APK = ROOT / 'build/m5-receipt-lab/local-only.apk'
KEY = '20000000-0000-4000-8000-000000000001'


def device(*args):
    r = subprocess.run([ADB, '-s', 'emulator-5554', *args],
                       capture_output=True, timeout=90)
    require(r.returncode == 0, 'Android operation failed')
    return r.stdout.decode('utf8').strip()


def setup(db):
    q = db.query
    q(fixtures['bootstrap']())
    q(fixtures['APPLY'].read_text(encoding='utf8'))
    slot = q("""select to_char(timezone('UTC',clock_timestamp()) +
             interval '10 minutes', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');""")
    q(runpy.run_path(str(fixtures['BIND']))['bind'](fixtures['A'], slot).decode())
    q("""update noura_m5.food_pilot set starts=now()-interval '1 hour', ends=now()+interval '23 hours',
                preview_cap=14,issued=14;
         insert into noura_m5_budget.pilot select true,starts,ends,34,5,34,8 from noura_m5.food_pilot;
         insert into noura_m5_budget.participant select actor,8 from noura_m5.food_pilot;
         grant usage on schema noura_m5_budget to authenticated;
         grant execute on function noura_m5_budget.m5_assistant_admit_v2(boolean) to authenticated;
         grant execute on function public.m5_assistant_admit_v2(boolean) to authenticated;""")
    migration = ROOT / 'supabase/migrations/20261214170500_m5_continuous.sql'
    require(digest(migration) == 'e9b6e598df3f55565150dacc08124dde69595834d461b51ffbda1368e34506de',
            'migration changed')
    q('begin;' + migration.read_text(encoding='utf8') + 'commit;')
    food = str(uuid.UUID(q("select id from public.catalog_foods where catalog_key='starter-v1-c16'")))
    day = q("select ((clock_timestamp() at time zone 'UTC')+interval '7 hours')::date;")
    item = next(x for x in json.loads(fixtures['APPLY'].read_text(encoding='utf8').split('$dev6$')[1])
                if x['catalog_key'] == 'starter-v1-c16')
    return dict(food=food, name=item['display_name'], day=day)


def launch():
    info = device('shell', 'am', 'start', '-n', COMPONENT)
    require('Starting: Intent' in info and 'Error' not in info, 'fixture launch')


def exercise(db, server, meta):
    def rpc(mode, proof=None, other=False):
        who = fixtures['B' if other else 'A']
        code = "null" if proof is None else f"'{uuid.UUID(proof)}'"
        sql = (f"set role authenticated; set fixture.actor='{who}'; set fixture.sid='{who}'; "
               f"select public.m5_food_action_v1('{mode}','{KEY}','{meta['food']}','{meta['day']}',"
               f"150,'2',{code},420);")
        return json.loads(db.query(sql))

    def check(label, condition):
        db.check(label, condition)
        print(label, flush=True)

    launch()
    for event in ('fixture', 'preview', 'confirm', 'durable', 'lookup', 'reconciled'):
        with server.accept()[0] as conn:
            conn.settimeout(4)
            with conn.makefile('rb') as stream:
                require(stream.readline(40) == (event + '\n').encode('ascii'), 'event order')
            response = {}
            if event == 'fixture':
                check('no previous business rows', db.query(fixtures['COUNT']) == '0|0|0')
                response = meta
            elif event == 'preview':
                ticket = rpc('preview')
                check('preview unchanged', ticket['status'] == 'preview' and
                      db.query(fixtures['COUNT']) == '0|0|0')
                response = ticket
            elif event == 'confirm':
                saved = rpc('confirm', ticket['challenge'])
                check('one confirmed before response loss', saved['status'] == 'applied'
                      and saved['replayed'] is False and db.query(fixtures['COUNT']) == '1|1|1')
                conn.shutdown(socket.SHUT_RDWR)
                continue
            elif event == 'durable':
                check('double submission suppressed and queue retained', db.query(fixtures['COUNT']) == '1|1|1')
                pid = device('shell', 'pidof', PACKAGE)
                require(pid.isdigit(), 'process')
            elif event == 'lookup':
                check('new process and isolated queue', device('shell', 'pidof', PACKAGE) != pid)
                response = rpc('lookup')
                check('matching durable receipt', response['status'] == 'applied'
                      and response['replayed'] is True and response['resource_id'] == saved['resource_id'])
            elif event == 'reconciled':
                check('queue cleared once and no duplicate', db.query(fixtures['COUNT']) == '1|1|1')
            conn.sendall((json.dumps(response) + '\n').encode())
        if event == 'durable':
            device('shell', 'am', 'force-stop', PACKAGE)
            launch()


def main():
    verify_inputs()
    require(ROOT == Path.cwd() and sys.argv[1:] == [digest(APK)], 'fixture APK hash')
    require(device('emu', 'avd', 'name').splitlines()[0] == 'Pixel_7', 'AVD')
    require(device('shell', 'getprop', 'ro.build.version.sdk') == '36', 'API')
    require(PORT not in device('reverse', '--list'), 'port busy')
    installed = PACKAGE in device('shell', 'pm', 'list', 'packages', PACKAGE)
    if installed:
        require(sys.argv[1] == 'a5b4bc9750dd023c091f0073bea1aa5e946e5af2ee31b16fc53bd1e51923622c', 'unexpected prior build')
        prior = BASE / 'm5-w1-7015-bab353329e1544c3aa2abd590435ecda/result.json'
        previous = json.loads(prior.read_text(encoding='utf8'))
        require(previous['stopped'] and not previous['checks'], 'prior run sent requests')
    run = BASE / ('m5-w1-7015-' + uuid.uuid4().hex)
    print(run.name, flush=True)
    with ProgressPostgres(BIN, run) as db, socket.socket() as server:
        meta = setup(db)
        server.bind(('127.0.0.1', 38765))
        server.listen(1)
        server.settimeout(60)
        if not installed:
            require('Success' in device('install', '-t', str(APK)), 'install')
        path = device('shell', 'pm', 'path', PACKAGE).removeprefix('package:')
        require(PACKAGE in path and path.endswith('/base.apk') and
                device('shell', 'sha256sum', path).split()[0] == digest(APK), 'fixture integrity')
        if installed:
            device('shell', 'am', 'force-stop', PACKAGE)
        device('reverse', '--no-rebind', PORT, PORT)
        try:
            exercise(db, server, meta)
        finally:
            device('reverse', '--remove', PORT)
            require(PORT not in device('reverse', '--list'), 'forward cleanup')


if __name__ == '__main__':
    main()
