use crate::sidereal::frames::{ReferenceFrame, RotationMatrix3};
use crate::sidereal::invariable::{
    compute_instantaneous_invariable_plane, fixed_invariable_orientation,
    INVARIABLE_INCL_E2000_RAD, INVARIABLE_NODE_E2000_RAD,
};
use crate::sidereal::models::{CartesianPosition, JulianDate, DEG_TO_RAD, RAD_TO_ARCSEC, RAD_TO_DEG};
use crate::sidereal::nutation::NutationModel;
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::FrameBiasModel;
use crate::sidereal::transforms::cartesian_to_spherical;

#[test]
fn iau2006_fukushima_williams_and_obliquity_match_p03_and_swe_c() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    // At J2000.0, P03 obliquity must be exactly 84381.406 arcseconds:
    let eps_j2k = PrecessionModel::Iau2006.mean_obliquity_rad(JulianDate::j2000()) * RAD_TO_ARCSEC;
    assert!((eps_j2k - 84381.406).abs() < 1e-12, "eps0 = {eps_j2k}");

    // Canonical test epoch ~2007-04-05 12:00 TT (JD 2454196.000754444444444):
    let date_tt = JulianDate::new(2454196.0, 0.000754444444444);
    let (gamb, phib, psib, epsa) =
        PrecessionModel::Iau2006.fukushima_williams_angles(date_tt, FrameBiasModel::Iau2006);

    // Check matrix identity M = R_x(-epsa) * R_z(-psib) * R_x(phib) * R_z(gamb) == P * B:
    let m_fw = RotationMatrix3::rot_x(-epsa)
        .mul_mat(&RotationMatrix3::rot_z(-psib))
        .mul_mat(&RotationMatrix3::rot_x(phib))
        .mul_mat(&RotationMatrix3::rot_z(gamb));
    let m_pb = PrecessionModel::Iau2006
        .matrix_j2000_to_date_equatorial(date_tt)
        .mul_mat(&PrecessionModel::frame_bias_gcrs_to_j2000(
            FrameBiasModel::Iau2006,
        ));

    for i in 0..3 {
        for j in 0..3 {
            let diff = (m_fw.elements[i][j] - m_pb.elements[i][j]).abs();
            assert!(
                diff < 1e-14,
                "FW vs P*B mismatch at [{i}][{j}]: {diff:.3e}"
            );
        }
    }

    // Check agreement against legacy ephemeris C `swi_precess` for IAU2006, IAU1976, Laskar1986:
    let test_epochs = [1900.0, 1950.0, 2007.26, 2050.0, 2100.0];
    for model in [
        PrecessionModel::Iau2006,
        PrecessionModel::Iau2000,
        PrecessionModel::LegacyIau1976,
        PrecessionModel::Laskar1986,
        PrecessionModel::Vondrak2011,
    ] {
        for yr in test_epochs {
            let jd = JulianDate::from_julian_year(yr);
            let rust_m = model.matrix_j2000_to_date_equatorial(jd);
            let c_m = model
                .swe_j2000_to_date_matrix_via_c(jd)
                .expect("built-in model has C matrix");
            for i in 0..3 {
                for j in 0..3 {
                    let d = (rust_m.elements[i][j] - c_m.elements[i][j]).abs();
                    assert!(
                        d < 1e-12,
                        "Model {:?} @ {yr} matrix[{i}][{j}] rust vs C diff {d:.3e}",
                        model.metadata().id
                    );
                }
            }
        }
    }
}

#[test]
fn iau2006_2000a_nutation_applies_p03_and_matches_astronomical_magnitude() {
    let date_tt = JulianDate::new(2454196.0, 0.000754444444444);
    let ang_06 = NutationModel::Iau2000A.evaluate(date_tt, &PrecessionModel::Iau2006);
    let ang_00 = NutationModel::Iau2000A.evaluate(date_tt, &PrecessionModel::Iau2000);
    assert!(ang_06.p03_adjusted);
    assert!(!ang_00.p03_adjusted);
    // Physical nutation is within ±20" and P03 difference is microarcsecond-level (~10-50 uas):
    assert!(ang_06.delta_psi_rad.abs() * RAD_TO_ARCSEC < 20.0);
    assert!(ang_06.delta_eps_rad.abs() * RAD_TO_ARCSEC < 12.0);
    let p03_diff_arcsec = (ang_06.delta_psi_rad - ang_00.delta_psi_rad).abs() * RAD_TO_ARCSEC;
    assert!(
        p03_diff_arcsec > 1e-6 && p03_diff_arcsec < 0.001,
        "Expected P03 diff ~1-100 uas, got {p03_diff_arcsec}\" "
    );
}

#[test]
fn galactic_north_pole_maps_to_plus_90_latitude() {
    let ngp_ra = 192.8594812065348 * DEG_TO_RAD;
    let ngp_dec = 27.12825118085622 * DEG_TO_RAD;
    let v_ngp = CartesianPosition {
        x: ngp_dec.cos() * ngp_ra.cos(),
        y: ngp_dec.cos() * ngp_ra.sin(),
        z: ngp_dec.sin(),
    };
    let gal = ReferenceFrame::j2000_equatorial_to_galactic_matrix().mul_vec(v_ngp);
    assert!(gal.x.abs() < 1e-13);
    assert!(gal.y.abs() < 1e-13);
    assert!((gal.z - 1.0).abs() < 1e-13);

    // North Celestial Pole (0, 0, 1) must have Galactic longitude l_NCP = 122.93191857°:
    let ncp_gal = ReferenceFrame::j2000_equatorial_to_galactic_matrix().mul_vec(CartesianPosition {
        x: 0.0,
        y: 0.0,
        z: 1.0,
    });
    let sph = cartesian_to_spherical(ncp_gal).unwrap();
    let l_deg = sph.longitude * RAD_TO_DEG;
    assert!(
        (l_deg - 122.93191857).abs() < 1e-8,
        "l_NCP = {l_deg}, expected 122.93191857"
    );
}

#[test]
fn solar_system_fixed_and_instantaneous_invariable_planes_agree_closely() {
    let jd_ut = JulianDate::from_f64(2460000.5);
    let fixed_orient = fixed_invariable_orientation(
        JulianDate::j2000(),
        0.0,
        &PrecessionModel::Vondrak2011,
    );
    assert!(!fixed_orient.is_experimental_instantaneous);
    assert!((fixed_orient.node_e2000_deg - INVARIABLE_NODE_E2000_RAD * RAD_TO_DEG).abs() < 1e-12);
    assert!((fixed_orient.inclination_e2000_deg - INVARIABLE_INCL_E2000_RAD * RAD_TO_DEG).abs() < 1e-12);

    let (_mat, inst_orient) = compute_instantaneous_invariable_plane(
        jd_ut,
        JulianDate::j2000(),
        0.0,
        &PrecessionModel::Vondrak2011,
    )
    .expect("instantaneous DE441 angular momentum plane");
    assert!(inst_orient.is_experimental_instantaneous);
    assert!(inst_orient.bodies_included.len() >= 10);
    // Dynamical planetary angular-momentum pole (Jupiter+Saturn+Uranus+Neptune+inner)
    // matches Souami & Souchay (2012) to within a few hundredths of a degree:
    assert!(
        (inst_orient.inclination_e2000_deg - fixed_orient.inclination_e2000_deg).abs() < 0.05,
        "inst incl {} vs fixed {}",
        inst_orient.inclination_e2000_deg,
        fixed_orient.inclination_e2000_deg
    );
    assert!(
        (inst_orient.node_e2000_deg - fixed_orient.node_e2000_deg).abs() < 0.5,
        "inst node {} vs fixed {}",
        inst_orient.node_e2000_deg,
        fixed_orient.node_e2000_deg
    );
}
