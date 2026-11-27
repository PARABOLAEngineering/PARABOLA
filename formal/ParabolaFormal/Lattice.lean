/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/


/-!
# The exact integer circle lattice (`geom.rs`)

Rust: `core_rust_rewrite/LaminarOne/src/geom.rs` — `CIRCLE_TICKS`, the `TICKS_PER_*` constants,
`CircleTicks::partition_exact`, `CircleTicks::boundary_proximity`, `AngleDeg::sign_index`,
`AngleDeg::dms`, `AngleDeg::nakshatra_pada` and the exact-division path of `varga_longitude`.

Every definition below is a transcription of the Rust `u64` / `u128` integer arithmetic.  Lean's
`Nat` is unbounded, so for each operation we also prove that its intermediate values stay below
`2^64` (`2^128` for the `u128` product), i.e. the Rust code never wraps and computes exactly the
values modelled here.  All statements quantify over *every* tick value, not over samples.
-/

namespace ParabolaFormal.Lattice

/-! ## Constants -/

/-- `CIRCLE_TICKS`: ticks in a full circle. -/
def CIRCLE_TICKS : Nat := 898128000000
def TICKS_PER_SIGN : Nat := 74844000000
def TICKS_PER_DEGREE : Nat := 2494800000
def TICKS_PER_ARCMIN : Nat := 41580000
def TICKS_PER_ARCSEC : Nat := 693000
def TICKS_PER_NAKSHATRA : Nat := 33264000000
def TICKS_PER_PADA : Nat := 8316000000
def TICKS_PER_TITHI : Nat := 29937600000
def TICKS_PER_KARANA : Nat := 14968800000
def TICKS_PER_KAKSHYA : Nat := 9355500000
def TICKS_PER_D150 : Nat := 498960000

/-- The modulus is `2^10 · 3^6 · 5^6 · 7 · 11`, as stated in the Rust doc comment. -/
theorem circle_ticks_factorization : CIRCLE_TICKS = 2 ^ 10 * 3 ^ 6 * 5 ^ 6 * 7 * 11 := by
  decide

/-- The literal values above are exactly the Rust constant expressions
(`CIRCLE_TICKS / 12`, `CIRCLE_TICKS / 360`, …), and every one of those divisions is exact, so no
constant is silently truncated. -/
theorem constants_are_exact_quotients :
    TICKS_PER_SIGN * 12 = CIRCLE_TICKS ∧
    TICKS_PER_DEGREE * 360 = CIRCLE_TICKS ∧
    TICKS_PER_ARCMIN * 60 = TICKS_PER_DEGREE ∧
    TICKS_PER_ARCSEC * 60 = TICKS_PER_ARCMIN ∧
    TICKS_PER_NAKSHATRA * 27 = CIRCLE_TICKS ∧
    TICKS_PER_PADA * 108 = CIRCLE_TICKS ∧
    TICKS_PER_TITHI * 30 = CIRCLE_TICKS ∧
    TICKS_PER_KARANA * 60 = CIRCLE_TICKS ∧
    TICKS_PER_KAKSHYA * 8 = TICKS_PER_SIGN ∧
    TICKS_PER_D150 * 150 = TICKS_PER_SIGN := by
  decide

/-- A milliarcsecond is a whole number of ticks (693), so every mas boundary is exact. -/
theorem milliarcsecond_exact : CIRCLE_TICKS % 1296000000 = 0 ∧ CIRCLE_TICKS / 1296000000 = 693 := by
  decide

/-- Every divisional chart named in the Rust/doc comments divides one sign exactly
(`D2 … D60`, `D81`, `D108`, `D144`, `D150`), so `varga_longitude` always takes its exact path for
them. -/
theorem supported_divisions_divide_sign :
    ∀ n ∈ [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 16, 20, 24, 27, 30, 40, 45, 60, 81, 108, 144, 150],
      TICKS_PER_SIGN % n = 0 := by
  decide

/-- The full circle fits in 40 bits, so every tick value is far from `u64` overflow. -/
theorem circle_fits_40_bits : CIRCLE_TICKS < 2 ^ 40 := by decide

/-! ## Sign, degrees, minutes, seconds (`AngleDeg::sign_index`, `AngleDeg::dms`) -/

/-- `AngleDeg::sign_index`: `((ticks / TICKS_PER_SIGN) % 12) as u8`. -/
def signIndex (t : Nat) : Nat := (t / TICKS_PER_SIGN) % 12

/-- `AngleDeg::dms`, floor-truncated in integer ticks. -/
def dms (t : Nat) : Nat × Nat × Nat :=
  let inSign := t % TICKS_PER_SIGN
  let deg := inSign / TICKS_PER_DEGREE
  let remMin := inSign % TICKS_PER_DEGREE
  let min := remMin / TICKS_PER_ARCMIN
  let remSec := remMin % TICKS_PER_ARCMIN
  let sec := remSec / TICKS_PER_ARCSEC
  (deg, min, sec)

/-- Degrees, minutes and seconds are always in range (`0..=29`, `0..=59`, `0..=59`), for every
input: the "29°59′59.6″ rounds into 30°00′00″" defect class cannot occur. In particular the
`as u8` casts in the Rust code are lossless. -/
theorem dms_in_range (t : Nat) :
    (dms t).1 < 30 ∧ (dms t).2.1 < 60 ∧ (dms t).2.2 < 60 := by
  simp only [dms, TICKS_PER_SIGN, TICKS_PER_DEGREE, TICKS_PER_ARCMIN, TICKS_PER_ARCSEC]
  omega

/-- The displayed `(d, m, s)` is the in-sign offset floored to a whole arcsecond: the true offset
lies in `[d°m′s″, d°m′(s+1)″)`. -/
theorem dms_is_floor_to_arcsecond (t : Nat) :
    (dms t).1 * TICKS_PER_DEGREE + (dms t).2.1 * TICKS_PER_ARCMIN + (dms t).2.2 * TICKS_PER_ARCSEC
        ≤ t % TICKS_PER_SIGN ∧
      t % TICKS_PER_SIGN <
        (dms t).1 * TICKS_PER_DEGREE + (dms t).2.1 * TICKS_PER_ARCMIN
          + ((dms t).2.2 + 1) * TICKS_PER_ARCSEC := by
  simp only [dms, TICKS_PER_SIGN, TICKS_PER_DEGREE, TICKS_PER_ARCMIN, TICKS_PER_ARCSEC]
  omega

/-- The sign index and the in-sign offset recompose the tick value exactly, so the sign shown and
the degrees shown always describe the same point (no sign/DMS disagreement at boundaries). -/
theorem sign_and_offset_recompose (t : Nat) (ht : t < CIRCLE_TICKS) :
    signIndex t < 12 ∧ signIndex t * TICKS_PER_SIGN + t % TICKS_PER_SIGN = t := by
  simp only [signIndex, CIRCLE_TICKS, TICKS_PER_SIGN] at *
  omega

/-! ## Nakshatra and pada (`AngleDeg::nakshatra_pada`) -/

/-- Raw nakshatra index `ticks / TICKS_PER_NAKSHATRA` and raw pada `rem / TICKS_PER_PADA + 1`,
before the Rust `.min(26)` / `.clamp(1, 4)` guards. -/
def nakshatraRaw (t : Nat) : Nat × Nat :=
  (t / TICKS_PER_NAKSHATRA, (t % TICKS_PER_NAKSHATRA) / TICKS_PER_PADA + 1)

/-- For every point of the circle the raw values are already in range, so the Rust guards
`.min(26)` and `.clamp(1, 4)` never change the result: the nakshatra/pada partition is exact. -/
theorem nakshatra_guards_inactive (t : Nat) (ht : t < CIRCLE_TICKS) :
    (nakshatraRaw t).1 ≤ 26 ∧ 1 ≤ (nakshatraRaw t).2 ∧ (nakshatraRaw t).2 ≤ 4 := by
  simp only [nakshatraRaw, CIRCLE_TICKS, TICKS_PER_NAKSHATRA, TICKS_PER_PADA] at *
  omega

/-- Each pada is exactly a quarter nakshatra and a ninth of a sign, so pada boundaries coincide
with navamsha (D9) boundaries. -/
theorem pada_is_navamsha : TICKS_PER_PADA * 4 = TICKS_PER_NAKSHATRA ∧
    TICKS_PER_PADA * 9 = TICKS_PER_SIGN := by
  decide

/-! ## Uniform partitions (`CircleTicks::partition_exact`, `boundary_proximity`) -/

/-- `partition_exact`: `(ticks / w, ticks % w)`. -/
def partitionExact (t w : Nat) : Nat × Nat := (t / w, t % w)

/-- `partition_exact` is Euclidean division: the cell index and offset recompose the input, and the
offset is strictly inside the cell. Consequently in `boundary_proximity` the expression
`cell_width.saturating_sub(offset)` never saturates (it is the exact distance to the upper
boundary, which is `> 0`). -/
theorem partitionExact_spec (t w : Nat) (hw : 0 < w) :
    (partitionExact t w).1 * w + (partitionExact t w).2 = t ∧ (partitionExact t w).2 < w ∧
      0 < w - (partitionExact t w).2 := by
  simp only [partitionExact]
  refine ⟨?_, Nat.mod_lt t hw, ?_⟩
  · rw [Nat.mul_comm]; exact Nat.div_add_mod t w
  · have := Nat.mod_lt t hw; omega

/-! ## Divisional charts: exact-division path of `varga_longitude` -/

/-- The quantities computed by the exact-division path of `varga_longitude` for a tick value `t`
and division `n` (Rust names in comments), *before* the `.min` guards:
`cell = TICKS_PER_SIGN / n`, `p = in_sign / cell`, `r = in_sign - p * cell`,
`scaled = r * TICKS_PER_SIGN / cell` (computed in `u128`). -/
structure VargaRaw where
  part : Nat
  rem : Nat
  scaled : Nat

def vargaRaw (t n : Nat) : VargaRaw :=
  let inSign := t % TICKS_PER_SIGN
  let cell := TICKS_PER_SIGN / n
  let p := inSign / cell
  let r := inSign - p * cell
  { part := p, rem := r, scaled := r * TICKS_PER_SIGN / cell }

/-- For every division `n` that divides a sign (all supported ones, see
`supported_divisions_divide_sign`) and every tick value:

* the part index is `< n`, so `.min(n - 1)` is a no-op;
* the rescaled offset is exactly `r · n` (no rounding at all) and `< TICKS_PER_SIGN`, so
  `.min(TICKS_PER_SIGN - 1)` is a no-op;
* the `u128` product `r · TICKS_PER_SIGN` is `< 2^75`, far from overflow.

So the divisional longitude is the exact linear stretch of the offset inside its part. -/
theorem varga_exact_path (t n : Nat) (hn : 0 < n) (hdiv : TICKS_PER_SIGN % n = 0) :
    (vargaRaw t n).part < n ∧
    (vargaRaw t n).scaled = (vargaRaw t n).rem * n ∧
    (vargaRaw t n).scaled < TICKS_PER_SIGN ∧
    (vargaRaw t n).rem * TICKS_PER_SIGN < 2 ^ 75 := by
  obtain ⟨c, hc⟩ := Nat.dvd_of_mod_eq_zero hdiv
  have hS : TICKS_PER_SIGN = 74844000000 := rfl
  have hcpos : 0 < c := by
    refine Nat.pos_of_ne_zero ?_
    rintro rfl
    rw [Nat.mul_zero, hS] at hc
    exact absurd hc (by decide)
  have hcell : TICKS_PER_SIGN / n = c := by rw [hc, Nat.mul_div_cancel_left c hn]
  simp only [vargaRaw, hcell]
  generalize hs : t % TICKS_PER_SIGN = s
  have hs_lt : s < n * c := by
    rw [← hs, ← hc]; exact Nat.mod_lt _ (by rw [hS]; decide)
  have hrem : s - s / c * c = s % c := by
    have := Nat.div_add_mod s c
    rw [Nat.mul_comm] at this
    omega
  rw [hrem]
  have hmod_lt : s % c < c := Nat.mod_lt s hcpos
  have hscaled : s % c * TICKS_PER_SIGN / c = s % c * n := by
    rw [hc, show s % c * (n * c) = c * (s % c * n) by
      rw [Nat.mul_comm n c, ← Nat.mul_assoc, Nat.mul_comm (s % c) c, Nat.mul_assoc],
      Nat.mul_div_cancel_left _ hcpos]
  refine ⟨(Nat.div_lt_iff_lt_mul hcpos).2 hs_lt, hscaled, ?_, ?_⟩
  · rw [hscaled, hc, Nat.mul_comm n c]
    exact Nat.mul_lt_mul_of_pos_right hmod_lt hn
  · have hc_le : c ≤ TICKS_PER_SIGN := by rw [hc]; exact Nat.le_mul_of_pos_left c hn
    have h1 : s % c * TICKS_PER_SIGN < TICKS_PER_SIGN * TICKS_PER_SIGN :=
      Nat.mul_lt_mul_of_pos_right (Nat.lt_of_lt_of_le hmod_lt hc_le) (by rw [hS]; decide)
    exact Nat.lt_of_lt_of_le h1 (by rw [hS]; decide)

/-- The divisional output `(target_sign * TICKS_PER_SIGN + rem) % CIRCLE_TICKS` never wraps for
`target_sign < 12` and `rem < TICKS_PER_SIGN`: the result's sign index is `target_sign` and its
in-sign offset is `rem`. -/
theorem varga_output_sign (s r : Nat) (hs : s < 12) (hr : r < TICKS_PER_SIGN) :
    signIndex ((s * TICKS_PER_SIGN + r) % CIRCLE_TICKS) = s ∧
      ((s * TICKS_PER_SIGN + r) % CIRCLE_TICKS) % TICKS_PER_SIGN = r := by
  simp only [signIndex, CIRCLE_TICKS, TICKS_PER_SIGN] at *
  omega

end ParabolaFormal.Lattice
