# Batch 02 archive screen: research only

The accepted c51-c60 **candidate identities** were screened against the two
locally pinned USDA ZIPs. The reproducible inputs are
`tools/food_catalog/research/batch_02_source_screen_plan.json`, the accepted
batch-01 source ledger (archive pins), and explicit local archive paths. The
read-only tool is `tools/food_catalog/bin/screen_expansion_sources.dart`; its
structured output and exception register are committed as
`tools/food_catalog/research/batch_02_source_screen_report.json`. The report
contains no nutrient amounts, source-v2 selection, recipe calculation or
approval. The source review remains **not started** for all ten candidates.

The Foundation ZIP was 469,303 bytes with SHA-256
`186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a`;
the SR Legacy ZIP was 13,456,312 bytes with SHA-256
`0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef`.
Both had one expected JSON member and passed full ZIP extraction. The screen
found all **20/20** requested SR records (2 conditional generic leads, 18
excluded alternatives). No Foundation record was requested as an exact lead.
Each archived record's exact description, `FinalFood` / `SR Legacy` class,
publication date, JSON pointer, nutrient IDs and food-nutrient row IDs are
in the JSON report. The candidate preparation and edible basis appear in
separate fields: they are **requirements, not archive-proven qualifiers**.
[USDA's data dictionary](https://fdc.nal.usda.gov/portal-data/external/dataDictionary)
defines food-nutrient rows on a per-100-g source-food basis. That basis and row
identifiers do not approve a nutrient quantity, serving, cooked recipe yield
or the candidate's full edible boundary.
For the two generic leads, `description_qualifiers` records only literal
phrases checked against the archived description: buttermilk and prepared from
recipe for c56; soft for c58. It does not assert toppings, surface salt,
alkali wash or a complete edible-material boundary.

| Candidate | Research route and strongest archived result | Unresolved evidence / exclusion |
| --- | --- | --- |
| c51 | Governed Margherita pizza recipe; cheese-pizza FDC 170317 and 173292 are comparators. | Neither record binds basil/Margherita; exact ingredient pins and measured cooked mass missing. |
| c52 | Governed generic Bolognese lasagne with plain sheets; FDC 169850 and 172114 are comparators. | Restaurant/frozen lasagne does not bind Bolognese; no green spinach sheets assumed. Pins and measured mass missing. |
| c53 | Governed unfilled baguette; FDC 172675, 174091 and 174911 are broader or different-state comparators. | French/Vienna, whole-wheat and toasted descriptions cannot stand for a plain baguette. Another formula's 450 g target and a loaf count are not measured yield. |
| c54 | Governed Quiche Lorraine recipe. | No exact archived comparator; pastry, bacon, raw egg and cream pins and cooked mass missing. No cheese assumed. |
| c55 | **Governed pastry recipe required**; FDC 175012, 173239 and 175011 are comparators only. | Their descriptions do not prove pastry or upper-crust geometry. Pastry ingredient pins and measured mass missing; geometry remains unspecified. |
| c56 | Conditional generic lead **FDC 175047**, `Pancakes, buttermilk, prepared from recipe`. | Supports buttermilk and prepared-from-recipe, not topping absence, exact formula or cooking fat. Plain/frozen pancake alternatives do not replace it. |
| c57 | Governed Brussels-style waffle recipe; FDC 175039 and 175038 are plain/frozen comparators. | Flour wording differs in the recipe's list and method; pins and measured mass missing. A waffle count is not yield. |
| c58 | Conditional generic lead **FDC 169064**, `Pretzels, soft`. | Surface salt and alkali wash are unspecified. Sodium IDs/amounts cannot establish salt treatment; FDC 174790 explicitly says unsalted and is excluded. |
| c59 | Governed plain toasted-cheese sandwich recipe. | No exact archived comparator; enriched bread/cheese pins and measured batch yield missing. USDA's approximate yield for its own formula is a research estimate only. |
| c60 | Governed chocolate brownie recipe; FDC 174949 and 172713 are generic/commercial comparators. | Neither binds the chosen recipe; no nuts/frosting assumed. Ingredient pins and measured baked yield missing; batter weight/piece count is not yield. |

## Contract finding at the screening checkpoint

The closed `source_selection.v2.schema.json` requires a complete `selected`
source in every entry even when `source_review` is pending. The validator's
candidate binding additionally searches `independent_review.rationale` for
`Prospective key starter-v1-cNN;` (validator around line 631). None of the ten
accepted batch-02 candidate rationales contains that phrase; candidate IDs
are structured, and source v2 has a structured `proposed_key` binding.
Inserting a phrase into
an accepted owner review would change reviewed evidence and use free text as
a contract bypass. At this screening checkpoint, **0/10 candidates could
produce a valid, honest source-v2 proposal**, including the two promising
generic leads.

Source v2 **can** represent a pending `noura_recipe` research entry; the
existing contract tests prove that path. It still requires a `selected`
governed recipe ID/version, evidence URI and SHA-256, and a real
`internal_recipe_approved` license review. The eight routes currently have
external recipe examples, **not** versioned NOURA recipe evidence with those
bindings. They also lack complete accepted ingredient pins and measured
finished edible yields, so none can progress to an accepted recipe source.
Inventing a recipe ID, hash or license decision to fill a pending entry would
misstate the evidence.

The subsequent [structured-key amendment](FOOD_CATALOG_SOURCE_V2_BINDING_AMENDMENT.md)
resolves this validator gap without changing the accepted ledgers or schema.
The screen's recommendation was to validate candidate/source binding
from structured `candidate_id` and `proposed_key`, with regression tests for
wrong-batch/duplicate bindings. Preserve the pending recipe representation,
the accepted-source gate and the closed schema. This screen makes
no owner decision about a source, ingredient
pin, cooked yield, nutrient quantity, portion or manifest item.
