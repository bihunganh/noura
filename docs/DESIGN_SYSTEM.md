# Design System

## Direction

Bright, confident, contemporary mobile UI with a friendly nutrition and fitness influence. Deep navy anchors primary actions and hierarchy; green signals progress and positive selection, while restrained blue, mint, amber, and coral add energy. Layered backgrounds, organic waves, rounded icon containers, and intentional mascot/card overlap make each screen feel like one illustrated scene rather than stacked template sections. The interface should feel supportive rather than clinical or gym-aggressive. Interface copy is English.

## Tokens

| Role | Value |
|---|---|
| App background | `#F4F8FB` |
| Canvas | `#E7EEF4` |
| Primary/elevated surface | `#FFFFFF` |
| Interactive surface | `#EAF2F7` |
| Selected surface | `#DFF2EE` |
| Primary action navy | `#082B4C` |
| Pressed navy | `#061F38` |
| Secondary blue | `#2563A6` |
| Primary navy text | `#102A43` |
| Secondary text | `#526574` |
| Divider | `#D5E0E4` |
| Error | `#B42318` |
| Warning | `#A65305` |
| Success | `#167A55` |
| Restrained lime | `#78952D` |

Semantic feedback always combines color with text and an icon. Navy is the canonical primary interaction color. Green remains a success, progress, and selected-state accent; it is not the default CTA color. Metric accents distinguish calories, protein, carbohydrate, and fat with both icons and labels.

## Measurable rules

- Spacing uses a 4 px base: 4, 8, 12, 16, 24, 32, 40, and 48 px.
- Text hierarchy: hero 44/48 extra-bold; page display 34/39 bold; heading 26/32 bold; title 19/25 bold; body 16/24 or 14/21 regular; label 14/20 semibold; caption 12/17 medium.
- Buttons and inputs are at least 52 px high with 16 px horizontal padding and a 13 px radius.
- Cards use 16 px radius and 16 px internal padding. Icons are 16, 20, 24, or 32 px.
- Every pointer/touch target is at least 44 x 44 px (prefer 48 x 48 px on mobile).
- Bottom navigation has 3-5 persistent top-level destinations, labels and icons, a visible selected state, and does not appear in modal/task flows.
- Focus: 2 px blue outline. Hover: surface tint without layout shift. Pressed: darker navy plus a restrained scale/elevation response. Disabled: reduced contrast and no interaction.
- Design initially at a 390 px mobile preview width; remain usable from 320 px and center within a constrained mobile canvas on wide web screens.
- Text and controls target WCAG AA contrast: 4.5:1 for normal text and 3:1 for large text and UI components. Never communicate state by color alone.
- Motion durations are 160 ms micro, 200 ms selection, 280 ms screen, and 360 ms illustration. Canonical curves are `easeOutCubic` and `easeInOutCubic`. Reduced-motion settings settle visual transitions immediately.
- Elevation is restrained: bordered surfaces remain mostly flat, while selected cards, navigation, raised controls, and the desktop app frame may use a soft navy-tinted shadow. Avoid glow-heavy effects.
- On desktop web, center the application in a container no wider than 480 logical pixels. Narrow viewports use the full available width.

Use the platform system font stack. No font or icon dependency may be loaded from the network at runtime.

## Component behavior

- Primary and outlined buttons expose enabled, disabled, pressed, focus, and loading states without changing their outer height.
- Inputs visibly distinguish enabled, focused, error, focused-error, and disabled states.
- Cards and surfaces use one border/radius vocabulary; selection adds a primary border, selected fill, and icon treatment.
- Inline information, warning, success, and error messages provide an icon plus copy. Errors announce through a semantic live region.
- Empty, loading, and failure states share a constrained layout that remains readable with long copy and enlarged text.
- Metric summaries switch from three columns to stacked rows below a 370 px viewport or when text scaling exceeds 135%.
- Bottom navigation preserves five labeled destinations and an explicit pale-blue indicator with navy selected content. Its body uses one non-duplicating fade/vertical-shift controller, so the indexed router shell and branch state remain intact. Task and authentication flows do not show it.

## Responsive and accessibility rules

- Design at 390 px, verify at 320, 360, 390, and 412 px, and center the app in a 480 px frame on wider screens.
- Keep readable task content at or below 420 px and use scrolling where vertical space or text scaling can exceed the viewport.
- All actionable controls target at least 48 x 48 logical pixels.
- Support system text scaling without clipping, overlap, or inaccessible actions. Icons do not replace labels for core navigation or status.
- Prefer semantic labels already exposed by visible copy. Loading controls announce their label and loading value without duplicating spinner semantics.

## Mascot and branded-flow integration

- Approved transparent mascot PNGs live under `assets/mascot/`; QA contact sheets and source character sheets are not bundled.
- `NouraMascotStage` is the only mascot renderer. It uses `BoxFit.contain`, preserves source aspect ratio, bounds full-body artwork, and supports centered, leading/trailing, bust, card-overlap, deliberate bottom-crop, keyboard-compact, and cameo placements.
- Meaningful mascot appearances have concise semantic labels. Repeated or purely decorative artwork is excluded from semantics.
- `NouraSceneBackground` renders the approved scenery-only PNG mapped to each Splash-through-OTP screen with `BoxFit.cover`, a top-center focal point, no semantics, and repaint isolation. Its Flutter-painted variants remain the dependency-free fallback for application-shell surfaces that have no approved plate.
- Welcome, onboarding, authentication, OTP, and bootstrap use shared layered scenes. Cards overlap the illustration zone; mascot position, scale, and crop vary by context instead of repeating one centered stack.
- Onboarding progress animates from the previous fraction, selection cards animate border/fill/icon/indicator together, and branded routes use a short fade/shift transition without altering route guards or Back behavior.
- The initial in-app splash uses the main hero for at least 800 ms while session restoration proceeds concurrently. A slower bootstrap is never given a second fixed delay.
- The Android launch drawable uses the approved main hero on the same off-white background. Full-body art is not forced into an Android 12 masked splash-icon treatment that could crop anatomy.
- Mascot assets must never be mirrored, recolored, stretched, or tightly cropped. Text and controls remain Flutter widgets rather than being embedded in artwork.
- Full-screen mockups are visual references only and are never bundled as application screens. Archive provenance and scenic asset hashes are pinned in `docs/UI_ASSET_PROVENANCE.md`.
