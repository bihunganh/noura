# Planned Architecture

This document describes the planned system boundaries. Milestone 3B adds a
canonical Supabase migration design, but no database is linked or modified and
Flutter still has no Supabase data adapter.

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

The unapplied `20260816000100_create_core_profiles.sql` migration designs three
account-owned public tables:

- `profiles`, keyed to `auth.users(id)`;
- `nutrition_profiles`, keyed to `profiles(id)` and containing the one current
  onboarding input profile;
- `nutrition_targets`, keyed to `nutrition_profiles(user_id)` and containing the
  one current calculated target.

Auth-user deletion cascades through the complete public dependency chain. Every
public table has owner-scoped RLS and column-level least-privilege write grants;
audit timestamps remain server-controlled and clients have no direct nutrition
DELETE access. A minimal auth trigger creates the public profile without copying
email or metadata. See `BACKEND_SCHEMA.md` and `SECURITY.md` for the data
contract and the manual two-user verification plan.

This boundary does not include a repository implementation, Supabase package,
runtime configuration, remote migration, food schema, account deletion flow, or
transactional onboarding RPC. Those require later reviewed increments.
