# Coverage expansion v1 research contracts

This directory contains schema contracts only for the owner-approved
`coverage-expansion-v1` research plan. It contains no candidate ledger, source
selection, nutrient value, alias, portion, recipe instance, manufacturer
product, or manifest item.

The current 40 manifest assignments are grandfathered. Future allocations are
fixed as follows:

- `c41`-`c47`: `batch_01`, `fitness_basic`;
- `c48`-`c50`: `batch_01`, `western`;
- `c51`-`c60`: `batch_02`, `western`;
- `c61`-`c70`: `batch_03`, `western`;
- `c71`-`c80`: `batch_04`, `vietnamese`;
- `c81`-`c90`: `batch_05`, `vietnamese`;
- `c91`-`c100`: `batch_06`, `vietnamese`.

Allocated identifiers are never reused. Replacements begin at the next unused
identifier, no earlier than `c101`, and explicitly identify the superseded
allocation.

The schemas are:

- `candidate_spec.v1.schema.json`: identity, allocation, coverage,
  dependencies, collision review, and independent-review contract;
- `source_selection.v1.schema.json`: discriminated eligible-source evidence;
- `recipe_evidence.v1.schema.json`: versioned no-retention recipe evidence; and
- `manufacturer_label_evidence.v1.schema.json`: exact formulation and label
  conversion evidence.

Foundation April 2026 and SR Legacy April 2018 retain their existing pinned
archive contracts. Survey/FNDDS requires a separate approval recorded inside
its evidence. USDA Branded must retain exact brand/product identity. NOURA
recipes and manufacturer labels reference their dedicated evidence contracts.
An English USDA description alone cannot support Vietnamese or Western coverage.

These contracts do not authorize downloads, live APIs, Open Food Facts, NIN,
FAO, supplements, whey, SQL, import/rendering, Supabase, or Flutter work.

Use the read-only tool documented in `tools/food_catalog/README.md` with every
document and schema path supplied explicitly. JSON Schema alone checks one
document's structure. The reusable validator additionally checks bindings,
Survey approval bytes, and exact-decimal manufacturer conversion. Neither
check replaces independent archive, identity, licensing, or source review.
