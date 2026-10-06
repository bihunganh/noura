# Project-wide Acceptance Criteria

- The app compiles for Flutter Web with no critical analyzer issues and all tests passing.
- Main flows are usable, not merely visually similar to references.
- Nutritional calculations are deterministic and covered by unit tests.
- AI failure, invalid output, quota exhaustion, or camera unavailability never prevents manual logging.
- Authentication and database policies isolate every user's private data.
- No secret is present in Flutter code, assets, logs, repository history, or web/Android builds.
- Empty, loading, validation, and recoverable error states exist for data-driven screens.
- UI follows approved tokens and implements keyboard access, semantics, focus visibility, touch targets, and contrast basics.
- Android build and device verification are required before final submission.
- A screen is not complete based only on visual similarity; behavior, data, validation, accessibility, responsiveness, tests, and failure handling must also pass.

## Milestone 2 acceptance evidence

- Welcome, two-level Goal, Body, Activity, Daily Plan, Email Sign Up, and Email Sign In are connected with typed local state and guarded onboarding routes.
- Body fields enforce conditional/optional target-weight rules and reject blank-required, non-finite, negative, out-of-range, and wrong-direction values without losing valid input.
- The pure calculator and state controller are covered independently from widgets; UI code performs no calorie or macro arithmetic.
- Calculator v2 covers six subgoals, distinct plan-family adjustments/macros, lower boundaries, protein cap visibility, and final-only rounding.
- Widget tests cover focus/subgoal disclosure, resistance context, account gate, honest auth forms, validation, back/data retention, direct-route recovery, keyboard inset, responsive viewports, and existing shell behavior.
- Daily Plan cannot complete onboarding or enter Today until real authentication and persistence exist; guest/skip actions are absent.
- Authentication, persistence, Supabase, Gemini, food data, and production Today content remain explicitly outside this milestone.

## Milestone 3C acceptance evidence

- Real Supabase email/password gateway calls replace presentation-only notices.
- Confirm Email remains enabled; six-digit signup OTP verify/resend uses a local 60-second cooldown and requires a real session before persistence.
- Typed bootstrap/session state guards protected, public, onboarding, and OTP routes.
- The existing calculator v2 result maps explicitly to one transactional RPC payload with no client user ID; Today is reached only after persistence succeeds.
- Missing configuration renders a safe deterministic setup screen; tests use fakes and make no network calls.
- The RPC migration was manually applied to the development project; its 9/9 preflight and 12/12 postflight checks passed.
- The idempotency-hardening migration was manually applied successfully; its 10/10 preflight and 10/10 postflight checks passed. A transaction-based runtime test proved identical calls preserve row counts and all completion/calculation/audit timestamps, while changed payloads update only affected nutrition rows; the test transaction ended with rollback.
- Real development signup, six-digit `OtpType.signup` verification through Mailtrap Sandbox, transactional persistence, Today navigation, and refresh-time session restoration passed without a Welcome flash or Flutter exception.
- Auth HTTP 5xx/`unexpected_failure` renders sanitized server-error copy and cannot expose SMTP/TLS details; only a pre-response client fetch failure renders the connection message.
- Supabase Email OTP Length, confirmation template copy, Flutter validation, and tests remain aligned to six digits.
- Production SMTP/domain configuration and real-inbox delivery remain deferred and are not covered by this development acceptance evidence.

## Milestone 4A design acceptance

- Scope explicitly includes catalog/search, reviewed portions, private foods,
  manual logging, Meal 1-8/Snack grouping, daily snapshot totals, and history;
  excluded AI/barcode/recipe/activity/restaurant features are not implied.
- Separate curated and private-food models, child aliases/portions, immutable log
  snapshots, source versioning, date/meal invariants, and account-deletion
  implications are documented without creating SQL.
- Search covers owner recents, canonical/alias ranking, case/accent behavior,
  stale-response protection, and safe empty/loading/error/offline states.
- Calculation policy specifies no intermediate rounding, fixed-decimal snapshot
  precision, finite positive grams up to 5,000 per entry, nonnegative nutrients,
  and totals derived only from snapshots.
- The approved date contract distinguishes the exact client-enforced local
  today/previous-365-day creation/move window from the RPC UTC one-day safety
  envelope. Future creation/moves and bulk import are excluded; older entries
  remain visible and editable in place without becoming movable out of range.
- Optional `consumed_time` is consistently specified as user-entered local
  `time without time zone` for `diary_date`, independent from meal inference and
  server-generated `logged_at`/audit timestamps.
- Hybrid source policy records the approximate 40 Vietnamese / 30 Western / 30
  fitness-basic target, the required pre-4C item manifest, provenance/review
  requirements, USDA CC0 attribution, deferred Open Food Facts licensing review,
  and AI's non-authoritative role. Exact catalog contents do not block 4B.
- NIN/FAO values are not copied, scraped, or bulk-ingested without explicit
  reuse permission. Vietnamese mixed dishes use reproducible, versioned NOURA
  reference recipes from eligible ingredient sources and remain labeled as
  estimates where variability exists.
- Trusted write proposals derive `auth.uid()`, recalculate snapshots, prevent
  duplicate writes, keep catalog client-read-only, and preserve owner/audit
  immutability. No runtime security claim is made.
- MVP delete requires confirmation and duplicate-submit protection, preserves or
  restores UI state on confirmed failure, reconciles ambiguous timeouts, and has
  idempotent not-found retry semantics. Timed Undo and soft delete are absent.
- Only documentation changes; format, analyzer, all existing tests, diff checks,
  and secret/artifact audit pass.

## Milestone 4B-4D gates

### 4B1 static schema evidence

- One forward-only, applied and verified migration creates exactly eight empty food tables,
  fixed-decimal constraints, ownership-preserving FKs, targeted indexes,
  normalization/updated-at triggers, seven SELECT-only policies, and no client
  write path.
- Static tests pin the canonical hash of all four migrations, remain portable
  across Windows line endings, and verify transaction/delimiter structure,
  object-name separation, RLS/grants, constraints, FKs, indexes, helper
  volatility/revokes, absence of dynamic date checks, and absence of seeds or
  credentials.
- The approved 4B PostgreSQL/runtime scope verified parsing, normalization,
  isolation, cascades, and constraint behavior; catalog-dependent search fixtures
  remain deferred to 4C.

### 4B2 trusted RPCs and runtime security

- The forward-only, applied and verified 4B2a migration implements exactly
  authenticated `search_foods`, `save_user_food`, and `archive_user_food`; no
  earlier migration is edited, no table/RLS/grant foundation changes, and no
  catalog seed is added.
- Supporting static tests pin the canonical migration hash and isolate
  each function to check empty search paths, auth-derived identity, exact EXECUTE
  ACLs, branch-local catalog/owner filters, deterministic ordering, normalized
  input guards, owner/version checks, and receipt boundaries.
- The separately approved manual plans and runtime harnesses verified the
  executable 4B2a/4B2b sequential and concurrency scope, followed by verified
  cleanup. Catalog-dependent ranking remains deferred to 4C.
- The applied and verified 4B2b migration implements food-log create/update/delete
  and authoritative snapshots; it remains separate from 4B2a.
- Every exposed table has explicit grants/RLS. Two-user tests prove catalog
  read-only access, private owner isolation, cross-user denial, RPC owner
  derivation, immutable audits, and snapshot/date/meal validation.
- Date tests distinguish unchanged edits to retained older rows from prohibited
  moves, exercise both UTC safety-envelope edges, and do not claim exact local
  enforcement without a persisted verified IANA timezone. Time tests preserve
  `consumed_time` independently from `logged_at` and meal number.
- Log create/update retries are idempotent and never trust client owner or
  catalog nutrient values. Delete retries and already-absent owner rows are
  idempotent without exposing another user's existence. Account-deletion
  ordering is tested separately.

### 4C curated catalog and search

- The versioned Git manifest is the authoritative curation/audit record. Its
  current `4d3c-reviewed-v1` curation state contains exactly 40 reviewed but
  unpublished production items and is not catalog approval or import evidence.
  Test-only fixtures are explicitly marked and rejected by production
  validation. No renderer, generated SQL, seed migration, import, or remote
  verification is part of this review phase.
- The isolated `tools/food_catalog` package runs actual Draft 2020-12 structural
  validation and a separate semantic gate. Catalog status remains `curation`;
  validation reports three below-target coverage warnings and
  `RELEASE NOT_READY`. Structural validity is not release readiness.
- Release validation pins the PostgreSQL 17 unaccent mapping, rejects unproven
  identity Unicode, preserves exact decimal lexemes, mirrors 4B1 storage bounds,
  requires structured source/license evidence and reproducible recipe yield and
  ingredient digests, and emits value-free diagnostics.
- A complete manifest is reviewed before seed/import. Approximately 100 approved
  records target the documented category mix without requiring exact counts when
  duplicates or ineligible sources are removed; each item has its stable key,
  name/category/aliases/preparation, per-100-g nutrition, default portion,
  source/version/license note, estimated/review status, and mixed-dish rationale.
- Item-level source/review outcomes are approved before import. No unknown-license
  NIN/FAO value or other record is published.
- Reviewed nutrient evidence, a reviewed manifest item, a published manifest
  item, an `import_ready` catalog, an imported and remotely verified development
  row, and a production release remain separate acceptance states.
- Deterministic fixtures verify `phở`/`pho`/`beef pho`, case/accent handling,
  alias collisions, ranking, pagination, private recents, and no cross-user data.

### 4D Flutter manual logging and diary

- Catalog and custom-food add flows, portions/direct grams, date, Meal 1-8/Snack,
  edit/move/delete, retry, duplicate prevention, refresh, empty diary, partial
  progress, and neutral over-target states work end to end with fakes and the
  separately verified backend.
- Delete confirmation prevents duplicate submit; confirmed failure preserves or
  restores the row with retry, and an ambiguous timeout reconciles with the
  server. No timed Undo is presented in the MVP.
- UI totals match persisted snapshots and remain stable after source-food edits.
- Responsive widget tests cover supported web viewports, text scaling,
  accessibility semantics/focus, and estimated-serving/source labeling. Android
  runtime verification remains required at its planned milestone.
