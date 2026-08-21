# Planned Architecture

This document describes the system boundaries through Milestone 3C. The 3B core
schema was manually applied and runtime verified. Flutter now uses injected auth
and onboarding gateway interfaces with Supabase implementations; widgets never
receive a `SupabaseClient`.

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
