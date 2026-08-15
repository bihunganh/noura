# Design System

## Direction

Youthful, modern, premium dark mode with subtle fitness influence. Blue is the primary interaction color; controlled cyan, coral, orange, and violet support health categories. Avoid clinical styling, bodybuilding/aggressive gym imagery, and all green or lime accents. Interface copy is English.

## Tokens

| Role | Value |
|---|---|
| Background | `#05070C` |
| Primary surface | `#0B1220` |
| Elevated surface | `#111827` |
| Primary blue | `#0A84FF` |
| Secondary cyan | `#55C7FF` |
| Coral accent | `#FF6B5E` |
| Orange accent | `#FF9F0A` |
| Violet accent | `#AF52DE` |
| Primary text | `#F5F7FA` |
| Secondary text | `#9AA6B2` |
| Divider | `#1F2937` |

## Measurable rules

- Spacing uses a 4 px base: 4, 8, 12, 16, 24, 32, 40, and 48 px.
- Text hierarchy: display 32/40 bold; heading 24/32 semibold; title 18/24 semibold; body 16/24 regular; label 14/20 medium; caption 12/16 regular.
- Buttons: 48 px standard, 40 px compact; 16 px horizontal padding; 12 px radius. Inputs: at least 48 px high, 12 px radius.
- Cards use 16 px radius and 16 px internal padding. Icons are 16, 20, 24, or 32 px.
- Every pointer/touch target is at least 44 x 44 px (prefer 48 x 48 px on mobile).
- Bottom navigation has 3-5 persistent top-level destinations, labels and icons, a visible selected state, and does not appear in modal/task flows.
- Focus: 2 px primary-blue outline. Hover: surface lightening without layout shift. Pressed: reduced brightness/opacity. Disabled: reduced contrast and no interaction.
- Design initially at a 390 px mobile preview width; remain usable from 320 px and center within a constrained mobile canvas on wide web screens.
- Text and controls target WCAG AA contrast: 4.5:1 for normal text and 3:1 for large text and UI components. Never communicate state by color alone.

Inter is the planned font. Do not download it in this milestone; eventually bundle font files as application assets, never load them from the network at runtime.
