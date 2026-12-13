# PARABOLA — Panchanga & Muhurta Specification (Phase 0)

**Authority:** Agent C (Hindu Calendrical & Ritual Specialist)  
**Primary Sources:** *Sūrya Siddhānta*, *Muhūrta Cintāmaṇi* (Rāma Daivajña, 1600 CE), *Kāla Prakāśikā*, *Vidyāmādhavīyam*, Rashtriya & Drik Panchang conventions.  
**Reuse Strategy:** Strictly separates **Astronomical Core** (`swe_calc_ut`, `swe_rise_trans`, `laminar_one::geom`, bracketed Brent root-finder generalizing `src/lunations.rs`, interval subtraction extending `src/patterns.rs`) from **Ritual Convention Layer** (`PanchangaConfig` / `MuhurtaConfig`). **Ayanamsa Invariance:** Tithi and Karana are strictly ayanamsa-independent; Nakshatra depends on $-A(t)$ and Nitya Yoga on $-2A(t)$.

---

## 1. The Five Limbs of Panchanga

Let $\text{norm}_{360}(x) \in [0^\circ, 360^\circ)$ (`laminar_one::geom::mod_360` + `CircleTicks`).

### 1.1 Tithi (30 Lunar Days)
$$\Delta\lambda = \text{norm}_{360}(\lambda_\Moon - \lambda_\odot), \qquad T = \left\lfloor \frac{\Delta\lambda}{12^\circ} \right\rfloor + 1 \in \{1..30\}$$
- **Paksha:** `1–15 = Shukla` (`15 = Purnima`), `16–30 = Krishna` (`30 = Amavasya`).
- **5-Fold Group (*Samjna*):** `((T_p - 1) % 5) + 1` → `Nanda (1,6,11)`, `Bhadra (2,7,12)`, `Jaya (3,8,13)`, **`Rikta (4,9,14 — avoid)`**, `Purna (5,10,15)` *(Amavasya #30 = Pitru hard reject)*.
- **Complete 30-Tithi Names (1..15 Shukla & 16..30 Krishna repeat `1..14`):** `1 Pratipada, 2 Dwitiya, 3 Tritiya, 4 Chaturthi, 5 Panchami, 6 Shashthi, 7 Saptami, 8 Ashtami, 9 Navami, 10 Dashami, 11 Ekadashi, 12 Dwadashi, 13 Trayodashi, 14 Chaturdashi`, ending `15 Purnima` / `30 Amavasya`.
- **Udaya vs. Kshaya vs. Vriddhi:** Instantaneous $T(t)$ governs Muhurta/charts; **Udaya Tithi** $T(t_{\text{rise}}(D))$ anchors civil-day headers. If $t_{\text{start}}(k) > t_{\text{rise}}(D)$ and $t_{\text{end}}(k) < t_{\text{rise}}(D+1)$ → **Kshaya (Omitted) Tithi**; if $k$ spans two sunrises → **Vriddhi (Repeated) Tithi**.

### 1.2 Vara (Sunrise-to-Sunrise Hindu Weekday)
$D_{\text{vara}}(t) = D$ if $t \ge t_{\text{rise}}(D)$, else $D - 1\text{ day}$ (`w = 0..6 Sun..Sat`, `V = w + 1`):
`0 Ravivara (Sun), 1 Somavara (Mon), 2 Mangalavara (Tue), 3 Budhavara (Wed), 4 Guruvara (Thu), 5 Shukravara (Fri), 6 Shanivara (Sat)`. Polar latitudes invoke non-panicking `SolarEventStatus` fallback.

### 1.3 Nakshatra (27 Equal + Intercalary 28th Abhijit)
$n_0 = \lfloor \lambda^{\text{sid}}_\Moon \cdot 27 / 360^\circ \rfloor \in 0..26$ (via `CircleTicks`). **7 Muhurta Ganas:** `Dhruva` (`Rohini, U.Phalguni, U.Ashadha, U.Bhadra`), `Chara` (`Punarvasu, Swati, Shravana, Dhanishtha, Shatabhisha`), `Kshipra` (`Ashwini, Pushya, Hasta`), `Mridu` (`Mrigashirsha, Chitra, Anuradha, Revati`), `Tikshna` (`Ardra, Ashlesha, Jyeshtha, Mula`), `Ugra` (`Bharani, Magha, P.Phalguni, P.Ashadha, P.Bhadra`), `Mishra` (`Krittika, Vishakha`). **Pushya** is universally auspicious **except for Marriage (*Vivaha*)**. Expose `in_abhijit_nakshatra` (`276°40'00"–280°53'20"` sidereal) independently of 27-fold Dasha indexing.

### 1.4 Nitya Yoga (27 Lunisolar Sums)
$$Y = \left\lfloor \frac{\text{norm}_{360}(\lambda^{\text{sid}}_\odot + \lambda^{\text{sid}}_\Moon) \cdot 27}{360^\circ} \right\rfloor + 1 \in \{1..27\}$$
1 **Vishkambha** (`3 gh` *p*), 2 Priti, 3 Ayushman, 4 Saubhagya, 5 Shobhana, 6 **Atiganda** (`6 gh` *p*), 7 Sukarma, 8 Dhriti, 9 **Shula** (`5 gh` *p*), 10 **Ganda** (`6 gh` *p*), 11 Vriddhi, 12 Dhruva, 13 **Vyaghata** (`9 gh` *p*), 14 Harshana, 15 **Vajra** (`3 gh` *p*), 16 Siddhi, 17 **Vyatipata** (**100% malefic**), 18 Variyan, 19 **Parigha** (`30 gh` *p*), 20 Shiva, 21 Siddha, 22 Sadhya, 23 Shubha, 24 Shukla, 25 Brahma, 26 Indra, 27 **Vaidhriti** (**100% malefic**). Configurable `YogaExclusionMode`: `ClassicalGhatiProportional` *(default)* vs `StrictFullDuration`.

### 1.5 Karana (60 Half-Tithis $\to$ 11 Karanas)
$k = \lfloor \Delta\lambda / 6^\circ \rfloor + 1 \in \{1..60\}$.
- Fixed (`Sthira`): `k=1 → Kimstughna`, `k=58 → Shakuni`, `k=59 → Chatushpada`, `k=60 → Naga`.
- Movable (`Chara` for `2 <= k <= 57`, `(k - 2) % 7`): `0 Bava, 1 Balava, 2 Kaulava, 3 Taitila, 4 Garaja, 5 Vanija, 6` **`Vishti (Bhadra)`** *(malefic: occurs at `k ∈ {8,15,22,29,36,43,50,57}`)*.

---

## 2. Sunrise/Sunset Temporal Subdivisions (Day `w = 0..6`, Sun..Sat)

Sunrise/sunset follow `RiseSetConvention` (`UpperLimbApparent`, `DiscCenterApparent`, `DiscCenterGeometric`; [CALCULATION_CONVENTIONS.md](CALCULATION_CONVENTIONS.md)) yielding $D_{\text{day}} = t_{\text{set}} - t_{\text{rise}}$ and $D_{\text{night}} = t_{\text{rise,next}} - t_{\text{set}}$:

| Weekday (`w`) | Rahu Kalam (`1/8` Day) | Yamaganda (`1/8` Day) | Gulika Day (`1/8` Day) | Gulika Night (`1/8`) | Dur Muhurta (Day `1/15`, Canonical Drik) |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Sun (0)** | **8** | **5** (`(4-w)%7+1`) | **7** (`7-w`) | 3 (`(2-w)%7+1`) | Day **14** |
| **Mon (1)** | **2** | **4** | **6** | 2 | Day **9, 12** |
| **Tue (2)** | **7** | **3** | **5** | 1 | Day **4**, **Night 7** |
| **Wed (3)** | **5** | **2** | **4** | 7 | Day **8** *(overlaps Abhijit!)* |
| **Thu (4)** | **6** | **1** | **3** | 6 | Day **6, 12** |
| **Fri (5)** | **4** | **7** | **2** | 5 | Day **4, 9** *(Telugu variant: 4, 12)* |
| **Sat (6)** | **3** | **6** | **1** | 4 | Day **1, 2** |

- **Tamil *Kuligai* Toggle (`gulika_auspicious_for_growth`):** When enabled, treats Gulika Kalam as auspicious for growth/repeatable activities.
- **Abhijit Muhurta:** `[7/15, 8/15]` of $D_{\text{day}}$ (voided on Wednesdays unless `allow_abhijit_on_wednesday = true`, and avoided for southward travel).
- **Choghadiya (`C = [0:Udveg(Su), 1:Char(Ve), 2:Labh(Me), 3:Amrit(Mo), 4:Kaal(Sa), 5:Shubh(Ju), 6:Rog(Ma)]`, $p \in 0..7$):**
  - Day: `C[(3*w + p) % 7]`; Night: `C[(3*w + 5 + 5*p) % 7]`. Auspicious: `Amrit, Shubh, Labh, Char`.
- **Planetary Hora ($H = [\text{Su, Ve, Me, Mo, Sa, Ju, Ma}]$, $h \in 0..23$):**
  - `HoraLord(w, h) = H[(3*w + h) % 7]`. Modes: `UnequalSeasonal` (`D_day/12`, `D_night/12`, default) vs `EqualHourly`.

---

## 3. Personal & Electional Filters + Regional Lunar Months

- **Tara Bala & 27-Fold Navatara Chakra:** `d27 = (n_tr - n_birth).rem_euclid(27) + 1`; `tara = (d27 - 1)%9 + 1`:
  `1 Janma (cautious), 2 Sampat (OK), 3 Vipat (REJECT), 4 Kshema (OK; caution #22 Vainashika), 5 Pratyak (REJECT), 6 Sadhana (OK), 7 Naidhana (REJECT), 8 Mitra (OK), 9 Parama Mitra (OK)`.
- **Chandra Bala & Gochar Vedha:** `h_moon = (r_tr - r_birth).rem_euclid(12) + 1`:
  Auspicious `{1,3,6,7,10,11}`; Moderate Silver `{2,5,9}`; Cautious/Iron `{4, 8 (Ashtama hard reject), 12}`. Optional Vedha pairs `1↔5, 3↔9, 6↔12, 7↔2, 10↔4, 11↔8` (**Sun causes NO Moon Vedha**!).
- **CRITICAL DISAMBIGUATION — Two Independent "Panchaka" Systems:**
  1. **`LagnaPanchaka`:** $R = (T + V + N + L [+ \text{Dhruva}(L)]) \bmod 9$ (`0,3,5,7` Clear; `1 Mrityu, 2 Agni, 4 Raja, 6 Chora, 8 Roga`; optional Dhruva offsets `Ari=5, Tau=7, Cap=2, Aqu=4, Pis=6`).
  2. **`DhanishthaPanchaka`:** Sidereal Moon $\in [300^\circ, 360^\circ)$ (Dhanishtha P3 through Revati — Aquarius/Pisces). Bans roof construction, wood/fuel collection, bedding, southbound travel, unritualized cremation.
- **Vishti / Bhadra Vas:** Swarga (`Ar,Ta,Ge,Sc`), Patala (`Vi,Li,Sg,Cp`), **Prithvi/Mrityu (`Cn,Le,Aq,Pi` — strictly malefic)**. Always reject Bhadra Mukha; toggle `RejectAllVishti` vs `RejectPrithviLokaOnly`.
- **Amanta vs. Purnimanta, Adhika & Kshaya:** Anchor Adhika Masa strictly to a 0-Sankranti New-Moon-to-New-Moon interval (`Purnimanta` shifts normal Krishna Paksha by `+1` month while keeping Adhika wrapped inside!). Four Sankranti solar cutoffs: Tamil (`Sunset`), Malayalam (`0.6·D_day`), Bengali (`Midnight`), Odisha (`Sunrise`).
- **Muhurta Search Rule Matrix (`7` Profiles):** `Travel (Yatra)`, `Marriage (Vivaha — forbids Pushya, Venus/Jupiter combustion)`, `House Entry (Griha Pravesha — forbids Agni/Dhanishtha Panchaka, favors Fixed Lagna)`, `Business`, `Learning (forbids Anadhyaya 1,8,14,15,30)`, `Medical`, `General Auspicious`.

---

## 4. Golden Verification Case (New Delhi, `2025-01-14 12:00:00 IST`, Drik Parity)

- **Location/Time:** `28.6139° N, 77.2090° E`, `06:30:00 UTC` (`JD 2460689.7708333`), Lahiri `24°12'26"`, `UpperLimbApparent`: Sunrise `07:15:00 IST`, Sunset `17:46:00 IST` (`Dinamana = 631 min`).
- **Limbs at `12:00 IST`:** `Tithi = 16 (Krishna Pratipada, Nanda, 34.71%)` • `Vara = Mangalavara (Tue)` • `Nakshatra = #8 Pushya P1` • `Yoga = #1 Vishkambha (leading 3 ghatis clear)` • `Karana = #31 Balava` • `Amanta = Pausha / Purnimanta = Magha / Saura = Makara Day 1`.
- **Subdivisions:** `Rahu Kalam 15:08–16:27` • `Yamaganda 09:53–11:12` • `Gulika 12:30–13:49` • `Abhijit 12:09–12:52` • `Dur Muhurta 09:21–10:03 & 23:09–00:04` • `Choghadiya = Labh` • `Hora = Saturn`. (Exact minute parity with Drik Panchang.)
