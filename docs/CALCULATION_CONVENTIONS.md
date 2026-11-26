# PARABOLA — Master Calculation Convention Matrix & Profiles (Phase 0)

**Purpose:** Define explicit, serializable calculation conventions across Tropical, Hellenistic, Medieval, Modern, Classical Parashari, Jaimini, Tajika/Varshaphala, KP, and Nadi systems so competing traditions are **never silently collapsed** into one undocumented assumption.  
**Core Reuse:** Extends `laminar_one::sidereal::SiderealConfig` ([SIDEREAL_ENGINE.md](SIDEREAL_ENGINE.md)) and `DefaultChartSettings` (`src/ui_theme.rs:548`) into a portable `parabola-profile-v1` schema emitting an additive `PPROF-v1-<hex>` provenance digest without altering existing `L1SID-v1-...` hashes.

---

## 1. Sidereal Ayanamsa Convention Matrix (`laminar_one::sidereal`)

| Convention | PARABOLA `Ayanamsha` Variant | `SE_SIDM_*` | Anchor / Epoch Definition | Recommended `SiderealPreset` | JHora / Maitreya Support |
| :--- | :--- | :---: | :--- | :--- | :--- |
| **Lahiri / Chitra Paksha** | `Ayanamsha::Lahiri` *(default)* | `1` | ICRC 1956 (`JD 2435553.5 TT`, `23.245524743°`; Spica `~180°` at 1956) | `SwissEphDefault` | JHora classic baseline; Maitreya default |
| **Lahiri Variants** | `Lahiri1940`, `LahiriVp285`, `LahiriIcrc` | `43, 44, 46` | 1940 Darpan / 285 CE Vernal Point / 1956 ICRC | `SwissEphDefault` | Supported via ID |
| **True Citra (Spica-locked)** | `Ayanamsha::TrueChitrapaksha` | `27` | Physical α Vir (Spica + proper motion) pinned continuously at `180°00'00"` | `StarLockedSpica` or `SwissEphDefault` (`swetest -sid27`) | JHora "True Chitrapaksha" |
| **B.V. Raman** | `Ayanamsha::Raman` | `3` | `J1900.0` (`JD 2415020.0`), `21°00'50.30"` (`~1°27'` < Lahiri) | `SwissEphDefault` | JHora / Maitreya supported |
| **KP Classic (Old)** | `Ayanamsha::Krishnamurti` | `5` | `J1900.0`, `22°21'44.70"` (`~6'` < Lahiri) | `SwissEphDefault` | JHora "Krishnamurti (old)" |
| **KP New / Senthilathiban** | `Ayanamsha::KrishnamurtiVp291` | `45` | `21 Mar 291 CE 06:10:29 TT` zero-point, Vondrák 2011 | `SwissEphDefault` | JHora "KP New / Senthilathiban" |
| **KP Straight-Line (Research)** | `Ayanamsha::Custom(...)` | `255` | Linear `50.2388475"/yr` from `291 CE` zero-epoch | Custom polynomial / user offset | JHora "KP Straight Line" |
| **Sri Yukteshwar** | `Ayanamsha::Yukteshwar` | `7` | `499 CE` (`JD 1903396.8125`), `~1°23'` < Lahiri | `SwissEphDefault` | JHora / Maitreya supported |
| **Fagan–Bradley** | `Ayanamsha::FaganBradley` | `0` | `B1950.0` (`SVP = 335°57'28.64"` → `24.042044444°`) | `SwissEphDefault` / `SolarSystemInvariablePlane` | JHora / Maitreya supported |
| **Pushya Paksha** | `Ayanamsha::TruePushya` | `29` | δ Cancri (Asellus Australis) pinned at `106°00'00"` (`16° Cancer`) | `FixedStarBound` or `SwissEphDefault` | P.V.R. Narasimha Rao JHora recommended preset |
| **Surya Siddhanta** | `Ayanamsha::Suryasiddhanta` (+ ID `22`) | `21, 22` | `499 CE` equinox with True / Mean Sun alignment | `SwissEphDefault` | JHora supported |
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

| Variant | Astronomical Meaning | Swiss Ephemeris `rsmi` Flags | Horizon Depression $h_0$ | Mid-Lat Offset vs (A) | Primary Usage |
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

### Canonical Provenance Separation
- **`L1SID-v1-<128bit>`** (`LaminarOne/src/sidereal/diagnostics.rs`): Covers Stage 1–5 astronomical frame & ayanamsha transform **unchanged** — guarantees zero breakage of existing tests and exports.
- **`PPROF-v1-<128bit>`** *(new Stage-6 metadata field)*: Canonical BLAKE3 digest over serialized sorted keys of `parabola-profile-v1` parameters active for a given chart or temporal query, guaranteeing exact reproducibility across Linux, Android, macOS, Windows, Flatpak, Snap, F-Droid, CLI, and GUI.
