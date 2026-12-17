//! Black-box regression checks for Swiss Ephemeris 3.01 parity.
//!
//! All tests run in one sequential function because the public `swe_*` ABI uses
//! process-wide library state (ephemeris path, sidereal mode, geographic
//! position, ΔT settings).

use laminar_one::{
    swe_calc, swe_calc_ut, swe_close, swe_deltat_ex, swe_fixstar2_ut, swe_get_ayanamsa_ex_ut, swe_get_planet_name,
    swe_houses_ex, swe_julday, swe_nod_aps_ut, swe_rise_trans, swe_set_ephe_path,
    swe_set_sid_mode, swe_set_topo, swe_sidtime, swe_sol_eclipse_when_glob, swe_utc_to_jd, SE_CALC_RISE, SE_GREG_CAL, SE_MARS, SE_MOON,
    SE_SIDM_LAHIRI, SE_SUN, SEFLG_BARYCTR, SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_J2000,
    SEFLG_NOABERR, SEFLG_NONUT, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, SEFLG_XYZ,
};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::PathBuf;

fn cstr(buf: &[c_char]) -> String {
    unsafe { CStr::from_ptr(buf.as_ptr()) }
        .to_string_lossy()
        .into_owned()
}

fn set_path(path: &str) {
    let p = CString::new(path).unwrap();
    unsafe { swe_set_ephe_path(p.as_ptr()) };
}

fn calc_ut(jd_ut: f64, ipl: i32, flags: u32) -> (i32, [f64; 6], String) {
    let mut xx = [0.0f64; 6];
    let mut err = [0 as c_char; 512];
    let rc = unsafe {
        swe_calc_ut(
            jd_ut,
            ipl,
            flags as i32,
            xx.as_mut_ptr(),
            err.as_mut_ptr(),
        )
    };
    (rc, xx, cstr(&err))
}

fn calc_et(jd_et: f64, ipl: i32, flags: u32) -> (i32, [f64; 6], String) {
    let mut xx = [0.0f64; 6];
    let mut err = [0 as c_char; 512];
    let rc = unsafe {
        swe_calc(
            jd_et,
            ipl,
            flags as i32,
            xx.as_mut_ptr(),
            err.as_mut_ptr(),
        )
    };
    (rc, xx, cstr(&err))
}

fn assert_close(actual: f64, expected: f64, tol: f64, what: &str) {
    assert!(
        (actual - expected).abs() <= tol,
        "{what}: got {actual}, expected {expected} (tol {tol})"
    );
}

fn assert_vec_close(actual: &[f64], expected: &[f64], tol: f64, what: &str) {
    assert_eq!(actual.len(), expected.len(), "{what}: length mismatch");
    for (i, (a, e)) in actual.iter().zip(expected.iter()).enumerate() {
        assert_close(*a, *e, tol, &format!("{what}[{i}]"));
    }
}

fn unique_temp_dir(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!(
        "parabola_se3_parity_{}_{}_{}",
        tag,
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn se3_parity_regressions() {
    laminar_one::ensure_ephe_blob_mounted();
    // Clean starting state and reset anything a previous run might have left.
    unsafe {
        swe_set_sid_mode(0, 0.0, 0.0);
        swe_set_topo(0.0, 0.0, 0.0);
        swe_close();
    }
    set_path("");

    // --- Topocentric Moon speed (SE3 5-point central difference) -----------
    let jd_topo = 2_461_206.5_f64;
    unsafe { swe_set_topo(30.0, 50.0, 100.0) };
    let topo_flags = SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_TOPOCTR;
    let (rc_topo, x_topo, _) = calc_ut(jd_topo, SE_MOON as i32, topo_flags);
    assert_eq!(rc_topo, 33026);
    let ref_topo = [
        82.489_299_285_130_12,
        3.769_851_137_380_628,
        0.002_393_404_771_327_012_3,
        18.842_813_696_067_147,
        0.320_205_360_023_184_06,
        -7.704_565_558_832_137e-5,
    ];
    assert_vec_close(&x_topo[0..2], &ref_topo[0..2], 1e-4, "topo_moon_lonlat");
    assert_close(x_topo[2], ref_topo[2], 1e-8, "topo_moon_dist");
    assert_vec_close(&x_topo[3..6], &ref_topo[3..6], 1e-4, "topo_moon_speed");

    // SE3 3.01: swe_rise_trans must not overwrite the caller's geographic site.
    let mut tret = [0.0f64; 10];
    let geopos = [10.0f64, 20.0, 0.0];
    let mut rerr = [0 as c_char; 256];
    let _rc_rise = unsafe {
        swe_rise_trans(
            jd_topo,
            SE_SUN as i32,
            std::ptr::null(),
            SEFLG_SWIEPH as i32,
            SE_CALC_RISE as i32,
            geopos.as_ptr(),
            1013.25,
            15.0,
            tret.as_mut_ptr(),
            rerr.as_mut_ptr(),
        )
    };
    let (_, x_topo_after, _) = calc_ut(jd_topo, SE_MOON as i32, topo_flags);
    assert_vec_close(&x_topo_after, &x_topo, 1e-9, "topo_site_preserved");
    unsafe { swe_set_topo(0.0, 0.0, 0.0) };

    // --- Heliocentric aberration flags/values -------------------------------
    let mars_flags = SEFLG_SWIEPH | SEFLG_HELCTR | SEFLG_XYZ | SEFLG_SPEED;
    let (rc_ab, x_ab, _) = calc_ut(2_451_545.0, SE_MARS as i32, mars_flags);
    assert_eq!(rc_ab, 4874);
    let ref_ab = [
        1.390_710_054_709_864_3,
        -0.013_621_005_283_365_43,
        -0.034_470_006_641_953_98,
        0.000_673_650_234_541_807,
        0.015_188_167_884_131_253,
        0.000_301_627_349_687_313_9,
    ];
    assert_vec_close(&x_ab, &ref_ab, 1e-7, "mars_helio_aberr");
    let (rc_no, x_no, _) = calc_ut(
        2_451_545.0,
        SE_MARS as i32,
        mars_flags | SEFLG_NOABERR,
    );
    assert_eq!(rc_no, 5898);
    let ref_no = [
        1.390_710_055_280_502_3,
        -0.013_620_946_193_891_236,
        -0.034_470_006_968_731_03,
        0.000_673_649_592_214_149_3,
        0.015_188_168_326_155_45,
        0.000_301_627_376_253_771_2,
    ];
    assert_vec_close(&x_no, &ref_no, 1e-7, "mars_helio_noaberr");
    assert!((x_ab[1] - x_no[1]).abs() > 1e-8);
    let (_, x_fict_helio, _) = calc_ut(2_451_545.0, 40, mars_flags);
    assert_vec_close(
        &x_fict_helio,
        &[
            -18.514_167_406_712_14,
            -36.465_265_409_254_6,
            0.709_085_147_118_114_2,
            0.002_431_309_402_608_749_7,
            -0.001_222_856_169_076_107_3,
            -1.960_264_598_667_110_3e-5,
        ],
        1e-6,
        "fict40_helio",
    );

    // --- Equatorial horizontal houses (`H`) at the equator ------------------
    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    let rc_h = unsafe {
        swe_houses_ex(
            2_451_545.0,
            0,
            0.0,
            0.0,
            b'H' as i32,
            cusps.as_mut_ptr(),
            ascmc.as_mut_ptr(),
        )
    };
    assert_eq!(rc_h, 0);
    let ref_cusps = [
        0.0,
        0.0,
        311.019_921_856_182_1,
        291.942_372_240_512_6,
        279.611_087_800_284_57,
        266.327_569_603_154_8,
        242.021_662_098_274_93,
        180.0,
        131.019_921_856_182_12,
        111.942_372_240_512_61,
        99.611_087_800_284_57,
        86.327_569_603_154_81,
        62.021_662_098_274_93,
    ];
    assert_vec_close(&cusps[2..13], &ref_cusps[2..13], 1e-4, "houses_H_equator_cusps");
    assert_close(ascmc[0], 11.373_899_604_604_901, 1e-4, "houses_H_asc");

    // --- Sidereal node/apsis positions and speeds ---------------------------
    unsafe { swe_set_sid_mode(SE_SIDM_LAHIRI as i32, 0.0, 0.0) };
    let mut xnasc = [0.0f64; 6];
    let mut xndsc = [0.0f64; 6];
    let mut xperi = [0.0f64; 6];
    let mut xaphe = [0.0f64; 6];
    let mut nerr = [0 as c_char; 512];
    let rc_n = unsafe {
        swe_nod_aps_ut(
            2_451_545.0,
            SE_MARS as i32,
            (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL) as i32,
            2,
            xnasc.as_mut_ptr(),
            xndsc.as_mut_ptr(),
            xperi.as_mut_ptr(),
            xaphe.as_mut_ptr(),
            nerr.as_mut_ptr(),
        )
    };
    assert_eq!(rc_n, 0, "nod_aps error: {}", cstr(&nerr));
    assert_close(xnasc[0], 343.823_588_586_815_9, 1e-3, "nod_aps_sid_asc_lon");
    assert_close(xnasc[3], 0.041_654_945_807_344_586, 1e-4, "nod_aps_sid_asc_speed");
    assert_close(xperi[0], 289.460_864_099_912_1, 1e-3, "nod_aps_sid_peri_lon");
    assert_close(xperi[3], 0.401_060_483_119_923_2, 1e-4, "nod_aps_sid_peri_speed");
    unsafe { swe_set_sid_mode(0, 0.0, 0.0) };

    // --- Fixed-star radial speed and catalog name/alias semantics -----------
    let mut star_buf = [0 as c_char; 128];
    for (i, b) in b"Vega".iter().enumerate() {
        star_buf[i] = *b as c_char;
    }
    let mut sx = [0.0f64; 6];
    let mut serr = [0 as c_char; 512];
    let rc_s = unsafe {
        swe_fixstar2_ut(
            star_buf.as_mut_ptr(),
            2_451_545.0,
            (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
            sx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    assert_eq!(rc_s, 258, "fixstar err: {}", cstr(&serr));
    assert_eq!(cstr(&star_buf), "Vega,alLyr");
    assert_vec_close(
        &sx[0..2],
        &[285.300_342_429_485_6, 61.733_258_128_676_56],
        1e-5,
        "vega_lonlat",
    );
    assert_close(sx[5], -0.011_191_897_626_372_516, 1e-5, "vega_radial_speed");

    let mut gc_buf = [0 as c_char; 128];
    for (i, b) in b"Galactic Center".iter().enumerate() {
        gc_buf[i] = *b as c_char;
    }
    let rc_gc = unsafe {
        swe_fixstar2_ut(
            gc_buf.as_mut_ptr(),
            2_451_545.0,
            (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
            sx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    assert_eq!(rc_gc, 258);
    assert_eq!(cstr(&gc_buf), "Galactic Center,SgrA*");
    assert_close(sx[0], 266.842_183_364_380_45, 1e-5, "gc_lon");
    assert_close(sx[5], -0.004_086_731_068_543_514, 1e-5, "gc_radial_speed");

    let mut bad_star = [0 as c_char; 128];
    for (i, b) in b"SgrA*".iter().enumerate() {
        bad_star[i] = *b as c_char;
    }
    let rc_bad = unsafe {
        swe_fixstar2_ut(
            bad_star.as_mut_ptr(),
            2_451_545.0,
            SEFLG_SWIEPH as i32,
            sx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    assert_eq!(rc_bad, -1);

    // --- Invalid planet errors and shell-planet/fictitious names ------------
    let (rc_23, _, err_23) = calc_ut(2_451_545.0, 23, SEFLG_SWIEPH);
    assert_eq!(rc_23, -1);
    assert_eq!(err_23, "illegal planet number 23.");
    let (rc_1000, _, err_1000) = calc_ut(2_451_545.0, 1000, SEFLG_SWIEPH);
    assert_eq!(rc_1000, -1);
    assert_eq!(err_1000, "illegal planet number 1000.");

    for (ipl, expected) in [
        (23, "23"),
        (39, "39"),
        (40, "Cupido"),
        (46, "Vulkanus"),
        (51, "Leverrier"),
        (52, "Adams"),
        (53, "Lowell"),
        (54, "Pickering"),
        (55, "Vulcan"),
        (56, "Selena/White Moon"),
        (57, "Proserpina"),
        (58, "Waldemath"),
        (59, "name not found"),
    ] {
        let mut nbuf = [0 as c_char; 128];
        unsafe {
            swe_get_planet_name(ipl, nbuf.as_mut_ptr());
        }
        assert_eq!(cstr(&nbuf), expected, "planet name {ipl}");
    }

    // --- UTC post-2030 conversion ------------------------------------------
    let mut dret = [0.0f64; 2];
    let mut terr = [0 as c_char; 512];
    let rc_u = unsafe {
        swe_utc_to_jd(
            2050,
            1,
            1,
            0,
            0,
            0.0,
            SE_GREG_CAL as i32,
            dret.as_mut_ptr(),
            terr.as_mut_ptr(),
        )
    };
    assert_eq!(rc_u, 0, "utc_to_jd error: {}", cstr(&terr));
    assert_close(dret[0], 2_469_807.500_800_741, 1e-9, "utc2050_jd_et");
    assert_close(dret[1], 2_469_807.499_930_910_8, 1e-9, "utc2050_jd_ut");

    // --- Built-in fictitious bodies 55..58 and frames -----------------------
    // Reference values come from the documented/black-box fitted seorbel rows.
    let j2000_xyz = SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_XYZ | SEFLG_J2000;
    for (ipl, expected) in [
        (
            40,
            [
                -18.337_609_303_535,
                -37.432_260_484_749,
                0.709_046_555_005,
                0.019_651_939_1,
                0.001_928_882_713,
                -2.043_704_3e-5,
            ],
        ),
        (
            49,
            [
                254.135_228_186_531,
                350.177_253_805_042,
                -162.321_715_223_496,
                0.017_768_610_165,
                0.002_765_481_28,
                -0.000_211_702_775,
            ],
        ),
        (
            55,
            [
                0.254_641_522_297,
                -0.857_087_755_884,
                -0.014_894_172_838,
                -0.021_009_400_905,
                0.030_383_989_96,
                -0.003_382_146_387,
            ],
        ),
        (
            56,
            [
                -0.024_607_330_77,
                -0.046_712_690_003,
                0.0,
                0.000_114_809_639,
                -6.040_766_6e-5,
                1e-12,
            ],
        ),
        (
            57,
            [
                -58.905_541_034_447,
                -53.749_275_828_626,
                3.770_257e-6,
                0.018_575_150_512,
                0.001_629_293_315,
                -3.758e-8,
            ],
        ),
        (
            58,
            [
                0.004_972_086_674,
                0.003_266_690_01,
                -0.000_129_261_037,
                -0.000_192_780_968,
                0.000_362_571_267,
                1.470_047_8e-5,
            ],
        ),
    ] {
        let (rc, x, err) = calc_ut(2_451_545.0, ipl, j2000_xyz);
        assert!(rc >= 0, "fictitious {ipl} failed: {err}");
        assert_vec_close(&x[0..3], &expected[0..3], 1e-5, &format!("fict{ipl}_j2k_pos"));
        assert_vec_close(&x[3..6], &expected[3..6], 1e-4, &format!("fict{ipl}_j2k_vel"));
    }
    let (_, x40_sph, _) = calc_ut(2_451_545.0, 40, SEFLG_SWIEPH | SEFLG_SPEED);
    assert_vec_close(
        &x40_sph[0..3],
        &[243.896_458_374_528_07, 0.974_541_497_223_075, 41.688_664_970_041_316],
        1e-4,
        "fict40_geo_sph",
    );
    let (_, x40_bary, _) = calc_ut(
        2_451_545.0,
        40,
        SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_XYZ | SEFLG_BARYCTR,
    );
    assert_vec_close(
        &x40_bary[0..3],
        &[-18.521_304_850_597, -36.468_060_889_782, 0.709_291_445_614],
        1e-5,
        "fict40_bary",
    );
    let (_, x40_eq, _) = calc_ut(
        2_451_545.0,
        40,
        SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_XYZ | SEFLG_EQUATORIAL,
    );
    assert_vec_close(
        &x40_eq[0..3],
        &[-18.340_137_490_464, -34.624_734_817_214, -14.237_692_321_892],
        1e-5,
        "fict40_eq",
    );

    // --- ΔT override file: path-keyed cache, accepted/rejected ranges -------
    let jd_j2000 = 2_451_545.0;
    let base_dt = unsafe {
        swe_deltat_ex(jd_j2000, SEFLG_SWIEPH as i32, std::ptr::null_mut())
    };
    assert_close(base_dt * 86400.0, 0.000_738_760_589_493_34 * 86400.0, 1e-9, "base_dt");

    let dt_dir = unique_temp_dir("deltat");
    // A table beginning exactly at the first year after the annual table
    // (2028 for SE3) is accepted and replaces the base future wing.
    std::fs::write(dt_dir.join("swe_deltat.txt"), "2028 40.0\n2029 41.0\n2030 42.0\n").unwrap();
    set_path(dt_dir.to_str().unwrap());
    let jd_2028 = unsafe { swe_julday(2028, 1, 1, 0.0, SE_GREG_CAL as i32) };
    let dt_2028 = unsafe {
        swe_deltat_ex(jd_2028, SEFLG_SWIEPH as i32, std::ptr::null_mut())
    };
    assert_close(dt_2028 * 86400.0, 40.0, 1e-6, "deltat_override_2028");

    let dt_future_dir = unique_temp_dir("deltat_future");
    std::fs::write(
        dt_future_dir.join("swe_deltat.txt"),
        "2049 90.0\n2050 100.0\n2051 101.0\n",
    )
    .unwrap();
    set_path(dt_future_dir.to_str().unwrap());
    let jd_2050 = unsafe { swe_julday(2050, 1, 1, 0.0, SE_GREG_CAL as i32) };
    let dt_2050 = unsafe {
        swe_deltat_ex(jd_2050, SEFLG_SWIEPH as i32, std::ptr::null_mut())
    };
    assert_close(dt_2050 * 86400.0, 75.153_325_4, 1e-2, "deltat_future_table_ignored");

    // --- User-supplied seorbel.txt row, name lookup, and missing-row error --
    let seo_dir = unique_temp_dir("seorbel");
    std::fs::write(
        seo_dir.join("seorbel.txt"),
        "2451545.0,J2000,280.46,77.0,0.0,0.0,0.0,0.0,MyTest\n",
    )
    .unwrap();
    set_path(seo_dir.to_str().unwrap());
    let mut nb = [0 as c_char; 128];
    unsafe { swe_get_planet_name(40, nb.as_mut_ptr()) };
    assert_eq!(cstr(&nb), "MyTest");
    let (rc_c, x_c, err_c) = calc_et(
        2_451_545.0,
        40,
        SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_XYZ | SEFLG_J2000,
    );
    assert!(rc_c >= 0, "custom seorbel calc failed: {err_c}");
    assert_vec_close(
        &x_c[0..3],
        &[14.149_395_272_187_725, -76.688_938_435_106_7, -5.919_188_623_693_117e-7],
        1e-5,
        "custom_seorbel_pos",
    );
    assert_vec_close(
        &x_c[3..6],
        &[0.024_486_697_608_415_642, 0.004_500_292_201_743_278, -7.157_580_760_672_145e-5],
        1e-4,
        "custom_seorbel_vel",
    );
    let (rc_55, _, err_55) = calc_et(
        2_451_545.0,
        55,
        SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_XYZ | SEFLG_J2000,
    );
    assert_eq!(rc_55, -1);
    assert_eq!(
        err_55,
        "error in file seorbel.txt, line       1: elements for planet      15 not found"
    );

    // --- Deep time, nodes and eclipses, expected values from 3.01.01 --------
    unsafe { swe_close() };
    set_path("");
    // (JD, mean obliquity, Sun latitude, apparent sidereal time): the years -12000, -150
    // (inside the Vondrak -> Owen transition), 4050 (same) and 16000.
    for (jd, eps, lat, sid) in [
        (-2_661_678.0, 23.997_131_641, -8.507_4e-5, 6.425_144_832),
        (1_666_445.0, 23.713_270_814, 1.947_6e-4, 5.933_308_518),
        (3_200_464.0, 23.177_254_934, -4.362_0e-5, 6.051_473_988),
        (7_565_112.0, 22.729_868_992, 3.265_8e-4, 7.023_465_820),
    ] {
        assert_close(calc_et(jd, -1, SEFLG_SWIEPH).1[1], eps, 1e-6, "deep_time_obliquity");
        assert_close(calc_et(jd, SE_SUN as i32, SEFLG_SWIEPH).1[1], lat, 1e-6, "deep_time_sun_lat");
        assert_close(unsafe { swe_sidtime(jd) }, sid, 2e-6, "deep_time_sidtime");
    }
    // Ayanamshas hold at their historic epochs, not only today (AD 499, 2023).
    for (mode, ad499, now) in [
        (2, 6.920_708_6, 28.139_145_2),
        (9, 2.639_016_2, 23.857_447_7),
        (13, 3.628_025_0, 24.846_454_8),
        (16, 359.097_908_6, 20.316_353_0),
        (21, 0.000_007_1, 21.218_452_4),
        (39, 4.317_806_0, 25.558_177_9),
    ] {
        unsafe { swe_set_sid_mode(mode, 0.0, 0.0) };
        for (jd, want) in [(1_903_397.0, ad499), (2_460_000.5, now)] {
            let mut a = 0.0;
            let f = (SEFLG_SWIEPH | SEFLG_NONUT) as i32;
            assert!(unsafe { swe_get_ayanamsa_ex_ut(jd, f, &mut a, std::ptr::null_mut()) } >= 0);
            assert_close(a, want, 2e-5, &format!("ayanamsha {mode} at {jd}"));
        }
    }
    // In J2000 coordinates the node of date keeps its small latitude.
    let node = calc_et(2_400_000.5, 10, SEFLG_SWIEPH | SEFLG_J2000).1;
    assert_close(node[1], -0.005_918_7, 1e-6, "mean_node_j2000_lat");
    // Incompatible centres: topocentric beats barycentric beats heliocentric, and the lunar points
    // are zero for both non-geocentric centres.
    unsafe { swe_set_topo(-74.0, 40.7, 10.0) };
    let j = 2_451_545.3;
    let topo = calc_ut(j, SE_SUN as i32, SEFLG_SWIEPH | SEFLG_TOPOCTR);
    let mixed = calc_ut(j, SE_SUN as i32, SEFLG_SWIEPH | SEFLG_TOPOCTR | SEFLG_HELCTR | SEFLG_BARYCTR);
    assert_eq!((topo.0, topo.1), (mixed.0, mixed.1), "topocentric wins");
    let bary = calc_ut(j, SE_SUN as i32, SEFLG_SWIEPH | SEFLG_BARYCTR);
    let mixed = calc_ut(j, SE_SUN as i32, SEFLG_SWIEPH | SEFLG_BARYCTR | SEFLG_HELCTR);
    assert_eq!((bary.0, bary.1), (mixed.0, mixed.1), "barycentric wins");
    for ipl in [10, 11, 12, 13, 21, 22] {
        for (f, ret) in [(SEFLG_HELCTR, 1546), (SEFLG_BARYCTR, 17922)] {
            let (rc, x, _) = calc_ut(j, ipl, SEFLG_SWIEPH | f);
            assert_eq!((rc, x), (ret, [0.0; 6]), "lunar point {ipl} flag {f}");
        }
    }
    // Barycentric-ellipse nodes (method 4) apply beyond 6 AU: Neptune's perihelion moves 14 deg.
    let mut q = [[0.0f64; 6]; 4];
    let [asc, dsc, peri, aphe] = &mut q;
    let rc = unsafe {
        swe_nod_aps_ut(
            2_460_000.5, 8, (SEFLG_SWIEPH | SEFLG_HELCTR) as i32, 4,
            asc.as_mut_ptr(), dsc.as_mut_ptr(), peri.as_mut_ptr(), aphe.as_mut_ptr(),
            std::ptr::null_mut(),
        )
    };
    assert_eq!(rc, 0);
    assert_close(peri[0], 39.409_889_547, 2e-3, "nod_aps_barycentric_neptune");
    // J2000 output must be free of nutation even when SEFLG_NONUT is not given.
    let mut q = [[0.0f64; 6]; 4];
    let [asc, dsc, peri, aphe] = &mut q;
    let rc = unsafe {
        swe_nod_aps_ut(
            2_460_000.5, SE_MARS as i32, (SEFLG_SWIEPH | SEFLG_HELCTR | SEFLG_J2000) as i32, 2,
            asc.as_mut_ptr(), dsc.as_mut_ptr(), peri.as_mut_ptr(), aphe.as_mut_ptr(),
            std::ptr::null_mut(),
        )
    };
    assert_eq!(rc, 0);
    assert_close(asc[0], 49.412_708_376, 2e-5, "nod_aps_j2000_node");
    assert_close(peri[0], 336.127_756_599, 2e-5, "nod_aps_j2000_perihelion");
    // 8 April 1902: the conjunction falls after the eclipse has left the Earth.
    let mut tret = [0.0f64; 10];
    let rc = unsafe {
        swe_sol_eclipse_when_glob(2_415_840.5, SEFLG_SWIEPH as i32, 0, tret.as_mut_ptr(), 0, std::ptr::null_mut())
    };
    assert!(rc > 0);
    assert_close(tret[0], 2_415_848.086_864, 1e-6, "eclipse_1902_greatest");
    assert_eq!(tret[1], 0.0, "no eclipse at local apparent noon");

    set_path("");
    let _ = std::fs::remove_dir_all(&dt_dir);
    let _ = std::fs::remove_dir_all(&dt_future_dir);
    let _ = std::fs::remove_dir_all(&seo_dir);
    unsafe {
        swe_set_topo(0.0, 0.0, 0.0);
        swe_close();
    }
}
