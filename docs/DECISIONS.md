# Decision Log

| Decision | Rationale / consequence |
|---|---|
| Flutter Web first; Android final | Fast iteration now; Android verification remains mandatory. |
| Pin Flutter 3.44.2 and Dart 3.12.2 until reviewed | Avoid unplanned toolchain drift. |
| Dark blue visual direction | Matches the approved premium, youthful identity. |
| International database with stronger Vietnamese coverage | Vietnamese coverage differentiates but does not restrict scope. |
| Supabase backend | Planned Auth, PostgreSQL, Storage, and Edge Functions. |
| Gemini through authenticated Edge Functions | No direct client call or exposed private key. |
| Hybrid AI plus verified nutrition data | AI recognizes food; verified records and deterministic math provide nutrition. |
| User confirmation is required for AI output | Estimates are editable before diary persistence. |
| Manual logging is always available | AI outages or quota limits cannot block logging. |
| No model training from scratch for MVP | Evaluation and integration are feasible for one developer. |
| Final Android application ID is TBD | Flutter's temporary default is retained; change it before release without inventing domain ownership. |
| Android device strategy is TBD | Choose physical or cloud device before Milestone 10. |
| Paid Gemini billing needs explicit approval | Never enable billing automatically. |

Private service keys, including Gemini, USDA private credentials if applicable, and Supabase server secrets, belong in managed backend secrets—not Flutter source, assets, `.env.example`, or builds.
