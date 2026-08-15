# Project-wide Acceptance Criteria

- The app compiles for Flutter Web with no critical analyzer issues and all tests passing.
- Main flows are usable, not merely visually similar to references.
- Nutritional calculations are deterministic and covered by unit tests.
- AI failure, invalid output, quota exhaustion, or camera unavailability never prevents manual logging.
- Authentication and database policies isolate every user's private data.
- No secret is present in Flutter code, assets, logs, repository history, or web/Android builds.
- Empty, loading, validation, and recoverable error states exist for data-driven screens.
- UI follows approved tokens and implements keyboard access, semantics, focus visibility, touch targets, and contrast basics.
- Android build and device verification are required before final submission.
- A screen is not complete based only on visual similarity; behavior, data, validation, accessibility, responsiveness, tests, and failure handling must also pass.
