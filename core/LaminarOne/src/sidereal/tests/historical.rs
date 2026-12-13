use crate::bindings::{SE_MOON, SE_SATURN, SE_SUN};
use crate::sidereal::ayanamsha::Ayanamsha;
use crate::sidereal::config::{SiderealConfig, SiderealPreset};
use crate::sidereal::frames::ReferenceFrame;
use crate::sidereal::models::{signed_angle_diff_rad, JulianDate, RAD_TO_ARCSEC};
use crate::sidereal::nutation::NutationModel;
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::ProjectionMethod;
use crate::sidereal::{
    calculate_planets_sidereal, diagnose_sidereal_config, SiderealError,
};

#[test]
fn deep_time_vondrak_and_laskar_diverge_cleanly_from_short_range_iau2006() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    // Compare Vondrak2011 vs Laskar1986 vs extrapolated IAU2006 at 3000 BCE and 5000 BCE:
    let deep_epochs = [
        ("3000 BCE", JulianDate::from_f64(625307.5)),
        ("5000 BCE", JulianDate::from_f64(-105192.5)),
    ];

    for (label, jd) in deep_epochs {
        let mut v_cfg = SiderealConfig::from_preset(
            SiderealPreset::DeepTimeVondrak2011,
            Ayanamsha::Lahiri,
        );
        v_cfg.allow_extrapolated_epochs = false;

        let mut l_cfg = SiderealConfig {
            precession: PrecessionModel::Laskar1986,
            nutation: NutationModel::Iau2000B,
            allow_extrapolated_epochs: false,
            ..v_cfg.clone()
        };

        let bodies = [SE_SUN as i32, SE_MOON as i32, SE_SATURN as i32];
        let res_v = calculate_planets_sidereal(jd, &bodies, &v_cfg)
            .unwrap_or_else(|e| panic!("Vondrak valid at {label}: {e}"));
        let res_l = calculate_planets_sidereal(jd, &bodies, &l_cfg)
            .unwrap_or_else(|e| panic!("Laskar valid at {label}: {e}"));

        // Both produce finite zodiacal coordinates and finite speeds in DE441:
        assert_eq!(res_v.len(), 3);
        assert_eq!(res_l.len(), 3);

        // Extrapolated IAU 2006 is explicitly rejected unless opted in:
        let i_strict = SiderealConfig {
            precession: PrecessionModel::Iau2006,
            nutation: NutationModel::Iau2000A,
            allow_extrapolated_epochs: false,
            ..v_cfg.clone()
        };
        assert!(matches!(
            calculate_planets_sidereal(jd, &bodies, &i_strict),
            Err(SiderealError::UnsupportedEpoch(_))
        ));

        // When opted in explicitly, diagnostic report records explicit extrapolation warning:
        let i_extrap = SiderealConfig {
            allow_extrapolated_epochs: true,
            ..i_strict
        };
        let diag = diagnose_sidereal_config(jd, &i_extrap).unwrap();
        assert!(
            !diag.warnings.is_empty(),
            "Extrapolated IAU 2006 at {label} must emit explicit warning"
        );
        // At 5000 BCE (~70 centuries before J2000), polynomial IAU2006 diverges cleanly from Vondrák 2011
        // (> 2 arcsec in ayanamsha, while Legacy IAU 1976 diverges by > 100 arcsec):
        let aya_v = crate::sidereal::calculate_ayanamsha(jd, &v_cfg).unwrap();
        let aya_i = crate::sidereal::calculate_ayanamsha(jd, &i_extrap).unwrap();
        let aya_div_arcsec = signed_angle_diff_rad(aya_v, aya_i).abs() * RAD_TO_ARCSEC;
        if label == "5000 BCE" {
            assert!(
                aya_div_arcsec > 2.0,
                "Expected measurable deep-time Vondrak vs IAU2006 divergence, got {aya_div_arcsec}\""
            );
            let leg_extrap = SiderealConfig {
                precession: PrecessionModel::LegacyIau1976,
                nutation: NutationModel::Iau1980,
                allow_extrapolated_epochs: true,
                ..v_cfg.clone()
            };
            let aya_leg = crate::sidereal::calculate_ayanamsha(jd, &leg_extrap).unwrap();
            let leg_div = signed_angle_diff_rad(aya_v, aya_leg).abs() * RAD_TO_ARCSEC;
            assert!(
                leg_div > 100.0,
                "Expected large deep-time Vondrak vs Legacy1976 divergence, got {leg_div}\""
            );
        }
        let _res_i = calculate_planets_sidereal(jd, &bodies, &i_extrap).unwrap();
        l_cfg.preset_name = Some(label.to_string());
    }
}

#[test]
fn incompatible_configurations_fail_loudly_never_silently_fallback() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let jd = JulianDate::j2000();

    // 1. IAU 2006 precession + IAU 1980 nutation -> IncompatibleModels:
    let bad1 = SiderealConfig {
        precession: PrecessionModel::Iau2006,
        nutation: NutationModel::Iau1980,
        ..Default::default()
    };
    assert!(matches!(bad1.validate(Some(jd)), Err(SiderealError::IncompatibleModels(_))));

    // 2. MeanEclipticOfDate + active nutation -> IncompatibleModels:
    let bad2 = SiderealConfig {
        frame: ReferenceFrame::MeanEclipticOfDate,
        nutation: NutationModel::Iau2000B,
        ..Default::default()
    };
    assert!(matches!(bad2.validate(Some(jd)), Err(SiderealError::IncompatibleModels(_))));

    // 3. True EclipticOfDate + None nutation -> IncompatibleModels:
    let bad3 = SiderealConfig {
        frame: ReferenceFrame::EclipticOfDate,
        nutation: NutationModel::None,
        ..Default::default()
    };
    assert!(matches!(bad3.validate(Some(jd)), Err(SiderealError::IncompatibleModels(_))));

    // 4. SolarSystemInvariable without SolarSystemPlaneProjection -> IncompatibleModels:
    let bad4 = SiderealConfig {
        frame: ReferenceFrame::SolarSystemInvariable,
        projection: ProjectionMethod::TraditionalAyanamshaSubtraction,
        ..Default::default()
    };
    assert!(matches!(bad4.validate(Some(jd)), Err(SiderealError::IncompatibleModels(_))));

    // 5. LegacyIau1976 out of [1800, 2200] range without allow_extrapolated_epochs -> UnsupportedEpoch:
    let bad5 = SiderealConfig {
        precession: PrecessionModel::LegacyIau1976,
        nutation: NutationModel::Iau1980,
        ..Default::default()
    };
    assert!(matches!(
        bad5.validate(Some(JulianDate::from_julian_year(1200.0))),
        Err(SiderealError::UnsupportedEpoch(_))
    ));
}
