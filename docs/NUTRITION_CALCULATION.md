# NOURA Daily Plan Calculator v2

## Version change

Version 2 replaces the flat three-goal calculator from v1 with two explicit plan
families and six typed subgoals. The Mifflin–St Jeor REE equation, four TDEE
activity factors, adult-only scope, general lower calorie boundaries, and
final-only rounding remain unchanged.

This calculator returns a deterministic **estimated starting target**. It is not
a diagnosis, prescription, or guarantee of weight or body-composition change.
It is intended for adults aged 18–100 and not for pregnancy or breastfeeding.
People with kidney disease or any medical condition requiring individualized
nutrition care should use guidance from a qualified health professional; v2 does
not make condition-specific recommendations.

## Typed goal model

```text
NutritionFocus
├── weightManagement
│   ├── loseWeight
│   ├── maintainWeight
│   └── gainWeight
└── muscleAndBodyComposition
    ├── loseFat
    ├── buildMuscle
    └── recomposition
```

A valid selection contains one focus and exactly one matching subgoal. It can
never contain both subgoal families. This nutrition model is separate from
future activity goals, training focus, achievements, and progress-media models.

## Inputs and validation

| Input | Accepted value |
|---|---|
| Goal | one valid focus/subgoal pairing |
| Equation | female or male |
| Age | whole number from 18 through 100 |
| Height | finite decimal from 100 through 250 cm |
| Current weight | finite decimal from 30 through 350 kg |
| Target weight | conditional/optional finite decimal from 30 through 350 kg |
| Activity | sedentary, light, moderate, or very active |
| Resistance frequency | required context for body-composition focus only |

Lose Weight requires a target below current weight; Gain Weight requires a
target above current weight. Maintain Weight and all body-composition goals make
target weight optional. Target weight is stored for progress context and never
enters the calorie or protein formulas.

Blank-required, nonnumeric, negative, NaN, infinite, out-of-range, and
wrong-direction values are rejected. Domain values contain numbers/enums, not
display unit strings.

## REE and TDEE

With weight `w` in kg, height `h` in cm, and age `a` in years:

```text
male REE   = 9.99w + 6.25h - 4.92a + 5
female REE = 9.99w + 6.25h - 4.92a - 161
TDEE       = REE × activity factor
```

| Activity level | Factor |
|---|---:|
| Sedentary | 1.2 |
| Lightly active | 1.375 |
| Moderately active | 1.55 |
| Very active | 1.725 |

Resistance-training frequency never changes this multiplier and never adds
calories a second time. It is retained only to explain the nutrition plan.

## Goal adjustments

### Weight-management family

```text
lose weight     = TDEE - min(15% of TDEE, 500 kcal)
maintain weight = TDEE
gain weight     = TDEE + min(10% of TDEE, 300 kcal)
```

### Muscle/body-composition family

```text
lose fat      = TDEE - min(10% of TDEE, 300 kcal)
build muscle  = TDEE + min(5% of TDEE, 200 kcal)
recomposition = TDEE
```

These percentages/caps are conservative NOURA product policy v2. Fat-loss
policy does not guarantee muscle retention, Build Muscle is not a weight-gain
goal, and Recomposition does not guarantee simultaneous fat loss and muscle
gain.

After goal adjustment, v2 applies the general boundary of 1,200 kcal for the
female equation or 1,500 kcal for the male equation. The result exposes
`lowerBoundaryApplied` so the UI explains the change.

## Macro policies

### Weight-management family

The balanced v1 default remains:

- Carbohydrate: 45% of calories
- Protein: 25% of calories
- Fat: 30% of calories

### Muscle/body-composition family

Protein uses current total body weight:

| Goal | Protein factor |
|---|---:|
| Lose Fat | 1.8 g/kg |
| Build Muscle | 1.6 g/kg |
| Recomposition | 1.8 g/kg |

```text
rawProteinGrams = currentWeightKg × goalProteinFactor
maxProteinGrams = dailyCalories × 0.30 ÷ 4
proteinGrams    = min(rawProteinGrams, maxProteinGrams)
fatGrams        = dailyCalories × 0.25 ÷ 9
carbohydrateGrams =
  (dailyCalories - proteinGrams × 4 - fatGrams × 9) ÷ 4
```

The result exposes `proteinCapApplied` whenever protein is constrained to 30%
of daily calories; the UI must not hide it. The implementation rejects negative
or non-finite output and tests macro calorie reconciliation after display
rounding.

Using total body weight is an intentional product simplification because v2 has
no reliable lean-mass/body-fat measurement. It can over- or underestimate an
individualized target and is not a medical recommendation.

## Calculation and rounding order

1. Calculate REE without rounding.
2. Calculate TDEE without rounding.
3. Apply the selected goal adjustment.
4. Apply the general lower boundary.
5. Round the calorie target to the nearest 10 kcal.
6. Calculate macros from that rounded calorie budget using unrounded macro values.
7. Round carbohydrate, protein, and fat only at final display output.

No prior step is rounded. Identical valid inputs always produce identical output.

## Evidence context

- [Mifflin et al., original REE equation paper](https://pubmed.ncbi.nlm.nih.gov/2305711/)
- [NIDDK Body Weight Planner](https://www.niddk.nih.gov/health-information/weight-management/body-weight-planner) — adult-only, pregnancy/breastfeeding, and non-medical-advice context.
- [Dietary Reference Intakes reference tables](https://www.ncbi.nlm.nih.gov/books/NBK208874/) — acceptable adult macronutrient energy ranges.
- [ISSN position stand on protein and exercise](https://pubmed.ncbi.nlm.nih.gov/28642676/) — context for protein intake in healthy exercising people. NOURA's exact goal factors and 30% cap remain product policy, not copied clinical guidance.

## Automated coverage

Pure Dart tests cover six subgoals, distinct calorie adjustments/caps, both
lower boundaries, four activity factors, balanced macros, three protein-factor
paths, the 30% protein cap/flag, 25% fat, carbohydrate remainder, calorie
reconciliation, invalid/non-finite inputs, determinism, and state invalidation.
