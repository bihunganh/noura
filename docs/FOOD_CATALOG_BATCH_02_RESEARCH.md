# Expansion batch 02: c51–c60 research decisions

Status: **research recommendation; independent owner review pending**. Snapshot:
`4d3c-reviewed-v1` (40 reviewed curation foods), accepted candidate batch 01
(c41–c50), and proposed batch 02. The authoritative machine-readable
recommendations are in
`data/food_catalog/research/expansion_v1/candidate_spec.batch_02.json`.
The ten new identities are proposed research records, not selected sources,
approved nutrients, aliases, portions, manifest items, or release decisions.
The prospective keys are `starter-v1-c51` through `starter-v1-c60`; keys
are reserved by the expansion policy, not inserted into the manifest.

## Evidence rules and serving convention

The cultural links below support **Western classification and the named food**.
They do not establish one formula or a USDA nutrient equivalence. Every page
was inspected on 2026-10-25 UTC. [Expansion policy](FOOD_CATALOG_EXPANSION_SPEC.md)
requires independent cultural identity support and later full-catalog review.
[USDA Foundation documentation](https://fdc.nal.usda.gov/docs/Foundation_Foods_Documentation_Apr2024.pdf)
describes per-100-g edible-food reporting and the distinct Foundation and SR
Legacy data types. **Project convention:** log a measured mass of the finished
edible food; express prospective nutrients per 100 g of that material. This
does not create a default serving or household portion. Ingredient quantities,
cooking yield, nutrient values and energy row are unresolved until source and
nutrient review. A generic candidate cannot silently use a Branded or
manufacturer product as its nutrient proxy.
Where a governed recipe is preferred, the expansion contract requires
accepted ingredient version/digest pins, an exact measured finished mass,
and the `mass_weighted_no_retention` derivation; a cultural recipe page alone
does not supply those pins or a nutrient calculation.

## Identity decision matrix

Each proposed Vietnamese label is a research hypothesis for the corresponding
English identity. No exact Vietnamese name, Western classification, or
preparation boundary has project-owner approval. `R` means a researcher
recommendation only. Four material subtype choices surfaced by source
research are marked `NEEDS_OWNER_CONFIRMATION` in the
[source research and decision matrix](FOOD_CATALOG_BATCH_02_SOURCE_RESEARCH.md).
All ten are provisionally Western under the c51–c60 allocation.

| ID | Recommended Vietnamese / English | Verified cultural fact and source | Project boundary and safest choice over alternatives | Preferred nutrient route and collision review | Decision |
| --- | --- | --- | --- | --- | --- |
| c51 | Bánh pizza Margherita / Pizza Margherita | [Italia.it, “Pizza”](https://www.italia.it/en/campania/naples/things-to-do/pizza) identifies Margherita among Italian pizzas with tomato, mozzarella and basil. | Baked crust plus those toppings; oil, seasoning and dough remain source-specific. Choose the named pizza over generic cheese pizza; avoid the contested origin legend as an identity requirement. | Governed recipe with accepted ingredient pins and measured cooked yield. Bread, cheddar and c59 are ingredients or different assemblies. | R |
| c52 | Mì lasagna sốt Bolognese / Lasagne alla Bolognese | [Italia.it, “Emilia-Romagna”](https://www.italia.it/en/emilia-romagna/things-to-do/typical-food-and-dishes-in-emilia-italy) calls lasagne an egg-pasta timbale with Bolognese sauce. | Baked layered pasta with ragù; béchamel, cheese and meat proportions wait for a specific recipe. Choose this over “beef lasagna”, which the cultural source does not bind to beef only. | Governed recipe and yield. Plain pasta and c51 differ in layering and preparation. | R |
| c53 | Bánh mì baguette nguyên vị / Plain baguette | [Explore France, “French bread”](https://www.france.fr/en/article/everything-you-need-to-know-about-french-bread-in-5-minutes/) treats baguette as a French cultural staple and separately describes the regulated `baguette de tradition française`. | Baked, unfilled baguette; crust and crumb included. Choose plain baguette over “French-tradition baguette” because the latter asserts a regulated composition. | Governed recipe with yield is preferred because the pinned Foundation/SR description scan found no exact baguette identity; a later exact generic record could be evaluated separately. Existing whole-wheat bread, c49 croissant and c58 soft pretzel differ in dough/form. | R |
| c54 | Bánh quiche Lorraine / Quiche Lorraine | [Explore France, “Quiche Lorraine”](https://www.france.fr/es/articulo/receta-de-la-quiche-lorraine-clasica-y-muy-facil/) identifies a Lorraine tart with pastry, egg, cream and smoked bacon. | Baked crust and savory filling, excluding side salad. Choose traditional named quiche over generic cheese quiche; do not assume cheese or the cited page's exact ingredient amounts. | Governed recipe and cooked yield. Eggs, cheddar, croissant and pizza are distinct. | R |
| c55 | Bánh pie táo nướng / Baked apple pie | [US National Park Service, “Apple Pie”](https://www.nps.gov/fols/planyourvisit/apple-pie.htm) records baked apple pie in nineteenth-century frontier Army Christmas food. | Baked apple filling plus pastry crust, no topping. Choose “baked apple pie” over “American-origin apple pie”: cultural use does not prove exclusive origin or one crust recipe. The historical dried-apple and meringue variant is not selected. | Screen SR Legacy FDC 175012, prepared-from-recipe apple pie, for exact material and edible basis; recipe is the fallback if it fails. Raw apple and shortbread are different. | R |
| c56 | Bánh pancake sữa bơ, không phủ sốt / Plain buttermilk pancakes | [Visit The USA, “Good Eats on Route 66”](https://www.visittheusa.com/trip/good-eats-on-route-66-road-trip-dining-guide/) places pancakes in an American diner breakfast setting; [King Arthur's buttermilk recipe](https://www.kingarthurbaking.com/recipes/buttermilk-pancakes-recipe) supports the subtype and preparation. | Cooked buttermilk pancakes without syrup, butter topping, fruit or filling. Choose a named batter subtype over vague “American pancake”; exact formula and cooking fat wait for recipe evidence. | Screen SR Legacy FDC 175047, buttermilk pancakes prepared from recipe, for exact material and edible basis; recipe is the fallback. Frozen ready-to-heat records differ. | R |
| c57 | Bánh waffle Brussels, không phủ sốt / Plain Brussels waffle | [Visit Brussels, “Brussels’ culinary specialities”](https://www.visit.brussels/en/visitors/where-to-eat/brussels-culinary-specialities) distinguishes the light, crisp Brussels waffle from Liège waffle and treats toppings separately. | Cooked Brussels-style waffle without toppings. Choose Brussels over ambiguous “Belgian” or dense Liège style; batter and fat await exact recipe. | Governed recipe and yield; frozen buttermilk or plain SR waffles do not establish Brussels subtype. c56 pancake, c49 croissant and bread remain distinct. | R |
| c58 | Bánh pretzel mềm / Soft pretzel | [Pennsylvania Tourism Office, “Pretzels and Pennsylvania”](https://www.visitpa.com/blog/post/pretzels-and-pennsylvania-twisted-tale/) documents soft pretzels in Pennsylvania and describes European roots without a settled precise origin. | Baked soft pretzel without dip; surface salt and wash remain unspecified. Choose “soft” over hard pretzel snacks; avoid “plain” because it could be read as a salt assertion. | Screen the pinned SR Legacy generic “Pretzels, soft” record for exact material, preparation and edible basis; use a governed recipe if it fails. c53 baguette and whole-wheat bread differ in form. | R |
| c59 | Bánh mì kẹp phô mai nướng / Grilled cheese sandwich | [King Arthur Baking, “Best grilled cheese”](https://www.kingarthurbaking.com/blog/2022/03/21/how-to-make-your-best-grilled-cheese-yet) documents the bread-and-melted-cheese sandwich and variation in technique. | Heated bread and cheese only, no tomato soup or other filling. Choose the complete sandwich over a cheese or bread entry; cheese type and cooking fat await recipe evidence. | Governed recipe and yield. Bread, cheddar and c51 pizza are materially different. | R |
| c60 | Bánh brownie sô cô la / Chocolate brownie | [Choose Chicago](https://www.choosechicago.com/listing/palmer-house-hilton/) places brownie in Chicago food culture; [Palmer House/Hilton](https://stories.hilton.com/food-beverage/palmer-house-hilton-birthplace-of-the-brownie-exclusive-recipe) gives a chocolate example, and [King Arthur](https://www.kingarthurbaking.com/blog/2022/07/04/our-trick-for-truly-chewy-crackly-brownies) shows formulation variation. | Baked chocolate brownie; nuts, frosting, chocolate form and texture require an exact recipe. Choose chocolate brownie over a generic “cookies, brownies” SR label that does not prove chocolate subtype. The hotel recipe is not selected. | Governed recipe and yield. c50 shortbread, c49 croissant and c55 pie differ in material and structure. | R |

All ten edible bases include the finished item named in the table and exclude
sides, toppings, packaging and cooking liquids not named as part of that item.
Measured grams are the only proposed logging basis. No portion estimate is
derived from tourism pages, recipes, or a USDA `foodPortion` entry.

## Full-catalog collision decision

The pinned PostgreSQL-compatible normalizer was applied to all 40 existing
Vietnamese display names, 40 approved English lookup identities, 10 accepted
batch-01 Vietnamese and 10 English identities, and 10 proposed batch-02
Vietnamese and 10 English identities: **120 inputs, 120 nonempty,
release-safe, NFC-stable, distinct normalized outputs; zero exact
collisions**. The dedicated batch-02 test repeats this against the committed
manifest, starter spec, both candidate ledgers and pinned unaccent rules.
Each candidate ledger entry records a separate semantic judgment with its
closest catalog/batch-01/batch-02 neighbors. This review covers the 40-item
catalog and both expansion batches; it does not claim that source records or
future batches are collision-free.

## Evidence completeness and generator result

| ID | Cultural identity | Preparation and edible basis | Normalized / semantic collision | Accepted source v2 | Nutrient draft for this ID | Independent identity review |
| --- | --- | --- | --- | --- | --- | --- |
| c51 | linked | bounded | clear / clear | absent | blocked | pending |
| c52 | linked | bounded | clear / clear | absent | blocked | pending |
| c53 | linked | bounded | clear / clear | absent | blocked | pending |
| c54 | linked | bounded | clear / clear | absent | blocked | pending |
| c55 | linked | bounded | clear / clear | absent | blocked | pending |
| c56 | linked | bounded | clear / clear | absent | blocked | pending |
| c57 | linked | bounded | clear / clear | absent | blocked | pending |
| c58 | linked | bounded | clear / clear | absent | blocked | pending |
| c59 | linked | bounded | clear / clear | absent | blocked | pending |
| c60 | linked | bounded | clear / clear | absent | blocked | pending |

The pinned Foundation and SR Legacy ZIPs were checked locally. The
[source-v2 research register](FOOD_CATALOG_BATCH_02_SOURCE_RESEARCH.md)
records exact SR Legacy leads for apple pie (FDC 175012), prepared-from-recipe
buttermilk pancakes (FDC 175047), and soft pretzels (FDC 169064), with row
identifiers, archive provenance, competing records, and unresolved
material/edible-basis risks. Seven recipe routes have concrete culinary leads
but lack accepted ingredient pins and measured final cooked edible yields.
No FDC ID or nutrient row is selected or accepted in this checkpoint.

The read-only draft generator requires a schema-valid **accepted** source-v2
batch bound to its candidate ledger and reverified archive bytes. Batch 02 has
no source-v2 document or owner-accepted source decisions, so a c51–c60
nutrient draft cannot defensibly be produced yet. Its absence is an explicit
exception, not ten fabricated zero-valued foods. The generator was run against
the already accepted c41–c50 batch as a workflow regression; its nutrient
draft and machine-readable exception report were written outside governed
catalog evidence at
`C:/dev/food-archive-4c5/output_4c5_research/nutrient_draft.json` and
`C:/dev/food-archive-4c5/output_4c5_research/exceptions.json`.
The run exited 0: ten `pending_human_review` entries, 83 informational
exceptions, zero blocking exceptions. The draft explicitly reports
`schema_valid_nutrient_ledger: false`. Those files do **not** contain
c51–c60 estimates.

## Owner confirmation and next gate

The owner must review the ten exact name pairs, provisional Western groups
and preparation boundaries for research progression. Four source-sensitive
subtype questions need an explicit choice: c52 generic versus green-pasta
Bolognese lasagne; c53 baguette versus broader French/Vienna bread; c57
Brussels versus generic plain waffle; c60 chocolate versus generic brownie.
The research recommendations are to keep each narrower named identity.
The remaining items have documented defaults and no further identity
ambiguity at this stage. None of these decisions approves a source, nutrient
amount, energy row, alias, portion, manifest item or publication. Next,
complete exact source-v2 review and, for recipe routes, accepted ingredient
pins and measured cooked yield. Source and nutrient reviews are separate.
