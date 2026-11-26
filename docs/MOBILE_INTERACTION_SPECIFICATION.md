# PARABOLA — Mobile-First Interaction Specification (Phase 0)

**Target Viewport Constraints:** Portrait mobile **`360×800`** primary constraint, scaling cleanly to **`1280×800`** desktop/tablet without layout overflow (`RenderFlex` overflow = test failure).  
**Navigation Depth Rule:** Common research workflows must complete in **`<= 3` meaningful transitions** from the Natal Chart (e.g., *Natal Chart → Tap Planet → Bottom Sheet Contextual Actions → Jump directly to D9 Varga / Shadbala / Dasha / Antiscia*).

---

## 1. Mobile vs. Desktop Adaptive Rules

### Avoid (Strictly Prohibited on Mobile)
- 16-chart Shodashavarga desktop grid walls squeezed into 360 px width.
- Permanently open navigation sidebars crowding the chart viewport.
- Multi-column dense virupa/bindu spreadsheets requiring awkward horizontal pan-and-zoom.
- Deeply nested stacked modal dialogs (> 2 modals deep).
- Truncated or sub-9 px illegible chart labels.

### Prefer (Standard Mobile Patterns Reusing Existing Widgets)
- Modal bottom sheets (`showModalBottomSheet` / `DraggableScrollableSheet`, matching existing `knowledgebase_sheet.dart`) for quick planet, house, antiscion, and tooltip inspections.
- Dedicated full-screen Observatory routes with concise top `DropdownButton`/pill selectors & horizontal swipe (`PageView`) where comparing sequential charts (D1, D2, D3 ... D150).
- Collapsible/expandable `ExpansionTile`-style breakdown cards (summary badge visible first; virupa components / clause traces revealed on tap).
- Vertical timelines with **Current Active Period pinned near top** and jump-to-date picker.

---

## 2. Per-Module Mobile Layout Specifications

| Module | `360×800` Portrait Phone Layout | `1280×800` Desktop / Wide Tablet Layout |
| :--- | :--- | :--- |
| **Varga Explorer (`D1–D150`)** | Compact division pill selector (`D1, D9, D10...` + `"All 16 / D81 / D108 / D150"` searchable sheet) + single swipeable Vedic Square / Wheel chart + planet filter dropdown + collapsible Vargottama / Pushkara / Sensitivity (`±Δt`) drawer. | Side-by-side selectable Divisional Chart matrix (2–4 charts) + synced interactive Planet × Varga comparison table + Sensitivity inspector pane. |
| **Planetary Strength (`Shadbala / Dignities`)** | Vertical planet card list (Rank, Planet glyph, Total Rupas vs Min bar, Strength badge) expanding in-place to show 6 Balas / 5 Essential Dignities / Avasthas / Bounds. | Planet × Component comparison matrix + clickable component detail inspector on right. |
| **Ashtakavarga** | Planet selector chip row (`SAV, Su, Mo, Ma, Me, Ju, Ve, Sa`) rendering one compact 12-sign Vedic Square heatmap (North/South style!) + collapsible Trikona/Ekadhipatya/Pinda/Kakshya sheet. | 12-sign SAV + 7-BAV side-by-side matrix grid + interactive Kakshya transit lookup panel. |
| **Dasha & ZR Explorer** | Vertical timeline reusing shared `Dasha/ZR` list card architecture: Active `Today` stack pinned sticky at top, tap period to expand sub-levels (L1→L5 or L1→L8), jump-to-date picker. | Split hierarchical multi-column drilldown (`L1 | L2 | L3 | L4–L5`) with synced transit bar. |
| **Jaimini Observatory** | Top segmented tab bar (`Karakas | Arudhas | Aspects & Argala | Dashas`) with compact expandable rows & whole-sign square view. | Two-column workspace: Karakas + Arudhas/Argala left, Rashi Drishti square & Chara/Narayana Dasha right. |
| **Yoga Explorer** | Filter chips (`StrictlySatisfied`, `Modified`, `Cancelled`) + live search + expandable cards showing participating planets, active Dasha status & classical clause trace. | Split searchable yoga list + full provenance/citation/cancellation detail pane. |
| **Nakshatra Explorer** | Current Moon/Asc/Planet Nakshatra header + swipeable 27 (+ Abhijit) card list with `NakshatraPictogramIcon`, Pada Navamsa pills, and Tara/Chandra Bala drawer. | 27-Nakshatra wheel + detailed Navatara Chakra / Ashtakoota synastry matrix. |
| **Panchanga & Muhurta** | Standalone date/location header + 5-Limb stacked cards + Today's Auspicious/Rahu/Abhijit timeline bar + bottom-sheet activity Muhurta finder. | Monthly calendar Panchanga view + live timeline subdivisions + configurable 7-activity Muhurta rule workbench. |
| **Tropical Expansions** | Single-chart Tropical Wheel with pill toggles (`Antiscia / Master of Nativity / Lots / Fixed Stars / Returns / Local Space`) + bottom-sheet planet inspector. | Wheel + contextual right-hand Inspector drawer + Ephemeris/Bounds/Almuten score matrix. |
| **Research Lab** | Step-by-step stacked condition chips (`+ Add Condition`) -> `Run Query` -> vertical matching date-window cards + `.pcalc.json` / CSV share sheet. | Split Query AST Builder + high-speed `IntervalSet` timeline results & provenance export panel. |

---

## 3. Mandatory Responsive & Accessibility Verification Gate
Every Phase 7 UI PR must include automated Flutter widget tests executed at **both** `Size(360, 800)` and `Size(1280, 800)` asserting zero overflow exceptions, minimum `48×48 dp` touch targets on interactive pills, `Semantics` labels for screen readers (`astro_semantics.dart`), and <= 3 taps from Natal Chart to deep subsystem views.
