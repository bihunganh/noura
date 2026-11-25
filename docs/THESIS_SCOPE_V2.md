# NOURA graduation scope v2

Confirmed directly by the owner on 2026-11-22: the proposal has supervisor
approval; delivery is approximately February 2027; prioritize that proposal;
use separate AI developer/reviewer sessions. The owner reports Supabase is
running and Android testing uses an emulator. These are owner-reported facts,
not a new remote/schema or native-device verification.

## Product and contribution

Nutrition, resistance-training performance and body progress link by user,
date range and goal phase. Progress Review summarizes these domains together,
states missing data and does not infer causation or muscle/fat measurements.
The assistant retrieves and analyzes real records; proposed writes follow
preview -> edit/confirm/cancel -> server validation -> receipt.
Adults tracking their own progress are the target. Monitoring is in scope;
diagnosis, clinical nutrition, exercise prescription and photo body-fat
estimation are excluded. Vietnamese UI; kg/g/kcal; Android primary, Web useful
for iteration. Running/swimming/boxing, wearables, social features and advanced
program optimization are later product directions, not this delivery's default.

## Approved requirement map

| ID | Required graduation behavior | Verified implementation on takeover |
|---|---|---|
| F01 | Account, profile, goals, units and owner data controls | Auth/onboarding/profile foundation; controls incomplete |
| F02 | Search, quantity/serving, meal diary and daily totals | Separate Android debug diary; main-app integration pending |
| F03 | Reusable personal foods and ingredient recipes | Backend custom-food contracts; complete recipe UX pending |
| F04 | Saved nutrition target with source/estimate disclosure | Calculator v2/onboarding foundation |
| F05 | User-created workout templates and schedule | Pending |
| F06 | Exercise/session/set/rep/load, warm-up vs working set, optional RPE/RIR | Pending |
| F07 | Exercise history, PR, volume load, working sets, period comparisons | Pending |
| F08 | Editable weight/measurements and trends | Pending |
| F09 | Private front/side/back photos, comparison, timeline and timelapse | Pending |
| F10 | AI READ of actual nutrition/workout/progress data | Pending |
| F11 | AI ANALYZE with bounded date range and missing-data handling | Pending |
| F12 | AI ACT with preview, confirmation and idempotent execution | Pending |
| F13 | Unusual-input warning before save | Pending across workout/history |
| F14 | Export/delete personal data in declared implementation scope | Pending |
| F15 | Goal phases with dates and linked records | Pending |
| F16 | Progress Review joining nutrition, training, metrics and photos | Pending |

These labels are not task authorizations or claims of runtime acceptance.
Food-image recognition is a documented product direction; its priority must not
displace the approved F10-F12/F16 cross-domain contribution. Any actual scope
reduction needs an explicit owner/supervisor decision.

## Acceptance and evaluation

- Deterministic expected results for food conversions, totals, PR, volume and
  date/phase filtering; record rounding rules.
- Account and private-photo isolation enforced at database/storage boundaries;
  authorized signed URLs and deletion behavior tested.
- AI READ/ANALYZE use known-data/no-data scenarios. ACT tests cover edit, cancel,
  missing fields, unusual values, retry/duplicate confirmation and denied access.
- Progress Review agrees with a known dataset and identifies missing dimensions.
- Target users perform 5-7 tasks; report completion and SUS (proposal target >=68).
- Measure median core CRUD latency (proposal target <2s) separately from AI/video
  latency, with the tested environment and sample sizes reported.
- Fresh Android emulator acceptance, setup/user guide, demo, report and defense
  material are deliverables. Host/widget tests cannot stand in for device evidence.

## Delivery sequence to refine against the exact submission date

1. Late November: stable checkpoint, bounded two-session workflow, catalog test
   diagnosis and a verified Android test target. Resolve backend contract/apply
   evidence before authorizing backend changes.
2. December: nutrition flow in the main app, then workout templates/logging and
   deterministic performance summaries. Keep small end-to-end slices.
3. January: goal phases, metrics/private photos, basic timelapse and Progress
   Review; then AI READ/ANALYZE/ACT against those working capabilities.
4. Reserve at least the final two weeks before submission for integration,
   permissions/usability/performance evaluation, fixes, report and demo.

This is a planning envelope, not a delivery guarantee. The exact February date
and weekly availability remain scheduling inputs. Do not wait for a perfect or
huge catalog before demonstrating the cross-domain contribution, and do not
waive existing import/publication/provenance gates to accelerate it.
