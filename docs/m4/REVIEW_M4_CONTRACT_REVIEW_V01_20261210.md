# M4 slice 01 — review contract and fixtures

Historical review before owner decision. For current approved D1/D2/D4/D5 and
D3 deferred, use [contract v03](REVIEW_M4_CONTRACT_V03_20261210.md). Original
fixture arithmetic and review evidence below are retained as history.

Status: LOCAL_MOCK_SLICE_ONLY. This is an implementation review of v00, not
owner approval of a production read contract and not AC-R1–R3 acceptance.
User instruction on 10/12/2026 authorizes this isolated slice. App target is
15/12/2026; Review target is 11/12/2026. Those dates are targets, not receipts.

## Approved/existing rules reused

- One owner and the same phase/range across Nutrition, Workout and Progress.
  Phase ranges do not overlap inclusively; one editable metric row per owner/day.
- Nutrition uses saved nutrient totals and saved logical dates. `FoodNutrition`
  and `FoodAmount` perform exact four-place arithmetic; no catalog recalculation.
- `WorkoutSummary.calculate` owns completed-session, performed-working-set,
  external volume and grouped range PR semantics. Keys retain exercise/basis/side/
  load mode. No side multiplier or inferred weight for reps-only; tie sorting is
  the existing `WorkoutPerformance.compareTo`.
- `ProgressComparison` owns exact selected endpoints and end-minus-start in
  hundredths. Null/deleted/missing endpoints remain missing. `progressPhotoPair`
  uses explicit IDs on exact selected dates and ready metadata only.
- Missing logs do not establish no eating/training. No causal or body-composition
  inference. A session/selection change must discard prior data and callbacks.
- No raw photo URL/key/token/bytes in this read model. No image gateway called.
  Existing private-media restrictions still apply to future integration.

## v00 proposals implemented only as mock contract

These are local design choices for review, not newly approved business policy:

| Topic | Slice behavior | Still needed before real integration |
|---|---|---|
| Calendar range | `ProgressRange`, inclusive; saved logical dates, no timezone conversion of historical rows | Map each real module's date field and verify retained dates |
| Phase selection | Exact owner, version and range; tombstone/stale/mismatch rejected | Capture current M3 phase/lease and validate after reads |
| Nutrition coverage | Unique logged dates / selected calendar dates | Owner review of denominator and historical goals coverage |
| Nutrition mean | Exact numerator retained in `FoodNutrition`, denominator retained as `loggedDays`; null at zero days | Display precision/rounding sign-off; current four-place half-up is display-only |
| Adherence | Always null, explicit insufficient historical-goal contract | Formula and usable per-date saved-goal/log coverage; do not use today's target |
| Per-domain results | loading / ready / empty / unavailable; independent revision and loaded-at | Adapter proof of exact paging/count/dedup and revision consistency, freshness policy |
| Failure | No partial totals; bad proof/count, duplicates, mixed owner/request/revision fail that domain closed | Backend-specific error mapping/retry policy |
| Cross-domain consistency | Unique request identity on every select/refresh; no atomic transaction claim | Real session epoch, reload/invalidation hooks and lease revocation |
| Single date | Selected-day count one; no two-date comparison/pair | UX review; no nearest-date substitution |

No adherence, training score, trend, calories-burned, muscle/fat or other new
business formula has been added. The v00 average is represented as a rational;
rounding affects text only. The JSON expected values are unchanged.

## Expected values independently checked by existing domain logic

All six cases select 01–03/12/2026 inclusively (3 calendar days). R01–R05 use
phase-A v1; R06 uses B/custom range. All adherence values remain null.
Nutrition order below is kcal / protein g / carb g / fat g; all values retain
four decimal places in tests and UI.

| Fixture | Nutrition total; average over logged days | Coverage | Completed sessions / working sets / external volume hundredths | Range PR | Metric delta hundredths kg/cm | Photo IDs |
|---|---|---|---|---|---|---|
| R01 | 3000/150/300/60; 1500/75/150/30 | 2/3 | 1 / 1 / 10000 | load 1000, reps 10 | -50 / -50 | p1,p3 |
| R02 | 0/0/0/0; null | 0/3 | 1 / 1 / 10000 | load 1000, reps 10 | -50 / -50 | p1,p3 |
| R03 | 3000/150/300/60; 1500/75/150/30 | 2/3 | 0 / 0 / null | null | -50 / -50 | p1,p3 |
| R04 | 3000/150/300/60; 1500/75/150/30 | 2/3 | 1 / 1 / 10000 | load 1000, reps 10 | null / null | none |
| R05 | 3000/150/300/60; 1500/75/150/30 | 2/3 | 1 / 1 / 10000 | load 1000, reps 10 | -50 / -50 | p1,p3 |
| R06 | 0/0/0/0; null | 0/3 | 0 / 0 / null | null | null / null | none |

10000 volume hundredths = 100.00 kg·rep, not 10000 kg. A -50 metric delta is
-0.50 kg/cm, not -50 kg/cm. R05 excludes rows on 30/11 and 04/12 before building
the domain models and keeps both boundary days. Zero totals mean zero recorded
amount in a complete empty synthetic response, not zero actual consumption.

R01 has no nutrition targets either; “three domains present” does not mean
complete real-world recording or sufficient adherence evidence. R06's JSON
callback field is only a description: executable tests separately delay A's
success/failure, select B, and assert A is discarded. All expected numeric fields
are compared, including nulls. No expected fixture fields were edited.

## Public local seam and host obligations

- `ReviewSelection`: one owner, optional phase/version and exact range, two
  metric dates, explicit optional photo IDs. A/B here are synthetic aliases.
- `ReviewSource`: three replaceable read methods accepting `ReviewRequest`.
  `MockReviewSource` adapts synthetic JSON only. Its audit timestamps, meal,
  quantity, food label and timezone are synthetic scaffolding, not backend facts.
- `ReviewRead<T>`: request identity, revision, loaded-at, complete flag, exact row
  count and typed payload. `complete=true` alone is not real paging evidence;
  production adapters must establish it from their own verified read protocol.
- `ReviewController`: independent per-domain results, invalidation on every
  select/refresh, clear on session invalidation, late success/error suppression,
  safe disposal. Host owns/disposes it and calls `clear()` synchronously on
  logout or same-owner session replacement, before any new read can display.
- `ProgressReviewPage`: host-supplied choices (including custom-range presets),
  shared selection, provenance and missing-data labels. Not registered in the
  app router/providers. No free-form calendar/phase editor or real session host
  is part of this slice; host must supply choices from its validated sources.
- `MockReviewSource` holds one fixture input. For a synthetic A/B host, inject a
  `ReviewSource` dispatching to separate A/B fixture sources as in widget tests;
  never treat a wrong-owner response as an empty successful result.

The active M3 `progress_review_projection.dart` was read, not copied or changed.
Future integration must respect its `isCurrent`/read lease and per-state scope;
capturing a map once does not authorize retaining it after invalidation. The
current M1 day reader is not a complete range adapter. No real adapter is claimed.
