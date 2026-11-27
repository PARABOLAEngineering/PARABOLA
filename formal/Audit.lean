/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.

Axiom audit of the headline theorems.  `scripts/verify.sh` runs this file and fails unless every
theorem depends only on Lean's three standard axioms (`propext`, `Classical.choice`,
`Quot.sound`) — in particular no `sorryAx` and no `Lean.ofReduceBool` (`native_decide`).
-/
import ParabolaFormal

-- Calendar (time.rs)
#print axioms ParabolaFormal.Calendar.revjul_jdn
#print axioms ParabolaFormal.Calendar.jdn_revjul
#print axioms ParabolaFormal.Calendar.meeus_reference_dates
#print axioms ParabolaFormal.Calendar.alpha_eq
#print axioms ParabolaFormal.Calendar.greg_century
#print axioms ParabolaFormal.Calendar.c_gap
#print axioms ParabolaFormal.Calendar.day_floor_gap

-- Circle lattice (geom.rs)
#print axioms ParabolaFormal.Lattice.circle_ticks_factorization
#print axioms ParabolaFormal.Lattice.dms_in_range
#print axioms ParabolaFormal.Lattice.dms_is_floor_to_arcsecond
#print axioms ParabolaFormal.Lattice.sign_and_offset_recompose
#print axioms ParabolaFormal.Lattice.nakshatra_guards_inactive
#print axioms ParabolaFormal.Lattice.varga_exact_path

-- ΔT data (time.rs, time_tables.rs)
#print axioms ParabolaFormal.DeltaT.smh_value_continuous
#print axioms ParabolaFormal.DeltaT.smh_slope_continuous
#print axioms ParabolaFormal.DeltaT.em_continuous
#print axioms ParabolaFormal.DeltaT.em_old_pieces_discontinuous

-- Sidereal time (time.rs)
#print axioms ParabolaFormal.SiderealTime.era_split_exact
#print axioms ParabolaFormal.SiderealTime.gmst1982_daily_excess
#print axioms ParabolaFormal.SiderealTime.gmst1982_midnight_continuity

-- Frames (frames.rs)
#print axioms ParabolaFormal.Rotation.gcrs_to_ecliptic_SO3
#print axioms ParabolaFormal.Rotation.precessionLaskar_SO3
#print axioms ParabolaFormal.Rotation.vondrak_frame_SO3
#print axioms ParabolaFormal.Rotation.vondrak_pecl_unit

-- Coordinates (frames.rs, houses.rs)
#print axioms ParabolaFormal.Spherical.cart_sph_cart
#print axioms ParabolaFormal.Spherical.ecl_equ_round_trip
#print axioms ParabolaFormal.Spherical.azalt_round_trip

-- Houses (houses.rs)
#print axioms ParabolaFormal.Houses.ascendant_on_horizon
#print axioms ParabolaFormal.Houses.ascendant_rises_east
#print axioms ParabolaFormal.Houses.mc_on_meridian
#print axioms ParabolaFormal.Houses.mc_ra_eq_armc
#print axioms ParabolaFormal.Houses.ecl_ra_round_trip
#print axioms ParabolaFormal.Houses.regiomontanus_on_house_circle
#print axioms ParabolaFormal.Houses.campanus_point_on_prime_vertical
#print axioms ParabolaFormal.Houses.intersect_spec
#print axioms ParabolaFormal.Houses.semi_arc_horizon
#print axioms ParabolaFormal.Houses.arccos_neg_eq
#print axioms ParabolaFormal.Houses.dip_identity

-- Ephemeris evaluation (simd_cheb.rs, moseph.rs)
#print axioms ParabolaFormal.Chebyshev.clenshaw_eq_sum
#print axioms ParabolaFormal.Chebyshev.clenshaw_hasDerivAt
#print axioms ParabolaFormal.Chebyshev.velocity_chain_rule
#print axioms ParabolaFormal.Chebyshev.forward_eq_sum
#print axioms ParabolaFormal.Chebyshev.chebT_cos
#print axioms ParabolaFormal.Equinoctial.kepler_unique
#print axioms ParabolaFormal.Equinoctial.fg_orthonormal
#print axioms ParabolaFormal.Equinoctial.radius_formula
#print axioms ParabolaFormal.Blend.smooth5_jets
#print axioms ParabolaFormal.Blend.blend_matches_C1
#print axioms ParabolaFormal.Blend.blend_matches_C2
#print axioms ParabolaFormal.Blend.smooth3_jets

-- Speeds (houses.rs Dual)
#print axioms ParabolaFormal.Dual.rep_mul
#print axioms ParabolaFormal.Dual.rep_div
#print axioms ParabolaFormal.Dual.rep_tan
#print axioms ParabolaFormal.Dual.rep_asin
#print axioms ParabolaFormal.Dual.rep_acos
#print axioms ParabolaFormal.Dual.rep_atan2
#print axioms ParabolaFormal.Dual.rep_sqrt
#print axioms ParabolaFormal.Dual.implicit_speed

-- Astrometry (astrometry.rs)
#print axioms ParabolaFormal.Aberration.aberrate_unit
#print axioms ParabolaFormal.Aberration.aberrate_inverse
#print axioms ParabolaFormal.Aberration.deflection_orthogonal
