# NOURA

NOURA is an English-language, international calorie and meal tracker with stronger Vietnamese-food coverage. It is a solo graduation project targeting November 2026, developed on Flutter Web first and validated on Android before release.

## Current state

Milestones 0 and 1 establish the Flutter foundation and responsive app shell. Milestone 2 adds nutrition onboarding and Daily Plan Calculator v2. Milestone 3B's core schema migration was manually applied to the development Supabase project: trigger creation, all 21 postflight checks, two-user RLS isolation, and cascade cleanup passed. Milestone 3C adds real email/password authentication, six-digit signup OTP confirmation, restored sessions, guarded routing, and observably idempotent transactional onboarding persistence. The initial RPC migration was manually applied on 2026-08-21 and passed its 9/9 preflight and 12/12 postflight checks. The 2026-08-22 idempotency-hardening migration was also applied successfully, with 10/10 preflight and 10/10 postflight checks plus a transaction-based runtime verification that passed and rolled back its test changes.

## Backend schema design

Canonical ordered SQL migrations are under `supabase/migrations/`. The
`20260821000100_complete_nutrition_onboarding_rpc.sql` and
`20260822000100_harden_onboarding_rpc_idempotency.sql` migrations were manually
applied and runtime-verified in the development project. Review
`docs/BACKEND_SCHEMA.md`, `docs/SECURITY.md`, and `supabase/README.md` before any
manual apply step. The repository is not linked to the Supabase CLI.

Milestone 4B1 adds the unapplied
`20260822000200_create_food_logging_schema.sql` migration with eight empty food
schema tables, constraints, indexes, trigger-maintained normalization,
SELECT-only RLS/grants, and no client mutation path. Milestone 4B2a adds the
unapplied `20260823000100_create_food_search_and_user_food_rpcs.sql` migration
with authenticated bounded search and owner-scoped custom-food save/archive.
Search ranks source-neutral match strength before deterministic tie-breakers,
and custom-food writes reject normalized-empty searchable text before locking.
Neither food migration has been applied or runtime-verified; 4B2b log mutations
and the empty 4C catalog remain pending. Do not apply them without a separate
approved apply/runtime plan.

## Development configuration

Copy `config/dev.example.json` to the ignored `config/dev.json` and add only the
development project URL and Supabase publishable client key. Never use a service-role
key. Start Flutter Web with:

```powershell
flutter run -d chrome --dart-define-from-file=config/dev.json
```

Missing or malformed defines show a safe setup screen. Development confirmation
email is captured by Mailtrap Email Sandbox at `sandbox.smtp.mailtrap.io` on port
`2525`, not delivered to the recipient's real inbox. SMTP username/password remain
dashboard-only and must never be added to this repository. Supabase Email OTP Length,
the Confirm Signup template copy using `{{ .Token }}`, Flutter validation, and tests
must all remain aligned to six digits.

Development runtime verification completed real signup, six-digit signup OTP,
transactional RPC persistence, navigation to Today, and session restoration after a
browser refresh without a Welcome flash or Flutter exception. Auth logs also exposed
two corrected SMTP setup failures (TLS mode on port 465 and invalid SMTP credentials).
The app now classifies Auth HTTP 5xx/`unexpected_failure` as a sanitized server error,
not as an offline condition. This is development evidence only; production SMTP,
domain configuration, and real-inbox delivery remain deferred.

Milestone 4A defines the food-logging product contract:
separate curated and private foods, per-100-g nutrition, reviewed portions and aliases,
immutable diary snapshots, Meal 1-8 plus Snack, owner-scoped search/recents, source
provenance, and a trusted write boundary. 4B1 defines the unapplied schema
foundation and 4B2a defines unapplied search/custom-food lifecycle RPCs. See
`docs/FOOD_LOGGING_SPEC.md` and `docs/FOOD_DATA_STRATEGY.md`. No catalog rows,
Flutter food UI, food-log mutation RPC, or production food API is added.

## Local validation

```powershell
dart format --set-exit-if-changed .
flutter analyze
flutter test
flutter build web
```

Tests use injected gateways and require neither Supabase credentials nor network access.
Never put private service credentials in the Flutter client; keep them in backend secrets.

See `docs/PLAN.md` and `docs/STATUS.md` before starting work.
