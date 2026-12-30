# Clock SQL scope adapter — isolated offline fix

Owner authorized fixing/reviewing the CRLF/LF adapter only. No DEV measurement,
Auth, clock/TTL change, fixture or Storage. The consumed clock283 capsule and
claim/client BEFORE/stop/result are immutable, including their flags/pending state.

Use `prepareClockScope(repoRoot)` from `clock_scope_adapter.mjs`, including in
Node REPL. It verifies the approved plan SHA and each original raw SQL file SHA,
decodes UTF8 strictly while preserving BOM, then maps CRLF/lone CR to LF exactly
as Python `Path.read_text(encoding='utf-8')` does. It does not trim or normalize
other whitespace, literals, Unicode or SQL content. Source bytes are not written.
The returned frozen scope has the five exact controller query strings plus an
audit with original-source and controller-text hashes. Raw and text hashes have
different purposes and are never substituted for each other.

Prepare/verify scope before creating a new controller claim or helper BEFORE.
Do not rebuild expected query strings manually with raw `fs.readFileSync`.
For the host's module cache, import the verified `.mjs` URL with a revision query
equal to its pinned source SHA, then call that imported module. Do not reuse an
older REPL module binding after a source revision. Byte-view checks are cross-
realm (`ArrayBuffer.isView` plus one-byte elements), since host buffers may fail
`instanceof Uint8Array`. The actual Node REPL path is verified offline as well.
The existing `driveClockProbe` SQL equality/target/budget/dispatch guard remains
unchanged. Do not normalize an untrusted action to make it pass that guard.

`clock_adapter_controller.py` is a new entry using the immutable old Controller
and helper classes. Its default check validates the new package and all old
sources/claimed files. `--serve` has a separate start gate and a separate root
under `m3-clock-adapter-live`; it rejects before root/claim/helper with the current
live/start=false, run_id=null capsule. It never reuses the consumed clock start
record, identity, BEFORE or result. No start/DEV connector is activated by loading
the scope adapter. A future real start requires explicit separate authorization.

Node tests compare LF/CRLF/lone-CR/mixed/BOM/Unicode/literal whitespace against
actual Python reads, verify raw-file pins and unchanged bytes, and run the actual
host-loader scope through bridge/new entry/frozen controller/Dart IPC with fake
connector data only. Python emits fixtures, not expected query strings, so the
previous test masking the host-loader gap is not repeated. Synthetic kind stays
synthetic. A local Node REPL import is checked without a DEV connector or helper.

`clock_adapter_offline_checks.py` models consumed preparation expectations in
TEMP only and keeps the existing literal-loopback socket fence. No real old
capsule is disabled, repinned, replaced or cleared for tests. The prior external
postflight and raw pending result remain separate historical evidence.

The adapter fixes query-text agreement; it does not measure clock offset, prove
DEV latency, grant M3 acceptance or relax clock/TTL/SDK/freshness policy. Tests
read the local clock through the unchanged helper only in synthetic IPC cases.
