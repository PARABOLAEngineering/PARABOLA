# PARABOLA — Advanced UI & Adaptive Presentation Architecture (Phase 0)

**Directive Mandate:** *"Complexity belongs in the computational engine, not in the user's face."* Do **NOT** build a second Dashboard, second chart viewer, or separate Tropical/Jyotish apps. Extend `DashboardScreen`, `ChartViewScreen`, `AppThemeController`, `UiPreferencesPayload` (`src/ui_theme.rs`), and the **14-symbol** C-ABI `dispatch_intent_json` bridge (`src/ffi.rs`).

---

## 1. Core Architectural Constraints & Single-Dashboard Doctrine

1. **Zero Duplication of Charts or Chrome:** Extend `ChartViewScreen` (supporting circular Wheel + North/South Indian Squares) and `DashboardScreen` (home workspace, explore grid, cases, search).
2. **Unified Calculation Context Switcher (`DefaultChartSettings`):** Switching `Tropical` ↔ `Sidereal` (or selecting a `parabola-profile-v1` preset like *Lahiri Parashari*, *Pushya Jaimini*, *KP VP291*, *Hellenistic*, *Medieval*, *Modern Tropical*) updates chart geometry, planetary details, Master of the Nativity, and the **Advanced Analysis** hub contextually — never opening a disconnected second app.
3. **Frozen 14-Symbol FFI + Full CLI Parity:** All UI commands dispatch JSON intents through `dispatch_intent_json` -> `src/intent.rs` (`AGENTS.md`), preserving pluggable alternative GUIs (TUI/GTK/Qt/CLI).

---

## 2. Standard / Advanced / Research Cognitive Exposure Levels

Stored locally in `PARABOLA_VAULT/ui_preferences.json` (`UiPreferencesStoreFile.exposure_level: "standard" | "advanced" | "research"`, default `"standard"`):
- **Standard:** Natal chart (Wheel or Vedic Square), planetary details, major aspects, basic transits, pinned user tools.
- **Advanced:** Unlocks observatory navigation cards for Divisional Charts (D1–D60), Shadbala/Dignities, Dashas/ZR, Ashtakavarga, Lots & Special Points, Yogas, Profections/Solar Returns.
- **Research:** Exposes alternate calculation profiles (`D2/D3/D24/D30/D108/D150`, Egyptian vs Ptolemaic Bounds, K.N. Rao vs Rath Jaimini), raw virupa/tick diagnostics, Birth-Time Sensitivity (`±Δt`), Multi-Condition Temporal Research Lab, and full `L1SID-v1` / `PPROF-v1` provenance.
- **Anti-Gatekeeping Invariant:** Exposure levels adjust **default menu density ONLY** — they never restrict computation, CLI commands, Universal Search, Knowledgebase access, or Dashboard Pinning (a `Standard` user may pin `D150` or `Antiscia` permanently to their main page with zero friction).

---

## 3. Compact "Advanced Analysis" Gateway (Single Entry Point)

Rather than bloating bottom navigation or app bars with 20+ icons, expose one compact **`Advanced Analysis`** hub reachable from the Chart Screen and Explore section, dynamically adapting its destination grid to active zodiac/tradition while keeping shared subsystems (`Transits / Research Lab`, `Knowledgebase`, `Special Points`) always accessible:

| Section | **Sidereal / Jyotish Observatory (12)** | **Tropical Observatory (11)** | **Shared Infrastructure Reused** |
| :--- | :--- | :--- | :--- |
| 1 | **Overview** (Asc, Moon Nak/Pada, active MD/AD, top Yogas/strength) | **Overview** (Sect, Master of Nativity by active lens, Chart Ruler) | Chart summary cards + automatic lens derivations |
| 2 | **Varga Explorer** (`D1–D60`, `D81`, `D108`, `D150` Nadiamsa + Sensitivity) | **Essential Dignities** (Bounds, Triplicity, Reception, Dispositor Tree) | Existing `VedicSquareChart` / Wheel / Planet table |
| 3 | **Planetary Strength** (`Shadbala`, `Bhava Bala`, `Vimsopaka`, `Avasthas`) | **Planetary Strength** (Sect/Hayz, Cazimi/Combust, Bonification, Speed) | Shared component breakdown bars & virupa/point badges |
| 4 | **Ashtakavarga** (7-BAV, SAV heatmap, Shodhana, Kakshya transits) | **Antiscia & Contra-Antiscia** (Solstice/Equinox mirrors & transits) | 12-sign heatmap / chord overlay painters |
| 5 | **Dasha Explorer** (Vimshottari L1–L5, Ashtottari, Kalachakra, Yogini) | **Zodiacal Releasing** (L1–L8, Loosing of the Bond, Peak Periods) | Shared hierarchical vertical timeline UI & date picker |
| 6 | **Jaimini** (7/8 Karakas, Arudhas, Rashi Drishti, Argala, Chara/Narayana) | **Lots & Arabic Parts** (7 Hermetic Lots, 154 Arabic Parts + filters) | Shared lot/point table & square/wheel overlays |
| 7 | **Nakshatra Explorer** (27 + Abhijit, Navatara, Tara/Chandra Bala, Koota) | **Time Lords** (Firdaria, Distributions through Bounds) | `NAKSHATRA_METAS` pictograms & KB links |
| 8 | **Yogas** (5-state deterministic filterable list + clause traces) | **Profections** (Annual/Monthly/Daily, Lord of the Year, `PROFECTION_HOUSES`) | Searchable status cards + provenance pills |
| 9 | **Panchanga** *(standalone utility + natal compare)* | **Directions & Progressions** (Primary Directions, Secondary, Solar Arc, Returns) | Shared date/location header + ephemeris card |
| 10 | **Muhurta** *(standalone 7-activity electional search)* | **Fixed Stars & Parans** (52 precessed stars, Heliacal phases) | Existing `fixed_stars.rs` & temporal window cards |
| 11 | **Varshaphala & KP** (Muntha, Varshesha, Tajika, 249/2193 Sub-Lords, Prashna) | **Modern Expansions** (Composite/Davison, Synastry, Relocation, Local Space, Harmonics) | Shared chart comparison & dual-wheel viewer |
| 12 | **Research Lab** (Multi-condition Temporal Query Engine + Provenance) | **Research Lab** (Unified `TemporalQueryEngine` + `powerglove-v1` + Export) | Shared query builder extending `pattern_search_screen.dart` |

---

## 4. Configurable Chart Overlays (`DefaultChartSettings`)

Extend `DefaultChartSettings` (`src/ui_theme.rs:548`) with `#[serde(default)]` `ChartOverlayPreferences`:
- Toggles for `Special Lagnas (BL/HL/GL/SL/VL)`, `Upagrahas (Gulika/Mandi/Aprakasha)`, `Arudha Padas (AL/UL/A2–12)`, `Lots / Sahams`, `Antiscia`, `Contra-Antiscia`, `Nakshatra Wheel` (already implemented), and `Bhava Madhyas` (`'S'`/`'V'`).
- **Default uncluttered:** Only standard natal chart bodies + cusps + optional user-saved defaults appear initially; every overlay is individually toggleable, inspectable via contextual tooltip (`show...TooltipPopover`), and pinnable.

---

## 5. Visualization Component Reuse & Accessibility
- Reuse `ChartWheelPainter`, `VedicSquareChart`, `NakshatraPictogramIcon`, existing Okabe–Ito colorblind-safe theme palettes (`src/ui_theme.rs`), WCAG 2.1 AA/AAA `audit_theme_contrast`, and semantic screen-reader labels (`flutter_ui/lib/accessibility/astro_semantics.dart`). Do **not** pull any external chart/graphing package.
