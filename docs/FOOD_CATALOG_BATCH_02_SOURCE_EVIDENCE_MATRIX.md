# Batch 02 source-evidence decision matrix (research only)

The ten c51-c60 bilingual identities and preparation/edible boundaries are
owner-accepted **as candidates only** at `2026-10-26T17:10:02Z`; no source is
selected or reviewed. The read-only
[`batch_02_source_screen_report.json`](../tools/food_catalog/research/batch_02_source_screen_report.json)
was regenerated from the accepted candidate ledger, the research plan and
both locally pinned USDA ZIPs. The [USDA download page](https://fdc.nal.usda.gov/download-datasets/)
links the exact Foundation 04/2026 and SR Legacy 04/2018 JSON archive URLs.
The tool checked each URL against its pinned filename, byte size, SHA-256,
single ZIP member, full extraction/CRC, FDC ID, exact description, data type,
food class and nutrient/food-nutrient row identifiers. Foundation had **0
requested records** and the SR archive yielded **22/22** requested records:
two conditional generic leads and 20 excluded comparators. The report has no
nutrient amounts, source-v2 proposal or accepted source review.

An additional read-only description search across **all records in both pinned
archives** found no `margherita`, `bolognese`, `baguette`, `quiche`, `grilled
cheese`, `toasted cheese` or `chocolate brownie` description; `brussels`
matched sprouts, not waffles. This is a bounded search of these two releases,
not a claim about every FDC data type or recipe. It prompted two added SR
comparators: FDC 169851 (chain lasagna) and 172783 (commercial egg-custard
pie). All 22 screened SR records contain nutrient IDs **1003, 1004, 1005 and
1008** with distinct archived row IDs; the exact row IDs and pointers are in
the JSON report. Presence is **not** amount, identity or source approval.

`V` = directly verified from the owner ledger, pinned archive or cited recipe
example; `E` = estimate/reference from another basis, not transferable; `M` =
missing for the proposed route. `R` below means a governed NOURA recipe ID and
version, exact ingredient records and gram inputs, locked preparation,
measured finished edible yield for that formula, evidence digest/license and
independent review. A published serving count, slice weight, target weight,
batter weight or another formula's yield satisfies **none** of the measured
yield requirement.

| ID | Lead; competing pinned records | V / E / M | Source-backed qualifier; unproven qualifier | Pending-v2 status and blocker | Owner decision now |
| --- | --- | --- | --- | --- | --- |
| c51 | Governed Margherita recipe; FDC 170317 frozen cheese pizza and 173292 chain cheese pizza excluded. | V: recipe example has tomato, mozzarella, basil; comparators have four IDs/row IDs. E: restaurant ingredient-input study, not cooked yield. M: R. | Neither archived cheese-pizza description proves basil, Margherita or the accepted crust/topping boundary. | No honest recipe source entry yet: governed ID/version, pins, inputs, preparation, yield, digest/license/review missing. | None for identity; later review the exact recipe/source. |
| c52 | Governed generic Bolognese lasagne with plain sheets; FDC 169850 restaurant meat, 169851 chain classico and 172114 frozen meat-sauce lasagne excluded. | V: cited recipe example has ragù, plain sheets and béchamel; comparators have four IDs/row IDs. E: four servings, not mass. M: R. | No archive description proves Bolognese composition or plain-sheet boundary; no green spinach pasta is assumed. | No honest recipe source entry: governed ID/version, exact sheets/meat/dairy pins, inputs, preparation, yield, digest/license/review missing. | None for identity; later review the exact formula. |
| c53 | Governed unfilled plain baguette; FDC 172675 French/Vienna, 174091 whole-wheat and 174911 toasted bread excluded. | V: baguette recipe example and comparator row IDs. E: three loaves; another formula's 450 g target is nontransferable. M: R. | Archived French/Vienna wording does not prove baguette, plain flour state or unfilled baked identity. | No honest recipe source entry: governed ID/version, flour/yeast/salt pins, inputs, preparation, measured yield, digest/license/review missing. | None; changing to broader French/Vienna bread would require new identity approval. |
| c54 | Governed Quiche Lorraine recipe; FDC 172783 commercial egg-custard pie excluded. | V: cited recipe example has shortcrust, egg, cream and smoked bacon; comparator has four IDs/row IDs. E: baking time is not yield. M: R. | Commercial egg-custard pie does not prove savory quiche, bacon, cream or pastry boundary; no cheese assumed. | No honest recipe source entry: governed ID/version, crust/bacon/egg/cream pins, inputs, preparation, yield, digest/license/review missing. | None for identity; later review recipe and source. |
| c55 | **Governed pastry recipe required**; FDC 175012 recipe apple pie and 173239/175011 commercial flour variants excluded. | V: recipe examples demonstrate edible pastry; all three SR records have four IDs/row IDs. E: 155 g reference slice is not yield or portion. M: R. | FDC 175012 says apple pie prepared from recipe, **not** pastry material or upper-crust geometry; top geometry remains unspecified. | No honest recipe source entry: governed ID/version, pastry/apple pins, inputs, preparation, measured baked mass, digest/license/review missing. | Pastry route already decided; no new identity choice. |
| c56 | Conditional generic lead **FDC 175047**, `Pancakes, buttermilk, prepared from recipe`; 175009 plain recipe and 167926/172771 frozen variants excluded. | V: exact buttermilk/recipe words; IDs 1003/1004/1005/1008 bind rows 1909726/1909693/1909694/1909695. E: archived 38/77 g reference pancakes are not approved portions. M: independent source review of unresolved scope. | Record supports buttermilk and prepared-from-recipe, **not** topping/filling presence, exact batter, cooking fat or full edible boundary. | An isolated pending representation was CLI-valid in the prior amendment proof. No production entry: full ten-candidate ledger needs all ten bindings; uncertainty must remain explicit. | No identity change. Later owner/source reviewer must decide whether the documented uncertainty is acceptable. |
| c57 | Governed Brussels-style waffle recipe; FDC 175039 plain recipe and 175038 frozen plain waffle excluded. | V: cited Brussels recipe example; comparator row IDs. E: twelve-waffle count, not mass. M: R and flour discrepancy resolution. | Plain/frozen archived descriptions do not prove Brussels subtype or topping exclusion. Recipe ingredient list and method disagree on flour. | No honest recipe source entry: governed ID/version, flour choice and all exact pins, inputs, preparation, yield, digest/license/review missing. | None for identity; resolve flour in recipe governance, then review source. |
| c58 | Conditional generic lead **FDC 169064**, `Pretzels, soft`; 174790 explicitly `unsalted` and hard-pretzel variants excluded. | V: `soft`; IDs 1003/1004/1005/1008 bind rows 1410516/1410482/1410472/1410473. E: 62/115/143 g reference sizes are not approved portions. M: salt/wash/edible-scope disposition and source review. | Surface salt, dough salt, alkali wash and dip exclusion are **not** asserted. Sodium comparison with 174790 cannot establish surface salt; never combine the records. | Generic research lead only; no production entry under ten-binding closure. A pending entry would have to retain `acceptable_unspecified` and explicit risks, not claim exact salt/wash. | No identity change; later source review must decide whether uncertainty is acceptable. |
| c59 | Governed grilled-cheese recipe; no grilled/toasted-cheese description in either pinned archive. | V: USDA standardized toasted-cheese formula/method; no archive row-ID binding for this identity. E: its approximate finished yield is for that different formula, not a NOURA measurement. M: R. | No archive record proves the accepted bread/cheese/cooking-fat boundary; whole-wheat manifest bread is not the cited enriched bread. | No honest recipe source entry: governed ID/version, exact bread/cheese/fat pins, inputs, preparation, measured yield, digest/license/review missing. | None for identity; later review a pinned formula. |
| c60 | Governed chocolate brownie recipe; FDC 174949 generic recipe brownie and 172713 commercial brownie excluded. | V: cited cocoa/chocolate recipe example; comparators have four IDs/row IDs. E: piece count and USDA batter weight are not baked yield. M: R. | Archived brownie descriptions do not prove chocolate form, no nuts/frosting, exact formulation or optional espresso disposition. | No honest recipe source entry: governed ID/version, ingredient pins, inputs, preparation, measured baked mass, digest/license/review missing. | None for identity; later review exact formula. |

The v2 schema allows an array of one or more source entries, but the
production validator requires one binding for **every candidate supplied**.
Against the committed ten-candidate batch, a c56-only pending document has
nine `binding.source_missing` errors. Using a temporary one-candidate
projection proves representation, not a complete production batch. Thus
**zero complete c51-c60 production source-v2 proposals** exist. Two generic
leads are defensible **for continued research only**; eight governed-recipe
routes remain blocked. No new owner identity decision is needed now. A later
proposal and independent source review must not be confused with identity
acceptance, nutrient curation, portion, manifest population or release.
