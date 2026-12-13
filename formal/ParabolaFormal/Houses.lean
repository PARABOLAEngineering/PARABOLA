/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import ParabolaFormal.Spherical

/-!
# Angles and house circles (`houses.rs`)

All vectors are unit vectors in the equatorial frame of date (x → equinox, z → north celestial
pole), exactly as constructed in `houses.rs`:

| Lean            | Rust (`houses.rs`)                       | meaning                         |
| :-------------- | :--------------------------------------- | :------------------------------ |
| `eclPt ε λ`     | `asc_eq`, `quad_mid`                     | ecliptic point of longitude `λ` |
| `zenith θ φ`    | `z_hor`                                  | zenith (θ = ARMC, φ = latitude) |
| `eastPt θ`      | `e_hor`                                  | east point of the horizon       |
| `northPt θ φ`   | `n_hor`                                  | north point of the horizon      |
| `eclPole ε`     | `n_ecl` in `intersect_great_circle_ecl_d` | ecliptic north pole             |

Results (for every ARMC `θ`, latitude `φ` with `cos φ ≠ 0`, obliquity `ε` with `cos ε > 0`):

* `ascendant_on_horizon`: the `asc_from_tan_phi_d` formula always returns an intersection of the
  ecliptic with the horizon (no exceptional cases);
* `ascendant_rises_east`: outside the polar circles (`|tan φ · tan ε| < 1`) it is the *eastern*
  intersection, i.e. the rising point.  Inside them it can be the western one, which is why the
  Rust code applies the polar-circle flip;
* `mc_on_meridian`, `mc_ra_eq_armc`: `ecl_from_ra_d(ARMC)` is the ecliptic point on the upper
  meridian (its right ascension is the ARMC);
* `ecl_ra_round_trip`: `ecl_from_ra_d ∘ ra_from_ecl_d = id` (mod `2π`) — used by Alcabitius,
  Krusinski, Meridian and Morinus cusps;
* `regiomontanus_on_house_circle`: each Regiomontanus cusp lies on the great circle through the
  north and south points of the horizon and the equator point at `ARMC + h`;
* `intersect_spec`: `intersect_great_circle_ecl_d` returns the ecliptic point on the given great
  circle on the side of the reference vector — used by Campanus, Horizontal, APC and Sunshine;
  `campanus_point_on_prime_vertical` checks the Campanus division points;
* `semi_arc_horizon`, `arccos_neg_eq`: the ascensional-difference formula `asin(tan δ tan φ)` used
  by Placidus, Koch and Gauquelin and the `acos(−tan φ tan δ)` form used by APC / Sunshine give the
  same semi-diurnal arc, at whose end the body is exactly on the horizon;
* `dip_identity`: the well-conditioned `atan2(√(h(2R+h)), R)` of `dip_of_horizon_deg` equals the
  geometric dip `acos(R/(R+h))`.
-/

open Real Matrix
open ParabolaFormal.Spherical

namespace ParabolaFormal.Houses

noncomputable def eclPt (ε l : ℝ) : Fin 3 → ℝ := ![cos l, sin l * cos ε, sin l * sin ε]
noncomputable def zenith (θ φ : ℝ) : Fin 3 → ℝ := ![cos φ * cos θ, cos φ * sin θ, sin φ]
noncomputable def eastPt (θ : ℝ) : Fin 3 → ℝ := ![-sin θ, cos θ, 0]
noncomputable def northPt (θ φ : ℝ) : Fin 3 → ℝ := ![-sin φ * cos θ, -sin φ * sin θ, cos φ]
noncomputable def eqPt (a : ℝ) : Fin 3 → ℝ := ![cos a, sin a, 0]
noncomputable def eclPole (ε : ℝ) : Fin 3 → ℝ := ![0, -sin ε, cos ε]

/-- `asc_from_tan_phi_d` (and `asc_raw_d` with `tan φ`). -/
noncomputable def ascendant (θ φ ε : ℝ) : ℝ :=
  atan2 (cos θ) (-(sin θ * cos ε + tan φ * sin ε))

/-- `ecl_from_ra_d`: the ecliptic longitude with right ascension `α`; the MC is `eclFromRA θ ε`. -/
noncomputable def eclFromRA (α ε : ℝ) : ℝ := atan2 (sin α) (cos α * cos ε)

/-- `ra_from_ecl_d`. -/
noncomputable def raFromEcl (l ε : ℝ) : ℝ := atan2 (sin l * cos ε) (cos l)

/-- `dec_from_ecl_d`. -/
noncomputable def decFromEcl (l ε : ℝ) : ℝ := arcsin (sin l * sin ε)

/-- `solve_regiomontanus`, cusp at equator offset `h` from the ARMC. -/
noncomputable def regioCusp (θ φ ε h : ℝ) : ℝ :=
  atan2 (sin (θ + h)) (cos (θ + h) * cos ε - sin h * tan φ * sin ε)

/-- `intersect_great_circle_ecl_d`. -/
noncomputable def intersectEcl (n ref : Fin 3 → ℝ) (ε : ℝ) : ℝ :=
  let v0 := crossProduct n (eclPole ε)
  let v := if v0 ⬝ᵥ ref < 0 then -v0 else v0
  atan2 (v 1 * cos ε + v 2 * sin ε) (v 0)

theorem eclPt_dot (ε l : ℝ) (w : Fin 3 → ℝ) :
    eclPt ε l ⬝ᵥ w = cos l * w 0 + sin l * cos ε * w 1 + sin l * sin ε * w 2 := by
  simp [eclPt, dotProduct, Fin.sum_univ_three]

theorem eclPt_east (ε l θ : ℝ) :
    eclPt ε l ⬝ᵥ eastPt θ = -cos l * sin θ + sin l * cos ε * cos θ := by
  rw [eclPt_dot]; simp [eastPt]

/-- The polar form of `atan2` without a degenerate case: `X sin(atan2 Y X) = Y cos(atan2 Y X)`. -/
theorem atan2_cross (X Y : ℝ) : X * sin (atan2 Y X) = Y * cos (atan2 Y X) := by
  obtain ⟨hc, hs⟩ := atan2_polar X Y
  linear_combination (-sin (atan2 Y X)) * hc + cos (atan2 Y X) * hs

theorem eclPt_unit (ε l : ℝ) : eclPt ε l ⬝ᵥ eclPt ε l = 1 := by
  rw [eclPt_dot]; simp [eclPt]; nlinarith [sin_sq_add_cos_sq l, sin_sq_add_cos_sq ε]

/-! ## Ascendant -/

/-- The ascendant formula always lands on the horizon. -/
theorem ascendant_on_horizon (θ φ ε : ℝ) (hφ : cos φ ≠ 0) :
    eclPt ε (ascendant θ φ ε) ⬝ᵥ zenith θ φ = 0 := by
  set K := sin θ * cos ε + tan φ * sin ε with hK
  obtain ⟨hc, hs⟩ := atan2_polar (-K) (cos θ)
  have htan : tan φ * cos φ = sin φ := by rw [tan_eq_sin_div_cos]; field_simp
  have key : eclPt ε (ascendant θ φ ε) ⬝ᵥ zenith θ φ =
      cos φ * (cos θ * cos (ascendant θ φ ε) + K * sin (ascendant θ φ ε)) := by
    rw [eclPt_dot]; simp [zenith, hK]; rw [← htan]; ring
  rw [key]
  by_cases hρ : √((-K) ^ 2 + cos θ ^ 2) = 0
  · have h0 : (-K) ^ 2 + cos θ ^ 2 = 0 := by
      have := Real.sqrt_eq_zero'.mp hρ; nlinarith [sq_nonneg K, sq_nonneg (cos θ)]
    have hk0 : K = 0 := by nlinarith [sq_nonneg K, sq_nonneg (cos θ)]
    have hc0 : cos θ = 0 := by nlinarith [sq_nonneg K, sq_nonneg (cos θ)]
    rw [hk0, hc0]; ring
  · have : √((-K) ^ 2 + cos θ ^ 2) *
        (cos θ * cos (ascendant θ φ ε) + K * sin (ascendant θ φ ε)) = 0 := by
      unfold ascendant
      rw [← hK]
      linear_combination cos θ * hc + K * hs
    rcases mul_eq_zero.mp this with h | h
    · exact absurd h hρ
    · rw [h, mul_zero]

/-- Outside the polar circles the ascendant is on the eastern half of the horizon (it is the
rising point of the ecliptic). -/
theorem ascendant_rises_east (θ φ ε : ℝ) (hε : 0 < cos ε) (hφ : 0 < cos φ)
    (hpolar : |tan φ * tan ε| < 1) :
    0 < eclPt ε (ascendant θ φ ε) ⬝ᵥ eastPt θ := by
  set K := sin θ * cos ε + tan φ * sin ε with hK
  obtain ⟨hc, hs⟩ := atan2_polar (-K) (cos θ)
  -- the numerator  cos ε + sin θ tan φ sin ε = cos ε (1 + sin θ tan φ tan ε) > 0
  have hnum : 0 < cos ε + sin θ * tan φ * sin ε := by
    have htt : tan ε = sin ε / cos ε := tan_eq_sin_div_cos ε
    have h1 : |sin θ * (tan φ * tan ε)| < 1 := by
      rw [abs_mul]
      calc |sin θ| * |tan φ * tan ε| ≤ 1 * |tan φ * tan ε| := by
            gcongr; exact abs_sin_le_one θ
        _ < 1 := by rw [one_mul]; exact hpolar
    have h2 : 0 < 1 + sin θ * (tan φ * tan ε) := by
      have := neg_abs_le (sin θ * (tan φ * tan ε)); linarith
    have : cos ε + sin θ * tan φ * sin ε = cos ε * (1 + sin θ * (tan φ * tan ε)) := by
      rw [htt]; field_simp
    rw [this]; exact mul_pos hε h2
  set ρ := √((-K) ^ 2 + cos θ ^ 2) with hρ
  have hρpos : 0 < ρ := by
    apply sqrt_pos_of_ne
    by_contra hcon
    push_neg at hcon
    obtain ⟨hk, hct⟩ := hcon
    have hK0 : K = 0 := by linarith
    have hs1 : sin θ ^ 2 = 1 := by nlinarith [sin_sq_add_cos_sq θ]
    have : cos ε + sin θ * tan φ * sin ε = 0 := by
      linear_combination (sin θ) * hK0 - (sin θ) * hK - cos ε * hs1
    linarith
  have hdot : ρ * (eclPt ε (ascendant θ φ ε) ⬝ᵥ eastPt θ) = cos ε + sin θ * tan φ * sin ε := by
    have hA : ascendant θ φ ε = atan2 (cos θ) (-K) := rfl
    rw [eclPt_east, hA]
    linear_combination (-sin θ) * hc + (cos ε * cos θ) * hs + sin θ * hK
      + cos ε * sin_sq_add_cos_sq θ
  have := hdot ▸ hnum
  exact pos_of_mul_pos_right this hρpos.le

/-! ## Midheaven and right ascension -/

theorem mc_on_meridian (θ ε : ℝ) : eclPt ε (eclFromRA θ ε) ⬝ᵥ eastPt θ = 0 := by
  rw [eclPt_east]; unfold eclFromRA
  linear_combination atan2_cross (cos θ * cos ε) (sin θ)

/-- The MC has right ascension equal to the ARMC: its equatorial `(x, y)` is a positive multiple
of `(cos θ, sin θ)`. -/
theorem mc_ra_eq_armc (θ ε : ℝ) (hε : 0 < cos ε) :
    ∃ k : ℝ, 0 < k ∧ eclPt ε (eclFromRA θ ε) 0 = k * cos θ ∧
      eclPt ε (eclFromRA θ ε) 1 = k * sin θ := by
  have hne : cos θ * cos ε ≠ 0 ∨ sin θ ≠ 0 := by
    by_cases hs : sin θ = 0
    · refine Or.inl (mul_ne_zero ?_ hε.ne')
      intro h0; have := sin_sq_add_cos_sq θ; rw [hs, h0] at this; norm_num at this
    · exact Or.inr hs
  have hρ := sqrt_pos_of_ne hne
  refine ⟨cos ε / √((cos θ * cos ε) ^ 2 + sin θ ^ 2), div_pos hε hρ, ?_, ?_⟩
  · show cos (eclFromRA θ ε) = _
    unfold eclFromRA; rw [cos_atan2 hne]; ring
  · show sin (eclFromRA θ ε) * cos ε = _
    unfold eclFromRA; rw [sin_atan2 hne]; ring

/-- `ecl_from_ra_d (ra_from_ecl_d λ) = λ` (mod `2π`). -/
theorem ecl_ra_round_trip (l ε : ℝ) (hε : 0 < cos ε) :
    cos (eclFromRA (raFromEcl l ε) ε) = cos l ∧ sin (eclFromRA (raFromEcl l ε) ε) = sin l := by
  have hne : cos l ≠ 0 ∨ sin l * cos ε ≠ 0 := by
    by_cases hc : cos l = 0
    · refine Or.inr (mul_ne_zero ?_ hε.ne')
      intro h0; have := sin_sq_add_cos_sq l; rw [hc, h0] at this; norm_num at this
    · exact Or.inl hc
  have hρ := sqrt_pos_of_ne hne
  unfold eclFromRA raFromEcl
  rw [cos_atan2 hne, sin_atan2 hne]
  set ρ := √(cos l ^ 2 + (sin l * cos ε) ^ 2)
  rw [show sin l * cos ε / ρ = (cos ε / ρ) * sin l by ring,
    show cos l / ρ * cos ε = (cos ε / ρ) * cos l by ring, atan2_smul (div_pos hε hρ)]
  exact cos_sin_atan2_sin_cos l

/-! ## Regiomontanus, Campanus and the great-circle intersection -/

theorem regiomontanus_on_house_circle (θ φ ε h : ℝ) (hφ : cos φ ≠ 0) :
    eclPt ε (regioCusp θ φ ε h) ⬝ᵥ crossProduct (northPt θ φ) (eqPt (θ + h)) = 0 := by
  have hx := atan2_cross (cos (θ + h) * cos ε - sin h * tan φ * sin ε) (sin (θ + h))
  have hsh : cos θ * sin (θ + h) - sin θ * cos (θ + h) = sin h := by
    rw [sin_add, cos_add]; linear_combination (sin h) * sin_sq_add_cos_sq θ
  have htan : tan φ * cos φ = sin φ := by rw [tan_eq_sin_div_cos]; field_simp
  rw [eclPt_dot]; unfold regioCusp
  set L := atan2 (sin (θ + h)) (cos (θ + h) * cos ε - sin h * tan φ * sin ε)
  simp [cross_apply, northPt, eqPt]
  linear_combination cos φ * hx + sin L * sin ε * (sin h * htan - sin φ * hsh)

theorem campanus_point_on_prime_vertical (θ φ a : ℝ) :
    let p := cos a • eastPt θ + sin a • zenith θ φ
    p ⬝ᵥ northPt θ φ = 0 ∧ p ⬝ᵥ p = 1 := by
  intro p
  simp [p, eastPt, zenith, northPt, dotProduct, Fin.sum_univ_three]
  constructor
  · linear_combination (-sin a * sin φ * cos φ) * sin_sq_add_cos_sq θ
  · linear_combination (cos a ^ 2 + sin a ^ 2 * cos φ ^ 2) * sin_sq_add_cos_sq θ
      + sin a ^ 2 * sin_sq_add_cos_sq φ + sin_sq_add_cos_sq a

/-- `intersect_great_circle_ecl_d` returns the longitude of the unit vector along the oriented
intersection line `v` of the great circle (normal `n`) with the ecliptic. -/
theorem intersect_spec (n ref : Fin 3 → ℝ) (ε : ℝ)
    (hv : crossProduct n (eclPole ε) ≠ 0) :
    let v0 := crossProduct n (eclPole ε)
    let v := if v0 ⬝ᵥ ref < 0 then -v0 else v0
    eclPt ε (intersectEcl n ref ε) = (√(v ⬝ᵥ v))⁻¹ • v ∧ v ⬝ᵥ n = 0 ∧ 0 ≤ v ⬝ᵥ ref := by
  intro v0 v
  have hv0n : v0 ⬝ᵥ n = 0 := by rw [dotProduct_comm]; exact dot_self_cross n (eclPole ε)
  have hv0p : eclPole ε ⬝ᵥ v0 = 0 := dot_cross_self n (eclPole ε)
  have hvn : v ⬝ᵥ n = 0 := by
    simp only [v]; split_ifs
    · rw [neg_dotProduct, hv0n, neg_zero]
    · exact hv0n
  have hvp : eclPole ε ⬝ᵥ v = 0 := by
    simp only [v]; split_ifs
    · rw [dotProduct_neg, hv0p, neg_zero]
    · exact hv0p
  have hvr : 0 ≤ v ⬝ᵥ ref := by
    simp only [v]; split_ifs with hlt
    · rw [neg_dotProduct]; linarith
    · exact not_lt.mp hlt
  have hvne : v ≠ 0 := by
    simp only [v]; split_ifs
    · exact neg_ne_zero.mpr hv
    · exact hv
  refine ⟨?_, hvn, hvr⟩
  -- v is in the ecliptic plane: (v₁, v₂) ⟂ (−sin ε, cos ε)
  have hplane : v 2 * cos ε = v 1 * sin ε := by
    have := hvp; simp [eclPole, dotProduct, Fin.sum_univ_three] at this; linarith
  have hvv : v ⬝ᵥ v = v 0 ^ 2 + v 1 ^ 2 + v 2 ^ 2 := by
    simp [dotProduct, Fin.sum_univ_three]; ring
  set Y := v 1 * cos ε + v 2 * sin ε with hY
  have hsum : v 0 ^ 2 + Y ^ 2 = v ⬝ᵥ v := by
    rw [hvv, hY]
    linear_combination (v 1 ^ 2 + v 2 ^ 2) * sin_sq_add_cos_sq ε
      + (v 1 * sin ε - v 2 * cos ε) * hplane
  have hpos : 0 < v ⬝ᵥ v := lt_of_le_of_ne (dotProduct_self_star_nonneg v)
    (Ne.symm (mt dotProduct_self_eq_zero.mp hvne))
  have hne : v 0 ≠ 0 ∨ Y ≠ 0 := by
    by_contra hcon; push Not at hcon
    rw [hcon.1, hcon.2] at hsum; linarith
  have hYc : Y * cos ε = v 1 := by
    rw [hY]; linear_combination sin ε * hplane + v 1 * sin_sq_add_cos_sq ε
  have hYs : Y * sin ε = v 2 := by
    rw [hY]; linear_combination (-cos ε) * hplane + v 2 * sin_sq_add_cos_sq ε
  have hI : intersectEcl n ref ε = atan2 Y (v 0) := rfl
  rw [hI]
  funext i
  fin_cases i <;> simp [eclPt, cos_atan2 hne, sin_atan2 hne, hsum]
  all_goals first | (rw [← hYc]; ring) | (rw [← hYs]; ring) | ring

/-! ## Semi-arcs (Placidus, Koch, Gauquelin, APC, Sunshine, rise/set) -/

/-- At hour angle `90° + asin(tan δ tan φ)` a body of declination `δ` is on the horizon. -/
theorem semi_arc_horizon (φ δ : ℝ) (hφ : cos φ ≠ 0) (hδ : cos δ ≠ 0)
    (h : |tan δ * tan φ| ≤ 1) :
    sin φ * sin δ + cos φ * cos δ * cos (π / 2 + arcsin (tan δ * tan φ)) = 0 := by
  have h1 : -1 ≤ tan δ * tan φ := by have := neg_abs_le (tan δ * tan φ); linarith
  have h2 : tan δ * tan φ ≤ 1 := le_trans (le_abs_self _) h
  rw [show π / 2 + arcsin (tan δ * tan φ) = arcsin (tan δ * tan φ) + π / 2 by ring,
    cos_add_pi_div_two, Real.sin_arcsin h1 h2,
    tan_eq_sin_div_cos, tan_eq_sin_div_cos]
  field_simp
  ring

/-- `acos(−x) = 90° + asin(x)`: the APC/Sunshine semi-arc equals the Placidus/Koch one. -/
theorem arccos_neg_eq (x : ℝ) : arccos (-x) = π / 2 + arcsin x := by
  rw [Real.arccos_eq_pi_div_two_sub_arcsin, Real.arcsin_neg]; ring

/-! ## Dip of the horizon -/

theorem dip_identity (R h : ℝ) (hR : 0 < R) (hh : 0 ≤ h) :
    atan2 √(h * (2 * R + h)) R = arccos (R / (R + h)) := by
  have hne : R ≠ 0 ∨ √(h * (2 * R + h)) ≠ 0 := Or.inl hR.ne'
  have hsq : R ^ 2 + √(h * (2 * R + h)) ^ 2 = (R + h) ^ 2 := by
    rw [Real.sq_sqrt (by positivity)]; ring
  have hcos : cos (atan2 √(h * (2 * R + h)) R) = R / (R + h) := by
    rw [cos_atan2 hne, hsq, Real.sqrt_sq (by linarith)]
  rw [← hcos, Real.arccos_cos]
  · exact Complex.arg_nonneg_iff.mpr (Real.sqrt_nonneg _)
  · exact Complex.arg_le_pi _

end ParabolaFormal.Houses
