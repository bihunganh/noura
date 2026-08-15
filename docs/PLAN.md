# Implementation Plan

Timeline assumes one developer from August through November 2026. Do not advance until the active milestone's acceptance criteria and validation pass. Unless a milestone explicitly adds backend/Android checks, its validation baseline is `dart format --set-exit-if-changed .`, `flutter analyze`, `flutter test`, and `flutter build web`.

## 0. Repository and specification foundation — August 15-17

- **Goal:** Establish a safe, reproducible Flutter baseline and authoritative scope.
- **Deliverables:** Web/Android Flutter scaffold, placeholder/test, Git hygiene, environment example, repository instructions, product/design/technical documentation.
- **Dependencies:** Flutter 3.44.2, Dart 3.12.2, empty workspace.
- **Acceptance criteria:** Required files exist; only placeholder UI; no secrets/packages; web baseline passes.
- **Validation commands:** Baseline commands plus `git status --short`.
- **Risks:** Missing Git identity, incomplete specifications, Android warnings intentionally deferred.
- **Status:** Completed.

## 1. Design system, reusable components, and app shell — August 18-24

- **Goal:** Turn approved tokens and references into accessible reusable UI foundations.
- **Deliverables:** Local Inter assets, tokens/theme, buttons/inputs/cards/state views, responsive shell, bottom navigation, component tests.
- **Dependencies:** Milestone 0 and all three approved UI boards copied into `assets/references/`.
- **Acceptance criteria:** Components cover focus/hover/pressed/disabled, 320 px web width, semantics and token rules; visual comparison documented.
- **Validation commands:** Baseline plus targeted golden/widget checks if adopted.
- **Risks:** Missing font license/assets or reference boards; premature screen-specific styling.
- **Status:** Completed on `feat/milestone-1-design-system`.

## 2. Onboarding screens and local navigation — August 25-31

- **Goal:** Make screens 1-5 navigable using local/mock state.
- **Deliverables:** GoRouter/Riverpod setup, authentication facade mock, onboarding forms, validation, plan preview, route tests.
- **Dependencies:** Milestone 1.
- **Acceptance criteria:** First/return navigation paths and validation work without backend; mock display values stay outside business logic.
- **Validation commands:** Baseline plus onboarding widget/navigation tests.
- **Risks:** Mixing temporary local state with future backend concerns; weak keyboard behavior.
- **Status:** Completed on `feat/milestone-2-onboarding`.

## 3. Dashboard, food search, and diary with mock repositories — September 1-10

- **Goal:** Complete screens 6-12 behavior against replaceable mock data.
- **Deliverables:** Feature-first modules, repository contracts/mocks, search/serving, diary CRUD, AI-review UI states and manual fallback.
- **Dependencies:** Milestone 2 and approved food/serving domain shapes.
- **Acceptance criteria:** Manual logging updates totals; loading/empty/error states work; no AI/provider calls.
- **Validation commands:** Baseline plus dashboard/search/diary integration tests.
- **Risks:** Overfitting mocks, rounding inconsistencies, accidental coupling to widgets.
- **Status:** Not started.

## 4. Weight, progress, and profile with mock repositories — September 11-17

- **Goal:** Complete screens 13-15 with coherent local behavior.
- **Deliverables:** Weight CRUD, accessible analytics, profile/goal editing and mock persistence.
- **Dependencies:** Milestones 2-3.
- **Acceptance criteria:** Numeric kg data, meaningful insufficient-data states, recalculation preview, accessible chart alternative.
- **Validation commands:** Baseline plus weight/profile/analytics tests.
- **Risks:** Misleading trends and destructive profile changes.
- **Status:** Not started.

## 5. Domain calculations and automated tests — September 18-24

- **Goal:** Make BMR, TDEE, goals, scaling, and summaries deterministic and auditable.
- **Deliverables:** Pure domain formulas with versions/rounding rules, value validation, boundary/table-driven unit tests.
- **Dependencies:** Validated product equations and domain model.
- **Acceptance criteria:** Representative and boundary cases pass; UI does not calculate nutrition; historical snapshots remain explainable.
- **Validation commands:** Baseline plus full domain coverage suite.
- **Risks:** Formula/product-policy ambiguity, floating-point rounding, unsafe ranges.
- **Status:** Not started.

## 6. Supabase project, authentication, and database schema — September 25-October 3

- **Goal:** Establish secure online accounts and account-isolated data.
- **Deliverables:** Approved Supabase project, migrations, RLS tests, client publishable config, auth/profile/goal repositories, backend secret setup documentation.
- **Dependencies:** Milestone 5, user-created Supabase account/config, finalized contracts.
- **Acceptance criteria:** Sign-up/in/out and profile/goal persistence work; cross-account access tests fail safely; no secret reaches client/repository.
- **Validation commands:** Baseline plus migration/RLS/auth integration checks defined with backend setup.
- **Risks:** RLS mistakes, environment drift, email-delivery constraints.
- **Status:** Not started.

## 7. Real food search, recipes, and diary persistence — October 4-13

- **Goal:** Replace mocks with reliable online food and diary data.
- **Deliverables:** Curated import pipeline, USDA adapter, aliases/servings, custom foods/recipes, persisted diary and summaries.
- **Dependencies:** Milestone 6, licensed/traceable data sources, initial curated dataset.
- **Acceptance criteria:** Provenance is visible; pagination/search and CRUD work online; totals match deterministic tests; offline failures preserve input.
- **Validation commands:** Baseline plus repository/API/database integration and import validation.
- **Risks:** Food licensing/quality, duplicates, serving normalization, external quota.
- **Status:** Not started.

## 8. Secure image upload and Gemini analysis pipeline — October 14-22

- **Goal:** Implement the authenticated hybrid image-analysis flow.
- **Deliverables:** Private upload, Edge Function, schema validation, provider-independent service, normalization/matching, editable review and confirmation.
- **Dependencies:** Milestone 7, approved Gemini project/key stored as backend secret, finalized image/AI contracts.
- **Acceptance criteria:** No client key; malformed/uncertain results fail safely; only confirmed deterministic values enter diary; manual fallback always works.
- **Validation commands:** Baseline plus Edge Function tests, contract tests, secret scan, smoke image set.
- **Risks:** Provider variability, image privacy, latency, hidden ingredients.
- **Status:** Not started.

## 9. AI evaluation, caching, quota, and corrections — October 23-31

- **Goal:** Measure and control AI behavior within free-tier constraints.
- **Deliverables:** Versioned datasets, cache key, daily quotas, bounded retries/429 behavior, usage metadata, correction capture, evaluation report.
- **Dependencies:** Milestone 8 and consented/licensed evaluation images.
- **Acceptance criteria:** Regression set passes agreed thresholds; cache separates versions; quota cannot be bypassed by client; all failures offer manual entry.
- **Validation commands:** Baseline plus regression/evaluation, concurrency, quota, cache, and correction tests.
- **Risks:** Dataset bias, quota exhaustion, sensitive-image retention, benchmark leakage.
- **Status:** Not started.

## 10. Android tooling, device testing, and APK — November 1-10

- **Goal:** Validate the final primary platform only after explicit tooling approval.
- **Deliverables:** Android SDK/tooling setup, final application ID, signing plan, permissions, physical/cloud-device matrix, release APK.
- **Dependencies:** Milestones 0-9, chosen device strategy and application ID, explicit approval for installations/signing.
- **Acceptance criteria:** Debug/release builds and critical flows pass on target Android versions; camera/upload and lifecycle work; secrets absent from APK.
- **Validation commands:** Baseline, `flutter doctor -v`, Android tests, and approved APK build/signing verification.
- **Risks:** Late toolchain/device issues, permission differences, signing/key management.
- **Status:** Not started; Android tooling intentionally deferred.

## 11. Final QA, performance, accessibility, and graduation demo — November 11-25

- **Goal:** Produce a stable, defensible submission and realistic demo.
- **Deliverables:** Full QA matrix, 100-image benchmark, accessibility/performance fixes, privacy copy, backup demo data, release notes and demo script.
- **Dependencies:** Milestone 10 and release candidate backend/data.
- **Acceptance criteria:** All project-wide criteria pass on web and Android; no critical defects; benchmark composition/results documented; recovery/demo plan rehearsed.
- **Validation commands:** Baseline plus full integration/e2e, Android release checks, performance/accessibility audits, final secret scan.
- **Risks:** Late regressions, network/demo failure, unresolved privacy or data-quality issues.
- **Status:** Not started.
