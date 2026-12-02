#![allow(clippy::approx_constant)] // published series coefficients / sample angles, not truncated π
use crate::sidereal::frames::{CustomReferenceFrame, ReferenceFrame, RotationMatrix3};
use crate::sidereal::models::{
    CartesianPosition, CartesianState, JulianDate, SphericalPosition, SphericalState, DEG_TO_RAD,
};
use crate::sidereal::transforms::{
    cartesian_state_to_spherical, cartesian_to_spherical, spherical_state_to_cartesian,
    spherical_to_cartesian,
};
use crate::sidereal::{
    calculate_sidereal_batch, calculate_sidereal_into, clear_tls_transform_cache,
    transform_frame_with_models, Ayanamsha, FrameBiasModel, NutationModel, PrecessionModel,
    SiderealConfig, SiderealPreset,
};

#[test]
fn rotation_matrices_are_properly_orthogonal() {
    let angles = [-2.7, -0.41, 0.0, 0.123456789, 1.57, 3.14159];
    for &a in &angles {
        for r in [
            RotationMatrix3::rot_x(a),
            RotationMatrix3::rot_y(a),
            RotationMatrix3::rot_z(a),
        ] {
            assert!(
                r.orthogonality_error() < 1e-15,
                "orthogonality error {} too large at {a}",
                r.orthogonality_error()
            );
            assert!((r.determinant() - 1.0).abs() < 1e-15);
            let inv = r.inverse_orthogonal().expect("valid orthogonal inverse");
            let prod = r.mul_mat(&inv);
            for i in 0..3 {
                for j in 0..3 {
                    let expected = if i == j { 1.0 } else { 0.0 };
                    assert!((prod.elements[i][j] - expected).abs() < 1e-15);
                }
            }
        }
    }
}

#[test]
fn spherical_cartesian_position_and_velocity_roundtrip() {
    let cases = [
        (0.0, 0.0, 1.0, 0.017, 0.001, -0.0002),
        (123.456, 21.8, 5.204, -0.083, 0.012, 0.0031),
        (359.999, -66.5, 30.1, 0.005, -0.004, 0.0001),
        (240.0, 0.0, 0.99, 0.9856, 0.0, 0.0),
    ];
    for (lon_deg, lat_deg, dist, vlon_deg, vlat_deg, vdist) in cases {
        let orig =
            SphericalState::from_degrees(lon_deg, lat_deg, dist, vlon_deg, vlat_deg, vdist)
                .unwrap();
        let cart: CartesianState = spherical_state_to_cartesian(orig);
        let back = cartesian_state_to_spherical(cart).unwrap();

        let dlon = crate::sidereal::signed_angle_diff_rad(back.position.longitude, orig.position.longitude);
        assert!(dlon.abs() < 1e-13, "lon err {dlon:.3e}");
        assert!((back.position.latitude - orig.position.latitude).abs() < 1e-13);
        assert!((back.position.distance - orig.position.distance).abs() < 1e-13);
        assert!((back.lon_speed - orig.lon_speed).abs() < 1e-13);
        assert!((back.lat_speed - orig.lat_speed).abs() < 1e-13);
        assert!((back.dist_speed - orig.dist_speed).abs() < 1e-13);
    }

    // Pure position helper check:
    let p = SphericalPosition::from_degrees(211.7, -4.3, 1.52).unwrap();
    let c: CartesianPosition = spherical_to_cartesian(p);
    let back_p = cartesian_to_spherical(c).unwrap();
    assert!(p.angular_separation(back_p) < 1e-14);
}

#[test]
fn frame_roundtrip_a_to_b_to_a_across_all_reference_frames() {
    let date = JulianDate::from_f64(2460500.25); // 2024
    let v_start = CartesianPosition {
        x: 0.6123,
        y: -0.7891,
        z: 0.2456,
    };

    let frames = [
        ReferenceFrame::EclipticOfDate,
        ReferenceFrame::MeanEclipticOfDate,
        ReferenceFrame::J2000,
        ReferenceFrame::B1950,
        ReferenceFrame::FixedEpoch(JulianDate::from_f64(2435553.5)),
        ReferenceFrame::SolarSystemInvariable,
        ReferenceFrame::Galactic,
        ReferenceFrame::Custom(CustomReferenceFrame {
            name: "Eris Orbital Plane".to_string(),
            ascending_node_rad: 35.95 * DEG_TO_RAD,
            inclination_rad: 44.04 * DEG_TO_RAD,
            argument_offset_rad: 151.6 * DEG_TO_RAD,
        }),
    ];

    for a in &frames {
        for b in &frames {
            let mid = transform_frame_with_models(
                &v_start,
                date,
                a.clone(),
                b.clone(),
                &PrecessionModel::Iau2006,
                NutationModel::Iau2000A,
                FrameBiasModel::Iau2006,
            )
            .expect("A -> B");
            let back = transform_frame_with_models(
                &mid,
                date,
                b.clone(),
                a.clone(),
                &PrecessionModel::Iau2006,
                NutationModel::Iau2000A,
                FrameBiasModel::Iau2006,
            )
            .expect("B -> A");
            let err = ((back.x - v_start.x).powi(2)
                + (back.y - v_start.y).powi(2)
                + (back.z - v_start.z).powi(2))
            .sqrt();
            assert!(
                err < 1e-12,
                "Round-trip {a:?} <-> {b:?} error {err:.3e} exceeded 1e-12"
            );
        }
    }
}

#[test]
fn batch_and_zero_alloc_into_match_single_calculation() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    clear_tls_transform_cache();
    let date = JulianDate::from_f64(2458849.5);
    let cfg = SiderealConfig::from_preset(
        SiderealPreset::SolarSystemInvariablePlane,
        Ayanamsha::FaganBradley,
    );
    let inputs: Vec<SphericalPosition> = (0..5000)
        .map(|i| {
            SphericalPosition::from_degrees((i as f64) * 0.072, ((i % 30) as f64 - 15.0) * 0.4, 1.2)
                .unwrap()
        })
        .collect();
    let batch = calculate_sidereal_batch(&inputs, date, &cfg).unwrap();
    let mut into_buf = vec![inputs[0]; inputs.len()];
    calculate_sidereal_into(&inputs, &mut into_buf, date, &cfg).unwrap();
    assert_eq!(batch.len(), into_buf.len());
    for (a, b) in batch.iter().zip(into_buf.iter()) {
        assert!(a.angular_separation(*b) < 1e-15);
    }
}
