# PARABOLA — Ashtakavarga Specification (Phase 0)

**Authority:** Agent A (Classical Jyotish Scholar), Agent D (Bindu/Rekhā Convention Hygiene), Agent G (Bitmask/Transit Speedup)  
**Primary Texts:** *BPHS* Ch. 66–72; *Bṛhat Jātaka* Ch. 9; *Phaladīpikā* Ch. 23; *Sārāvalī* Ch. 51.  
**Reuse Strategy:** Consumes D1 sidereal signs (`0..11`) from `FullChartAnalysis` (`Sun..Saturn + Lagna`; Rahu/Ketu excluded from classical SAV=337) and plugs directly into `src/timeline.rs` & `TemporalQueryEngine` as a high-speed transit scoring & Kakshya predicate.

---

## 1. Terminology Hazard (`Bindu` vs. `Rekhā` Inversion)

- North Indian & modern software call benefic dots **`Bindus`** (`1`) and zeros **`Rekhās`** (`0`), whereas many BPHS / South Indian editions **invert** the terms (`Rekhā` = benefic point)!
- **PARABOLA UI/JSON Rule:** Always field-name keys unambiguously as `benefic_points` (`bav_points[12]`, `sav_points[12]`) and display *"Benefic Points (Bindus)"* in UI alongside a regional convention footnote in `AshtakavargaConfig`.

---

## 2. Exact 8-Contributor Bhinnashtakavarga (BAV) Offset Matrix (`BPHS Ch. 66–70`)

For contributor $C$ in D1 sign $s_C \in \{0..11\}$, each 1-based offset $h \in \mathcal{H}_{P,C}$ awards `+1` to sign $(s_C + h - 1) \bmod 12$:

| Target BAV | From **Sun** | From **Moon** | From **Mars** | From **Mercury** | From **Jupiter** | From **Venus** | From **Saturn** | From **Lagna** | **Sum** |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :---: |
| **Sun** | `1,2,4,7,8,9,10,11` (8) | `3,6,10,11` (4) | `1,2,4,7,8,9,10,11` (8) | `3,5,6,9,10,11,12` (7) | `5,6,9,11` (4) | `6,7,12` (3) | `1,2,4,7,8,9,10,11` (8) | `3,4,6,10,11,12` (6) | **48** |
| **Moon** | `3,6,7,8,10,11` (6) | `1,3,6,7,10,11` (6) | `2,3,5,6,9,10,11` (7) | `1,3,4,5,7,8,10,11` (8) | `1,4,7,8,10,11,12` (7) | `3,4,5,7,9,10,11` (7) | `3,5,6,11` (4) | `3,6,10,11` (4) | **49** |
| **Mars** | `3,5,6,10,11` (5) | `3,6,11` (3) | `1,2,4,7,8,10,11` (7) | `3,5,6,11` (4) | `6,10,11,12` (4) | `6,8,11,12` (4) | `1,4,7,8,9,10,11` (7) | `1,3,6,10,11` (5) | **39** |
| **Mercury** | `5,6,9,11,12` (5) | `2,4,6,8,10,11` (6) | `1,2,4,7,8,9,10,11` (8) | `1,3,5,6,9,10,11,12` (8) | `6,8,11,12` (4) | `1,2,3,4,5,8,9,11` (8) | `1,2,4,7,8,9,10,11` (8) | `1,2,4,6,8,10,11` (7) | **54** |
| **Jupiter** | `1,2,3,4,7,8,9,10,11` (9) | `2,5,7,9,11` (5) | `1,2,4,7,8,10,11` (7) | `1,2,4,5,6,9,10,11` (8) | `1,2,3,4,7,8,10,11` (8) | `2,5,6,9,10,11` (6) | `3,5,6,12` (4) | `1,2,4,5,6,7,9,10,11` (9) | **56** |
| **Venus** | `8,11,12` (3) | `1,2,3,4,5,8,9,11,12` (9) | `3,5,6,9,11,12` (6) | `3,5,6,9,11` (5) | `5,8,9,10,11` (5) | `1,2,3,4,5,8,9,10,11` (9) | `3,4,5,8,9,10,11` (7) | `1,2,3,4,5,8,9,11` (8) | **52** |
| **Saturn** | `1,2,4,7,8,10,11` (7) | `3,6,11` (3) | `3,5,6,10,11,12` (6) | `6,8,9,10,11,12` (6) | `5,6,11,12` (4) | `6,11,12` (3) | `3,5,6,11` (4) | `1,3,4,6,10,11` (6) | **39** |
| **SAV Total** | — | — | — | — | — | — | — | — | **337** |
| **Lagna BAV** *(opt.)* | `3,4,6,10,11,12` (6) | `3,6,10,11` (4) | `1,3,6,10,11` (5) | `1,2,4,6,8,10,11` (7) | `1,2,4,5,6,7,9,10,11` (9) | `1,2,3,4,5,8,9,11` (8) | `1,3,4,6,10,11` (6) | `3,6,10,11` (4) | **49** *(386)* |

- **Competing Variant (`AshtakavargaTable`):** `BphsStandard` *(default)* vs `BrihatJatakaVarahamihira` (BJ 9 replaces `12`→`2` on Moon-from-Jupiter and `5`→`4` on Venus-from-Mars; totals remain `49`, `52`, and **337**).

---

## 3. Trikona & Ekadhipatya Shodhana + Shodhya Pinda (`BPHS Ch. 71`)

### 3.1 Trikona Shodhana (4 Elemental Trines $(e, e+4, e+8)$)
For values $(x, y, z)$ and zero-count $z_0$:
- $z_0 = 3$: unchanged `(0, 0, 0)`.
- $z_0 = 2$: zero out the single non-zero value → **`(0, 0, 0)`** (`BPHS 71.5`).
- $z_0 = 1$: **no reduction** → unchanged `(x, y, z)` (`BPHS 71.4`).
- $z_0 = 0$: subtract $m = \min(x, y, z)$ from all three → `(x - m, y - m, z - m)` (`x=y=z → 0,0,0`).

### 3.2 Ekadhipatya Shodhana (Dual-Ruled Pairs `(0,7), (1,6), (2,5), (8,11), (9,10)`; Sun/Moon Exempt)
Using post-Trikona $(a, b)$ and classical 7-planet occupancy (`Rahu/Ketu` excluded):
1. If $a = 0$ or $b = 0$: no reduction.
2. If both occupied: no reduction.
3. If both unoccupied: if $a = b \to (0, 0)$; else $(\min(a,b), \min(a,b))$ *(optional `SubtractBothEmpty` sub-variant: $|a-b|$ on larger)*.
4. If one occupied ($v_{\text{occ}}$) and one empty ($v_{\text{emp}}$): occupied unchanged; empty becomes `v_emp - v_occ` if $v_{\text{emp}} > v_{\text{occ}}$, else **`0`**.

### 3.3 Shodhya Pinda
- **Rashi Gunakara `[Ar..Pi]`:** `[7, 10, 8, 4, 10, 5, 7, 8, 9, 5, 11, 12]`
- **Graha Gunakara (`Su..Sa`):** `Sun: 5, Moon: 5, Mars: 8, Mercury: 5, Jupiter: 10, Venus: 7, Saturn: 5`
- $\text{RashiPinda} = \sum_{s=0}^{11} r[s] G_R[s]$, $\text{GrahaPinda} = \sum_{p \in \{\odot..\♄\}} r[S_p] G_P[p]$, $\text{ShodhyaPinda} = \text{RashiPinda} + \text{GrahaPinda}$.

---

## 4. Kakshya Analysis (`3°45'` Eighth-Slices) & Transit Integration

Each $30^\circ$ sign splits into **8 exact `3°45'` Kakshyas** (`9_355_500_000` ticks) in descending orbital period order:
`0: Saturn [0°00'–3°45')` • `1: Jupiter [3°45'–7°30')` • `2: Mars [7°30'–11°15')` • `3: Sun [11°15'–15°00')` • `4: Venus [15°00'–18°45')` • `5: Mercury [18°45'–22°30')` • `6: Moon [22°30'–26°15')` • `7: Lagna [26°15'–30°00')`.

Stored as a compact 12-byte Prastarashtakavarga (`PAV`) contributor bitmask `pav_mask: [u8; 12]` per planet. Evaluating whether a transiting planet occupies a benefic Kakshya at sign $s$ and Kakshya $k$ is a single `(pav_mask[s] >> k) & 1 == 1` check, executing the full 7-BAV + SAV + Shodhana + Kakshya pass in **`< 1 μs`**.

---

## 5. Golden Verification Matrices (`TV1` & `TV2`, Exact Sum = **337**)

- **TV1 BAV/SAV Rows `[Ar..Pi]` (`Sum`):**
  - `Sun`: `[6,4,2,5,3,5,4,5,5,3,3,3]` (**48**) | Post-Trikona `[3,1,0,2,0,2,2,2,2,0,1,0]` | Post-Ekadhipatya `[3,0,0,2,0,2,2,2,2,0,1,0]` | `RashiPinda = 98`, `GrahaPinda = 83` → **`ShodhyaPinda(Sun) = 181`**.
  - `Moon`: `[5,6,6,3,5,4,1,3,4,5,5,2]` (**49**) | `Mars`: `[7,4,1,4,3,5,2,2,3,4,1,3]` (**39**) | `Mercury`: `[5,5,2,6,4,4,6,5,5,4,5,3]` (**54**) | `Jupiter`: `[4,5,4,6,6,3,4,5,5,4,5,5]` (**56**) | `Venus`: `[4,5,4,3,4,6,5,4,3,3,5,6]` (**52**) | `Saturn`: `[3,4,5,3,4,5,2,3,4,1,2,3]` (**39**).
  - `SAV`: `[34,33,24,30,29,32,24,27,29,24,26,25]` (**337**).
- **TV2 BAV/SAV Rows `[Ar..Pi]` (`Sum`):**
  - `Sun`: `[4,4,5,6,4,4,5,4,1,4,4,3]` (**48**) | `Moon`: `[3,5,2,5,5,3,4,3,4,4,6,5]` (**49**) | `Mars`: `[4,1,4,4,4,2,5,2,3,3,4,3]` (**39**) | `Mercury`: `[3,2,6,5,6,5,4,5,4,4,6,4]` (**54**) | `Jupiter`: `[5,2,3,6,6,4,5,5,4,6,5,5]` (**56**) | `Venus`: `[2,6,6,4,7,5,1,4,6,3,4,4]` (**52**) | `Saturn`: `[3,4,4,4,3,3,4,3,3,2,2,4]` (**39**).
  - `SAV`: `[24,24,30,34,35,26,28,26,25,26,31,28]` (**337**).
