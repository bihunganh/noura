# Food dataset strategy v2 — draft pipeline milestone

Version: `food-data-v2.0`, 2026-10-29. Implementation authorization: strategy,
offline drafts and tests only. Owner activation of population/release changes:
**PENDING**. This document takes precedence for future draft work. Historical
acceptances and all executable v1 contracts remain unchanged.

## Policy diff and precedence

| Existing clause / location | History retained | Prospective v2 policy | Activation / remaining gate |
|---|---|---|---|
| Expansion spec, Status, Candidate allocation, Dependency order 7–8; PLAN 4C1/4C4/4C5; DECISIONS 4C1 freeze and 4C5 generation | Six ten-item allocations c41–c100, 7/23/30; original atomic 60-item plan | **Proposed superseded**: exactly six completed batches and exactly 60 additions as a prerequisite to any pilot. Select a useful, evidence-complete snapshot, of owner-chosen size | Owner must explicitly activate replacement prerequisite and approve snapshot membership before population. Until then old gate still blocks population |
| Starter 4D3c atomic population; expansion spec Dependency order 8 | Forty starter items populated together; no partial historical population | **Retained**: a reviewed manifest/import snapshot is atomic. Atomicity applies to the approved snapshot, not a compulsory 100-item quota | Separate population authorization, exact version/member list, digest and rollback/replay review |
| FOOD_DATA_STRATEGY MVP target and item fields: useful default portion for every published item; workflow step 6 | Forty curation items have no portions and `default_portion_applicable: false`; none published | **Retained** until versioned change approved. Propose gram-only pilot, not setting false to evade a publication gate | Owner approves `manifest.v2-proposal.1`, explicit portion mode, validation tests and release readiness policy before publication/import |
| FOOD_DATA_STRATEGY workflow steps 1–8; expansion evidence per-entry and batch reviews | All recorded candidate/source/nutrient/item reviews remain exactly as recorded | **Superseded for draft preparation only**: bulk extraction, deterministic checks and exception-first human review replace sequential manual transcription. No auto-approval; snapshot still receives accountable owner sign-off | B/C, all blocking exceptions, identity ambiguity, licensing and unexplained outliers need explicit disposition. Existing accepted ledgers still require their existing review states |
| Source hierarchy and expansion Source selection | Pinned Foundation April 2026 / SR April 2018; source-v2 restrictions | **Retained** eligibility and provenance. Source integrity and identity fit are separate dimensions | Survey release needs independent approval; exact Branded/manufacturer product cannot proxy generic; recipes need real pins/yield/license. No live API/OFF/NIN/FAO/AI nutrition introduced |
| Expansion allocation immutable / identifier non-reuse | c41–c100 reserved; c41–c50 accepted evidence; c51–c60 accepted identities only | **Retained** non-reuse. Approx. 100 is a demand-informed selection target, never an excuse to force wrong sources | Replacements use next unused ID at least c101, append supersession history and full-catalog normalized AND semantic collision review |
| Catalog lifecycle / release evidence / v1 validator | Forty reviewed unpublished items, catalog curation, NOT_READY | **Retained** distinction: structural validity ≠ publication ≠ import-ready ≠ development verification ≠ production release | No draft or software test promotes a review state. Coverage warnings remain visible; macro-energy warnings are diagnostic and require existing disposition policy |

The historical sections in PLAN, DECISIONS and expansion documents are records
of their milestone, not a claim that v2 population has already been approved.
V1 batch closure is not weakened to represent partial source selections. The
new pipeline's intermediate draft format is deliberately not accepted evidence.

## Two dimensions, three fit classes

Archive hash, byte count, immutable release, URL, root, FDC/data type, record
pointer, nutrient row IDs and exact numeric lexemes establish integrity. They
do not establish the identity a user thinks they are logging.

* **A:** clear identity/preparation/edible-material match in the documented
  scope, required nutrients and provenance intact; provisional draft fit only.
* **B:** a bounded representative with explicit limitations. Unspecified
  material/formulation/preparation constraints cannot become A because USDA is
  reputable. Historical c41–c50 `acceptable_unspecified` constraints remain
  visible as prospective B flags; their accepted nutrient evidence is unchanged.
* **C:** quarantine or propose replacement: missing required amount, conflicting
  identity/product, wrong raw/cooked state or edible basis, unknown license,
  incomplete recipe dependencies, unsupported source contract, duplicate or
  invalid/range-outlier values. C never enters a selectable catalog.

B can become selectable only after a supported versioned contract exists,
owner approves its exact identity, restrictions and intended use, and the UI
displays an estimate label and those limitations. None of these transitions is
implemented here. Every pipeline result, including A, is
`pending_human_review`, `selectable: false`. Legacy review state is a separate
copied audit field, never rewritten.

## Pipeline contract and limits

`tools/food_catalog/pipeline/dataset_draft.py` uses standard-library Python,
explicit plan/baseline/root/archive paths, no network and stdout only. It hashes
ZIP bytes and checks size before opening a single expected JSON member, checks
CRC through ZIP reading, rejects duplicate JSON keys and FDC IDs, preserves
null array slots and numeric tokens, and records the actual record index.

Supported mappings are source-specific: Foundation 1003 protein / 1004 fat /
1005 carbohydrate in g; sole 1008 kcal or dual 2047/2048 kcal with 2048 selected
and 2047 retained. SR Legacy uses 1003/1004/1005 g and sole 1008 kcal. Other
types, mixed energy sets, absent rows, quoted numeric strings or unit mismatch
quarantine; no implicit mg/kJ/serving conversion. Survey/Branded draft support
requires a future explicitly reviewed mapping and pinned eligible release;
this milestone does not pretend one is approved. Manufacturer conversion and
recipe calculation remain in existing governed contracts, not this extractor.

The plan must declare per-100-g basis, required preparation state and material
terms, exact selected-record description, license review and attribution.
Raw/cooked conflicts and missing required description terms quarantine. Text
checks cannot prove culinary semantics; inherited starter scopes are explicit
assumptions and new semantic audit remains human work. Scope declarations in
an input plan are hypotheses, not trusted approvals. Hash verification proves
the archive, not the truth of those declarations.

Missing is never zero. Published zero retains its token and assumed/unknown
cause. Values use Decimal for comparisons only; no quantization, imputed
nutrients, yield conversions, silent rounding or 4/4/9 repairs. >100 g macro,
>1000 kcal/100 g, negative/invalid values quarantine as conservative screening
thresholds. Macro energy difference > max(20 kcal, 20%) is a visible diagnostic,
not a new release waiver and not a nutrition correction.

Exact duplicate IDs/records/descriptions are detected across the complete input
plan. `collision_audit` is an input assertion; it does not execute semantic
review. Any replacement or new snapshot still requires the existing pinned
PostgreSQL normalizer over every canonical name/alias in the full current and
proposed catalog, PLUS human semantic collision review with reviewer, timestamp,
scope, evidence and disposition. No shortlisted replacement is cleared here.

## Frozen baseline and shadow run

Baseline is `tools/food_catalog/research/strategy_v2/baseline.json`: 23 raw
files with byte counts/SHA-256, original Git blob sizes/digests, 40 item nutrition
digests and complete review objects, from HEAD `83eee3c`. The original v2
verification compares raw checkout bytes without normalization before and after
a run. That behavior remains available when no checkout contract is supplied.
Do not regenerate baseline pins to hide an evidence change. Existing
seven-ledger validators and their two approved byte representations are unchanged.

### Owner-approved checkout-verification amendment v2.1 (2026-11-06)

Owner approved this compatibility amendment after PR #28 exposed Windows
`core.autocrlf=true`: batch_02 has a pinned LF Git blob, but fresh checkout
produces CRLF. Original v2 only explained this difference and blocked it.
V2.1 authorizes exactly two byte representations for declared JSON text; it
does not change content acceptance, nutrient evidence or the baseline format/pins.

Select v2.1 explicitly with `--checkout-contract` and the reviewed
`research/strategy_v2/checkout_contract.v2.1.json` sidecar. The sidecar binds
the original baseline document's exact LF size/hash and closed 23-path set.
It declares each `.json` path `utf8_json_lf_or_crlf`; non-JSON paths may only
be `binary_exact`. Missing/duplicate/unknown fields, wrong format, malformed
pins, path aliases/traversal, changed reference document and mismatched path
sets fail closed. Baseline/sidecar JSON rejects duplicate keys; no live Git
command, mutable index or network is needed to authorize runtime input bytes.

Trust-anchor enforcement correction (2026-11-07): the verifier code pins the
original baseline LF document to 38987 bytes and SHA-256
`380d08283ff78180477c2b2d98eba3d616a40dcca2d35422830f0e1e891ed1cd`.
Both caller-supplied baseline and sidecar are untrusted. Their agreement alone
cannot authorize anything: the baseline must also match this independent code
anchor. The anchored document fixes all 23 logical paths and both pin pairs;
the existing suffix rule fixes each path's JSON/binary kind. A changed input,
rebuilt baseline and self-rebound sidecar fail with
`baseline.trust_anchor_mismatch:original_v2.1_reference_required`.
The trust boundary is the reviewed verifier code, not Git HEAD, an input path,
an environment variable or another supplied file. The verifier remains usable
offline outside Git. A future baseline requires a separately reviewed/versioned
verifier change; data/sidecar edits alone cannot activate it. This enforces the
existing v2.1 policy without expanding accepted bytes or changing v2 raw-only.

For text, the LF bytes must exactly match existing `git_blob_bytes` and
`git_blob_sha256`. The historical raw size/hash must match either those LF
bytes or the CRLF bytes obtained by replacing every LF with CRLF. Actual file
bytes must be exactly one of that pair, with valid UTF-8 JSON and no BOM,
bare CR or mixed EOL within a file. Files may independently use LF or CRLF.
Final newline changes, JSON reformatting, semantic-equivalent replacements and
any content-byte changes fail. JSON parsing establishes text eligibility only;
it NEVER substitutes semantic equality for byte fidelity. For binary, both
existing reference pin pairs must agree and actual bytes must match exactly;
no EOL interpretation applies. Symlink paths and non-regular/multiply-linked
files are rejected. Inputs are read only; no EOL rewrite or cache is created.

Successful reports include `checkout_verification.before` and `.after`, each
with path/kind/raw size/raw SHA-256/representation/acceptance. File rejections
include observations and reason codes on stderr. Both snapshots must be
identical, including raw representation; changes during extraction fail even
if both representations would separately be eligible. Baseline/sidecar bytes
are also rechecked after extraction. V2 raw-only failure remains distinct from
explicit v2.1 acceptance; no fallback silently relaxes a v2 invocation.

`shadow_plan.json` is a draft input adapter, not an accepted ledger. Fifty
accepted records compare every required/unselected nutrient row ID, source
lexeme, unit and Decimal canonical value against archive extraction. Archive
pins bind provenance; expansion record pointers are compared too. Whole-file
baseline equality protects review, provenance and constraint digests. Existing
Dart validators separately check manifest nutrition digests, exact-decimal
normalization and source/candidate constraint bindings. TEST ONLY unit fixtures
exercise mutation failures. Neither green tests nor copied historical reviews
constitute a fresh independent nutrition audit.

For c51–c60 the existing screen remains the shortlist authority. Two bounded
generic leads are draft-extracted only: c56 FDC 175047; c58 FDC 169064. Salt,
toppings, formulation and edible scope stay limited. Eight governed-recipe
routes remain C with no invented ingredient ID/hash, measured yield, recipe
identity or license decision. Existing 4C5 tools, 22-record screen, owner
identity decisions and evidence matrix remain intact and reachable in Git.

## Proposed next manifest contract: `manifest.v2-proposal.1`

This is a design proposal, not a usable schema or permission to publish. V1 has
no identity-fit/limitation/estimate-UI contract. Its `nutrition_estimated` flag
records calculation policy, not representative identity fit; changing it alone
cannot implement B. V1 structurally permits no default when marked inapplicable
in curation, but product policy still requires a useful default at publication.

Proposed fields: `identity_fit: A|B` (C prohibited), `identity_limits` with
machine codes plus reviewed display text, scoped owner decision reference and
review timestamp, `estimate_label_required`, and `portion_mode:
grams_only|reviewed_portions`. B requires nonempty limits, owner decision and
estimate label; `grams_only` requires an approved pilot policy, allows no
invented household default and retains per-100-g deterministic calculations.
Reviewed-portions mode retains one active meaningful default. Missing/unknown
fields fail closed. Identity/portion mode changes create a new reviewed version;
existing diary snapshots remain immutable.

Required before implementation: owner decides B scope and label wording, pilot
membership and size, coverage deficits accepted for that pilot, gram-only
eligibility/default policy, expiry/re-review and rollback criteria. Then add a
closed v2 schema, migration/renderer/runtime compatibility review as needed,
positive/negative readiness tests and UI verification. Current negative Dart
tests establish that v1 rejects the proposed fields. No v1 schema or validator
is weakened in this milestone.

## Owner decisions and separate downstream gates

1. Activate the proposed supersession of exactly-six-batch / exactly-60-addition
   prerequisites, approve a concrete versioned pilot snapshot and its coverage
   report; preserve atomic population/import of that snapshot.
2. Approve B identity boundaries, displayed estimate/limitations, exception
   decisions and per-snapshot accountable review. A batch sign-off names every
   included item and reviewed exception; it is never inferred from a test.
3. Choose gram-only v2 pilot or finish evidenced useful defaults under current
   policy. Approve and test the contract before publication/import.
4. Decide shortlist deferrals/substitutions in FOOD_DATA_PRIORITY_V2.md. New IDs
   and full-catalog collision review precede accepted identity replacement.

**Development import** additionally requires a separately authorized population,
accepted evidence for all snapshot members, resolved blocking identity/license/
nutrition exceptions, approved aliases/portions or activated v2 pilot policy,
global collision clearance, item review/publication and import-ready lifecycle,
all executable readiness checks, separately reviewed deterministic renderer and
SQL/import artifact, environment-specific authorization and rollback/replay plan.
None is created here. Development remote integrity/security verification follows
import, with exact snapshot counts/digests and cleanup evidence.

**Production release** additionally requires the production contract/UI and
estimate labels verified, search fixtures and logging/portion behavior tested,
required provenance/attribution, performance/security and diary snapshot
compatibility, development verification accepted, explicit production owner
release authorization, deployment and recovery plan. A development import is
not production approval. No Supabase, keys, UI implementation, publish, SQL,
import, deployment, push or merge is authorized by this milestone.
