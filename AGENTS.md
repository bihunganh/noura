# Repository Instructions

- Read the relevant files in `docs/` before implementing a feature.
- Follow `docs/PLAN.md` milestone by milestone and scope changes to the active milestone.
- Do not add features outside `docs/PRODUCT_SPEC.md` or perform large unrelated refactors.
- Do not upgrade Flutter, Dart, or dependencies without approval. Do not install Android tooling at this stage.
- Never put Gemini or other private keys in Flutter code. Gemini calls must use authenticated server-side functions.
- Treat AI output as an estimate. Every AI result must be editable before saving, and AI-generated nutrition values must never be the only source of truth.
- Keep nutritional calculations deterministic and testable.
- Do not delete tests merely to make validation pass. Fix validation failures before moving milestones.
- After meaningful changes run:
  - `dart format --set-exit-if-changed .`
  - `flutter analyze`
  - `flutter test`
  - `flutter build web`
- Update `docs/STATUS.md` after each milestone and record architectural decisions in `docs/DECISIONS.md`.
- After each task, report modified files, validation commands, and known issues.
- Do not claim visual accuracy without comparing the implementation against repository reference images.
