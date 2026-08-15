# Planned Architecture

This is a plan, not an instruction to create code layers or install packages in Milestone 0.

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
