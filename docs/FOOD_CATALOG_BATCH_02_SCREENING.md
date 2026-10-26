# Batch 02 source screening and evidence matrix

Research checkpoint: 2026-10-26 (Asia/Saigon). The project owner authorized **Western
research progression for c51–c60** and directed generic Bolognese lasagne
(no assumed spinach pasta), unfilled plain baguette, Brussels-style waffle,
and chocolate brownie (no assumed nuts or frosting). This is not approval of
the Vietnamese names, final preparation boundaries, any source-v2 record,
nutrient value, serving, candidate acceptance, or manifest entry. The
[candidate ledger](../data/food_catalog/research/expansion_v1/candidate_spec.batch_02.json)
therefore remains pending and byte-unchanged. The
[source-v2 contract](FOOD_CATALOG_EXPANSION_SPEC.md) still requires accepted
candidate binding and separate independent source review; this document is a
screening record, not a source-selection ledger.

## Pinned archive screen: c55, c56, c58

Screened against the locally verified SR Legacy April 2018 ZIP, SHA-256
`0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef`.
The three lead records have `dataType=SR Legacy`, `foodClass=FinalFood`
and FDC publication date `4/1/2019`. Archive release and FDC publication date are
distinct. Record pointers, mandatory nutrient-row IDs, and other archive
identity details are in the [source lead register](FOOD_CATALOG_BATCH_02_SOURCE_RESEARCH.md).
[USDA defines](https://fdc.nal.usda.gov/portal-data/external/dataDictionary)
food-nutrient amounts per 100 g of food. Here the four required row IDs
(1003, 1004, 1005, 1008) were checked for presence, never accepted as values.

| Item | Lead and exact archived description | Competing records | Preparation / edible-basis screen | Research verdict |
| --- | --- | --- | --- | --- |
| c55 | FDC **175012**, NDB 18302, `/SRLegacyFoods/7500`, “Pie, apple, prepared from recipe”; required four rows present | FDC 173239 (NDB 18443), commercially prepared, unenriched flour; FDC 175011 (NDB 18301), commercially prepared, enriched flour. Those make additional formulation claims. | “Pie, apple, prepared from recipe” supports a prepared apple-pie identity, but **no archived description states pastry, single/double/lattice top crust, peeled apples, absence of garnish, or exact formula**. Its 155 g eighth-of-nine-inch-pie `foodPortion` is a reference portion, not evidence of crust geometry or a NOURA serving. | **Not an exact pastry-bound source.** Retain as a conditional generic direct lead only with explicitly unresolved pastry/material risk under `acceptable_unspecified`; prefer a separately governed recipe if pastry must be proven. No direct selection or nutrient approval. |
| c56 | FDC **175047**, NDB 18390, `/SRLegacyFoods/7535`, “Pancakes, buttermilk, prepared from recipe”; required four rows present | FDC 175009 is plain recipe pancake without buttermilk; FDC 167926 and 172771 are frozen ready-to-heat variants. | Buttermilk and prepared-from-recipe are description-grounded; no formula, cooking-fat, syrup or topping exclusion is stated. Archived portion examples are 38 g for a four-inch pancake and 77 g for a six-inch pancake, not approved servings or batch yield. | **Viable conditional direct lead** for later source-v2 evidence. Use literal support for buttermilk and recipe preparation, and `acceptable_unspecified` for toppings/formula/edible details not in the description. Candidate and source review remain pending. |
| c58 | FDC **169064**, NDB 43109, `/SRLegacyFoods/1552`, “Pretzels, soft”; required four rows present | FDC **174790**, NDB 25024, `/SRLegacyFoods/7278`, “Pretzels, soft, unsalted,” explicitly changes salt identity; hard pretzel records change texture. | “Soft” is supported. Surface salt, dough salt, alkaline wash, baking details, dip exclusion and exact edible form are **not** asserted in the generic description. The small/medium/large `foodPortion` weights (62/115/143 g) do not identify salt treatment or create portions. | **Viable conditional generic lead** only while salt state remains unspecified. A later v2 entry must preserve unresolved salt/preparation risks under `acceptable_unspecified`. Do not substitute the unsalted record or claim surface salt from sodium. |

### c55 representative pastry boundary

The safest *provisional* boundary is a **baked apple-filled pastry pie including
its edible pastry, with upper-crust geometry unspecified and no separately
added serving garnish**. This does not require a lattice, double crust, one
crust, crumble, or a named flour. It is consistent with the proposed food
identity without silently binding a crust pattern. The pinned SR archive has
only the three apple-pie records listed above; none explicitly supports even
the pastry assertion for `exact_match`. The 155 g versus 125 g archive slice
weights (recipe versus commercial records) do not prove different crusts.

As independent *recipe examples*, [King Arthur's apple-pie workbook](https://shop.kingarthurbaking.com/content/class-pdfs/EasyAsPie_BEC_050224.pdf)
and [Utah State University Extension's double-crust apple pie](https://extension.usu.edu/wasatch/files/TheBookonPie.pdf)
use upper and lower pastry. Their recipes cannot retroactively define FDC
175012. If owner review eventually requires proven pastry rather than an
unresolved source-material risk, the direct record must fail that gate and a
versioned recipe with exact ingredients and measured finished mass is needed.
The owner still has to approve the final representative pastry boundary.

### c58 surface salt and sodium comparability

In the *archived, unapproved nutrient evidence*, sodium nutrient 1093 is
**203 mg/100 g** for generic soft pretzel FDC 169064 (row 1410456) and
**252 mg/100 g** for “soft, unsalted” FDC 174790 (row 1888194). The latter
is 49 mg/100 g, about 24% **higher**. Both row derivations are label-claim
back-calculations, not a controlled salted-versus-unsalted experiment.
Consequently the comparison **does not tell us whether FDC 169064 has
surface salt**, and “unsalted” does not mean zero sodium. The
[King Arthur pretzel method](https://shop.kingarthurbaking.com/content/class-pdfs/Pretzels_June2024.pdf)
illustrates why: dough salt and a baking-soda bath coexist with optional
surface salt. It does not identify the FDC formulations. These sodium
numbers are a comparability warning only, **not approved nutrient amounts**.
If salt state becomes a required catalog qualifier, a product/recipe source
with explicit salt treatment is needed.

## Seven recipe routes: ingredient pins and yield

The [recipe contract](../data/food_catalog/research/expansion_v1/recipe_evidence.v1.schema.json)
requires each actual ingredient to have an accepted `catalog_key`,
`item_version`, `nutrition_digest` and grams, and a positive **measured
final edible yield** for that formula. The 40-item curation manifest supplies
no complete ingredient set for any of these seven mixed dishes. The
following existing items are **conditional research pin candidates only**,
not recipe dependencies or approved substitutions:

| Existing manifest pin | Source-bound material | Possible use and boundary |
| --- | --- | --- |
| `starter-v1-c14`, version 1, digest `0ec0bceef36a69d7a59fc698a43bb04d7ddd224bc7a78c6028ddd077cefc1735` | Fortified whole milk, 3.25% fat | Possible c52 béchamel or c57 batter only if that exact milk is chosen for the representative formula; the cited recipes simply say milk. |
| `starter-v1-c35`, version 1, digest `844cef1509b2476d228756a3c2236d9b9bd5fd4ece3905cdf9d33ee3df0ca294` | Raw mature carrot | Possible c52 ragù after peeled/prepared gram-basis review; no whole ragù pin follows. |
| `starter-v1-c19`, version 1, digest `4bb6dce6561c752900f99b552f86e28f0222a8bfcf74b12b96dd2cc45cec6270` | Commercial whole-wheat bread | Possible c59 only if the representative sandwich explicitly uses this bread. It cannot stand for the enriched bread in the USDA standardized recipe below. |
| `starter-v1-c34`, version 1, digest `b7d1dea27d54b11d4d910f97fa37f985777eadd95b16d46ffa9702714651df97` | Boiled, drained spinach | **Not applicable to generic c52:** owner explicitly said no assumed green pasta. |
| `starter-v1-c37` / `starter-v1-c39` | Raw ripe tomato / generic olive oil | Not exact pins for c51's canned peeled tomato or extra-virgin oil. |

Ingredient and cooked-yield findings by route:

| ID | Recipe evidence and ingredient-pin result | Finished edible-yield evidence |
| --- | --- | --- |
| c51 | [King Arthur Margherita](https://www.kingarthurbaking.com/recipes/margherita-pizza-recipe) establishes tomato, mozzarella, basil, dough and supporting ingredients. Canned peeled tomato, 00 flour, mozzarella, basil, yeast and extra-virgin oil lack accepted exact pins. | Two pizzas with diameter stated; **no finished mass**. A [Neapolitan pizzeria study](https://doi.org/10.3390/su14053125) reports average ingredient input per pizza, not a transferable cooked yield for this formula. |
| c52 | Replace the green-pasta Academy lead with [Barilla's traditional Bolognese lasagne](https://www.barilla.com/en-us/recipe/all/traditional-lasagne-bolognese) as a **plain-sheet recipe example**: pasta, beef/pork/pancetta ragù, béchamel and cheese. Its branded oven-ready sheets need exact identity/pin work; c14 milk and c35 carrot are conditional only; remaining meat, flour, butter, cheese and seasoning pins are missing. | Four servings and baking time; **no finished mass**. |
| c53 | [King Arthur Classic Baguettes](https://www.kingarthurbaking.com/recipes/classic-baguettes-recipe) uses flour, water, yeast and salt; none has an accepted complete recipe pin set. | Three loaves, **no finished mass**. A [flour manufacturer's baguette](https://supremeflour.co.za/recipe/french-breadbaguette/) states a 450 g baked loaf target, but uses a proprietary prepared mix and optional topping; it is **not transferable** to King Arthur's formula. |
| c54 | [Explore France Quiche Lorraine](https://www.france.fr/es/articulo/receta-de-la-quiche-lorraine-clasica-y-muy-facil/) supports pastry, smoked bacon, eggs and cream without assumed cheese. No matching accepted crust, bacon, raw egg or cream pin set exists. | Baking time, **no finished mass**. |
| c57 | [VRT Brussels waffles](https://dagelijksekost.vrt.be/gerechten/brusselse-wafels) supplies milk, eggs, yeast, flour, butter and water; c14 milk is conditional, and flour wording differs between ingredient list and method. No accepted complete pin set. | At least twelve waffles, **no finished mass**; toppings are separately listed and excluded from the provisional item. |
| c59 | [USDA standardized Toasted Cheese Sandwich F-07](https://theicn.org/resources/323/usda-recipes-for-schools/105615/toasted-cheese-sandwich-f-07.pdf) gives enriched bread, American/skim-milk cheese blend and butter-or-margarine with a baking method. It is closer to the plain sandwich than the spinach-and-tomato “Tuscan” variant. The enriched bread and cheese blend are not pinned; c19 whole-wheat bread would require a different formula. | **Approximately 11 lb 14 oz finished for 50 sandwiches** in the USDA recipe: usable as an **estimated research benchmark**, not an exact measured NOURA batch yield. |
| c60 | [King Arthur Fudge Brownies](https://www.kingarthurbaking.com/recipes/fudge-brownies-recipe) explicitly uses cocoa and chocolate without nuts/frosting. Eggs, cocoa, butter, sugar, flour, chips and leavening lack accepted pins; optional espresso must be resolved in a final formula. | Two dozen pieces, **no finished mass**. [USDA school brownies C-04](https://theicn.org/resources/323/usda-recipes-for-schools/105477/brownies-c-04.pdf) reports a **batter** weight, not baked edible yield. |

This search found **zero complete accepted ingredient pin sets** and **zero
exact measured final edible yields** for the seven proposed NOURA formulas.
Recipe drafting therefore stays blocked. Published piece counts, portion
weights, approximate standardized-recipe yields and manufacturer product
weights are research context, not interchangeable with a measurement of the
same formula after cooking. [USDA recipe-standardization guidance](https://theicn.org/cnss/wp-content/uploads/gravity_forms/3-0e1c8a8ec0a13a6dd8a0f799ecdfe2db/2024/09/2023-dir-workshop-workbook.pdf?gv-iframe=true)
calls for verifying the final product yield after preparation by weighing it.
No yield or nutrition amount is imputed here.

## Per-item evidence completeness

`VERIFIED` means directly established by the cited page or pinned archive,
`ESTIMATED` means a contextual approximation that cannot fill the governed
field, and `MISSING` means still absent for source selection or recipe
finalization. All ten owner-reviewed group directions are for **research
progression only**; names and final boundaries remain provisional.

| ID | VERIFIED | ESTIMATED / nontransferable | MISSING |
| --- | --- | --- | --- |
| c51 | Margherita ingredients and baked preparation from recipe source | Restaurant study's average ingredient input, not cooked yield | Accepted exact ingredient pins; measured finished pizza mass; final names/boundary |
| c52 | Plain-sheet Bolognese recipe example; owner chose generic, no assumed spinach | Four servings | Complete pins, especially branded sheets and ragù; measured finished mass; final names/boundary |
| c53 | Unfilled baguette recipe ingredients; owner retained baguette | Proprietary-mix bread's 450 g baked target is different formula | Complete pins; measured mass for chosen formula; final names/boundary |
| c54 | Pastry, egg, cream and smoked bacon recipe | None transferable | Complete pins; measured cooked quiche mass; final names/boundary |
| c55 | Three exact apple-pie SR descriptions and four required row IDs in lead; recipe examples prove pastry is feasible | Archived 155 g eighth-pie reference portion, not a NOURA serving or crust proof | Archive support for pastry geometry/material in FDC 175012; source acceptance or recipe pins and measured yield; final names/boundary |
| c56 | Exact buttermilk prepared-from-recipe SR description and four required row IDs | 38 g / 77 g archive reference portions | Topping/formula dispositions and source review; final names/boundary |
| c57 | Brussels recipe and separate topping list; owner retained subtype | At least twelve waffles | Resolve flour discrepancy, complete pins, measured cooked yield, final names/boundary |
| c58 | Generic and unsalted SR descriptions, four required generic rows, archived sodium comparison | 62/115/143 g archive reference portions | Surface-salt identity, wash/preparation details, sodium comparability resolution, source review, final names/boundary |
| c59 | Plain USDA standardized toasted-cheese formula and method | About 11 lb 14 oz/50 finished sandwiches, not exact NOURA yield | Ingredient pins for exact formula, measured final batch mass, final names/boundary |
| c60 | Cocoa/chocolate brownie recipe without nuts/frosting; owner retained chocolate | USDA brownie **batter** weight, not baked yield | Complete pins, measured baked mass, final names/boundary |

## Owner decisions still required

1. Approve or amend the **exact Vietnamese and English name pair and final
   preparation/edible boundary of each c51–c60 item**. The Western research
   grouping and c52/c53/c57/c60 subtype direction above are already given
   and are not being requested again.
2. For c55 specifically, confirm the recommended apple-filled **pastry pie
   with upper-crust geometry unspecified**. If explicit pastry proof is
   required from a selected source, FDC 175012 cannot supply it; use a
   governed recipe after its ingredient and yield evidence exists.
3. For c58 specifically, choose whether **surface-salt status may remain
   unspecified** for the generic soft pretzel identity, with a documented
   sodium comparability risk, or whether the catalog item must name a
   salted/unsalted surface state. The two archived sodium values cannot make
   that decision.

Later source-v2, nutrient, portion and manifest approvals are separate owner
gates. No accepted source, nutrient draft, recipe evidence instance, manifest
mutation, import or Supabase operation was made in this checkpoint.
