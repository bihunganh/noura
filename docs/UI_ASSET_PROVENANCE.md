# UI Asset Provenance

## Approved input archives

The UI foundation uses only the separate mascot and scenic-background PNGs
provided for this redesign. The full-screen mockups remain visual references and
are not bundled by Flutter.

| User-supplied archive | SHA-256 | Shipping use |
| --- | --- | --- |
| `NOURA_mascot_asset_pack_v1.zip` | `0ba4906b808e1d48f20f6c5e185ff84a23458d031839b0e989caf03377329fe4` | Nine transparent mascot layers under `assets/mascot/` |
| `NOURA_background_visual_kit_v1.zip` | `75da5cab7260890e087e28522cc438be7e8996a702e144ed19352ebcec86d865` | Twelve scenery-only plates under `assets/backgrounds/` |
| `NOURA_ui_overlay_assets_v1.zip` | `5a4bd7a96b62800e5ff40eb12238ef32e42f71f9a40caf911b5ab56d4b8284e2` | Wordmark, speech bubbles, and static onboarding boards under `assets/overlays/` |
| `NOURA_UI_mockups_v2.zip` | `4f54f140e267f1aa468a425991a173195954247bd0921a45c1fd57e9c8a1f842` | Reference only; no files copied into the application |

The supplied notes describe both asset sets as reference-guided AI-generated
visual development. The scenic plates were generated from their matching
approved mockups with explicit exclusions for people, mascot, copy, controls,
and other UI. Confirm brand ownership and final production approval before a
public release. No separate third-party license file was present in the supplied
archives.

## Scenic background integrity

| Flutter asset | SHA-256 |
| --- | --- |
| `00_splash_background.png` | `92257104ccf0a3c706cb8ea40a6d0c55375fffbf27394140047331e4183120c7` |
| `01_intro_welcome_background.png` | `d3f0dffc6139914bd12f79f3aea8b92845daef77b306f35218bbf2e0db4cb4e0` |
| `02_intro_nutrition_background.png` | `eb2f9630401954b377166487e7ba8316bb9e3050d3e839734eb307fa6acb260a` |
| `03_intro_progress_background.png` | `c3b8822f5d82bcd6b5e1e9ab9c1c1320e08d035ade66b958d875bf7b0a4bb95d` |
| `04_get_started_background.png` | `e36d8b6dbd3b4d9504fbd08c460b880294cfc207f434946cb03cbb8e14e65dda` |
| `05_goal_background.png` | `7b32fd5752cbf00b97afdd3e69d4f942a50d2617afa60eed298c11f4908678dd` |
| `06_body_details_background.png` | `5635841a899027db1b97e94284b1e67cc1afde4d582cf214f0965c3c536bfb7b` |
| `07_activity_background.png` | `c47ca8ee0dfc9115eba0dd85898c55e3ca8b6a35f90fef01bc3f418cb51374f9` |
| `08_daily_plan_background.png` | `3e70dd84e36b3e8fc624e8959edd5bcd8edb7ef68b6e2a3b941f183e2f2f3b9c` |
| `09_sign_up_background.png` | `bebe4487b2bd65a86709320b93350bfbbf6c6e58ed4857a1cf98ac0b18b9f594` |
| `10_sign_in_background.png` | `18e0a72a02b49d1c48e46f430845bbc1b64ba1a1cbe15bb42ea9a151bf77ba75` |
| `11_otp_background.png` | `5390d495df98db0c380ac181531842e91254f7889fa4b969ba95140e29c84470` |

Mascot file hashes and rendering constraints remain recorded in the supplied
manifest and are protected locally by `ui_foundation_test.dart`.

## Intro overlay integrity and mapping

| Flutter asset | SHA-256 | Screen use |
| --- | --- | --- |
| `noura_wordmark.png` | `7aa87351acc7b7dc8d5c5e6184ecd5db75e42d298da9753b98d0f924e80f960c` | Intro 1-3 and Get Started |
| `bubble_grow_stronger.png` | `c98f4a25fcfe4d166ad8179547374eb710adc2178e92360e8c91c8b9747f2090` | Intro Welcome |
| `bubble_good_fuel.png` | `2e0b990e56e9fe00e059ac122c3b4254c14598e2c22ff32075e2ee10ecb092d0` | Intro Nutrition |
| `nutrition_macro_board.png` | `b79517582f8473d04acc989b65f049e27f7f65d7a55e16c1afb732f109bd86c3` | Intro Nutrition (static illustration) |
| `bubble_small_steps.png` | `ac32f50ff434f4980d389e9e23315d0e9662744a757680b0f7d0a6129dfbf7f7` | Intro Progress |
| `progress_board.png` | `28a79c86e1e21bf8dc1ed60f5df0d955e4dfa0549a27f62c7e4b960c8f02f47d` | Intro Progress (static illustration) |
| `bubble_ready.png` | `9015ed1f44227822f500bb1088ccb72c7a4e30b055da65f00e8a41ab4ee681ad` | Get Started |
