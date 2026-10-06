# Planned Architecture

This document describes the system boundaries through the applied Milestone 4B
backend and local Milestone 4C curation review. The 3B core schema was manually
applied and runtime verified. Flutter now uses injected auth and onboarding
gateway interfaces with Supabase implementations; widgets never receive a
`SupabaseClient`.

## Technology

- Flutter frontend, web-first with Android implementation/testing later.
- Feature-first folders. Within a feature, separate presentation, application, domain, and data concerns only when useful.
- Riverpod for state management and dependency wiring; GoRouter for navigation.
- Repository interfaces isolate UI/application logic from local, mock, Supabase, and external data sources.
- Supabase Auth, PostgreSQL, Storage, and authenticated Edge Functions.
- Gemini API only behind an authenticated Edge Function.
- USDA FoodData Central plus a curated international and Vietnamese nutrition database.
- Provider-independent `FoodVisionService` so the AI provider can change without changing product flows.

## Boundaries

| Boundary | Owns | Must not own |
|---|---|---|
| Presentation | Widgets, view state rendering, input/accessibility | Network calls, nutrition formulas |
| Application | Use cases, orchestration, state transitions | Provider-specific DTOs, widget styling |
| Domain | Entities, value rules, deterministic calculations, repository contracts | Flutter UI, Supabase/Gemini details |
| Data | Repository implementations, DTO mapping, caching | Product decisions, widgets |
| Backend integrations | Authentication enforcement, row policies, storage, external APIs, private secrets | Client-only display state |

Dependencies point inward: presentation uses application; application uses domain contracts; data implements domain contracts. Backend adapters translate provider responses into internal contracts. Account-owned records require database row-level security and server-side authorization. Flutter receives only publishable configuration; private keys remain backend secrets.

## Current backend schema boundary

The applied `20260816000100_create_core_profiles.sql` migration defines three
account-owned public tables:

- `profiles`, keyed to `auth.users(id)`;
- `nutrition_profiles`, keyed to `profiles(id)` and containing the one current
  onboarding input profile;
- `nutrition_targets`, keyed to `nutrition_profiles(user_id)` and containing the
  one current calculated target.

Auth-user deletion cascades through the complete public dependency chain. Every
public table has owner-scoped RLS. After the applied 3C RPC migration, clients
retain owner SELECT only and all onboarding writes cross the transactional RPC;
audit timestamps remain server-controlled. A minimal auth trigger creates the
public profile without copying email or metadata. See `BACKEND_SCHEMA.md` and
`SECURITY.md` for the data contract and runtime verification evidence.

Milestone 3C initializes `supabase_flutter` only after compile-time configuration
validation. A typed Riverpod controller restores sessions, queries onboarding
completion, and drives GoRouter guards. The transactional persistence adapter maps
the existing calculator v2 draft to `complete_nutrition_onboarding`; it does not
recalculate values. The RPC migration is applied and the development signup,
OTP, persistence, and restored-session path is runtime-verified. Food schema,
account deletion/reset, production email delivery, and long-term fitness modules
remain outside this boundary.

The applied 2026-08-22 idempotency-hardening migration does not change the
client/RPC boundary. It makes identical onboarding retries database no-ops while
retaining meaningful updates for changed plan values. Its 10/10 preflight and
10/10 postflight checks passed, and transaction-based runtime verification proved
the timestamp behavior before rolling back the test changes.

## Milestone 4B food boundary (applied and verified)

Milestone 4A established the contract. The applied and verified 4B1 migration
defines its eight tables, constraints, indexes, normalization foundation, read
grants, and RLS. Applied and verified 4B2a/4B2b migrations add the narrow trusted
RPC boundary. The design keeps four trust zones distinct:

| Zone | Read boundary | Write boundary |
|---|---|---|
| Curated catalog, aliases, portions | Authenticated read-only tables and `search_foods` | Migration or controlled curator/admin process only |
| Private foods, aliases, portions | Owner SELECT RLS | Narrow authenticated RPC derives `auth.uid()`, validates and normalizes nutrition |
| Food log entries and snapshots | Owner SELECT RLS/date reads | Trusted RPC derives owner, reloads source nutrition, calculates immutable snapshot, and enforces idempotency |
| Daily totals and recent foods | Owner-scoped derived queries | No independent client-writable source-of-truth table in MVP |

Catalog foods and user foods use separate tables so public curation cannot be
confused with nullable ownership. Widgets continue to depend on domain/application
contracts rather than `SupabaseClient`. Data adapters map explicit DTO fields and
never serialize display strings or implicit enum names.

Search combines catalog rows, private foods, and recent foods derived from the
caller's logs. Canonical Unicode display text remains separate from reviewed
case/accent-normalized aliases. Production external-source calls are server-side
future work; no USDA/Open Food Facts key or endpoint belongs in Flutter.
Match strength is source-neutral: the authoritative seven tiers are defined in
`FOOD_LOGGING_SPEC.md`, and catalog/private source kind is only a late
deterministic tie-breaker. Current prefix/substring scans are accepted for the
small MVP dataset; representative runtime query plans are required before any
scale claim or trigram/full-text redesign.

The 4B1 `food_log_entries` row owns the immutable name, source/version,
portion, per-100-g, consumed-grams, and calculated nutrition snapshot. Catalog or
private-food edits cannot mutate historical daily totals. No empty meal-slot or
materialized recent-food table is planned without measured evidence.

Milestone 4C validation is a separate Dart package under `tools/food_catalog`.
Its dependency lock is intentionally disconnected from the Flutter app. JSON
Schema Draft 2020-12 validates structure; exact-decimal, PostgreSQL-normalization,
source/review, recipe-graph, database-compatibility and readiness rules remain a
deterministic semantic layer. The Git-authoritative `4d3c-reviewed-v1` manifest
contains 40 reviewed but unpublished curation items, with three below-target
coverage warnings and `releaseReady == false`. It produces no SQL and performs
no network import.

Search normalization is stored in dedicated columns maintained by an internal
trigger. The helper is `STABLE` because `unaccent` is `STABLE`; it is not used in
an expression index or falsely marked `IMMUTABLE`. 4B1 intentionally creates no
search/write RPC and no client write policy or grant. The applied 4B2a
migration supplies the reviewed search/custom-food boundary as three
authenticated security-definer functions. Search manually combines visible
catalog rows with owner-scoped private rows/recents; mutations use owner/version
checks, pre-lock normalized-text validation, and a server-only receipt ledger.
Anon/PUBLIC calls stop at the function ACL with `42501`; `28000` is the
defense-in-depth null-identity body branch. Applied 4B2b RPCs provide food-log
mutations. The Git canonical manifest and operational database catalog are
distinct: Git contains the 40 reviewed curation items, while no catalog import
or remote verification occurred in this milestone. The repository therefore
makes no newly verified claim about current Supabase catalog rows. Flutter has
no food repository, RPC adapter, state, or UI implementation yet.
