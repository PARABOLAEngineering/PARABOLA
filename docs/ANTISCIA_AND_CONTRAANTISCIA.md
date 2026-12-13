# PARABOLA — Antiscia & Contra-Antiscia Specification (Phase 0)

**Authority:** Agent F (Astronomer & Traditional Tropical Specialist) + Agent G (Applied Math)  
**Primary Sources:** Claudius Ptolemy (*Tetrabiblos* I.14–15 — *Commanding/Obeying* & *Beholding / Equal-Power* signs), Julius Firmicus Maternus (*Mathesis* II.29), William Lilly (*Christian Astrology* 1647, pp. 91–92), John Frawley (*The Horary Textbook*, 2005).  
**Reuse Strategy:** Integrate directly with `laminar_one::geom::CircleTicks` (exact tick involutions), `src/analysis.rs` (`AnalyzedPlanet`, existing declination parallels at `:1529-1552`), `src/patterns.rs` (transit root-finding & `AspectChannel`), `src/ui_theme.rs` (`DefaultChartSettings`), `chart_wheel_painter.dart`, and `src/knowledge.rs` (`kb://traditions/antiscia-contra-antiscia`).

---

## 1. Exact Mathematical Equations & Integer-Tick Involutions

For any Tropical ecliptic longitude $\lambda \in [0^\circ, 360^\circ)$:
$$\operatorname{antiscion}(\lambda) = (180.0 - \lambda) \bmod 360.0 \qquad \text{(Solstitial mirror across } 0^\circ\Cancer\text{ / }0^\circ\Capricorn\text{)}$$
$$\operatorname{contra\_antiscion}(\lambda) = (360.0 - \lambda) \bmod 360.0 \equiv (\operatorname{antiscion}(\lambda) + 180.0) \bmod 360.0 \qquad \text{(Equinoctial mirror across } 0^\circ\Aries\text{ / }0^\circ\Libra\text{)}$$

### Critical Numerical Guards
1. **Wrap Safety:** Strictly use `.rem_euclid(360.0)` or `laminar_one::geom::mod_360` — **never** `% 360.0` (which produces negative values when $\lambda > 180^\circ$) and **never** naive `r + 360.0` without catching `r == 360.0`.
2. **Exact Bit-Involution via `CircleTicks`** (`CIRCLE_TICKS = 898_128_000_000`):
   - `antiscia(t) = if t <= 449_064_000_000 { 449_064_000_000 - t } else { 1_347_192_000_000 - t }`
   - `contra_antiscia(t) = if t == 0 { 0 } else { 898_128_000_000 - t }`
   - Guarantees exact involution `antiscia(antiscia(t)) == t` and `contra_antiscia(contra_antiscia(t)) == t` with zero rounding drift.

---

## 2. Astronomical Foundation & Non-Zero Latitude ($\beta \neq 0$) Caveat

For a point on the ecliptic ($\beta = 0$, e.g. the Sun), declination $\delta$ satisfies:
$$\sin\delta(\lambda, 0) = \sin\varepsilon \cdot \sin\lambda$$
- **Antiscion ($\lambda_A = 180^\circ - \lambda$):** Since $\sin(180^\circ - \lambda) = \sin\lambda$, both degrees share **identical solar declination** ($\delta_A = \delta$), **identical diurnal semi-arc** ($\text{DSA} = \arccos(-\tan\varphi \tan\delta)$), **identical length of daylight**, and **identical rising/setting horizon azimuth** ($\cos A_r = \sin\delta / \cos\varphi$).
- **Contra-Antiscion ($\lambda_{CA} = 360^\circ - \lambda$):** Since $\sin(360^\circ - \lambda) = -\sin\lambda$, $\delta_{CA} = -\delta$: the diurnal arc of $\lambda$ equals the nocturnal arc of $\lambda_{CA}$ (equinoctial contra-parallel symmetry).

### Critical Astronomical Distinction for Planets ($\beta \neq 0$)
For planets carrying celestial latitude $\beta \neq 0$ (Moon up to `±5.15°`, Mercury `±7°`, Venus `±8.8°`, Pluto `±17.1°`), exact declination is:
$$\sin\delta(\lambda, \beta) = \sin\beta \cos\varepsilon + \cos\beta \sin\varepsilon \sin\lambda$$
Therefore **classical zodiacal antiscia ($\lambda_B = 180^\circ - \lambda_A$) do NOT necessarily share the same true declination!**
- PARABOLA keeps **Zodiacal Antiscia/Contra-Antiscia** (classical Firmicus/Lilly degree reflection) strictly separate from **True Declination Parallels/Contra-Parallels** (already in `src/analysis.rs:1529-1552`), and optionally exposes **`bodily_antiscion_deg`** ($\arcsin(\sin\delta/\sin\varepsilon)$ reflected across $90^\circ/270^\circ$, reporting `None` / `"Out of Bounds"` when $|\delta| > \varepsilon$).
- **Tropical Axis Notice:** Because solstice/equinox equal-daylight symmetry belongs physically to the **Tropical** frame, switching a chart to Sidereal displays an informational note (`"Antiscia reflect across tropical solstices/equinoxes (0° Can/Cap); sidereal display maps reflected points or mirrors 0° Karkata/Makara if explicitly selected"`).

---

## 3. Zodiacal Mirror Pairs (`deg_A + deg_B = 30°`)

- **Antiscia Pairs (Solstitial Symmetry — "Beholding / Equal Power"):**
  `Aries ↔ Virgo` • `Taurus ↔ Leo` • `Gemini ↔ Cancer` • `Libra ↔ Pisces` • `Scorpio ↔ Aquarius` • `Sagittarius ↔ Capricorn`
- **Contra-Antiscia Pairs (Equinoctial Symmetry — "Commanding & Obeying"):**
  `Aries ↔ Pisces` • `Taurus ↔ Aquarius` • `Gemini ↔ Capricorn` • `Cancer ↔ Sagittarius` • `Leo ↔ Scorpio` • `Virgo ↔ Libra`

---

## 4. Detection, Orbs, Kinematics, Overlays & Transits

- **Orb Profiles (`AntisciaOrbProfile`):**
  - **`ClassicalTight`** *(Default — Lilly / Frawley)*: **`1.5°`** (configurable `1.0°–2.0°`; conjunctions to antiscion or contra-antiscion only, because conjunction to contra-antiscion = opposition to antiscion).
  - **`ModernBroad`**: **`2.5°`** (configurable `2.0°–3.0°`; optional major Ptolemaic aspect toggle with clear label).
- **Wrap-Safe Orb Math:**
  - `antiscia_orb = signed_angle_diff_deg(antiscion(λ_A), λ_B).abs()` (identically symmetric to swapping `A, B`!).
  - `contra_antiscia_orb = signed_angle_diff_deg(contra_antiscion(λ_A), λ_B).abs()`.
- **Applying vs. Separating Kinematics:**
  Because $\frac{d}{dt}\text{antiscion}(\lambda_A) = -v_A$, the relative angular rate against $\lambda_B$ is $-(v_A + v_B)$. Evaluate exact velocity sign or infinitesimal `orb(t + dt) < orb(t)` (`dt = 0.01 d`).
- **First-Class Pipeline Integration:**
  1. **Natal (`FullChartAnalysis`):** Compute `antiscion_lon` & `contra_antiscion_lon` for every analyzed body & angle (`ASC`, `MC`, `Lot of Fortune`, `Syzygy`), plus `antiscia_aspects` list.
  2. **Chart Wheel Overlay (`DefaultChartSettings` + `chart_wheel_painter.dart`):** Optional overlay toggle showing ghosted shadow markers at `antiscion(λ)` + dashed solstitial mirror chords (`0° Can ↔ 0° Cap`) when selected.
  3. **Transit / Historical / Synastry Search (`src/patterns.rs` & `src/timeline.rs`):** Expose `AspectChannel::Antiscia` ($g_{\text{ant}}(t) = \Delta(\lambda_A(t) + \lambda_B(t), 180^\circ)$) and `AspectChannel::ContraAntiscia` ($g_{\text{cant}}(t) = \Delta(\lambda_A(t) + \lambda_B(t), 0^\circ)$) using the exact same Lipschitz bound $V_{\max} = V_A + V_B$ and Brent root polish (`< 1e-8°`).

---

## 5. Knowledgebase Integration (`kb://traditions/antiscia-contra-antiscia`)

Phase 5/7 delivers a full searchable Knowledgebase entry documenting:
- Formal solstitial & equinoctial symmetry definitions and `sin δ = sin ε · sin λ` astronomical proof (including non-zero latitude `β != 0` OOB divergence).
- Historical development from Ptolemy (*Tetrabiblos* I.14–15) & Firmicus (*Mathesis* II.29) through William Lilly (*Christian Astrology* pp. 91–92) and John Frawley.
- Calculation conventions & orb school comparisons.
- Bidirectional deep links: selecting any antiscia contact in a chart opens `kb://traditions/antiscia-contra-antiscia`; opening the KB entry provides an interactive action jumping straight to Chart Overlay / Transit Antiscia search or Pinning.

---

## 6. Mandatory Reference Test Vectors (`T1–T10`, `1e-12°` Precision)

| Vector | Input $\lambda$ | Position | Antiscion $\lambda_A$ | Sign | Contra-Antiscion $\lambda_{CA}$ | Sign | Verification Note |
| :--- | :---: | :--- | :---: | :--- | :---: | :--- | :--- |
| **T1** | `0.0000°` | `0°00'00" ♈` | `180.0000°` | `0°00'00" ♎` | `0.0000°` | `0°00'00" ♈` | CA fixed point; seam `♍/♎` |
| **T2** | `90.0000°` | `0°00'00" ♋` | `90.0000°` | `0°00'00" ♋` | `270.0000°` | `0°00'00" ♑` | Antiscion fixed point |
| **T3** | `180.0000°` | `0°00'00" ♎` | `0.0000°` | `0°00'00" ♈` | `180.0000°` | `0°00'00" ♎` | CA fixed point |
| **T4** | `270.0000°` | `0°00'00" ♑` | `270.0000°` | `0°00'00" ♑` | `90.0000°` | `0°00'00" ♋` | Antiscion fixed point |
| **T5** | `359.9999°` | `29°59'59.64" ♓` | `180.0001°` | `0°00'00.36" ♎` | `0.0001°` | `0°00'00.36" ♈` | `360°` seam normalization |
| **T6** | `75.5000°` | `15°30'00" ♊` | `104.5000°` | `14°30'00" ♋` | `284.5000°` | `14°30'00" ♑` | Solstitial mirror pair |
| **T7** | `222.2500°` | `12°15'00" ♏` | `317.7500°` | `17°45'00" ♒` | `137.7500°` | `17°45'00" ♌` | Negative intermediate `180-222.25` |
| **T8** | `342.5000°` | `12°30'00" ♓` | `197.5000°` | `17°30'00" ♎` | `17.5000°` | `17°30'00" ♈` | Quadrant IV symmetry |
| **T9 (Orb)** | `179.5°` vs `359.5°` | `29°30' ♍` vs `29°30' ♓` | `0.5° ♈` | — | — | — | `shortest_arc(0.5°, 359.5°) = 1.0°` HIT |
| **T10 ($\beta \neq 0$)** | Sun `(0°, 0°)` vs Moon `(180°, +5°)` | `0° ♈` vs `0° ♎` (`δ=+4.585°` at `ε=23.4393°`) | `180°` vs `0°` | — | — | — | **Antiscion = 0.0° exact** while **Decl. Parallel = MISS (`Δδ=4.585°`)** |
