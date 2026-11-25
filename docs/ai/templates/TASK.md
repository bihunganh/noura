# Task authoring

Use TASK.json as the machine-readable template. CURRENT_TASK.json, not Markdown
approval markers, is the runner input. Keep approval provenance tied to the
owner's actual instruction. Machine checks are fixed before execution. A task's
scope cannot authorize changing the runner, task/control files or high-risk paths.

List objective, exact branch/full HEAD, allowed paths, explicit context_paths, every acceptance criterion,
local check command arrays and a bounded fix limit. New requirements not covered
by the current owner authorization require a decision before execution.

context_paths are exact text files delivered to both sessions with SHA256. Every
editable file must appear there, including a declared MISSING entry for creation.
No secrets/config, binary/image/database or ignored file may enter a snapshot.
