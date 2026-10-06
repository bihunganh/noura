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
Every starter item is a generic, non-composite food and therefore must set
`brand: null`, `mixed_dish: false`, and `recipe: null`.

| # | Vietnamese primary name | English lookup name | Food-type category | Exact preparation/state | Basis | Intended authoritative source | Ambiguity or sourcing note |
|---:|---|---|---|---|---|---|---|
| 1 | Ức gà bỏ da, không xương, sống | Chicken breast, meat only, boneless, skinless, raw | Protein-rich animal | Raw; meat only; skin and bone excluded | Solid | USDA FDC / Foundation | Match the meat-only boneless/skinless record; do not substitute a retained-skin or enhanced product. |
| 2 | Ức gà bỏ da, không xương, nướng chín | Chicken breast, meat only, boneless, skinless, cooked, roasted | Protein-rich animal | Cooked by roasting/dry heat; meat only; skin and bone excluded | Solid | USDA FDC / SR Legacy | Must be a directly measured cooked record, not item 1 converted by yield. |
| 3 | Thịt đùi gà, chỉ phần thịt, bỏ da, nướng chín | Chicken thigh, meat only, cooked, roasted | Protein-rich animal | Cooked by roasting/dry heat; meat only; skin and bone excluded | Solid | USDA FDC / SR Legacy | Confirm thigh rather than whole leg and exclude skin and bone from the edible portion. |
| 4 | Trứng gà nguyên quả, luộc chín | Egg, chicken, whole, cooked, hard-boiled | Protein-rich animal | Whole egg; hard-boiled; shell excluded; no added fat | Solid | USDA FDC / SR Legacy | Do not substitute raw, fried, egg-white-only, or egg-yolk-only records. |
| 5 | Thăn nội heo nạc, nướng chín | Pork tenderloin, separable lean only, cooked, roasted | Protein-rich animal | Tenderloin; separable lean only; cooked by roasting; no added fat | Solid | USDA FDC / SR Legacy | Match cut, lean-only trim, and cooked method; avoid generic pork loin. |
| 6 | Thăn bò trên, chỉ phần nạc, nướng chín | Beef top sirloin, separable lean only, cooked, grilled | Protein-rich animal | Top sirloin; separable lean only; cooked by grilling/dry heat; no added fat | Solid | USDA FDC / SR Legacy | Append the exact USDA grade and trim qualifier during 4D2 when the selected record contains one; never hide or generalize it. |
| 7 | Cá hồi Đại Tây Dương nuôi, nấu chín bằng nhiệt khô | Salmon, Atlantic, farmed, cooked, dry heat | Protein-rich animal | Farmed Atlantic salmon; cooked by dry heat; edible flesh | Solid | USDA FDC / SR Legacy | Species and farmed/wild status are material and must match the exact record. |
| 8 | Cá ngừ light đóng hộp ngâm nước, phần cái để ráo | Tuna, light, canned in water, drained solids | Protein-rich animal | Canned light tuna packed in water; drained solids; no oil pack | Solid | USDA FDC / SR Legacy | Confirm whether the record includes added salt and use only its stated drained-solids basis. |
| 9 | Tôm luộc bóc vỏ, nhiều loài | Shrimp, mixed species, cooked, moist heat, edible meat | Protein-rich animal | Mixed-species shrimp; cooked by moist heat; shell removed; edible meat; no added fat | Solid | USDA FDC / SR Legacy | Use only an explicitly mixed-species generic record; do not imply a particular Vietnamese species. |
| 10 | Cá rô phi, nấu chín bằng nhiệt khô | Tilapia, cooked, dry heat | Protein-rich animal | Tilapia; cooked by dry heat; edible fillet; no added fat | Solid | USDA FDC / SR Legacy | Match species and cooked state; do not substitute pangasius/basa or a breaded product. |
| 11 | Đậu phụ cứng làm với canxi sulfat, chưa nấu | Tofu, firm, prepared with calcium sulfate, unheated | Plant-protein or dairy | Firm tofu as sold; calcium-sulfate coagulant; drained edible portion; unheated | Solid | USDA FDC / Foundation | Coagulant and firmness materially affect nutrients; reject records whose preparation is not explicit. |
| 12 | Đậu nành hạt khô, luộc chín, không muối | Soybeans, mature seeds, cooked, boiled, without salt | Plant-protein or dairy | Mature seeds; cooked by boiling; drained; no added salt | Solid | USDA FDC / SR Legacy | Do not substitute green soybeans/edamame or dry uncooked seed values. |
| 13 | Đậu xanh nguyên hạt, luộc chín, không muối | Mung beans, mature seeds, cooked, boiled, without salt | Plant-protein or dairy | Mature whole seeds; cooked by boiling; drained; no added salt | Solid | USDA FDC / SR Legacy | Distinguish whole mung beans from split/dehulled beans, sprouts, and mung-bean starch. |
| 14 | Sữa bò nguyên kem, 3,25% chất béo, nguyên vị | Whole cow's milk, 3.25% milkfat, unflavored | Plant-protein or dairy | Fluid whole cow's milk; 3.25% milkfat; unflavored; as sold | Liquid | USDA FDC / Foundation | Nutrition remains mass-based per 100 g; do not convert from 100 ml without an authoritative density. Fortification and processing qualifiers must match the exact selected USDA record before approval. |
| 15 | Sữa chua Hy Lạp không béo, nguyên vị, không thêm đường | Greek yogurt, plain, nonfat, no added sugar | Plant-protein or dairy | Greek-style strained yogurt; nonfat; plain/unflavored; no added sugar; as sold | Solid | USDA FDC / Foundation | Confirm all stated qualifiers and avoid sweetened, flavored, or branded formulations. |
| 16 | Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối | Rice, white, long-grain, cooked, unenriched, without salt | Carbohydrate staple | Long-grain white rice; cooked in water; unenriched; no added salt; edible cooked grain | Solid | USDA FDC / SR Legacy | Match the unenriched cooked record and do not use enriched or dry-rice values. |
| 17 | Cơm gạo lứt hạt dài, nấu chín | Rice, brown, long-grain, cooked | Carbohydrate staple | Long-grain brown rice; cooked; cooking method and liquid unspecified; salt status unspecified; edible cooked grain | Solid | USDA FDC / SR Legacy | FDC 169704 supports brown long-grain rice, cooked state, and Food Distribution Program scope but does not state cooking method, cooking liquid, or salt status; do not present it as boiled, drained, salted, or unsalted, and do not derive it from dry rice. |
| 18 | Yến mạch cán dẹt, khô, chưa nấu | Oats, rolled, plain, dry, uncooked | Carbohydrate staple | Plain rolled oats; dry; uncooked; unenriched; no flavoring | Solid | USDA FDC / Foundation | Match rolled oats, not instant flavored oatmeal or cooked porridge. |
| 19 | Bánh mì nguyên cám sản xuất thương mại | Bread, whole-wheat, commercially prepared | Carbohydrate staple | Generic commercially prepared whole-wheat bread; ready to eat; no brand | Solid | USDA FDC / Foundation | Formulation and slice weights vary; any default slice must come from the chosen record. |
| 20 | Mì gạo, nấu chín | Rice noodles, cooked | Carbohydrate staple | Plain rice noodles; cooked in water; drained; no sauce or added fat | Solid | USDA FDC / SR Legacy | Do not use `bún` as the canonical name. Add `bún gạo` only as a future reviewed alias if the selected USDA record supports that noodle form. |
| 21 | Mì pasta không tăng cường vi chất, nấu chín, không thêm muối | Pasta, cooked, unenriched, without added salt | Carbohydrate staple | Plain unenriched wheat pasta; cooked in water; no added salt, sauce, or fat | Solid | USDA FDC / SR Legacy | FDC 168928 supports generic pasta, cooked, unenriched, and without added salt but does not establish a specific pasta shape; do not add a shape-specific name or alias, or substitute an enriched or dry-pasta record. |
| 22 | Khoai tây nướng nguyên vỏ, không muối | Potato, baked, flesh and skin, without salt | Carbohydrate staple | Baked; flesh and skin included; no added salt or fat; eyes/inedible waste excluded | Solid | USDA FDC / SR Legacy | Do not substitute boiled, peeled, fried, or flesh-only potato. |
| 23 | Khoai lang nướng trong vỏ, chỉ phần thịt, không muối | Sweet potato, baked in skin, flesh only, without salt | Carbohydrate staple | Baked in skin; edible flesh only; skin excluded after cooking; no added salt or fat | Solid | USDA FDC / SR Legacy | Flesh color/cultivar may be source-specific; record it when the selected record does. |
| 24 | Ngô ngọt vàng, luộc, để ráo, không muối | Corn, sweet, yellow, cooked, boiled, drained, without salt | Carbohydrate staple | Yellow sweet-corn kernels; boiled; drained; cob excluded; no added salt | Solid | USDA FDC / SR Legacy | Do not substitute field corn, canned corn, or cornmeal. |
| 25 | Hạt diêm mạch (quinoa), nấu chín | Quinoa, cooked | Carbohydrate staple | Plain quinoa seed; cooked; cooking method, cooking liquid, and salt status unspecified; edible cooked grain | Solid | USDA FDC / SR Legacy | FDC 168917 supports cooked quinoa but does not state cooking method, cooking liquid, or salt status; do not present it as boiled, drained, salted, or unsalted. |
| 26 | Chuối, sống, phần thịt | Banana, raw, edible portion | Fruit | Raw ripe banana; peel excluded; edible flesh only | Solid | USDA FDC / Foundation | Cultivar/ripeness varies; use a generic raw record and do not imply a local cultivar. |
| 27 | Táo còn vỏ, sống | Apple with skin, raw | Fruit | Raw apple; skin included; core, stem, and seeds excluded | Solid | USDA FDC / Foundation | Use a generic apple record only; do not imply a named cultivar. |
| 28 | Cam, sống, phần thịt | Orange, raw, edible portion | Fruit | Raw orange; peel and seeds excluded; edible sections only | Solid | USDA FDC / Foundation | Match whole edible fruit, not juice or a named cultivar unless the name is retained. |
| 29 | Xoài, sống, phần thịt | Mango, raw, edible portion | Fruit | Raw mango; skin and stone excluded; edible flesh only | Solid | USDA FDC / Foundation | Cultivar and ripeness vary; do not claim a Vietnam-specific variety from a generic record. |
| 30 | Đu đủ tươi, phần thịt quả | Papaya, raw | Fruit | Raw/uncooked papaya; edible fruit portion; ripeness unspecified; skin and seeds excluded only to the extent supported by USDA edible-basis evidence; no cultivar claim | Solid | USDA FDC / SR Legacy | Preferred source candidate FDC 169926, exact USDA description `Papayas, raw`, is source-selection guidance only and is not an approved or imported manifest record. No food attribute, input-food record, or portion metadata establishes ripeness. Neither ripe nor green papaya may be used as a canonical name or alias, and the record's household portions remain unapproved. |
| 31 | Dưa hấu tươi | Watermelon, raw | Fruit | Fresh/raw watermelon; raw means uncooked and unprocessed; seed status unspecified; cultivar unspecified; edible-material detail unspecified beyond the selected source; no flesh-only or rind-inclusion/exclusion claim | Solid | USDA FDC / SR Legacy | Preferred source candidate FDC 167765, exact USDA description `Watermelon, raw`; see the candidate-specific source-selection guidance below. No household portion is approved. |
| 32 | Quả bơ, sống, phần thịt | Avocado, raw, edible portion | Fruit | Raw avocado; skin and stone excluded; edible flesh only | Solid | USDA FDC / Foundation | USDA records may specify cultivar group; retain that qualifier if no generic record is suitable. |
| 33 | Bông cải xanh, luộc, để ráo, không muối | Broccoli, boiled, drained, without salt | Vegetable | Stems and florets; boiled; drained; no added salt or fat | Solid | USDA FDC / SR Legacy | Match cooked/drained edible portion and do not substitute raw broccoli. |
| 34 | Cải bó xôi, luộc, để ráo, không muối | Spinach, boiled, drained, without salt | Vegetable | Leaves; boiled; drained; no added salt or fat | Solid | USDA FDC / SR Legacy | Retain `rau bina` only as a proposed Vietnamese alias; never broaden it to water spinach/rau muống. |
| 35 | Cà rốt, sống | Carrot, raw | Vegetable | Raw carrot root; trimmed; edible portion; no peel-state claim beyond the source | Solid | USDA FDC / Foundation | Do not add a peeled/unpeeled qualifier unless the exact record supports it. |
| 36 | Dưa leo còn vỏ, sống | Cucumber with peel, raw | Vegetable | Raw cucumber; peel included; stem ends excluded | Solid | USDA FDC / SR Legacy | Confirm generic cucumber rather than pickled cucumber or a named variety. |
| 37 | Cà chua đỏ chín, sống | Red ripe tomato, raw | Vegetable | Raw red ripe tomato; stem excluded; edible flesh, skin, and seeds included | Solid | USDA FDC / Foundation | Keep red/ripe state; do not substitute green tomato or canned tomato. |
| 38 | Bắp cải, luộc, để ráo, không muối | Cabbage, cooked, boiled, drained, without salt | Vegetable | Generic cabbage; cooked; boiled; drained; without salt; cabbage subtype and color unspecified; no household portion approved | Solid | USDA FDC / SR Legacy | Preferred source candidate FDC 169976, exact USDA description `Cabbage, cooked, boiled, drained, without salt`, is source-selection guidance only and is not an approved or imported manifest record. The source completely matches preparation and salt state without making an unsupported subtype claim. |
| 39 | Dầu ô liu | Olive oil, salad or cooking | Fat or calorie-dense basic | Generic olive oil for salad or cooking; liquid as sold; no infused flavor | Liquid | USDA FDC / SR Legacy | Nutrition is per 100 g, not per 100 ml. Do not add an extra-virgin claim unless the selected authoritative record explicitly supports it. |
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

### Candidate 31 source-selection guidance

- FDC `167765`, `Watermelon, raw`, from SR Legacy is the preferred source
  candidate. This is source-selection guidance only and is not an approved or
  imported manifest record.
- The record contains all four required nutrient identifiers: energy `1008`,
  protein `1003`, carbohydrate by difference `1005`, and total fat `1004`.
  This presence statement records no nutrient quantity.
- FDC `2747675`, `Watermelon, seedless, flesh only, raw`, is rejected. Although
  its identity is more specific, it lacks required energy,
  carbohydrate-by-difference, and total-fat identifiers and therefore cannot
  satisfy the catalog nutrient-presence gate.
- FDC `2747676`, `Watermelon, seedless, rind only, raw`, is rejected because it
  represents rind rather than the intended generic edible food.
- Records `2747675` and `2747676` must not be combined, and nutrients missing
  from one record must not be derived from another record.
- USDA household portions do not establish seed, cultivar, flesh, or rind
  qualifiers, and no fruit count, cup, ball, wedge, melon, or other household
  portion is approved.
- The generic source is preferred because it is nutritionally complete and
  makes fewer unsupported claims, not because it is assumed equivalent to every
  watermelon variety.

### Candidate 38 source-selection guidance

- FDC `169976`, `Cabbage, cooked, boiled, drained, without salt`, from SR
  Legacy is the preferred source candidate. This is source-selection guidance
  only and is not an approved or imported manifest record.
- The source explicitly matches cooked preparation, boiling, drained state,
  and without-salt state. Candidate 38 is therefore generic cabbage with
  subtype and color unspecified; the identity makes no green or other subtype
  claim.
- FDC `2346407`, `Cabbage, green, raw`, from Foundation Foods is rejected. It
  establishes green cabbage but is raw rather than cooked, boiled, and drained.
  It must not be combined with FDC `169976` or used to derive cooked
  green-cabbage nutrients.
- FDC `169978`, `Cabbage, red, cooked, boiled, drained, without salt`, is
  rejected because it is red cabbage. FDC `170389`, `Cabbage, savoy, cooked,
  boiled, drained, without salt`, is rejected because it is savoy cabbage.
- FDC `169980`, `Cabbage, chinese (pe-tsai), cooked, boiled, drained, without
  salt`, and FDC `170391`, `Cabbage, chinese (pak-choi), cooked, boiled,
  drained, without salt`, are rejected because they are subtype-specific
  Chinese cabbages. FDC `168572`, `Cabbage, napa, cooked`, is rejected because
  it is napa cabbage and does not establish the required boiling, drainage, or
  without-salt state.
- FDC `168514`, `Cabbage, common, cooked, boiled, drained, with salt`, is
  rejected because it contains salt. FDC `169975`, `Cabbage, raw`, is rejected
  because it is raw rather than cooked, boiled, and drained.
- The generic source is preferred because it completely matches the preparation
  and salt state while making no unsupported subtype claim. Generic `bắp cải`
  does not mean that all cabbage subtypes share identical nutrients.
- No household portion or portion weight is approved for candidate 38.

## Pre-manifest source reconciliation gates (resolved for 4D3c)

Selection coverage of 40/40 candidates completed research only; it did not by
itself authorize a manifest entry or approve a nutrient value or household
portion. Before 4D3c population, every applicable identity/evidence gate below
received an explicit reviewed disposition. Source-distinguishing qualifiers
entered the natural display name, preparation state, or curator note, and
qualifiers absent from the selected record remained unspecified.

The following candidate-specific constraints remain binding:

- Candidate 1 has two energy identifiers, `2047` and `2048`; the approved
  policy selects 2048 and retains 2047 as unselected evidence.
- Candidate 3 has an unrelated thigh-with-skin household portion that must not
  become the default portion for the meat-only candidate.
- Candidate 6 is top-sirloin filet, boneless, separable lean only, trimmed to
  zero-inch fat, all grades, cooked/grilled; those material qualifiers require
  explicit identity or reviewed disposition.
- Candidate 8 is water-packed light tuna, drained solids; the selected source
  does not support a without-salt claim.
- Candidate 9 has possible moisture-retention additives that must remain
  visible; no shell yield or household portion is approved.
- Candidate 14 has added vitamin D; pasteurization and homogenization are
  unspecified.
- Candidate 15 is plain nonfat Greek yogurt. The source provides no ingredient
  list, so no unsupported sweetener, formula, ingredient, intrinsic-sugar, or
  quantified-sugar claim may be made, including an added-sugar claim.
- Candidate 17 retains Food Distribution Program scope. Cooking method,
  cooking liquid, and salt status are unspecified.
- Candidate 18 is whole-grain rolled old-fashioned oats and has energy
  identifiers `2047` and `2048`; the approved policy selects 2048 and retains
  2047 as unselected evidence.
- Candidate 19 is commercially prepared whole-wheat bread. Formulation and
  fortification are unspecified, and no slice portion is approved.
- Candidate 27 retains Food Distribution Program scope.
- Candidates 28 and 32 retain the all-commercial-varieties qualifier.
- Candidate 30 has unspecified ripeness.
- Candidate 31 has unspecified seed status, cultivar, and flesh/rind detail.
- Candidate 35 is mature carrot; peel state is unspecified. The approved policy
  selects energy 2048 and retains 2047 as unselected evidence.
- Candidate 36 is cucumber with peel. The approved policy selects energy 2048
  and retains 2047 as unselected evidence.
- Candidate 37 is red, ripe, raw tomato with a year-round-average qualifier.
- Candidate 38 has unspecified cabbage subtype and color.
- Candidate 39 is generic salad-or-cooking olive oil; refining method and grade
  are unspecified, so no extra-virgin or other grade claim may be added.
- Candidate 40 is smooth peanut butter without salt; added sugar, stabilizer,
  and added-oil formulation remain unspecified.

Cross-record derivation is prohibited: no record may be combined with another
record to fill an identity, nutrient, or portion gap. Household portions remain
unapproved unless separately reviewed. Energy identifier selection is resolved
by the approved 4D3a policy. No waiver may silently erase an identity mismatch
or make an unsupported qualifier acceptable.

## Naming and alias rules

- The 4D1 table records planning names. The final natural Vietnamese
  `display_name` contract is the 40-value order committed in
  `manifest.v1.json`; it supersedes qualifier-heavy planning text where 4D3c
  explicitly moved the same binding qualifier into `preparation_state` or the
  curator note. Every display name is Unicode NFC, trimmed, 1-160 characters,
  and contains no control character or non-ASCII whitespace.
- A name always carries the food identity and every material state needed to
  distinguish it. Bare names such as `gà`, `cơm`, `thịt bò`, or `cá` are not
  valid canonical names for this batch.
- The English lookup name was a proposed `en`/`translation` alias after source
  review. It is not an exact FDC description, and 4D3c approves no aliases.
- In the canned-tuna candidate, `light` is retained because it identifies the
  source record's canned-tuna class. It does not mean or imply low-calorie.
- Add a Vietnamese `common` or `alternate` alias only when it is a genuinely
  used synonym for the same food and state. An alias must not broaden a specific
  record to another cut, species, cultivar, cooking method, or edible portion.
- Do not store an unaccented alias when it normalizes to the canonical name. The
  search normalizer already makes the accented canonical name discoverable by
  its unaccented form. Similarly, omit any alias that normalizes to another
  alias or canonical name in this 40-item set.
- Do not add `brand` aliases or populate the item's `brand`; this batch is
  generic. Names copied from branded records are forbidden.
- For item 20, `bún gạo` is only a proposed `vi` alias and may be added only if
  the selected USDA record supports that rice-noodle form. For item 34,
  `rau bina` is only a proposed `vi` alias for the same spinach record.
- Items 17 and 25 have unspecified salt status, so neither a salted nor an
  unsalted name or alias may be added. Item 21 is generic pasta, so a
  shape-specific name or alias may not be added.
- For item 30, `đu đủ sống`, `ripe papaya`, and `green papaya` are not approved
  canonical names or aliases because the preferred source candidate does not
  establish ripe or green state.
- For item 31, `dưa hấu sống`, `seedless`, `seeded`, `flesh only`, `rind
  excluded`, and `rind included` are not approved canonical-name qualifiers or
  aliases because the preferred source does not establish those states.
- For item 38, `bắp cải xanh`, `green`, `red`, `savoy`, `napa`, `Chinese`,
  `pe-tsai`, and `pak-choi` are not approved canonical-name qualifiers or
  aliases because the preferred source does not establish a cabbage subtype or
  color. In particular, `bắp cải xanh` must not remain as a proposed alias.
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
- For item 30, English `raw` means uncooked and unprocessed; it must not be
  translated as Vietnamese `sống` where that wording would imply unripe fruit.
  Ripeness is unspecified, not a mixture of ripe and unripe data, and the
  missing qualifier is not evidence that the two states have identical nutrients.
- For item 31, English `raw` likewise means uncooked and unprocessed. Seed and
  cultivar status remain unspecified, and edible-material detail must not be
  inferred beyond the selected record. The generic source is not evidence that
  all watermelon varieties have identical nutrients.
- Item 38 requires one generic cooked cabbage record that explicitly matches
  boiled, drained, and without-salt state. A raw green-cabbage record must not
  be combined with the generic cooked record or used to derive cooked values;
  unspecified subtype does not assert nutrient equivalence across subtypes.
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
- Item 16 explicitly remains cooked without salt, and item 21 explicitly
  remains cooked without added salt. Salt status is deliberately unspecified
  for items 17 and 25 and must not be interpreted as either salted or unsalted.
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

For this 40-food batch, set `nutrition_estimated` to `false` only when all four
catalog nutrients are transcribed directly from one authoritative selected
source record without interpolation, recipe calculation, raw-to-cooked
conversion, cross-record averaging, or any other derivation. Set it to `true`
when an accepted derivation occurs. The only derivation contemplated by this
specification is the exact per-serving-to-per-100-g conversion described above;
it must be documented in `raw_source_values` and the curator evidence. Recipe
calculation, raw-to-cooked conversion, interpolation, and cross-record averaging
remain prohibited for this batch and cannot be made acceptable by a waiver.
Every accepted derivation must be explicitly documented and pass all applicable
review and waiver requirements.

The executable validator requires `nutrition_estimated` to be a boolean and
requires it to be `true` for mixed dishes, but it does not otherwise enforce the
direct-versus-derived distinction for USDA records. The preceding stricter batch
rule is therefore a required manual 4D2 review gate, not a claim about current
validator enforcement.

The chosen FDC record may expose more than one energy calculation or nutrient
method. The approved 4D3a rule below governs selection and retains the exact
FDC nutrient identifiers in auditable evidence; it must not silently choose
whichever value is most convenient. `nutrition_digest` must then match the
repository's canonical key/version/four-nutrient digest.

The validator calculates macro energy as carbohydrate grams multiplied by
4 kcal/g, plus protein grams multiplied by 4 kcal/g, plus fat grams multiplied
by 9 kcal/g. It emits `nutrition.macro_energy_plausibility` when the absolute
difference from declared energy is greater than the larger of 35% of declared
energy or 50 kcal. This is a review signal, not permission to alter source
values.

Only that exact macro-energy plausibility diagnostic is waivable. A waiver must
bind to the exact diagnostic code and exact diagnostic path and must contain a
rationale, reviewer role, UTC review timestamp, and catalog version matching the
manifest. The validator must have emitted the targeted diagnostic. No waiver
may excuse schema, normalization, database, decimal, provenance, recipe,
sensitive-data, or otherwise prohibited derivation errors.

This starter catalog is for consumer food logging and does not claim medical,
diagnostic, laboratory, or clinical-diet suitability.

## Milestone 4D3a: approved USDA nutrient-curation policy

4D3a creates policy and local validation infrastructure only. It does not approve
any nutrient quantity or change the zero-food canonical manifest. For the
starter USDA batch, the earlier per-serving conversion allowance above is not
used in 4D3b: only direct transcription of one selected USDA record, already on
an edible per-100-g basis, is eligible. Cross-record substitution, recipe or
raw-to-cooked derivation, interpolation, and macro-derived canonical energy
remain prohibited. Later expansion needs a separately reviewed policy.

USDA-explicit facts: nutrient 2047 is calculated with Atwater general factors
(protein 4, fat 9, carbohydrate 4 kcal/g); 2048 uses food-specific Atwater
factors; legacy 1008 is Energy and may have record-specific derivation. USDA
describes both new energy measures and leaves the choice to the data user. Its
October 2020 Foundation display change did not erase historical 1008 rows from
the pinned Foundation JSON. The source `foodNutrient.amount` is per 100 g and
uses the nested nutrient unit. A missing nutrient is not a reported zero.
USDA's Foundation LOQ documentation also explains why a published zero need
not prove chemical absence. Sources: [Foundation Foods documentation](https://fdc.nal.usda.gov/Foundation_Foods_Documentation/),
[energy FAQ](https://fdc.nal.usda.gov/faq/), [SR Legacy documentation](https://www.ars.usda.gov/ARSUserFiles/80400525/Data/SR-Legacy/SR-Legacy_Doc.pdf),
[Download Field Descriptions](https://fdc.nal.usda.gov/docs/Download_Field_Descriptions_Oct2020.pdf),
and [USDA Handbook 74](https://www.ars.usda.gov/ARSUserFiles/80400525/Data/Classics/ah74.pdf).

Approved NOURA decisions, not USDA requirements:

- Use 1008 when it is the sole eligible kcal row, including historical
  Foundation foods; use sole 2047 or sole 2048 when those are the only eligible
  rows. When 2047 and 2048 coexist without 1008, select 2048 for its
  food-specific factors and retain the full 2047 row and its exclusion reason.
  Any 1008/newer-ID mixture, duplicate required nutrient ID, missing energy, or
  other combination blocks curation. Never choose by closeness to 4/4/9.
- Accept published numeric zero exactly. Use `assumed_zero` only with explicit
  supporting USDA derivation/source evidence; otherwise a zero is
  `published_zero_cause_unknown`. Neither means proven chemical absence. A
  missing required amount blocks curation. Accepted unknown-cause zeros remain
  visible and emit a warning, without per-row policy approval.
- Preserve the exact *published JSON* numeric lexeme as evidence; it is not
  hidden laboratory precision. Use exact-decimal arithmetic, no exponent or
  negative zero, no binary-float calculation, and no silent rounding above four
  fractional places for manifest-bound values. Display rounding cannot alter
  the ledger or canonical value. The 4/4/9 comparison remains a warning when
  it exceeds `max(35% of selected energy, 50 kcal)`.
- Direct transcription of all four selected nutrients from one food keeps
  `nutrition_estimated: false`. USDA's per-nutrient calculated, estimated,
  imputed, or analytical classification belongs in nutrient evidence and does
  not automatically turn this NOURA item flag on.

The individual food `publicationDate`, the downloadable dataset release, and
NOURA's actual retrieval date are distinct. 4D3c maps them respectively to
`source.publication_date`, `source.version`, and `source.retrieved_on`; the
curation ledger retains the exact archive filename, size, and SHA-256. USDA
references: [downloads](https://fdc.nal.usda.gov/download-datasets/),
[Help: Dates](https://fdc.nal.usda.gov/help/), and
[Update Log](https://fdc.nal.usda.gov/log/).

The pinned JSON may omit optional derivation/statistical fields, and its
absence does not justify inventing them. No general USDA duplicate-row
tie-break or zero/LOQ reconstruction rule is established for these files;
duplicates block and an unexplained published zero retains its explicit
unknown-cause class. The 4D3a schema and validator document and enforce these
boundaries before 4D3b reopens the pinned archives for real nutrient curation.

## Milestone 4D3c population and 4C manifest-item review

4D3b completed 40/40 independent archive reviews and marked all five
nutrient-curation ledgers reviewed/accepted. 4D3c then atomically populated the
canonical manifest with exactly 40 items. The separate owner-approved 4C review
marks every item `reviewed` by `project_owner` at
`2026-10-06T10:30:51Z`. Catalog status remains `curation`; publication and
retirement timestamps remain null, and the catalog is not approved,
import-ready, published, deployed, or release-ready.

The approved identity layer uses natural Vietnamese display names. Technical
cut, edible-material, preparation, cultivar, formulation, or uncertainty
qualifiers not appropriate in the display name remain explicit in
`preparation_state` or the deterministic curator note. All 40 names are
Unicode NFC-stable, release-safe under the pinned PostgreSQL-compatible
normalizer, normalize to unique approved forms, and have no aliases.

Coverage groups are discovery labels, not origin or nationality claims. The
approved mapping is 23 `fitness_basic`, 10 `vietnamese`, and 7 `western`.
The unchanged soft targets are 30/40/30, so production validation intentionally
emits exactly three `coverage.below_soft_target` warnings.

Identity and numeric bindings are fixed:

- keys are `starter-v1-c01` through `starter-v1-c40` in candidate order;
- every item version is `"1"` and the catalog version is
  `4d3c-reviewed-v1`;
- each of the 160 canonical nutrition fields repeats the exact selected ledger
  token in `raw_source_values`, without rounding, conversion, averaging,
  interpolation, or cross-record substitution;
- the nutrition digest is SHA-256 over UTF-8
  `key|version|calories=<normalized>|carbohydrate=<normalized>|protein=<normalized>|fat=<normalized>`
  using the executable exact-decimal normalization;
- candidates 1, 18, 35, and 36 select energy 2048 while retaining unselected
  2047 evidence; every other candidate selects its sole eligible 1008 row.

Provenance uses the official USDA ZIP URL followed by
`#<FoundationFoods|SRLegacyFoods>/fdcId=<id>`. The evidence SHA-256 is the
digest of the complete pinned ZIP archive bytes, not a Git blob or record-level
digest. Publication date, dataset release/version, and batch-specific source
retrieval date remain distinct. The project-owner license review classifies
USDA FoodData Central data as public domain under CC0 1.0 and retains USDA
attribution.

Aliases and household/default portions remain unavailable and empty;
`default_portion_applicable` is false for all items. Direct gram logging
is technically supported by the backend contract from the per-100-g values.
All items have `brand: null`, `mixed_dish: false`, `recipe: null`, and
`nutrition_estimated: false`.

This milestone creates no renderer, generated SQL, seed/import artifact,
migration, Supabase contact or deployment, publication, or Flutter
catalog/search consumption. No catalog import or remote verification occurred.
Production validation is structurally valid with the three expected coverage
warnings and `releaseReady == false`.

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

Milestone 4D2 may populate a candidate into the manifest only when all of the
following are true:

- Every required disposition in the contradiction table below has the named
  evidence. A candidate with an unresolved blocking row cannot enter the
  manifest, and prose or a waiver cannot silently bypass that gate.
- The manifest contains exactly the 40 approved candidates (or a separately
  reviewed replacement preserving the exact category allocation) and remains
  the authoritative curation/audit record.
- Every item has one eligible exact FDC ID, Foundation/SR Legacy dataset type,
  complete source/version/date/license/evidence fields, and no mixed-source
  nutrient values.
- Every item sets `brand: null`, `mixed_dish: false`, and `recipe: null`.
- Every Vietnamese primary name, English translation alias, optional Vietnamese
  alias, preparation state, and edible portion has item-level human review.
- Every salt-state claim has exact source support: item 16 remains without salt,
  item 21 remains without added salt, and items 17 and 25 remain unspecified
  rather than being represented as salted or unsalted.
- Item 38 remains generic cabbage with subtype and color unspecified. Its
  preferred FDC `169976` source guidance must not be broadened through a
  subtype-specific canonical name or alias, and does not itself grant manifest
  approval.
- Every item has the required four per-100-g values, raw-source evidence,
  database-compatible exact decimals, a valid nutrition digest, and no
  raw/cooked derivation.
- Every `nutrition_estimated` value follows the stricter batch rule above and is
  supported by the raw source values, conversion method, and curator evidence.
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
- 4D2 is local manifest curation and validation only. It does not require or
  authorize contacting Supabase.

## Schema and documentation contradictions or gaps

The executable manifest schema and validator are authoritative for what may be
stored and what passes validation. The roadmap and food-data documents remain
authoritative for milestone and product policy where they do not conflict with
that executable contract. The following dispositions apply to this batch:

| Contradiction or gap | Authoritative source for 4D2 | Batch disposition | Required evidence before manifest population | Blocks 4D2? |
|---|---|---|---|---|
| Milestone label: roadmap 4C catalog work versus requested 4D1/4D2 labels | `PLAN.md` for roadmap ownership; this approved specification for the local task label | Keep the requested 4D1/4D2 labels only for this documentation/curation slice; do not reclassify the roadmap or begin Flutter 4D work | Reviewed task scope showing local manifest work only | No, once scope is confirmed |
| Food-type category is absent; `coverage_group` has different semantics | Manifest schema and validator enum | Keep 10/5/10/7/6/2 as planning metadata only; never write it into `coverage_group` | Recount from this specification plus a separately reviewed valid `coverage_group` for every item | Yes, until every item has a valid non-overloaded `coverage_group` |
| Exactly 40 starter items versus the approximately 100-item 40/30/30 soft coverage targets | Current manifest `soft_targets`, validator coverage report, and `FOOD_DATA_STRATEGY.md` | This batch does not redefine the existing soft targets and Vietnamese naming does not automatically mean `coverage_group: vietnamese` | Validator coverage output and reviewed item-level coverage assignments | No for structurally valid 40-item curation; yes for any claim that the approximately 100-item target is complete |
| Solid/liquid classification is not a manifest or 4B1 field | Manifest `declaration_basis = per_100g` and 4B1 mass-based columns | Keep the table's basis as planning guidance only; derive handling from the supported per-100-g mass model and do not invent a field or per-100-ml value | Exact source basis; for a liquid not already mass-based, an authoritative gram conversion or density and reviewed conversion evidence | Yes when the selected source cannot support a defensible per-100-g value |
| USDA publication date is optional in prose/database but required by the manifest | Manifest schema plus validator `_requiredDate` are authoritative for manifest population | Populate the exact defensible `source.publication_date` required by the schema; never invent or substitute a retrieval date | Exact record/release evidence for the stored publication date | Yes when no defensible required date is available |
| Default-portion requirements differ across documents and executable schema | Manifest schema and validator cardinality rules, constrained by the no-invented-weight policy | Add a default only with an authoritative gram conversion and every source/cardinality field required by the schema. Otherwise use direct grams with `default_portion_applicable: false` and no active default; do not publish until the stricter product-policy requirement is resolved | Portion source/version or valid inheritance, exact gram weight, active/default flags, rationale when estimated, and validator output | No for draft/curation population when correctly marked false; yes for publication while the stricter default-portion policy remains unsatisfied |
| Own-name alias redundancy is not rejected by the current validator | Pinned normalizer plus this stricter batch policy | Prohibit every alias whose normalized value equals its own canonical name | Full canonical/alias normalization and collision report | Yes while any such alias remains |
| Preparation state and edible portion are free text | Manifest `display_name`/`preparation_state`, exact source record, and evidence digest | Keep preparation and edible-portion meaning explicit in the canonical identity, preparation text, and source evidence; do not add unreviewed structured fields | Exact source description, curator mapping note, evidence locator/digest, and human review | Yes when state or edible portion is ambiguous or conflicts with the source |
| Per-nutrient FDC identifiers and derivation methods have no dedicated fields | Closed manifest schema | Do not invent fields. Retain exact nutrient identifiers and selection/derivation method in auditable research evidence referenced by the manifest evidence locator/digest | Reviewed research artifact tying all four values to the selected FDC record and recorded evidence digest | Yes when the four selected nutrients are not traceable; the absence of a dedicated manifest field alone does not block |
| `nutrition_estimated` direct-versus-derived meaning is only partly executable | Schema boolean and validator mixed-dish rule, plus this stricter batch policy | Apply the direct/derived rule above; all starter items remain non-mixed, and prohibited derivations cannot be waived | Raw source values, exact conversion record when applicable, curator note, and reviewer sign-off | Yes when the flag or derivation cannot be justified |

An unresolved blocking row prevents the affected candidate from entering the
manifest. It cannot be silently waived or dispositioned only in prose. Only the
validator's emitted `nutrition.macro_energy_plausibility` warning is eligible
for the exact audited waiver described above.

Again, this candidate list grants no approval or import authority. No food is
approved or imported until the later item-level source, license, nutrition,
identity, portion, and human-review gates all pass.
