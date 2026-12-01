/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# Spherical coordinates and coordinate conversions

Rust: `frames.rs::cart_to_sph_rad`, `frames.rs::sph_to_cart_deg`, and the coordinate conversions
inside `houses.rs::swe_azalt` / `swe_azalt_rev` (ecliptic ↔ equatorial ↔ horizontal).

`atan2` is modelled as the argument of `x + iy` (`Complex.arg`, values in `(−π, π]`), which is
the real-number semantics of IEEE `atan2` (signed zeros aside).  Results that the Rust code
normalises afterwards with `rem_euclid(TAU)` are stated through `cos`/`sin` of the angle, which
`rem_euclid` does not change.

Results:

* `atan2_polar`: `ρ cos(atan2 y x) = x`, `ρ sin(atan2 y x) = y` with `ρ = √(x² + y²)`, for every
  `(x, y)` including the origin;
* `cart_sph_cart`: `cart_to_sph_rad` followed by the spherical → Cartesian map recovers the vector;
* `ecl_equ_round_trip`: the `SE_ECL2HOR` ecliptic → equatorial conversion of `swe_azalt`, followed
  by the inverse conversion of `swe_azalt_rev`, recovers latitude and longitude;
* `azalt_round_trip`: `swe_azalt_rev ∘ swe_azalt = id` on (hour angle, declination).
-/

open Real

namespace ParabolaFormal.Spherical

/-- `f64::atan2(y, x)`. -/
noncomputable def atan2 (y x : ℝ) : ℝ := Complex.arg ⟨x, y⟩

theorem norm_mk (x y : ℝ) : ‖(⟨x, y⟩ : ℂ)‖ = √(x ^ 2 + y ^ 2) := by
  rw [Complex.norm_def, Complex.normSq_mk]; ring_nf

/-- Polar decomposition: holds for every `(x, y)`, the origin included (`atan2 0 0 = 0`). -/
theorem atan2_polar (x y : ℝ) :
    √(x ^ 2 + y ^ 2) * cos (atan2 y x) = x ∧ √(x ^ 2 + y ^ 2) * sin (atan2 y x) = y := by
  by_cases h : (⟨x, y⟩ : ℂ) = 0
  · have hx : x = 0 := congrArg Complex.re h
    have hy : y = 0 := congrArg Complex.im h
    subst hx hy
    simp [atan2]
  · have hn : ‖(⟨x, y⟩ : ℂ)‖ ≠ 0 := norm_ne_zero_iff.mpr h
    rw [← norm_mk]
    refine ⟨?_, ?_⟩
    · rw [atan2, Complex.cos_arg h]; field_simp
    · rw [atan2, Complex.sin_arg]; field_simp

theorem sqrt_pos_of_ne {x y : ℝ} (h : x ≠ 0 ∨ y ≠ 0) : 0 < √(x ^ 2 + y ^ 2) := by
  apply Real.sqrt_pos.mpr
  rcases h with h | h
  · have := pow_pos (abs_pos.mpr h) 2; rw [sq_abs] at this; nlinarith [sq_nonneg y]
  · have := pow_pos (abs_pos.mpr h) 2; rw [sq_abs] at this; nlinarith [sq_nonneg x]

theorem cos_atan2 {x y : ℝ} (h : x ≠ 0 ∨ y ≠ 0) : cos (atan2 y x) = x / √(x ^ 2 + y ^ 2) := by
  have hp := sqrt_pos_of_ne h
  rw [eq_div_iff hp.ne', mul_comm]; exact (atan2_polar x y).1

theorem sin_atan2 {x y : ℝ} (h : x ≠ 0 ∨ y ≠ 0) : sin (atan2 y x) = y / √(x ^ 2 + y ^ 2) := by
  have hp := sqrt_pos_of_ne h
  rw [eq_div_iff hp.ne', mul_comm]; exact (atan2_polar x y).2

/-- `atan2` only sees the direction of `(x, y)`. -/
theorem atan2_smul {x y k : ℝ} (hk : 0 < k) : atan2 (k * y) (k * x) = atan2 y x := by
  unfold atan2
  have : (⟨k * x, k * y⟩ : ℂ) = (k : ℂ) * ⟨x, y⟩ := by apply Complex.ext <;> simp
  rw [this, Complex.arg_real_mul _ hk]

/-- `atan2(sin a, cos a)` is `a` up to a multiple of `2π`. -/
theorem cos_sin_atan2_sin_cos (a : ℝ) :
    cos (atan2 (sin a) (cos a)) = cos a ∧ sin (atan2 (sin a) (cos a)) = sin a := by
  have h1 : √(cos a ^ 2 + sin a ^ 2) = 1 := by rw [cos_sq_add_sin_sq, Real.sqrt_one]
  have := atan2_polar (cos a) (sin a)
  rw [h1, one_mul, one_mul] at this
  exact this

/-- `rem_euclid(TAU)` does not change cosine and sine. -/
theorem cos_sin_remEuclid (a : ℝ) :
    cos (a - 2 * π * ⌊a / (2 * π)⌋) = cos a ∧ sin (a - 2 * π * ⌊a / (2 * π)⌋) = sin a := by
  have e : a - 2 * π * ⌊a / (2 * π)⌋ = a - (⌊a / (2 * π)⌋ : ℤ) * (2 * π) := by ring
  rw [e]
  exact ⟨Real.cos_sub_int_mul_two_pi a _, Real.sin_sub_int_mul_two_pi a _⟩

/-! ## Cartesian ↔ spherical (`cart_to_sph_rad`) -/

/-- `cart_to_sph_rad`: `(atan2(y, x), atan2(z, √(x²+y²)), √(x²+y²+z²))`. -/
noncomputable def cartToSph (x y z : ℝ) : ℝ × ℝ × ℝ :=
  (atan2 y x, atan2 z √(x ^ 2 + y ^ 2), √(x ^ 2 + y ^ 2 + z ^ 2))

/-- Converting to `(lon, lat, r)` and back recovers the Cartesian vector exactly, for every
vector (the poles and the origin included). -/
theorem cart_sph_cart (x y z : ℝ) :
    let s := cartToSph x y z
    s.2.2 * cos s.2.1 * cos s.1 = x ∧ s.2.2 * cos s.2.1 * sin s.1 = y ∧ s.2.2 * sin s.2.1 = z := by
  intro s
  simp only [s, cartToSph]
  set ρ := √(x ^ 2 + y ^ 2) with hρ
  have hr : √(x ^ 2 + y ^ 2 + z ^ 2) = √(ρ ^ 2 + z ^ 2) := by
    rw [hρ, Real.sq_sqrt (by positivity)]
  obtain ⟨h1, h2⟩ := atan2_polar ρ z
  obtain ⟨h3, h4⟩ := atan2_polar x y
  rw [hr]
  refine ⟨?_, ?_, h2⟩
  · rw [h1, hρ]; exact h3
  · rw [h1, hρ]; exact h4

/-! ## Ecliptic ↔ equatorial (`swe_azalt`, `SE_ECL2HOR`; `swe_azalt_rev`) -/

/-- Ecliptic `(λ, β)` → equatorial unit vector, as written in `swe_azalt`:
`(cβ cλ, cβ sλ cε − sβ sε, cβ sλ sε + sβ cε)`. -/
noncomputable def eclToEquVec (ε l b : ℝ) : ℝ × ℝ × ℝ :=
  (cos b * cos l, cos b * sin l * cos ε - sin b * sin ε, cos b * sin l * sin ε + sin b * cos ε)

/-- `(ra, dec) = (atan2(y, x), asin(z))` of `swe_azalt`. -/
noncomputable def eclToEqu (ε l b : ℝ) : ℝ × ℝ :=
  let v := eclToEquVec ε l b
  (atan2 v.2.1 v.1, arcsin v.2.2)

/-- Equatorial → ecliptic as written in `swe_azalt_rev`:
`λ = atan2(cδ sα cε + sδ sε, cδ cα)`, `β = asin(sδ cε − cδ sα sε)`. -/
noncomputable def equToEcl (ε ra dec : ℝ) : ℝ × ℝ :=
  (atan2 (cos dec * sin ra * cos ε + sin dec * sin ε) (cos dec * cos ra),
    arcsin (sin dec * cos ε - cos dec * sin ra * sin ε))

theorem eclToEquVec_unit (ε l b : ℝ) :
    (eclToEquVec ε l b).1 ^ 2 + (eclToEquVec ε l b).2.1 ^ 2 + (eclToEquVec ε l b).2.2 ^ 2 = 1 := by
  simp only [eclToEquVec]
  linear_combination (cos b) ^ 2 * sin_sq_add_cos_sq l
    + ((cos b) ^ 2 * (sin l) ^ 2 + (sin b) ^ 2) * sin_sq_add_cos_sq ε
    + sin_sq_add_cos_sq b

/-- Unit-sphere lemma: for a unit vector `(x, y, z)`, `asin z` and `atan2 y x` are its
latitude/longitude: `cos(asin z) cos(atan2 y x) = x` etc. -/
theorem unit_lat_lon {x y z : ℝ} (h : x ^ 2 + y ^ 2 + z ^ 2 = 1) :
    cos (arcsin z) * cos (atan2 y x) = x ∧ cos (arcsin z) * sin (atan2 y x) = y ∧
      sin (arcsin z) = z := by
  have hz1 : -1 ≤ z := by nlinarith [sq_nonneg x, sq_nonneg y]
  have hz2 : z ≤ 1 := by nlinarith [sq_nonneg x, sq_nonneg y]
  have hc : cos (arcsin z) = √(x ^ 2 + y ^ 2) := by
    rw [Real.cos_arcsin]; congr 1; linarith
  rw [hc]
  exact ⟨(atan2_polar x y).1, (atan2_polar x y).2, Real.sin_arcsin hz1 hz2⟩

/-- Ecliptic → equatorial → ecliptic recovers the latitude exactly and the longitude up to a
multiple of `2π` (for `|β| < 90°`). -/
theorem ecl_equ_round_trip (ε l b : ℝ) (hb1 : -(π / 2) ≤ b) (hb2 : b ≤ π / 2) (hcb : 0 < cos b) :
    let e := eclToEqu ε l b
    let r := equToEcl ε e.1 e.2
    r.2 = b ∧ cos r.1 = cos l ∧ sin r.1 = sin l := by
  intro e r
  obtain ⟨hx, hy, hz⟩ := unit_lat_lon (eclToEquVec_unit ε l b)
  simp only [r, e, eclToEqu, equToEcl]
  set v := eclToEquVec ε l b with hv
  have hscε := sin_sq_add_cos_sq ε
  -- the inverse rotation applied to the recovered components
  have hY : cos (arcsin v.2.2) * sin (atan2 v.2.1 v.1) * cos ε + sin (arcsin v.2.2) * sin ε
      = cos b * sin l := by
    rw [hy, hz, hv]; simp only [eclToEquVec]
    linear_combination (cos b * sin l) * hscε
  have hX : cos (arcsin v.2.2) * cos (atan2 v.2.1 v.1) = cos b * cos l := by
    rw [hx, hv]; simp only [eclToEquVec]
  have hZ : sin (arcsin v.2.2) * cos ε - cos (arcsin v.2.2) * sin (atan2 v.2.1 v.1) * sin ε
      = sin b := by
    rw [hy, hz, hv]; simp only [eclToEquVec]
    linear_combination (sin b) * hscε
  rw [hY, hX, hZ, atan2_smul hcb, Real.arcsin_sin hb1 hb2]
  exact ⟨rfl, (cos_sin_atan2_sin_cos l).1, (cos_sin_atan2_sin_cos l).2⟩

/-! ## Equatorial ↔ horizontal (`swe_azalt`, `swe_azalt_rev`) -/

/-- `swe_azalt` (true altitude): from hour angle `H = ARMC − α`, declination `δ`, latitude `φ`:
`alt = asin(sφ sδ + cφ cδ cH)`, `az = atan2(cδ sH, cδ cH sφ − sδ cφ)` (from the south). -/
noncomputable def azalt (φ H δ : ℝ) : ℝ × ℝ :=
  (atan2 (cos δ * sin H) (cos δ * cos H * sin φ - sin δ * cos φ),
    arcsin (sin φ * sin δ + cos φ * cos δ * cos H))

/-- `swe_azalt_rev`: `δ = asin(sφ s_alt − cφ c_alt c_az)`,
`H = atan2(c_alt s_az, sφ c_alt c_az + cφ s_alt)`. -/
noncomputable def azaltRev (φ az alt : ℝ) : ℝ × ℝ :=
  (atan2 (cos alt * sin az) (sin φ * cos alt * cos az + cos φ * sin alt),
    arcsin (sin φ * sin alt - cos φ * cos alt * cos az))

/-- `swe_azalt_rev ∘ swe_azalt` recovers the declination exactly and the hour angle up to a
multiple of `2π`, for every latitude (the poles included) and every object off the celestial
poles. -/
theorem azalt_round_trip (φ H δ : ℝ) (hd1 : -(π / 2) ≤ δ) (hd2 : δ ≤ π / 2) (hcd : 0 < cos δ) :
    let a := azalt φ H δ
    let r := azaltRev φ a.1 a.2
    r.2 = δ ∧ cos r.1 = cos H ∧ sin r.1 = sin H := by
  intro a r
  -- the horizontal unit vector
  have hunit : (cos δ * cos H * sin φ - sin δ * cos φ) ^ 2 + (cos δ * sin H) ^ 2
      + (sin φ * sin δ + cos φ * cos δ * cos H) ^ 2 = 1 := by
    linear_combination ((cos δ) ^ 2 * (cos H) ^ 2 + (sin δ) ^ 2) * sin_sq_add_cos_sq φ
      + (cos δ) ^ 2 * sin_sq_add_cos_sq H + sin_sq_add_cos_sq δ
  obtain ⟨hx, hy, hz⟩ := unit_lat_lon hunit
  simp only [r, a, azalt, azaltRev]
  have hD : sin φ * sin (arcsin (sin φ * sin δ + cos φ * cos δ * cos H))
      - (cos φ * cos (arcsin (sin φ * sin δ + cos φ * cos δ * cos H)))
        * cos (atan2 (cos δ * sin H) (cos δ * cos H * sin φ - sin δ * cos φ)) = sin δ := by
    linear_combination (sin φ) * hz - (cos φ) * hx + (sin δ) * sin_sq_add_cos_sq φ
  have hE : (sin φ * cos (arcsin (sin φ * sin δ + cos φ * cos δ * cos H)))
        * cos (atan2 (cos δ * sin H) (cos δ * cos H * sin φ - sin δ * cos φ))
      + cos φ * sin (arcsin (sin φ * sin δ + cos φ * cos δ * cos H)) = cos δ * cos H := by
    linear_combination (sin φ) * hx + (cos φ) * hz + (cos δ * cos H) * sin_sq_add_cos_sq φ
  refine ⟨?_, ?_, ?_⟩
  · rw [hD]
    exact Real.arcsin_sin hd1 hd2
  · rw [hy, hE, atan2_smul (x := cos H) (y := sin H) hcd]
    exact (cos_sin_atan2_sin_cos H).1
  · rw [hy, hE, atan2_smul (x := cos H) (y := sin H) hcd]
    exact (cos_sin_atan2_sin_cos H).2

end ParabolaFormal.Spherical
