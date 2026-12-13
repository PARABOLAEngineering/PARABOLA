# PARABOLA UI — Design Review & Proposed Craft Pass

**Status:** proposal, awaiting approval. Nothing in this document has been implemented.
**Scope:** `flutter_ui/` (Flutter desktop/mobile GUI). Rust core, CLI, daemon untouched.
**Reviewer frame:** Apple HIG (iOS 26 / macOS 26) and Xiaomi HyperOS craft standards: restraint, one loud element per screen, a real type ramp, 44 pt targets, motion that explains causality, and continuity between surfaces.
**Baseline measured:** 120,504 lines of Dart across 102 files (28 screens, 34 widget files, 27 routes).

---

## 1. Bottom line

The UI is **architecturally ambitious and functionally complete**, but it is still assembled *component-by-component* rather than *designed as one system*. The tell is quantitative, not aesthetic:

| Symptom | Measured today |
| :-- | --: |
| Hardcoded `fontSize:` literals | **1,318** in 66 of 86 hand-written files |
| Distinct corner radii in use | **16** (18 spellings, 2 → 999) |
| Distinct vertical gaps (`SizedBox(height:)`) | **18** values (1 → 28), led by 6/8/10/12/14 with no scale |
| `IconButton`s explicitly smaller than a 44 pt target | **24** (as small as 24 × 24) |
| Icon-only app-bar buttons on the dashboard alone | **8** |
| Ad-hoc "nav pill" buttons under the chart | **8**, set in 10 px type |

None of these is a bug. Together they are the difference between "a very good Flutter app" and "an app that feels like it shipped with the OS." Apple and Xiaomi spend their craft budget almost entirely on *these* five things: a small type ramp, a 4/8 pt spacing grid, ≤4 radii, real hit targets, and one obvious action per screen.

**Recommended plan:** one design-token pass (type, spacing, radius, motion, depth, targets), then a surgical re-layout of four surfaces (Dashboard, Chart, Case Workspace, Create Case), then polish (feedback, motion, accessibility). Roughly 5–7 focused days, no engine risk, no FFI or intent changes.

---

## 2. What is already strong — protect it

These should survive the pass untouched, and the review should not "fix" them:

- **The palette is genuinely well-built.** Every semantic colour is defined per theme (element, aspect, state), not sprinkled inline. Measured contrast in Cupertino Midnight: text 15.6:1, muted 6.6:1, secondary 9.9:1 — all comfortably AA/AAA. Only one accent fails, and only in light mode (§4.1).
- **`IosFrostedNavBar`, `IosGroupedCard`, `IosGroupedRow`** (`widgets/ios_chrome.dart`) are a real, reusable iOS chrome layer with blur, hairline borders and max-width clamping. Correct instinct; needs tokens, not replacement.
- **The wheel painter is accessible in principle** — it publishes a `semanticsBuilder` with a spoken summary plus four axis nodes (`chart_wheel_painter.dart:2759`), and there is a spoken-briefing sheet reachable from the app bar. Most charting apps do nothing here.
- **Themes are real themes** (7 palettes including Okabe–Ito colour-blind-safe and WCAG AAA), not a dark-mode toggle.
- **Compact data density is deliberate**, and for a professional astrology workstation that is correct. The goal is not "make everything huge" — it is *hierarchy plus a floor*.
- **Platform page transitions are already Cupertino** across all five targets (`theme.dart:3156`). Continuity between screens is half-solved.

---

## 3. The five P0 findings

### P0-1 — There is no type ramp; there are 1,318 type decisions

**Evidence.** `theme.dart:3108-3146` builds a `TextTheme` that sets colour, weight and tracking but **no `fontSize` at all**, so Material 3 defaults (body 14, title 16/22) apply to anything using the theme. Meanwhile call sites hardcode:

```
fontSize: 11   → 366 uses        fontSize: 12  → 236
fontSize: 13   → 106             fontSize: 10  → 106
fontSize: 10.5 →  94             fontSize: 11.5 → 85
fontSize:  9   →  25             fontSize: 8.5  → 3
```

So the *effective* UI type ramp is 8.5 → 26 px in half-point steps, and the dominant body size is **11 px** with a 10.5 px nav label. Apple's baseline body is 17 pt; Xiaomi's is 15–16 sp. At 11 px on a 2× display, secondary text is legible only because it is also high-contrast — remove either and it fails.

The wheel is also scaling text *down* to fit: 6.8 / 7.2 / 7.6 / 8.0 px on the rim (`chart_wheel_painter.dart:1447,1706,1715,2274,2361,2442,2649,2660`). Below ~9 px, glyph legibility collapses regardless of DPI.

**Benchmark.** Apple does not scale type to fit; it removes content. When a rim gets tight, iOS drops the label or changes the glyph, never the pt size. Xiaomi ships a 3-tier ramp and a "density" switch — compact on pointer, comfortable on touch — instead of per-widget sizes.

**Fix.**
1. Add a single `AppTypography` with **8 named roles** and two densities (§5.1) and make `TextTheme` carry them, so `Theme.of(context).textTheme` is the default path.
2. Migrate the six highest-traffic files first (`dashboard_screen`, `chart_view_screen`, `case_workspace_screen`, `create_case_screen`, `appearance_settings_screen`, `chart_analysis_panel`) — that alone removes ~60% of literals.
3. **Hard floor:** 11 px for tertiary labels/chips only, 12 px minimum for anything sentence-like, 13 px for reading text. Anything below 11 px is allowed **only inside `chart_wheel_painter`** and is treated as *graphic ink*, not text.
4. Rim strategy: below a threshold radius, replace shrinking labels with a **glyph + degree** compact rim, then a **glyph-only** rim, then tap-to-inspect. Never render 7 px prose.
5. Apply `FontFeature.tabularFigures()` to every numeric column (degrees, minutes, speeds, orbs). Currently only 11 places use it — in a charting app, misaligned digits are the single clearest "not native" tell.

*Effort: 1.5 days, mostly mechanical. Risk: low.*

---

### P0-2 — Hit targets are visually tuned, not legally sized

**Evidence.** 114 `IconButton`s, of which 45 set `VisualDensity.compact`, 28 override `constraints`, and **24 declare a box under 44 pt in at least one axis** (smallest 24 × 24):

```
dashboard_screen.dart:1085,1105,1127,1147,1183,1200,1219,1238   → 30 × 32
case_workspace_screen.dart:1246,1265,1278,1455                  → 30–32 × 32
chart_view_screen.dart:2585,5243,5257                           → 26 × 34, 26 × 24, 28 × 24
```

Zero places use 44. The chart's `_ActionNavBtn` pills are ~34 px tall with 10 px text. The frosted nav bar is a fixed `SizedBox(height: 58)`.

**Benchmark.** iOS: 44 × 44 pt. Material: 48 × 48 dp. Xiaomi: 44 dp. This matters most for the *destructive* and *frequent* controls — the vault lock, delete case, close inspector — which are exactly the ones shrunk to 30 px here.

**Fix.**
- Introduce `AppTapTarget`: `visual` (icon glyph, 18–24 px) vs `hit` (44 × 44 minimum on touch, 36 × 36 on pointer). Do **not** use `constraints` to shrink the target; use `padding`/`iconSize` so the *visual* stays compact and the *hit* stays legal.
- Density from platform, not per-widget: `AppDensity.of(context)` → pointer platforms get 36, touch gets 44. `VisualDensity.compact` then disappears from call sites.
- Fixed-height bars become min-height + intrinsic, so they survive text scaling (§6.3).

*Effort: 1 day. Risk: low, but visually re-tunes every app bar — needs one screenshot review.*

---

### P0-3 — Navigation is a launcher menu wearing a nav bar

**Evidence.** The chart screen is the product's hero surface, and it carries **four competing navigation systems at once**:

1. up to **11** app-bar controls (`_buildAppBarActions`, 2628–3184): language toggle, revert-to-start, **6** icon-only `_barIconBtn`s, **2** `PopupMenuButton` overflow menus, and a loading spinner — many gated by feature flags;
2. a 40 px "utility strip" (`_buildEmbeddedUtilityStrip`, 3186);
3. **8** `_ActionNavBtn` pills in 3 stacked rows, labelled `ZR`, `DASHAS`, `ACG`, `LUNATIONS`, `PLANETARIUM`, `YEAR EPHEMERIS`, … at **10 px / w700 / 0.6 tracking** (`chart_settings_sheet.dart:583`);
4. a timeline dock chip row (`_TimelineDockChip`).

The dashboard app bar separately holds logo + title + **8** icon buttons (lock, appearance, donate, search, cast, …). The bottom nav has 4 items but the Knowledge tab adds sub-tabs and a FAB that changes identity per tab.

This directly contradicts the project's own doctrine — `docs/ADVANCED_UI_ARCHITECTURE.md` §3: *"Rather than bloating bottom navigation or app bars with 20+ icons, expose one compact `Advanced Analysis` hub."* The doctrine is right; the code hasn't followed it.

**Benchmark.** iOS Photos, Apple Music, Xiaomi Weather: one primary action, one overflow, everything else behind a labelled hub with icons *and* one-line descriptions. A 10 px uppercase pill row reads as a debug toolbar, not an app.

**Fix.**
- Chart: keep **≤3** app-bar actions (back, a11y briefing/overflow anchor, export) and move ZR / Dashas / ACG / Lunations / Planetarium / Year Ephemeris / Research Lab / Advanced Analysis into **one** `Computation Hub` sheet — a 2-column grid of icon + title + one-line subtitle + "recently used" ordering. Removes 8 pills and ~5 app-bar icons from the hero surface.
- Dashboard: collapse app-bar actions to **one** overflow; put Vault, Appearance, Donate, Backup in Settings (they are settings). Keep one search affordance (it already exists as `UniversalSearchSheet`).
- Bottom nav: keep 4 tabs; **do not** add a 5th for Knowledge sub-tabs — use a segmented control *inside* the tab (already present as `SegmentedButton`), which is correct.

*Effort: 1.5 days. Risk: medium — touches routes but not logic; every destination keeps its existing screen.*

---

### P0-4 — Feedback vocabulary is flat: 72 snackbars and 69 dialogs

**Evidence.** `showSnackBar` × **72**, `showDialog`/`AlertDialog` × **69**, `showModalBottomSheet` × **24**, `CircularProgressIndicator` × **31**, `RefreshIndicator` × **1**.

Consequences that a user actually feels:
- A failed "save case" and a routine "copied to clipboard" both produce the same bottom snackbar, in the same place, for the same duration.
- Irreversible actions (delete case, wipe vault) and reversible ones share the `AlertDialog` shell, so the destructive one doesn't *look* different.
- There is no pull-to-refresh on the case list (one `RefreshIndicator` in the whole app), which is the most practised iOS gesture there is.

**Benchmark.** Apple's rule is blunt: **alerts only for destructive or irreversible, sheets for tasks, inline for validation.** Xiaomi adds a top-anchored, swipe-dismissable toast for optimistic results. Neither uses a bottom snackbar for errors.

**Fix.**
- `AppFeedback.toast(kind: info|success|warning|error)` — top-anchored under the app bar, 3.5 s, swipe-up to dismiss, icon + one line, tap to expand detail. Replaces the 72 snackbars over time (start with the 20 in `case_workspace_screen`).
- One `confirmDestructive()` component: red-tinted primary button, explicit object name in the title ("Delete **Renaissance Rome**?"), cancel as the default focus.
- Errors that belong to a field (bad date, unknown city) go **inline under the field**, not into a global toast.
- Sheet radius/motion unified (§5.4), `isScrollControlled: true` + drag handle on all 24 sheets.

*Effort: 1 day. Risk: low.*

---

### P0-5 — The wheel's visual hierarchy is inverted

**Evidence.** In `chart_wheel_painter.dart`:
- Orbit/ring strokes are `0.85`/`0.9`/`0.75` logical px (`:826,887,904,958,1047,1102`) — i.e. **aspect lines and structural rings have nearly identical weight**, so the grid competes with the data.
- The theme's `border` is `#38383A` on `#1C1C1E` = **1.45:1** (`#D1D1D6` on white = 1.52:1). Fine for Apple-style hairline separators between *rows*, but here it draws the primary structural geometry of the chart.
- Text on the rim is 6.8–13.5 px scaled by `s`, so the busiest region (labels) is the least legible.

**Benchmark.** A chart should read in this order: **bodies/glyphs → aspect chords → aspect table → rings → decans**. Apple's Depth Effect and Xiaomi's layered glass both encode this as *fewer, thicker, brighter strokes for what matters, and near-invisible structure for what doesn't*.

**Fix.**
- Three stroke tiers: `structure` 1.0 px at 2.2:1 minimum, `grid` 0.75 px at 1.6:1, `data` 1.5–2.0 px at ≥4.5:1.
- Width the aspect chords by orb tightness (exact → 2.0 px, wide → 0.9 px) instead of a single width, and dim by orb in the same pass. One change, large perceived-quality gain.
- Glyphs get a 1 px contrast halo (dark themes) so they survive on top of aspect lines.
- Ring/decan text has a *minimum legible* size (§ P0-1 item 4) and a fallback tier.

*Effort: 1 day. Risk: medium — painter is 2,852 lines; changes must be gated behind the parity screenshot checks.*

---

## 4. P1 findings

### 4.1 One accent fails AA — and only in light mode

Measured in Cupertino Daylight:

| Pair | Ratio | Verdict |
| :-- | --: | :-- |
| `primary` `#007AFF` on `#FFFFFF` | **4.02:1** | fails AA 4.5 for text |
| `primary` on `#F2F2F7` | **3.60:1** | fails AA |
| `secondary` `#0066CC` on white | 5.57:1 | passes |
| `text` / `textMuted` | 15.6 / 6.6:1 | passes AAA |

`#007AFF` is used as *active-tab label* and pill-text colour (`IosFrostedNavBar` active colour = `p.isDark ? p.secondary : p.primary`; `_ActionNavBtn` uses `AppTheme.secondary`). In light mode that means 10 px text at 3.6–4.0:1.

**Fix:** keep `#007AFF` for fills, icons and indicators (non-text, 3:1 rule) and introduce `primaryText` = `#0057C8`-ish (≈5.1:1) for any coloured *text*. One token, one rule: **accent colour ≠ accent text colour in light mode.** This is exactly what Apple does with systemBlue.

### 4.2 Chrome and content share one colour vocabulary

`gold`, `warning`, `error`, `success`, `secondary`, plus 4 element colours and 6 aspect colours are all reachable from `AppTheme` anywhere. On a chart screen you can easily have 11 accent colours visible at once. Apple tops out at 2–3; Xiaomi at 1 accent + status colours.

**Fix:** split tokens into **`AppTheme.chrome`** (primary, secondary, muted, surface, divider) and **`AppTheme.ink`** (element/aspect/data colours). Rule: chrome surfaces may only use `chrome.*`; `ink.*` may appear only inside chart painters and data tables. Enforce with a one-line grep in CI.

### 4.3 No continuity between surfaces

Only **6** `Animated*`/`Hero` usages app-wide. Tapping a case card → Case Workspace → Chart is three hard cuts. Apple's feel is *almost entirely* shared-element continuity; Xiaomi ships "shared container transform" as a system transition.

**Fix (cheap, high yield):** `Hero` on the case title + card container from Dashboard → Case Workspace; `AnimatedSwitcher` (200 ms, `easeOutCubic`) when the inspector panel opens/closes and when the analysis tab changes; keep the existing Cupertino page transitions. Do **not** add a global custom transition system.

### 4.4 Perceived performance: blank flashes instead of skeletons

31 spinners, 3 shimmer usages, 1 pull-to-refresh. On a desktop with DE441-sized computes, the first chart open is the app's only real latency. Apple's answer is *never show an empty frame*: keep the previous chart, overlay a progress shimmer on the changed region.

**Fix:** (a) keep stale content + `LinearProgressIndicator` at 2 px under the app bar; (b) skeleton rows for the case list and the Here & Now banner on first load; (c) `RefreshIndicator` on the case list and the Knowledge list (iOS muscle memory); (d) optimistic insert for a newly created case.

### 4.5 Motion has no specification

Durations in the code: 50, 140, 150, 160, 170, 180, 200, 220, 350, 420, 450, 500, 650, 1700 ms; three curves (`easeOutCubic`, `easeInOutCubic`, `easeOutBack`). Some of this is chart settling (fine), but the chrome has no shared rhythm.

**Fix:** three motion tokens — `fast 120 ms` (press/selection), `base 200 ms` (state change, sheet content), `enter 320 ms` (screen/sheet in) — one curve family (`easeOutCubic` for in, `easeInOutCubic` for reversible). Springs only for drag release. `reduceMotion` then has 3 obvious places to short-circuit instead of the current 3 ad-hoc guards.

---

## 5. The token layer to adopt

Proposed new file: `flutter_ui/lib/design_tokens.dart` (re-exported from `theme.dart` so call sites keep one import).

### 5.1 Type roles (two densities)

| Role | Pointer | Touch | Weight | Tracking | Used for |
| :-- | --: | --: | --: | --: | :-- |
| `display` | 28 | 32 | 700 | -0.6 | Here & Now hero numerals, big degrees |
| `title` | 17 | 20 | 600 | -0.2 | screen title, card title |
| `headline` | 15 | 17 | 600 | -0.1 | planet name, row title, section head |
| `body` | 13 | 15 | 400 | 0 | notes, descriptions, narration |
| `caption` | 12 | 13 | 500 | 0 | dates, places, metadata |
| `micro` | 11 | 12 | 600 | +0.3 | chips, badges, tab labels (never prose) |
| `data` | 13 | 15 | 500 | 0 | degree/minute/speed columns — **tabular figures** |
| `mono` | 12 | 13 | 500 | 0 | hacker theme, raw diagnostics |

Rules: 8 roles, no exceptions. Minimum 11 px. `data` always `FontFeature.tabularFigures()`.

### 5.2 Spacing — 4 pt grid

`xs 4`, `sm 8`, `md 12`, `lg 16`, `xl 24`, `xxl 32`. Gaps of `2` and `6` allowed **only** inside icon/label pairs. Current top gaps (6, 8, 10, 12, 14) become 6→`xs/sm`, 10→`md`, 14→`md/lg`.

### 5.3 Radius — four, by role

| Token | Value | Applies to |
| :-- | --: | :-- |
| `radius.control` | 8 | inputs, small buttons |
| `radius.chip` | 10 | chips, badges, inner rows |
| `radius.card` | 16 | cards, grouped sections, panels — matches `palette.cornerRadius` |
| `radius.sheet` | 20 | sheets, dialogs, nav bar highlight |

Pills stay `999`. Retire 2, 4, 5, 6, 7, 9, 11, 18, 24, and the duplicated `16.0`/`8.0` spellings. The 70 existing `14`s fold into `radius.card` (a 2 px delta that cannot change layout).

### 5.4 Depth & motion

- Elevation: `0` flat cards on dark (border does the work), `6` FAB, `12` sheets, `24` dialogs. Today the FAB is `elevation: 10` with a **32 px** icon — Xiaomi's is 6 dp / 24 dp. Fix to 6 / 24, FAB inset 16 from the nav bar.
- Bar heights: `56` app bar, `64` nav bar (touch), `48` tool strip — all *min*-heights.
- Blur: `18` default, `26` liquid glass (already the case) — keep.

---

## 6. Accessibility — the real gaps

### 6.1 Semantics coverage is thin where it matters

**38** `Semantics(...)` wrappers, **0** `semanticsLabel`, **0** `MergeSemantics`/`ExcludeSemantics`, across 26 `CustomPaint`s and 114 icon buttons. The wheel publishes four axis nodes plus a summary; the **bodies themselves are not individually focusable**, so a VoiceOver user cannot walk the wheel planet by planet — they must fall back to the Planet tab. That's acceptable *only if* the spoken briefing is discoverable, and today it is a `record_voice_over` icon in an 8-icon app bar with the tooltip "Spoken Chart Briefing & Clock-Face Wheel".

**Fix:** (a) every icon-only button gets `tooltip` **and** `Semantics(label:)`; (b) `ExcludeSemantics` around decorative painter layers so swipes don't land on nothing; (c) per-body semantics nodes on the wheel (planet, glyph, sign, degree, retrograde) — the painter already has the layout maths, and they can be `Rect`s that need not be visible; (d) promote the briefing to the hub, not the app bar.

### 6.2 Dynamic type is a global linear multiplier over fixed-height chrome

`main.dart:397-403` wraps the whole app in `TextScaler.linear(a11y.largeTextScale)` clamped 0.85–2.0. That is the *wrong* mechanism (Apple uses per-role size categories and reflows), and with a fixed 58 px nav bar, 40 px tool strip, and 32 px icon constraints, a 2.0× scale **clips and ellipsises** rather than reflows. The nav label is `maxLines: 1` + `overflow: ellipsis` at 10.5 px → at 2× it truncates to "Knowle…".

**Fix:** minimum viable — convert every fixed-height bar to `minHeight` + `IntrinsicHeight`, allow nav labels 2 lines at large scales, and clamp the app-level scaler to `1.0–1.6` with a per-role bump instead of one global multiplier. Then test the four key screens at 1.6×.

### 6.3 Reduce-motion is honoured in three places only

`chart_view_screen.dart:2359,2408,2414,2435,2440` (wheel settle/drag) — and nowhere else. Once motion tokens exist, wire `reduceMotion` into one `AppMotion.respect(context, duration)` helper so every new animation inherits it.

---

## 7. Screen-by-screen prescriptions

| Screen | Today | Proposed |
| :-- | :-- | :-- |
| **Dashboard** | 8 app-bar icons; Here & Now banner competes with the case list; search + filter chips + FAB all on one axis | 1 app-bar action + overflow; banner becomes a `display`-type hero card with 3 facts (Moon phase, void-of-course, next ingress) and a single "Open sky" affordance; case list gets 12 px `caption` metadata, 44 px row height, `RefreshIndicator`, skeleton on first load |
| **Case Workspace** | tab bar + `ListView.separated` + 4 app-bar icons | keep tabs; add `Hero` from the case card; empty tab states get illustration + one sentence + one button (no dead ends); 44 px list rows |
| **Chart** | 8 pills + ~11 app-bar controls + strip + dock, all on the hero surface | 3 app-bar actions, one Computation Hub sheet, wheel gets the §P0-5 hierarchy, inspector as a 200 ms `AnimatedSwitcher` side panel on desktop / bottom sheet on phone |
| **Create Case** | single-column `SingleChildScrollView` under 24 px padding, 11–13 px labels | grouped iOS-style sections (`IosGroupedCard`): *When / Where / What*; date & time in one 2-up row with tabular figures; validation inline under each field; sticky primary button (`SafeArea` + full-width on touch) |
| **Appearance** | 4 `TabBar` tabs, "Custom Theme" is a pixel-level editor with 11 px controls | keep — this is a power surface; just move to tokens and make the WCAG audit read as a *status row* (pass/fail chip), not a wall of numbers |
| **Settings** | developer flags inline with user flags | split "Developer" behind a disclosure row (already gated by `developerOptionsEnabled`), so standard users see a 6-row screen |
| **Vault lock** | unknown polish | treat as a first-run moment: single field, no chrome, auto-focus, biometric/`kSecAccessControl` affordance, 4-digit/ passphrase dots at `display` size |
| **Search sheet** | `showModalBottomSheet`, results list | add `⌘/Ctrl+K` binding, recent + pinned sections before typing, `AutofillHints` off, results as 44 px rows with feature glyphs |

## 8. Sequencing & risk

| Phase | Work | Days | Risk |
| :-- | :-- | --: | :-- |
| **1. Tokens** | `design_tokens.dart`, `TextTheme` wired, spacing/radius/motion/depth/target tokens; migrate 6 hot files | 2 | low |
| **2. Chrome** | app-bar trim, Computation Hub, dashboard overflow, target sizes, bar min-heights | 1.5 | medium (routes) |
| **3. Chart craft** | stroke tiers, orb-weighted chords, rim tiering, body semantics | 1.5 | medium (painter) |
| **4. Feedback** | toast + destructive confirm + inline validation + pull-to-refresh + skeletons | 1 | low |
| **5. A11y & polish** | semantics sweep, 1.6× audit, motion tokens, Hero/AnimatedSwitcher | 1 | low |

Guardrails: no FFI/intent changes; no new dependencies; keep the parity harness green (it does not exercise UI); screenshot each phase at 390×844 and 1280×800 (the `docs/screenshots/README.md` list already specifies these viewports, so the capture set doubles as the acceptance record).

**The one thing that could go wrong:** density is a product decision, not a design one. Raising 11 px → 13 px in a professional tool that shows 40 rows at once costs vertical space. That is why §5.1 proposes **two densities** and why phase 1 needs your sign-off on the resulting row counts before phases 2–5 land.

## 9. Decisions I need from you

1. **Density default** — approve two-density (compact on pointer, comfortable on touch), or keep one dense density everywhere?
2. **Type floor** — approve the 11 px hard floor (with wheel-as-graphic exception), or hold at the current 9 px for chips?
3. **Chart navigation** — approve collapsing the 8 pills + app-bar actions into one Computation Hub sheet (biggest visible change)?
4. **Feedback** — approve replacing bottom snackbars with top toasts, and splitting destructive confirms into their own component?
5. **Accent text token** — approve adding `primaryText` for light mode (fixes the only AA failure)?
6. **Scope** — do phases 1–5 in one branch, or phase 1 only first for a screenshot review?

## 10. Explicitly out of scope

- Rust core, CLI, daemon, FFI, intent bus: **untouched**.
- `theme.dart` palette *values*: unchanged except the one added light-mode text token.
- Chart mathematics, house systems, ayanamsa: untouched.
- Claude's active checkout: no writes there; all work lands as commits on this branch, mergeable by review.
- Feature additions or removals: this is a craft pass, not a feature pass. Every destination that exists today still exists afterwards.

## 11. Implementation log (branch `parity/orbital-edge-cases`)

Landing incrementally so each phase is reviewable on its own. Gates after every
commit: `flutter analyze lib` = 0 errors / 0 warnings; `flutter test` at or
above the pre-existing baseline (`+161 -62`, i.e. 62 already-broken tests).

### Phase 1 — tokens and theme — **done** (`e353e8d`)

- `lib/design_tokens.dart`: 8 type roles (display/title/headline/body/caption/
  micro/data/mono), 4 pt spacing grid, 4 radii by role + pill, `AppDepth`,
  `AppBarMetrics`, `AppMotion`, `AppDensity` (44 pt touch / 36 pt pointer).
- `lib/theme.dart`: `ColorScheme.fromSeed` pinned to the house brand roles, a
  full tonal ladder (`toneLowest…toneHighest`), explicit compact `TextTheme`
  (body 13, title 17), `cardGradient` / `panelGradient` / `heroGradient`,
  `shadowSoft` / `shadowRaised`, `cardBorderSide`.
- Dialogs use `AppRadius.sheetBorder`, inputs use `AppRadius.control`.

### Liquid Glass — **done** (`e353e8d`)

- `shaders/liquid_glass.frag`: SDF rounded-rect refraction with chromatic
  dispersion, tint, specular sweep, diagonal sheen and a bottom inner shadow.
- `lib/widgets/liquid_glass.dart`: `LiquidGlassSurface` with a program cache,
  `ImageFilter.compose(blur, shader)` on Impeller, painted-rim fallback on
  Skia / widget tests, `animateSheen` gated by reduce-motion, and a startup
  `warmUp()` so the first glass frame is not un-refracted.
- Applied to the bottom nav bar, wheel frame, `AstroSectionCard`, grouped
  cards, the search sheet, the dashboard hero and the chart settings sheet.
- Verified compiling: `flutter build bundle` emits
  `build/flutter_assets/shaders/liquid_glass.frag`.

### Phase 2 — chrome — **done** (`239890c`)

- Eight 10 pt chart pills + duplicate app-bar actions → one `Computation Hub`
  card (`chart_computation_hub_btn`) opening a sheet with icons, one-line
  descriptions and two columns above 560 pt. It sits directly below the wheel.
- Dashboard app bar: 10 buttons at 30×32 → six 40 pt actions with 48 pt padded
  hit regions; Donate and QR moved into the existing overflow menu.
- Chart app bar: revert-start is an icon at every width (it used to be a
  `TextButton` eating ~90 pt); Techniques and More are 40 pt; `_barIconBtn`
  meets the 44 pt target.
- Every remaining app-bar `IconButton` in ACG, Case Workspace, Planetarium and
  the cast sheet now uses `MaterialTapTargetSize.padded`; dense inline actions
  (timeline dock, analysis panel, KB factoids, support sheet) moved from
  26–32 pt to 36 pt.
- Bottom nav: `AppBarMetrics.navBar` minimum height (grows with large text),
  gradient/specular active pill, selected-state semantics.

### Phase 3 — chart craft — **done**

- Structural ink (`_structureInk`) replaces `AppTheme.border` for rings, ticks
  and grids: ~2.2:1 instead of ~1.45:1 on dark, so geometry reads without
  shouting.
- Aspect chords now have a wider three-tier ramp (0.88/0.52/0.18 alpha,
  1.8/1.25/0.72 pt) instead of 0.72/0.45/0.24 and 1.45/1.05/0.80.
- Rim hierarchy is explicit: outer zodiac boundary 0.72 alpha / 1.25 pt,
  band separators 0.56/0.9, division ticks 0.30–0.65/0.65–0.95, detail arcs
  0.14–0.34. Per-body spoken semantics + master-of-nativity highlight landed in
  `b712b14`.

### Phase 4 — feedback — **done**

- `widgets/app_feedback.dart`: top-anchored toast (success/warning/error/info),
  swipe-up dismiss, optional action, reduce-motion aware. The dashboard's
  attach/delete/undo messages now use it.
- `widgets/app_skeleton.dart`: static skeleton cards replace the full-screen
  spinner while the vault is read (static on purpose — a shimmer ticker would
  schedule frames for the whole read and hang `pumpAndSettle` in tests).
- `confirmDestructiveAction` is adopted across Appearance, Backup & Sync,
  Case Workspace, Dashboard, the Knowledgebase sheet and Create Case.
- Create Case validates inline (`d140e66`): the date field validates as you
  type, the location field reports unresolved places under the input, and the
  save path focuses the offending field instead of firing a bottom snackbar.

### Phase 5 — a11y & polish — **partial**

- `primaryText` (`5f6a468`) resolves the only AA failure: light accents clear
  the 3:1 non-text rule but not 4.5:1 as text, so all 62 coloured `TextStyle`
  labels — plus the iOS tab bar and text-button themes — now use a darkened
  text accent while fills and icons keep the brighter tone. A regression test
  checks ≥4.5:1 on every builtin light theme.
- 1.6× text-scale audit: `test/text_scale_audit_test.dart` lays out Create
  Case, Dashboard and Chart View at 360×844 with 1.6× text; the four Rows that
  overflowed (case-type chips, house-system dropdown, zodiac chips, step
  controls, KB link pills, quick-settings bar) now wrap or ellipsize.
- Motion tokens: `AppMotion` (120/200/320 ms with `respect(reduceMotion, …)`)
  replaces the ad-hoc 140–180 ms durations in wheel chrome, the winding overlay,
  QR theme pills, varga rows and inspector steps. The wheel pulse and drag
  settle read `MediaQuery.disableAnimations`; `test/reduce_motion_test.dart`
  pins the contract.
- Screen-reader sweep: all 20 icon-only `IconButton`s that had no tooltip now
  carry one (close/dismiss, delete, copy, search, harmonic ±, disconnect cast,
  remove attachment, clear location), so they have an accessible name on
  talkback and desktop hover alike.
- Remaining: pull-to-refresh on the remaining tabs.

### Screenshots

The review asked for a 390×844 / 1280×800 capture per phase. This worktree
cannot capture them: `libparabola.so` lives only in Claude's checkout, there is
no `Xvfb`/auth-cookie X server available, and a web build is impossible because
`lib/ffi_bridge.dart` imports `dart:ffi`. The phase record is therefore the
commit messages plus the widget tests above; run `flutter run -d linux` from a
checkout with the Rust bridge built and the same shot list applies.
