# PARABOLA — Jyotish Reference Sources, Sanskrit Standards & Historical Guardrails (Phase 0)

**Authority:** Agent D (Vedic Literature & Sanskrit Specialist) Phase 0 Specification  
**Purpose:** Establish canonical Sanskrit IAST/ASCII orthography, complete Jyotish glossary coverage across Phases 0–8, textual provenance & manuscript recension caveats, and mandatory anti-conflation/anti-anachronism guardrails for all documentation, CLI commands, and Knowledgebase entries.

---

## 1. Dual Orthography & Search Normalization Policy

| Layer | Standard | Rules & Conventions |
| :--- | :--- | :--- |
| **UI Display & KB Factoids** | **Strict IAST** (+ optional Devanagari badge) | Long vowels `ā, ī, ū, ṝ`; vocalic `ṛ`; anusvāra **`ṃ`**; visarga `ḥ`; sibilants `ś, ṣ`; retroflexes `ṭ, ṭh, ḍ, ḍh, ṇ`; palatals `c, ch, ñ`; velar nasal `ṅ`. |
| **CLI, Intent Bus & Slugs** | **Deterministic ASCII** (`lowercase-kebab`) | `ā/ī/ū → a/i/u`, `ṛ → ri`, `ś/ṣ → sh`, `c → ch`, `ṃ → m`, `ṅ/ñ/ṇ → n`, `ṭ/ḍ → t/d`, `ḥ → h`/dropped, `aṃśa → amsha` (with `amsa` alias). |
| **Search Alias Resolver** | **Lenient Phonetic Folding** | Automatically folds `ee↔i` (`meena↔mina`), `oo↔u` (`moola↔mula`), `w↔v` (`ashwini↔ashvini`), `sh↔s` (`amsa↔amsha`), `gn↔jn` (`gnatikaraka↔jnatikaraka`), trailing schwa (`jyotish↔jyotisha`). |

### Phase 0 Sanskrit Fixes Applied to Existing Knowledgebase
Auditing `src/knowledge_zodiac.rs` and `flutter_ui/lib/data/zodiac_kb_catalog.dart` identified six terminology defects fixed in Phase 0:
1. `Yogatra` → **`Yogatārā`** (`Yogatara`: *yoga* + *tārā*, junction star).
2. `Shidravyapani` → **`Śīghravyāpanī`** (`Shighravyapani`, Aśvinī Śakti).
3. `Dhanishta` → **`Dhaniṣṭhā`** (`Dhanishtha`, preserving `slug: "dhanishta"` for link compatibility while adding `"dhanishtha"` and `"shravishtha"` aliases).
4. `Tvastar` → **`Tvaṣṭṛ`** (Citrā deity).
5. `Bhava/Rashi` in Aries sign text → **`Rashi`** (`Rāśi` is a 30° sign; `Bhāva` is a house from Lagna).
6. Aries exaltation/fall display → **`Sun (19° Aries / 10° Vedic)`** & **`Saturn (21° Aries / 20° Vedic)`**; unify `Satabhisha` → `Shatabhisha`.

---

## 2. Canonical Jyotish Glossary (Sections A–N)

### A. Grahas (Celestial Seizers & Nodes)
- **`Navagraha` (`नवग्रह`)**: Seven physical planets + Rāhu & Ketu (`Chāyāgrahas` — shadow/nodal points, never physical bodies).
- `Sūrya` (`surya`), `Candra` (`chandra`), `Maṅgala`/`Kuja` (`mangala`), `Budha` (`budha`), `Bṛhaspati`/`Guru` (`brihaspati`/`guru`), `Śukra` (`shukra`), `Śani` (`shani`), `Rāhu` (`rahu`, North Node `Tamas`), `Ketu` (`ketu`, South Node `Śikhī`).
- **`Śubhagraha`** (natural benefic: Jupiter, Venus, waxing Moon, unafflicted Mercury) vs **`Krūragraha`/`Pāpagraha`** (natural fierce/malefic: Sun, Mars, Saturn, waning Moon, Rāhu, Ketu, afflicted Mercury). **`Yogakāraka`**: simultaneous lord of a Kendra and a Trikoṇa from a given Lagna.

### B. Rāśis (Sidereal Signs, Modalities & Dignities)
- **Twelve Rāśis (`0..11`):** `Meṣa` (`mesha`), `Vṛṣabha` (`vrishabha`), `Mithuna` (`mithuna`), `Karkaṭa` (`karkata`), `Siṃha` (`simha`), `Kanyā` (`kanya`), `Tulā` (`tula`), `Vṛścika` (`vrishchika`), `Dhanus` (`dhanus`), `Makara` (`makara`), `Kumbha` (`kumbha`), `Mīna` (`mina`).
- **Modalities:** `Cara` (Movable 1,4,7,10), `Sthira` (Fixed 2,5,8,11), `Dvisvabhāva` (Dual 3,6,9,12).
- **Coordinates & States:** `Sāyana` (Tropical) vs `Nirayaṇa` (Sidereal), `Ayanāṃśa`, `Ucca`/`Paramocca` (Exaltation / deep degree), `Nīca`/`Paramanīca` (Debilitation), `Mūlatrikoṇa`, `Svakṣetra`, `Pañcadhā Maitrī` (5-fold compound friendship), `Gaṇḍānta` (Water-to-Fire sign/nakshatra junctions).

### C. Bhāvas (Houses & Structural Taxonomy)
- `Lagna`/`Udaya Lagna` (Ascendant), `Bhāva Madhya` (midpoint peak), `Bhāva Sandhi` (boundary), `Bhāva Calita` (unequal cusp shifts), `Kālapuruṣa` (Cosmic Time-Man sign-to-house archetype).
- **House Classes:** `Kendra` (1,4,7,10), `Trikoṇa` (1,5,9), `Paṇaphara` (2,5,8,11), `Āpoklima` (3,6,9,12), `Upacaya` (3,6,10,11), `Duḥsthāna`/`Trika` (6,8,12), `Māraka` (2,7), `Triṣaḍāya` (3,6,11), `Parāśraya` (2,12), `Puruṣārtha` (`Dharma` 1/5/9, `Artha` 2/6/10, `Kāma` 3/7/11, `Mokṣa` 4/8/12), `Naisargika Kāraka` (natural house significator), `Bhāvāt Bhāvam` (house-from-house derivation). See [KNOWLEDGEBASE_INTEGRATION.md](KNOWLEDGEBASE_INTEGRATION.md) for all 12 Houses.

### D. Ṣoḍaśavarga (D1–D60) & Nāḍī Divisions (D81, D108, D150)
- **Classical 16 Vargas (BPHS Ch. 6):** D1 `Rāśi`, D2 `Horā`, D3 `Drekkāṇa`, D4 `Caturthāṃśa`, D7 `Saptāṃśa`, D9 `Navāṃśa`, D10 `Daśāṃśa`, D12 `Dvādaśāṃśa`, D16 `Ṣoḍaśāṃśa`, D20 `Viṃśāṃśa`, D24 `Caturviṃśāṃśa`/`Siddhāṃśa`, D27 `Saptaviṃśāṃśa`/`Bhāṃśa`, D30 `Triṃśāṃśa` (unequal 5/5/8/7/5 zones), D40 `Khavedāṃśa`, D45 `Akṣavedāṃśa`, D60 `Ṣaṣṭyaṃśa`. `Vargottama`: identical sign in D1 & D9. `Viṃśopaka Bala`: 20-point varga composite (`Ṣaḍvarga`, `Saptavarga`, `Daśavarga`, `Ṣoḍaśavarga`).
- **Research / Nāḍī Layer (distinct from BPHS 16):** D81 `Navanavāṃśa` (`D9 × D9`), D108 `Aṣṭottarāṃśa` (`D9 × D12`), D150 `Nāḍyaṃśa` (`Candra Kalā Nāḍī`, 150 named 0°12′ divisions or unequal 149-cut Shodashavarga refinement).

### E–N. Core Subsystem Terminology
- **Ṣaḍbala & Bhāvabala (E):** `Virūpa`/`Ṣaṣṭyaṃśa` (1/60 `Rūpa`), `Sthāna`, `Digbala`, `Kāla` (`Natonnata`, `Pakṣa`, `Tribhāga`, `Abda-Māsa-Vāra-Horā`, `Ayana`, `Yuddha`), `Ceṣṭā`, `Naisargika`, `Dṛk` (`Graha Dṛṣṭi`), `Bhāva Bala`, `Iṣṭa/Kaṣṭa Phala`, `Avasthā` (`Bālādi`, `Jāgradādi`, `Dīptādi`, `Lajjitādi`).
- **Aṣṭakavarga (F):** `Bhinnāṣṭakavarga` (BAV), `Prastārāṣṭakavarga` (PAV), `Sarvāṣṭakavarga` (SAV = 337), `Trikoṇa Śodhana`, `Ekādhipatya Śodhana`, `Śodhya Piṇḍa` (`Rāśi/Graha Guṇaka`), `Kakṣyā` (3°45′ eighth-slices). **Terminology Hazard:** North/modern software labels benefic points **`Bindu`** and zeros **`Rekhā`**, whereas many BPHS/South Indian editions **invert** those two terms (`Rekhā` = benefic point)! PARABOLA labels numbers unmistakably as **"Benefic Points"** and documents regional usage.
- **Jaimini (G):** `Cara Kāraka` (`AK`, `AmK`, `BK`, `MK`, `PiK`, `PK`, `GK`/`JK`, `DK`), `Sthira Kāraka`, `Kārakāṃśa` (AK's D9 sign in D1) vs `Svāṃśa` (D9 anchored on AK), `Ārūḍha Pada` (`AL`, `UL`, `A2–A12`), `Rāśi Dṛṣṭi`, `Argalā`/`Virodhārgalā`, `Kaṭapayādi` cipher.
- **Daśās (H):** `Mahādaśā`, `Antardaśā`/`Bhukti`, `Pratyantardaśā`, `Sūkṣma`, `Prāṇa`; `Viṃśottarī` (120y), `Aṣṭottarī` (108y), `Yoginī` (36y), `Kālacakra` (`Dehā/Jīva`, `Gati` jumps), `Cara`, `Nārāyaṇa`, `Sthira` (96y), `Śūla` (108y), `Sudarśana Cakra`, `Āyurdāya`.
- **Nakṣatra & Kūṭa (I):** `Pāda`, `Yogatārā`, `Devatā`, `Śakti`, `Gaṇa`, `Yoni`, `Nāḍī`, `Tārābala` (`Navatara`), `Candrabala`, `Aṣṭakūṭa` (36 Guṇas).
- **Special Lagnas & Upagrahas (J–K):** `Horā`, `Ghaṭī`, `Bhāva`, `Śrī`, `Prāṇapada`, `Varṇada`, `Indu` (*Uttara Kālāmṛta*), `Bhṛgu Bindu` (modern/Nadi synthesis); `Aprakāśa Grahas` (`Dhūma`, `Vyatīpāta`, `Pariveṣa`, `Indracāpa`, `Upaketu`), `Kāla/Mṛtyu/Ardhaprahara/Yamaghaṇṭaka`, `Gulika` vs `Māndi`.
- **Pañcāṅga & Muhūrta (L):** `Vāra` (sunrise-to-sunrise), `Tithi` (`Śukla`/`Kṛṣṇa`/`Pūrṇimā`/`Amāvāsyā`/`Udaya`/`Kṣaya`/`Vṛddhi`), `Nitya Yoga`, `Karaṇa` (`Viṣṭi`/`Bhadrā`), `Muhūrta` (`Abhijit`, `Dur Muhūrta`, 48 min = 2 `Ghaṭīs`), `Saṅkrānti`, `Rāhukāla`, `Caughaḍiyā`, `Lagna-Pañcaka` vs `Dhaniṣṭhā Pañcaka`.
- **Varṣaphala / Tājika (M) & Praśna / KP (N):** `Tājika` (Sanskritized *Tāzīg*), `Munthā`, `Varṣeśa`, `Pañcādhikārī`, `Pañcavargīya Bala`, `Sahama` (Arabic *sahm*), 16 `Tājika Yogas` (`Itthaśāla`, `Īśarāpha`, `Nakta`, `Yamayā`, etc.), `Mudda`/`Patyāyinī`; `Praśna Ārūḍha` (distinct from Jaimini `AL`!), `Aṣṭamaṅgala`, `Tāmbūla`, `Krishnamurti Padhdhati` (`KP` brand spelling, `Upanakṣatrādhipati` Sub-Lord, Placidus Cusps, Ruling Planets).

---

## 3. Primary Textual Provenance & Historical Stratification

Every Knowledgebase article and computation provenance record in PARABOLA tags its source by historical stratum:

| Text (IAST / Common) | Author / Region | Historical Era & Stratum | Authentic Techniques Covered | Recension & Scholarly Caveats |
| :--- | :--- | :--- | :--- | :--- |
| **`Vedāṅga Jyotiṣa`** | Lagadha | Astr. ~1400–1200 BCE; text **~5th–4th c. BCE** (*Vedic Calendrical*) | 5-year lunisolar `Yuga`, 27 `Nakṣatras`, `Tithis`, `Ayanas` | **Zero horoscopy, zero 12 Rashis, zero Bhavas, zero Dashas.** |
| **`Yavanajātaka`** | Yavaneśvara / Sphujidhvaja (W. India) | **~2nd–6th c. CE** (*Greco-Indian Horā*) | 12 Rāśis, 12 Bhāvas, D3/D9/D12/D30, Yogas, Āyurdāya, early Praśna | Single damaged Nepalese MS; Pingree dating (149/269 CE) revised by Mak (2013). |
| **`Sūrya Siddhānta`** | Maya tradition | Early core **~4th–5th c. CE**; extant **~8th–10th c. CE** (*Siddhāntic Gaṇita*) | Epicyclic longitudes, `Yogatārā` coordinates, eclipses, Pañcāṅga math, trepidation | Mathematical astronomy text, not predictive horoscopy. |
| **`Bṛhat Jātaka`** | Varāhamihira (Ujjain) | **c. 505–587 CE** (*Classical Horā*) | `Ṣaḍvarga`, early `Ṣaḍbala`, Ch. 9 `Aṣṭakavarga`, `Nābhasa Yogas`, `Āyurdāya`, Greek loanwords (`Hibuka`, `Dyūna`, `Meṣūraṇa`, `Riḥpha`) | Bhaṭṭotpala commentary (966 CE). Does **not** teach Viṃśottarī or D16–D60. |
| **`Bṛhat Parāśara Horā Śāstra`** (`BPHS`) | Attr. Parāśara | Composite: core **~6th–8th c. CE**, medieval layers through **14th–17th c. CE** | `Bhāva Viveka`, `Ṣoḍaśavarga`, `Ṣaḍbala`, `Aṣṭakavarga`, `Viṃśottarī` + 40 Dashas, `Special Lagnas`, `Upagrahas`, Rājayogas | **No critical edition exists.** Venkateshwar (1913), Jha (1944), Santhanam (1984), and Sharma (1994) differ on 7 vs 8 Karakas, node exaltations, D24/D30/Kalachakra/Gulika rules — PARABOLA exposes explicit toggles. |
| **`Sārāvalī`** | Kalyāṇavarman | **c. 800 CE** (*Classical Horā*) | Conjunctions, Yogas, Drekkāṇa imagery, Aṣṭakavarga | Preserves pre-Varāhamihira Garga/Satya passages. |
| **`Śrīpati Paddhati`** | Śrīpati | **c. 1039 CE** (*Medieval Math Horā*) | Formalized `Bhāva Calita` (trisected cusps) & algebraic `Ṣaḍbala`/`Bhāvabala` | Foundational mathematical basis for modern Shadbala & `'S'` cusps. |
| **`Jaimini Upadeśa Sūtras`** | Attr. Jaimini | Sūtras **~6th–12th c. CE**; comms **14th–17th c. CE** | `Kaṭapayādi`, `Cara Kārakas`, `Rāśi Dṛṣṭi`, `Ārūḍha`, `Argalā`, Rashi Dashas | Terse aphorisms with sharp lineage splits (Nīlakaṇṭha, K.N. Rao, Rangacharya, Rath). |
| **`Jātaka Pārijāta`** | Vaidyanātha Dīkṣita (S. India) | **c. 1425–1450 CE** | Pushkara Navamsa/Bhaga (1.58), Kalachakra, Yogas, Āyurdāya | Key primary source for Pushkara zones (`JP 1.58`). |
| **`Phaladīpikā`** | Mantreśvara (S. India) | **c. 1450–1550 CE** | `Bhāvas`, `Kārakas`, `Gocara/Vedha`, `Māndi` ghatika table (Ch. 25), Viparita Yogas | Clean South Indian synthesis for Māndi & Vedha. |
| **`Tājika Nīlakaṇṭhī`** | Nīlakaṇṭha Daivajña | **1587 CE** (*Indo-Persian Tājika*) | `Varṣaphala`, `Munthā`, 16 `Tājika Yogas`, `Sahamas`, `Pañcavargīya Bala`, `Mudda/Patyāyinī` | Inherits Arabic/Persian horoscopy (*Abū Maʿshar*, *Sahl*); distinct from Parāśarī. |
| **`Muhūrta Cintāmaṇi`** | Rāma Daivajña (Varanasi) | **1600 CE** (*Electional*) | `Pañcāṅga`, `Muhūrta`, `Tārā/Candrabala`, `Aṣṭakūṭa`, `Gocara` | Baseline for Muhurta search rules (with Govinda's 1603 comm.). |
| **`Praśna Mārga`** | Panakkāṭṭu Nampūtiri (Kerala) | **1649 CE** (*Kerala Horary*) | `Praśna Ārūḍha`, `Aṣṭamaṅgala`, `Tāmbūla`, `Nimitta`, `Gulika/Māndi` | Mature Kerala horary & medical tradition. |
| **`Uttara Kālāmṛta`** | Attr. Kālidāsa (S. India) | **~17th c. CE** | `Indu Lagna`, expanded Bhāva sub-kārakas, Viparita Rājayoga clauses | Late-medieval commentary tradition; tag separately from BPHS. |
| **`Candra Kalā Nāḍī` / `Deva Keralam`** | Acyuta (S. India) | **c. 16th–18th c. CE** (*Nāḍī*) | 150 named `Nāḍyaṃśas`, `D81`, `D108`, transit triggers | Equal 12′ & unequal MS traditions exist; never conflate with Parāśarī vargas. |
| **`Krishnamurti Padhdhati`** | Prof. K.S. Krishnamurti (Chennai) | **1950s–1972 CE** (*Modern 20th c.*) | 249/2193 Sub-Lords, Western Placidus cusps, ABCD Significators, RP, 1–249 Horary | Strictly 20th-century Indo-Western innovation; never label "ancient Vedic". |

---

## 4. Mandatory 12 Anti-Conflation & Anti-Anachronism Guardrails

1. **Do NOT attribute 12 Rāśis, 12 Bhāvas, natal horoscopy, or Viṃśottarī Daśā to the *Vedas* or *Vedāṅga Jyotiṣa*** (those teach 27/28 Nakṣatras, Tithis, and solstices).
2. **Do NOT attribute Indo-Persian *Tājika* (`Varṣaphala`, `Munthā`, `Sahamas`, `Itthaśāla`) to Vedic sages** (*Tājika Nīlakaṇṭhī*, 1587 CE adapts Perso-Arabic astrology).
3. **Do NOT classify *KP Sub-Lords*, 1–249 Horary, or Placidus Cusps as ancient/classical Jyotiṣa** (20th c. CE).
4. **Do NOT present D150 as a Parāśarī *Ṣoḍaśavarga* harmonic wheel** (D60 ends *Ṣoḍaśavarga*; D150 stems from late-medieval *Candra Kalā Nāḍī* texts).
5. **Do NOT conflate Parāśarī `Graha Dṛṣṭi` (asymmetric planetary aspects) with Jaimini `Rāśi Dṛṣṭi` (symmetric sign aspects).**
6. **Do NOT conflate `Rāśi` (sidereal sign) with `Bhāva` (house from Lagna), nor Bhava Madhya (midpoint peak) with Western cusps (start boundary).**
7. **Do NOT conflate Tropical and Sidereal exaltation/fall degrees** (e.g., Sun `19° Aries` Hellenistic vs **`10° Meṣa`** Vedic; Jupiter `15° Cancer` vs **`5° Karkaṭa`** Vedic; Saturn `21° Libra` vs **`20° Tulā`** Vedic).
8. **Do NOT call `Chāyāgrahas` (Rāhu/Ketu) or `Upagrahas` (`Dhūma`, `Gulika`, etc.) physical bodies or moons.**
9. **Do NOT confuse Jaimini `Ārūḍha Pada` (`AL`, lord-distance reflection) with Kerala `Praśna Ārūḍha`.**
10. **Do NOT display `Bindu`/`Rekhā` unqualified in Aṣṭakavarga** due to North/South terminology inversion — always display *"Benefic Points"* and state the convention.
11. **Do NOT collapse textual recension splits (e.g., BPHS Santhanam vs Sharma, or K.N. Rao vs Sanjay Rath) silently**; expose explicit profiles.
12. **Do NOT inject Uranus, Neptune, or Pluto into classical Jyotiṣa rulerships, Ṣaḍbala, Aṣṭakavarga, or Daśās.**
