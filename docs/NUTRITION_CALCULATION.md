# Nutrition Calculation — Version 1

## Scope and safety

NOURA produces a deterministic **estimated starting target** for adults aged
18–100. It is not a diagnosis, prescription, or substitute for advice from a
qualified health professional. Version 1 is not intended for people who are
pregnant or breastfeeding. The calculation is local-only and is reset when the
app is refreshed.

The two equation choices describe the constant used by the energy equation;
they do not infer or store a user's gender identity. Version 1 supports only the
female and male constants defined below because no third calculation policy has
been approved.

## Inputs and validation

All domain values are typed numbers or enums. Unit strings never enter the
calculation.

| Input | Accepted value |
|---|---|
| Goal | lose, maintain, or gain |
| Equation | female or male |
| Age | whole number from 18 through 100 |
| Height | finite decimal from 100 through 250 cm |
| Current weight | finite decimal from 30 through 350 kg |
| Target weight | finite decimal from 30 through 350 kg |
| Activity | sedentary, light, moderate, or very active |

Blank, nonnumeric, negative, NaN, infinite, and out-of-range input is rejected.
Target weight is retained for goal context and editing, but it is intentionally
not an input to the version 1 calorie formula.

## REE and TDEE

NOURA uses the project-approved Mifflin–St Jeor form, with weight `w` in kg,
height `h` in cm, and age `a` in years:

```text
male REE   = 9.99w + 6.25h - 4.92a + 5
female REE = 9.99w + 6.25h - 4.92a - 161
TDEE       = REE × activity factor
```

Activity factors are:

| Level | Factor |
|---|---:|
| Sedentary | 1.2 |
| Lightly active | 1.375 |
| Moderately active | 1.55 |
| Very active | 1.725 |

The calculation does not infer exercise sessions or add exercise calories.

## Goal adjustment and lower boundary

```text
lose     = TDEE - min(15% of TDEE, 500 kcal)
maintain = TDEE
gain     = TDEE + min(10% of TDEE, 300 kcal)
```

After the adjustment, version 1 applies a product safety boundary of 1,200 kcal
for the female equation and 1,500 kcal for the male equation. The result exposes
a `lowerBoundaryApplied` flag so the UI can explain when this occurred. These
boundaries and adjustment percentages are conservative NOURA v1 product policy,
not individualized medical recommendations.

## Macro split and rounding

The target is split into 45% carbohydrate, 25% protein, and 30% fat. Conversion
uses 4 kcal/g for carbohydrate and protein and 9 kcal/g for fat.

1. Calculate REE, TDEE, goal adjustment, and boundary using full precision.
2. Round the final calorie target to the nearest 10 kcal.
3. Calculate macro grams from that displayed calorie target.
4. Round each macro to the nearest whole gram.

No other intermediate values are rounded. Given identical valid inputs, output
is deterministic.

## Evidence context

- [Mifflin et al., 1990, original REE equation paper](https://pubmed.ncbi.nlm.nih.gov/2305711/)
- [NIDDK Body Weight Planner](https://www.niddk.nih.gov/health-information/weight-management/body-weight-planner) — supports personalized calorie planning and the adult-only, pregnancy/breastfeeding, and non-medical-advice limitations.
- [Dietary Reference Intakes reference tables](https://www.ncbi.nlm.nih.gov/books/NBK208874/) — adult acceptable energy ranges include 45–65% carbohydrate, 10–35% protein, and 20–35% fat; the v1 split falls within those ranges.
- [NIDDK prevention game plan](https://www.niddk.nih.gov/health-information/diabetes/overview/preventing-type-2-diabetes/game-plan) — provides general context for reduced-calorie eating, activity, tracking, and professional support; it is not the source of NOURA's exact adjustment percentages.

## Automated coverage

Pure Dart tests cover both equation constants, all activity factors, all three
goals, the 500 kcal deficit cap, 300 kcal surplus cap, female and male lower
boundaries, macro rounding, invalid/non-finite values, recalculation, completion
invalidation, and the fact that target weight does not alter output.
