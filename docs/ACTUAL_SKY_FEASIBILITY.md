# Actual-Sky Astrology Mode: feasibility and implementation map

**Date:** 3 December 2026. **Method:** read-only audit of the ephemeris engine
(`core/LaminarOne/src`), the astrology crate (`crates/parabola-astro/src`), the
planetarium (Rust and Flutter) and the chart screen. Swiss Ephemeris source was not
opened. Nothing was changed.

## Verdict

The hard astronomy already exists. The engine produces apparent geocentric and
topocentric positions with light-time, aberration, gravitational deflection, frame bias,
precession and nutation. It has long-term precession (Vondrák 2011, valid ±200,000 years)
and DE441 coverage from −13,000 to +17,000.

What is missing is the constellation layer and the sky-strip view:

- the IAU boundary data;
- a "which constellation" lookup;
- a sign type with unequal widths;
- an ecliptic-band projection;
- enough real stars, with proper motion, to draw the ecliptic constellations.

None of this duplicates existing infrastructure. It sits on top of the engine's existing
reductions and the planetarium's existing frame pipeline.

**Can the planetarium already show planets against their actual IAU constellation
regions at arbitrary historical dates?** No:

- there are no boundaries anywhere in the repo;
- the constellation-figure asset is empty (`[]`);
- the planetarium's 128 stars have no proper motion;
- several Dart overlays are drawn at fixed J2000 positions, which is about 35° wrong at
  500 BCE.

The planet positions and star precession it does show are already correct for any date.

## How a body's constellation is found

IAU boundaries (Delporte 1930) are arcs of constant right ascension and declination in
the **mean equator and equinox of B1875.0**. To classify a body:

1. **Get the apparent ICRS direction from the engine:** `swe_calc_ut` with
   `EQUATORIAL|J2000|ICRS|XYZ`, plus `TOPOCTR` if topocentric. This includes light-time,
   aberration and deflection (`astrometry.rs:1241-1248`).
2. **Rotate it to B1875.0:** multiply by `frame_bias_matrix` (`frames.rs:158`), then by
   `precession_j2000_to_date_matrix(JD 2405889.258550475)` (`frames.rs:312`), using
   Vondrák or IAU 1976 (both valid at 1875). The leftover FK4/E-term difference is
   under 1″, and matters only exactly on a boundary.
3. **Look up (α₁₈₇₅, δ₁₈₇₅)** in the Roman (1987) boundary table, about 360 rows. This is
   the step that is new.

This works at every date the ephemeris covers. Precession is applied to the *body*, so
the boundary data never has to be precessed for the lookup itself; it is precessed only
for drawing.

**A body can be in any of the 88 constellations, not just 13.** Because of ecliptic
latitude:

- the Moon and planets regularly enter Cetus, Orion, Sextans, Corvus, Crater, Scutum or
  Serpens;
- Pluto and many asteroids go much further.

The lookup must cover all 88, and the mode must say "constellation", not "one of 13 signs".

## Implementation map

**EXISTS** means reuse as-is. **PARTIAL** means extend. **MISSING** means build.

### Astronomy (Rust)

| Capability | Status | Where / what to do |
|---|---|---|
| Apparent geocentric planets (light-time, aberration, deflection, nutation, bias) | EXISTS | `astrometry.rs:161-337`, `1270-1299`; flags in `bindings.rs:97-118` |
| Apparent ICRS vector output | EXISTS | `astrometry.rs:1241-1267` (`J2000|ICRS`): the input for the B1875 rotation |
| RA/Dec for every chart body | EXISTS | `chart_calc.rs:736-766`, true equator of date |
| Topocentric positions | EXISTS | `astrometry.rs:94-137`. **Bug to fix:** with `parallax_moon_correction` the Moon's longitude is topocentric but its RA/Dec stays geocentric (`analysis.rs:466-468` vs `725`) |
| Precession models | EXISTS | Vondrák 2011 (default, ±200 kyr), IAU 2006, IAU 2000, IAU 1976, Laskar |
| Frame bias ICRS → J2000 | EXISTS | `frames.rs:158` |
| Precess equatorial between two arbitrary epochs | PARTIAL | Compose `P(t2)·P(t1)ᵀ` from `frames.rs:312`. Add one small helper; needed to draw boundaries at the display date |
| B1875.0 epoch / Besselian helper | MISSING | Add one constant, `JD_B1875 = 2405889.258550475` (TT). Only B1950 exists (`sidereal/models.rs:31`) |
| FK4 / E-terms | MISSING | Not needed (under 1″) |
| DE441 time span | EXISTS | −13,000 to +17,000 in the full profile. **The mobile profile is 1550–2650:** historical charts on phones need the historical profile (−3000 to +3000). Outside the span, a body is skipped, not invented |
| ΔT for ancient dates | EXISTS | Stephenson et al. 2020. Uncertainty can move the Moon by arcminutes before about 500 BCE, so show a "near boundary" note (below) |
| 88 constellation names, abbreviations and IDs | MISSING | New table; the codes appear only as strings in `fixed_stars.rs` and `planetarium.rs` |
| IAU boundary lookup table (Roman 1987, B1875) | MISSING | About 360 rows, embedded as data. Add a test against the positions the paper publishes. Check the licence when fetching (it is published by CDS) |
| `constellation_of(α₁₈₇₅, δ₁₈₇₅)` | MISSING | About 40 lines over the table |
| Boundary polygons for drawing | MISSING | Generate from the same table, or ship the Davenhall & Leggett (1989) vertex file. Constant-δ arcs must be densified before precessing, because they curve at other epochs |
| Distance to the nearest boundary | MISSING | Needed so near-boundary results are labelled "within 0.2° of Scorpius". This is the honest answer for ΔT and parallax uncertainty |
| Constellation-ingress search | MISSING (optional) | The existing ingress search takes target *longitudes* (`engine.rs:379-413`); boundary crossings need a root-find on the classification instead |
| Fixed stars with proper motion | EXISTS | 52 chart stars (`fixed_stars.rs`) plus about 355 FK6 stars in the ephemeris blob (CC0, with pm, parallax and RV). Full apparent path: `swe_fixstar2_ut` (`astrometry.rs:1553-1668`) |

### Astrology framework (Rust)

| Capability | Status | Where / what to do |
|---|---|---|
| Zodiac-mode setting | PARTIAL | `chart_settings.rs:121-122, 345-349` (`tropical | sidereal | draconic | custom_offset`). Add `actual_sky`. Every existing mode is "rotate longitude, then divide by 30"; this one is not |
| Sign derived from longitude | EXISTS, but must be bypassed | `zodiac::sign_of`, `ZodiacPosition::from_lon`, `AngleDeg::sign_index`: about 127 call sites in 37 files. In Actual-Sky mode the analysis returns a **`constellation`** per body (id, name, abbreviation, degrees from the nearest boundary). The 30° `sign_*` fields are omitted, so no code quietly uses them |
| Dignities, rulerships, bounds, faces, triplicities | Not applicable | All are 12 × 30° tables (`tropical/dignity.rs`, `chart_calc.rs:490-560`). In this mode they are returned as *not defined*, not mapped |
| Whole-sign houses, vargas, nakshatras, sign-based lots and timing | Not applicable | Same: not defined. Quadrant houses (Placidus and others) are spatial, so they stay valid |
| Aspects, midpoints, declinations, antiscia by longitude | EXISTS, unchanged | Pure angle maths, independent of signs |
| Chart style | PARTIAL | `chart_settings.rs:508-511` allows `western_wheel | vedic_north | vedic_south`. Add `actual_sky`, the default view when the mode is on |
| Hidden unlock flag | MISSING | One persisted boolean in user settings. The mode isn't offered anywhere until it is set |
| New intent | MISSING | `GetActualSkyChart { jd_ut, lat?, lon?, body_ids, topocentric }` returns, per body: constellation, boundary distance, apparent ecliptic lon/lat, RA/Dec. Plus boundary polylines and stars precessed to the date, for drawing |

### Sky view (Flutter)

| Capability | Status | Where / what to do |
|---|---|---|
| Planetarium frame from the core | EXISTS | `GetPlanetariumFrame`: planets apparent of date, stars precessed (Vondrák) |
| Renderer registry | EXISTS | `planetarium_renderer.dart:6-40`. A new strategy plugs in here |
| Stereographic dome, AR, orrery | EXISTS | Kept as alternative views |
| Ecliptic-band projection (x = ecliptic longitude, y = latitude) | MISSING | New `PlanetariumRenderStrategy`. Stars need ecliptic lon/lat from Rust; Dart has no equatorial-to-ecliptic transform today |
| Stars for the band | PARTIAL | 128 stars, mag ≤ 4.7, no proper motion, 34 constellations. Replace with the FK6 set (has proper motion) and add the missing ecliptic stars (Ophiuchus, Serpens, Cetus, Scutum, Sextans and others) |
| Constellation figures | PARTIAL | 99 hand-written segments for 22 constellations. Ophiuchus has one star and no lines. The JSON mesh asset is empty. Write our own 2D star-to-star lines for the roughly 20 constellations the band crosses (figure lines aren't standardised, so writing our own avoids licence questions) |
| Boundaries and constellation labels | MISSING | Draw the precessed boundary polylines and name labels |
| Planets, Sun, Moon phase, labels | EXISTS | Reuse the drawing helpers (private today; extract them) |
| Date entry | MISSING | The planetarium has only ±hour/day/30-day buttons and a ±1 year scrubber. Add a date field; `parseFlexibleTimelineInputToJd` already parses BCE dates |
| Historical correctness of overlays | PARTIAL | Milky Way, stardust and figure centres are fixed J2000 positions (about 35° off at 500 BCE), and `precessLon` uses a constant rate. Don't reuse these in the band view, or move them to Rust precession |
| Performance | PARTIAL | One painter repaints everything every frame. Cache the static layers (stars, boundaries, figures) per date as a `Picture` |
| Screen reader | PARTIAL | Planets have nodes today; stars and constellations don't. The band needs one node per body, e.g. "Mars in Ophiuchus, 1.2 degrees from the Scorpius boundary", and constellation regions that can be moved between |
| Chart screen integration | PARTIAL | View switcher `chart_view_screen.dart:4563-4600`, branch at `3923-3965`. Add `actual_sky`. Keep the data views (positions table, aspects) next to it |

### Hidden entrance (as requested)

| Capability | Status | Where / what to do |
|---|---|---|
| Help page | MISSING | "Help" today only opens the keyboard-shortcuts sheet (`app_shortcuts.dart`, `keymap.dart:25`). The natural place is the knowledge library. A small Help screen is optional |
| Knowledge article "Where is Ophiuchus?" | MISSING | Explains precession, the 13th constellation, why PARABOLA's zodiacs keep 12 equal signs, and what this mode is and isn't. Ends with **"Show me the actual sky"**, which sets the unlock flag. Only `knowledge.rs:802-804` mentions the subject today. **Note:** the knowledge test requires every language pack to translate the same articles, so this article needs 16 translations, or English-only articles need to be allowed |
| Mode visibility | MISSING | Without the flag, `actual_sky` appears in no picker, preset or command list (the core refuses it). With the flag, it appears in chart settings marked *Experimental* |

## Interpretation rules (so nothing is silently retrofitted)

- The mode shows **astronomical facts** (constellation, boundary distance, positions)
  separately from anything interpretive.
- **Not defined in this mode:** dignities, rulerships, bounds, decans and faces,
  sign-based houses, sign-based lots, triplicities, vargas and nakshatras. They are
  shown as not defined, never computed from a 30° sign.
- **Still valid:** aspects, midpoints, declination and parallels, quadrant houses,
  fixed-star conjunctions and phases.
- The knowledge library gets experimental notes per constellation, labelled as such.

## Minimum work, in order

1. **Core constellation layer:**
   - B1875 constant;
   - the 88-entry table plus the Roman boundary table;
   - `constellation_of` and boundary distance;
   - an equatorial epoch-to-epoch helper;
   - tests against published points;
   - the Moon topocentric RA/Dec fix.

   About 400 lines plus data.
2. **`actual_sky` mode in the analysis:** a constellation per body, sign fields omitted,
   sign-based techniques marked not defined. Plus the new intent, the unlock flag, and the
   `actual_sky` chart style.
3. **Drawing data from the core:** stars with proper motion and ecliptic coordinates,
   boundary polylines precessed to the date, and figure lines for the ecliptic
   constellations.
4. **Flutter band view:** projection, layers, date field, caching and screen-reader
   nodes, plus the chart-screen switch.
5. **Hidden entrance:** the knowledge article and its button, plus translations.

Steps 1–2 make the mode correct. Steps 3–4 make it beautiful. Step 5 hides it.

## Decisions needed

1. **Geocentric or topocentric by default?** The spec says "apparent geocentric position
   at the chart's time *and location*". The Moon's parallax (up to about 1°) can change
   its constellation. Recommendation: geocentric by default, topocentric as an option,
   and always show the boundary distance.
2. **13 or 88?** Recommendation: classify against all 88 and name what's actually
   there. "13 signs" is the Ophiuchus meme; the real sky is 88.
3. **Ephemeris profile on mobile:** historical dates need the historical profile
   (−3000 to +3000) instead of mobile (1550–2650). That costs app size.
4. **Translations:** translate the article into 16 languages, or allow English-only for
   this one hidden article.

## Not checked

- The AST300 asteroid date span.
- Whether lunar nodes and apsides return correct RA/Dec.
- The licence terms of the Roman (1987) and Davenhall & Leggett data: check them when
  fetching.
- The horizon painter.
- Runtime cost of the band view.
