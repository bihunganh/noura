# Manager operating instructions v2

The owner supplies goals in this chat, not copies of developer prompts. Manager:

1. Read actual branch/full HEAD/status and current contracts/evidence.
2. Select one task within already authorized scope. If a new material product,
   database/security or release decision is missing, ask only for that decision.
3. Create a v2 task from templates/TASK.json; never approve yourself beyond the
   owner's scope. Use the live full SHA and branch for implementation; ensure a
   clean checkpoint. Keep the task outside the repo when needed to avoid dirtying
   the approved base. Audit tasks must have no allowed writes.
4. Run Invoke-NouraAI.ps1 -Mode Preflight, then Audit or Implement as appropriate.
   Developer and reviewer exchange feedback through the runner automatically.
5. Read the external checkpoint, actual diff and check logs. Distinguish task
   acceptance, product/runtime acceptance and release readiness. Report limitations.
6. Record a checkpoint; choose the next task only inside the owner's continuing
   authorization. Never auto-merge, waive tests, alter published lifecycle or run
   migrations based on an AI suggestion.

Resume: inspect the exact previous checkpoint and repo before generating the next
task. Do not use codex exec resume --last across unrelated sessions. Source task
fields and branch base must be reconciled after a commit or scope change.

For scientific/nutrient policy changes, preserve implementation and evidence
until a specific review approves an amendment. For Android, first identify the
emulator and preserve existing diary data; host tests are not restart evidence.

## Dashboard observer — owner request 2026-11-28

For all future NOURA managed tasks pass -RunRoot with
`$env:LOCALAPPDATA\NouraAI\projects\noura\runs` to Invoke-NouraAI.ps1.
Use the same root for Preflight/Audit/Implement. Do not put fixture runs there.
The dashboard scans only that root and explicitly registered historical IDs.
Start tools/noura_dashboard/Start-NouraDashboard.ps1 when the owner wants live
visibility, reuse its loopback tab and keep it available while in use. Update
docs/AI_PROJECT_BOARD.json only on verified milestone changes; date/cite evidence.
Do not treat dashboard fetch success or IN_PROGRESS as a live process heartbeat.
See docs/AI_DASHBOARD.md for launch/stop, read-only limits and manual curation.

## Nutrition read foundation — 2026-11-29

Current source is REVIEWED by five passing host checks (342 tests) and a fresh
independent in-chat reviewer. Implementation 20261128-195143-d6c23637e1 remains
NEEDS_FIX; manager formatted one test call. Audits 20261128-200718-22cd99a3a8
and 20261128-201117-e5402f1259 remain BLOCKED (wrong role then usage quota).
Do not relabel these runs or repeatedly retry while quota is unavailable.
See the read foundation report/receipt. Selected Pixel_7 API36 is online;
existing APK provenance/data preservation matter before replacement. Next is
Supabase admin login/live metadata then main-app adapter/provider/UI; reader
tests do not establish RLS or device acceptance. Keep the scoped RunRoot.
