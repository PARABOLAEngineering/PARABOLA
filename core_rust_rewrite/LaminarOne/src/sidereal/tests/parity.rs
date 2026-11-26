use std::os::raw::c_char;

use crate::bindings::{
    swe_calc_ut, swe_get_ayanamsa_ex_ut, SEFLG_NONUT, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH,
    SE_JUPITER, SE_MARS, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN,
    SE_SIDBIT_ECL_T0, SE_SIDBIT_SSY_PLANE, SE_SIDM_FAGAN_BRADLEY, SE_SIDM_LAHIRI, SE_SUN,
    SE_TRUE_NODE, SE_URANUS, SE_VENUS,
};
use crate::sidereal::ayanamsha::Ayanamsha;
use crate::sidereal::config::{SiderealConfig, SiderealPreset};
use crate::sidereal::models::{signed_angle_diff_rad, JulianDate, DEG_TO_RAD, RAD_TO_ARCSEC};
use crate::sidereal::nutation::NutationModel;
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::{ExecutionBackend, ProjectionMethod, ScopedSweStateGuard, SweModelTuple};
use crate::sidereal::stellar::StellarAnchor;
use crate::sidereal::{calculate_ayanamsha, calculate_planets_sidereal};

/// Spec §9.2 corpus epochs spanning 5000 BCE through 2100 CE.
const PARITY_EPOCHS: &[(&str, f64)] = &[
    ("J2000", 2451545.0),
    ("1900 CE", 2415020.5),
    ("1950 CE", 2433282.5),
    ("2000 CE", 2451544.5),
    ("2020 CE", 2458849.5),
    ("2050 CE", 2469807.5),
    ("2100 CE", 2488069.5),
    ("1000 CE", 2086307.5),
    ("1000 BCE", 1355807.5),
    ("3000 BCE", 625307.5),
    ("5000 BCE", -105192.5),
];

const CORPUS_BODIES: &[i32] = &[
    SE_SUN as i32,
    SE_MOON as i32,
    SE_MERCURY as i32,
    SE_VENUS as i32,
    SE_MARS as i32,
    SE_JUPITER as i32,
    SE_SATURN as i32,
    SE_URANUS as i32,
    SE_NEPTUNE as i32,
    SE_PLUTO as i32,
    SE_MEAN_NODE as i32,
    SE_TRUE_NODE as i32,
];

#[test]
fn parity_across_epochs_and_ayanamshas_vs_swiss_ephemeris() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let modes = [
        Ayanamsha::Lahiri,
        Ayanamsha::FaganBradley,
        Ayanamsha::Raman,
        Ayanamsha::Krishnamurti,
        Ayanamsha::TrueChitrapaksha,
        Ayanamsha::TrueRevati,
        Ayanamsha::TruePushya,
        Ayanamsha::Cochrane,
    ];

    for ayan in &modes {
        let mut cfg = SiderealConfig::from_preset(SiderealPreset::SwissEphDefault, ayan.clone());
        cfg.backend = ExecutionBackend::SwissEphCompat;
        // SwissEph sidereal planet calculations inherently set SEFLG_NONUT:
        // verify calculate_planets_sidereal in SwissEphCompat mode matches direct swe_calc_ut to 0.
        for &(label, jd) in PARITY_EPOCHS {
            // Note: 5000 BCE with TrueChitrapaksha may require Vondrak (-200k..200k OK):
            let res = calculate_planets_sidereal(JulianDate::from_f64(jd), CORPUS_BODIES, &cfg)
                .expect("planets sidereal");

            let _guard = ScopedSweStateGuard::enter(SweModelTuple::default(), ayan.swe_id(), 0.0, 0.0);
            let mut serr = [0 as c_char; 256];
            let iflag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL | SEFLG_NONUT) as i32;

            for (body_id, state) in res {
                let mut ref_xx = [0.0f64; 6];
                let rc = unsafe {
                    swe_calc_ut(jd, body_id, iflag, ref_xx.as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(rc >= 0, "swe_calc_ut failed at {label} body {body_id}");
                let dlon = signed_angle_diff_rad(state.position.longitude, ref_xx[0] * DEG_TO_RAD)
                    .abs()
                    * RAD_TO_ARCSEC;
                let dlat = (state.position.latitude - ref_xx[1] * DEG_TO_RAD).abs() * RAD_TO_ARCSEC;
                let ddist = (state.position.distance - ref_xx[2]).abs();
                let dvlon =
                    (state.lon_speed - ref_xx[3] * DEG_TO_RAD).abs() * RAD_TO_ARCSEC;
                let dvlat =
                    (state.lat_speed - ref_xx[4] * DEG_TO_RAD).abs() * RAD_TO_ARCSEC;
                assert!(dlon < 1e-6, "{} {label} body {body_id} dlon={dlon}\"", ayan.canonical_key());
                assert!(dlat < 1e-6, "{} {label} body {body_id} dlat={dlat}\"", ayan.canonical_key());
                assert!(ddist < 1e-12);
                assert!(dvlon < 1e-6);
                assert!(dvlat < 1e-6);
            }
        }
    }
}

#[test]
fn native_rust_matrix_matches_swisseph_invariable_and_fixed_epoch_modes() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let epochs = [1950.0, 2000.0, 2026.5, 2050.0, 1000.0];

    // 1) Solar-System Invariable Plane (SE_SIDBIT_SSY_PLANE) across epochs:
    for yr in epochs {
        let jd = JulianDate::from_julian_year(yr);
        let mut native_cfg = SiderealConfig::from_preset(
            SiderealPreset::SolarSystemInvariablePlane,
            Ayanamsha::FaganBradley,
        );
        native_cfg.backend = ExecutionBackend::NativeRustMatrix;

        let native = calculate_planets_sidereal(jd, &CORPUS_BODIES[0..10], &native_cfg).unwrap();

        let _guard = ScopedSweStateGuard::enter(
            SweModelTuple::default(),
            (SE_SIDM_FAGAN_BRADLEY | SE_SIDBIT_SSY_PLANE) as i32,
            0.0,
            0.0,
        );
        let mut serr = [0 as c_char; 256];
        let iflag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL) as i32;
        for (body_id, state) in native {
            let mut ref_xx = [0.0f64; 6];
            let rc = unsafe {
                swe_calc_ut(jd.to_f64(), body_id, iflag, ref_xx.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert!(rc >= 0);
            let dlon_arcsec =
                signed_angle_diff_rad(state.position.longitude, ref_xx[0] * DEG_TO_RAD).abs()
                    * RAD_TO_ARCSEC;
            let dlat_arcsec =
                (state.position.latitude - ref_xx[1] * DEG_TO_RAD).abs() * RAD_TO_ARCSEC;
            // Tolerance 0.05 arcsec accounts only for sub-mas obliquity/deltaT interpolation differences:
            assert!(
                dlon_arcsec < 0.05 && dlat_arcsec < 0.05,
                "Invariable parity yr={yr} body={body_id}: dlon={dlon_arcsec}\", dlat={dlat_arcsec}\""
            );
        }
    }

    // 2) Fixed-Epoch Projection (SE_SIDM_LAHIRI | SE_SIDBIT_ECL_T0 on Lahiri's epoch JD 2435553.5):
    let lahiri_t0 = JulianDate::from_f64(2435553.5);
    let mut t0_cfg = SiderealConfig {
        precession: PrecessionModel::Vondrak2011,
        nutation: NutationModel::None,
        frame_bias: crate::sidereal::FrameBiasModel::Iau2006,
        ayanamsha: Ayanamsha::Lahiri,
        frame: crate::sidereal::ReferenceFrame::FixedEpoch(lahiri_t0),
        projection: ProjectionMethod::ReferenceEpochProjection,
        time_scale: crate::sidereal::TimeScale::Ut,
        backend: ExecutionBackend::NativeRustMatrix,
        allow_extrapolated_epochs: true,
        preset_name: None,
    };
    let jd = JulianDate::from_f64(2460500.5);
    let native = calculate_planets_sidereal(jd, &CORPUS_BODIES[0..10], &t0_cfg).unwrap();

    let _guard = ScopedSweStateGuard::enter(
        SweModelTuple::default(),
        (SE_SIDM_LAHIRI | SE_SIDBIT_ECL_T0) as i32,
        0.0,
        0.0,
    );
    let mut serr = [0 as c_char; 256];
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL) as i32;
    for (body_id, state) in native {
        let mut ref_xx = [0.0f64; 6];
        unsafe { swe_calc_ut(jd.to_f64(), body_id, iflag, ref_xx.as_mut_ptr(), serr.as_mut_ptr()) };
        let dlon_arcsec =
            signed_angle_diff_rad(state.position.longitude, ref_xx[0] * DEG_TO_RAD).abs()
                * RAD_TO_ARCSEC;
        assert!(
            dlon_arcsec < 0.05,
            "FixedEpoch Lahiri t0 parity body={body_id}: dlon={dlon_arcsec}\""
        );
    }
    t0_cfg.nutation = NutationModel::Iau2000B;
}

#[test]
fn native_stellar_propagation_matches_swe_fixstar2_ut() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let epochs = [1950.0, 2000.0, 2026.5, 2050.0, 1000.0];
    let stars = [
        StellarAnchor::Spica,
        StellarAnchor::RevatiZetaPsc,
        StellarAnchor::PushyaDeltaCnc,
        StellarAnchor::GalacticCenterSgrA,
        StellarAnchor::Aldebaran,
    ];
    for yr in epochs {
        let jd = JulianDate::from_julian_year(yr);
        let jd_tt = jd.ut_to_tt();
        for star in &stars {
            let rust_pos = star
                .ecliptic_position_at(jd_tt, &PrecessionModel::Vondrak2011, NutationModel::None)
                .unwrap();
            let c_pos = star
                .swe_reference_ecliptic_position(jd, &PrecessionModel::Vondrak2011, NutationModel::None)
                .unwrap();
            let sep_arcsec = rust_pos.angular_separation(c_pos) * RAD_TO_ARCSEC;
            // Geometric ICRS space-motion vs swe_fixstar2_ut(SEFLG_TRUEPOS) agrees well under 0.1":
            assert!(
                sep_arcsec < 0.1,
                "Star {} @ {yr} sep={sep_arcsec}\"",
                star.catalog_entry().key
            );
        }
    }
}

#[test]
fn calculate_ayanamsha_matches_swe_get_ayanamsa_ex_ut() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let jd = JulianDate::from_f64(2460100.5);
    for (key, swe_id) in [("lahiri", 1), ("fagan", 0), ("raman", 3), ("krishnamurti", 5)] {
        let mut cfg = SiderealConfig::from_short_spec(key).unwrap();
        cfg.nutation = NutationModel::Iau2000B;
        let rust_rad = calculate_ayanamsha(jd, &cfg).unwrap();

        let _guard = ScopedSweStateGuard::enter(SweModelTuple::default(), swe_id, 0.0, 0.0);
        let mut aya_deg = 0.0;
        let mut serr = [0 as c_char; 256];
        unsafe {
            swe_get_ayanamsa_ex_ut(jd.to_f64(), SEFLG_SWIEPH as i32, &mut aya_deg, serr.as_mut_ptr())
        };
        assert!((rust_rad - aya_deg * DEG_TO_RAD).abs() < 1e-12);
    }
}
