# NOURA

NOURA is an English-language, international calorie and meal tracker with stronger Vietnamese-food coverage. It is a solo graduation project targeting November 2026, developed on Flutter Web first and validated on Android before release.

## Current state

Milestones 0 and 1 establish the Flutter foundation, design system, reusable components, and responsive app shell. Milestone 2 adds two-family nutrition onboarding, Daily Plan Calculator v2, and presentation-only email auth screens. Milestone 3B designs the first Supabase schema and RLS migration, but it has not been applied or connected to Flutter. Authentication and persistence remain disconnected; no guest completion exists and refreshing resets onboarding state.

## Backend schema design

The canonical, unapplied SQL migration is under `supabase/migrations/`. Review
`docs/BACKEND_SCHEMA.md`, `docs/SECURITY.md`, and `supabase/README.md` before any
manual apply step. Never apply a migration or add Supabase configuration without
separate approval.

## Local validation

```powershell
dart format --set-exit-if-changed .
flutter analyze
flutter test
flutter build web
```

Copy `.env.example` to a locally ignored `.env` only in a separately approved
Flutter integration step; schema design does not require local configuration.
Never put Gemini or other private service credentials in the Flutter client;
keep them in backend secrets.

See `docs/PLAN.md` and `docs/STATUS.md` before starting work.
