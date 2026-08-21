# NOURA

NOURA is an English-language, international calorie and meal tracker with stronger Vietnamese-food coverage. It is a solo graduation project targeting November 2026, developed on Flutter Web first and validated on Android before release.

## Current state

Milestones 0 and 1 establish the Flutter foundation and responsive app shell. Milestone 2 adds nutrition onboarding and Daily Plan Calculator v2. Milestone 3B's core schema migration was manually applied to the development Supabase project: trigger creation, all 21 postflight checks, two-user RLS isolation, and cascade cleanup passed. Milestone 3C adds real email/password authentication, six-digit signup OTP confirmation, restored sessions, guarded routing, and an idempotent transactional onboarding RPC adapter.

## Backend schema design

Canonical ordered SQL migrations are under `supabase/migrations/`. The new
`20260821000100_complete_nutrition_onboarding_rpc.sql` migration is intentionally
unapplied and must be reviewed and run manually in the Supabase SQL Editor. Review
`docs/BACKEND_SCHEMA.md`, `docs/SECURITY.md`, and `supabase/README.md` before any
manual apply step. The repository is not linked to the Supabase CLI.

## Development configuration

Copy `config/dev.example.json` to the ignored `config/dev.json` and add only the
development project URL and Supabase publishable client key. Never use a service-role
key. Start Flutter Web with:

```powershell
flutter run -d chrome --dart-define-from-file=config/dev.json
```

Missing or malformed defines show a safe setup screen. Development confirmation
email is delivered to Mailtrap Email Sandbox, not the recipient's real inbox. The
Supabase Confirm Signup template must contain `{{ .Token }}`. SMTP credentials remain
dashboard-only and must never be added to this repository.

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
