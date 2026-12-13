# PARABOLA — Dasha Systems Specification (Phase 0)

**Authority:** Agent A (Parāśarī Dashas), Agent B (Jaimini Rashi Dashas), Agent E (Mudda / KP), Agent G (Exact `u128` Rational Partitioning)  
**Primary Texts:** *BPHS* Ch. 46; *Bṛhat Jātaka* Ch. 8; *Phaladīpikā* Ch. 19–22; *Jātaka Pārijāta* Ch. 18; *Jaimini Upadeśa Sūtras* Ch. 1–2; *Tājika Nīlakaṇṭhī*.  
**Reuse Strategy:** Extends `src/dasha.rs` (`DashaPeriod`, `ActiveDashaStack`, `DashaYearBasis`, `DashaSeed`, `expand_subperiods_recursive`, `collect_dasha_transitions_in_window`) for all Nakshatra-based Dashas; houses independent Jaimini Rashi Dashas in `src/jaimini/dasha/` (zero Nakshatra birth-balance clipping!) while reusing `DashaYearBasis` and UTC formatting helpers.

---

## 1. Vimshottari L1–L5 (`src/dasha.rs` Extension)

- **Lords & Years (Total = 120):** `Ke 7, Ve 20, Su 6, Mo 10, Ma 7, Ra 18, Ju 16, Sa 19, Me 17`.
- **Exact Rational Nesting (Levels 1–5):**
  $$D_L(l_1,\dots,l_L) = \text{dpy} \cdot \frac{\prod_{k=1}^{L} Y_{l_k}}{120^{L-1}}$$
  - Shortest L5 Prana (`Sun^5`): $7776 / 120^4 \text{ yr} \approx 19\text{m } 43\text{s}$. Longest (`Venus^5`): $\approx 5.6365\text{ d}$.
- **Engineering Fixes & Lazy Contract:**
  1. Replace `f64` cumulative fraction loop in `src/dasha.rs:456` with integer `u128` rational arithmetic over unclipped `unclipped_start_jd` (`sum(children) == parent` to `0` ticks, eliminating L4/L5 endpoint drift).
  2. Extend `ActiveDashaStack` with `sookshmadasha` (L4) and `pranadasha` (L5) plus shift windows. Compute lazily on-demand (never eagerly allocate `9^5 = 59,049` ISO strings per Mahadasha).
  3. Fix Pushya boundary (`280.0/3.0°`) via `CircleTicks::partition_exact(TICKS_PER_NAKSHATRA)`.

---

## 2. Yogini, Ashtottari, Dwisaptati Sama & Shattrimshat Sama

### 2.1 Yogini Dasha (36 Years — Already Present in `src/dasha.rs`)
Retain verbatim (`Mangala 1..Sankata 8`, Ardra offset) and extend lazy sub-periods through L5 matching PyJHora test fixtures (`dasha.rs:1665`).

### 2.2 Ashtottari Dasha (108-Year Conditional Cycle — *BPHS 46.17–21*)
- **8 Lords (Ketu omitted, Total = 108):** `Su 6, Mo 15, Ma 8, Me 17, Sa 10, Ju 19, Ra 12, Ve 21`.
- **Applicability Diagnostic Badges (compute on request, never block user):**
  - *BPHS 46.17:* Rahu in Kendra/Trikona `{1,4,5,7,9,10}` from Lagna Lord AND not in 1st house.
  - *Paksha Rule:* Krishna Paksha daytime birth OR Shukla Paksha nighttime birth.
- **Two Explicit Nakshatra Profiles:**
  1. **`Abhijit28` (BPHS 46.18 / JHora Default):** Alternating 4-3-4-3-4-3-4-3 blocks starting from Ardra, inserting Abhijit (`[276°40'00", 280°53'20")`) inside Saturn's block (truncating U.Ashadha to `[266°40', 276°40')` and Shravana to `[280°53'20", 293°20')`):
     `Su[4]: Ardra..Ashlesha`, `Mo[3]: Magha..U.Phalguni`, `Ma[4]: Hasta..Vishakha`, `Me[3]: Anuradha..Moola`, `Sa[4]: P.Ashadha, U.Ashadha, Abhijit, Shravana`, `Ju[3]: Dhanishtha..P.Bhadra`, `Ra[4]: U.Bhadra..Bharani`, `Ve[3]: Krittika..Mrigashira`.
     Birth Balance toggles: `BlockArcRemaining` *(default)* vs `SingleNakshatraProrate`.
  2. **`Equal27NoAbhijit`:** Standard 27 `13°20'` spans (`Saturn` takes `{P.Ashadha, U.Ashadha, Shravana}`).
- **Sub-periods (L2–L5):** Exact proportional `∏ Y_k / 108^{L-1}` starting from parent lord.

### 2.3 Dwisaptati Sama (72 Years — *BPHS 46.26–29*)
- **Applicability:** Lagna Lord in 7th OR 7th Lord in 1st.
- **Lords (Equal 9y each):** `[Su, Mo, Ma, Me, Ju, Ve, Sa, Ra]`.
- **Seed Formula:** `lord_idx = ((nak_idx - 18).rem_euclid(27)) % 8` (Moola = Sun). Birth balance = `9.0 * f_rem`. Sub-periods = equal `1/8` splits.

### 2.4 Shattrimshat Sama (36 Years — *BPHS 46.30–33*)
- **Applicability:** Daytime birth in Sun's Hora OR Nighttime birth in Moon's Hora.
- **Lords (`1..8` yr):** `[Mo 1, Su 2, Ju 3, Ma 4, Me 5, Sa 6, Ve 7, Ra 8]`.
- **Seed Formula:** `lord_idx = ((nak_idx - 21).rem_euclid(27)) % 8` (Shravana = Moon). Sub-periods = proportional `∏ Y_k / 36^{L-1}`.

---

## 3. Kalachakra Dasha (*BPHS 46.72–115*)

Sign durations: `Ar 7, Ta 16, Ge 9, Cn 21, Le 5, Vi 9, Li 16, Sc 7, Sg 10, Cp 4, Aq 4, Pi 10`.
- **Savya-I (10):** Ashwini, Krittika, Punarvasu, Ashlesha, Hasta, Swati, Moola, U.Ashadha, P.Bhadra, Revati.
- **Savya-II (5):** Bharani, Pushya, Chitra, P.Ashadha, U.Bhadra.
- **Apasavya-I (8):** Rohini, Ardra, Magha, U.Phalguni, Vishakha, Jyeshtha, Shravana, Shatabhisha.
- **Apasavya-II (4):** Mrigashira, P.Phalguni, Anuradha, Dhanishtha.

### Complete 16 Pada Sequences (`Savya / Apasavya`) & Paramayus
| Group | Pada | Years | 9-Sign Sequence | Deha | Jeeva |
| :--- | :-: | :-: | :--- | :--- | :--- |
| **Savya-I** | P1 | **100** | `Ar(7), Ta(16), Ge(9), Cn(21), Le(5), Vi(9), Li(16), Sc(7), Sg(10)` | Aries | Sagittarius |
| **Savya-I** | P2 | **85** | `Cp(4), Aq(4), Pi(10), Sc(7), Li(16), Vi(9), Cn(21), Le(5), Ge(9)` | Capricorn | Gemini |
| **Savya-I** | P3 | **83** | `Ta(16), Ar(7), Pi(10), Aq(4), Cp(4), Sg(10), Ar(7), Ta(16), Ge(9)` | Taurus | Gemini |
| **Savya-I** | P4 | **86** | `Cn(21), Le(5), Vi(9), Li(16), Sc(7), Sg(10), Cp(4), Aq(4), Pi(10)` | Cancer | Pisces |
| **Savya-II** | P1 | **100** | `Sc(7), Li(16), Vi(9), Cn(21), Le(5), Ge(9), Ta(16), Ar(7), Pi(10)` | Scorpio | Pisces |
| **Savya-II** | P2 | **85** | `Aq(4), Cp(4), Sg(10), Ar(7), Ta(16), Ge(9), Cn(21), Le(5), Vi(9)` | Aquarius | Virgo |
| **Savya-II** | P3 | **83** | `Li(16), Sc(7), Sg(10), Cp(4), Aq(4), Pi(10), Sc(7), Li(16), Vi(9)` | Libra | Virgo |
| **Savya-II** | P4 | **86** | `Cn(21), Le(5), Ge(9), Ta(16), Ar(7), Pi(10), Aq(4), Cp(4), Sg(10)` | Cancer | Sagittarius |
| **Apasavya-I** | P1 | **86** | `Sg(10), Cp(4), Aq(4), Pi(10), Ar(7), Ta(16), Ge(9), Le(5), Cn(21)` | Cancer | Sagittarius |
| **Apasavya-I** | P2 | **83** | `Vi(9), Li(16), Sc(7), Pi(10), Aq(4), Cp(4), Sg(10), Sc(7), Li(16)` | Libra | Virgo |
| **Apasavya-I** | P3 | **85** | `Vi(9), Le(5), Cn(21), Ge(9), Ta(16), Ar(7), Sg(10), Cp(4), Aq(4)` | Aquarius | Virgo |
| **Apasavya-I** | P4 | **100** | `Pi(10), Ar(7), Ta(16), Ge(9), Le(5), Cn(21), Vi(9), Li(16), Sc(7)` | Scorpio | Pisces |
| **Apasavya-II** | P1 | **86** | `Pi(10), Aq(4), Cp(4), Sg(10), Sc(7), Li(16), Vi(9), Le(5), Cn(21)` | Cancer | Pisces |
| **Apasavya-II** | P2 | **83** | `Ge(9), Ta(16), Ar(7), Sg(10), Cp(4), Aq(4), Pi(10), Ar(7), Ta(16)` | Taurus | Gemini |
| **Apasavya-II** | P3 | **85** | `Ge(9), Le(5), Cn(21), Vi(9), Li(16), Sc(7), Pi(10), Aq(4), Cp(4)` | Capricorn | Gemini |
| **Apasavya-II** | P4 | **100** | `Sg(10), Sc(7), Li(16), Vi(9), Le(5), Cn(21), Ge(9), Ta(16), Ar(7)` | Aries | Sagittarius |

- **Gati Leap Tags:** `Manduki` (`Vi→Cn, Le→Ge, Ge→Le, Cn→Vi`), `Markati` (`Cn→Le` after `Vi→Cn`, or `Le→Cn` after `Ge→Le`), `Simhavalokana` (`Pi→Sc, Sg→Ar, Sc→Pi, Ar→Sg`).
- **Competing Edition Profiles (`KalachakraConfig`):** `BalanceMode` (`BphsParamayusElapsed` [default] vs `FirstSignOnlyProrated`), `ApasavyaDehaJeeva` (`ReversedLastIsDeha` vs `AlwaysFirstIsDeha`), `AntardashaMode` (`SamePadaSequence` vs `Continuous72Wheel`), and `ApasavyaVariant` (`StandardAlternating` vs `SitaramJhaEdition`).

---

## 4. Jaimini Rashi Dashas & Varshaphala Annual Dashas

- **Chara, Narayana, Sthira (96y) & Shoola / Niryana Shoola (108y):** Specified in full in [JAIMINI_SPECIFICATION.md](JAIMINI_SPECIFICATION.md); run without birth-balance clipping and share UI vertical timeline components with `src/dasha.rs` and `src/zr.rs` (exact `1/9 ns` rational ticks up to L8).
- **Varshaphala Annual Dashas (`src/tajika.rs`):**
  - **Mudda Dasha:** Annual solar-return span `[t_return(N), t_return(N+1))` partitioned in Vimshottari `Y_k / 120` ratios seeded from Varsha Moon (or natal/annual Lagna variant).
  - **Patyayini Dasha:** Ranked 7-planet annual degrees in sign (shortest ascending delta) multiplied by Varsha span ratios.
