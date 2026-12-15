# PARABOLA — Core Parity & Release TODO (OpenCode ⇄ Claude ⇄ User)

**Created:** 2026-11-27, alongside branch `parity/orbital-edge-cases` (`b182ff1`)  
**Companion:** `docs/PARITY_ORBITAL_HANDOFF.md`  
**Source of product asks:** the user's Gemini/Antigravity session history for
`parabola_ui_flutter` (recent directives, in chronological order).

Legend: **P0** = blocks the backend switch / release · **P1** = next milestone ·
**P2** = later. Owner: **[core]** = OpenCode parity work · **[app]** = Claude /
Flutter + daemon · **[user]** = decision needed.

---

## A. Immediate core follow-ups (branch `parity/orbital-edge-cases`)

| # | Pri | Owner | Item | Definition of done |
|---|---|---|---|---|
| A1 | **Done** | [core] | ~~Reconcile with master~~ — merged in `60399ff`; kept this branch's clean-room houses/refraction, ported master's co-latitude auxiliary-point fix, Gauquelin polar zeros, Sunshine `ascmc[9]` round-trip, and the ARMC speed constant. | Merge done **and** full harness re-run shows 0 failures, 0 warnings |
| A2 | **P0** | [core] | **Restore the speed bar** — *measured closed on this branch*: planets 15–17× faster than old Laminar One on rotating epochs, houses at parity (Krusinski faster, Placidus/APC 5–10% slower). Remaining headroom: Placidus Newton solve. | Committed: `parity_bench/findings/2026-11-27-speed.md` + `parity_bench/speed_probe.rs`; no regression against old |
| A3 | **Decided** | [core] | **Analytic apparent velocity — reclassified as optimisation-only, not accuracy.** The `dt=0.01 d` central difference is *more* accurate than the legacy analytic speed, which omits a light–time/aberration derivative term (up to ~6e-5 AU/d, growing with heliocentric distance; see `PROVENANCE.md` §"Accepted differences" and `PARITY_ORBITAL_HANDOFF.md` §4 entry 9). An exact derivative therefore cannot make the 9 UTC/XYZ-speed comparisons against the legacy build disappear — the difference is the legacy convention, not ours. Replacing the FD would only shorten the `SEFLG_SPEED` hot path (2 extra evaluations ≈ 3× on speed-requesting calls); it was evaluated and deferred because the current code is already at 15–17× the old engine on rotating epochs. Revisit only if the speed path becomes the profile bottleneck. | Documented decision + no regression; **no code change** |
| A4 | **Done** | [core] | ~~**Harness suite filter** + quiet mode.~~ `PARABOLA_SUITE=2` or `PARABOLA_SUITE=2,4` runs only the named suites (verified: Suite 6 in 0.016 s); `PARABOLA_QUIET=1` hides per-case accepted lines. JSON output is still on the wish list. | Single-suite run <15 s; full report still default |
| A5 | **Partial** | [core] | **CI parity gate.** In-repo CI already builds the core and runs every workspace test (including the new Horizons gate) via `scripts/run_legacy_parity_suite.sh`. The legacy-dlsym harness (`edge_case_parity.rs`) still needs `libold_laminar.so`, which is deliberately not shipped, so it remains a local release gate. | `scripts/verify_release_readiness.sh` + CI green; legacy harness run documented locally |
| A6 | **P1** | [core] | **Benchmark regression gate** (planets, houses, rise/set, eclipse search) with thresholds tied to old Laminar One. | PR fails if throughput regresses >10% |
| A7 | **Partial** | [core] | **Independent reference corpus — landed for 1850–2050.** `tests/horizons_reference_test.rs` compares 180 TT + 180 UT vectors (15 bodies incl. Ceres–Vesta, apparent equatorial + ecliptic + distance) and is wired into the CI workspace run; results in `docs/ASTRONOMICAL_VALIDATION.md` §8. Remaining: deep-time (±1000, −3000) Horizons epochs, and SOFA-vector checks for frames/ΔT. | Gate green; deviations documented |
| A8 | **Done** | [core] | **ΔT provenance & uncertainty**: `laminar_one::time::deltat_provenance[_current]` returns `{seconds, source, uncertainty_sec}`, and every `FullChartAnalysis` now carries `deltatSec`, `deltatUncertaintySec`, `deltatSource`, `jdTT` (camelCase on the wire) so the GUI/CLI can flag deep-time charts instead of silently trusting a modelled ΔT. Documented in `docs/ASTRONOMICAL_VALIDATION.md` §10. | API field + doc entry; no silent model choice |
| A9 | **P2** | [core] | **Ephemeris data policy**: either port the legacy `.se1` asteroid/Moon states for bit-parity tests, or keep DE441 and make the accepted classes permanent policy. **Recommendation: keep DE441** (more accurate). | Written decision in `docs/ASTRONOMICAL_VALIDATION.md` |
| A10 | **P2** | [core] | Expose the accepted-difference report in the CLI/daemon diagnostics (so users/scripts can see "why 0.17″"). | `laminar parity report` intent |

---

## B. Licensing / "clean-room" (P0 decision)

| # | Pri | Owner | Item |
|---|---|---|---|
| B1 | **P0** | [user] | **Licence path — decided: (b) independent reimplementation**, so the core is PARABOLA's own expression under the chosen permissive licence. Every module now has a provenance entry (see `docs/PROVENANCE.md`). |
| B2 | **P0** | [core]/[app] | Keep `THIRD_PARTY_NOTICES.md`, `NOTICE`, and `docs/PROVENANCE.md` in sync with the code; no module is called clean until its *expression* is original (numeric tables and published coefficients are data). |
| B3 | P1 | [app] | Keep the About/credits screen listing the data sources (JPL DE441, IERS/USNO, Moshier permission) even though the code expression is ours. |
| B4 | **Done** | [core] | ~~Track each literal port and replace it module by module.~~ All queued ports were replaced; the harness was the oracle throughout. |

Note: the legacy-compatible constant/function names (`swe_*`, `SE_*`) are retained
deliberately as the interoperability ABI that the parity harness dlsyms; every
PARABOLA-owned identifier and every user-facing string now uses Laminar One
naming (see `de246a4`). The licence fix was the expression rewrite recorded in
`PROVENANCE.md`.

---

## C. Distribution & performance of the ephemeris blob

| # | Pri | Owner | Item |
|---|---|---|---|
| C1 | **Met (2026-11-28)** | [core] | ~~**Windowed decompression**~~ — the CZ-01 blob is mmapped and superframes decode on demand, so only touched pages are resident: `parabola intent sky` peaks at 25 MB RSS (binary included). Windowing at pack time already exists (`laminar_cz_pack --profile full\|historical\|mobile`). |
| C2 | P1 | [core] | Format support: keep `de441_cheb.bin` + `sb441_c4_cheb.bin` + `ast300_cheb.bin` mountable from the windowed store; no second parsing path. |
| C3 | P1 | [app] | Settings UX for "Enable deep-time research" (−13000…+17000), with a size/latency note and a progress state. |
| C4 | **P0** | [core] | Blob size budget check for mobile: user reports the current blob >1 GB and ~180 MB compressed is acceptable to app stores; confirm final numbers and add a CI size check. **Measured 2026-11-28:** `full` blob = 191 MB; Android builds default to `full`, which with the app exceeds Play's 200 MB base download. Needs a [user] call: ship `historical`/`mobile` on Play (deep time via download or Play Asset Delivery) or keep `full`. |
| C5 | P2 | [app] | Do **not** regress startup time when the window is warm; measure cold/warm start. |

---

## D. Product asks that touch the core

| # | Pri | Owner | Item |
|---|---|---|---|
| D1 | P1 | [app] | **Custom chart points** (bodies, lots, midpoints) as first-class chart entities; must be computable via the Intent Bus and renderable in wheel + planetarium. |
| D2 | P1 | [app] | **Multiple techniques side-by-side** on wide screens (desktop/TV/tablet). |
| D3 | **Fixed (inspector)** | [app] | Fix **D-chart numbering** — inspector now shows the whole-sign house the square chart draws (D1 kept the natal system's house). (user reports D1 placements correct in popups but house numbers wrong). Verify all vargas D1–D150 (the existing selector is the model to follow). |
| D4 | P1 | [app] | **Widescreen/tablet behaviours** and a **widget revamp**: preset widgets (now-chart for a city, nakshatra, upcoming transits/timelord periods) instead of only 3 custom sizes. |
| D5 | P1 | [app] | **Planetarium**: translucent zodiac pictograms, nakshatras, lots/custom points in the sky, optional house wheel overlay, subtle ground terrain/noise; fix fullscreen "light-blue wash". |
| D6 | P1 | [app] | **UI makeover**: icon/menu-gated advanced features, iOS-grade minimalism, graphical D-chart switching (accordion), Vedic options only visible when the Vedic lens is on. |
| D7 | P1 | [app] | **Lenses**: default modern + Hellenistic; add **evolutionary** and **Arabic** (Sufi / Abu Ma'shar) lenses with knowledgebase entries. Do not dumb down the KB. |
| D8 | P2 | [app] | Translation coverage + connect stubbed advanced pages; fix dead links (e.g. Zodiacal Releasing outside a case — already fixed by `resolveSmartChartFallback` in `zr_view_screen.dart`, 2026-11-26). |
| D9 | P2 | [app] | Ads: latest directive asks ads back on all platforms **except Linux, GitHub builds, F-Droid**, AdMob banners top/bottom + donations page, plus "support me by watching more ads"; donations link `buymeacoffee.com/0xreedmarij`. This conflicts with the earlier "remove ads" directive — confirm latest wins. |
| D10 | P2 | [user] | "Modern planets can be Master of the Nativity" as an individual setting (trads find it controversial). |

---

## E. Testing / validation asks quoted from the user history

| # | Pri | Owner | Item |
|---|---|---|---|
| E1 | **P0** | [core] | "Full legacy engine accuracy, including edge cases" — **done on this branch** for the 10 adversarial suites. Keep it as the gate for every core PR. |
| E2 | P1 | [core]/[app] | Compare/benchmark **new PARABOLA vs old PARABOLA** (not only base legacy engine) — wire the benchmark bin into CI (A6). |
| E3 | P1 | [app] | Run the parity suite automatically **before release builds** (store-submission gate). |
| E4 | P2 | [core] | Add round-trip frame tests (`A→B→A`) per the sidereal spec, and extreme-epoch corpus (−5000…+5000). |
| E5 | P2 | [core] | NASA/JPL truth files already exist in `parity_bench/horizons_*`; fold them into the CI report. |

---

## F. Current known failures / caveats (as of the houses commit)

- **Harness:** 0 hard failures; 137 accepted (documented in the handoff §4).
  Suite 1 and Suite 4 are strict `4410/4410` and `403/403`.
- **Topocentric Moon 2026:** ~0.09″ residual, ΔT model difference only (our value
  is the observed-IERS one).
- **Osculating apsides:** ≤1.57″ vs legacy, DE431-vs-DE441 state amplified by ~1/e.
- **Vega at yr −1000:** resolved for the SE3 reference — the clean-room anchor's
  radial velocity is now -20.6 km/s (Gontcharov/SIMBAD), matching SE3's catalog
  (the legacy -13.9 difference was the earlier reference/catalog mismatch).
- **License:** decided (B1=(b)); expression is original, data sources are
  attributed in `PROVENANCE.md`.
- **Performance:** no regression against old Laminar One — planets 15–17× faster
  on rotating epochs, houses at parity (`parity_bench/findings/2026-11-27-speed.md`).

---

## G. Suggested order of work

1. ~~**B1** (user decides licence).~~ Decided: independent reimplementation.
2. ~~**A1** merge + harness re-run.~~ Merged in `60399ff`; harness green after merge.
3. ~~**A2** performance recovery.~~ Measured closed; keep the regression gate (A6).
   Remaining headroom: Placidus Newton solve.
4. **C1/C3** windowed blob → mobile shipping gate.
5. **A4/A5/A6** analytics: suite filter, CI parity + benchmark (A3 reclassified
   as optimisation-only; the finite difference is already the more accurate side).
6. **D1–D7** app surface, with **D3** (D-chart numbering) first because it is a
   correctness bug users can see.
7. **D8–D10** polish, translations, monetisation per the latest directive.
8. **H1/H2/H3** Android TV small package + ambient channels, sharing one
   renderer; H4 audio and H5 TV packaging after the shared core is stable.

---

## H. Platform reach, Android TV, and ambient channels (new, 2026-11-28)

The user asked for the widest safe device support, a much smaller Android TV
package, and an ambient/screensaver feature that can be reused as a TV
"channel". The compatibility audit and package metadata changes are in
`docs/PLATFORM_COMPATIBILITY.md`; the product handoff is
`docs/PLATFORM_REACH_HANDOFF.md`; the product work below is not yet built.

| # | Pri | Owner | Item | Definition of done |
|---|---|---|---|---|
| H1 | **P1** | [app]/[core] | **Android TV package.** Separate product flavor/edition with a leanback launcher intent, TV banner, D-pad focus traversal, overscan-safe layout, no touch-only affordances, and a **small ephemeris profile** (current-era/analytical fallback around the selected epoch instead of the full DE441 blob). Target install size well below the phone AAB. | TV emulator/device run: install, launch from the TV launcher, cast/open a chart with D-pad only, no camera/contact affordances, blob/profile size recorded in CI. |
| H2 | **P1** | [app] | **Desktop ambient/screensaver mode.** Full-screen, idle-triggered scene showing current astrological stats (planetary hour, Moon phase, Sun/Moon rise-set, local time/elevation, active transits), rendered with the existing glass/theme system and respecting reduce-motion. Multi-monitor and per-display scenes; OLED burn-in drift; explicit exit gesture. | Idle timer + manual menu entry; Linux/Windows/macOS smoke test; no frame-time regression on the chart screen while ambient is idle. |
| H3 | **P1** | [app] | **Ambient channel system.** Selectable channels (scene themes/imagery) whose palette, motion, and information emphasis change with planetary hour/day; smooth cross-fades instead of hard cuts. Shared `AmbientChannelSpec` model + renderer so the desktop screensaver and the TV app use one implementation. | Same renderer drives at least two channels on desktop and one TV channel; settings persist per device; reduced-motion and 1.6× text contracts hold. |
| H4 | **P1** | [app] | **Relaxing audio bed (CC/PD only).** Optional background music for ambient/TV with per-channel attribution, volume/mute, and no track that requires a restrictive licence. No ads inside ambient mode. | Licence audit for every shipped track; audio can be disabled entirely; no playback starts without user opt-in. |
| H5 | P2 | [app] | **TV "channel" packaging.** Reuse the desktop ambient renderer in a TV app/channel shell (Android TV first), with daypart scheduling and a low-power idle policy. | TV build runs unattended for 24 h without leaks; battery/thermal notes recorded. |

Implementation notes:

* The capability map already exposes `isTelevision`, `hasTouchscreen`, and
  `hasCamera` (`ParabolaPlatformService.refreshPlatformCapabilities()`), so H1
  can hide phone-only surfaces without a second platform-detection path.
* The existing `wide_stage_screen.dart` / external-display presentation is the
  closest current host for a TV stage; the ambient renderer should be a new
  shared widget tree, not another screen-specific copy.
* Keep the ambient renderer free of new runtime packages until a concrete need
  appears; the glass, theme, and chart-stat plumbing already exist.
* H1's small blob must not silently degrade accuracy: label the edition and
  range in the app, and keep the full blob available as an explicit download.

---
