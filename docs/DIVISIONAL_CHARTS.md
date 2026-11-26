# PARABOLA — Divisional Charts (Ṣoḍaśavarga, D81, D108 & D150 Nāḍyaṃśa) Specification (Phase 0)

**Authority:** Agent A (Classical Parāśarī), Agent E (Sidereal Variants & Research Vargas), Agent G (Integer-Scaled Geometry & Batch Vectorization)  
**Primary Texts:** *Bṛhat Parāśara Horā Śāstra (BPHS)* Ch. 6–7; *Bṛhat Jātaka* Ch. 1; *Jātaka Pārijāta* Ch. 1.58; *Phaladīpikā* Ch. 1; *Candra Kalā Nāḍī / Deva Keralam* (D81, D108, D150).  
**Reuse Strategy:** Consumes sidereal longitudes from `laminar_one::sidereal` and computes discrete sign/part/deity placements cleanly via `laminar_one::geom::varga_longitude` (`CircleTicks`). Existing North/South Indian renderers (`src/dasha.rs:1246`, `vedic_square_chart.dart`) generalize from D1-only to accept arbitrary `VargaChart` arrays — **never** duplicate chart renderers or conflate Parāśarī Vargas with Western harmonics (`src/analysis.rs:1220`).

---

## 1. Exact Classical Ṣoḍaśavarga Formulas (`D1`–`D60`)

Zero-based notation: sign $S = \lfloor \lambda / 30^\circ \rfloor \in \{0..11\}$ (`0=Aries`), intra-sign $d = \lambda \bmod 30^\circ$, parity `odd = (S % 2 == 0)`, modality `m = S % 3` (`0=Movable, 1=Fixed, 2=Dual`), element `e = S % 4` (`0=Fire, 1=Earth, 2=Air, 3=Water`), part index $p = \min(n-1, \lfloor (d \cdot n)/30 \rfloor)$ implemented in integer `CircleTicks` (`cell = TICKS_PER_SIGN / n`).

| Varga | Sanskrit Name | $n$ | Part Span | Parāśara Default Sign Formula $S_{D_n}$ | BPHS Cite |
| :---: | :--- | :---: | :--- | :--- | :--- |
| **D1** | `Rāśi` | 1 | `30°00'` | $S$ | 6.5 |
| **D2** | `Horā` | 2 | `15°00'` | Odd $S$: $p=0 \to 4$ (`Le`), $p=1 \to 3$ (`Cn`). Even: swapped (`3, 4`). | 6.6 |
| **D3** | `Drekkāṇa` | 3 | `10°00'` | $(S + 4p) \bmod 12$ | 6.7–8 |
| **D4** | `Caturthāṃśa` | 4 | `7°30'` | $(S + 3p) \bmod 12$ | 6.9 |
| **D7** | `Saptāṃśa` | 7 | `4°17'08.57"` | $(S + 6(S \bmod 2) + p) \bmod 12$ (Even starts from 7th) | 6.10–11 |
| **D9** | `Navāṃśa` | 9 | `3°20'` | `start = [0, 9, 6, 3][S%4]`; $(9S + p) \bmod 12$ | 6.12–13 |
| **D10** | `Daśāṃśa` | 10 | `3°00'` | $(S + 8(S \bmod 2) + p) \bmod 12$ (Even starts from **9th**!) | 6.14–15 |
| **D12** | `Dvādaśāṃśa` | 12 | `2°30'` | $(S + p) \bmod 12$ (starts from sign $S$ itself) | 6.16 |
| **D16** | `Ṣoḍaśāṃśa` | 16 | `1°52'30"` | $(4(S \bmod 3) + p) \bmod 12$ (`Ari / Leo / Sag`) | 6.17–18 |
| **D20** | `Viṃśāṃśa` | 20 | `1°30'` | $(8(S \bmod 3) + p) \bmod 12$ (`Ari / Sag / Leo`) | 6.19–20 |
| **D24** | `Caturviṃśāṃśa` (`Siddhāṃśa`) | 24 | `1°15'` | Odd: $(4 + p) \bmod 12$ (`Leo`); Even: $(3 + p) \bmod 12$ (`Can` fwd) | 6.21–22 |
| **D27** | `Saptaviṃśāṃśa` (`Bhāṃśa`) | 27 | `1°06'40"` | $(3(S \bmod 4) + p) \bmod 12$ (`Ari / Can / Lib / Cap`) | 6.23–24 |
| **D30** | `Triṃśāṃśa` | 30 | **Unequal** | Odd `[0,5)→Ari, [5,10)→Aqu, [10,18)→Sag, [18,25)→Gem, [25,30)→Lib`;<br>Even `[0,5)→Tau, [5,12)→Vir, [12,20)→Pis, [20,25)→Cap, [25,30)→Sco` | 6.25–26 |
| **D40** | `Khavedāṃśa` | 40 | `0°45'` | $(6(S \bmod 2) + p) \bmod 12$ (`Ari / Lib`) | 6.27–28 |
| **D45** | `Akṣavedāṃśa` | 45 | `0°40'` | $(4(S \bmod 3) + p) \bmod 12$ (`Ari / Leo / Sag`) | 6.29–30 |
| **D60** | `Ṣaṣṭyaṃśa` | 60 | `0°30'` | $(S + p) \bmod 12$; 60 deity index: Odd $k = p + 1$, Even $k = 60 - p$ | 6.31–42 |

---

## 2. Competing Calculation Profiles (Explicit Configurable Enums)

| Division | Variant Enum | Rule | Tradition |
| :--- | :--- | :--- | :--- |
| **D2** | `Parashara` *(default)* | Leo/Cancer solar-lunar halves | BPHS 6.6 |
| **D2** | `Parivrittidvaya` | $(2S + p) \bmod 12$ | Cyclic 24-hora |
| **D2** | `Kashinatha` | `Ar:7/0, Ta:1/6, Ge:5/2, Cn:3/4, Le:4/3, Vi:2/5, Li:6/1, Sc:0/7, Sg:11/8, Cp:9/10, Aq:10/9, Pi:8/11` | Pt. Kashinath Rath / JHora |
| **D2** | `Somanatha` | Odd: forward pairs from `Ar`; Even: reverse from `Pi` | Somanatha / JHora |
| **D2** | `Jagannatha / RamanLabha` | `1st/7th` or `1st/11th` (odd/even swap) | B.V. Raman / JHora |
| **D3** | `Parashara` *(default)* | $(S + 4p) \bmod 12$ | BPHS 6.7–8 |
| **D3** | `Jagannatha` | Start `[0,9,6,3][S%4]` + `4p` | Puri / Narasimha Rao |
| **D3** | `SomanathaLocal / Cyclic` | Odd forward pairs/triplets; Even reverse | Somanatha / JHora |
| **D3** | `Parivrittitraya` | $(3S + p) \bmod 12$ | Cyclic 36-decan |
| **D24** | `ParasharaForward` *(default)* | Even signs advance forward from Cancer (`(3 + p) % 12`) | BPHS / Santhanam / JHora default |
| **D24** | `ParasharaReverseEven` | Even signs reverse backward from Cancer (`(3 - p).rem_euclid(12)`) | SJC / JHora alt |
| **D30** | `ParasharaUnequal` *(default)* | Classical 5/5/8/7/5 unequal zones | BPHS 6.25–26 |
| **D30** | `ParivrittiEqual` | `floor(λ) mod 12` (`1°` equal slices) | Cyclic D30 |
| **D60** | `ParasharaFromSign` *(default)* | $(S + p) \bmod 12$ | BPHS universal |
| **D60** | `FromAriesCyclic` | $p \bmod 12 = \lfloor 2\lambda \rfloor \bmod 12$ | Non-standard cyclic |

---

## 3. D60 Deities, Vargottama & Pushkara Zones

### 3.1 Shashtiamsha (D60) 60-Deity Table & Polarity (`B*`/`M*` mark minor BPHS edition variants)
1 Ghora (M), 2 Rakshasa (M), 3 Deva (B), 4 Kubera (B), 5 Yaksha (B*), 6 Kinnara (B*), 7 Bhrashta (M), 8 Kulaghna (M), 9 Garala (M), 10 Vahni (M), 11 Maya (M), 12 Purishaka (M), 13 Apampati (B), 14 Marutwan (B*), 15 Kaala (M), 16 Sarpa (M), 17 Amrita (B), 18 Indu (B), 19 Mridu (B), 20 Komala (B*), 21 Heramba (B), 22 Brahma (B), 23 Vishnu (B), 24 Maheshwara (B), 25 Deva (B*), 26 Ardra (B), 27 Kalinasha (B), 28 Kshiteesha (B), 29 Kamalakara (B), 30 Gulika (M), 31 Mrityu (M), 32 Kaala (M*), 33 Davagni (M), 34 Ghora (M), 35 Yama (M), 36 Kantaka (M), 37 Suddha (B), 38 Amrita (B), 39 Purnachandra (B), 40 Vishadagdha (M), 41 Kulanasha (M), 42 Vamshakshaya (M), 43 Utpata (M), 44 Kalarupa (M), 45 Saumya (B), 46 Komala (B), 47 Sheetala (B), 48 Karaladamshtra (M), 49 Chandramukhi (B), 50 Praveena (B), 51 Kalapavaka (M), 52 Dandayudha (M), 53 Nirmala (B), 54 Saumya (B*), 55 Krura (M), 56 Atisheetala (B), 57 Amrita (B*), 58 Payodhi (B*), 59 Bhramana (M), 60 Chandrarekha (B*). *(In even signs, reverse index `60 - p`.)*

### 3.2 Vargottama, Pushkara Navamsa (24 Padas) & Pushkara Bhaga (12 Degrees)
- **Vargottama:** $S_{D1} = S_{D9}$ (`0°–3°20'` Movable, `13°20'–16°40'` Fixed, `26°40'–30°` Dual).
- **Pushkara Navamsa (24 Padas — *Jataka Parijata* 1.58):**
  - Fire (`Ar, Le, Sg`): 7th (`20°–23°20'`) & 9th (`26°40'–30°`) → Libra, Sagittarius.
  - Earth (`Ta, Vi, Cp`): 3rd (`6°40'–10°`) & 5th (`13°20'–16°40'`) → Pisces, Taurus.
  - Air (`Ge, Li, Aq`): 6th (`16°40'–20°`) & 8th (`23°20'–26°40'`) → Pisces, Taurus.
  - Water (`Cn, Sc, Pi`): 1st (`0°–3°20'`) & 3rd (`6°40'–10°`) → Cancer, Virgo.
  *(Rohini P2, Punarvasu P4, and U.Ashadha P1 are simultaneously Vargottama + Pushkara Navamsa.)*
- **Pushkara Bhaga (12 exact degrees — *Jataka Parijata* 1.58):**
  `Ari 21°`, `Tau 14°`, `Gem 18°`, `Can 8°` *(var. 7°)*, `Leo 19°` *(var. 21°)*, `Vir 9°`, `Lib 24°`, `Sco 11°` *(var. 9°)*, `Sag 23°` *(var. 21°)*, `Cap 14°`, `Aqu 19°`, `Pis 9°` (configurable orb `±1.0°` or degree-exact).

---

## 4. Research Divisions: D81, D108 & D150 Nadiamsa

1. **D81 — Navanavamsa (`30°/81 = 0°22'13.333..."`, `924_000_000` ticks):**
   Algebraic identity theorem: $(9 \cdot ((9\lambda) \bmod 360^\circ)) \bmod 360^\circ \equiv (81\lambda) \bmod 360^\circ$, and $81 \equiv 9 \pmod{12}$. Hence **$D9(D9(\lambda))$ and Cyclic D81 are 100% mathematically identical** in every sign.
2. **D108 — Ashtottaramsa (`30°/108 = 0°16'40"`, `693_000_000` ticks):**
   Non-commutative! Because Parashara D12 starts from $S$, all three variants diverge and MUST be selectable:
   - **`D9OfD12` (JHora D-108 Default):** $(9S + m) \bmod 12$ ($m \in 0..107$, continuous progression from Ari/Cap/Lib/Can).
   - **`D12OfD9`:** $(9S + \lfloor 9d/30 \rfloor + m) \bmod 12$ (jumps `+2` signs at each `3°20'` Navamsa cusp!).
   - **`CyclicAries` (108th Harmonic):** $m \bmod 12$ (every sign starts at Aries).
   *Divergence proof at `3°20' Aries`*: `D9OfD12 = Aries (0)`, `D12OfD9 = Taurus (1)`.
3. **D150 — Nadiamsa (Two Explicitly Separated Research Profiles):**
   - **Profile A — `Equal150` (`0°12'00"` / slice, `~47.9 s` average ASC motion, `~24 s` per Purva/Uttara half):**
     $k = \lfloor d / 0.2^\circ \rfloor \in 0..149$. Movable: $n = k+1$ (`1..150`); Fixed: $n = 150-k$ (`150..1`); Dual: $n = ((k+75) \bmod 150)+1$ (`76..150, 1..75` — *Candra Kalā Nāḍī*). Map sign via `Cyclic` (`(6S + k) % 12`) or `ChandraKalaNameOrder`.
   - **Profile B — `UnequalShodashavarga150` (*Deva Keralam* / C.S. Patel / JHora):**
     Exact sorted union of all 149 distinct reduced fractions $a/d \in (0, 1)$ dividing `{1,2,3,4,7,9,10,12,16,20,24,27,30,40,45,60}` ($\sum \varphi(d) = 149$), partitioning `[0°, 30°)` into **150 unequal atomic cells** inside which every Shodashavarga D1–D60 is invariant! Cell widths range from `30'` (`~120 s`) down to **`1'40"` (`2/27..3/40` = `2°13'20"..2°15'00"`, `~6.7 s` clock time)**, evaluated with zero float error by rational cross-multiplication.

---

## 5. Performance, Birth-Time Sensitivity & Reference Verification

- **Single-Chart Shodashavarga:** Zero-allocation `varga_longitude(lon: AngleDeg, varga: VargaKind, conv: VargaConvention)` (`<= 2 μs` p50 for full 16–19 vargas × 10 bodies + Lagna).
- **Sweep Vectorization:** Flat SoA loop compiles integer division by constant `cell = TICKS_PER_SIGN / n` to multiply-high (`~3` cycles), clearing 100 time samples × 10 bodies × 19 vargas in `< 50 μs`.
- **Birth-Time Sensitivity:** D60 flips every `~2 min` (`~12 s` at `64°N`); D150 every `~48 s` (`~5 s` at `64°N`, down to `6.7 s` mid-lat in unequal cells) — every `VargaPlacement` exposes exact `distance_to_boundary_arcsec` directly into `BirthTimeSensitivityReport`.
- **Golden Test Vectors (`D81/D108/D150` at `2°14'00" Aries`):** `D81 = Libra (6)`; `D108 = Sagittarius (8)`; `Equal150 = Nadiamsa #12 / Pisces (11)`; `Unequal150` falls inside narrowest `1'40"` cell `[2/27, 3/40)`. Also cross-verified on full TV1 & TV2 charts in [SHADBALA_SPECIFICATION.md](SHADBALA_SPECIFICATION.md).
