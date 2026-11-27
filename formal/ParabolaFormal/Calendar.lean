/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/

/-!
# Calendar ↔ Julian Day (`time.rs`: `julday`, `revjul`)

`julday` computes the Julian Day Number with 64-bit integer arithmetic (`div_euclid`); `revjul`
inverts it with `f64` floors.  Every `f64` floor in `revjul` is the floor of an exact rational:

| Rust expression (`time.rs`)                   | exact value                 |
| :-------------------------------------------- | :-------------------------- |
| `((z - 1_867_216.25) / 36_524.25).floor()`    | `⌊(4z − 7468865) / 146097⌋` |
| `((b - 122.1) / 365.25).floor()`              | `⌊(20b − 2442) / 7305⌋`     |
| `(365.25 * c).floor()`                        | `⌊1461c / 4⌋`               |
| `((b - d) / 30.6001).floor()`                 | `⌊10000(b − d) / 306001⌋`   |
| `(30.6001 * e).floor()`                       | `⌊306001e / 10000⌋`         |

so the algorithm is modelled with integer floor division (Lean's `Int` `/` rounds toward `−∞` for
positive divisors, exactly like Rust's `div_euclid`).  The section *Floating-point safety* proves
that none of these rationals comes close to an integer unless it *is* one, which is why a correctly
rounded IEEE-754 evaluation of the Rust expressions lands on the same floors.

## Main results

For **every** valid date and **every** integer day number, in both the proleptic Gregorian and
the proleptic Julian calendar (all years, negative years included):

* `revjul_jdn`  — `revjul (julday date) = date`;
* `jdn_revjul`  — `revjul z` is always a valid date and `julday (revjul z) = z`.

The proofs are general (no enumeration): the Gregorian case is reduced to the Julian one by
`alpha_eq` / `greg_century`, which show that the `alpha` term of `revjul` is exactly the March-based
century minus 4, so the century correction applied by `julday` is removed exactly.

`meeus_reference_dates` additionally checks the published reference table of J. Meeus,
*Astronomical Algorithms* (2nd ed., 1998), ch. 7.

This file uses only core Lean (`omega`, `decide`, `simp`), no Mathlib.
-/

namespace ParabolaFormal.Calendar

def jdn (greg : Bool) (year month day : Int) : Int :=
  let y := if month ≤ 2 then year - 1 else year
  let m := if month ≤ 2 then month + 12 else month
  let base := (36525 * (y + 4716)) / 100 + (306001 * (m + 1)) / 10000 + day - 1524
  if greg then
    let a := y / 100
    base + (2 - a + a / 4)
  else base

def revjul (greg : Bool) (z : Int) : Int × Int × Int :=
  let a :=
    if greg then
      let alpha := (4 * z - 7468865) / 146097
      z + 1 + alpha - alpha / 4
    else z
  let b := a + 1524
  let c := (20 * b - 2442) / 7305
  let d := (1461 * c) / 4
  let e := (10000 * (b - d)) / 306001
  let day := b - d - (306001 * e) / 10000
  let month := if e < 14 then e - 1 else e - 13
  let year := if month > 2 then c - 4716 else c - 4715
  (year, month, day)

def isLeap (greg : Bool) (y : Int) : Bool :=
  if greg then (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 else y % 4 == 0

def monthLength (greg : Bool) (y m : Int) : Int :=
  if m = 2 then (if isLeap greg y then 29 else 28)
  else if m = 4 ∨ m = 6 ∨ m = 9 ∨ m = 11 then 30 else 31

abbrev ValidDate (greg : Bool) (y m d : Int) : Prop :=
  1 ≤ m ∧ m ≤ 12 ∧ 1 ≤ d ∧ d ≤ monthLength greg y m

/-! ### Internal quantities of the algorithm -/

/-- March-based year (`julday` moves January/February to months 13/14 of the previous year). -/
def marchYear (y m : Int) : Int := if m ≤ 2 then y - 1 else y

/-- Day of the March-based year, `0` = 1 March. -/
def marchDay (m d : Int) : Int :=
  (306001 * ((if m ≤ 2 then m + 12 else m) + 1)) / 10000 + d - 123

/-- What `revjul` returns once it has identified the March-based year `yp` and day `t`. -/
def mdOf (yp t : Int) : Int × Int × Int :=
  let e := (10000 * (t + 123)) / 306001
  let day := t + 123 - (306001 * e) / 10000
  let month := if e < 14 then e - 1 else e - 13
  let year := if month > 2 then yp else yp + 1
  (year, month, day)

theorem isLeap_true (y : Int) :
    isLeap true y = true ↔ ((y % 4 = 0 ∧ y % 100 ≠ 0) ∨ y % 400 = 0) := by
  simp [isLeap]

theorem isLeap_false (y : Int) : isLeap false y = true ↔ y % 4 = 0 := by
  simp [isLeap]

/-- Julian Day Number of a date in the Julian-calendar arithmetic, via the March-based year/day. -/
theorem jdn_false_eq (y m d : Int) :
    jdn false y m d = (1461 * (marchYear y m + 4716)) / 4 + marchDay m d - 1401 := by
  unfold jdn marchYear marchDay
  split <;> simp <;> omega

/-- The Gregorian `julday` adds the century correction `2 - a + ⌊a/4⌋` to the Julian arithmetic. -/
theorem jdn_true_eq (y m d : Int) :
    jdn true y m d = jdn false y m d + (2 - marchYear y m / 100 + marchYear y m / 100 / 4) := by
  unfold jdn marchYear
  split <;> simp

/-- Gregorian `revjul` is Julian `revjul` after removing the century correction. -/
theorem revjul_true_eq (z : Int) :
    revjul true z =
      revjul false (z + 1 + (4 * z - 7468865) / 146097 - (4 * z - 7468865) / 146097 / 4) := by
  simp [revjul]

/-! ### Bounds on the day of the March-based year -/

theorem marchDay_bounds (greg : Bool) (y m d : Int) (h : ValidDate greg y m d) :
    0 ≤ marchDay m d ∧ marchDay m d ≤ 365 ∧
      (marchDay m d = 365 → isLeap greg y = true ∧ marchYear y m = y - 1) := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  unfold monthLength at h4
  unfold marchDay marchYear
  rcases (show m = 1 ∨ m = 2 ∨ m = 3 ∨ m = 4 ∨ m = 5 ∨ m = 6 ∨ m = 7 ∨ m = 8 ∨ m = 9 ∨
      m = 10 ∨ m = 11 ∨ m = 12 by omega) with
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  case inr.inl =>
    simp at h4 ⊢
    by_cases hl : isLeap greg y = true
    · simp [hl] at h4
      exact ⟨by omega, by omega, fun _ => hl⟩
    · simp [hl] at h4
      exact ⟨by omega, by omega, fun h => absurd h (by omega)⟩
  all_goals
    simp at h4 ⊢
    omega

/-! ### Julian decoding -/

/-- The 365.25-day floor in `revjul` recovers the March-based year. -/
theorem year_decode (yp t : Int) (ht0 : 0 ≤ t) (ht1 : t ≤ 365)
    (hleap : t = 365 → (yp + 1) % 4 = 0) :
    (20 * ((1461 * (yp + 4716)) / 4 + t + 123) - 2442) / 7305 = yp + 4716 := by
  obtain ⟨w, v, hY, hv0, hv1⟩ : ∃ w v : Int, yp + 4716 = 4 * w + v ∧ 0 ≤ v ∧ v < 4 :=
    ⟨(yp + 4716) / 4, (yp + 4716) % 4, by omega, by omega, by omega⟩
  have h1 : 1461 * (yp + 4716) / 4 = 1461 * w + 1461 * v / 4 := by rw [hY]; omega
  rw [h1, hY]
  rcases (show v = 0 ∨ v = 1 ∨ v = 2 ∨ v = 3 by omega) with rfl | rfl | rfl | rfl
  all_goals omega

/-- `revjul` (Julian arithmetic) of a day number written via `(yp, t)`. -/
theorem revjul_false_of (yp t : Int) (ht0 : 0 ≤ t) (ht1 : t ≤ 365)
    (hleap : t = 365 → (yp + 1) % 4 = 0) :
    revjul false ((1461 * (yp + 4716)) / 4 + t - 1401) = mdOf yp t := by
  have hc := year_decode yp t ht0 ht1 hleap
  have hb : (1461 * (yp + 4716)) / 4 + t - 1401 + 1524 = (1461 * (yp + 4716)) / 4 + t + 123 := by
    omega
  simp only [revjul, mdOf, Bool.false_eq_true, ↓reduceIte, hb, hc]
  have hd : (1461 * (yp + 4716)) / 4 + t + 123 - (1461 * (yp + 4716)) / 4 = t + 123 := by omega
  rw [hd]
  simp only [Prod.mk.injEq, and_true]
  split <;> omega

/-- Every day number has a March-based year/day decomposition (the converse direction). -/
theorem decompose (z : Int) :
    ∃ yp t : Int, z = (1461 * (yp + 4716)) / 4 + t - 1401 ∧ 0 ≤ t ∧ t ≤ 365 ∧
      (t = 365 → (yp + 1) % 4 = 0) := by
  refine ⟨(20 * (z + 1524) - 2442) / 7305 - 4716,
    z + 1524 - (1461 * ((20 * (z + 1524) - 2442) / 7305)) / 4 - 123, ?_, ?_, ?_, ?_⟩
  all_goals
    have : (20 * (z + 1524) - 2442) / 7305 - 4716 + 4716 = (20 * (z + 1524) - 2442) / 7305 := by
      omega
    try rw [this]
  · omega
  · omega
  · omega
  · intro h
    omega

/-- Decoding the March-based year/day of a valid date gives the date back. -/
theorem mdOf_march (greg : Bool) (y m d : Int) (h : ValidDate greg y m d) :
    mdOf (marchYear y m) (marchDay m d) = (y, m, d) := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  unfold monthLength at h4
  unfold mdOf marchYear marchDay
  rcases (show m = 1 ∨ m = 2 ∨ m = 3 ∨ m = 4 ∨ m = 5 ∨ m = 6 ∨ m = 7 ∨ m = 8 ∨ m = 9 ∨
      m = 10 ∨ m = 11 ∨ m = 12 by omega) with
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  case inr.inl =>
    simp at h4
    have : d ≤ 29 := by split at h4 <;> omega
    simp
    omega
  all_goals
    simp at h4 ⊢
    omega

/-- The date produced from any March-based year/day is valid and re-encodes to the same
March-based year/day. -/
theorem mdOf_spec (greg : Bool) (yp t : Int) (ht0 : 0 ≤ t) (ht1 : t ≤ 365)
    (hleap : t = 365 → isLeap greg (yp + 1) = true) :
    ValidDate greg (mdOf yp t).1 (mdOf yp t).2.1 (mdOf yp t).2.2 ∧
      marchYear (mdOf yp t).1 (mdOf yp t).2.1 = yp ∧
      marchDay (mdOf yp t).2.1 (mdOf yp t).2.2 = t := by
  unfold mdOf
  generalize he : (10000 * (t + 123)) / 306001 = e
  have he4 : 4 ≤ e := by omega
  have he15 : e ≤ 15 := by omega
  rcases (show e = 4 ∨ e = 5 ∨ e = 6 ∨ e = 7 ∨ e = 8 ∨ e = 9 ∨ e = 10 ∨ e = 11 ∨ e = 12 ∨
      e = 13 ∨ e = 14 ∨ e = 15 by omega) with
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  case inr.inr.inr.inr.inr.inr.inr.inr.inr.inr.inr =>
    simp only [ValidDate, monthLength, marchYear, marchDay]
    simp
    by_cases h365 : t = 365
    · have hl := hleap h365
      simp [hl]
      omega
    · split <;> omega
  all_goals
    simp only [ValidDate, monthLength, marchYear, marchDay]
    simp
    omega

theorem isLeap_greg_imp_jul (y : Int) (h : isLeap true y = true) : isLeap false y = true := by
  rw [isLeap_true] at h; rw [isLeap_false]; omega

theorem valid_greg_imp_jul (y m d : Int) (h : ValidDate true y m d) : ValidDate false y m d := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  refine ⟨h1, h2, h3, ?_⟩
  unfold monthLength at h4 ⊢
  by_cases hm : m = 2
  · subst hm
    by_cases hl : isLeap true y = true
    · simp [hl, isLeap_greg_imp_jul y hl] at h4 ⊢; omega
    · simp [hl] at h4; split <;> omega
  · simp [hm] at h4 ⊢; omega

/-- Gregorian century correction: in `revjul`, `alpha` is the March-based century minus 4. -/
theorem alpha_eq (yp t : Int) (ht0 : 0 ≤ t)
    (ht : t ≤ 364 ∨ (t = 365 ∧ (((yp + 1) % 4 = 0 ∧ (yp + 1) % 100 ≠ 0) ∨ (yp + 1) % 400 = 0))) :
    (4 * ((1461 * (yp + 4716)) / 4 + t - 1401 + (2 - yp / 100 + yp / 100 / 4)) - 7468865) / 146097
      = yp / 100 - 4 := by
  obtain ⟨a, r, hyp, hr0, hr1⟩ : ∃ a r : Int, yp = 100 * a + r ∧ 0 ≤ r ∧ r < 100 :=
    ⟨yp / 100, yp % 100, by omega, by omega, by omega⟩
  obtain ⟨q, s, ha, hs0, hs1⟩ : ∃ q s : Int, a = 4 * q + s ∧ 0 ≤ s ∧ s < 4 :=
    ⟨a / 4, a % 4, by omega, by omega, by omega⟩
  subst hyp
  subst ha
  have h1 : (100 * (4 * q + s) + r) / 100 = 4 * q + s := by omega
  have h2 : (4 * q + s) / 4 = q := by omega
  have h3 : 1461 * (100 * (4 * q + s) + r + 4716) / 4
      = 146100 * q + 36525 * s + 1722519 + 1461 * r / 4 := by omega
  rw [h1, h2, h3]
  rcases ht with ht | ⟨rfl, hleap⟩
  · omega
  · rcases (show r ≤ 98 ∨ r = 99 by omega) with hr | rfl
    · omega
    · have hs3 : s = 3 := by omega
      subst hs3
      omega

/-- A decoded 29 February (`t = 365`) sits at the end of a Julian leap cycle. -/
theorem leap_k (j k : Int) (hk : k = (18 + 20 * j) / 7305) (hjk : j = (1461 * k) / 4 + 365) :
    k % 4 = 3 := by
  obtain ⟨m, r, hm, hr0, hr1⟩ : ∃ m r : Int, k = 4 * m + r ∧ 0 ≤ r ∧ r < 4 :=
    ⟨k / 4, k % 4, by omega, by omega, by omega⟩
  subst hm
  rcases (show r = 0 ∨ r = 1 ∨ r = 2 ∨ r = 3 by omega) with rfl | rfl | rfl | rfl <;> omega

theorem leap_left (alpha k : Int) (hk0 : 0 ≤ k) (hk98 : k ≤ 98) (hk3 : k % 4 = 3) :
    (100 * alpha + 5116 + k - 4716 + 1) % 4 = 0 ∧
      (100 * alpha + 5116 + k - 4716 + 1) % 100 ≠ 0 := by
  omega

theorem leap_right (q : Int) : (100 * (4 * q + 3) + 5116 + 99 - 4716 + 1) % 400 = 0 := by
  omega

/-- Converse century lemma: the Julian decoding of the corrected day number lands in century
`alpha + 4`, and a decoded 29 February is a Gregorian leap day. -/
theorem greg_century (z alpha A c t : Int)
    (halpha : alpha = (4 * z - 7468865) / 146097) (hA : A = z + 1 + alpha - alpha / 4)
    (hc : c = (20 * (A + 1524) - 2442) / 7305) (ht : t = A + 1524 - (1461 * c) / 4 - 123) :
    (c - 4716) / 100 = alpha + 4 ∧
      (t = 365 →
        ((c - 4716 + 1) % 4 = 0 ∧ (c - 4716 + 1) % 100 ≠ 0) ∨ (c - 4716 + 1) % 400 = 0) := by
  have hα1 : 146097 * alpha ≤ 4 * z - 7468865 := by omega
  have hα2 : 4 * z - 7468865 < 146097 * alpha + 146097 := by omega
  obtain ⟨q, s, hqs, hs0, hs1⟩ : ∃ q s : Int, alpha = 4 * q + s ∧ 0 ≤ s ∧ s < 4 :=
    ⟨alpha / 4, alpha % 4, by omega, by omega, by omega⟩
  have hq : alpha / 4 = q := by omega
  obtain ⟨j, hj⟩ : ∃ j : Int, j = z - 1867217 - 36524 * alpha - q := ⟨_, rfl⟩
  have hj0 : 0 ≤ j := by omega
  have hj1 : j ≤ 36523 ∨ (s = 3 ∧ j = 36524) := by omega
  have hA' : A = 1867218 + 36525 * alpha + j := by omega
  obtain ⟨k, hk⟩ : ∃ k : Int, k = (18 + 20 * j) / 7305 := ⟨_, rfl⟩
  have hk0 : 0 ≤ k := by omega
  have hk1 : k ≤ 99 := by omega
  have hc' : c = 100 * alpha + 5116 + k := by rw [hc, hA']; omega
  have hd' : (1461 * c) / 4 = 36525 * alpha + 1868619 + (1461 * k) / 4 := by rw [hc']; omega
  have ht' : t = j - (1461 * k) / 4 := by rw [ht, hd', hA']; omega
  constructor
  · rw [hc']; omega
  · intro h365
    rw [hc']
    have hjk : j = (1461 * k) / 4 + 365 := by omega
    rcases hj1 with hj1 | ⟨hs3, hj36524⟩
    · have hk98 : k ≤ 98 := by omega
      exact Or.inl (leap_left alpha k hk0 hk98 (leap_k j k hk hjk))
    · have hk99 : k = 99 := by subst hj36524; omega
      rw [hk99, hqs, hs3]
      exact Or.inr (leap_right q)

/-- Explicit March-based decomposition used by `revjul` (Julian arithmetic). -/
theorem decompose' (A c t : Int) (hc : c = (20 * (A + 1524) - 2442) / 7305)
    (ht : t = A + 1524 - (1461 * c) / 4 - 123) :
    A = (1461 * (c - 4716 + 4716)) / 4 + t - 1401 ∧ 0 ≤ t ∧ t ≤ 365 ∧
      (t = 365 → (c - 4716 + 1) % 4 = 0) := by
  subst hc; subst ht
  refine ⟨by omega, by omega, by omega, fun h => by omega⟩

/-! ### Main theorems -/

/-- `revjul ∘ julday = id` on every valid date, both calendars, every year. -/
theorem revjul_jdn (greg : Bool) (y m d : Int) (h : ValidDate greg y m d) :
    revjul greg (jdn greg y m d) = (y, m, d) := by
  obtain ⟨hb0, hb1, hb2⟩ := marchDay_bounds greg y m d h
  cases greg with
  | false =>
    rw [jdn_false_eq, revjul_false_of _ _ hb0 hb1]
    · exact mdOf_march false y m d h
    · intro h365
      obtain ⟨hl, hy⟩ := hb2 h365
      rw [isLeap_false] at hl; rw [hy]; omega
  | true =>
    have hj := valid_greg_imp_jul y m d h
    obtain ⟨jb0, jb1, jb2⟩ := marchDay_bounds false y m d hj
    rw [revjul_true_eq, jdn_true_eq, jdn_false_eq]
    have hα := alpha_eq (marchYear y m) (marchDay m d) hb0 (by
      by_cases h365 : marchDay m d = 365
      · obtain ⟨hl, hy⟩ := hb2 h365
        rw [isLeap_true] at hl
        right; refine ⟨h365, ?_⟩; rw [hy]; simpa using hl
      · left; omega)
    rw [hα]
    have : (1461 * (marchYear y m + 4716)) / 4 + marchDay m d - 1401 +
        (2 - marchYear y m / 100 + marchYear y m / 100 / 4) + 1 + (marchYear y m / 100 - 4) -
        (marchYear y m / 100 - 4) / 4 =
        (1461 * (marchYear y m + 4716)) / 4 + marchDay m d - 1401 := by omega
    rw [this, revjul_false_of _ _ jb0 jb1]
    · exact mdOf_march false y m d hj
    · intro h365
      obtain ⟨hl, hy⟩ := jb2 h365
      rw [isLeap_false] at hl; rw [hy]; omega

/-- `julday ∘ revjul = id` on every day number, and `revjul` always returns a valid date. -/
theorem jdn_revjul (greg : Bool) (z : Int) :
    ValidDate greg (revjul greg z).1 (revjul greg z).2.1 (revjul greg z).2.2 ∧
      jdn greg (revjul greg z).1 (revjul greg z).2.1 (revjul greg z).2.2 = z := by
  cases greg with
  | false =>
    obtain ⟨yp, t, hz, ht0, ht1, hl⟩ := decompose z
    rw [hz, revjul_false_of yp t ht0 ht1 hl]
    obtain ⟨hv, hy, ht⟩ := mdOf_spec false yp t ht0 ht1 (by
      intro h; rw [isLeap_false]; exact hl h)
    refine ⟨hv, ?_⟩
    rw [jdn_false_eq, hy, ht]
  | true =>
    rw [revjul_true_eq]
    generalize hα : (4 * z - 7468865) / 146097 = alpha
    generalize hA : z + 1 + alpha - alpha / 4 = A
    generalize hc : (20 * (A + 1524) - 2442) / 7305 = c
    generalize ht : A + 1524 - (1461 * c) / 4 - 123 = t
    obtain ⟨hcent, hleap⟩ := greg_century z alpha A c t hα.symm hA.symm hc.symm ht.symm
    obtain ⟨hAeq, ht0, ht1, hjl⟩ := decompose' A c t hc.symm ht.symm
    rw [hAeq, revjul_false_of _ _ ht0 ht1 hjl]
    obtain ⟨hv, hy, htt⟩ := mdOf_spec true _ _ ht0 ht1 (by
      intro h; rw [isLeap_true]; exact hleap h)
    refine ⟨hv, ?_⟩
    rw [jdn_true_eq, jdn_false_eq, hy, htt, hcent]
    omega

/-! ### Published reference dates

Meeus, *Astronomical Algorithms* (1998), Table 7.a and examples 7.a–7.c, plus the Gregorian
reform: civil date (Gregorian on or after 1582-10-15, Julian before) with its Julian Day Number.
The Julian Day at `0h` is `jdn − 1/2`; the comment gives Meeus' `JD` for the stated day fraction.
-/

/-- `(gregorian?, year, month, day, Julian Day Number)`. -/
def meeusTable : List (Bool × Int × Int × Int × Int) :=
  [ (true, 2000, 1, 1, 2451545),     -- 2000 Jan 1.5   = 2451545.0
    (true, 1999, 1, 1, 2451180),     -- 1999 Jan 1.0   = 2451179.5
    (true, 1987, 1, 27, 2446823),    -- 1987 Jan 27.0  = 2446822.5
    (true, 1987, 6, 19, 2446966),    -- 1987 Jun 19.5  = 2446966.0
    (true, 1988, 1, 27, 2447188),    -- 1988 Jan 27.0  = 2447187.5
    (true, 1988, 6, 19, 2447332),    -- 1988 Jun 19.5  = 2447332.0
    (true, 1900, 1, 1, 2415021),     -- 1900 Jan 1.0   = 2415020.5
    (true, 1600, 1, 1, 2305448),     -- 1600 Jan 1.0   = 2305447.5
    (true, 1600, 12, 31, 2305813),   -- 1600 Dec 31.0  = 2305812.5
    (true, 1957, 10, 4, 2436116),    -- 1957 Oct 4.81  = 2436116.31
    (false, 837, 4, 10, 2026872),    -- 837 Apr 10.3   = 2026871.8
    (false, -123, 12, 31, 1676497),  -- −123 Dec 31.0  = 1676496.5
    (false, -122, 1, 1, 1676498),    -- −122 Jan 1.0   = 1676497.5
    (false, -1000, 7, 12, 1356001),  -- −1000 Jul 12.5 = 1356001.0
    (false, -1000, 2, 29, 1355867),  -- −1000 Feb 29.0 = 1355866.5
    (false, -1001, 8, 17, 1355671),  -- −1001 Aug 17.9 = 1355671.4
    (false, -4712, 1, 1, 0),         -- −4712 Jan 1.5  = 0.0
    (false, 333, 1, 27, 1842713),    -- 333 Jan 27.5   = 1842713.0
    (false, 1582, 10, 4, 2299160),   -- last Julian day before the reform …
    (true, 1582, 10, 15, 2299161) ]  -- … immediately followed by the first Gregorian day

theorem meeus_reference_dates :
    ∀ r ∈ meeusTable,
      jdn r.1 r.2.1 r.2.2.1 r.2.2.2.1 = r.2.2.2.2 ∧
      revjul r.1 r.2.2.2.2 = (r.2.1, r.2.2.1, r.2.2.2.1) := by
  decide +kernel

/-! ### Floating-point safety of the `revjul` floors

A floor of an `f64` expression equals the floor of the exact value whenever the exact value is
either an integer that the rounding reproduces exactly, or is separated from every integer by more
than the accumulated rounding error.  The following facts give those separations; the rounding
errors of the Rust expressions are below `1e-9` for any day number with `|jd| < 1e9`, far smaller
than every gap below.
-/

/-- `alpha`: the exact quotient is `k / 146097`; when it is an integer `k`, the f64 subtraction
`z − 1867216.25` and the division by `36524.25` are exact (both operands are exact multiples of
`1/4`), so IEEE division returns `k` exactly. Otherwise the gap to the nearest integer is at
least `1/146097 ≈ 6.8e-6`. -/
theorem alpha_gap (z k : Int) (h : 4 * z - 7468865 ≠ 146097 * k) :
    4 * z - 7468865 - 146097 * k ≥ 1 ∨ 146097 * k - (4 * z - 7468865) ≥ 1 := by
  omega

/-- `c`: `(20b − 2442) / 7305` is **never** an integer, and is always at least `2/7305 ≈ 2.7e-4`
away from one. -/
theorem c_gap (b k : Int) :
    20 * b - 2442 - 7305 * k ≥ 2 ∨ 7305 * k - (20 * b - 2442) ≥ 2 := by
  omega

/-- `e`: for the reachable values `123 ≤ b − d ≤ 488`, `10000 (b − d) / 306001` is never an
integer (gap ≥ `1/306001`). -/
theorem e_gap (x k : Int) (h1 : 123 ≤ x) (h2 : x ≤ 488) : 10000 * x ≠ 306001 * k := by
  omega

/-- The reachable range used in `e_gap`: `123 ≤ b − d ≤ 488` for every day number. -/
theorem b_minus_d_range (b : Int) :
    123 ≤ b - (1461 * ((20 * b - 2442) / 7305)) / 4 ∧
      b - (1461 * ((20 * b - 2442) / 7305)) / 4 ≤ 488 := by
  omega

/-- `30.6001 · e` for the reachable `4 ≤ e ≤ 15` has a fractional part in `[0.0004, 0.9996]`, so
it is never within `4e-4` of an integer. -/
theorem day_floor_gap (e : Int) (h1 : 4 ≤ e) (h2 : e ≤ 15) :
    4 ≤ (306001 * e) % 10000 ∧ (306001 * e) % 10000 ≤ 9996 := by
  rcases (show e = 4 ∨ e = 5 ∨ e = 6 ∨ e = 7 ∨ e = 8 ∨ e = 9 ∨ e = 10 ∨ e = 11 ∨ e = 12 ∨
      e = 13 ∨ e = 14 ∨ e = 15 by omega) with
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> decide

end ParabolaFormal.Calendar
