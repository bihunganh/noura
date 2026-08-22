# AI Meal Analysis Strategy

## Approved hybrid pipeline

1. The user uploads or captures a meal image.
2. Flutter sends it to a secure backend.
3. The backend verifies authentication and quota.
4. Gemini identifies visible foods and returns schema-validated structured JSON.
5. The backend normalizes names and aliases.
6. It matches items against verified nutrition records.
7. Calories and macros are calculated deterministically from record values and editable serving weights.
8. The user reviews and edits every item and serving.
9. Only explicitly confirmed values enter the diary.
10. Corrections are stored for evaluation and future improvement.

Do not train a model from scratch for the MVP. Never call Gemini from Flutter or expose its key in web/Android builds. Gemini calorie guesses are not verified facts or the sole nutrition source. Mark hidden oil, sugar, sauces, ingredients, ambiguous matches, and portion assumptions as uncertain. Manual entry must remain available on any AI failure. Make no medical claims.

## Food-data scope

These are later AI-matching scale targets, not the Milestone 4 curated MVP.
Milestone 4 begins with approximately 100 reviewed records under
`FOOD_DATA_STRATEGY.md`; expansion requires the same provenance/licensing gates.

- 300-500 common international ingredients.
- 100-150 familiar international dishes.
- 100-150 Vietnamese dishes.
- User-created foods and recipes.

## Evaluation stages

| Stage | Images | Purpose |
|---|---:|---|
| Smoke set | 5-10 | Validate schema and end-to-end execution. |
| Development set | 20-30 | Iterate prompting, normalization, and matching. |
| Regression set | 40-50 | Prevent known behavior from degrading. |
| Final benchmark | 100 | Report final detection, match, portion, and correction metrics. |

The final benchmark contains 30 Vietnamese meals, 30 international/Western meals, 20 simple meals, and 20 difficult/mixed meals. Keep categories mutually assigned for a total of 100. Version labels, consent, expected items, and evaluator corrections.

Cache by `imageHash + provider + modelVersion + promptVersion`; authorize access even on cache hits. Protect the free tier with a daily per-user scan limit, bounded retries, explicit HTTP 429 handling, stored usage metadata, and manual-entry fallback. Never enable paid billing automatically. Configure the provider model ID server-side and never permanently hardcode a preview model name.
