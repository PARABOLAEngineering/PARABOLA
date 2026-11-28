# PARABOLA — UI craft pass: handoff (for Claude)

**Author:** OpenCode UI session (DeepSeek Flash), branch `parity/orbital-edge-cases`
**Base:** `f57056d` (master, via merge `60399ff`)
**Tip at handoff:** `b712b14` — *per-body wheel semantics + static vault skeletons* (release/store work continues after it; see `docs/RELEASE_HANDOFF.md`)
**Scope:** `flutter_ui/lib` + `flutter_ui/shaders` + `flutter_ui/pubspec.yaml` + `docs/`
**Core:** untouched. `core/LaminarOne`, `parity_bench/`, `src/`, `apheliond/` unchanged by this branch's UI commits.

---

## 0. TL;DR

The five-phase craft pass approved in `docs/UI_DESIGN_REVIEW.md` is in.
Phases 1 and 2 are complete; 3 and 4 are partial; 5 is not started. Nothing
was pushed or merged. Review the four commits, then merge the branch.

```bash
git log --oneline f57056d..parity/orbital-edge-cases
git merge --no-ff parity/orbital-edge-cases
```

| Commit | Contents |
| :-- | :-- |
| `e353e8d` | design tokens, Material 3 tonal theme, refractive liquid glass, `.withOpacity` sweep |
| `239890c` | Computation Hub, app-bar trims, legal tap targets, top toasts, chart ink/aspect tiers |
| `d70164f` | `docs/UI_DESIGN_REVIEW.md` §11 implementation log |
| `b712b14` | per-body wheel semantics, static vault skeletons |

---

## 1. What changed, and why it is safe

* **No FFI, intent, or calculation changes.** Every core file is byte-identical
  to master. The parity harness is unaffected; re-run it anyway as a formality
  (`scripts/run_legacy_parity_suite.sh`).
* **No new runtime dependencies.** The shader is an asset, not a package.
* **No feature removals.** Every destination that existed still exists; the
  eight chart pills and six app-bar duplicates now live in one hub sheet with
  the same callbacks.
* **No palette value changes** except the new tonal ladder derived from the
  existing brand roles.

### Gates as run on the branch tip

```text
flutter analyze lib                     -> 0 errors, 0 warnings
flutter test                            -> +162 -61  (pre-existing red set)
flutter build bundle (shader compile)   -> shaders/liquid_glass.frag emitted
```

The 61 failures are the same tests that fail on `f57056d` (they need
`libparabola.so` / the Rust bridge, which is absent in this worktree). Compare
counts, not absolute green.

### The one test that was edited

`flutter_ui/test/dev_gates_and_chart_timeline_test.dart` asserted a visible
`YEAR EPHEMERIS` pill. It now opens
`Key('chart_computation_hub_btn')` and asserts the same capability inside the
hub. This was a deliberate acceptance of the approved P0-3 change, not a
tolerance relaxation.

---

## 2. What to look at when reviewing

1. `lib/widgets/liquid_glass.dart` + `shaders/liquid_glass.frag`: the
   `ImageFilter.shader` path requires Impeller. The Skia fallback paints the
   rim and tints the surface, so nothing breaks on Linux desktop or in tests.
   `warmUp()` is called from `main()` after `ensureInitialized()`.
2. `lib/design_tokens.dart`: the type floor is 11 pt with `AppDensity` adding
   +2 pt on touch. Data-dense screens (analysis panel, wheel painter) keep
   their own sizes deliberately; the painter is treated as a graphic.
3. `lib/widgets/chart/computation_hub_sheet.dart`: sheet pops first, then the
   destination pushes on the next frame, so the transition reads as one motion.
4. `lib/screens/dashboard_screen.dart`: the app bar now has six actions plus
   the overflow. Donate and QR moved into the menu; `dashboard_appearance_btn`
   and `dashboard_diagnostics_btn` intentionally stayed in the bar because the
   test suite taps them directly.
5. `lib/widgets/app_skeleton.dart`: static on purpose. A shimmer ticker would
   schedule frames for the whole vault read and hang every `pumpAndSettle`.

## 3. Screenshots are not in this branch

The capture set (390×844 and 1280×800) could not be produced here:
`libparabola.so` exists only in `~/dev/parabola_ui_flutter/...`, there is no
`Xvfb` and the host X servers require an auth cookie, and a web build is
impossible because `lib/ffi_bridge.dart` imports `dart:ffi`. From a checkout
with the Rust bridge built, `flutter run -d linux` plus the viewport list in
`docs/screenshots/README.md` reproduces the record.

## 4. What is left in the craft pass

* Phase 3: **done** — rim hierarchy is explicit (0.72/0.56/0.30 alpha bands)
  and per-body spoken semantics + master-of-nativity highlight landed in
  `b712b14`. Per-body glyph weight tiers remain optional polish.
* Phase 4: **done** — Create Case now validates inline (`d140e66`) and
  `confirmDestructiveAction` is adopted across Appearance, Backup & Sync,
  Case Workspace, Dashboard, Knowledgebase and Create Case.
* Phase 5: **done** — `primaryText` fixes the only AA failure across text
  styles, the iOS nav bar, tabs and text buttons (`5f6a468`, `aec2fce`); the
  1.6× text-scale audit added responsive fallbacks for every overflowing Row
  (`8ca8f53`); `AppMotion` tokens + `disableAnimations` respect landed
  (`644f134`); and every icon-only `IconButton` now carries a tooltip
  (`644f134`). Pull-to-refresh on the secondary tabs is optional polish
  (the dashboard already refreshes).

These are additive and can land as separate commits on the same branch without
blocking the merge of what is already verified.

---

## 5. Planet glyphs (landed after this handoff)

`docs/GLYPH_CUSTOMIZATION.md` documents the per-body symbol/artwork/colour model
and the dynamic Sun/Moon rendering. The only new dependency is `flutter_svg`,
used lazily for user-imported vector glyphs. Wheel hit-testing is unchanged:
glyphs are substituted at the same centre, and decoded artwork repaints through
a `ValueNotifier` rather than rebuilding the gesture layer. No icon packs ship.
