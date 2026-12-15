# PARABOLA — Master Calculation Convention Matrix & Profiles (Phase 0)

**Purpose:** Define explicit, serializable calculation conventions across Tropical, Hellenistic, Medieval, Modern, Classical Parashari, Jaimini, Tajika/Varshaphala, KP, and Nadi systems so competing traditions are **never silently collapsed** into one undocumented assumption.  
**Core Reuse:** Extends `laminar_one::sidereal::SiderealConfig` ([SIDEREAL_ENGINE.md](SIDEREAL_ENGINE.md)) and `DefaultChartSettings` (`src/ui_theme.rs:548`) into a portable `parabola-profile-v1` schema emitting an additive `PPROF-v1-<hex>` provenance digest without altering existing `L1SID-v1-...` hashes.

---

## 1. Sidereal Ayanamsa Convention Matrix (`laminar_one::sidereal`)

| Convention | PARABOLA `Ayanamsha` Variant | `SE_SIDM_*` | Anchor / Epoch Definition | Recommended `SiderealPreset` | JHora / Maitreya Support |
| :--- | :--- | :---: | :--- | :--- | :--- |
| **Lahiri / Chitra Paksha** | `Ayanamsha::Lahiri` *(default)* | `1` | ICRC 1956 (`JD 2435553.5 TT`, `23.245524743°`; Spica `~180°` at 1956) | `LegacyDefault` | JHora classic baseline; Maitreya default |
| **Lahiri Variants** | `Lahiri1940`, `LahiriVp285`, `LahiriIcrc` | `43, 44, 46` | 1940 Darpan / 285 CE Vernal Point / 1956 ICRC | `LegacyDefault` | Supported via ID |
| **True Citra (Spica-locked)** | `Ayanamsha::TrueChitrapaksha` | `27` | Physical α Vir (Spica + proper motion) pinned continuously at `180°00'00"` | `StarLockedSpica` or `LegacyDefault` (`reference preset 27`) | JHora "True Chitrapaksha" |
| **B.V. Raman** | `Ayanamsha::Raman` | `3` | `J1900.0` (`JD 2415020.0`), `21°00'50.30"` (`~1°27'` < Lahiri) | `LegacyDefault` | JHora / Maitreya supported |
| **KP Classic (Old)** | `Ayanamsha::Krishnamurti` | `5` | `J1900.0`, `22°21'44.70"` (`~6'` < Lahiri) | `LegacyDefault` | JHora "Krishnamurti (old)" |
| **KP New / Senthilathiban** | `Ayanamsha::KrishnamurtiVp291` | `45` | `21 Mar 291 CE 06:10:29 TT` zero-point, Vondrák 2011 | `LegacyDefault` | JHora "KP New / Senthilathiban" |
| **KP Straight-Line (Research)** | `Ayanamsha::Custom(...)` | `255` | Linear `50.2388475"/yr` from `291 CE` zero-epoch | Custom polynomial / user offset | JHora "KP Straight Line" |
| **Sri Yukteshwar** | `Ayanamsha::Yukteshwar` | `7` | `499 CE` (`JD 1903396.8125`), `~1°23'` < Lahiri | `LegacyDefault` | JHora / Maitreya supported |
| **Fagan–Bradley** | `Ayanamsha::FaganBradley` | `0` | `B1950.0` (`SVP = 335°57'28.64"` → `24.042044444°`) | `LegacyDefault` / `SolarSystemInvariablePlane` | JHora / Maitreya supported |
| **Pushya Paksha** | `Ayanamsha::TruePushya` | `29` | δ Cancri (Asellus Australis) pinned at `106°00'00"` (`16° Cancer`) | `FixedStarBound` or `LegacyDefault` | P.V.R. Narasimha Rao JHora recommended preset |
| **Surya Siddhanta** | `Ayanamsha::Suryasiddhanta` (+ ID `22`) | `21, 22` | `499 CE` equinox with True / Mean Sun alignment | `LegacyDefault` | JHora supported |
| **Custom / Star Anchor** | `Ayanamsha::Custom(CustomAyanamsha)` | `255` | Arbitrary epoch, model & offset OR `StellarAnchor` + target λ | Custom validated `SiderealConfig` | Full custom reproducibility |

*(Phase 0 Hygiene Note: Add missing CLI parse aliases in `ayanamsha.rs`: `kp_new`/`senthilathiban` -> `#45`, `pushya_paksha` -> `#29`, `surya_siddhanta` -> `#21`, and reconcile the `0.66"` display-comment mismatch between `ayanamsha.rs:272` and `:306` to `23.245524743°`.)*

### JHora Projection Plane Note
JHora's **"Projection onto Mean Sun-Earth Plane (Vishnunabhi)"** maps directly onto PARABOLA's existing `SiderealPreset::SolarSystemInvariablePlane` (`SE_SIDBIT_SSY_PLANE`, Souami & Souchay 2012 fixed invariable plane). Parity suites must match `ProjectionMethod` (`TraditionalAyanamshaSubtraction` vs `SolarSystemPlaneProjection`), because they diverge by several arcminutes over secular spans.

---

## 2. Lunar Node Conventions (`True` vs. `Mean`)

Across all Jyotish traditions, **Ketu is strictly antipodal** to Rahu (`λ_Ketu = (λ_Rahu + 180°) mod 360°`, `β_Ketu = −β_Rahu (= 0°)`, `v_Ketu = v_Rahu`). Mean Node (`SE_MEAN_NODE = 10`) is strictly retrograde (`−0.0529538°/d`); True Node (`SE_TRUE_NODE = 11`) oscillates up to `±1°47'` and turns prograde ~17% of the time.

| System / Software | Default Node | Rationale & Configurable Overrides |
| :--- | :--- | :--- |
| **Classical Parashari / BPHS** | **Mean Node** | Aligns with Siddhantic/Panchanga tables (always retrograde); True Node selectable. |
| **Jaimini / JHora / Maitreya** | **Mean Node** | Default parity across JHora & Maitreya; True Node selectable (note Rath/Narasimha Rao frequently test both). |
| **KP (Krishnamurti Padhdhati)** | **True Node** | Standard across modern KP software (KPAstro, KPStarOne); Mean selectable for historical KSK tables. |
| **Tajika / Varshaphala** | **Excluded** from Varshesha/Yogas/Sahams; **Mean** in chart | Classical 7-Graha system (`Sun..Saturn` only); Rahu/Ketu plotted for D1 visual reference only. |
| **Tropical (Hellenistic/Modern)** | **True** *(modern)* / **Mean** *(traditional/Horary)* | Preserved via `DefaultChartSettings.node_type`. |

---

## 3. House Cusp vs. Bhava Madhya Representation (`src/ops.rs`)

PARABOLA explicitly distinguishes **Western House Cusps** (0% start boundary of a house) from **Jyotish Bhava Madhyas** (peak/midpoint of a house, bounded by **Bhava Sandhis**).

| House System | Code | What `Ascendant` Represents | House $i$ Extent | Primary Traditions |
| :--- | :---: | :--- | :--- | :--- |
| **Whole Sign (Rashi-as-Bhava)** | `'W'` | Lies anywhere inside Sign 1 | `[30°·((s_asc + i − 1) mod 12), +30°)` | Classical Parashari, Jaimini, Tajika, Hellenistic |
| **Sripati (Bhava Chalita)** | `'S'` | **Bhava Madhya 1** (`MC` = Bhava Madhya 10) | `[Sandhi_i, Sandhi_{i+1})` where `Sandhi_i = mid(Madhya_{i-1}, Madhya_i)` of Porphyry trisection | Classical Bhava Chalita, Shadbala Bhava Bala |
| **Vedic Equal (Sama Bhava / Vehlow)** | `'V'` | **Bhava Madhya 1** (`Asc` at exact midpoint) | `[Asc − 15° + 30°(i−1), Asc + 15° + 30°(i−1))` | Sama Bhava Chalita (distinct from Western `'E'`!) |
| **Western Equal** | `'E'` | **Start (0%)** of House 1 | `[Asc + 30°(i−1), Asc + 30°·i)` | Western Equal; JHora "Equal (Lagna is start)" |
| **Placidus** | `'P'` | **Start (0%)** of House 1 | Semi-arc time trisection (`|φ| ≤ 66.56°`, Porphyry fallback near poles) | KP & KP Prashna, Modern Tropical |
| **Porphyry / Alcabitius / Regiomontanus / Campanus** | `'O','B','R','C'` | **Start (0%)** of House 1 | Quadrant trisection by ecliptic / RA / prime vertical | Medieval (`B`, `R`), Traditional Horary (`R`), Spatial (`C`) |

---

## 4. Sunrise & Sunset Horizon Conventions (`swe_rise_trans`)

Every diurnal calculation (Vara weekday boundary, Panchanga Udaya Tithi, Special Lagnas `BL/HL/GL/PP`, Gulika/Mandi, Choghadiya, Planetary Hour, Varshaphala Day/Night) must declare one explicit `RiseSetConvention`:

| Variant | Astronomical Meaning | legacy `rsmi` flags | Horizon Depression $h_0$ | Mid-Lat Offset vs (A) | Primary Usage |
| :--- | :--- | :--- | :---: | :--- | :--- |
| **`UpperLimbApparent`** *(Civil/Drik Default)* | Sun's upper limb on refracted horizon (`1013.25 hPa, 15°C`) | `SE_CALC_RISE` / `SE_CALC_SET` | `~−0°50'` | `0 s` baseline | Drik Panchang, Rashtriya Panchang, Ibn Ezra Day/Hour |
| **`DiscCenterApparent`** | Center of Sun's disc on refracted horizon | `SE_CALC_RISE \| SE_BIT_DISC_CENTER` | `~−0°34'` | `+1m 15s .. +1m 35s` | Selected South Indian almanacs |
| **`DiscCenterGeometric`** *(Traditional Jyotish/JHora)* | Geometric center on true `0°` horizon, no refraction | `SE_CALC_RISE \| SE_BIT_DISC_CENTER \| SE_BIT_NO_REFRACTION` *(or `SE_BIT_HINDU_RISING`)* | `0°00'` | `+3m 30s .. +4m 15s` | *Surya Siddhanta*, BPHS Special Lagnas/Upagrahas, JHora |

Elevation policy: `SeaLevelZero` (`0.0 m`, standard Drik/JHora) vs `TopographicSiteElevation` (`elev_m` geometric dip when refraction is active). Polar circumpolar handling (`|φ| > 65.7°`) is specified in [ASTRONOMICAL_VALIDATION.md](ASTRONOMICAL_VALIDATION.md).

---

## 5. Comprehensive System & School Separation Matrix

| Dimension | Classical Parashari | Jaimini Sutras | Tajika / Varshaphala | KP (Krishnamurti) | Hellenistic | Medieval | Modern Tropical |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Zodiac** | Sidereal (`Lahiri`) | Sidereal (`Lahiri`) | Sidereal (`Lahiri`) | Sidereal (`KP VP291` / `#5`) | Tropical (`0° Aries`) | Tropical (`0° Aries`) | Tropical |
| **Nodes** | Mean | Mean *(7/8 toggles)* | Excluded from Yogas/Sahams | **True** + Node Agent | Excluded from traditional dignities | Excluded from Almuten | True / Mean |
| **Houses** | `'W'` + `'S'`/`'V'` Chalit | Strictly `'W'` | `'W'` (D1) | **`'P'` Placidus** | **`'W'` Whole Sign** | `'B'` Alcabitius / `'R'` Regiomontanus | `'P'` / `'W'` / `'O'` |
| **Aspects** | Graha Drishti (7th; Ma 4/8, Ju 5/9, Sa 3/10) | **Rashi Drishti** (sign-to-sign symmetric) | **Tajika** (1/3/4/5/7/9/10/11 + Deeptamsa orbs) | Western orbs + Star/Sub links | Whole-sign Ptolemaic + Overcoming | Orbs + Reception | Harmonic + Declination + Antiscia |
| **Bounds / Vargas** | Shodashavarga (`D1–D60`) | `D1` + `D9` (Karakamsa/Svamsa) | `D1, D3, D9` + Egyptian Hadda | **249 Sub-Lords & 2193 Sub-Subs** | **Egyptian Bounds** | Egyptian / Ptolemaic Bounds | Decans / Harmonics |
| **Master / Strength** | Shadbala, Vimsopaka, Ashtakavarga | Swami & Rashi Bala, 7/8 Chara Karakas | **Panchavargeeya Bala**, Varshesha | ABCD Significators & CSL | **Oikodespotes & Kurios** | **Almuten Figuris** (Ibn Ezra) | Chart Ruler / Final Dispositor |
| **Timing** | Vimshottari (L1–5), Ashtottari, Kalachakra, Yogini | Chara, Narayana, Sthira, Shoola | Muntha, Mudda, Patyayini | Vimshottari Star/Sub/Sub-Sub + RP | **ZR (L1–8)**, Profections, Distributions | Firdaria, Profections, Primary Directions | Progressions, Solar Arc, Returns |

### 5.1 Aspect orb profiles (`DefaultChartSettings.orb_profile`)

Flat per-aspect orbs (`ASPECT_STD`: conj/opp 8°, trine/square 6°, sextile 4°, quincunx 3°) remain the default for modern work. Traditional work should select the **planetary moiety** profile, where each classical planet has a full orb radius and the aspect's maximum separation from exactness is half the sum of the two radii.

| Planet | Full orb radius | Moiety pair example |
| :--- | :---: | :--- |
| Sun | 15° | Sun–Moon → (15+12)/2 = **13.5°** |
| Moon | 12° | Mercury–Saturn → (7+9)/2 = **8°** |
| Mercury | 7° | Mars–Jupiter → (8+9)/2 = **8.5°** |
| Venus | 7° | Sun–Saturn → (15+9)/2 = **12°** |
| Mars | 8° | |
| Jupiter | 9° | |
| Saturn | 9° | |

Profiles: `standard`, `tight` (×0.6), `wide` (×1.35), `luminary_boost` (×1.25 for Sun/Moon aspects), `hellenistic_3deg` (uniform 3° cap), `uranian_1_5deg` (uniform 1.5°), `moiety_classical` (five Ptolemaic aspects only, classical planets only; minor aspects and non-classical bodies fall back to the flat base orb), `custom` (×`orb_scale`). Radii follow Demetra George / Lilly as corroborated by `astro-kb` notes. See [CORPUS_CONVENTIONS_AUDIT.md](CORPUS_CONVENTIONS_AUDIT.md) §2.1.

---

## 6. Serializable `parabola-profile-v1` Schema & Provenance (`PPROF-v1`)

Stored as open human-readable JSON/TOML under `$PARABOLA_VAULT/profiles/<id>.json` and backed up in `.parabola-backup`. Referenced optionally by `CaseChartRecord.calculation_profile_id: Option<String>` (`#[serde(default)]` for 100% backward compatibility):

```json
{
  "schema": "parabola-profile-v1",
  "id": "classical_parashari_lahiri",
  "name": "Classical Parashari (Lahiri / Whole Sign)",
  "traditionLens": "vedic",
  "astronomical": {
    "zodiacMode": "sidereal",
    "siderealPreset": "swiss_eph_default",
    "ayanamshaKey": "lahiri",
    "nodeType": "mean",
    "coordinateCenter": "geocentric",
    "positionMode": "apparent",
    "sunriseConvention": "disc_center_geometric",
    "houseSystem": "W",
    "chalitHouseSystem": "S"
  },
  "jyotish": {
    "d2Hora": "parashara",
    "d3Drekkana": "parashara",
    "d24Siddhamsha": "parashara_forward",
    "d30Trimshamsha": "parashara_unequal",
    "d108Mode": "d9_of_d12",
    "d150Nadiamsa": "equal_150",
    "dashaYearBasis": "savana_360",
    "shadbalaCheshtaMode": "surya_siddhanta_kendra",
    "shadbalaAyanaObliquity": "bphs_23_45",
    "gulikaMandiProfile": "distinct_bphs_vs_phaladeepika",
    "ashtakavargaTable": "bphs_standard",
    "jaiminiKarakas": "kn_rao_7_fixed",
    "arudhaException": "parashara_rath_standard"
  },
  "tropical": {
    "boundsProfile": "egyptian",
    "triplicityProfile": "dorothean",
    "masterMethod": "auto_by_lens",
    "almutenVariant": "ibn_ezra_zoller",
    "antisciaOrbProfile": "classical_tight_1_5",
    "antisciaZodiacFrame": "tropical_solstice",
    "combustionOrbSunDeg": 8.5,
    "underBeamsDeg": 15.0,
    "cazimiDeg": 0.2833333333333333
  },
  "panchanga": {
    "lunarMonthConvention": "amanta",
    "solarMonthCutoff": "tamil_sunset",
    "horaMode": "unequal_seasonal",
    "yogaExclusionMode": "classical_ghati_proportional",
    "vishtiMode": "reject_all_vishti"
  }
}
```

## 7. Progressions, returns, and the electional suite

Every item below is exposed three ways: as a Rust engine function, as a
`ResearchCommand` intent (`Command::Research` on the Aphelion intent bus), and
as a CLI subcommand and Observatory panel.

### 7.1 Secondary progressions and solar arc
- **Secondary progression** (`compute_secondary_progression_chart`): the
  day-for-a-year key, 1 ephemeris day after birth = 1 tropical year of life
  (`age_days = (target_jd − birth_jd) / 365.24219878`). Houses are recomputed at
  the progressed moment for the birthplace by default ("quotidian" angles, which
  turn once per year of life). `angles: "solar_arc"` (CLI `--solar-arc-angles`)
  moves the natal MC by the solar arc in longitude instead and derives the
  Ascendant and cusps from it; the Progressions screen uses this, as most chart
  software does. Intent `secondary_progression`; CLI `parabola tropical progressed`.
- **Solar arc directions** (`compute_solar_arc_chart`): the progressed Sun's
  day-for-a-year displacement is added to every natal body, lot, angle and cusp.
  Compare with the natal chart's own houses to read directed bodies against the
  radix.
- **Explicit returns** (`compute_planet_return`): a root find on the body's
  longitude against its natal value, backed off by a body-specific orbital
  period. Works for Sun, Moon, Mercury … Pluto, not just the luminaries. Intent
  `planetary_return`; CLI `parabola tropical planet-return --body Jupiter`.
  The dedicated solar/lunar path (`compute_solar_or_lunar_return`) remains the
  fast default for the two luminaries.

### 7.2 Planetary hours
`compute_planetary_hours` divides the **computed** sunrise-to-sunset arc into
twelve unequal day hours and sunset-to-next-sunrise into twelve unequal night
hours, then walks the Chaldean sequence from the planetary day ruler. The
planetary day is the local sunrise-to-sunrise day containing `jd_ut`: the
function prefers the sunrise already passed (probing one day back), so an
afternoon or pre-dawn chart is not silently rolled into the next day's ruler.
At latitudes where the Sun neither rises nor sets the function returns
`polar_regime: true` with a status note rather than inventing hours.

### 7.3 Horary judgment
`judge_horary` assigns the Ascendant ruler to the querent and the ruler of the
chosen quesited house to the matter. It reports applying/separating contacts,
translation of light, **collection of light**, refranation, prohibition,
besiegement, mutual reception, essential dignity, and Moon void-of-course.
Reception is checked across all five essential dignities (domicile, exaltation,
triplicity, bound and face), not only domicile/exaltation. Refranation is
attributed to the **faster** significator — the body that applies — so a slower
retrograde planet in the same aspect does not falsely refranate a direct
application. Besiegement (separating from one malefic and applying to the other
within 7°) is reported as an affliction without overriding the perfection
mechanism. The verdict string (`perfects`, `translation`, `collection`,
`refranation`, `prohibition`, `no perfection`) is heuristic guidance over these
factors, never a deterministic prediction.

### 7.4 Decumbiture and mundane cycles
- **Decumbiture** (`compute_decumbiture`) reads the 6th-house (illness) lord and
  Ascendant lord as the primary significators, and reports the 8th-house (death)
  and 12th-house (confinement / end of the illness) lords alongside them. It
  flags the classical crisis days (7, 14, 21, 28) from the Moon's phase. These
  are advisory notes, never medical advice.
- **Mundane** (`compute_mundane_report`) lists Aries ingresses and
  Jupiter–Saturn grand conjunctions in a window, marking trigon shifts.

### 7.5 Electional search and alerts
`search_elections` scans moments at a configurable step and scores six weighted
components — Moon condition (benefic/malefic contacts and phase), planetary
day/hour rulers, Ascendant lord condition, essential dignity of the category
significators, malefic contacts (inverted for surgery) and benefic contacts —
then applies a void-of-course veto as a separate gate. Category significators:

| Category | Primary | Secondary |
| :--- | :--- | :--- |
| Marriage | Venus | Moon |
| Business / Legal | Mercury | Jupiter |
| Travel | Moon | Mercury |
| Surgery | Moon | Saturn *(watched as hazard, inverted)* |
| Real estate / Home / Childbirth | Moon | Venus |
| General | Sun | Moon |

Optional `include_horary_judgment` applies the horary verdict as an extra
filter. Results carry `ELECTION_DISCLAIMER`: traditional heuristic guidance,
not deterministic prediction or professional advice.

Custom elections are stored in `<vault>/election_alerts.json`. An alert becomes
due when `target_jd_ut − lead_minutes/(24·60)` is reached; the notification bus
surfaces it under category `election`, honours the `elections` preference
toggle, and mirrors delivery/dismissal back into the election store. CLI:
`parabola elections search|hours|horary|decumbiture|mundane|alert-set|
alert-list|alert-delete|alert-due`.

### 7.6 Gandanta junctions
`compute_gandanta(sidereal_lon_deg, orb_deg)` tests a longitude against the
three water-to-fire knots: 0° Aries (Pisces–Aries / Revati–Ashwini), 0° Leo
(Cancer–Leo / Ashlesha–Magha) and 0° Sagittarius (Scorpio–Sagittarius /
Jyeshtha–Mula). It returns the nearest junction, its rashi and nakshatra names,
which side of the knot the point falls on, the distance, whether the nakshatra
is one of the six `Ganda Moola` mansions, and whether the point falls in the
narrow `Abhukta Mula` extreme at Jyeshtha–Mula. The radius is an argument; the
documented default is one pada (3°20′), because sources disagree (BPHS gives a
half-ghatika lagna zone). The flag is attached to `NakshatraAdvInfo`, so it is
available through the `nakshatra_adv` intent, `parabola jyotish nakshatra`,
and the Nakshatra & Ashtakoota Observatory panel. It is heuristic guidance,
not a prediction.

### 7.7 Vedic yogas and avasthas
`evaluate_yogas_raw` now includes the lunar pair-yogas **Sunapha** (planets in
the 2nd from the Moon), **Anapha** (12th from the Moon) and **Durudhara** (both
sides, which supersedes the two single-side forms), alongside the existing
Kemadruma absence test. It also evaluates **Adhi** (the three natural benefics
in the 6th–8th from the Moon or Lagna), **Amala** (a benefic in the 10th from
the Moon or Lagna) and **Kamala/Abja** (all seven grahas in kendras). All carry
the usual five-state strength qualification and classical citations.

`compute_shadbala_raw` completes the BPHS Lajjitadi set with **Trushita** (a
watery sign receiving only malefic rays) and **Kshobhita** (Sun with a malefic
in the same sign), and treats Saturn's company as a Kshudhita condition and
benefic company as a Mudita condition. These are descriptive avasthas, not
predictions.

### 7.8 Sudarshana Chakra
`compute_sudarshana` reads the same seven grahas through three reference frames
— Lagna, Chandra (Moon's sign as the 1st) and Surya (Sun's sign as the 1st) —
and lists each body's house in each frame. A body auspicious in all three frames
(1, 2, 4, 5, 7, 9, 10, 11) is marked `strong`; one in dusthanas (3, 6, 8, 12) in
all three is `weak`; the rest are `mixed`. Optional Rahu/Ketu are included when
supplied. It is a multi-frame reading, not a separate chart or a prediction.
Intent `sudarshana`; CLI `parabola jyotish sudarshana`.

### Canonical Provenance Separation
- **`L1SID-v1-<128bit>`** (`LaminarOne/src/sidereal/diagnostics.rs`): Covers Stage 1–5 astronomical frame & ayanamsha transform **unchanged** — guarantees zero breakage of existing tests and exports.
- **`PPROF-v1-<128bit>`** *(new Stage-6 metadata field)*: Canonical BLAKE3 digest over serialized sorted keys of `parabola-profile-v1` parameters active for a given chart or temporal query, guaranteeing exact reproducibility across Linux, Android, macOS, Windows, Flatpak, Snap, F-Droid, CLI, and GUI.
