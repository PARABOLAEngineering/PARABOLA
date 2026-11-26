# PARABOLA — Jaimini Sutras Independent Subsystem Specification (Phase 0)

**Authority:** Agent B (Jaimini Specialist)  
**Primary Texts:** *Jaimini Upadeśa Sūtras (JUS)* Ch. 1–2; *BPHS* Ch. 29–33, 46; K.N. Rao (*Predicting Through Jaimini's Chara Dasha*); Sanjay Rath & P.V.R. Narasimha Rao (*Narayana Dasa*, *Vedic Astrology*).  
**Architecture Separation:** Implemented strictly in an isolated `src/jaimini/` module reusing only sidereal 9-Navagraha longitudes (`laminar_one::sidereal`) and `dasha::DashaYearBasis`. **NEVER** calls `analysis::traditional_dignity()`, **NEVER** uses Parashari Graha Drishti, **NEVER** uses Placidus/Sripati cusps (strict Whole-Sign Rashis), and **NEVER** routes Jaimini Rashi Dashas through Nakshatra birth-balance clipping.

---

## 1. Mandatory Anti-Conflation Rules (Jaimini vs. Parashari)

1. **Whole-Sign Houses Only:** `(sign - lagna_sign).rem_euclid(12) + 1`.
2. **9 Navagrahas Only (`True`/`Mean` node selectable):** Strictly ignore Uranus, Neptune, Pluto, Chiron, and asteroids from `DEFAULT_BODY_IDS`.
3. **Isolated Jaimini Dignities:** Uses dedicated Vedic own/Moolatrikona/exaltation/debilitation tables (Mercury exalted in Virgo; configurable Rahu/Ketu exaltation: Parashari default `Tau/Sco` vs Rath `Gem/Sag`).
4. **Rahu Inversion Scoping:** `30.0 - (rahu_lon % 30.0)` applies **ONLY** in Chara Karaka ranking and Rath/Narasimha degree strength ties — **NEVER** invert Rahu for D1 sign, D9 `Karakamsa`/`Svamsa`, Arudha Padas, or Dashas!
5. **Arudha Exception Variable Guard:** Check **`raw_offset = (2*d) % 12 ∈ {0, 6}`**, NOT `d ∈ {0, 6}` (see §3).

---

## 2. Chara Karakas (7 vs. 8) & Shared Strength Cascades

- **Effective Degree:** Planets `Sun..Saturn` = `lon % 30.0`; Rahu = `30.0 - (lon % 30.0)` (`0.0` wraps to `30.0`); Ketu excluded. Sort descending (`AK -> AmK -> BK -> MK -> [PiK] -> PK -> GK -> DK`).
- **Three Lineage Profiles (`CharaKarakaConfig`):**
  1. **`KnRaoSevenFixed`:** Strictly 7 planets (`Sun..Saturn`); breaks ties by continuous sub-arcsecond longitude, then Naisargika order.
  2. **`SanjayRathEightFixed` (`BPHS 32`):** Always 8 (`Sun..Saturn + Rahu`). Ties within `TieGranularity` (`SameIntegerDegree` | `SameArcMinute` | `SameArcSecond`) coalesce into the shared upper slot, leaving the vacated slot filled in metadata by **Jaimini Sthira Karakas** (*JUS 1.1.19–22*: `PiK` stronger of Sun/Venus, `MK` stronger of Moon/Mars, `BK` Mars, `GK` Mercury, `PK` Jupiter, `DK` Venus, Longevity Saturn).
  3. **`NarasimhaRaoDynamic` (JHora / literal *JUS 1.1.10*):** Starts with 7 planets; **dynamically promotes Rahu** only when a tie coalesces two of the 7!
- **Shared *Swami Bala* (Dual-Lordship Scorpio `Ma/Ke`, Aquarius `Sa/Ra`):** If both co-lords in own sign → `Own (12y)`; if exactly one in own sign → pick the **outside** lord; else compare: (1) more co-occupants, (2) *Rath/NR only:* `{Jup, Mer, Dispositor}` Rashi Drishti count, (3) dignity tier, (4) Dual > Fixed > Movable, (5) odd/even lord placement, (6) effective degree (raw in K.N. Rao, node-inverted in Rath/NR). Optional `SingleLordClassicalOnly` forces Mars/Saturn.
- **Shared *Rashi Bala* (Sign `A` vs `B`):** (1) occupancy count, (2) `{Jup, Mer, active_lord}` Rashi Drishti/occupancy, (3) exalted/higher dignity occupant/lord, (4) Dual > Fixed > Movable, (5) opposite sign parity to lord, (6) lord's effective degree, (7) longer Dasha span.

---

## 3. Arudha Padas (`AL`, `UL`, `A2–A12`)

For house $h \in 1..12$ (`house_sign = (lagna_sign + h - 1) % 12`) with `lord_sign` from Swami Bala:
`d = (lord_sign - house_sign).rem_euclid(12)`, `raw_arudha = (lord_sign + d) % 12`, **`raw_offset = (2 * d) % 12`**.
- **`ParasaraRathStandard` (*JUS 1.1.30–31 / BPHS 29*):** If `raw_offset == 0 || raw_offset == 6`, shift 10th from raw: **`final_arudha = (raw_arudha + 9) % 12`** (`d ∈ {0,6}` land on 1st [`raw_offset=0`] → shift `+9` to 10th; `d ∈ {3,9}` land on 7th [`raw_offset=6`] → shift `+9` to 4th!).
- **`LiteralNoException`:** Returns `raw_arudha` directly.

---

## 4. Rashi Drishti (Symmetric O(1) Bitmask) & Argala

- **Rashi Drishti (*JUS 1.1.2–4*):** Movable signs aspect all Fixed except adjacent; Fixed aspect all Movable except adjacent; Dual aspect the other 3 Duals. Every sign aspects **3 signs** symmetrically (Movable/Fixed do **not** aspect 7th!). Stored as `const RASHI_DRISHTI_MASK: [u16; 12]`. Contrast explicitly with asymmetric Parashari Graha Drishti.
- **Argala & Virodhargala (*JUS 1.1.5–9*):**
  - Primary pairs: `2nd ↔ 12th`, `4th ↔ 10th`, `11th ↔ 3rd`. Secondary: `5th ↔ 9th`. Unobstructed 3rd-house **malefic** Argala (`min_count = 3` strict *JUS 1.1.8* vs `1` Rath/JHora).
  - **Ketu Reversal (`dir = -1`):** Counting reverses from Ketu (toggled `KetuAsReferenceOnly` vs `AnySignOccupiedByKetu`).
  - **Net Resolution:** Active (`n_a > 0`) wins if `n_a > n_v`; obstructed if `n_a < n_v`; equal tie `n_a == n_v` either cancels (`CountOnly`) or breaks by *Rashi Bala* (`StrengthTieBreak`). Uses **natural** benefics/malefics (never Parashari functional lordships).

---

## 5. Jaimini Rashi Dasha Systems & Karakamsa / Svamsa

Algebraic `is_odd_footed(S)` (`Ar,Ta,Ge,Li,Sc,Sg` = true; `Cn,Le,Vi,Cp,Aq,Pi` = false) unifies ALL progression & counting checks (`is_odd_footed((S+8)%12)` yields `{Ar,Le,Vi,Li,Aq,Pi}` = Forward!).

1. **Chara Dasha:** Starts from Natal Lagna; progression `dir = +1` if 9th from Lagna is odd-footed else `-1`. For sign `R`, count forward if `is_odd_footed(R)` else backward (`own = 12y`). `KnRao` keeps `1..12` exact; `ParasaraNarasimha` adds `+1` exalted (capped `12` in own), `-1` debilitated (`0y` allowed in Cycle 1; Cycle 2 = `12 - y`). 12 equal Antardashas (`md_years` months).
2. **Narayana Dasha:** Stronger of `{1st, 7th}`; direction by 9th from seed; **Saturn** in seed overrides to regular consecutive `+1` (no jumps); **Ketu** reverses `dir`. Jumps by seed modality: Movable `+1`, Fixed `+5`, Dual `[0,4,8,9,1,5,6,10,2,3,7,11]`. Same Cycle 1/2 durations; Antardasha starts from sign occupied by lord of stronger of `{md_sign, 7th_from_md}`, stepping consecutively by `md_sign` footedness.
3. **Sthira Dasha (96 yr):** Fixed years (Movable `7y`, Fixed `8y`, Dual `9y`). Seed = Brahma planet's sign (eligible lords of `6/8/12` from stronger `{1,7}`, excluding `Sa/Ra/Ke`, filtered by `1..6` visible half + odd sign with clean fallback cascade) or optional `{1,7}`/Lagna seed.
4. **Shoola & Niryana Shoola (108 yr):** Fixed `9y` per sign. **Shoola** starts from stronger `{1st, 7th}` (zodiacal `+1`); **Niryana Shoola** starts from stronger `{2nd, 8th}` (odd/even parity direction).
5. **Karakamsa vs. Svamsa:** Compute AK's raw D9 sign (`ak_d9 = navamsa_sign(ak.raw_lon)`). **Karakamsa** projects `ak_d9` onto the **D1** Rashi chart; **Svamsa** reads the **D9** chart itself with `ak_d9` as Lagna (including *Ishta Devata* 12th from Svamsa).

---

## 6. Golden Verification Fixture (`PARABOLA-JAIMINI-REF-01`)

- **Inputs (Aq `10` Lagna `312.5°`):** `Su 26.5° Ar (0)`, `Mo 38.25° Ta (1)`, `Ma 22.0° Ar (0)`, `Me 168.75° Vi (5)`, `Ju 104.0° Cn (3)`, `Ve 354.5° Pi (11)`, `Sa 275.5° Cp (9)`, `Ra 152.2° Vi (5)`, `Ke 332.2° Pi (11)`.
- **Karakas:** `7-karaka` (`AK=Sun 26.5°`, `Karakamsa=Scorpio 7`); `8-karaka` (`AK=Rahu 27.8° inv`, `Karakamsa=Capricorn 9` via raw `152.2°`!).
- **Dual-Lordship (`Aq 10`) & Arudhas:** Rahu (`Vi 5`, 1 co-occ Me) beats Saturn (`Cp 9`, 0 co-occ) → `AL = Aries (0)` (`SingleLord = Sagittarius 8`); `UL` (`raw_offset = 0` on Cp) → `Libra (6)` standard / `Capricorn (9)` literal; `A7 = Sagittarius (8)`; `A5` (`raw_offset = 6` on Ge) → `Virgo (5)` standard / `Sagittarius (8)` literal.
- **Argala from Ketu (`Pi 11`, reverse):** `11th rev (Ta, Moon=1)` vs `3rd rev (Cp, Saturn=1)` → Exact tie: `Obstructed` (`CountOnly`), **`SurvivesByStrength`** (`Exalted Moon > Own Saturn` in `StrengthTieBreak`).
- **First 3 Chara Dashas (Forward from Aq since 9th Libra is odd-footed):**
  - **1. Aq (`10`, Rev):** `KnRaoDual = 5y` (Rahu Vi), `KnRaoSingle = 1y` (Sat Cp), `ParasaraNR = 5y`. ADs: 5m each `Pi..Aq`.
  - **2. Pi (`11`, Rev, Exalted Jup in Cn):** `KnRao = 8y`, `ParasaraNR = 9y` (`+1`).
  - **3. Ar (`0`, Fwd, Own Mars in Ar):** `12y` across all schools.
