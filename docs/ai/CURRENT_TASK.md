# Current task — workflow v2 read-only acceptance

The user accepted the takeover audit and authorized starting implementation on
2026-11-22. The old Android B audit task is historical and superseded for this
workstream; it has not become a passing Android acceptance.

CURRENT_TASK.json is the machine-readable execution input. Do not duplicate
mutable approval fields in this Markdown file. Its current task is a LOW-risk,
approved, read-only audit of workflow gates, state alignment and bounded execution.
Audit deliberately captures the current HEAD when expected_head is null; this is
permitted only for read-only tasks. Implementation requires exact full HEAD and
branch, READY, explicit approval, bounded file scope and a clean checkout.

The workflow's own implementation was authorized directly in chat, including
editing the previously untracked AI files. Worker protection of control files
must not be bypassed to let a worker approve itself or rewrite the runner.

No Supabase/import/migration/publication, auth/RLS change, Android install/reset,
nutrition-policy change, dependency upgrade or automatic merge is authorized by
this task. Run outputs never silently mark this source task as accepted; each
run has its own external checkpoint. Product Owner review remains distinct.
