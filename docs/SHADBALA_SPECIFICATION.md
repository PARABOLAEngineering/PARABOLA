# PARABOLA — Shadbala, Bhava Bala, Vimsopaka, Avasthas, Special Lagnas & Upagrahas (Phase 0)

**Authority:** Agent A (Classical Jyotish Scholar)  
**Primary Texts:** *BPHS* Ch. 3–7, 26–27, 45; *Śrīpati Paddhati*; *Phaladīpikā* Ch. 2, 4, 25; *Sārāvalī* Ch. 5; B.V. Raman (*Graha and Bhava Balas*).  
**Units & Reuse:** **1 Rūpa = 60 Virūpas (Ṣaṣṭyaṃśas)** over the 7 classical grahas (`Sun..Saturn`; Rahu/Ketu excluded from Shadbala). Reuses `AnalyzedPlanet` (`lon, lat, dec, speed_lon`), `swe_houses_ex2('S')` Sripati Madhyas/Sandhis, `swe_rise_trans`, and `src/phenomena.rs` apparent disk diameter (for modern Yuddha Bala).

---

## 1. Foundational Dignity & Pañcadhā Maitrī Tables (`BPHS Ch. 3`)

- **Deep Exaltation (`Uchcha`) / Deep Debilitation (`Neecha`):**
  `Sun: 10° / 190°` • `Moon: 33° / 213°` • `Mars: 298° / 118°` • `Mercury: 165° / 345°` • `Jupiter: 95° / 275°` • `Venus: 357° / 177°` • `Saturn: 200° / 20°`.
- **Moolatrikona Spans (D1 ONLY):** Sun `Le [0°,20°)`; Moon `Ta [3°,30°)` *(or `[4°,30°)`)*; Mars `Ar [0°,12°)`; Mercury `Vi [15°,20°)` (`[0°,15°)` Exalt, `[20°,30°)` Own); Jupiter `Sg [0°,10°)`; Venus `Li [0°,15°)`; Saturn `Aq [0°,20°)`.
- **Naisargika Maitri:** Sun `+1 {Mo,Ma,Ju}`, `-1 {Ve,Sa}`; Moon `+1 {Su,Me}`, no `-1`; Mars `+1 {Su,Mo,Ju}`, `-1 {Me}`; Mercury `+1 {Su,Ve}`, `-1 {Mo}`; Jupiter `+1 {Su,Mo,Ma}`, `-1 {Me,Ve}`; Venus `+1 {Me,Sa}`, `-1 {Su,Mo}`; Saturn `+1 {Me,Ve}`, `-1 {Su,Mo,Ma}`. All omitted pairs = `0` (Neutral).
- **Tatkalika Maitri:** From D1 sign delta `(S_B - S_A) mod 12 + 1`: **`{2,3,4,10,11,12}` → `+1`**, **`{1,5,6,7,8,9}` → `-1`**.
- **Panchadha Maitri (`sum ∈ -2..+2`):** `+2 Adhimitra (22.5)`, `+1 Mitra (15.0)`, `0 Sama (7.5)`, `-1 Shatru (3.75)`, `-2 Adhishatru (1.875)`. Own = `30.0`, D1 Moolatrikona = `45.0`.

---

## 2. The Six Shadbala Components (`60 Virupas = 1 Rupa`)

1. **Sthāna Bala (`Uchcha + Saptavargaja + Ojhayugma + Kendrādi + Drekkāṇa`):**
   - `UchchaBala = shortest_arc(λ, λ_neecha) / 3.0 ∈ [0, 60]`.
   - `Saptavargaja`: Sum over `{D1, D2, D3, D7, D9, D12, D30}` using D1 Panchadha Maitri (`D1 Moolatrikona = 45`, Own = `30`).
   - `Ojhayugma`: `+15` each for D1 & D9 in Even sign (`Moon, Venus`) or Odd sign (`Sun, Mars, Mercury, Jupiter, Saturn`).
   - `Kendrādi`: House in `{1,4,7,10} → 60`, `{2,5,8,11} → 30`, `{3,6,9,12} → 15`.
   - `Drekkāṇa`: `+15` if 1st decan `[0,10)` for `{Su,Ma,Ju}`, 2nd `[10,20)` for `{Me,Sa}`, 3rd `[20,30)` for `{Mo,Ve}`.
2. **Dig Bala:** `shortest_arc(λ, C_zero) / 3.0 ∈ [0, 60]`, where zero cusps are: `{Ju,Me}: 7th (Dsc)`, `{Mo,Ve}: 10th (MC)`, `{Sa}: 1st (Asc)`, `{Su,Ma}: 4th (IC)`.
3. **Kāla Bala (`Natonnata + Paksha + Tribhaga + VMDH + Ayana + Yuddha`):**
   - `Natonnata`: $U \in [0,12]$ hours from local midnight (`LocalMeanTime` vs `ApparentSolarTime` toggle): Diurnal `{Su,Ju,Ve}` get $5U$; Nocturnal `{Mo,Ma,Sa}` get $60 - 5U$; Mercury = `60.0`.
   - `Paksha`: $P = \min(|\lambda_\Moon - \lambda_\odot|, 360^\circ - |\Delta|) / 3$. Benefics = $P$; **Moon = `2P`** *(toggleable BPHS default, max 120)*; Malefics = `60 - P`.
   - `Tribhāga`: Day 1/3 `Me=60`, 2/3 `Su=60`, 3/3 `Sa=60`; Night 1/3 `Mo=60`, 2/3 `Ve=60`, 3/3 `Ma=60`; `Jupiter = 60` always.
   - `Abda-Māsa-Vāra-Horā`: Year `15`, Month `30`, Weekday `45`, Hora `60` (`AharganaSavana360` vs `ChaitraShukla` vs `MeshaSankranti`; `Equal60Min` vs `UnequalTwelfths`).
   - `Ayana`: $A = (\varepsilon \pm \delta)\cdot 60 / (2\varepsilon)$ (`+δ` for `Su,Ma,Ju,Ve`; `-δ` for `Mo,Sa`; `+|δ|` for `Me`; $\varepsilon \in \{23.45^\circ, 24.0^\circ, \varepsilon_{\text{true}}\}$). **Sun Ayana Bala is doubled (`2A`, max 120) in Kala Bala.**
   - `Yuddha`: For Tara pairs `< 1°` apart, transfer $|\text{TriBala}_A - \text{TriBala}_B| / \max(|d_A - d_B|, 10^{-3})$ from loser to victor (`NorthernLatitude` / `NorthernDeclination` / `Magnitude` profile; `SuryaSiddhantaBimba` vs `swe_pheno_ut` angular diameter).
4. **Ceṣṭā Bala:** Sun = undoubled Ayana Bala; Moon = undoubled Paksha Bala; 5 Tara planets support 3 profiles: `SuryaSiddhantaChestaKendra` (`reduced(|Seeghrochcha - circ_mid(M, λ)|) / 3`), `ModernHeliocentricChestaKendra`, or `DiscreteEightMotionStates` (Vakra `60`, Fast `45`, etc.).
5. **Naisargika Bala (`60·k/7`):** Sun `60.00`, Moon `51.43`, Venus `42.86`, Jupiter `34.29`, Mercury `25.71`, Mars `17.14`, Saturn `8.57`.
6. **Dṛk Bala (`BPHS 26`):** Piecewise-linear base curve $D_{\text{base}}(\theta)$ ($\theta = (\lambda_{\text{target}} - \lambda_{\text{src}}) \bmod 360^\circ$: `0` in `[0,30)`, `(θ-30)/2` `[30,60)`, `θ-45` `[60,90)`, `90-θ/2` `[90,120)`, `150-θ` `[120,150)`, `2(θ-150)` `[150,180)`, `(300-θ)/2` `[180,300)`, `0` `[300,360)`) PLUS `+15` Mars (4th/8th), `+30` Jupiter (5th/9th), `+45` Saturn (3rd/10th) with configurable `Capped60` toggle; summed with `+1/4` Benefics and `-1/4` Malefics.
- **Required Minimums (Rupas / Virupas):** `Sun 6.5 (390)`, `Moon 6.0 (360)`, `Mars 5.0 (300)`, `Mercury 7.0 (420)`, `Jupiter 6.5 (390)`, `Venus 5.5 (330)`, `Saturn 5.0 (300)`.

---

## 3. Bhāva Bala, Viṃśopaka Bala, Iṣṭa/Kaṣṭa Phala & Avasthās

- **Bhava Bala (`1..12`):** `Bhavadhipati` (Shadbala of house sign lord) + `Bhava Digbala` (`Nara`: Peak 1st; `Jalacara`: Peak 4th; `Keeta` [Sco]: Peak 7th; `Chatushpada`: Peak 10th; score `10 * ΔH` or continuous arc) + `Bhava Drishti` (BPHS standard: `Jup/Mer = +1.0`, other benefics `+0.25`, malefics `-0.25`).
- **Vimsopaka Bala (`20-pt scale: Own/MT 20, Adhimitra 18, Mitra 15, Sama 10, Shatru 7, Adhishatru 5`):**
  `Shadvarga = (D1*6 + D2*2 + D3*4 + D9*5 + D12*2 + D30*1)/20`; `Saptavarga = (5+2+3+1+2.5+4.5+2)/20`; `Dasavarga = (3+1.5*6 + 5)/20`; `Shodashavarga = (3.5, 1, 1, 0.5, 0.5, 3, 0.5, 0.5, 2, 0.5, 0.5, 0.5, 1, 0.5, 0.5, 4)/20` (all sum cleanly to `20.0`).
- **Ishta / Kashta Phala:** $\text{Ishta} = \sqrt{U \cdot C}$, $\text{Kashta} = \sqrt{(60 - U)(60 - C)}$.
- **Planetary Avasthas:** `Baladi` (6° fifths: odd forward `Bala..Mrita`, even reverse), `Jagradadi` (`Jagrat/Swapna/Sushupta`), `Deeptadi` (9/10 states: `Kopita, Vikala, Deepta, Swastha, Mudita, Shanta, Deena, Duhkhita, Khala`), `Lajjitadi` (6 relational bitflags: `Lajjita, Garvita, Kshudhita, Trushita, Mudita, Kshobhita`).

---

## 4. Special Lagnas (`Viśeṣa Lagna`) & Upagrahas (Summary)

Extending `src/lots.rs` + `swe_rise_trans`:
- **Bhava Lagna:** `λ_sr + 15°·Δt_h`; **Hora Lagna:** `λ_sr + 30°·Δt_h`; **Ghatika Lagna:** `λ_sr + 75°·Δt_h`.
- **Sree Lagna:** `λ_Asc + 360°·f_moon_nak`; **Pranapada:** `λ_Sun + shift(0/240/120 by modality) + 300°·Δt_h`.
- **Varnada Lagna:** Dual profiles (`ContinuousAngleJHora` vs `SignOnlyBphs`); **Indu Lagna:** 9L Kala sum (`Su 30, Mo 16, Ma 6, Me 8, Ju 10, Ve 12, Sa 1`) mod 12 counted from Moon sign (*Uttara Kalamrita*).
- **Aprakasha Grahas:** `Dhooma = (Sun + 133°20')`, `Vyatipata = 360° - Dh`, `Parivesha = Vy + 180°`, `Indrachapa = Dh + 180°`, `Upaketu = Sun - 30°`.
- **Gulika & Mandi:** Configurable `GulikaMandiProfile` (`DistinctBphsVsPhaladeepika`, `BphsStartAndMiddle`, `IdenticalPhaladeepika`) separating BPHS 8-part Saturn octants (`Start/Mid/End`) from Phaladeepika Ch. 25 30-ghati scaled table (`Day: 26,22,18,14,10,6,2`; `Night: 10,6,2,26,22,18,14`), plus Kaala, Mrityu, Ardhaprahara, Yamaghantaka.

---

## 5. Golden Worked Reference Tests (`TV1` & `TV2`)

- **TV1 (Thu Daytime, `t=10:30`, `sr=06:00`, `Asc=112.5° Cn`, `Sun=224.4375° Sc`, `Moon=314.4375° Aq`, `Mar=17.25° Ar`, `Mer=238.75° Sc`, `Jup=104.25° Cn`, `Ven=186.5° Li`, `Sat=281.75° Cp`):**
  - *Uchcha:* `Su 11.4792, Mo 33.8125, Ma 33.5833, Me 35.4167, Ju 56.9167, Ve 3.1667, Sa 32.7500`.
  - *Dig:* `Su 7.3125, Mo 22.6875, Ma 58.2500, Me 17.9167, Ju 57.2500, Ve 54.6667, Sa 56.4167`.
  - *Paksha (`90°`):* Benefics `30.0`, Moon `60.0`, Malefics `30.0`.
  - *Special Lagnas:* `BL 291.75°, HL 359.25°, GL 201.75°, SL 322.3125°, Indu = Scorpio (7), PP 14.4375°`.
  - *Aprakasha:* `Dh 357.7708°, Vy 2.2292°, Pa 182.2292°, In 177.7708°, Up 194.4375°`.
  - *Thu Day Gulika/Mandi:* BPHS 8-part (`09:00 / 09:45 / 10:30`); PD 30-ghati Mandi (`10:00:00`).
- **TV2 (Sat Night, `ss=18:30, nsr=05:30`, `Asc=21° Ar` Pushkara Nav+Bhaga, `Sun=190° Li` deep Neecha, `Mo=44° Ta` Vargottama+Pushkara, `Ma=298° Cp` deep Uchcha, `Me=185° Li`, `Ju=275° Cp` deep Neecha, `Ve=219° Sc`, `Sa=200° Li` deep Uchcha):**
  - *Sat Night Gulika/Mandi:* BPHS (`k=3`: `22:37:30 / 23:18:45 / 00:00:00`), PD Mandi (`g=14`: `23:38:00`).
  - *Yogas:* `Ruchaka` = `StrictlySatisfied`, `Shasha` = `StrictlySatisfied`, `NeechaBhanga(Jupiter)` = `StrictlySatisfied` (Clauses 1 & 2), `Budhaditya` = `Modified`.
