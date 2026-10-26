# Expansion batch 02 source-v2 research: c51–c60

Status: **research leads only**, initially retrieved 2026-10-25 UTC and
screened further on 2026-10-26 in the
[current evidence matrix](FOOD_CATALOG_BATCH_02_SCREENING.md). The owner
directed Western research progression, generic c52 Bolognese lasagne,
plain c53 baguette, Brussels c57 waffle and chocolate c60 brownie.
All ten exact name pairs and bounded preparations were accepted by the owner
at shared UTC `2026-10-26T17:10:02Z`, with c55 governed-recipe pastry proof,
c56 renamed without a topping-absence claim, and c58 surface salt unspecified.
None of the records below is selected or accepted. No nutrient amount,
energy choice, recipe calculation, alias, portion, or manifest item is
authorized here.

## Evidence method and common boundaries

The locally pinned USDA archives were reopened and SHA-256 checked before
scanning record descriptions and nutrient-row identifiers:

| Data type | Release ZIP and member | SHA-256 | Record scan |
| --- | --- | --- | --- |
| Foundation | FoodData_Central_foundation_food_json_2026-04-30.zip; member with the same stem and .json extension | 186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a | 395 root slots; no description binding these ten finished-food identities |
| SR Legacy | FoodData_Central_sr_legacy_food_json_2018-04.zip; member with the same stem and .json extension | 0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef | 7,793 root slots; exact and competing descriptions below |

The archive names and release identities are documented by [USDA's dataset
downloads](https://fdc.nal.usda.gov/download-datasets/). For these SR records,
the raw publicationDate is 4/1/2019; [USDA's help page](https://fdc.nal.usda.gov/help/)
explains this is their FDC publication date, distinct from the 2018-04 archive
release. Each cited SR record has dataType SR Legacy, foodClass FinalFood, and
an empty inputFoods array. That does not establish its underlying formulation.
[USDA's field dictionary](https://fdc.nal.usda.gov/portal-data/external/dataDictionary)
defines food_nutrient amount per 100 g of food. Accordingly the proposed
logging basis is weighed grams of the *finished edible item*, with future
nutrients per 100 g of that item. A recipe's raw ingredient mass, piece count,
pan size, or USDA foodPortion does not prove cooked edible yield or approve a
serving. Nutrient-row IDs below establish presence only; amounts were not
transcribed or approved.

The source-v2 validator requires an accepted candidate binding. All ten
batch-02 identities now have owner review, but this document is still not a
source-v2 ledger. A later selection must verify
archive bytes, exact material/preparation/edible basis, competing records,
nutrient identifiers, license and source reviews under the existing contract.
For a NOURA recipe it must additionally pin accepted ingredient evidence and
measure final edible yield; none of the cited pages supplies those complete
requirements. Culinary pages support recipe possibilities, not USDA
equivalence or permission to copy nutrient values.

## Exact source leads and competing records

The record pointer is within the uncompressed JSON member. For each direct
lead, the four row IDs are in nutrient-ID order 1003 protein, 1004 total lipid,
1005 carbohydrate by difference, and 1008 energy. These are identifiers,
**not nutrient quantities or a selected energy row**. All recommendations
are conditional on separate source review and the production validator.

| ID | Preferred research route and exact identity | Competing source and reason it is not substituted | Limitation / next evidence |
| --- | --- | --- | --- |
| c51 | NOURA recipe lead: [King Arthur, Margherita Pizza](https://www.kingarthurbaking.com/recipes/margherita-pizza-recipe), tomato, mozzarella and basil on baked dough. | SR FDC 170317, /SRLegacyFoods/2805, Pizza, cheese topping, regular crust, frozen, cooked; FDC 173292, /SRLegacyFoods/5780, fast-food pizza chain cheese topping. Neither establishes basil or Margherita identity. | Recipe uses canned peeled tomato, extra-virgin oil, 00 flour, yeast, sugar, mozzarella and basil. Existing raw tomato and generic olive oil are not exact pins. Two 10–12-inch pizzas is a count/size, not finished edible grams. |
| c52 | NOURA recipe lead: [Barilla, Traditional Lasagne Bolognese](https://www.barilla.com/en-us/recipe/all/traditional-lasagne-bolognese), plain pasta sheets, ragù and béchamel. | SR FDC 169850, /SRLegacyFoods/2338, Restaurant, Italian, lasagna with meat; FDC 172114, /SRLegacyFoods/4602, Lasagna with meat sauce, frozen, prepared. Neither binds Bolognese composition. [Italian Academy green lasagne](https://www.accademiaitalianadellacucina.it/sites/default/files/allegati/CdT_259.pdf) adds spinach and is not the selected research direction. | Barilla's branded oven-ready pasta sheets and other ingredients require exact pins; cooked c06 beef and c21 plain pasta are not raw recipe inputs. Four servings is not final cooked grams. |
| c53 | NOURA recipe lead: [King Arthur, Classic Baguettes](https://www.kingarthurbaking.com/recipes/classic-baguettes-recipe), flour, water, yeast and salt, baked as baguettes. | SR FDC 172675, /SRLegacyFoods/5163, Bread, french or vienna (includes sourdough); FDC 174091 is whole-wheat French/Vienna bread; FDC 174911 is toasted French/Vienna bread. Shape/formulation/state do not bind plain baguette. | No accepted flour, yeast or salt pins. Three baguettes is a count, not cooked edible mass. Owner direction retains the baguette identity, so the broader French/Vienna records remain alternatives only. |
| c54 | NOURA recipe lead: [Explore France, Quiche Lorraine recipe](https://www.france.fr/es/articulo/receta-de-la-quiche-lorraine-clasica-y-muy-facil/), shortcrust, smoked bacon, eggs and cream. | No quiche description in either pinned archive scan. Cheese-added quiche is a different formulation, not an implied ingredient. | Crust, smoked bacon, raw eggs and cream lack exact accepted pins; c04 is boiled egg. Page gives baking time but no final edible mass. Do not infer cheese or a household slice. |
| c55 | Governed recipe required to prove baked apple-filled pastry; upper-crust geometry unspecified. Archived FDC **175012**, /SRLegacyFoods/7500, Pie, apple, prepared from recipe; rows **1906666 / 1906616 / 1906617 / 1906618**, remains an unselected comparator. | FDC 173239, /SRLegacyFoods/5727, Pie, apple, commercially prepared, unenriched flour; FDC 175011, /SRLegacyFoods/7499, commercially prepared, enriched flour. No archived description proves pastry. | [King Arthur's pie workbook](https://shop.kingarthurbaking.com/content/class-pdfs/EasyAsPie_BEC_050224.pdf) is a recipe example, without accepted ingredient pins or measured finished edible mass. FDC 175012 cannot support an exact pastry claim or replace the governed recipe. |
| c56 | Possible generic SR Legacy source for `Bánh pancake sữa bơ` / `Buttermilk pancakes`: FDC **175047**, /SRLegacyFoods/7535, Pancakes, buttermilk, prepared from recipe; rows **1909726 / 1909693 / 1909694 / 1909695**. | FDC 175009, /SRLegacyFoods/7497, Pancakes, plain, prepared from recipe, does not say buttermilk; FDC 167926 and 172771 are frozen ready-to-heat pancakes. | Description binds buttermilk and prepared-from-recipe state, not a specific batter or topping presence/absence. [King Arthur's buttermilk pancakes](https://www.kingarthurbaking.com/recipes/buttermilk-pancakes-recipe) provide a recipe alternative, but 14–16 pieces is not cooked mass; buttermilk, raw egg, flour and leavening lack pins. |
| c57 | NOURA recipe lead: [VRT/Dagelijkse kost, Brusselse wafels](https://dagelijksekost.vrt.be/gerechten/brusselse-wafels), yeast batter with separated eggs, milk, water, flour and butter. | SR FDC 175039, /SRLegacyFoods/7527, Waffles, plain, prepared from recipe; FDC 175038, /SRLegacyFoods/7526, frozen ready-to-heat waffles. Neither establishes Brussels style. | VRT lists whipped cream and powdered sugar separately; exclude them. Ingredient list and instructions differ on flour type (plain versus self-rising), so resolve that before recipe use. Eggs, yeast, flour and butter lack pins; at least 12 waffles is not cooked mass. Owner direction retains the Brussels subtype. |
| c58 | Conditional direct SR Legacy lead: FDC **169064**, /SRLegacyFoods/1552, Pretzels, soft; rows **1410516 / 1410482 / 1410472 / 1410473**. | FDC 174790, /SRLegacyFoods/7278, Pretzels, soft, unsalted, changes salt identity; hard pretzels have the wrong texture. | Surface salt remains unknown. Archived generic sodium is 203 mg/100 g versus 252 mg/100 g for “unsalted”; both are label-claim derivations and are not approved values. Sodium cannot prove salt treatment. [King Arthur's soft pretzels](https://shop.kingarthurbaking.com/content/class-pdfs/Pretzels_June2024.pdf) are a recipe alternative; roughly 80 g pieces are dough weight before baking. |
| c59 | NOURA recipe lead: [USDA standardized Toasted Cheese Sandwich F-07](https://theicn.org/resources/323/usda-recipes-for-schools/105615/toasted-cheese-sandwich-f-07.pdf), enriched bread, American/skim-milk cheese blend and butter or margarine, baked. | The pinned SR/Foundation descriptions scanned do not bind a plain grilled cheese sandwich. [King Arthur's apple-and-arugula grilled cheese](https://www.kingarthurbaking.com/recipes/grilled-cheese-with-apple-and-arugula-recipe) has additional filling. | USDA gives an approximate finished weight for 50 sandwiches, not an exact NOURA yield. c19 whole-wheat bread and c48 cheddar do not pin the cited enriched-bread and cheese-blend formula. |
| c60 | NOURA recipe lead: [King Arthur, Fudge Brownies](https://www.kingarthurbaking.com/recipes/fudge-brownies-recipe), cocoa/chocolate, flour, eggs, butter and sugar, baked. | SR FDC 174949, /SRLegacyFoods/7437, Cookies, brownies, prepared from recipe, and FDC 172713, /SRLegacyFoods/5201, commercially prepared brownies, do not explicitly bind chocolate subtype. [Palmer House/Hilton](https://stories.hilton.com/food-beverage/palmer-house-hilton-birthplace-of-the-brownie-exclusive-recipe) adds nuts/glaze and a named formula. | King Arthur formula is a viable chocolate example, not generic nutrient equivalence; optional espresso and recipe-specific vanilla/chips must be resolved. Flour, cocoa, chocolate, raw eggs, butter and sugar lack exact pins; two dozen 2-inch pieces is not cooked edible mass. Owner direction retains chocolate without assumed nuts or frosting. |

## Recipe pin and cooked-yield gap register

For c55, the governed recipe route is owner-required; for c51, c52, c53, c54,
c57, c59 and c60, it remains a research preference. None has a valid
recipe-evidence object. The cited
recipes supply ingredient identities or approximate raw weights, cooking
methods and piece/serving counts. USDA's c59 standardized recipe gives an
**approximate** finished weight, but none supplies the exact measured final
edible mass of the chosen NOURA formula. No retention factor or invented
cooked mass is inserted.
Each material ingredient needs a reviewed, versioned and digest-pinned
source with an edible state matching the recipe. Some catalog foods are
themselves cooked finished foods and cannot stand in for raw recipe inputs.
c56 and c58 direct leads could avoid recipe arithmetic if later material and
edible-basis review succeeds. The owner requires a governed recipe for c55;
its ingredient pins and measured cooked yield remain missing.

| Recipe route | Ingredient evidence to pin before calculation | Yield evidence actually found |
| --- | --- | --- |
| c51 | King Arthur gives canned peeled tomatoes, extra-virgin oil, garlic, 00 pizza flour, yeast, sugar, salt, mozzarella and basil. None is an accepted exact recipe pin; c37 raw tomato and c39 generic olive oil differ in state or subtype. | Two pizzas of stated diameter; no post-bake edible grams. |
| c52 | Barilla's plain-sheet recipe uses oven-ready lasagne sheets, raw beef/pork/pancetta, ragù vegetables, tomato paste, milk, butter, flour and grated cheese. No complete exact pin set exists; the Academy's green-spinach formula is excluded by owner research direction. | Four servings and bake time; no post-bake edible grams. |
| c53 | King Arthur specifies flour, water, yeast and salt; the flour is a commercial recipe ingredient, not an accepted catalog pin. | Three baguettes; no cooled loaf mass. |
| c54 | Explore France specifies shortcrust, smoked bacon, eggs, cream, pepper and nutmeg. No accepted crust, bacon, cream or raw-egg pin exists. | Baking time only; no cooked quiche mass. |
| c55 | King Arthur and Utah State Extension demonstrate apple-filled pastry recipes, but no complete accepted flour, fat, apple, sugar or seasoning pin set exists for a selected formula. | Pie dimensions or reference slices do not provide the chosen recipe's measured finished edible mass. |
| c57 | VRT specifies eggs, milk, fresh yeast, water, flour, butter and salt. The page's flour wording conflicts between list and method; c14 whole milk could apply only after exact subtype review. | At least twelve waffles; no cooked waffle mass. |
| c59 | USDA's plain toasted-cheese recipe specifies enriched bread, American/skim-milk cheese blend and butter or margarine. c19 bread is whole-wheat and c48 cheddar remains expansion evidence, so neither is an exact pin for that recipe. | About 11 lb 14 oz for 50 finished sandwiches is an estimated standardized-recipe yield, not an exact measured NOURA batch mass. |
| c60 | King Arthur specifies eggs, cocoa, salt, leavening, vanilla, butter, sugar, flour and chocolate chips; optional espresso changes the formula. No accepted exact pin set exists. | Two dozen 2-inch pieces; no cooled brownie mass. |

These are **ingredient-pin research requirements**, not assigned catalog-key,
version, nutrition-digest or gram pins. The recipe schema requires those
exact fields plus positive measured final edible yield. Creating a draft
recipe object with guessed values would produce unsupported nutrition, so
none is created.

Specific high-risk gaps: canned peeled tomato versus raw tomato for c51;
green versus generic egg pasta and raw ragù inputs for c52; flour subtype
for c53 and c57; smoked bacon and cream for c54; peeled apple versus
raw-with-skin c27 for the required c55 recipe; buttermilk for c56; pretzel
surface salt for c58; chosen bread, cheese and cooking fat for c59; cocoa
and chocolate form for c60. The direct SR leads have no ingredient
decomposition in their archived records, so their nutrient rows cannot
validate these recipe formulas.

## Decision and readiness matrix

| ID | Owner identity decision or remaining source issue | Recommendation | Source-v2 state |
| --- | --- | --- | --- |
| c51 | Named Margherita including tomato, mozzarella and basil accepted. | Keep named pizza; recipe route. | Research only; pins/yield missing |
| c52 | Owner directed generic Bolognese lasagne without assumed spinach pasta. | Screen Barilla's plain-sheet formula; do not bind Academy's green recipe. | Research only; pins/yield missing |
| c53 | Owner directed unfilled plain baguette rather than French/Vienna bread. | Keep baguette and recipe route. | Research only; pins/yield missing |
| c54 | Classic quiche without assumed cheese accepted. | Keep named Lorraine quiche; recipe route. | Research only; pins/yield missing |
| c55 | Apple-filled pastry pie accepted with upper-crust geometry unspecified and no separate garnish. | Governed recipe required to prove pastry; FDC 175012 cannot establish it. | Research only; recipe pins/yield missing |
| c56 | Bánh pancake sữa bơ / Buttermilk pancakes accepted without asserting topping absence. | Screen FDC 175047 as a possible generic source; leave topping inclusion and formula unresolved. | Research only; source review pending |
| c57 | Owner directed Brussels-style waffle, not generic plain waffle. | Keep Brussels subtype; recipe route, resolve flour discrepancy. | Research only; pins/yield missing |
| c58 | Owner accepted unspecified surface-salt state despite sodium comparability risk. | Screen FDC 169064 as generic; do not infer salted or unsalted. | Research only; source review pending |
| c59 | Bread-and-cheese toasted sandwich accepted, bread/cheese/fat type unspecified. | Keep generic assembly; USDA's standardized plain formula is a recipe lead. | Research only; pins/exact yield missing |
| c60 | Owner directed chocolate brownie without assumed nuts/frosting. | Keep chocolate; recipe route. | Research only; pins/yield missing |

All ten identity reviews are recorded in the candidate ledger at shared UTC
`2026-10-26T17:10:02Z`. The [source screen](FOOD_CATALOG_BATCH_02_SCREENING.md)
retains its evidence limitations. Source selection, nutrient curation and
manifest population are later, separate gates.
