# PARABOLA — Master of the Nativity Specification (Phase 0)

**Authority:** Agent F (Astronomer & Traditional Tropical Specialist)  
**Primary Sources:** Abraham Ibn Ezra (*Sefer ha-Moladot*, *Reshit Hokhmah*), Robert Zoller (*Tools & Techniques of the Medieval Astrologer*), Johannes Schöner (*Opusculum Astrologicum*, 1539 / Antonius de Montulmo), Porphyry (*Intro. to Tetrabiblos* Ch. 30), Antiochus of Athens (*Thesaurus*), Vettius Valens (*Anthologies* III.1–2).  
**Reuse Principle:** Built 100% atop PARABOLA's Tropical Essential/Accidental Dignity Engine ([TROPICAL_RESEARCH_ARCHITECTURE.md](TROPICAL_RESEARCH_ARCHITECTURE.md)), `src/lots.rs` (Lot of Fortune), `src/lunations.rs` (Prenatal Syzygy), and `swe_rise_trans` (Planetary Day/Hour). Zero parallel dignity code allowed.

---

## 1. Automatic Lens-Aware Design Contract

Master of the Nativity is a **derived synthesis** calculated automatically whenever the active knowledgebase/chart tradition lens enables it — never requiring users to hunt through separate calculators, yet never silently blending distinct historical methods into one synthetic invented score.

| Active Lens | Natal Overview Badge (Auto-Calculated) | Planet Detail Sheet Exposure | Default Suppressed Unless Toggled |
| :--- | :--- | :--- | :--- |
| **`hellenistic`** | **Oikodespotes** (Domicile & Bound) + **Kurios** (+ Chart Ruler) | Sect/Hayz, Egyptian Bound, Dorothean Triplicity, Planetary Joy, Bonification/Maltreatment, Porphyry decision trace | Ibn Ezra numeric point table, Modern outer rulerships |
| **`medieval`** | **Ibn Ezra Almuten Figuris** (+ Chart Ruler) | Full 5-dignity points (5/4/3/2/1), Day +7, Hour +6, House points, Hayz, Cazimi/Combust, Mutual Reception, Dispositor Tree | Modern outer rulerships, Jaimini Karakas |
| **`modern`** | **Chart Ruler (Trad. / Mod.)** + Final Dispositor | Sign/House/Aspects, Dispositor chain, OOB, optional Antiscia | Ibn Ezra point matrix, Porphyry Kurios checklist |
| **`vedic`** | **Lagnesha (Lagna Lord)** + **Atmakaraka** | Sidereal Rashi, Nakshatra/Pada, Shadbala/D9 summary | Western Bounds, Ibn Ezra Almuten |
| **`astronomy` / `uranian`** | No traditional Master badge (Physical Telemetry / 90° Dial) | Physical phase, elongation, magnitude / Uranians | Traditional Master determinations |

Users may pin any Master of the Nativity card permanently to `DashboardScreen` ([FEATURE_PINNING_AND_DISCOVERY.md](FEATURE_PINNING_AND_DISCOVERY.md)) regardless of active lens.

---

## 2. Method A — Ibn Ezra *Almuten Figuris* (`medieval` primary)

Evaluated strictly across the **7 classical planets** (`Sun..Saturn`) over **Five Hylegical Places**:
1. **Sun**
2. **Moon**
3. **Ascendant**
4. **Lot of Fortune** (sect-polarized Day/Night formula via `src/lots.rs`)
5. **Prenatal Syzygy (SAN)** — the exact longitude of the **New Moon or Full Moon immediately preceding `jd_ut`** (`jd_syzygy < birth_jd_ut`, solved via targeted `±32 day` lunation bracket around `birth_jd_ut` rather than a 400-day scan!).

### 2.1 Scoring Weights
- **Essential Dignity on each Hylegical Place:** Domicile **+5**, Exaltation **+4**, Triplicity **+3**, Bound (Term) **+2**, Face (Decan) **+1**.
- **Temporal Lords (Sunrise-to-Sunrise via `swe_rise_trans`, §4.1 of [ASTRONOMICAL_VALIDATION.md](ASTRONOMICAL_VALIDATION.md)):**
  - **Planetary Day Lord:** **+7**
  - **Planetary Hour Lord** *(unequal 1/12th day/night Chaldean order; polar meridian fallback tagged cleanly)*: **+6**
- **Accidental House Points (Ibn Ezra / Zoller Scale):**
  `1st: +12`, `10th: +11`, `7th: +10`, `4th: +9`, `11th: +8`, `5th: +7`, `2nd: +6`, `9th: +5`, `8th: +4`, `3rd: +3`, `12th: +2`, `6th: +1`.

### 2.2 Explicit Configurable Sub-Variants (`AlmutenVariant`)
- **`IbnEzraZoller`** *(Default)*: Egyptian Bounds, **all 3** Dorothean Triplicity lords receive `+3` on each place, Chaldean Faces, Day `+7`, Hour `+6`, Whole-Sign (or selected house system) Ibn Ezra house points.
- **`IbnEzraSectTriplicity`**: Only the **active sect** triplicity ruler receives `+3` per place (Day lord in diurnal chart, Night lord in nocturnal chart; optional Participating toggle).
- **`SchoenerMontulmo`**: Essential dignities on the 5 places + Montulmo's 1–5 house scale (`1/10 = +5`, `7/4 = +4`, `11/5 = +3`, `9/2 = +2`, `3 = +1`, `6/8/12 = 0`), omitting Day/Hour points, plus optional beholding/aspect check on the Ascendant.
- **Configurable Manuscript Flags:** `swap_8th_9th: bool` (`false` default: 9th=+5, 8th=+4; `true` swaps 8th=+5, 9th=+4), `require_witnessing_asc: bool` (`false` default: badges whether the winner stands in aversion to ASC rather than silently disqualifying it).

---

## 3. Method B — Hellenistic *Oikodespotes* & *Kurios* (`hellenistic` primary)

Following Porphyry (*Intro.* Ch. 30), Antiochus, and Vettius Valens (*Anthologies* III.1–2):

1. **Step 1 — Predominator (*Epikratetor*):**
   - **Day chart:** Check **Sun** first in strong Whole-Sign houses (angular/succedent `1, 10, 7, 4, 11, 5` or above-horizon Porphyry candidate set `{1, 10, 11, 7, 9}`). If eligible → **Sun**; else check **Moon**; if neither → **Ascendant** (or Prenatal Syzygy if angular per Porphyry toggle).
   - **Night chart:** Check **Moon** first, then **Sun**, else **Ascendant**.
   - *Provenance Requirement:* Expose exact step-by-step decision string (e.g., `"Day chart -> Sun in 10th (Angular) -> Predominator = Sun"`).
2. **Step 2 — Oikodespotes (*Master of the House*):**
   - Expose BOTH **Domicile Lord** of the Predominator's sign (Antiochus/Porphyry primary) AND **Egyptian Bound Lord** of the Predominator's exact degree (Valens/Porphyry). Highlight when a single planet holds both or aspects the Predominator.
3. **Step 3 — Kurios (*Lord of the Nativity*, Porphyry Ch. 30 Checklist):**
   Evaluate and display transparent ranking criteria (no opaque composite invention) across candidate planets:
   - Essential rulers of **Ascendant**, **Moon**, **MC / 10th house**, **Lot of Fortune**, and **Prenatal Syzygy**, PLUS any planet executing a **heliacal rising/setting or station within ±7 days** of birth.
   - Display explicit columns per candidate: `house_angularity`, `witnesses_asc_or_moon`, `in_sect`, `essential_dignity_hits`, `heliacal_proximity_days`.

---

## 4. Method C — Chart Ruler & Cross-Tradition Baseline (`modern` / `vedic`)

- **Modern / Tropical Chart Ruler:** Domicile ruler(s) of the Rising Sign (classical 7-planet primary + optional modern co-ruler for Scorpio/Aquarius/Pisces) paired with **Final Dispositor / Mutual Reception Loop** analysis.
- **Vedic (`vedic`):** Displays Sidereal **Lagnesha** (D1 Lagna lord) + Jaimini **Atmakaraka**, routing to [JAIMINI_SPECIFICATION.md](JAIMINI_SPECIFICATION.md).

---

## 5. Worked Reference Test Fixture (`IbnEzraZoller` vs. `IbnEzraSectTriplicity`)

### Input Chart Specification (Astronomically Self-Consistent)
- **Sect & Time:** Diurnal birth (`~20 min` before solar noon), **Sunday** → **Day Lord = Sun (+7)**, **6th Daylight Hour** (Sunday Chaldean sequence: Su, Ve, Me, Mo, Sa, **Ju**) → **Hour Lord = Jupiter (+6)**.
- **Ascendant:** `15°00' ♌` (`135.0°`, Whole Sign Houses: `1=Leo .. 12=Cancer`).
- **Planets:** Sun `10°00' ♉` (`10th, +11`), Moon `5°00' ♋` (`12th, +2`), Mercury `22°00' ♈` (`9th, +5`), Venus `25°00' ♓` (`8th, +4`), Mars `12°00' ♒` (`7th, +10`), Jupiter `18°00' ♋` (`12th, +2`), Saturn `10°00' ♎` (`3rd, +3`).
- **5 Hylegical Places:** Sun `10°00' ♉` (`40.0°`), Moon `5°00' ♋` (`95.0°`), ASC `15°00' ♌` (`135.0°`), Lot of Fortune Day (`ASC + Moon − Sun`) = `10°00' ♎` (`190.0°`), Prenatal Syzygy (New Moon) = `5°30' ♉` (`35.5°`).

### Essential Dignity Points Table (Egyptian Bounds, Dorothean Triplicities, Chaldean Faces)

| Hylegical Place | Domicile (+5) | Exaltation (+4) | Dorothean Triplicity (+3 ea) | Egyptian Bound (+2) | Chaldean Face (+1) | Checksum |
| :--- | :--- | :--- | :--- | :--- | :--- | :---: |
| **1. Sun (`10°00' ♉`)** | Venus (5) | Moon (4) | Venus (3), Moon (3), Mars (3) | Mercury (2) `[8–14°]` | Moon (1) `[10–20°]` | **21** |
| **2. Moon (`5°00' ♋`)** | Moon (5) | Jupiter (4) | Venus (3), Mars (3), Moon (3) | Mars (2) `[0–7°]` | Venus (1) `[0–10°]` | **21** |
| **3. ASC (`15°00' ♌`)** | Sun (5) | *None* (0) | Sun (3), Jupiter (3), Saturn (3) | Saturn (2) `[11–18°]` | Jupiter (1) `[10–20°]` | **17** |
| **4. Fortune (`10°00' ♎`)** | Venus (5) | Saturn (4) | Saturn (3), Mercury (3), Jupiter (3) | Mercury (2) `[6–14°]` | Saturn (1) `[10–20°]` | **21** |
| **5. SAN (`5°30' ♉`)** | Venus (5) | Moon (4) | Venus (3), Moon (3), Mars (3) | Venus (2) `[0–8°]` | Mercury (1) `[0–10°]` | **21** |
| **Vertical Checksum** | **25** | **16** | **45** | **10** | **5** | **101** |

### Per-Planet Tally & Winner Verification

| Planet | Ess. (All-3 Trip) | Day (+7) | Hour (+6) | House (WSH) | **Grand Total (`IbnEzraZoller`)** | *Total (`SectTriplicity`)* |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Venus** | **27** | 0 | 0 | 4 (8th) | **31 (WINNER)** | **31 (WINNER)** |
| **Sun** | 8 | 7 | 0 | 11 (10th) | **26** | **26** |
| **Moon** | 23 | 0 | 0 | 2 (12th) | **25** | **16** |
| **Mars** | 11 | 0 | 0 | 10 (7th) | **21** | **12** |
| **Jupiter** | 11 | 0 | 6 | 2 (12th) | **19** | **13** |
| **Saturn** | 13 | 0 | 0 | 3 (3rd) | **16** | **13** |
| **Mercury** | 8 | 0 | 0 | 5 (9th) | **13** | **10** |
| **Checksum** | **101** | **7** | **6** | **37** | **151** | **121** |

- **Result (`medieval`):** **Almuten Figuris = Venus (31 pts)** under both variants (flagging badge: *8th WSH aversion to ASC; casts sextiles to Sun/SAN and trine to Moon*).
- **Lens Comparison on Same Chart:** `modern` Chart Ruler = **Sun** (`♌` ASC); `hellenistic` Predominator = **Sun** (angular 10th) → **Oikodespotes** = **Venus** (Domicile) / **Mercury** (Egyptian Bound `8–14° ♉`).

---

## 6. Intent Bus, CLI & Test Plan
- **Intent Command:** `ComputeMasterOfNativity` (`"chart.master_of_nativity"`) returning structured breakdowns for all active/requested methods.
- **CLI:** `parabola master <case|chart>` with `--method almuten|hellenistic|ruler|all` and `--json`.
- **Verification:** Assert checksums `25+16+45+10+5 = 101`, `Grand Total = 151`, `Sect-Only = 121`, and exact Oikodespotes/Kurios selection on birth before sunrise (previous Day Lord) and near New Moon (strictly `< jd_ut` SAN).
