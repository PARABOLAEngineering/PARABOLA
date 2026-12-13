# Corpus-vs-Code Convention Audit

**Scope:** The `astro-kb` note corpus (227 read books, including 36 Faces and 31 OCR-recovered scans) checked against the astrology code in `crates/parabola-astro` and `crates/parabola-store`. The goal is to confirm that implemented conventions match the primary sources, and to surface techniques the corpus describes that the app does not yet implement.

**Date:** 2026-12-07
**Corpus snapshot:** 116,740 compiled notes from 224 books (227 books read, 7 skip-only for documented extraction reasons); 36 Faces (743 notes) fully read, OCR-complete and image-reviewed. Every figure/page review item has been resolved (§6).

---

## 1. Verified Correct (no change needed)

These were checked against primary-source notes and match to the degree/order.

| Convention | Code location | Corpus source(s) | Result |
| :--- | :--- | :--- | :--- |
| Chaldean face (decan) lords | `tropical/dignity.rs::face_lord` (`Ma, Su, Ve, Me, Mo, Sa, Ju` from 0° Aries) | 36 Faces; Firmicus; Manilius notes | ✅ Order and 10° steps correct. 36 Faces distinguishes the Chaldean face lord from the *Drekkana* (triplicity) ruler, which the code also models separately in the Vedic module. |
| Egyptian bounds and degree totals | `EGYPTIAN_BOUNDS` (`dignity.rs:140`), sum test `(57,79,66,82,76)` | 36 Faces; Egyptian/Greek bound tables | ✅ Saturn 57°, Jupiter 79°, Mars 66°, Venus 82°, Mercury 76° — sums 360. |
| Lilly and Critical-Greek bounds | `LILLY_BOUNDS`, `CRITICAL_GREEK_BOUNDS` | Lilly; Greek-Ptolemaic notes | ✅ Totals `(57,80,65,82,76)` and `(57,79,66,82,76)` match; Gemini Critical-Greek row verified against notes. |
| Tropical exaltations | `ClassicalPlanet::exalt_sign_and_deg` | Ptolemy, Lilly, Bonatti | ✅ Sun 19° Ari, Moon 3° Tau, Mercury 15° Vir, Venus 27° Pis, Mars 28° Cap, Jupiter 15° Can, Saturn 21° Lib. |
| Triplicity rulers (Dorothean + Ptolemaic/Lilly) | `triplicity_lords` | Dorotheus; Lilly; Brennan | ✅ Water day Venus/Mars/Moon, night Mars/Venus/Moon; Ptolemaic profile correctly omits the participating ruler. |
| Planetary joys | `joy_house` (`dignity.rs:80`) Mer 1, Moon 3, Ven 5, Mar 6, Sun 9, Jup 11, Sat 12 | Hellenistic notes, Paulus, Rhetorius | ✅ Matches. |
| Sect / hayz | `SectAlignment` (`Hayz`, `HalbhInSect`, `Mixed`, `ContraryToSect`) | Hellenistic sect doctrine | ✅ Diurnal/nocturnal planet assignment correct; Moon/Venus/Mars nocturnal, Sun/Jupiter/Saturn diurnal. |
| Hermetic lots formulas | `arabic_parts.rs` Fortune, Spirit, Eros, Victory, Necessity, Courage, Nemesis | Brennan; Vettius Valens notes | ✅ Day `ASC + Moon − Sun` for Fortune / `ASC + Sun − Moon` for Spirit, with the night swap, and the correct Eros/Victory/Necessity/Courage/Nemesis pairs. |
| Firdaria tables | `tropical/timing.rs` `DIURNAL_FIRDARIA`, `NOCTURNAL_FIRDARIA`, `BONATTI_NOCTURNAL_FIRDARIA` | Abu Ma'shar; Bonatti | ✅ Years (Sun 10, Ven 8, Mer 13, Moon 9, Sat 11, Jup 12, Mar 7, NN 3, SN 2) and the Bonatti nocturnal node placement (after Mars) correct. |
| Zodiacal Releasing + Loosing of the Bond | `zr.rs` `compute_subperiods`, `annotate_zr_fortune_flags` | Valens; Brennan | ✅ L1 sign years, sub-period scaling, jump to the opposite sign on the *second* return, and Fortune-relative Peak/Pre-Peak/Post-Peak flags all present. |
| Annual profections + house joys | `tropical/timing.rs` `ProfectionSpec` | Hellenistic/medieval notes | ✅ 1st/3rd/5th/6th/9th joy assignments and Greek house names present. |
| Primary directions (Naibod key) | `tropical/timing.rs` `compute_primary_directions` | Naibod, Placidus notes | ✅ Naibod key implemented; conventional/converse handled. |
| Declination aspects (parallel / contraparallel) | `chart_calc.rs` `include_declination_aspects` | Lilly; modern notes | ✅ Parallel `|dec_a − dec_b| ≤ orb`, contraparallel `|dec_a + dec_b| ≤ orb` with applying detection. |
| Shadbala dig bala | `vedic/shadbala.rs` | BPHS, Horasara, Saravali | ✅ Strength peaks opposite the weakest cusp: Jup/Mer at ASC, Moon/Ven at IC, Sat at DSC, Sun/Mar at MC. |
| Indian vs tropical exaltation degrees | `vedic/mod.rs::Graha::exaltation_deg` | BPHS (Indian degrees) | ✅ Separate table (Sun 10°, Jupiter 5° Cancer, Saturn 20° Libra) correctly kept apart from the Ptolemaic tropical degrees. |
| Nakshatra lords and Vimshottari years | `vedic/nakshatras.rs` | BPHS; Muhurta texts | ✅ 27-mansion order, lords, and 7/20/6/10/7/18/16/19/17 years correct. |
| Ashtakavarga SAV/BVA totals | `vedic/ashtakavarga.rs` | BPHS; Brihat Jataka | ✅ Test asserts SAV 337, Sun BAV 49, Venus BAV 52. |
| Combustion orbs | `vedic/mod.rs` combustion distance | Muhurta/Vedic notes | ✅ Moon 12°, Mars 17°, Mercury 14° (12° retro), Jupiter 11°, Venus 10° (8° retro), Saturn 15°. |
| Moon void-of-course | `lunations.rs`, `analysis.rs` | Horary notes | ✅ Present for the Moon (the primary horary VOC body). |
| Antiscia / contra-antiscia | `tropical/antiscia.rs` | Lilly, modern notes | ✅ Reflection across Cancer/Capricorn solstice axes; bodily antiscion via declination with OOB guard. |
| Composite / Davison charts | `tropical/charts.rs` | Modern relationship notes | ✅ Circular midpoint and 3D geodesic midpoint methods both present. |
| Tajika / muntha / sahams | `tajika.rs`, `arabic_parts.rs` | Tajik/Varshaphala notes | ✅ Varshaphala year-lord, muntha, and Tajika saham category present. |
| Jaimini arudha / karakamsa / chara | `jaimini/` | Jaimini Sutras notes | ✅ Arudha padas, karakas, and rasi dashas present. |

---

## 2. Divergences (implemented but not matching the sources)

### 2.1 Aspect orbs are flat, not planetary moieties

`chart_calc.rs:177` (`ASPECT_STD`) uses one orb per aspect, not per planet:

```
Conjunction 8°, Opposition 8°, Trine 6°, Square 6°, Sextile 4°, Quincunx 3°
```

The corpus is explicit that traditional practice uses **planetary moieties** (half the sum of each planet's orb), not a single per-aspect number:

- Demetra George, *Ancient Astrology* — doctrine of moiety: Sun 15°, Moon 12°, Mercury/Venus 7°, Mars 8°, Jupiter/Saturn 9°.
- William Lilly, *Christian Astrology* — Saturn/Jupiter 9°, Sun 15°, Mars/Venus/Mercury 7°.
- *Elements of Astrology* (Browne) — Saturn 10°/9°, Jupiter 12°, Mars 7°30′, Sun 17°, Venus 8°, Mercury 7°, Moon 12°30′.

Current profiles (`tight`, `wide`, `hellenistic_3deg`, `uranian_1_5deg`, `luminary_boost`, `custom`) scale the flat base orb; none is a per-planet moiety table. `hellenistic_3deg` collapses every body to one 3° radius, which is a *bounding* convention, not the Hellenistic moiety rule.

**Impact:** A Jupiter–Saturn trine gets 6° in the app; the traditional moiety sum would be `(9+9)/2 = 9°` at most and often `(9+9)/2` as the *maximum* separation, i.e. the two planets are in orb when each is within its own moiety of exactness. The app can therefore miss valid traditional aspects and accept ones a traditional astrologer would reject.

**Recommendation:** Add a `moiety` orb profile (`moiety_classical`) with per-planet orb radii (Sun 15, Moon 12, Mercury 7, Venus 7, Mars 8, Jupiter 9, Saturn 9; optionally a Browne variant). Keep the existing profiles for modern work. The moiety profile should be selectable per chart profile and exposed in `CALCULATION_CONVENTIONS.md`. This is the single highest-value correctness fix.

**Status:** Implemented in `chart_calc.rs` (`classical_moiety_orb` + `moiety_classical` branch) and registered in `chart_settings.rs`; the five Ptolemaic aspects use `(orb_a + orb_b)/2`, non-classical bodies fall back to the flat base orb. End-to-end test `moiety_profile_accepts_jupiter_saturn_trine_at_nine_degrees_only` proves a Jupiter–Saturn trine is in orb at a 9° separation and out of orb at 10°.

### 2.2 `hellenistic_3deg` equals a modern tight orb, not Hellenistic practice

The profile name implies Hellenistic convention but applies a uniform 3° to all bodies and aspects. Hellenistic practice (Valens, Ptolemy as read through Brennan) varies by planet and by aspect, and the corpus notes repeatedly say so. Renaming or replacing this profile with the moiety profile above avoids a misleading label.

---

## 3. Gaps — techniques in the corpus with no implementation

These are present in the notes but absent (or only partially present) in the code. Ordered by how often the corpus raises them and by user-facing value.

### 3.1 Classical horary judgment primitives (high value, high corpus support)

**Status:** ✅ Implemented in `crates/parabola-astro/src/tropical/horary.rs`.
The module now covers applying/separating contacts, translation of light
(including the Sun as a translator), **collection of light** (a third planet
applying to both significators), refranation (attributed to the faster applying
significator, so a slow retrograde body cannot refranate a direct application),
prohibition, **besiegement** (separating from one malefic and applying to the
other within 7°), mutual reception across **all five essential dignities**
(domicile, exaltation, triplicity, bound and face), and Moon void-of-course.
The verdict string adds `collection` alongside `perfects`, `translation`,
`refranation`, `prohibition` and `no perfection`. It is heuristic guidance, not
a deterministic prediction.

### 3.2 Planetary hours and electional timing (high value)

**Status:** ✅ Implemented. `tropical/planetary_hours.rs` computes unequal
sunrise/sunset day and night hours, the Chaldean sequence, the planetary day
ruler and a polar guard. The planetary day is now resolved to the local
sunrise-to-sunrise day **containing** the chart moment (the sunrise already
passed is preferred), fixing an earlier roll-forward where afternoon charts
reported the next day's ruler. `tropical/electional.rs` combines six weighted
components with a void-of-course veto, and the custom-election alert store is
wired through the notification bus. CLI: `parabola elections search|hours`.

### 3.3 Gandanta (Vedic) (medium value)

Corpus: 43 notes. The junction zones at Pisces–Aries, Cancer–Leo and Scorpio–Sagittarius (water-to-fire) are a standard Jyotish affliction and appear in marriage, longevity and muhurta judgments. The sources give the same three knots but disagree on width: BPHS describes the lagna junction as the last and first *half ghatika* (≈3° each side), while other passages speak of last/first ghatikas of the nakshatra padas.

**Status:** ✅ Implemented in `crates/parabola-astro/src/vedic/gandanta.rs`. `compute_gandanta(lon, orb_deg)` reports the nearest knot, rashi/nakshatra junction names, water/fire side, distance, the six `Ganda Moola` nakshatras, and the narrower `Abhukta Mula` extreme at Jyeshtha–Mula. The default radius is one pada (3°20′), exposed as a parameter rather than hard-coded so a source-specific width can be selected; the dispute is documented in the module. The flag is attached to `NakshatraAdvInfo`, printed by `parabola jyotish nakshatra`, shown as a metric in the Nakshatra & Ashtakoota panel, and covered by unit tests.

### 3.4 Medical astrology / decumbiture (medium value)

**Status:** ✅ Implemented in `tropical/decumbiture.rs`. The report reads the
6th-house (illness) lord and Ascendant lord, and also reports the 8th-house
(death) and 12th-house (confinement / end of the illness) lords, together with
the Moon's condition and the septenary crisis days. It is advisory, never
medical advice.

### 3.5 Mundane ingress and grand conjunction timeline (medium value)

**Status:** ✅ Implemented in `tropical/mundane.rs`. `compute_mundane_report`
lists Aries ingresses and the Jupiter–Saturn grand conjunction series in a
window, marking trigon shifts. CLI `parabola elections mundane`; surfaced in the
Electional Lab panel.

### 3.6 Vedic items — status

- **Chara / Narayana / Sthira / Shoola / Niryana-Shoola dasha** — ✅ implemented
  in `crates/parabola-astro/src/jaimini/dasha.rs`; the earlier claim that only
  arudha/karakas existed was stale.
- **Sunapha, Anapha, Durudhara** — ✅ implemented in `vedic/yogas.rs` (the 2nd,
  12th and both sides of the Moon, Sun excluded; Durudhara supersedes the single
  side forms). Corpus: 74 / 41 / 2 notes.
- **Adhi, Amala, Kamala/Abja** — ✅ implemented in `vedic/yogas.rs`; corpus
  20 / 11 / 3 notes.
- **Lajjitadi avasthas** — ✅ the full six-state set now includes Trushita and
  Kshobhita, with Saturn/benefic company folded into Kshudhita/Mudita.
- **Shayanadi avasthas** (12-state star/ghati formula, 1 BPHS note) — still open;
  low user-facing value and ambiguous in the extracted text.
- **Sudarshana chakra** — ✅ implemented in `vedic/sudarshana.rs`: the Lagna,
  Chandra and Surya reference frames with strong/mixed/weak composite flags;
  CLI `parabola jyotish sudarshana`, feature-registry entry `sudarshana_chakra`.
- **Sarvatobhadra** (4 notes / 2 slugs) — still open; the 9×9 transit/vedha
  grid is a substantial separate layout, low user-facing value.
- **Ashtakoota** — ✅ implemented (36-point matching in `nakshatra_adv.rs`).

---

## 4. Content already landed via `kb_expansions.json`

The 36 Faces reading is now embedded as interpretive content, not just flagship notes:

- 36 decan expansions (`kb://decans/*`) each cite *Austin Coppock — 36 Faces (2014)* and blend the Chaldean face lord with the Drekkana ruler and the face's image/theme.
- 27 nakshatra expansions and 27 tradition expansions; 12 bodies, 12 signs, 12 houses, 10 aspects.
- Total embedded entries: **136** (`assets/knowledge/kb_expansions.json`), parsed by `parabola-store/src/knowledge.rs::kb_expansions()`.

This satisfies the requirement that 36 Faces content enrich the canonical `KnowledgeArticle` system rather than creating a second docs system.

---

## 5. Prioritized roadmap

1. ✅ **Moiety orb profile** (`moiety_classical`) — implemented in `chart_calc.rs` (helper + branch), registered in `chart_settings.rs`, selectable in `flutter_ui/lib/screens/chart_defaults_screen.dart`, documented in `CALCULATION_CONVENTIONS.md` §5.1, unit-tested. Full `parabola-astro` suite after the electional additions: 126 passed.
2. ✅ **Planetary hours + electional scorer** — `tropical/planetary_hours.rs` (unequal hours, Chaldean sequence, local-day resolution, polar guard) and `tropical/electional.rs` (six weighted components, category significators, optional horary filter, void-of-course veto, disclaimer). CLI `parabola elections search|hours`.
3. ✅ **Horary judgment module** — `tropical/horary.rs`: applying/separating contacts, translation (Sun included), collection of light, refranation attributed to the applying body, prohibition, besiegement, five-dignity mutual reception, and Moon void-of-course; unit-tested against raw charts.
4. ✅ **Secondary progressions, solar arc, explicit returns** — `compute_secondary_progression_chart`, `compute_solar_arc_chart` and the generic `compute_planet_return` are wired through the intent bus, CLI and Observatory panels. See `CALCULATION_CONVENTIONS.md` §7.
5. ✅ **Decumbiture report** — `tropical/decumbiture.rs` (6th/Asc, 8th and 12th lords, crisis days 7/14/21/28).
6. ✅ **Mundane ingress/grand conjunction timeline** — `tropical/mundane.rs`.
7. ✅ **Custom-election alerts** — `election_store.rs` + notification-bus category `election`, with configurable lead time and delivery mirroring.
8. ✅ **Gandanta flag** — `vedic/gandanta.rs` computes the three junctions, Ganda Moola and Abhukta Mula with a configurable orb, carried on `NakshatraAdvInfo` and surfaced in the CLI and Nakshatra panel.
9. ✅ **Vedic Moon and solar yogas** — Sunapha/Anapha/Durudhara, Adhi, Amala and Kamala/Abja added to `vedic/yogas.rs`; the Lajjitadi avastha set completed with Trushita and Kshobhita in `vedic/shadbala.rs`; Sudarshana Chakra added in `vedic/sudarshana.rs`. Shayanadi avasthas and Sarvatobhadra remain open (see §3.6).

Every new public function has an intent-bus entry, a CLI subcommand, and a
`feature_registry` entry (`progressions_solar_arc`, `electional_lab`), per
`AGENTS.md`.

---

## 6. Notes on evidence quality

- The BPHS `L` line spans are unreliable because the PDF extracts two-column text out of order; conclusions above rest on the note text and canonical values (337 SAV, 49/52 BAV, exaltation degrees), not on line refs.
- A full local OCR pass (300 dpi + Tesseract) recovered 31 scanned books that had no text layer, including Lilly *Christian Astrology*, Gadbury's *Doctrine of Nativities*, Al-Buruni's *India*, Crowley, Partridge, Sepharial, Culpepper and Volguine. Those books are now read into the corpus, so the horary, electional and medical sections rest on primary sources rather than secondary summaries. Three Internet Archive epubs (Krishnamurti Padhdhati, Adawal's *Yogas*, Raman's *Hindu Predictive Astrology*) remain skip-only: their automatic OCR is ~35 % accurate and they carry no page images to re-OCR. A corrupt composite-chart scan and a 3-page symbol-font fragment are also unrecoverable.
- All 7,472 figure/page review items are resolved (0 open). A vision pass with `deepseek-v4-flash-vision-exp` added 36,568 figure/page notes; 36,575 notes are tagged `#needs-check` because glyphs, degrees and low-accuracy OCR tables deserve a second look. A duplicate review-ID collision was repaired during the pass (27 notes reassigned to their correct books), and a page-mapping bug that had skipped the *36 Faces* plates was fixed and the affected items re-reviewed. All 743 *36 Faces* notes were then checked against the source text for runs of 8 or more copied words and rewritten where needed; none remain. These figure notes do not change the numeric conventions audited here.
