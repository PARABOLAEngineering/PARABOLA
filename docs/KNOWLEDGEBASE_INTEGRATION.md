# PARABOLA — Knowledgebase Integration Specification (Phase 0)

**Directive Mandate:** Extend PARABOLA's single existing Knowledgebase (`src/knowledge.rs`, `src/knowledge_zodiac.rs`, `src/knowledge_cli.rs`, `flutter_ui/lib/data/zodiac_kb_catalog.dart`, `knowledgebase_sheet.dart`, `astro_info_tooltip.dart`) alongside the computational engine. Never create a second documentation system or separate glossary app.

---

## 1. Architecture & Multi-Lens Design

- **Single Canonical Model (`KnowledgeArticle`):** Supports `slug` (`kb://...`), `deep_link_uri` (`parabola://v1/knowledge/...`), `category`, `traditions` (`astronomy`, `hellenistic`, `medieval`, `vedic`, `modern`, `uranian`, `mundane`, `personal`), `science_facts` (compact metric cards), structured `factoids` filtered dynamically by the user's active Tradition Lenses (`KnowledgeLensPreferences`), `related_slugs`, and user-contributed local notes/factoids (`$PARABOLA_VAULT/user_knowledge.json`).
- **Bidirectional Calculation ↔ Knowledgebase Linking:**
  - *Calculation → KB:* Tapping any sign, decan, nakshatra, house badge (`showHouseTooltipPopover`), antiscia line, yoga badge, or Almuten badge opens an unobtrusive tooltip preview (`astro_info_tooltip.dart`) with a 1-tap `Open in Knowledgebase` button.
  - *KB → Calculation / Pin:* Technique articles store `launch_intent` / `preset_query_key` metadata (extending existing `preset_query_key`) so reading an article lets the user jump straight into that calculation page, run its preset query, or pin the KB reference / feature directly to `DashboardScreen`.

---

## 2. Phase 0 Deliverable Delivered: The 12 Houses / Bhavas (`kb://houses/house-1..12`)

Implemented directly alongside this Phase 0 specification across Rust (`src/knowledge_zodiac.rs`, `src/knowledge.rs`, `src/knowledge_cli.rs`) and Flutter (`zodiac_kb_catalog.dart`, `knowledgebase_sheet.dart`, `astro_info_tooltip.dart`):
- **Categories & Aliases:** Category `"houses"`, canonical slugs `kb://houses/house-1`..`house-12` (deep links `parabola://v1/knowledge/houses/house-{n}`), accepting numerals (`1..12`), English ordinals (`1st..12th`, `first..twelfth`), Sanskrit ASCII slugs (`tanu, dhana, sahaja, sukha, putra, ripu, kalatra, randhra, dharma, karma, labha, vyaya`), alternates (`bhagya, aayu, bandhu, yuvati, ari, antya...`), and Greek names (`horoskopos, mesouranema, dysis, hypogeion, agathe-tyche, kake-tyche, agathos-daimon, kakos-daimon`).
- **Consolidated Single Source (`PROFECTION_HOUSES`):** Existing `PROFECTION_HOUSES` (`src/knowledge.rs:2372`) remains intact for Annual Profections (`src/timeline.rs`), while `HOUSE_METAS` provides comprehensive 5-lens data (`hellenistic`, `medieval`, `vedic`, `modern`, `astronomy`), cycle navigation (`‹ Prev`, `☍ Opposite`, `Next ›`), interactive tooltips (`showHouseTooltipPopover`), and CLI parity (`parabola kb list --category houses`).
- **Editorial Accuracy Safeguards Applied:**
  1. **Anti-"12-Letter Alphabet" Guardrail (Agent F):** Explicitly clarifies in House entries that classical Hellenistic, Medieval, and Jyotish house meanings derive from **diurnal geometry, angularity (*kentra*), witnessing vs. aversion to the Ascendant, and Planetary Joys** (`1=Me, 3=Mo, 5=Ve, 6=Ma, 9=Su, 11=Ju, 12=Sa`) — NOT from equating `1st = Aries = Mars`, `8th = Scorpio`, or `12th = Pisces`.
  2. **Sanskrit & Historical Provenance Hygiene (Agent D):** Applies strict IAST diacritics (`Tanu Bhāva`, `Yogatārā`, `Śīghravyāpanī`, `Dhaniṣṭhā`, `Tvaṣṭṛ`), Kālapuruṣa mapping, Puruṣārtha triads (`Dharma/Artha/Kāma/Mokṣa`), Kendra/Trikoṇa/Upacaya/Duḥsthāna/Māraka/Triṣaḍāya classes, `Naisargika Kārakas`, and `Bhāvāt Bhāvam` derivations.

---

## 3. Planned Phase 1–7 Knowledgebase Expansion Catalog

Every technique subsystem shipped in Phases 1–7 receives dedicated, cross-linked KB entries obeying Agent D & Agent F provenance rules (never inventing ancient authority for medieval or modern techniques):

| Slug | Target Phase | Required Coverage |
| :--- | :---: | :--- |
| `kb://traditions/antiscia-contra-antiscia` | Phase 5 / 7 | Solstitial & equinoctial symmetry, `sin δ = sin ε · sin λ`, `β != 0` latitude caveat, Ptolemy/Firmicus/Lilly/Frawley sources, orb schools, direct link to overlay/transit search |
| `kb://traditions/master-of-the-nativity` & `almuten-figuris` | Phase 5 / 7 | Ibn Ezra 5 Hylegical places + day/hour/house weights vs Porphyry Oikodespotes & Kurios vs Chart Ruler |
| `kb://traditions/shodashavarga` | Phase 2 / 7 | Classical D1–D60 system, D2/D3/D24/D30 variant schools, Vargottama & Pushkara zones |
| `kb://traditions/d150-nadiamsa` | Phase 4 / 7 | *Candra Kalā Nāḍī / Deva Keralam* historical context, Equal `0°12'` vs Unequal 149-cut Shodashavarga Nadiamsas, ~48s/6.7s birth-time sensitivity |
| `kb://traditions/shadbala-and-avasthas` | Phase 2 / 7 | 6-fold Shadbala Virupas, Bhava Bala, Vimsopaka, Ishta/Kashta Phala, Baladi/Deeptadi/Lajjitadi Avasthas |
| `kb://traditions/ashtakavarga` | Phase 3 / 7 | BAV/SAV (337), Bindu vs Rekhā North/South terminology note, Shodhana, Shodhya Pinda, Kakshyas |
| `kb://traditions/jaimini-sutras` | Phase 4 / 7 | 7 vs 8 Chara Karakas, Arudha Padas (with 1st/7th exceptions), Rashi Drishti vs Graha Drishti, Argala, Rashi Dashas |
| `kb://traditions/dasha-systems` | Phase 3 / 4 | Vimshottari (L1–5), Ashtottari (`Abhijit` 28-star vs 27), Kalachakra (Savya/Apasavya & Gatis), Chara/Narayana/Sthira/Shoola |
| `kb://traditions/panchanga-muhurta` | Phase 4 / 7 | 5 Limbs, Udaya/Kshaya/Vriddhi Tithi, Rahu/Yamaganda/Gulika Kalam, Lagna vs Dhanishtha Panchaka, Amanta vs Purnimanta |
| `kb://traditions/varshaphala-tajika` | Phase 4 / 7 | 13th–16th c. Indo-Persian heritage (*Tajika Nilakanthi*), Sidereal Solar Return, Muntha, Varshesha, 16 Yogas, 36 Sahams |
| `kb://traditions/kp-and-prashna` | Phase 4 / 7 | 20th-c. K.S. Krishnamurti 249 Sub-Lords, Placidus cusps, ABCD Significators, Ruling Planets, 1–249 Horary vs Kerala Prashna |
| `kb://traditions/hellenistic-and-medieval-methods` | Phase 5 / 7 | Egyptian vs Ptolemaic Bounds, Dorothean vs Ptolemaic Triplicity, Sect/Hayz, Bonification/Maltreatment, Distributions through Bounds, Primary Directions |
