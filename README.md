# NOURA

NOURA is an English-language, international calorie and meal tracker with stronger Vietnamese-food coverage. It is a solo graduation project targeting November 2026, developed on Flutter Web first and validated on Android before release.

## Current state

Milestones 0 and 1 establish the Flutter foundation, design system, reusable components, and responsive app shell. Milestone 2 adds the local Welcome-to-Daily-Plan onboarding flow with deterministic nutrition estimates. Authentication and persistence are not connected; refreshing the app resets onboarding state.

## Local validation

```powershell
dart format --set-exit-if-changed .
flutter analyze
flutter test
flutter build web
```

Copy `.env.example` to a locally ignored `.env` only when backend work begins. Never put Gemini or other private service credentials in the Flutter client; keep them in backend secrets.

See `docs/PLAN.md` and `docs/STATUS.md` before starting work.
