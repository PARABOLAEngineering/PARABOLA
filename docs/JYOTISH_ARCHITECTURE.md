# PARABOLA — Jyotish Observatory Architecture Specification (Phase 0)

**Purpose:** Architectural design of PARABOLA's complete Jyotish Observatory built **on top of** `LaminarOne` ([SIDEREAL_ENGINE.md](SIDEREAL_ENGINE.md)), `src/analysis.rs`, `src/dasha.rs`, `src/lots.rs`, `src/arabic_parts.rs`, `src/knowledge*.rs`, and `src/intent.rs` under strict 4-layer reuse (`AGENTS.md`).  
**Companion Sub-Specs:** [DIVISIONAL_CHARTS.md](DIVISIONAL_CHARTS.md) • [SHADBALA_SPECIFICATION.md](SHADBALA_SPECIFICATION.md) • [ASHTAKAVARGA_SPECIFICATION.md](ASHTAKAVARGA_SPECIFICATION.md) • [DASHA_SYSTEMS.md](DASHA_SYSTEMS.md) • [JAIMINI_SPECIFICATION.md](JAIMINI_SPECIFICATION.md) • [PANCHANGA_MUHURTA_SPECIFICATION.md](PANCHANGA_MUHURTA_SPECIFICATION.md) • [JYOTISH_REFERENCE_SOURCES.md](JYOTISH_REFERENCE_SOURCES.md).

---

## 1. Stage-6 Modular Layout & Existing Code Fixes

All Jyotish calculations operate in **Stage 6** downstream of `laminar_one::sidereal::PreparedSiderealTransform`:
```text
src/
├── dasha.rs             # EXTEND: L4/L5 Vimshottari (u128 rational), Ashtottari, Dwisaptati, Shattrimshat, Kalachakra
├── lots.rs              # EXTEND: Special Lagnas (BL, HL, GL, VL, SL, IL, PP) & Aprakasha/Kaal Vela Upagrahas
├── arabic_parts.rs      # EXTEND: LotOffsetRule::TajikaAdd30 + 36 Tajika Sahams
├── vedic/               # NEW Stage-6 Parashari container
│   ├── varga.rs         # Thin wrapper over laminar_one::geom::varga_longitude + Vargottama/Pushkara + Sensitivity
│   ├── shadbala.rs      # Sthana/Dig/Kala/Chesta/Naisargika/Drik + Bhava + Vimsopaka + Ishta/Kashta + Avasthas
│   ├── ashtakavarga.rs  # BAV, SAV (337), PAV bitmasks, Trikona/Ekadhipatya Shodhana, Pinda, Kakshyas
│   ├── yogas.rs         # Deterministic 5-state Yoga Discovery Engine + Sambandha
│   └── nakshatra_adv.rs # Tara Bala, 27 Navatara, Chandra Bala, Ashtakoota, Gandanta, Vedha
├── jaimini/             # NEW ISOLATED Jaimini Sutras subsystem (see JAIMINI_SPECIFICATION.md)
├── panchanga.rs         # NEW 5 limbs + temporal windows + Regional Month + Muhurta Search Engine
├── tajika.rs            # NEW Varshaphala: Sidereal Solar Return, Muntha, Panchadhikari, PVB, Varshesha, 16 Yogas
└── kp.rs                # NEW KP 249/2193 Sub-Lords, ABCD Significators, Ruling Planets, 1–249 Prashna RAMC inversion
```

### Mandatory Phase-1 Prerequisite Fixes in Existing Files
1. **`src/analysis.rs:1121–1137` (`SOUTH_NODE_ID` Ketu Sidereal Bug):** When neither `SE_TRUE_NODE` nor `SE_MEAN_NODE` is in `core_bodies`, fallback previously called `swe_calc_ut` without `SEFLG_SIDEREAL`, inserting a **tropical Ketu** into sidereal charts. Route through `calculate_planets_sidereal` and enforce `λ_Ketu = mod_360(λ_Rahu + 180.0)`.
2. **`src/ops.rs` & `FullChartAnalysis` (`HouseSystem::Sripati` `'S'` / `HouseSystem::Vehlow` `'V'`):** Expose `house_cusp_role: HouseCuspRole` and `bhava_madhyas: Option<Vec<f64>>` so Sripati Sandhis (`cusps`), Bhava Madhyas (peaks), and Sama Bhava (`'V'`) are cleanly separated from Western Equal (`'E'`).
3. **`LaminarOne/src/sidereal/ayanamsha.rs`:** Add `kp_new`/`senthilathiban` (`#45`), `pushya_paksha` (`#29`), and `surya_siddhanta` (`#21`) aliases; unify `:272` and `:306` Lahiri epoch comment to `23.245524743°`.

---

## 2. Yoga Discovery Engine (Deterministic 5-State Rules)

Primary texts: *BPHS* Ch. 34–42, 75, 80; *Phaladeepika* Ch. 6–7, 27; *Brihat Jataka* Ch. 12–15.
Never present a named combination as automatically operative — classify every evaluated yoga into one of **five deterministic states** with a full clause evidence trace:
1. **`StrictlySatisfied`**: All core clauses hold AND participating planets are non-combust, undefeated in planetary war (`Graha Yuddha`), non-debilitated, and clear of disabling dusthana/sandhi flaws.
2. **`PartiallySatisfied`**: Holds only via secondary/relaxed clause (e.g., Moon-Kendra Mahapurusha, opposition Chandra-Mangala, partial Adhi Yoga).
3. **`Modified`**: Structural yoga holds, but afflicted by **Combustion** (`Surya Siddhanta`: Mo `12°`, Ma `17°`, Me `14°/12°`, Ju `11°`, Ve `10°/8°`, Sa `15°`), **War Defeat**, **Sandhi** (`< 1°` or `> 29°`), dusthana lordship/placement, or **Debilitation mitigated by Neecha Bhanga**.
4. **`Cancelled`**: Core forms, BUT an explicit classical **Bhanga** applies (e.g., Kemadruma Bhanga, strict Viparita contaminated by strong Kendra/Trikona lords or shattered Lagna lord, unmitigated debilitation + deep combustion).
5. **`NotSatisfied`**: Core structural rules fail.

**Initial 13 Classical Yoga Families:** Raja Yogas (incl. Yogakarakas & Dharma-Karmadhipati), Dhana Yogas, Pancha Mahapurusha (Ruchaka/Bhadra/Hamsa/Malavya/Shasha), Gaja Kesari, Lunar Yogas (Sunapha/Anapha/Durudhara excluding Sun/Nodes), Solar Yogas (Vesi/Vosi/Ubhayachari excluding Moon/Nodes), Viparita Raja (Harsha/Sarala/Vimala), Neecha Bhanga Raja (all 5 classical clauses + count), Kemadruma (+ 4 Bhanga clauses), Sannyasa/Pravrajya (4+ planet stellium & Ekagraha), Budhaditya, Chandra-Mangala, Adhi Yoga (Chandra & Lagna). Also expose **Dasha activation filters** (evaluating whether active Mahadasha/Antardasha lords participate in the yoga!).

---

## 3. Nakshatra Intelligence & Compatibility

Extends `NAKSHATRA_METAS` (`src/knowledge_zodiac.rs`) with `Yoni` (14 pairs), `Nadi` (Adi/Madhya/Antya), `Varna`, `Vashya`, `Tatva`, and Pada-Navamsha syllables while keeping array size `27` (plus optional `Abhijit` boolean):
- **Tārābala & 27-Fold Navatara Chakra**, **Candrabala**, **Gandanta** (Water–Fire `0°/120°/240°` boundary bands with configurable half-width `0°48'`/`3°20'`), **Gochar Vedha**, and **Aṣṭakūṭa (36-Guṇa) Compatibility** (explicitly separating Nadi/Bhakuta exception rules).

---

## 4. Varshaphala / Tajika Architecture (`src/tajika.rs`)

> Strictly separated Indo-Persian tradition (7 classical Grahas Sun–Saturn only; never mix Parashari special aspects or Nodes).
- **Sidereal Solar Return (`Varshapravesha`):** Solves $\lambda_{\odot}^{\text{sid}}(t) = \lambda_{\odot}^{\text{sid}}(t_{\text{birth}})$ around `t_birth + N · 365.256363 d` to `< 1e-6°` (`< 0.1 s`; distinct from Tropical Solar Return). Support natal or relocated return coordinates.
- **Muntha & Panchadhikari:** `s_muntha = (s_natal_asc + N) % 12`; five candidates (`Janma Lagna Pati`, `Varsha Lagna Pati`, `Muntha Pati`, `Din-Ratri Pati`, `Tri-Rashi Pati` via complete 12-sign Day/Night table).
- **Panchavargeeya Bala & Varshesha:** `Kshetra (30) + Uchcha (20) + Egyptian Hadda (15) + Drekkana (10) + Navamsa (5)` divided by 4 → Vishwa Bala max `20.0` (Natural 4-tier vs Compound 6-tier scale). Varshesha = strongest candidate aspecting Varsha Lagna (`1,3,4,5,7,9,10,11`) with `Vishwa Bala >= 5.0` (deterministic tie/fallback cascade).
- **16 Tajika Yogas:** Exact faster/slower speed ranking + **Deeptamsa** mean orbs (`Su 15°, Mo 12°, Ma 8°, Me 7°, Ju 9°, Ve 7°, Sa 9°`; mutual `O_AB = (o_A + o_B)/2`) for Ikkavala, Induvara, Ithasala (*Vartamana/Poorna/Bhavishyat*), Easarapha, Nakta, Yamaya, Manau, Kamboola, Gairikamboola, Khallasara, Radda, Duhphali Kuttha, Dutthottha Davira, Tambira, Kuttha, Durupha.
- **36 Tajika Sahams:** Surges cleanly into `src/arabic_parts.rs` using `LotOffsetRule::TajikaAdd30` (add `30°` iff Cusp/Asc does NOT lie on the forward zodiacal arc from B to A) plus 3 new `PartTerm` variants (`SignLordOfBody`, `HouseRulerFallback` for Samartha, and dependent Saham lookups).

---

## 5. KP (Krishnamurti Padhdhati) & Prashna Architecture (`src/kp.rs` & `src/prashna.rs`)

- **KP Mandatory Profile:** `KrishnamurtiVp291` (`#45`) or `Krishnamurti` (`#5`), **`SE_TRUE_NODE` default**, **Placidus `'P'` cusps** (explicitly distinct from Sripati Madhyas).
- **249 Sub-Lords & 2193 Sub-Sub-Lords:** Exact integer-arcsecond `48,000"` Nakshatra splits proportional to Vimshottari years (`Ke 2800" .. Me 6800"`), splitting cleanly at the 6 non-aligned sign boundaries (`30°, 90°, 150°, 210°, 270°, 330°`). Level-3 Sub-Sub-Lords ALWAYS subdivide the **full unsplit Sub-Lord width** (verified at `15°00' Ari → Ma-Ve-Ve-Sa` and `29°55' Ari → Ma-Su-Ra-Sa`).
- **ABCD Significators & Node Agent Rule:** Strict 4-tier hierarchy `A` (star of occupant) > `B` (occupant) > `C` (star of cusp lord) > `D` (cusp lord) + Untenanted self-significator flag + Rahu/Ketu 4-step inheritance.
- **Ruling Planets (RP):** Sunrise-to-sunrise Vara Pati + Moon Sign/Star/Sub + Lagna Sign/Star/Sub (with retrograde & node flags).
- **KP Horary (1–249):** Closed-form RAMC inversion from Sub-Lord start longitude $\lambda_{\text{sid,Asc}}$ → `swe_houses_armc(..., 'P')` + live planetary longitudes at `jd_judgment`, kept cleanly separated from `PrashnaProfile::ClassicalParashari`.

---

## 6. Intent Bus, CLI Parity & Shared UI Presentation
Every subsystem above registers typed `Command` variants in `src/intent.rs` (routing across `dispatch_intent_json` for Flutter and `parabola jyotish ...` / `jaimini ...` / `panchanga ...` / `tajika ...` / `kp ...` CLI subcommands with `--json` & North/South square text renderers — never bypassing Layer 2 or Layer 3).
