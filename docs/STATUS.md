# Project Status

- Current milestone: **2 — Welcome, onboarding, and daily plan**
- State: Milestone 2 implementation and validation are complete on `feat/milestone-2-onboarding`.
- Environment: ready for Flutter Web.
- Android tooling: intentionally deferred; no Android build attempted.
- Backend: no Supabase account has been created or connected.
- Authentication: Sign In is an honest development notice; no account, session, or credential handling is implemented.
- AI: no Gemini API key has been created and no AI integration exists.
- Data: onboarding uses typed immutable Riverpod state in memory only; refresh resets the flow and no production data exists.
- References: all three approved UI reference boards are present and screens 1–5 were compared against board 01–05.
- Design system: the Milestone 1 dark Material 3 tokens, reusable components, safe-area navigation, and responsive frame remain in use.
- Navigation: the initial route is `/welcome`; guarded routes connect Goal, Body, Activity, and Plan before Start Tracking opens the existing `/today` shell.
- Nutrition: deterministic Mifflin–St Jeor-based v1 calculation, activity factors, goal adjustments, conservative lower boundaries, macro split, and rounding are documented in `NUTRITION_CALCULATION.md` and covered by pure Dart tests.
- Responsive web: the flow scrolls safely at 360×800, 390×844, 412×915, and desktop 1440×900; keyboard inset and existing bottom safe-area behavior are covered by widget tests.
- Validation: dependency resolution, formatting, analysis, 32 tests, Flutter Web build, and diff checks pass.
- Visual QA: the implementation was compared with the repository board, but direct runtime screenshots were not captured in the sandbox; no pixel-perfect claim is made.
- Known warning: `flutter build web` succeeds but Flutter 3.44 may report the existing missing `CupertinoIcons` font warning from platform support. No package was added to hide it.
- Deferred: real authentication, persistence, Supabase, Gemini, nutrition databases, food flows, camera, diary data, weight logging, charts, profile settings, Android verification, and every Milestone 3+ feature.
- Next step: review Milestone 2; do not start Milestone 3 until this feature branch is approved.
