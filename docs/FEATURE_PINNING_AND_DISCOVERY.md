# PARABOLA — Feature Pinning, Contextual Discovery & Universal Search (Phase 0)

**Directive Mandate:** *"Advanced functionality should be out of the way, but never out of reach."* Every feature — from a basic Natal Chart to `D150 Nadiamsa`, `Antiscia`, `Master of the Nativity`, or a saved 5-condition Temporal Query — is equally eligible for pinning onto the existing `DashboardScreen` and instantly discoverable via Universal Search and the Intent Bus.

---

## 1. Extending `DashboardScreen` & Persistence (`src/ui_theme.rs`)

### Zero Second Dashboard
Reuses existing [dashboard_screen.dart](file:///home/lr1029/dev/parabola_ui_flutter/flutter_ui/lib/screens/dashboard_screen.dart) (`_buildExploreToolsSection` & Vault Cases) and existing [src/ui_theme.rs](file:///home/lr1029/dev/parabola_ui_flutter/src/ui_theme.rs) (`UiPreferencesStoreFile` already persists `pinned_arabic_part_ids` and `pinned_fixed_star_ids`). Extend `UiPreferencesStoreFile` additively (`#[serde(default)]`) with:
- `pub exposure_level: String` (`"standard"` default | `"advanced"` | `"research"`)
- `pub pinned_dashboard_features: Vec<PinnedFeatureRef>`
- `pub recent_dashboard_features: Vec<String>`
- `pub chart_overlays: ChartOverlayPreferences`

### Eligible `PinnedFeatureKind` Values (Flat Equality — No Hierarchy Lockouts)
Every category shares equal first-class dashboard pin cards (live-bound to the active selected Case or Current Sky!):
1. `observatory_page` (e.g., `varga_explorer`, `shadbala`, `ashtakavarga`, `jaimini`, `panchanga`, `muhurta`, `varshaphala`, `antiscia`, `profections`, `master_of_nativity`).
2. `specific_varga` (`{"varga": "D9"}` or `{"varga": "D150", "convention": "unequal_150"}` — displays a compact live placement preview card right on Dashboard!).
3. `dasha_or_timing_widget` (e.g., active Vimshottari L1–L5 stack, Chara Dasha, ZR Spirit/Fortune, Annual Profection).
4. `strength_metric` (e.g., Shadbala summary bar, SAV bindu total, Almuten Figuris / Oikodespotes badge).
5. `special_point_or_overlay` (e.g., Antiscia contacts card, Special Lagnas, Upagrahas, saved Lot).
6. `saved_temporal_query` (pinned query ID showing next upcoming matching date window & 1-tap re-run).
7. `knowledgebase_article` (any `kb://...` slug, e.g., `kb://houses/house-10`, `kb://traditions/antiscia-contra-antiscia`).

Users can reorder, unpin, or configure any pin directly from the card's `...` menu or pin/unpin with 1 tap from inside any Observatory page or Search result.

---

## 2. Canonical Rust Tool Registry & Universal Search (`GetFeatureCatalog`, `SearchUniversal`)

Maintain **one canonical feature & alias catalog in Rust core** (`src/feature_registry.rs`), consumed identically by CLI (`parabola find <query>`) and Flutter GUI via `dispatch_intent_json` (`SearchUniversal { query, category_filter, include_kb, include_cases, include_saved_queries }`):

- **Categorized Results Returned:**
  1. **Calculations & Views:** `D150 (Nadiamsa)`, `D9 (Navamsha)`, `Shadbala`, `Ashtakavarga`, `Vimshottari (L1–L5)`, `Kalachakra`, `Atmakaraka (Jaimini)`, `Master of the Nativity (Almuten / Oikodespotes)`, `Antiscia & Contra-Antiscia`, `Panchanga`, `Muhurta`, `Varshaphala / Tajika`, `KP 249 Sub-Lords`, `Distributions through Bounds`, `Primary Directions`, etc. (indexed with both Sanskrit IAST/ASCII, Greek, Latin, and plain English search aliases).
  2. **Observatory Pages** (navigates directly to the target screen).
  3. **Chart Overlays** (toggles overlay & offers Pin action).
  4. **Saved Vault Cases & Saved Temporal Queries** (`$PARABOLA_VAULT/cases/` & `queries/`).
  5. **Knowledgebase Entries** (`src/knowledge.rs` & `src/knowledge_zodiac.rs`, including Houses, Signs, Decans, Nakshatras, Sabians, Techniques).

Selecting a result navigates directly into the calculation/page for the active chart (<= 2 transitions from Dashboard!), or pins it to Dashboard directly from the trailing pin icon.

---

## 3. Contextual Discovery via Intent Bus (`src/intent.rs`)

Instead of inventing a parallel contextual popup system, every tappable chart element resolves its structured context actions through existing `Command` intents:
- **Tap a Planet (`Sun..Saturn/Rahu/Ketu`):** Exposes bottom-sheet quick chips: `Natal Dignity / Shadbala`, `All Vargas (D1–D60 / D150)`, `Ashtakavarga Contributors`, `Dasha / ZR Role`, `Antiscia & Contra-Antiscia Mirror`, `Transit Windows`, `Open Knowledgebase (kb://bodies/...)`, `Pin Metric`.
- **Tap a House (`1st..12th` / Bhava):** Exposes `House Topics & Bhāvāt Bhāvam`, `Bhava Bala & Lord Condition`, `Arudha Pada (A_n)`, `Open Knowledgebase (kb://houses/house-n)`.
- **Tap an Antiscion / Mirror Chord:** Exposes `Reflected Degree & Target`, `Declination & Latitude Check`, `Historical/Future Transits`, `Open kb://traditions/antiscia-contra-antiscia`, `Pin Antiscia Card`.
- **Tap a Divisional Chart / Dasha Period:** Exposes `Placements & Dignities`, `Birth-Time Sensitivity (±Δt)`, `Sub-Periods (L1–L5)` / `Conjunctions & Active Yogas`, `Pin Division / Pin Dasha`.
