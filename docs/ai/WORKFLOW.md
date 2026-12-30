# Workflow v2: bounded developer and independent reviewer

1. Manager inspects repo and latest owner instruction, chooses one bounded task,
   defines observable criteria, checks and prohibitions. It does not generate
   approval for scope the owner has not authorized.
2. Preflight validates a strict v2 JSON task. Implement requires READY, approval,
   LOW/MEDIUM risk, exact task branch/full SHA, clean index/worktree including
   untracked files. Audit is read-only and can observe a dirty checkout.
3. Runner acquires an exclusive repo lock outside the repo, freezes task/hash and
   source fingerprints. The lock precedes the first supervised Git inspection,
   including preflight. Another runner must stop. No stale lock auto-deletion.
4. Host captures explicit context_paths as raw UTF-8 text with SHA256 (or MISSING),
   plus actual diff and fixed check evidence. Developer starts a new read-only CLI
   session with shell tools disabled; it must use snapshots only. IMPLEMENT may
   propose at most 20 complete text-file replacements (256KB total); no deletes.
   Host validates ALL paths and preimage hashes before applying any file. Each edit
   must be in allowed_paths AND explicit context_paths. Reports cover all criteria.
5. Runner verifies task/base/index unchanged and changed file scope. It runs only
   the predeclared allow-listed local checks, recording true exit codes/logs.
   Every changed file must also be explicitly listed in context_paths; a directory
   write scope cannot admit a change whose bytes and diff are omitted from review.
6. Reviewer starts a separate read-only session, inspecting fresh host-captured
   post-apply raw source/diff and machine evidence. It cannot accept developer prose alone. Missing criteria,
   invalid verdicts or reused session identity block acceptance.
7. A developer PASS or READY_FOR_CHECKS proposal plus reviewer PASS and every
   machine check exit 0 can yield ACCEPTED. READY_FOR_CHECKS is explicitly not a
   claim that runtime proof exists; the host and reviewer supply that proof.
   NEEDS_FIX passes feedback to a new bounded developer attempt (max 2 extra
   rounds); default 1 extra. Audit uses one round. BLOCKED stops immediately.
8. Manager reads checkpoint and remaining limits, updates project evidence and
   makes a local checkpoint when validation permits. No auto-push/merge/release.

## State and recovery

Source task: READY -> external run IN_PROGRESS -> ACCEPTED / NEEDS_FIX / BLOCKED.
ACCEPTED is scoped technical acceptance, distinct from owner product acceptance.
Every completed round records developer/reviewer reports, independent session
IDs and actual check outcomes. Timeouts/crashes preserve available checkpoints;
logs may contain sensitive material and stay local. Check exit 0 is necessary,
not sufficient. Process exit 0 never overrides an invalid or incomplete report.

After interruption, inspect the saved checkpoint and Git state first. Do not
rerun an implementation task on a dirty checkout, automatically reset/stash,
resume an unrelated last session or repeat a completed task blindly. Manager
reconciles the partial diff, reviews it, and creates a specifically scoped next
task or checkpoint. The runner does not promise automatic recovery of arbitrary
partially written source. A leftover lock requires checking its recorded process
and run before deciding a manual recovery; no other app/process is killed.

## Files and authority

CURRENT_TASK.json is the sole machine input, CURRENT_TASK.md is an explanation.
The task cannot be modified by either child during a run. Control files and
high-risk project paths are protected, including ancestor patterns. A scope
violation stops with the diff preserved for inspection; nothing is auto-reverted.
App data, remote systems and native targets are never made disposable by a task.

No hard security claim: post-change checks and prompts do not replace OS access
controls. Both child sessions remain read-only with shell_tool disabled. The initial direct
CLI shell audit was rejected by local policy; snapshot transport does not weaken
that policy. Keep Codex sandboxing on, never use bypass flags, and do not run
untrusted repositories. This workflow intentionally does not automate DB,
publication, dependency, security-policy, CI or agent-policy modifications.

## Trusted-local execution contract

A task must explicitly declare validation_profile=trusted_local. Owner approval
covers its fixed local validation commands on trusted project code, under normal
host user permissions. Tests can execute edited code and are not OS-isolated;
post-check fingerprints do not prevent external or ignored-file side effects.
This v2 does not support untrusted-code containment. Read-only/no-tools applies
to model children, not to the host test process. Agent/check execution timeouts
and owned-child cleanup each have deadlines; cleanup failure is reported with
the owned PID rather than waiting indefinitely.

## Source and process lifetime binding

Native Windows is required. Each child starts suspended, joins an unnamed
KILL_ON_JOB_CLOSE Job Object, then resumes. Normal completion and timeout both
terminate remaining owned descendants and prove the job empty. Unverified cleanup
retains the repo lock for manual inspection. No shared Codex daemon is used.
Cleanup retains verified job-member process handles and waits for their termination
signals as well as zero active accounting within one cleanup deadline. Windows
can report zero active members before those process handles signal; a regression
covers that ordering rather than treating accounting alone as sufficient.
Before any assignment, the private job is associated with a private completion
port. Cleanup closes process admission (limit zero), drains NEW_PROCESS packets
and verifies their exact count against stable cumulative TotalProcesses; each
reported process is either proven gone or retained and waited to termination.
This includes members already removed from the live PID list. Missing/ambiguous
notifications or API failures preserve quarantine, because notifications alone
are best-effort, not a guaranteed barrier. A bounded watcher starts before first
assignment and retains handles during execution to prevent stale/recycled PID
lookups after long commands. Cleanup stops and joins it before final main-thread
capture/verification; watcher failures cannot yield acceptance.
The initial end-drain-only version passed the [small lifecycle probes](evidence/process-lifecycle-20261128.json)
but failed a full-run cleanup with OpenProcess error5; that run remains BLOCKED.
See the [current nested-process evidence](evidence/process-watcher-20261128.json) and
[Microsoft API contract](https://learn.microsoft.com/en-us/windows/win32/api/winnt/ns-winnt-jobobject_associate_completion_port).
Edits bind to the preimage hashes actually sent, then to current file bytes.
Checks and reviewer source snapshots bind to one fingerprint; snapshot metadata
and diff hash are retained with the check results. The index guard binds staged
content plus entry modes, blob IDs, stages and assume-unchanged/skip-worktree
tracking flags (`git ls-files --stage -v -z`), rather than Git's refreshable
stat/performance cache bytes.
Implementation preflight also rejects nonordinary tracking flags already present
at startup, so Git status cannot hide a preexisting owner edit. It does not clear
these flags or reset the worktree automatically. The exact original task bytes
are archived as task.raw.json and must match task_hash.
After each model/check boundary, the runner rereads the raw task, normalized
task and current checkpoint against its in-memory expected records. Normalized
records use deterministic UTF-8/LF serialization and exact byte comparison,
so boolean/integer/float substitutions cannot pass through Python coercion. Unexpected
changes stop the run with a BLOCKED checkpoint. This detects changes during the
run; these local files are not tamper-proof storage after the process exits.

## Round budget and tool-policy boundary

Each task declares round_timeout_seconds (30..7200). The runner establishes a
monotonic execution deadline, checks it between source operations, and caps each
subprocess timeout by the remaining budget. The exact absolute subprocess deadline
is forwarded to the supervisor, and a successful process wait is rechecked against
it before the work verdict. Cleanup has a separate bounded budget so an expired
work deadline never skips descendant termination. This cooperative
budget does not promise preemption of a stalled kernel/filesystem call.
Edit staging/publication rechecks the budget after read-only revalidation and
immediately before mutation/atomic replacement. Expired staging is cleaned up
without publishing the edit. Every outgoing round and the next budget reset
are checked, so expiry cannot buy a new fix-round budget (including setup).
Stream setup and suspended-process startup consume the work budget; expiry before
resume is checked immediately before ResumeThread after thread discovery and
identity verification. The root wait receives only time remaining. These are
cooperative checks before native calls, not kernel-call preemption guarantees.
The final work-budget check follows accepted-source verification and precedes
the finished decision. Checkpoint persistence and cleanup then record/settle that
decision; the budget is not a preemption guarantee for a stalled filesystem call.
The cleanup deadline similarly bounds the quiescence decision, including a check
after final accounting. Subsequent native handle release is not kernel-preempted.
Read-only permissions and disabled shell are technical settings. Other tool use
is forbidden by the snapshot-only policy; any non-message/reasoning item rejects
acceptance. V2 does not certify that every possible other tool is absent, or
prevent arbitrary remote effects before post-event rejection. Use trusted project
context only. The latest native fixture records no tool-use events. Cleanup errors
record the owned root child PID when available; lock PID identifies the runner.
Top-level events also use an explicit lifecycle allowlist; failed turns, error
events, unknown events and malformed event objects cannot yield acceptance.
The five-second cleanup constant is per cleanup stage, not a five-second total
promise: suspended-root fallback, job cleanup and final root verification each
have a finite allowance (at most three stages). Native calls remain cooperative.
