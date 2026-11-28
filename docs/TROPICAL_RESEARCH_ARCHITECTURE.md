# PARABOLA — Tropical Research Architecture Specification (Phase 0)

**Authority:** Agent F (Astronomer & Traditional/Modern Tropical Specialist) + Agent G (Applied Math)  
**Companion Specs:** [MASTER_OF_THE_NATIVITY.md](MASTER_OF_THE_NATIVITY.md) • [ANTISCIA_AND_CONTRAANTISCIA.md](ANTISCIA_AND_CONTRAANTISCIA.md) • [TEMPORAL_QUERY_ENGINE.md](TEMPORAL_QUERY_ENGINE.md).  
**Core Mandate:** Tropical astrology receives **equal research depth** to Jyotish Observatory, extending existing modules (`src/analysis.rs`, `src/lots.rs`, `src/arabic_parts.rs`, `src/zr.rs`, `src/timeline.rs`, `src/phenomena.rs`, `src/fixed_stars.rs`, `src/lunations.rs`, `src/knowledge.rs`) without building parallel calculation layers or duplicating math in Dart.

---

## 1. Existing Tropical Bug Fixes & Code Consolidation (Phase 1 Prerequisites)

1. **`src/analysis.rs:543–548` (`traditional_dignity`):** Currently omits Mercury's **Exaltation** in Virgo (`15° ♍`), **Detriment** in Sagittarius (`8`), and **Fall** in Pisces (`15° ♓`). Replace single `Option<String>` logic internally with structured `EssentialDignityProfile` (while keeping existing `dignity: Option<String>` intact for backward compatibility).
2. **`chart_wheel_painter.dart:51–64` (`_kEgyptianBounds`):** Promote Egyptian Bounds out of Dart UI into Rust core as the single canonical source of truth across Dignities, Almuten Figuris, Distributions, and Chart Wheel rendering.
3. **`src/lunations.rs:234–239, 424` (`is_out_of_bounds`):** Fix tuple index bug reading hardcoded `0.0` instead of `dec`, and compare against `true_obliquity_deg(jd)` rather than `23.439°`.
4. **`src/lunations.rs:306–357`:** Fix `crosses()` wraparound bug and replace the `|β| < 1.5°` eclipse proxy with native legacy ephemeris Besselian routines (`swe_sol_eclipse_when_glob` / `swe_lun_eclipse_when`).
5. **`src/analysis.rs:1236–1238` (Harmonic Houses):** Stop multiplying non-Whole-Sign quadrant house cusps by harmonic `n`; render harmonics on houseless dials or Whole Sign / Equal from `(n * ASC) mod 360°`.
6. **Firdaria & Profection Extraction (`src/knowledge.rs:2469–2594` & `src/timeline.rs:2326`):** Extract Firdaria (both Abu Ma'shar and Bonatti night rules) and Annual/Monthly/Daily Profections out of `knowledge.rs` helpers into shared first-class calculation functions.

---

## 2. Complete Essential Dignity & Reception Engine (`BoundsProfile` & `TriplicityProfile`)

Half-open intra-sign bounds `[start, end)` summing to `30°` per sign (Planetary Greater Years checksum: `Sat 57 + Jup 79 + Mar 66 + Ven 82 + Mer 76 = 360°`, with Lilly's authentic `Jup 80 / Mar 65` historical print preserved):

### 2.1 Profile A — Egyptian Bounds (Default for Hellenistic & Medieval)
- `Ari`: Ju `0–6`, Ve `6–12`, Me `12–20`, Ma `20–25`, Sa `25–30`
- `Tau`: Ve `0–8`, Me `8–14`, Ju `14–22`, Sa `22–27`, Ma `27–30`
- `Gem`: Me `0–6`, Ju `6–12`, Ve `12–17`, Ma `17–24`, Sa `24–30`
- `Can`: Ma `0–7`, Ve `7–13`, Me `13–19`, Ju `19–26`, Sa `26–30`
- `Leo`: Ju `0–6`, Ve `6–11`, Sa `11–18`, Me `18–24`, Ma `24–30`
- `Vir`: Me `0–7`, Ve `7–17`, Ju `17–21`, Ma `21–28`, Sa `28–30`
- `Lib`: Sa `0–6`, Me `6–14`, Ju `14–21`, Ve `21–28`, Ma `28–30`
- `Sco`: Ma `0–7`, Ve `7–11`, Me `11–19`, Ju `19–24`, Sa `24–30`
- `Sag`: Ju `0–12`, Ve `12–17`, Me `17–21`, Sa `21–26`, Ma `26–30`
- `Cap`: Me `0–7`, Ju `7–14`, Ve `14–22`, Sa `22–26`, Ma `26–30`
- `Aqu`: Me `0–7`, Ve `7–13`, Ju `13–20`, Ma `20–25`, Sa `25–30`
- `Pis`: Ve `0–12`, Ju `12–16`, Me `16–19`, Ma `19–28`, Sa `28–30`

### 2.2 Profile B (Lilly 1647) & Profile C (Critical Greek *Tetrabiblos* I.21) Ptolemaic Bounds
- **Lilly (*CA* p. 104):** `Ari`: Ju 6, Ve 8, Me 7, Ma 5, Sa 4; `Tau`: Ve 8, Me 7, Ju 7, Sa 4, Ma 4; `Gem`: Me 7, Ju 7, Ve 7, Sa 4, Ma 5; `Can`: Ma 6, Ju 7, Me 7, Ve 7, Sa 3; `Leo`: Sa 6, Me 7, Ve 6, Ju 6, Ma 5; `Vir`: Me 7, Ve 6, Ju 5, Sa 6, Ma 6; `Lib`: Sa 6, Ve 5, Ju 8, Me 5, Ma 6; `Sco`: Ma 6, Ju 8, Ve 7, Me 6, Sa 3; `Sag`: Ju 8, Ve 6, Me 5, Sa 6, Ma 5; `Cap`: Ve 6, Me 6, Ju 7, Ma 6, Sa 5; `Aqu`: Sa 6, Me 6, Ve 8, Ju 5, Ma 5; `Pis`: Ve 8, Ju 6, Me 6, Ma 6, Sa 4.
- **Critical Greek Edition (Robbins / Hübner, preserves exact 57/79/66/82/76):** Differs from Lilly in `Tau` (`...Sa 2, Ma 6`), `Gem` (`...Ju 6, Ve 7, Ma 6, Sa 4`), `Leo` (`Ju 6, Me 7, Sa 6, Ve 6, Ma 5`), `Sco` (`Ma 6, Ve 7, Ju 8, Me 6, Sa 3`), `Cap` (`...Sa 6, Ma 5`), and `Pis` (`...Ma 5, Sa 5`).

### 2.3 Triplicities, Exact Traditional Exaltation Degrees, Joys, Reception & Dispositors
- **Dorothean Triplicities (Day / Night / Participating — reuse `SIGN_METAS`):** Fire `Su/Ju/Sa`; Earth `Ve/Mo/Ma`; Air `Sa/Me/Ju`; Water `Ve/Ma/Mo`. **Ptolemaic / Lilly:** Fire `Su/Ju`, Earth `Ve/Mo`, Air `Sa/Me`, Water **`Ma/Ma`**.
- **Domicile (+5), Exaltation (+4), Detriment (−5), Fall (−4), Planetary Joys:** `Sun` Leo / `19° Ari` / Aqu / `19° Lib` / 9th; `Moon` Can / `3° Tau` / Cap / `3° Sco` / 3rd; `Mercury` Gem,Vir / `15° Vir` / Sag,Pis / `15° Pis` / 1st; `Venus` Tau,Lib / `27° Pis` / Sco,Ari / `27° Vir` / 5th; `Mars` Ari,Sco / `28° Cap` / Lib,Tau / `28° Can` / 6th; `Jupiter` Sag,Pis / `15° Can` / Gem,Vir / `15° Cap` / 11th; `Saturn` Cap,Aqu / `21° Lib` / Can,Leo / `21° Ari` / 12th. Modern outer co-rulers gated to `modern` lens.
- **Peregrine:** Strictly holds NONE of the 5 essential dignities (`mitigated_by_mutual_reception: bool` flagged separately per Lilly p. 112).
- **Mutual Reception & Dispositor Graph:** Detect `ByDomicile`, `ByExaltation`, `MixedMajor`, `Minor` with `has_ptolemaic_aspect: bool`; compute directed functional graph `p -> lord(p)` identifying Sole Final Dispositor, Multiple Final Dispositors, and Mutual Reception cycles (`len >= 2`).

---

## 3. Accidental Conditions, Sect / Hayz & Hellenistic Dynamics

Extending `src/phenomena.rs` and `src/analysis.rs`:
1. **Sect (*Hairesis*) & Hayz / Halbh:** Compare planet sect (`Su,Ju,Sa` diurnal; `Mo,Ve,Ma` nocturnal; `Me` by oriental/occidental), chart sect (`EclipticHorizon` / `AstronomicalSunriseSunset` / `WholeSignAbove`), hemisphere position, and sign gender → classify `Hayz` (all 3), `Halbh / In-Sect` (sect + hemisphere), `Mixed`, or `Contrary to Sect`.
2. **Solar Proximity:** Cazimi `<= 0°17'` (optional strict `|β| <= 0°17'` disc overlap), Combust `< 8°30'` (or `8°00'`), Under the Beams `< 15°00'` (or `17°00'`), plus Hellenistic **`in_own_chariot`** shield (`domicile` or `exaltation`).
3. **Oriental / Occidental & Speed:** `signed_lon_diff(planet, Sun) < 0` Oriental (rejoiced for superiors `Ma,Ju,Sa` + morning `Me`); `> 0` Occidental (rejoiced for `Ve`, evening `Me`, waxing `Mo`). Compare `speed_lon` against exact mean daily speeds (`Su 0.9856, Mo 13.1764, Me/Ve 0.9856, Ma 0.5240, Ju 0.0831, Sa 0.0335 °/d`) for `Swift / Mean / Slow / Stationary (< 5%) / Retrograde`.
4. **Bonification & Maltreatment (Valens / Porphyry / Rhetorius):** Overcoming (*Kathuperteresis*: planet in dexter `-90°` / 10th sign or `-120°` overcomes), Enclosure / Besiegement (*Perischesis*: strictly between `Ma & Sa` or between `Ve & Ju` by sign or ray), Adherence (*Kollesis*: Moon applying within `3°` / `13°`), Reception, and Joy by House.

---

## 4. Hellenistic, Medieval & Modern Expansions

1. **Zodiacal Releasing (Priority — Extending `src/zr.rs`):** Keep existing Fortune/Spirit/Eros + all 7 Lots, L1–L8, Loosing of the Bond, Peak Periods, and past/future navigation intact; convert L6–L8 division math from truncating `nanos` to exact `1/9 ns` ticks and plug ZR intervals directly into `TemporalQueryEngine` ([TEMPORAL_QUERY_ENGINE.md](TEMPORAL_QUERY_ENGINE.md)).
2. **Distributions through Bounds & Primary Directions:** Exact spherical trig (`α`, `δ`, `AD = arcsin(tan φ · tan δ)`, `OA = α − AD`, `OD = α + AD`, polar guard `|tan φ · tan δ| > 1`). Direct Ascendant forward through Egyptian/Ptolemaic Bounds (*Distributions* / *Aphesis*) plus general MC, Placidus Semi-Arc, and Regiomontanus directions under `Ptolemy` (`1° = 1 yr`), `Naibod` (`0°59'08.33" = 1 yr`), `TrueSolarArcRA`, and `Converse` keys.
3. **Returns, Harmonics, Composite/Synastry, Local Space & Progressions:**
   - **Solar & Lunar Returns** (`< 0.1 s` Brent root-finder, natal or relocated, Tropical or Precession-corrected Sidereal).
   - **Harmonics (`H_n`):** Houseless dial default + Addey Harmonic Strength Spectrum $S(n) = \frac{1}{N}|\sum e^{i n \lambda_k}|$.
   - **Composite & Davison:** Midpoint Composite via **Composite ARMC** + midpoint latitude `swe_houses_armc` (never average raw cusps!); Davison via real sky at midpoint time + **3D spherical geodesic midpoint** (eliminates `±180°` antimeridian bug).
   - **Local Space:** Query `swe_azalt(SE_EQU2HOR)` (`xaz[0]` = **west from South**) and convert cleanly to compass bearing clockwise from North via **`(xaz[0] + 180.0) mod 360.0`**.
   - **Progressed Lunations & Uranian `90°` Dial:** Secondary progression `1 d = 1 tropical year` phases (`New/Full` Brent roots), `NaibodInRA` / `SolarArcInRA` / `Quotidian` angles, plus optional `90°` dial (`λ mod 90°`) over existing `SE_CUPIDO..SE_POSEIDON`.

---

## 5. Multi-Condition Tropical Research Queries & Intent Bus
Reuses `TemporalQueryEngine` ([TEMPORAL_QUERY_ENGINE.md](TEMPORAL_QUERY_ENGINE.md)) for deterministic Profection + ZR + Progressed Lunation + Transit + Eclipse searches (`~0.05 ms` warm 30-year 5-condition scan), exposing `dignity.evaluate_chart`, `chart.master_of_nativity`, `chart.antiscia`, `timing.distributions`, `timing.primary_directions`, `returns.solar`, `returns.lunar`, `chart.composite`, `chart.davison`, `chart.relocation`, and `chart.local_space` across CLI `--json` and Flutter UI.
