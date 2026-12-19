# RideX Strict UI/UX Fidelity Rules

These rules are mandatory for all Rider, Driver, and Admin UI work in RideX. Passing functional tests is insufficient when visual fidelity diverges from the approved design.

## 1. Source of Truth

- **Approved prototype checkpoint**: `4badc883599cb092c8fce4782f16a975bceccf98`
- **Primary artifacts**: Final approved screenshots under `ui-lab/screenshots/final-qa-21/` (and role-specific final folders under `ui-lab/screenshots/`), plus the original HTML, CSS (`ui-lab/heritage-review.css`), JavaScript (`ui-lab/heritage-review.js`), SVG illustrations, and token files under `ui-lab/`.
- Retrieve prototype files via `git show 4badc883599cb092c8fce4782f16a975bceccf98:<path>` without switching branches or disturbing the working tree.
- Always inspect the actual CSS, HTML/JS structure, and SVG paths before coding a screen — never estimate values solely from screenshots.

## 2. Strict Visual Fidelity

Every implemented screen must faithfully reproduce the approved prototype's:

- Component hierarchy, layout, and proportions (including map-to-sheet ratios)
- Typography, font sizes, font weights, letter-spacing, and line heights
- Exact Light and Dark color tokens (`#F8F5F0`, `#FFFFFF`, `#242233`, `#686578`, `#E4E0EB`, `#EEECFF`, `#625BF6`, `#21999F`, `#D3574D` / `#19162B`, `#231F3D`, `#F8F5F0`, `#BDB9CF`, `#3C365C`, `#312B5C`, `#7C76FF`, `#66D0D5`, `#FF8F83`)
- Padding, margins, gaps, border radii, border widths, shadows, and elevation
- Icons, icon stroke widths, illustrations, avatars, and vehicle assets
- Button dimensions, pill radii, and enabled/disabled/selected states
- Map styling, route rendering, markers, and independent GPS/driver indicators
- Animations, transitions, and English LTR / Arabic RTL mirroring

### Prohibited Shortcuts

- Do **not** substitute generic Material icons, default `CircleAvatar` icons, or simplified linework when they materially differ from the approved SVG illustrations or prototype components.
- Translate original CSS and SVG assets into reusable native Flutter components (`flutter_svg` or faithful `CustomPainter` / vector widgets) rather than rough approximations.
- Do **not** embed screenshots as interactive screen backgrounds or render HTML inside a WebView.
- Do **not** introduce unapproved layout elements, extra bottom banners, or unapproved design changes.
- Justified adaptations for Android safe areas, accessibility (2x text scaling), or real backend data constraints must be explicitly reported.

## 3. Real Application & Backend Preservation

- Reuse existing Riverpod providers, controllers, repositories, Supabase integrations, RLS authorization boundaries, fare records, and GoRouter routes.
- Ensure Heritage presentation components are used by actual production/canonical routes as well as demo routes, without weakening security boundaries or replacing persisted records with session-only state.
- Never fabricate driver coordinates, driver movement, ETAs, payment confirmations, receipts, or persisted ratings in production.
- Never allow riders to perform driver-only trip transitions.
- Never fabricate Call, Message, or Safety backend services; report unsupported backend capabilities explicitly.
- Preserve pinch-to-zoom and map dragging without `+`/`−` zoom buttons.

## 4. Mandatory Rendering Quality & Anti-Aliasing

Every Rider, Driver, and Admin screen must meet professional native Flutter rendering quality alongside visual fidelity and functional correctness:

- **Resolution-independent vectors**: Render brand marks, illustrations, icons, vehicles, and map fallbacks using `flutter_svg` (preserving original `viewBox` and aspect ratios) or properly anti-aliased `CustomPainter` / native Flutter vector widgets.
- **No screenshot-cropped assets**: Never crop illustrations from prototype screenshots or upscale low-resolution rasters to create application assets.
- **Smooth anti-aliased curves and outlines**: Enable `Paint.isAntiAlias`, use `StrokeCap.round` and `StrokeJoin.round` on curved and joined paths, and use `Clip.antiAlias` for curved clips (`ClipOval`, `ClipRRect`, `ClipPath`). Do not add excessive blur to hide jagged edges.
- **Uniform aspect scaling**: Map and illustration painters must preserve aspect ratio (e.g., uniform `scale` transform) rather than non-uniform `sx`/`sy` distortion across phone aspect ratios.
- **DPR-aware map markers**: Generate custom Google Maps `BitmapDescriptor` markers at `logicalSize * devicePixelRatio` (with `imagePixelRatio: dpr`) so markers stay sharp at `1×`, `2×`, `2.625×`, and `3×` displays.
- **High-quality image filtering**: Use `FilterQuality.high` and `isAntiAlias: true` when rendering real photos or necessary raster assets.
- **Crisp typography & consistent stroke thickness**: Use native Flutter fonts (`PlusJakartaSans` / `IBMPlexSansArabic`) and consistent icon stroke weights across Light, Dark, English, and Arabic RTL.
- **Native-resolution screenshot verification**: Always verify emulator captures at the device's native resolution and density (never with a downscaled `1.0×` `wm size`/`wm density` override).

## 5. Mandatory Visual Verification & Consistency Audit Gate (Every Batch)

Before claiming any screen or batch is ready for commit or moving to the next batch, perform a full visual fidelity and cross-screen consistency audit:

1. **Retrieve approved sources**: Retrieve the exact approved reference screenshot(s), original HTML/CSS/JS, SVG assets, and tokens from checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`.
2. **Cross-screen consistency**: Compare the new batch against previously approved native Flutter batches and reuse shared tokens (e.g., `HeritageHomePalette`) and components rather than duplicating palettes or creating divergent styles.
3. **Native-resolution emulator captures**: Capture actual Android emulator screenshots at native `1080×2400 @ 420 dpi` (confirming `wm size` and `wm density` have no overrides) after all route transitions and loading states have completely settled.
4. **Full theme, locale & state coverage**: Verify every primary screen in **Light English**, **Dark English**, **Light Arabic RTL**, and **Dark Arabic RTL**, plus key states (empty, error recovery, loading, cancelled/alternate states, expanded panels, and actual rendered PDF/document previews where applicable).
5. **Standardized side-by-side comparison & crops**: Present comparisons with explicit labels (`LEFT: Original Approved UI/UX Reference` vs. `RIGHT: Current Native Flutter Implementation`), standalone native-resolution screenshots, and enlarged rendering-quality crops to catch jagged curves, misaligned icons, or clipping.
6. **Functional & data-honesty check**: Distinguish estimated/locked route metrics and quoted fare breakdowns from actual measured metrics and verified final charges; never fabricate missing backend data.
7. **Fix before reporting**: Correct every identifiable visual or localization discrepancy, recapture affected screens, and re-verify before presenting for approval.
8. **Honest sign-off**: Report remaining justified differences and backend limitations explicitly; never claim visual fidelity without side-by-side native evidence, and wait for explicit user approval before committing.
