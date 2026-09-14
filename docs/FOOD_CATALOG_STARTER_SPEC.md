# Milestone 4D1 starter food catalog specification

## Status and objective

Milestone 4D1 defines the review queue for an exactly 40-item generic starter
catalog aimed at gym users in Vietnam. It fixes the candidate names, food-type
allocation, physical basis, preparation states, source policy, and the gates
that a later curation task must pass before any item enters the versioned
manifest.

This document is a planning artifact only. **A candidate is not approved,
reviewed, published, imported, or nutritionally verified merely because it
appears here.** Every item remains provisional until 4D2 identifies and reviews
one exact eligible source record and satisfies all manifest gates.

### Non-goals

4D1 does not:

- add foods, nutrient values, aliases, portions, or evidence to the manifest;
- approve a USDA record, household serving weight, license decision, or review
  outcome;
- change the manifest schema, validator, database schema, migrations, RPCs,
  Flutter application, or tests;
- create an importer, renderer, seed, or SQL migration;
- use branded products, supplements, protein powders, restaurant foods, or
  variable composite Vietnamese dishes;
- contact Supabase, deploy, or make a production- or clinical-accuracy claim.

## Candidate allocation

The food-type category in this table is a 4D1 planning classification, not the
manifest's `coverage_group`. `USDA FDC / Foundation` and `USDA FDC / SR Legacy`
are intended dataset types for source discovery, not assertions that a suitable
record has already been selected. A Foundation record is preferred when it
matches the stated edible portion and preparation exactly; otherwise the named
SR Legacy target must be verified. All eventual records use manifest source
type `usda_fdc` and must exclude Branded and Survey/FNDDS records for this batch.

| # | Vietnamese primary name | English lookup name | Food-type category | Exact preparation/state | Basis | Intended authoritative source | Ambiguity or sourcing note |
|---:|---|---|---|---|---|---|---|
| 1 | Ức gà bỏ da, không xương, sống | Chicken breast, boneless, skinless, raw | Protein-rich animal | Raw; meat only; skin and bone excluded | Solid | USDA FDC / Foundation | Match the meat-only boneless/skinless record; do not substitute a retained-skin or enhanced product. |
| 2 | Ức gà bỏ da, không xương, nướng chín | Chicken breast, boneless, skinless, roasted | Protein-rich animal | Cooked by roasting/dry heat; meat only; skin and bone excluded | Solid | USDA FDC / SR Legacy | Must be a directly measured cooked record, not item 1 converted by yield. |
| 3 | Đùi gà bỏ da, nướng chín | Chicken thigh, skinless, roasted | Protein-rich animal | Cooked by roasting/dry heat; meat only; skin and bone excluded | Solid | USDA FDC / SR Legacy | Confirm thigh rather than whole leg and exclude skin from the edible portion. |
| 4 | Trứng gà nguyên quả, luộc chín | Whole chicken egg, hard-boiled | Protein-rich animal | Whole egg; hard-boiled; shell excluded; no added fat | Solid | USDA FDC / SR Legacy | Do not substitute raw, fried, egg-white-only, or egg-yolk-only records. |
| 5 | Thăn nội heo nạc, nướng chín | Pork tenderloin, lean only, roasted | Protein-rich animal | Tenderloin; separable lean only; cooked by roasting; no added fat | Solid | USDA FDC / SR Legacy | Match cut, lean-only trim, and cooked method; avoid generic pork loin. |
| 6 | Thịt bò thăn lưng trên nạc, nướng chín | Beef top sirloin, lean only, grilled | Protein-rich animal | Top sirloin; separable lean only; cooked by grilling/dry heat; no added fat | Solid | USDA FDC / SR Legacy | USDA grade and trim wording may prevent an exact generic match; record them if present rather than hiding them. |
| 7 | Cá hồi Đại Tây Dương nuôi, chín bằng nhiệt khô | Farmed Atlantic salmon, cooked, dry heat | Protein-rich animal | Farmed Atlantic salmon; cooked by dry heat; edible flesh | Solid | USDA FDC / SR Legacy | Species and farmed/wild status are material and must match the exact record. |
| 8 | Cá ngừ sáng màu đóng hộp trong nước, để ráo | Canned light tuna in water, drained | Protein-rich animal | Canned light tuna packed in water; drained solids; no oil pack | Solid | USDA FDC / SR Legacy | Confirm whether the record includes added salt and use only its stated drained basis. |
| 9 | Tôm hỗn hợp nhiều loài, chín bằng nhiệt ẩm | Mixed-species shrimp, cooked, moist heat | Protein-rich animal | Mixed-species shrimp; cooked by moist heat; shell removed; edible meat; no added fat | Solid | USDA FDC / SR Legacy | Use only an explicitly mixed-species generic record; do not imply a particular Vietnamese species. |
| 10 | Cá rô phi, chín bằng nhiệt khô | Tilapia, cooked, dry heat | Protein-rich animal | Tilapia; cooked by dry heat; edible fillet; no added fat | Solid | USDA FDC / SR Legacy | Match species and cooked state; do not substitute pangasius/basa or a breaded product. |
| 11 | Đậu phụ cứng làm với canxi sulfat, chưa nấu | Firm tofu prepared with calcium sulfate, unheated | Plant-protein or dairy | Firm tofu as sold; calcium-sulfate coagulant; drained edible portion; unheated | Solid | USDA FDC / Foundation | Coagulant and firmness materially affect nutrients; reject records whose preparation is not explicit. |
| 12 | Đậu nành hạt già, luộc chín, không muối | Mature soybeans, boiled, without salt | Plant-protein or dairy | Mature seeds; cooked by boiling; drained; no added salt | Solid | USDA FDC / SR Legacy | Do not substitute green soybeans/edamame or dry uncooked seed values. |
| 13 | Đậu xanh nguyên hạt, luộc chín, không muối | Mung beans, mature seeds, boiled, without salt | Plant-protein or dairy | Mature whole seeds; cooked by boiling; drained; no added salt | Solid | USDA FDC / SR Legacy | Distinguish whole mung beans from split/dehulled beans, sprouts, and mung-bean starch. |
| 14 | Sữa bò nguyên kem 3,25% béo, không hương vị | Whole cow's milk, 3.25% milkfat, unflavored | Plant-protein or dairy | Fluid whole cow's milk; 3.25% milkfat; unflavored; as sold | Liquid | USDA FDC / Foundation | Nutrition remains mass-based per 100 g; do not convert from 100 ml without an authoritative density. |
| 15 | Sữa chua Hy Lạp không béo, nguyên vị | Plain nonfat Greek yogurt | Plant-protein or dairy | Greek-style strained yogurt; nonfat; plain/unflavored; as sold | Solid | USDA FDC / Foundation | Confirm truly plain generic yogurt and avoid sweetened, flavored, or branded formulations. |
| 16 | Cơm gạo trắng hạt dài, nấu chín, không muối | White long-grain rice, cooked, without salt | Carbohydrate staple | Long-grain white rice; cooked in water; unenriched; no added salt; edible cooked grain | Solid | USDA FDC / SR Legacy | Match enriched versus unenriched status and do not use dry-rice values. |
| 17 | Cơm gạo lứt hạt dài, nấu chín, không muối | Brown long-grain rice, cooked, without salt | Carbohydrate staple | Long-grain brown rice; cooked in water; no added salt; edible cooked grain | Solid | USDA FDC / SR Legacy | Keep grain length and cooked state explicit; no dry-to-cooked derivation. |
| 18 | Yến mạch cán dẹt, khô, chưa nấu | Rolled oats, dry, uncooked | Carbohydrate staple | Plain rolled oats; dry; uncooked; unenriched; no flavoring | Solid | USDA FDC / Foundation | Match rolled oats, not instant flavored oatmeal or cooked porridge. |
| 19 | Bánh mì nguyên cám, chế biến thương mại | Whole-wheat bread, commercially prepared | Carbohydrate staple | Generic commercially prepared whole-wheat bread; ready to eat; no brand | Solid | USDA FDC / Foundation | Formulation and slice weights vary; any default slice must come from the chosen record. |
| 20 | Bún gạo, nấu chín | Rice noodles, cooked | Carbohydrate staple | Plain rice noodles; cooked in water; drained; no sauce or added fat | Solid | USDA FDC / SR Legacy | `Bún` is a Vietnamese search label for the selected generic rice-noodle form; verify thickness/form before approval. |
| 21 | Mì spaghetti, nấu chín, không muối | Spaghetti, cooked, without salt | Carbohydrate staple | Plain wheat spaghetti; cooked in water; no added salt, sauce, or fat | Solid | USDA FDC / SR Legacy | Confirm enriched status from the record and preserve it in the curator note if the primary name stays concise. |
| 22 | Khoai tây nướng nguyên vỏ, không muối | Potato, baked, flesh and skin, without salt | Carbohydrate staple | Baked; flesh and skin included; no added salt or fat; eyes/inedible waste excluded | Solid | USDA FDC / SR Legacy | Do not substitute boiled, peeled, fried, or flesh-only potato. |
| 23 | Khoai lang nướng nguyên vỏ, phần thịt, không muối | Sweet potato, baked in skin, flesh only, without salt | Carbohydrate staple | Baked in skin; edible flesh only; skin excluded after cooking; no added salt or fat | Solid | USDA FDC / SR Legacy | Flesh color/cultivar may be source-specific; record it when the selected record does. |
| 24 | Ngô ngọt vàng, luộc, để ráo, không muối | Yellow sweet corn, boiled, drained, without salt | Carbohydrate staple | Yellow sweet-corn kernels; boiled; drained; cob excluded; no added salt | Solid | USDA FDC / SR Legacy | Do not substitute field corn, canned corn, or cornmeal. |
| 25 | Hạt quinoa, nấu chín | Quinoa, cooked | Carbohydrate staple | Plain quinoa seed; cooked in water; edible cooked grain; no added fat | Solid | USDA FDC / SR Legacy | Confirm whether the exact record includes salt; the candidate assumes none added. |
| 26 | Chuối, sống, phần thịt | Banana, raw, edible portion | Fruit | Raw ripe banana; peel excluded; edible flesh only | Solid | USDA FDC / Foundation | Cultivar/ripeness varies; use a generic raw record and do not imply a local cultivar. |
| 27 | Táo còn vỏ, sống | Apple with skin, raw | Fruit | Raw apple; skin included; core, stem, and seeds excluded | Solid | USDA FDC / Foundation | Use a generic apple record only; do not imply a named cultivar. |
| 28 | Cam, sống, phần thịt | Orange, raw, edible portion | Fruit | Raw orange; peel and seeds excluded; edible sections only | Solid | USDA FDC / Foundation | Match whole edible fruit, not juice or a named cultivar unless the name is retained. |
| 29 | Xoài, sống, phần thịt | Mango, raw, edible portion | Fruit | Raw mango; skin and stone excluded; edible flesh only | Solid | USDA FDC / Foundation | Cultivar and ripeness vary; do not claim a Vietnam-specific variety from a generic record. |
| 30 | Đu đủ, sống, phần thịt | Papaya, raw, edible portion | Fruit | Raw ripe papaya; skin and seeds excluded; edible flesh only | Solid | USDA FDC / SR Legacy | Confirm ripe fruit rather than green papaya used as a vegetable. |
| 31 | Dưa hấu, sống, phần thịt | Watermelon, raw, edible portion | Fruit | Raw watermelon; rind excluded; edible flesh; seeds excluded where separable | Solid | USDA FDC / Foundation | Use a generic raw record; seeded/seedless detail must not be invented. |
| 32 | Quả bơ, sống, phần thịt | Avocado, raw, edible portion | Fruit | Raw avocado; skin and stone excluded; edible flesh only | Solid | USDA FDC / Foundation | USDA records may specify cultivar group; retain that qualifier if no generic record is suitable. |
| 33 | Bông cải xanh, luộc, để ráo, không muối | Broccoli, boiled, drained, without salt | Vegetable | Stems and florets; boiled; drained; no added salt or fat | Solid | USDA FDC / SR Legacy | Match cooked/drained edible portion and do not substitute raw broccoli. |
| 34 | Rau bina, luộc, để ráo, không muối | Spinach, boiled, drained, without salt | Vegetable | Leaves; boiled; drained; no added salt or fat | Solid | USDA FDC / SR Legacy | `Rau bina` is spinach, not water spinach/rau muống; aliases must preserve that distinction. |
| 35 | Cà rốt, sống | Carrot, raw | Vegetable | Raw carrot root; trimmed; edible portion; no peel-state claim beyond the source | Solid | USDA FDC / Foundation | Do not add a peeled/unpeeled qualifier unless the exact record supports it. |
| 36 | Dưa leo còn vỏ, sống | Cucumber with peel, raw | Vegetable | Raw cucumber; peel included; stem ends excluded | Solid | USDA FDC / SR Legacy | Confirm generic cucumber rather than pickled cucumber or a named variety. |
| 37 | Cà chua đỏ chín, sống | Red ripe tomato, raw | Vegetable | Raw red ripe tomato; stem excluded; edible flesh, skin, and seeds included | Solid | USDA FDC / Foundation | Keep red/ripe state; do not substitute green tomato or canned tomato. |
| 38 | Bắp cải xanh, luộc, để ráo, không muối | Green cabbage, boiled, drained, without salt | Vegetable | Green cabbage; boiled; drained; no added salt or fat | Solid | USDA FDC / SR Legacy | Confirm green cabbage; do not substitute red, napa, or fermented cabbage. |
| 39 | Dầu ô liu nguyên chất đặc biệt | Extra-virgin olive oil | Fat or calorie-dense basic | Extra-virgin olive oil; liquid as sold; no infused flavor | Liquid | USDA FDC / Foundation | Nutrition is per 100 g, not per 100 ml; approve only if the exact generic record retains the extra-virgin grade. |
| 40 | Bơ đậu phộng mịn, không muối | Smooth peanut butter, without salt | Fat or calorie-dense basic | Generic smooth peanut butter; no added salt; ready to eat; no brand | Solid | USDA FDC / SR Legacy | Stabilizers and added sugar vary; reject a record whose formulation is not explicit enough for the name. |

Count check:

| Food-type category | Required | Listed |
|---|---:|---:|
| Protein-rich animal | 10 | 10 |
| Plant-protein or dairy | 5 | 5 |
| Carbohydrate staple | 10 | 10 |
| Fruit | 7 | 7 |
| Vegetable | 6 | 6 |
| Fat or calorie-dense basic | 2 | 2 |
| **Total** | **40** | **40** |

## Naming and alias rules

- `display_name` uses the Vietnamese primary name in the table, in Unicode NFC,
  after the selected source record confirms every material qualifier. It must be
  trimmed, 1-160 characters, and must not contain control characters or
  non-ASCII whitespace.
- A name always carries the food identity and every material state needed to
  distinguish it. Bare names such as `gà`, `cơm`, `thịt bò`, or `cá` are not
  valid canonical names for this batch.
- The English lookup name is the proposed `en`/`translation` alias after source
  review. It is not an exact FDC description and is not automatically approved
  as an alias by this document.
- Add a Vietnamese `common` or `alternate` alias only when it is a genuinely
  used synonym for the same food and state. An alias must not broaden a specific
  record to another cut, species, cultivar, cooking method, or edible portion.
- Do not store an unaccented alias when it normalizes to the canonical name. The
  search normalizer already makes the accented canonical name discoverable by
  its unaccented form. Similarly, omit any alias that normalizes to another
  alias or canonical name in this 40-item set.
- Do not add `brand` aliases or populate the item's `brand`; this batch is
  generic. Names copied from branded records are forbidden.
- Alias locale uses `en` for English and `vi` for Vietnamese. Allowed alias
  types remain `translation`, `unaccented`, `common`, `alternate`, and `brand`,
  but only the first four could be relevant here.
- Catalog keys are stable lowercase ASCII kebab-case, at most 96 characters,
  and describe identity/state without embedding an FDC ID or mutable version.

Identity comparison must use the repository contract in this exact order:
Unicode 17 NFC, the pinned PostgreSQL 17 `unaccent.rules`, explicit `Đ`/`đ`
handling, lowercase, ASCII whitespace collapse, and trim. Punctuation is not a
general deduplication mechanism, so human review must also catch conceptually
identical names that punctuation leaves distinct.

## Raw, cooked, and edible-state rules

- Match the source record's state exactly. `raw`, `roasted`, `grilled`, `baked`,
  `boiled`, `cooked by dry heat`, `cooked by moist heat`, `drained`, `skinless`,
  and edible-part qualifiers are not interchangeable.
- Use a cooked source record for a cooked candidate. Never derive cooked values
  from a raw record, apply an assumed yield factor, or reverse-convert a cooked
  record to raw.
- Item 1 and item 2 intentionally form a raw/cooked chicken-breast pair because
  water and cooking yield materially change the per-100-g values. They require
  two exact source records and remain separate identities.
- Water absorption makes cooked grains, noodles, and legumes materially
  different from their dry forms. Only the state listed in the table is in
  scope; dry values cannot stand in for cooked values.
- Include only the stated edible portion. Bone, shell, peel, rind, pits, cores,
  seeds, skin, packing liquid, or cooking water are included or excluded exactly
  as written and as confirmed by the selected record.
- No added salt, oil, sauce, breading, marinade, or seasoning is assumed unless
  the candidate explicitly says so. A conflicting source record is ineligible
  rather than something to adjust arithmetically.
- `preparation_state` is the manifest field for the reviewed state. The table's
  solid/liquid designation is planning metadata only; every nutrient declaration,
  including milk and oil, remains mass-based per 100 g.

## Required nutrition and numeric contract

Each eventual manifest item must contain exactly the four operational nutrient
fields required by the current schema: energy as `calories_per_100g` in kcal,
and `carbohydrate_per_100g`, `protein_per_100g`, and `fat_per_100g` in grams.
The declaration basis is exactly `per_100g`; the current contract has no
per-100-ml basis.

Values must come from one exact source record and must use plain JSON decimal
notation. Exponent notation, negative zero, negative values, non-finite values,
strings, and silent rounding are forbidden. Storage bounds are 0-2000 kcal for
energy and 0-100 g for each macro. Each value may have at most four fractional
digits to fit PostgreSQL `numeric(...,4)`.

When the exact source already declares values per 100 g, preserve those raw
source values with `raw_source_values.basis = per_100g` and no serving grams.
If an otherwise eligible source declares only per serving, preserve the exact
raw values and authoritative serving grams, then convert once to 100 g using
exact-decimal arithmetic and PostgreSQL-compatible half-away-from-zero rounding
at four decimal places. Do not use intermediate rounding. No nutrient may be
filled from another record, an average, an AI estimate, or a derived raw/cooked
conversion.

The chosen FDC record may expose more than one energy calculation or nutrient
method. 4D2 must document a consistent field-selection rule and record the exact
FDC nutrient identifiers used; it must not silently choose whichever value is
most convenient. `nutrition_digest` must then match the repository's canonical
key/version/four-nutrient digest. Macro-energy plausibility is a review signal,
not permission to alter source values.

This starter catalog is for consumer food logging and does not claim medical,
diagnostic, laboratory, or clinical-diet suitability.

## Source provenance and portions

For every candidate, 4D2 must bind the item to one exact non-branded USDA FDC
Foundation or SR Legacy record. Required provenance includes:

- `source.type = usda_fdc`;
- `source.reference` in stable `fdc:<positive integer>` form;
- the exact `dataset_type` (`foundation` or `sr_legacy`), source version,
  publication date, UTC retrieval date, USDA attribution, public-domain license
  classification/note, and role-based license-review decision;
- an evidence locator of at most 240 characters plus the SHA-256 digest of the
  reviewed evidence artifact;
- a curator note connecting the FDC description to the Vietnamese name,
  preparation state, edible portion, and any retained source qualifiers;
- item version, review state/timestamps, and the canonical nutrition digest.

Blogs, calorie-tracking apps, search snippets, AI-generated estimates,
unsourced averages, Survey/FNDDS records, Branded records, and values copied
from NIN/FAO without approved reuse permission are ineligible. Values from
multiple FDC records may not be combined under one item.

Direct grams must always remain usable. Add a household portion only when its
gram weight is stated or defensibly inherited from reviewed source evidence.
Never invent a bowl, piece, slice, cup, tablespoon, teaspoon, egg, or other
serving weight. Portion grams use plain decimals within 0.0001-5000 g and at
most four fractional digits. An explicit portion source requires both reference
and version; an inherited portion must set neither. Estimated portions require
a rationale. Exactly one active default is required when
`default_portion_applicable` is true, and none is allowed when false.

## Duplicate and normalization checks

Before any review-state promotion, 4D2 must:

1. Confirm exactly 40 item objects and the 10/5/10/7/6/2 planning allocation.
2. Confirm 40 unique stable catalog keys.
3. Normalize every canonical name and proposed alias with the pinned repository
   normalizer and require uniqueness across all canonical names and aliases.
4. Apply the stricter 4D1 rule that an alias may not equal its own canonical
   name after normalization, even though the current validator does not reject
   that same-item case.
5. Compare exact source IDs so the same FDC record is not presented twice under
   different names or categories.
6. Perform a human semantic duplicate review after normalization, including
   punctuation, word order, common Vietnamese synonyms, English translations,
   cut/species/cultivar qualifiers, raw/cooked state, and edible portion.
7. Reject normalized-empty identities, control characters, non-ASCII whitespace,
   over-length raw/normalized text, and any remaining unproven Unicode identity.
8. Run the production validator without `--allow-test-fixtures`; no test marker
   or sensitive data may enter the production manifest or evidence reference.

For this candidate table, the Vietnamese names and English lookup names are
intentionally distinct after the repository normalization rules, and no two
proposed identities normalize to the same value. This must be rerun against the
final manifest text because source review may change qualifiers or aliases.

## 4D2 acceptance criteria

Milestone 4D2 may populate the manifest only when all of the following are true:

- The schema/documentation decisions listed below are resolved or explicitly
  dispositioned without silently changing semantics.
- The manifest contains exactly the 40 approved candidates (or a separately
  reviewed replacement preserving the exact category allocation) and remains
  the authoritative curation/audit record.
- Every item has one eligible exact FDC ID, Foundation/SR Legacy dataset type,
  complete source/version/date/license/evidence fields, and no mixed-source
  nutrient values.
- Every Vietnamese primary name, English translation alias, optional Vietnamese
  alias, preparation state, and edible portion has item-level human review.
- Every item has the required four per-100-g values, raw-source evidence,
  database-compatible exact decimals, a valid nutrition digest, and no
  raw/cooked derivation.
- Direct grams work for every item. Any published default portion has an
  authoritative gram weight and complete/inherited provenance; no household
  weight is invented.
- Normalized identity checks and the semantic duplicate review pass for the
  entire manifest, including canonical-versus-own-alias redundancy.
- Catalog status and every item lifecycle are internally consistent. Appearance
  in this document is not accepted as review evidence or a lifecycle promotion.
- The isolated catalog tool reports `STRUCTURE VALID`; promotion to an approved
  or import-ready release additionally requires `RELEASE READY` with no
  unwaived release-blocking finding. Only the already-defined macro-energy
  plausibility warning may be waived, with its complete audited waiver.
- Deterministic search fixtures cover Vietnamese accents, unaccented input,
  English aliases, state-qualified names, collisions, ranking, and pagination
  without using production records as test fixtures.
- `git diff --check`, catalog validator tests, the production-manifest validator,
  and the repository's proportionate validation suite pass. Any later renderer,
  seed, migration, Supabase apply, or Flutter integration remains a separate
  reviewed scope.

## Schema and documentation contradictions or gaps

None blocks committing this planning-only specification, but the first six must
be resolved or explicitly dispositioned before 4D2 can claim the catalog is
faithfully represented and release-ready.

1. **Milestone label:** `PLAN.md`, `STATUS.md`, and the acceptance criteria place
   catalog curation/import under 4C and reserve 4D for Flutter manual logging.
   This task calls the starter-catalog planning slice 4D1. This document uses the
   requested label without reclassifying the roadmap.
2. **Food-type category is not representable:** the requested 10/5/10/7/6/2
   categories are not a manifest or database field. Manifest
   `coverage_group` is instead limited to `vietnamese`, `western`, and
   `fitness_basic`, while `FOOD_DATA_STRATEGY.md` says the manifest retains
   category. Do not overload `coverage_group`; decide whether food type remains
   external planning metadata or needs a future reviewed schema change.
3. **Starter scope versus coverage targets:** the foundation manifest's soft
   targets describe an approximately 100-item 40/30/30 coverage catalog, whereas
   this task defines exactly 40 Vietnamese-primary starter candidates by food
   type. 4D2 needs an explicit `coverage_group` assignment policy and must not
   equate Vietnamese naming with the `vietnamese` coverage group automatically.
4. **Physical basis is not representable:** neither the manifest nor 4B1 stores
   solid/liquid classification. All nutrition is per 100 g, including liquids;
   there is no per-100-ml declaration or density field. The table therefore
   retains solid/liquid only as planning metadata.
5. **Source publication-date nullability conflicts:**
   `FOOD_DATA_STRATEGY.md` and the 4B1 database allow a USDA publication date to
   be absent where none is suitable, but the manifest schema and validator
   require `source.publication_date` for every item. 4D2 cannot invent a date;
   an exact record without a defensible publication date requires a contract
   decision before inclusion.
6. **Default-portion policy conflicts:** `FOOD_DATA_STRATEGY.md` says every
   published record needs a useful default portion, while the manifest and
   validator permit `default_portion_applicable = false`, and other docs qualify
   the requirement with “where appropriate.” The no-invented-weight rule takes
   priority for these candidates; resolve whether a source-less item stays
   unpublished, uses direct grams with no default, or uses a reviewed 100-g
   reference portion.
7. **Own-name alias redundancy is not rejected:** the validator rejects duplicate
   aliases within an item and identity collisions across items, but it permits
   an alias that normalizes to its own canonical display name. The stricter
   manual check in this specification closes the gap for 4D2 without changing
   validator code here.
8. **Preparation is free text:** `preparation_state` can faithfully carry the
   states above, but it has no controlled vocabulary or separate edible-portion
   fields. Review consistency is therefore procedural rather than schema-
   enforced.
9. **FDC nutrient identity is evidence-only:** the schema stores item-level FDC
   provenance and the four final values but no per-nutrient FDC identifiers or
   derivation-method fields. 4D2 must preserve those details in the reviewed
   evidence/curator record and define the energy-field selection rule before
   transcription.

Again, this candidate list grants no approval or import authority. No food is
approved or imported until the later item-level source, license, nutrition,
identity, portion, and human-review gates all pass.
