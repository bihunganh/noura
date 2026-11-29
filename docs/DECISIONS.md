# Decision Log

## Owner-authorized thesis and workflow reconciliation (2026-11-22)

The owner confirmed supervisor-approved full thesis scope and approximately
February 2027 submission, prioritizing it over the historical nutrition MVP.
THESIS_SCOPE_V2.md records the requirement map; this does not change nutritional
formulas, canonical data, publication rules or backend contracts.

The owner requested separate AI sessions with cross-review and then authorized
implementation after accepting the audit. Build a small local Codex CLI loop,
using explicit task/report documents and checks, rather than a new server.
No agent may grant its own high-risk scope. The runner must fail closed on
missing approval, wrong mode/base, dirty implementation checkout, scope breaches,
invalid reports and failed checks. A Codex exit code of zero is not acceptance.
Acceptance here is a bounded task verdict, never release or manual Android proof.

## Owner-approved local catalog pilot v1 (2026-11-07)

The [versioned local contract](FOOD_CATALOG_LOCAL_PILOT_V1.md) authorizes only
debug consumption of the unchanged 40 reviewed/unpublished manifest records,
not development import or production. A pinned, reproducible Dart projection
avoids bundling curation data as normal app assets. Only Android's development
host replaces its six-item reader; A's memory fixture remains historical.
Explicit grams begin blank, curator qualifiers/provenance remain verbatim,
and all history/calculation stays on saved basis snapshots. The existing
SQLite database/profile/schema stays fixed. C-import/E, backend migration-state
reconciliation and backend snapshot-edit contract are separate gates.

Catalog initialization is independent of diary opening. Validate every bundled
record before publishing the reader; failure keeps saved snapshots accessible
and disables only new catalog logging. A retry replaces the reader without
reopening or resetting SQLite. Runtime enforces the pinned ID set and versions;
the manifest reference SHA and exact projection reproduction stay in offline
generator/tests. Controlled source injection exercises the actual Android host.

## Independent baseline trust anchor correction (2026-11-07)

Audit of `5a6d042` proved accepted-invalid: adding a final LF to candidate
batch_02, updating both baseline pin pairs and rebinding the sidecar returned
CLI exit 0. Agreement between two caller inputs is not authority. Contract
v2.1 now pins the unchanged original LF baseline size/hash in verifier code;
its paths/pins plus the existing suffix rule fix the complete path/type set.
No Git, network, input location or environment setting supplies trust. A new
baseline requires a separately reviewed/versioned verifier change. No accepted
byte set or v2 raw-only behavior is relaxed. Independent audit is required again
before delivery; only a separate local correction commit is authorized here.

## Checkout-verification v2.1 approval (2026-11-06)

Owner explicitly approved this versioned amendment after confirming original
v2 required raw-only equality. Use an opt-in `--checkout-contract` sidecar
binding the unchanged LF baseline document hash/size and exact path/kind set.
No replacement pins or ledger EOL rewrites. Text eligibility is UTF-8 JSON;
comparison remains exact pinned LF bytes or their pure LF-to-CRLF conversion,
never JSON semantic equality. Binary is exact-only. Report observed raw bytes,
hash and representation before/after; reject representation changes mid-run.
No flag retains v2 behavior. The amendment is defined in FOOD_DATA_POLICY_V2;
it grants no content/review/population/import/release permission. This correction
changes no SQLite/app code, package, snapshot, dependency or Android evidence.
Owner's accepted B scope remains one offline development profile; A remains a
memory prototype and C/E are separate unauthorized gates. Independent correction
audit is required before delivery.

| Decision | Rationale / consequence |
|---|---|
| Flutter Web first; Android final | Fast iteration now; Android verification remains mandatory. |
| Pin Flutter 3.44.2 and Dart 3.12.2 until reviewed | Avoid unplanned toolchain drift. |
| Dark blue visual direction | Matches the approved premium, youthful identity. |
| International database with stronger Vietnamese coverage | Vietnamese coverage differentiates but does not restrict scope. |
| Supabase backend | Planned Auth, PostgreSQL, Storage, and Edge Functions. |
| Gemini through authenticated Edge Functions | No direct client call or exposed private key. |
| Hybrid AI plus verified nutrition data | AI recognizes food; verified records and deterministic math provide nutrition. |
| User confirmation is required for AI output | Estimates are editable before diary persistence. |
| Manual logging is always available | AI outages or quota limits cannot block logging. |
| No model training from scratch for MVP | Evaluation and integration are feasible for one developer. |
| Final Android application ID is TBD | Flutter's temporary default is retained; change it before release without inventing domain ownership. |
| Android device strategy is TBD | Choose physical or cloud device before Milestone 10. |
| Paid Gemini billing needs explicit approval | Never enable billing automatically. |
| Riverpod holds Milestone 2 onboarding state in memory | Typed immutable state keeps widgets free of nutrition math and leaves a replaceable boundary for future persistence; refresh intentionally resets the flow. |
| Daily Plan Calculator v2 separates two plan families | Weight management keeps balanced 45/25/30 macros; muscle/body-composition uses goal-specific protein, 25% fat, carbohydrate remainder, and an exposed 30%-of-calories protein cap. |
| Nutrition goal uses focus plus typed subgoal | `NutritionFocus` is paired with exactly one `WeightGoal` or `BodyCompositionGoal`; focus changes clear incompatible state instead of using a six-value mega enum. |
| Resistance-training frequency is context, not expenditure | It is required for body-composition onboarding but never changes the TDEE multiplier or adds calories a second time. |
| Equation input is separate from identity | Milestone 2 offers female and male equation constants only; it does not infer gender identity or invent an unsupported third formula. |
| Email auth UI is an honest account gate | Daily Plan opens Sign Up and Welcome opens Sign In; valid forms show a development notice, never fake success or open Today, and passwords remain only in disposed form controllers. |
| NOURA v1 has no guest mode | Onboarding completion waits for real Supabase authentication and profile/plan persistence. |
| Ordered migration SQL is the canonical schema source | Milestone 3B stores reviewable SQL under `supabase/migrations`; no CLI init, remote link, or SQL execution occurs in the design step. Applied migrations are immutable and later changes require a new migration. |
| Public auth profile is minimal | `profiles.id` references `auth.users(id)` with cascade. A minimal security-definer trigger copies only the UUID; email, password, tokens, and user metadata remain in Supabase Auth. |
| Nutrition persistence uses one current input and dependent target | `nutrition_profiles` and `nutrition_targets` are one-row-per-user MVP tables. A target references its nutrition profile so it cannot outlive or exist without its source inputs. Target history is deferred to a later migration instead of being invented now. |
| Database constraints mirror the typed onboarding contract | Approved snake-case strings, exclusive focus/subgoal pairing, resistance context, numeric ranges, and lose/gain target direction are enforced independently of the future Flutter serializer. |
| Superseded 2026-08-21: initial account ownership used column grants plus RLS | Historical 3B state used eight owner-scoped read/write policies and column grants while the transactional boundary was still under review. The applied 3C RPC migration removed all five direct-write policies and authenticated write grants; clients now retain owner SELECT only. Account deletion/reset still requires a future controlled backend flow. |
| Superseded 2026-08-21: Flutter would write onboarding completion last | Historical 3B planning required ordered retry-safe client calls and explicitly did not call them a transaction. The applied 3C RPC now owns both nutrition upserts and the completion update in one transaction; Flutter cannot write those tables or the completion column directly. |
| Superseded 2026-08-21: transactional onboarding RPC was deferred | This accurately recorded the 3B gate: an RPC could be added only after base-schema application and runtime RLS testing. Those prerequisites passed, and the later 3C migration was applied and runtime-verified. |
| Email/password auth uses in-app signup OTP | Confirm Email stays enabled. Supabase Email OTP Length, Confirm Signup template copy using `{{ .Token }}`, Flutter validation, and tests stay aligned to exactly six digits. Flutter uses signup OTP type and never uses magic links. Mailtrap Sandbox at `sandbox.smtp.mailtrap.io:2525` captures development mail; production delivery remains deferred. |
| Compile-time publishable configuration | `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` come from ignored Dart defines and are trimmed before use. Current `sb_publishable_...` keys and legacy JWTs whose decoded role is `anon` are accepted; malformed JWTs, `service_role` JWTs, and `sb_secret_...` keys are rejected without exposing key material. Missing/invalid values render a safe setup screen; SMTP and server secrets never enter Flutter. |
| Session state owns route access | Bootstrap, signed-out, incomplete, complete, and recoverable-failure states drive GoRouter. A completed restored session returns only to an exact allow-listed protected internal path; signed-out and incomplete sessions discard that intent. Public/auth/onboarding entry still sends completed users to Today. |
| Transactional onboarding RPC is the only write boundary | The forward-only migration uses a narrowly granted `SECURITY DEFINER` function, `search_path = ''`, and `auth.uid()` only. It revokes direct completion/nutrition writes and preserves owner SELECT. Manual development application passed 9/9 preflight, 12/12 postflight, and real transactional onboarding persistence. |
| Auth errors are classified by response evidence before message text | In the installed GoTrue client, `AuthRetryableFetchException` without a status represents a pre-response fetch failure, while Auth HTTP 5xx carries a status; `unexpected_failure` is also server-side. Only the former receives connection copy. Server failures receive sanitized operation-appropriate copy so SMTP/TLS/provider details are never shown. |
| Identical onboarding RPC retries must be observably idempotent | The applied `20260822000100_harden_onboarding_rpc_idempotency.sql` replaces the function without changing its signature or trust boundary. Conflict updates run only for distinct business values, completion updates only from null, and `calculated_at` advances only when target values change. Its 10/10 preflight, 10/10 postflight, and rollback-based runtime verification passed, confirming identical retries preserve all audit/completion/calculation timestamps. |
| Catalog and user-created foods use separate tables | Separate roots and child alias/portion tables duplicate some structure but keep curator-controlled catalog data distinct from owner-only unverified foods, simplify RLS, and reduce accidental private-food publication. A nullable-owner combined table was rejected. |
| Meal grouping is ordinal, not time-of-day | Food logs use `meal_kind = meal` with `meal_number` 1-8 or `meal_kind = snack` with null number. Meal 1 is never inferred as breakfast; empty default Meal 1-3/Snack slots are UI projections, not rows. |
| Diary snapshots are immutable nutrition history | Each log always stores a non-null source reference/version plus name, portion, grams, per-100-g values, and calculated kcal/macros. Catalog logs copy reviewed provenance; private-food logs use stable food ID/version text. Daily totals sum snapshots without intermediate rounding, so later source changes cannot rewrite history. |
| Food writes use trusted calculation boundaries | Catalog writes are curator/admin-only. Owner identity comes from `auth.uid()`; custom-food writes and all log mutations use narrow RPCs. Create/update reload source nutrition and compute snapshots; delete retains version/idempotency checks. Flutter previews are never authoritative catalog nutrition. |
| Recently logged foods are derived for MVP | Owner-scoped recents come from `food_log_entries` ordered by latest use. A separate recent-food/materialized summary table is deferred until measured query performance justifies synchronization complexity. |
| Food catalog uses a closed MVP source allowlist | Catalog rows accept only `usda_fdc`, `noura_recipe`, or `manufacturer_label`. NOURA recipes require recipe versions and other sources cannot set them; USDA requires attribution and retrieval time. NIN/FAO lack reuse approval, Open Food Facts is deferred, and AI is never nutrition authority. A complete item-level manifest remains required before 4C seed/import. |
| Git manifest is the 4C curation/audit authority | The versioned catalog manifest retains category, reviewer role (never personal identity), curator note, mixed-dish rationale, recipe graph, source evidence, and soft coverage targets. The database continues to receive only operational fields supported by 4B1. No category/reviewer/note/rationale column is added in the foundation phase; a future runtime need requires a separately reviewed forward migration. Test fixtures are explicitly marked and production validation rejects them. |
| Catalog validation is isolated and release readiness is explicit | `tools/food_catalog` pins its own Dart dependencies and lockfile, leaving the Flutter dependency graph unchanged. Draft 2020-12 owns structure; the semantic layer owns PostgreSQL-normalization/storage parity, exact decimals, provenance, recipes, privacy, and lifecycle. A structurally valid foundation/curation manifest is not release-ready. Only exact audited macro-plausibility waivers are permitted; renderers must require release readiness. |
| Vietnamese source visibility is not reuse permission | NIN/FAO remain candidate/cross-check references until explicit reuse permission covers ingestion. MVP mixed dishes instead use versioned, reproducible NOURA reference recipes derived from eligible ingredient records, with estimated status and variability disclosed; AI cannot invent nutrition. This is product/data policy, not legal advice. |
| Consumed-food date window is approved | The MVP UI permits creation/moves from local today through the previous 365 local dates and rejects future dates; there is no bulk historical import. Older entries remain visible and content-editable at their existing date but cannot move outside the current window. Until a verified IANA timezone is stored, RPCs use only the UTC safety envelope derived from `timezone('UTC', transaction_timestamp())::date`, minus 366 through plus 1; exact user-local enforcement is deferred. |
| Consumed time is a local wall-clock value | Optional `consumed_time` is PostgreSQL `time without time zone` for explicit user input on `diary_date`. It is not inferred from `logged_at` or meal number and is not reconverted after a timezone change; logging/audit timestamps remain server-controlled. |
| MVP delete uses confirmation and reconciliation, not Undo | Duplicate submit is disabled while delete is pending. Confirmed failure preserves/restores the entry and offers retry; timeout triggers server reconciliation. The delete RPC uses idempotent not-found semantics. Timed Undo plus restore RPC is deferred, and MVP does not add soft delete merely to simulate it. |
| Milestone 4B is split into schema foundation and trusted RPC increments | Applied 4B1 creates exactly eight empty tables, stable constraints/indexes, trigger-maintained normalization, SELECT-only grants/RLS, and a server-only receipt ledger. Applied 4B2a adds authenticated search plus custom-food save/archive; applied 4B2b adds authoritative log snapshot mutations. Each migration and runtime phase retained a separate approval gate; the documented 4B2b runtime and cleanup scope is verified. Future food migrations remain separately gated. |
| Search normalization is stored and trigger-maintained | `normalize_food_search_text` is `STABLE`, uses core NFC normalization plus `extensions.unaccent`, explicitly handles `đ`/`Đ`, lowercases, trims, and collapses whitespace. It is not falsely marked `IMMUTABLE` or used in an expression index; clients cannot execute it or choose normalized columns. The approved 4B PostgreSQL/Vietnamese fixtures verified the database behavior; 4C pins the equivalent local validation inputs. |
| Account cascade uses deferred private-source log references | Profiles cascade independently to food logs, private foods, and mutation receipts. Log references to user foods/portions use deferred `NO ACTION`, so a complete profile cascade can remove both sides while an isolated hard delete remains blocked. Catalog references use `RESTRICT`; lifecycle changes archive/retire instead. |
| Diary date windows belong in trusted writes, not table checks | 4B1 deliberately has no `current_date` table `CHECK`. The approved create/move UTC safety envelope and unchanged-date exception for old entries belong in 4B2 RPC logic, because a dynamic clock value is not a stable row invariant. |
| Mutation receipt payloads are minimal and bounded | The server-only receipt ledger accepts only JSON objects up to 16 KiB as defense-in-depth. 4B2a constructs canonical replay parameters, orders normalized aliases, excludes credentials/tokens/passwords/OTPs/email/arbitrary snapshots, and serializes owner/key retries with transaction advisory locks. Same operation/payload replays ID/version; different reuse is rejected. |
| Bounded MVP search uses deterministic offset pagination | The approximately 100-record MVP catalog uses a trimmed query plus limit 1-50 and offset 0-500, with defaults 20/0. This supersedes the earlier cursor proposal because it is simpler to implement and test deterministically at the approved bound; keyset/cursor pagination is reconsidered when measured scale requires it and offset is not claimed to scale indefinitely. |
| Serving declarations own their default portion | `save_user_food` calculates per-100-g values from the declared serving and automatically uses that serving as the default; separate default fields must be null. Per-100-g declarations may omit a default or provide one complete label/grams pair. Existing portion rows are deactivated/reused, never hard-deleted, and normalized-identical alias sets are not rewritten. |
| Deterministic food version conflicts use HTTP 409, not transaction rollback codes | Applied 4B2a used SQLSTATE `40001` for `stale version`, and the development retry layer replayed one permanently stale call thousands of times. The forward corrective migration replaces the exact save/archive functions with `PT409` while preserving signatures, locks, receipts, security, ownership, and ACLs. Class-40 SQLSTATEs remain reserved for real retryable transaction failures. |
| Food-log date safety uses one transaction-stable UTC envelope | Until a verified IANA timezone is persisted, 4B2b derives `timezone('UTC', transaction_timestamp())::date` once and permits create/date moves from that date minus 366 through plus 1, inclusive. Retaining the exact locked historical date remains editable. This is an MVP safety envelope, not exact user-local enforcement. |
| Food-log receipt payloads are formatting-independent | Quantity is validated then rounded once to four decimals, meal kind is trimmed, and date/time are fixed text (`YYYY-MM-DD` and `HH24:MI:SS.US`) before JSONB construction. Payloads include every semantic input except owner/key and exclude snapshots, audit values, and credentials, so DateStyle and TimeZone cannot change replay equality. |
| Food-log updates refresh one authoritative snapshot or remain exact no-ops | The trusted update reloads the selected locked source and portion, calculates four nutrients without intermediate rounding, and compares all 26 persisted semantic/snapshot fields with `IS NOT DISTINCT FROM`. A complete match preserves version and `updated_at` while still recording the request receipt; any difference updates all 26 fields and increments version once. |
| 4D3a USDA energy selection is a NOURA policy, not a USDA mandate | USDA defines 2047 as Atwater general-factor energy and 2048 as food-specific-factor energy, but leaves the choice to the data user. For this starter catalog, NOURA selects 2048 when both exist, retains the complete 2047 row and rationale, and accepts 1008 only when it is the sole eligible kcal field, including historical Foundation records. A 1008/newer-ID mixture or duplicate required ID blocks curation. The 4/4/9 calculation is diagnostic only and cannot create canonical energy. This decision was explicitly approved for 4D3a. |
| 4D3a published-zero classification preserves uncertainty | A published numeric zero is copied exactly. Explicit USDA assumed-zero evidence is classified `assumed_zero`; otherwise it is `published_zero_cause_unknown`. Neither class asserts chemically proven absence. Missing required amounts block curation. The global policy was explicitly approved; individual unknown-zero rows need no separate policy approval but remain visible in evidence and validation warnings. |
| 4D3a separates USDA methodology from NOURA estimation | A USDA-calculated, derived, or imputed nutrient does not by itself set item-level `nutrition_estimated` to true. Direct transcription of four values from one selected USDA food keeps it false; per-nutrient method and missing metadata stay in the curation ledger. 4D3a adds only local policy/schema/validation infrastructure; production quantities, manifest population, and import remain later gates. |
| 4D3c uses natural Vietnamese display-name layering | The 40 reviewed display names favor natural user-facing Vietnamese. Material technical qualifiers omitted from a display name remain binding in `preparation_state` or the deterministic curator note; this layering does not broaden the selected USDA identity. All names are NFC-stable, release-safe under the pinned normalizer, and collision-free. |
| 4D3c coverage groups are discovery labels | `fitness_basic`, `vietnamese`, and `western` support catalog discovery and soft-target reporting; they are not nationality, origin, or exclusivity claims. The approved starter mapping is 23/10/7 and leaves three expected below-target warnings against unchanged 30/40/30 targets. |
| 4D3c identity and nutrition versioning is stable and executable | Candidate-based keys `starter-v1-c01` through `starter-v1-c40` and item version `"1"` remain fixed. The owner-reviewed bundle uses catalog version `4d3c-reviewed-v1`. Each nutrition digest remains SHA-256 over `key|version|calories=<normalized>|carbohydrate=<normalized>|protein=<normalized>|fat=<normalized>` using the executable exact-decimal normalization. |
| 4D3c provenance binds archive bytes, not Git records | Each evidence locator is the official USDA ZIP URL plus `#<json-root>/fdcId=<id>`; its SHA-256 is the digest of the complete pinned ZIP archive bytes, not a Git blob or record-level digest. Source publication, release/version, and batch-specific retrieval dates remain distinct. USDA FoodData Central is classified public domain under CC0 1.0, approved by the project owner with retained USDA attribution. |
| 4D3c keeps aliases and household portions empty | No alias or household/default portion has sufficient independent approval, so all alias and portion arrays are empty and `default_portion_applicable` is false. Direct gram logging remains possible from the per-100-g declaration. Future aliases or portions require separate evidence and review. |
| 4D3c population and 4C item review are separate lifecycle gates | All 40 items were populated together from 40/40 reviewed/accepted nutrient evidence; no partial manifest is permitted. The owner separately reviewed all 40 manifest items at `2026-10-06T10:30:51Z` as `project_owner`. Every item remains unpublished, catalog status remains `curation`, and structural validity does not authorize a renderer, SQL/seed generation, import, Supabase contact/deployment, Flutter consumption, or release readiness. |
| Food catalog lifecycle states must not be conflated | Reviewed nutrient evidence, a reviewed manifest item, a published manifest item, an `import_ready` catalog, an imported and remotely verified development row, and a production release are separate states with separate gates. Advancing one never implies another. |
| Source snapshot safety comes from domain row locks | Different idempotency keys do not serialize through advisory locks. Catalog food plus selected portion and owner food plus selected portion are loaded with one inner-join statement and compatible `FOR SHARE` locks; entry updates/deletes use `FOR UPDATE`. This is compatible with save/archive parent-first `user_foods FOR UPDATE` locking and prevents mixed source/portion snapshots. |
| Missing food-log deletes are privacy-preserving successes | Delete looks up only the caller-owned ID. Missing and other-owner IDs follow one branch that changes no domain row and stores a receipt with the requested ID and null result version. Cleanup may delete log rows only from registered owner/log-ID scope and must never expand that scope from delete-receipt result IDs. |
| Food match strength is source-neutral | The seven tiers in `FOOD_LOGGING_SPEC.md` rank textual match strength before source. Catalog/private source kind is a late deterministic same-tier tie-breaker, so a private exact name outranks a catalog substring. Exact-match recency is an explicit first tier; later recency cannot lift a weaker prefix/substring above a stronger tier. |
| Searchable mutation text is normalized before locking | Display name, supplied brand, aliases, and default/serving portion labels must normalize to non-empty values within the 4B1 stored-column bounds. Invalid normalized text returns `22023` before advisory locking, domain mutation, or receipt creation; null remains the only absent-brand representation. |
| MVP substring search requires measured plans | Current `left`/`strpos` predicates target the small catalog and bounded private data and do not fully use B-tree indexes. Approved runtime review captures representative `EXPLAIN (ANALYZE, BUFFERS)` plans; trigram/full-text indexes remain deferred until measured need. |
| 4C1 applies objective coverage taxonomy prospectively | The existing 40 `fitness_basic`/`vietnamese`/`western` assignments are grandfathered. Future cultural assignment requires specific identity evidence; translation, availability, use in a cuisine, and an English USDA description are insufficient. A culturally neutral, stable gram-loggable staple may instead qualify as `fitness_basic`. Every item has one group and receives full-catalog normalized-name and semantic-duplicate review. |
| 4C1 freezes expansion evidence before manifest population | `coverage-expansion-v1` reserves `c41`-`c100` as 7 fitness/basic, 23 Western, and 30 Vietnamese candidates in six fixed batches. Identifiers are never reused; replacements begin at the next unused identifier no earlier than `c101`. Foundation/SR remain pinned, Survey/FNDDS requires separate approval, branded and manufacturer evidence retain exact identity, and recipes use only accepted ingredient pins with `mass_weighted_no_retention`. All 60 manifest items will be populated together only after evidence closure and a global collision audit. |
| 4C2b source evidence uses a versioned v2 contract | The closed historical v1 source object cannot validate proposed-key binding, rejected alternatives, nutrient-identifier presence, preparation/edible-basis decisions, risks, or source-selection review. V1 remains byte-identical; all new expansion selections require v2. Presence is not nutrient-value approval, and a separate license review cannot approve a source. No production source batch or manifest change is authorized by this contract slice. |
| 4C3 expansion nutrient evidence has its own closed contract | The starter nutrient v1 schema and CLI bind candidate numbers 1-40 to starter source v1 and cannot safely validate c41-c50 against accepted source v2. The separate expansion nutrient v1 contract pins both committed research ledgers, preserves source constraints by deep equality and canonical SHA-256, and requires explicit global baseline inputs. Starter behavior is unchanged. |
| 4C3 applies the reviewed NOURA energy rule to expansion c41-c50 | Sole eligible 1008 is selected; dual 2047/2048 selects 2048 and retains the complete unselected 2047 row. Averaging and 4/4/9-derived selection remain forbidden; the existing 4/4/9 tolerance is diagnostic only. Missing energy, row provenance, or material source-risk binding cannot be waived. This extends the policy's scope, not its arithmetic, and does not accept any production nutrient amount. |
| 4C3 immutable ledger pins recognize exactly two checkout byte forms | The seven accepted ledgers are Git LF blobs, but Windows `core.autocrlf` may materialize CRLF bytes. Each logical ledger therefore permits exactly its reviewed LF blob SHA-256 and the SHA-256 of the byte-for-byte LF-to-CRLF conversion; the nutrient document declares the actual representation and digest. The validator hashes supplied evidence bytes before parsing and never normalizes evidence. Schema-file CRLF-to-LF identity remains a separate policy. No candidate, source, baseline, or nutrient evidence is reapproved by this correction. |
| 4C5 draft generation remains outside governed evidence | A local tool may transcribe original USDA row IDs and amount lexemes only from accepted source-v2 selections and reverified pinned archives. Its deterministic draft and exception report are intermediate review aids, never accepted nutrient evidence or an automatic manifest population. All six accepted evidence batches and the global collision audit still precede the separately authorized atomic 60-item population. |
| 4C5 initial batch-02 identity hypotheses | On 2026-10-26 the owner directed all ten c51-c60 entries into Western research, generic c52 Bolognese lasagne without assumed green pasta, unfilled c53 baguette, Brussels c57 waffle, and chocolate c60 brownie without assumed nuts/frosting. At that checkpoint exact names and boundaries remained pending; the later owner decision below supersedes that state. The 120-name collision check covers the 40-item catalog and both expansion batches. |
| 4C5 source leads remain unselected | `FOOD_CATALOG_BATCH_02_SOURCE_RESEARCH.md` pins archive provenance and records SR Legacy comparators for c55, c56 and c58, plus named recipe leads for the other seven, competing records, ingredient gaps and missing measured cooked yields. The owner now requires governed-recipe proof of c55 pastry; FDC 175012 cannot substitute. Row-ID presence does not approve nutrient quantities or energy. No accepted batch-02 source-v2 ledger exists. Source and nutrient reviews remain separate; the draft generator stays gated on accepted source v2. |
| 4C5 batch-02 source screening preserves uncertainty | `FOOD_CATALOG_BATCH_02_SCREENING.md` finds no archived apple-pie description proving pastry material or top-crust geometry; the research default is apple-filled pastry with top geometry unspecified, with FDC 175012 only a conditional lead. FDC 175047 directly names buttermilk prepared-from-recipe pancakes. FDC 169064 directly names soft pretzels but says nothing about surface salt; archived generic and “unsalted” sodium are 203 and 252 mg/100 g respectively, both label-derived, so sodium cannot establish salt treatment. Seven recipe routes have zero complete accepted ingredient-pin sets and zero exact measured finished yields; USDA's approximate c59 standardized-recipe yield is only a research benchmark. No source or amount is accepted. |
| 4C5 batch-02 owner accepts identity only | At shared UTC `2026-10-26T17:10:02Z`, `project_owner` accepted all ten c51-c60 bilingual identities, Western research groups and bounded edible preparations, changing c56 to `Bánh pancake sữa bơ` / `Buttermilk pancakes` without asserting topping absence. c55 requires a governed recipe to prove pastry with upper-crust geometry unspecified; c58 leaves surface salt unspecified without sodium inference. Candidate allocation remains proposed. Source selection, recipe pins, cooked yield, nutrient amounts, portions and manifest items remain unaccepted; the renamed c56 passed the 120-name pinned-normalizer collision check. |
| 4C5 batch-02 archive screen stays research only | At the original screening checkpoint, the read-only tool checked both pinned USDA archives and 20 requested SR records without amounts. Eight routes required governed recipes; c56 and c58 had conditional generic leads. The then-current validator extracted a candidate key from owner-review prose, blocking source-v2 proposals; the subsequent structured-key amendment resolved that gap. The existing pending `noura_recipe` representation was supported, but no versioned internal recipe identity/hash and license approval were evidenced for these eight routes. No source selection or review was accepted by that screen. |
| 4C5 source-v2 binding amendment | Source v2 already has a closed structured `candidate_binding`; no schema version change or accepted-ledger migration is needed. Derive the expected `starter-v1-<candidate_id>` key from the candidate ledger, compare it to the source binding, and retain number, group, bilingual identity, digest, review and uniqueness checks. Owner rationale is prose, never a key input. The unchanged c41-c50 accepted batch remains valid. A transient real-evidence c56 pending entry validates in isolation, but the ten-candidate production ledger still requires nine other source entries; no source batch is committed or accepted. See `FOOD_CATALOG_SOURCE_V2_BINDING_AMENDMENT.md`. |
| 4C5 batch-02 source evidence remains research-only | The pinned USDA archive screen now includes 22 records and no obsolete rationale-key exception. FDC 175047 and 169064 are conditional generic research leads for c56/c58, with topping/formula/fat and salt/wash/edible scope unresolved respectively. Full-description search found no exact generic substitute for the eight owner-bounded recipe routes; c55 still requires pastry-proof governed recipe. Source-v2 requires all ten committed candidate bindings, so do not create a partial production ledger or fake recipe/license/yield evidence. No new owner identity choice is needed; source review is a later independent decision. See `FOOD_CATALOG_BATCH_02_SOURCE_EVIDENCE_MATRIX.md`. |

Private service keys, including Gemini, USDA private credentials if applicable, and Supabase server secrets, belong in managed backend secrets—not Flutter source, assets, `.env.example`, or builds.

## 2026-10-29 ? Food dataset strategy v2 (draft work authorized)

Use `food-data-v2.0` bulk draft extraction and exception-first human review;
retain human ownership of the approved snapshot and every exception disposition.
See [the policy diff](FOOD_DATA_POLICY_V2.md) for exact historical clauses and
activation boundaries. Proposed superseded, pending owner before population:
4C1 freeze / 4C5 requirement to close exactly six batches and add exactly 60
items before a useful pilot. Preserve atomicity of the owner-approved snapshot,
ID non-reuse, accepted evidence, eligible sources, global normalized/semantic
collision audit, default portions and release/import lifecycle gates.

Integrity is independent of identity fit. B retains representative limits and
requires owner approval plus visible UI estimate labeling under a future
versioned contract; C never enters catalog. `manifest.v2-proposal.1` proposes
identity limits and explicit gram-only mode, without weakening v1. Owner has
not approved that contract or pilot membership. No population, review-state
change, publish, SQL/import artifact, Supabase, UI implementation, push or merge
is authorized. Prior 4C5 local commits are preserved, not assumed merged.

## 2026-10-29 ? Food logging development prototype A

Use a separately guarded debug-only entrypoint (`lib/main_food_dev.dart`) with
injected CatalogReader and owner-bound DiaryRepository interfaces. The normal
production entrypoint and fixture-free production import graph are unchanged.
Six historical reviewed-but-unpublished foods are offline fixture evidence,
not publication, catalog approval or an authentication bypass in the real app.

The prototype uses integer decimal arithmetic, <=4-place quantity input,
>0 to 5000 g, exact product followed by one explicit PostgreSQL-style final
four-place rounding. Daily totals sum stored snapshots. Gram edits keep the
saved per-100-g basis, name, source, digest and version per this task's explicit
instruction. This development behavior differs from the existing backend RPC
source-refresh contract; resolve that difference explicitly before any backend
update adapter. No RPC/schema/validator is changed here.

MemoryDiaryRepository is prototype A only. B needs owner approval of a durable
storage dependency/privacy choice and actual restart verification. Proposed:
shared_preferences 2.5.5 already locked transitively, direct exact declaration
only after approval; plaintext origin/owner partitions, no credentials, no sync,
no multi-tab or production storage claim. Approval has not been received in this
checkpoint. Browser automation host was unavailable; native Chrome access
approval timed out, so no actual UI/restart verification is claimed.

Catalog import C and production release E remain separately authorized gates;
gram-only fixture UI never waives the manifest default-portion policy. See
[gate audit](FOOD_LOGGING_DEV_GATE_AUDIT.md) and [report](FOOD_LOGGING_DEV_REPORT.md).

## 2026-10-29 - Android B, approved SQLite and offline identity

Owner chooses Android acceptance, Web only for development/regression. Owner
approved sqflite 2.4.5 + path 1.9.1, dev sqflite_common_ffi 2.4.5 + SDK
integration_test/native artifacts, then separately sqlite3 3.5.2 instead of 3.8.0
to preserve Flutter/meta 1.18.0 and all original locked versions. No overrides.
Owner accepts one fixed offline development profile without persona switching;
repository owner tests do not constitute real authenticated account acceptance.
The former unapproved Web key-value proposal is not selected.

Use structured app-private SQLite schema/snapshot v1, decimal TEXT and immutable
basis/provenance snapshots behind DiaryRepository. Fail closed on unsupported
versions/corruption, preserve data; explicit tested migration required for future
versions. No reset fallback, credentials, backend connection or automatic upload.
Android dev package is isolated; debug backups/transfers excluded. Plain SQLite
is unencrypted and data may be lost on uninstall/clear/device loss.

Existing SDK/Pixel_7 AVD sufficed for Android native tests and actual UI two-process
restart evidence. No SDK install/upgrade/license or machine-setting authority
was inferred. Automatic project SDK/JDK downloads are disabled. See
[B plan](FOOD_LOGGING_ANDROID_B_PLAN.md) and [report](FOOD_LOGGING_ANDROID_B_REPORT.md).
C/import and E/production remain independent, unauthorized gates.

## 2026-10-29 - Correct B picker without changing date policy

FOOD_LOGGING_SPEC diary policy permits new entries/moves only today through the
previous 365 local dates. Retention and edits at an existing historical date
remain valid. Independent audit of e59e30f found a mismatch between unrestricted
history viewing (from 1900) and the new-entry picker's initialDate.

Keep invalid inherited new-log dates visible with an explanation and disable
Save until the user confirms a permitted date. Bound only the picker's initial
highlight; never silently rewrite the form date or save on picker open/cancel.
For historical edits, allow the unchanged saved date or an in-window move,
not intermediate dates outside the creation window. Reuse existing domain
validation as the picker predicate and save guard; no policy or storage change.
New correction tests are software evidence, not renewed Android restart evidence
or catalog/import/production authorization. B still needs independent re-audit.

## 2026-11-28 — Bounded workflow accepted; resume product preparation

Accept workflow controller at 6afbecd with frozen runtime SHA evidence, 69 tests
twice and an independent PASS reviewer continuation. Original quota/cleanup
failures remain BLOCKED. See docs/ai/QA_WORKFLOW_V2_20261128.md for provenance.
Documentation/product work does not invalidate unchanged controller acceptance.
Each new task still needs explicit scope, host checks and separate reviewer PASS;
this is trusted-local execution, not arbitrary-code OS isolation or permission
for backlog automation, remote delivery, schema/data changes or product release.
Next task is one source-based Android/backend preflight document. Existing app,
debug pilot, saved nutrient basis and full approved thesis scope are preserved.

## 2026-11-29 — Read-only local workflow dashboard

Owner requested visible task/AI/project tracking. Use a separate stdlib observer,
scoped per-project run root and explicitly registered historical runs; keep the
accepted controller unchanged. Runtime records drive task status, a dated manual
board drives thesis milestones. Preserve failed history and labelled archives.
No action endpoints, raw source/log API, cloud publication, new dependency or
process-liveness claim. Tests and independent final audit plus browser QA are in
docs/AI_DASHBOARD_QA_20261129.md. Next work resumes Android/backend prerequisites.

## Read foundation before live integration (2026-11-29)

Owner authorized next planned work and selected Pixel_7 API36. Implement the
independently testable snapshot reader while live metadata is unavailable;
preserve the offline pilot and existing Android app/data. Stored nutrient totals
remain authoritative, historical reads have no creation window, every auth
transition needs a fresh identity, and paging requires explicit completion.
Transport consistency, provider/UI isolation and RLS await actual integration.
The implementation remains NEEDS_FIX; manager canonical formatting led to five
passing checks. CLI audits remain BLOCKED (wrong role then quota); a fresh
independent in-chat review is separately recorded as REVIEWED, never controller
ACCEPTED. No controller source or validation policy was changed to obtain that
review. Continue product work within verified scope rather than relaunching the
same quota-blocked audit repeatedly.
