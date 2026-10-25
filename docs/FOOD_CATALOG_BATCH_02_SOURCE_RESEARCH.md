# Expansion batch 02 source-v2 research: c51–c60

Status: **research leads only, retrieved 2026-10-25 UTC**. The English and
Vietnamese identity pairs, Western allocations, and preparation boundaries
in the [candidate research](FOOD_CATALOG_BATCH_02_RESEARCH.md) and pending
candidate ledger are hypotheses awaiting project-owner review. None of the
records below is selected or accepted. No nutrient amount, energy choice,
recipe calculation, alias, portion, or manifest item is authorized here.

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
batch-02 candidates remain pending, so this document deliberately does not
masquerade as a schema-valid source-v2 ledger. A later selection must verify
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
are conditional on owner identity review and the production validator.

| ID | Preferred research route and exact identity | Competing source and reason it is not substituted | Limitation / next evidence |
| --- | --- | --- | --- |
| c51 | NOURA recipe lead: [King Arthur, Margherita Pizza](https://www.kingarthurbaking.com/recipes/margherita-pizza-recipe), tomato, mozzarella and basil on baked dough. | SR FDC 170317, /SRLegacyFoods/2805, Pizza, cheese topping, regular crust, frozen, cooked; FDC 173292, /SRLegacyFoods/5780, fast-food pizza chain cheese topping. Neither establishes basil or Margherita identity. | Recipe uses canned peeled tomato, extra-virgin oil, 00 flour, yeast, sugar, mozzarella and basil. Existing raw tomato and generic olive oil are not exact pins. Two 10–12-inch pizzas is a count/size, not finished edible grams. |
| c52 | NOURA recipe lead: [Italian Academy of Cuisine, Lasagne verdi alla bolognese, p. 15](https://www.accademiaitalianadellacucina.it/sites/default/files/allegati/CdT_259.pdf), layered green egg pasta, ragù and béchamel. | SR FDC 169850, /SRLegacyFoods/2338, Restaurant, Italian, lasagna with meat; FDC 172114, /SRLegacyFoods/4602, Lasagna with meat sauce, frozen, prepared. Neither binds Bolognese composition or pasta subtype. | Academy's spinach pasta narrows the proposed generic label. Raw egg pasta, ragù ingredients, béchamel and cheese lack exact accepted pins; cooked c06 beef and c21 plain pasta are not substitutes. Recipe gives six servings, not final cooked grams. Owner must choose generic versus the green-pasta subtype before recipe binding. |
| c53 | NOURA recipe lead: [King Arthur, Classic Baguettes](https://www.kingarthurbaking.com/recipes/classic-baguettes-recipe), flour, water, yeast and salt, baked as baguettes. | SR FDC 172675, /SRLegacyFoods/5163, Bread, french or vienna (includes sourdough); FDC 174091 is whole-wheat French/Vienna bread; FDC 174911 is toasted French/Vienna bread. Shape/formulation/state do not bind plain baguette. | No accepted flour, yeast or salt pins. Three baguettes is a count, not cooked edible mass. Retain baguette identity rather than broaden it merely to obtain a direct SR row; owner may instead choose the broader identity explicitly. |
| c54 | NOURA recipe lead: [Explore France, Quiche Lorraine recipe](https://www.france.fr/es/articulo/receta-de-la-quiche-lorraine-clasica-y-muy-facil/), shortcrust, smoked bacon, eggs and cream. | No quiche description in either pinned archive scan. Cheese-added quiche is a different formulation, not an implied ingredient. | Crust, smoked bacon, raw eggs and cream lack exact accepted pins; c04 is boiled egg. Page gives baking time but no final edible mass. Do not infer cheese or a household slice. |
| c55 | Conditional direct SR Legacy: FDC **175012**, /SRLegacyFoods/7500, Pie, apple, prepared from recipe; rows **1906666 / 1906616 / 1906617 / 1906618**. | FDC 173239, /SRLegacyFoods/5727, Pie, apple, commercially prepared, unenriched flour; FDC 175011, /SRLegacyFoods/7499, commercially prepared, enriched flour. Commercial formula and flour state differ from the recipe record. | Description supports cooked apple pie but does not state crust design, topping absence, apple peel, or formula. Treat these as unresolved rather than asserting exactness. [King Arthur's pie workbook](https://shop.kingarthurbaking.com/content/class-pdfs/EasyAsPie_BEC_050224.pdf) gives a crust and peeled-apple preparation, but only a 9-inch pie yield; raw c27 apple with skin is not an exact peeled pin. |
| c56 | Conditional direct SR Legacy: FDC **175047**, /SRLegacyFoods/7535, Pancakes, buttermilk, prepared from recipe; rows **1909726 / 1909693 / 1909694 / 1909695**. | FDC 175009, /SRLegacyFoods/7497, Pancakes, plain, prepared from recipe, does not say buttermilk; FDC 167926 and 172771 are frozen ready-to-heat pancakes. | Description binds buttermilk and prepared-from-recipe state, not a specific batter or exclusion of added syrup/toppings. [King Arthur's buttermilk pancakes](https://www.kingarthurbaking.com/recipes/buttermilk-pancakes-recipe) provide a recipe alternative, but 14–16 pieces is not cooked mass; buttermilk, raw egg, flour and leavening lack pins. |
| c57 | NOURA recipe lead: [VRT/Dagelijkse kost, Brusselse wafels](https://dagelijksekost.vrt.be/gerechten/brusselse-wafels), yeast batter with separated eggs, milk, water, flour and butter. | SR FDC 175039, /SRLegacyFoods/7527, Waffles, plain, prepared from recipe; FDC 175038, /SRLegacyFoods/7526, frozen ready-to-heat waffles. Neither establishes Brussels style. | VRT lists whipped cream and powdered sugar separately; exclude them. Ingredient list and instructions differ on flour type (plain versus self-rising), so resolve that before recipe use. Eggs, yeast, flour and butter lack pins; at least 12 waffles is not cooked mass. Owner must retain Brussels subtype or explicitly broaden to generic plain waffle. |
| c58 | Conditional direct SR Legacy: FDC **169064**, /SRLegacyFoods/1552, Pretzels, soft; rows **1410516 / 1410482 / 1410472 / 1410473**. | FDC 174790, /SRLegacyFoods/7278, Pretzels, soft, unsalted, imposes a salt claim absent from the provisional identity; hard pretzels have the wrong texture. | Record does not specify surface salt, wash or dip; leave these unresolved, not proven absent. [King Arthur's soft pretzels](https://shop.kingarthurbaking.com/content/class-pdfs/Pretzels_June2024.pdf) are a recipe alternative; roughly 80 g pieces refer to shaping before baking, not cooked yield. |
| c59 | NOURA recipe lead: [King Arthur, How to make your best grilled cheese yet](https://www.kingarthurbaking.com/blog/2022/03/21/how-to-make-your-best-grilled-cheese-yet), bread, melted cheese and pan toasting. | The pinned descriptions scanned do not bind a plain grilled cheese sandwich. [King Arthur's apple-and-arugula grilled cheese](https://www.kingarthurbaking.com/recipes/grilled-cheese-with-apple-and-arugula-recipe) is a complete but different sandwich with fruit and greens. | Blog offers butter or mayonnaise and variable bread/cheese; it is not a measured formula or cooked yield. c19 whole-wheat bread could pin only an explicitly whole-wheat version; c48 cheddar is not a manifest ingredient. Bread, cheese and cooking fat need exact accepted pins. |
| c60 | NOURA recipe lead: [King Arthur, Fudge Brownies](https://www.kingarthurbaking.com/recipes/fudge-brownies-recipe), cocoa/chocolate, flour, eggs, butter and sugar, baked. | SR FDC 174949, /SRLegacyFoods/7437, Cookies, brownies, prepared from recipe, and FDC 172713, /SRLegacyFoods/5201, commercially prepared brownies, do not explicitly bind chocolate subtype. [Palmer House/Hilton](https://stories.hilton.com/food-beverage/palmer-house-hilton-birthplace-of-the-brownie-exclusive-recipe) adds nuts/glaze and a named formula. | King Arthur formula is a viable chocolate example, not generic nutrient equivalence; optional espresso and recipe-specific vanilla/chips must be resolved. Flour, cocoa, chocolate, raw eggs, butter and sugar lack exact pins; two dozen 2-inch pieces is not cooked edible mass. Owner must retain explicit chocolate subtype or choose generic brownie. |

## Recipe pin and cooked-yield gap register

For c51, c52, c53, c54, c57, c59 and c60, the recipe route is a
**provisional preference**, not a valid recipe-evidence object. The cited
recipes supply ingredient identities or approximate raw weights, cooking
methods and piece/serving counts. They supply **no measured final edible
batch mass**. No retention factor or invented cooked mass is inserted.
Each material ingredient needs a reviewed, versioned and digest-pinned
source with an edible state matching the recipe. Some catalog foods are
themselves cooked finished foods and cannot stand in for raw recipe inputs.
The c55, c56 and c58 direct leads avoid recipe arithmetic if later exact
match and edible-basis review succeeds; their recipe alternatives have the
same yield/pin gap.

| Recipe route | Ingredient evidence to pin before calculation | Yield evidence actually found |
| --- | --- | --- |
| c51 | King Arthur gives canned peeled tomatoes, extra-virgin oil, garlic, 00 pizza flour, yeast, sugar, salt, mozzarella and basil. None is an accepted exact recipe pin; c37 raw tomato and c39 generic olive oil differ in state or subtype. | Two pizzas of stated diameter; no post-bake edible grams. |
| c52 | Academy specifies flour, egg, spinach, ragù vegetables and raw meats including liver, tomato sauce, butter, béchamel and grated cheese. Its green pasta does not bind a generic candidate. No complete exact pin set exists. | Six persons and bake time; no post-bake edible grams. |
| c53 | King Arthur specifies flour, water, yeast and salt; the flour is a commercial recipe ingredient, not an accepted catalog pin. | Three baguettes; no cooled loaf mass. |
| c54 | Explore France specifies shortcrust, smoked bacon, eggs, cream, pepper and nutmeg. No accepted crust, bacon, cream or raw-egg pin exists. | Baking time only; no cooked quiche mass. |
| c57 | VRT specifies eggs, milk, fresh yeast, water, flour, butter and salt. The page's flour wording conflicts between list and method; c14 whole milk could apply only after exact subtype review. | At least twelve waffles; no cooked waffle mass. |
| c59 | King Arthur's technique offers variable bread, cheese, butter or mayonnaise. c19 bread has a whole-wheat constraint and c48 cheddar remains expansion evidence rather than a manifest ingredient; neither silently defines the generic sandwich. | No fixed recipe quantity or cooked sandwich mass. |
| c60 | King Arthur specifies eggs, cocoa, salt, leavening, vanilla, butter, sugar, flour and chocolate chips; optional espresso changes the formula. No accepted exact pin set exists. | Two dozen 2-inch pieces; no cooled brownie mass. |

These are **ingredient-pin research requirements**, not assigned catalog-key,
version, nutrition-digest or gram pins. The recipe schema requires those
exact fields plus positive measured final edible yield. Creating a draft
recipe object with guessed values would produce unsupported nutrition, so
none is created.

Specific high-risk gaps: canned peeled tomato versus raw tomato for c51;
green versus generic egg pasta and raw ragù inputs for c52; flour subtype
for c53 and c57; smoked bacon and cream for c54; peeled apple versus
raw-with-skin c27 for c55 recipe fallback; buttermilk for c56; pretzel
surface salt for c58; chosen bread, cheese and cooking fat for c59; cocoa
and chocolate form for c60. The direct SR leads have no ingredient
decomposition in their archived records, so their nutrient rows cannot
validate these recipe formulas.

## Decision and readiness matrix

| ID | Identity question that may change the source route | Recommendation | Source-v2 state |
| --- | --- | --- | --- |
| c51 | Confirm named Margherita including tomato, mozzarella and basil. | Keep named pizza; recipe route. | Research only; pins/yield missing |
| c52 | **NEEDS_OWNER_CONFIRMATION:** generic Bolognese lasagne or specifically green spinach-pasta lasagne? | Keep generic identity, find a matching generic recipe; do not silently bind Academy's green recipe. | Research only; subtype/pins/yield missing |
| c53 | **NEEDS_OWNER_CONFIRMATION:** plain baguette or broader French/Vienna bread? | Keep baguette and recipe route; broader SR record changes identity. | Research only; pins/yield missing |
| c54 | Confirm classic quiche without assumed cheese. | Keep named Lorraine quiche; recipe route. | Research only; pins/yield missing |
| c55 | Confirm baked apple pie with crust, no separately added topping. | Screen FDC 175012 first; leave unspecified crust details as risk. | Research only; exact-match review pending |
| c56 | Confirm plain cooked buttermilk pancakes, with no separately added syrup. | Screen FDC 175047 first; leave formula unspecified. | Research only; exact-match review pending |
| c57 | **NEEDS_OWNER_CONFIRMATION:** Brussels waffle subtype or generic plain waffle? | Keep Brussels subtype; recipe route, resolve flour discrepancy. | Research only; subtype/pins/yield missing |
| c58 | Confirm soft pretzel, salt state unspecified, no dip. | Screen FDC 169064 first; do not change to unsalted. | Research only; exact-match review pending |
| c59 | Confirm bread-and-cheese toasted sandwich, bread/cheese/fat type unspecified. | Keep generic assembly; choose exact recipe later. | Research only; pins/yield missing |
| c60 | **NEEDS_OWNER_CONFIRMATION:** explicit chocolate brownie or generic brownie? | Keep chocolate; recipe route. | Research only; subtype/pins/yield missing |

Every row's exact Vietnamese name, English name, Western group and preparation
boundary still needs the owner's separate identity review. The four marked
questions are the material choices exposed by competing source identities;
ordinary pending owner review is not called a new ambiguity. Source selection,
nutrient curation and manifest population are later, separate gates.
