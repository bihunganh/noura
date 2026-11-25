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
