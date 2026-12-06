# Corpus-vs-Code Convention Audit

**Scope:** The `astro-kb` note corpus (194 read books + 36 Faces) checked against the astrology code in `crates/parabola-astro` and `crates/parabola-store`. The goal is to confirm that implemented conventions match the primary sources, and to surface techniques the corpus describes that the app does not yet implement.

**Date:** 2026-12-06  
**Corpus snapshot:** 67,337 compiled notes; 36 Faces (438 notes) fully read and OCR-complete.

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

**Status:** Implemented in `chart_calc.rs` (`classical_moiety_orb` + `moiety_classical` branch) and registered in `chart_settings.rs`; the five Ptolemaic aspects use `(orb_a + orb_b)/2`, non-classical bodies fall back to the flat base orb.

### 2.2 `hellenistic_3deg` equals a modern tight orb, not Hellenistic practice

The profile name implies Hellenistic convention but applies a uniform 3° to all bodies and aspects. Hellenistic practice (Valens, Ptolemy as read through Brennan) varies by planet and by aspect, and the corpus notes repeatedly say so. Renaming or replacing this profile with the moiety profile above avoids a misleading label.

---

## 3. Gaps — techniques in the corpus with no implementation

These are present in the notes but absent (or only partially present) in the code. Ordered by how often the corpus raises them and by user-facing value.

### 3.1 Classical horary judgment primitives (high value, high corpus support)

The app has KP Prashna (`kp.rs`) and Moon void-of-course, but **not** the standard Lilly-style horary test set. Corpus frequency: translation of light 23 notes, prohibition 19, refranation 6, besiegement 9 (besieged is implemented as a dignity flag but not as a horary perfection/denial test).

Missing:
- **Translation of light** — a third planet carries the light between significators.
- **Refranation** — a significator retrogrades before completing the aspect.
- **Prohibition** — a third planet perfects first / interposes.
- **Reception-based perfection** — aspect plus mutual reception by domicile/exaltation/triplicity/bound/face.
- **Besiegement as a horary denial test** (already available as a dignity bool, needs to be surfaced in horary judgment).

Recommendation: a `horary.rs` module producing a structured judgment report (significators, perfection/denial flags, translation/refranation/prohibition, reception) wrapped in an intent.

### 3.2 Planetary hours and electional timing (high value)

Corpus: 87 notes mention planetary hours; electional is a recurring theme in 36 Faces (talisman timing by day and hour). No planetary-hour or unequal-hour calculation exists (the `hora` hits are the D2 varga, not hours). Muhurta windows exist for panchanga, but Western electional (planetary day/hour, Moon not VOC, fortifying the decan ruler) is absent.

Recommendation: `planetary_hours.rs` — sunrise/sunset-based unequal day/night hours, Chaldean sequence (reuse `CHALDEAN_ORDER`), day ruler, hour ruler; then a small electional scorer that combines it with Moon VOC, dignity, and decan-ruler fortification.

### 3.3 Gandanta (Vedic) (medium value)

Corpus: 33 notes. No `gandanta` detection exists. The junction zones at Cancer–Leo, Scorpio–Sagittarius, and Pisces–Aries (last/first degrees, water-to-fire) are a standard Jyotish affliction and appear in marriage/longevity judgments.

Recommendation: add a gandanta flag with configurable orb width (common 3°20′ or one degree on either side) to the Vedic dignity/analysis report.

### 3.4 Medical astrology / decumbiture (medium value)

Corpus: 38 decumbiture notes, 138 medical notes. No decumbiture chart or medical significator module exists. This is a whole sub-tradition (the 6th/12th/8th houses, the Moon and the ascendant for the body, the Lord of the 6th for illness).

Recommendation: a decumbiture report reusing existing dignity/lots/house machinery, not a new engine.

### 3.5 Mundane ingress and grand conjunction timeline (medium value)

Corpus: grand conjunction 2 notes, mundane ingress 1. The app has ingress-related code in `lunations.rs`/planner but no dedicated mundane module for Aries ingresses, eclipse cycles, or the Jupiter–Saturn conjunction series (the 20-year cycle and the trigon shift).

Recommendation: a mundane timeline built on existing lunation/eclipse primitives.

### 3.6 Minor Vedic items not implemented

- **Chara dasha** (1 note) — Jaimini rasi dasha; the code has Jaimini arudha/karakas but not the full chara dasha sequence.
- **Narayana dasha** (0 notes) — not in this corpus; skip.
- **Ashtakoota** — 0 notes; not needed.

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
2. ✅ **Planetary hours + electional scorer** — `tropical/planetary_hours.rs` (unequal hours, Chaldean sequence, polar guard) and `tropical/electional.rs` (six weighted components, category significators, optional horary filter, void-of-course veto, disclaimer). CLI `parabola elections search|hours`.
3. ✅ **Horary judgment module** — `tropical/horary.rs`: applying/separating contacts, translation, refranation, prohibition, reception, Moon void-of-course; unit-tested against raw charts.
4. ✅ **Secondary progressions, solar arc, explicit returns** — `compute_secondary_progression_chart`, `compute_solar_arc_chart` and the generic `compute_planet_return` are wired through the intent bus, CLI and Observatory panels. See `CALCULATION_CONVENTIONS.md` §7.
5. ✅ **Decumbiture report** — `tropical/decumbiture.rs` (6th/Asc lord, crisis days 7/14/21/28).
6. ✅ **Mundane ingress/grand conjunction timeline** — `tropical/mundane.rs`.
7. ✅ **Custom-election alerts** — `election_store.rs` + notification-bus category `election`, with configurable lead time and delivery mirroring.
8. **Gandanta flag** — small Vedic addition still open.

Every new public function has an intent-bus entry, a CLI subcommand, and a
`feature_registry` entry (`progressions_solar_arc`, `electional_lab`), per
`AGENTS.md`.

---

## 6. Notes on evidence quality

- The BPHS `L` line spans are unreliable because the PDF extracts two-column text out of order; conclusions above rest on the note text and canonical values (337 SAV, 49/52 BAV, exaltation degrees), not on line refs.
- 38 scanned/no-text books remain unread (including Lilly *Christian Astrology*, Al-Buruni, Prasna Tantra, Gadbury, Crowley). The orb and horary findings above already have enough corroboration from the read books, but a future OCR pass would strengthen the horary and electional sections.
- 6,837 figure/page items sit in `review/QUEUE.md`; they do not affect the numeric conventions audited here.
