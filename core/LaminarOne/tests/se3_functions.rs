//! The functions added for Swiss Ephemeris 3.01.01 parity. Expected values: calls of the reference
//! library (black box) unless a line names another source.

use laminar_one::compat::*;
use laminar_one::heliacal::*;
use laminar_one::housepos::*;
use laminar_one::local_eclipse::*;
use laminar_one::orbit::*;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr::null_mut;

const EPHE: i32 = 2;
const T: f64 = 2_451_545.0;
const ZURICH: [f64; 3] = [8.55, 47.37, 400.0];

fn near(got: f64, want: f64, tolerance: f64) {
    assert!((got - want).abs() <= tolerance, "got {got}, expected {want} within {tolerance}");
}

fn star_buf(name: &str) -> [c_char; 256] {
    let mut b = [0; 256];
    for (d, s) in b.iter_mut().zip(name.bytes()) {
        *d = s as c_char;
    }
    b
}

#[test]
fn bright_stars_are_found_by_name_and_designation() {
    for (name, mag) in [
        ("Rigel", 0.1), ("Capella", 0.1), ("Procyon", 0.4), ("Betelgeuse", 0.5), ("Achernar", 0.5),
        ("Altair", 0.8), ("Pollux", 1.1), ("Castor", 1.6), ("Deneb", 1.3), ("Canopus", -0.7), (",beOri", 0.1),
    ] {
        let (mut buf, mut got) = (star_buf(name), 0.0);
        assert_eq!(unsafe { swe_fixstar2_mag(buf.as_mut_ptr(), &mut got, null_mut()) }, 0, "{name}");
        near(got, mag, 0.35);
    }
    // Rigel at J2000, Hipparcos catalogue: RA 78.634467, Dec -8.201638.
    let (mut buf, mut x) = (star_buf("Rigel"), [0.0; 6]);
    let j2000_icrs_mean = EPHE | 32 | 64 | 2048 | 16 | 512 | 1024;
    assert!(unsafe { swe_fixstar_ut(buf.as_mut_ptr(), T, j2000_icrs_mean, x.as_mut_ptr(), null_mut()) } >= 0);
    near(x[0], 78.634_467, 2e-5);
    near(x[1], -8.201_638, 2e-5);
    let mut unknown = star_buf("nosuchstar");
    assert_eq!(unsafe { swe_fixstar_ut(unknown.as_mut_ptr(), T, EPHE, x.as_mut_ptr(), null_mut()) }, -1);
}

#[test]
fn helpers_crossings_and_planet_centred_positions() {
    near(swe_degnorm(-30.0), 330.0, 1e-12);
    near(swe_difdeg2n(10.0, 350.0), 20.0, 1e-12);
    near(swe_deg_midp(350.0, 10.0), 0.0, 1e-9);
    assert_eq!(swe_day_of_week(T), 5); // 1 January 2000 was a Saturday; Monday is 0
    let name = unsafe { CStr::from_ptr(swe_house_name(b'K' as i32)) };
    assert_eq!(name.to_str().unwrap(), "Koch");
    let mut e = 0.0;
    assert!(unsafe { swe_time_equ(T, &mut e, null_mut()) } >= 0);
    near(e * 1440.0, -3.28525, 1e-4);
    near(unsafe { swe_solcross_ut(0.0, T, EPHE, null_mut()) }, 2_451_623.816_142, 2e-6);
    near(unsafe { swe_mooncross_ut(0.0, T, EPHE, null_mut()) }, 2_451_556.283_593, 2e-6);
    let mut x = [0.0; 6];
    assert!(unsafe { swe_calc_pctr(T, 3, 4, EPHE | 512, x.as_mut_ptr(), null_mut()) } >= 0);
    near(x[0], 180.507_008, 2e-6);
    near(x[2], 2.110_464, 2e-6);
}

#[test]
fn osculating_orbit_of_mars() {
    let mut d = [0.0; 50];
    assert!(unsafe { swe_get_orbital_elements(T, 4, EPHE, d.as_mut_ptr(), null_mut()) } >= 0);
    for (got, want) in d.iter().zip([1.523_679, 0.093_315, 1.849_887, 49.561_892, 286.537_498, 336.099_391, 19.356_481]) {
        near(*got, want, 3e-5);
    }
}

#[test]
fn eclipses_and_an_occultation_at_zurich() {
    let (mut t, mut a) = ([0.0; 10], [0.0; 20]);
    let rc = unsafe {
        swe_sol_eclipse_when_loc(T - 200.0, EPHE, ZURICH.as_ptr(), t.as_mut_ptr(), a.as_mut_ptr(), 0, null_mut())
    };
    assert_eq!(rc, 5008); // partial, all of it visible
    near(t[0], 2_451_401.939_73, 2e-5);
    near(t[1], 2_451_401.883_05, 2e-5);
    near(t[4], 2_451_401.997_93, 2e-5);
    near(a[0], 0.972_95, 1e-4);
    assert_eq!((a[9], a[10]), (145.0, 21.0)); // Saros series and member

    let rc = unsafe {
        swe_lun_eclipse_when_loc(T, EPHE, ZURICH.as_ptr(), t.as_mut_ptr(), a.as_mut_ptr(), 0, null_mut())
    };
    assert_eq!(rc, 16_260);
    near(t[0], 2_451_564.696_88, 2e-5);
    near(a[0], 1.324_87, 1e-3);

    let mut star = star_buf("Aldebaran");
    let rc = unsafe {
        swe_lun_occult_when_loc(
            T, -1, star.as_mut_ptr(), EPHE, ZURICH.as_ptr(), t.as_mut_ptr(), a.as_mut_ptr(), 0, null_mut(),
        )
    };
    assert_eq!(rc, 32_644);
    near(t[0], 2_457_270.738_09, 2e-5);
    near(t[1], 2_457_270.710_96, 2e-5);
}

#[test]
fn house_positions_in_every_system() {
    let want = [
        ('P', 11.23282), ('K', 11.009988), ('O', 11.457684), ('R', 11.10384), ('C', 11.457454), ('A', 11.321529),
        ('T', 11.250761), ('B', 11.50263), ('M', 11.639649), ('U', 11.163), ('X', 11.710121), ('H', 12.771387),
        ('G', 6.301539), ('S', 11.957684), ('Y', 11.16767), ('J', 10.978572),
    ];
    let body = [100.0, 5.0];
    for (h, pos) in want {
        near(unsafe { swe_house_pos(50.0, 47.0, 23.44, h as i32, body.as_ptr() as *mut f64, null_mut()) }, pos, 2e-6);
    }
    let mut sector = 0.0;
    let rc = unsafe {
        swe_gauquelin_sector(T, 4, null_mut(), EPHE, 0, ZURICH.as_ptr(), 0.0, 0.0, &mut sector, null_mut())
    };
    assert_eq!(rc, 0);
    near(sector, 5.035_97, 2e-5);
}

#[test]
fn visibility_and_heliacal_events() {
    let (dgeo, datm, dobs) = ([8.0, 47.0, 900.0], [1000.0, 10.0, 20.0, 0.15], [21.0, 1.0, 0.0, 0.0, 0.0, 0.0]);
    let event = |name: &str, kind: i32, lat: f64| {
        let (name, mut d) = (CString::new(name).unwrap(), [0.0; 50]);
        let dgeo = [dgeo[0], lat, dgeo[2]];
        let rc = unsafe {
            swe_heliacal_ut(
                2_454_466.5, dgeo.as_ptr(), datm.as_ptr(), dobs.as_ptr(), name.as_ptr(), kind, EPHE, d.as_mut_ptr(),
                null_mut(),
            )
        };
        (rc, d)
    };
    // The manual's example: Venus rises heliacally on 2009-03-23 (the reference library says the 24th,
    // though its own swe_vis_limit_mag shows her on the 23rd).
    let (rc, d) = event("venus", 1, 47.0);
    assert_eq!(rc, 0);
    near(d[0], 2_454_913.707, 0.02);
    for (name, kind, best) in [("venus", 2, 2_454_916.261_4), ("moon", 3, 2_454_475.196_2), ("Sirius", 1, 2_454_695.662_3)] {
        let (rc, d) = event(name, kind, 47.0);
        assert_eq!(rc, 0, "{name}");
        near(d[1], best, 0.002);
        assert!(d[0] <= d[1] && d[1] <= d[2]);
    }
    assert_eq!(event("mars", 3, 47.0).0, -1); // no evening first for an outer planet
    assert_eq!(event("sun", 1, 47.0).0, -1);
    assert_eq!(event("venus", 1, 66.5).0, -1); // the Sun does not rise every day there

    let (site, air, eye) = ([10.0, 45.0, 0.0], [1013.25, 15.0, 40.0, 0.0], [36.0, 1.0, 0.0, 0.0, 0.0, 0.0]);
    let (vega, mut d) = (CString::new("Vega").unwrap(), [0.0; 50]);
    let rc = unsafe {
        swe_vis_limit_mag(
            2_455_000.5, site.as_ptr(), air.as_ptr(), eye.as_ptr(), vega.as_ptr(), EPHE, d.as_mut_ptr(), null_mut(),
        )
    };
    assert_eq!(rc, 1); // night vision
    near(d[0], 6.3718, 0.02);
    near(d[7], 0.03, 0.01);

    let clear = [1013.25, 15.0, 40.0, 0.2];
    let place = [0.0, 45.0, 0.0];
    let rc = unsafe {
        swe_topo_arcus_visionis(
            2_455_000.5, place.as_ptr(), clear.as_ptr(), eye.as_ptr(), EPHE, 1.0, 90.0, 4.0, 100.0, 0.0, -90.0,
            d.as_mut_ptr(), null_mut(),
        )
    };
    assert_eq!(rc, 0);
    near(d[0], 14.5085, 0.01);
}
