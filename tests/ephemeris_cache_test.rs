use std::ffi::CStr;
use std::os::raw::c_char;
use std::sync::Mutex;

use chrono::NaiveDate;
use laminar_one::bindings::{
    SE_CERES, SE_CHIRON, SE_ECL_NUT, SE_GREG_CAL, SE_JUNO, SE_JUPITER, SE_MARS, SE_MEAN_APOG,
    SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_OSCU_APOG, SE_PALLAS, SE_PHOLUS, SE_PLUTO,
    SE_SATURN, SE_SIDM_LAHIRI, SE_SUN, SE_TRUE_NODE, SE_URANUS, SE_VENUS, SE_VESTA,
    SEFLG_EQUATORIAL, SEFLG_JPLEPH, SEFLG_MOSEPH, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH,
    SEMOD_DELTAT_STEPHENSON_ETC_2016, swe_calc, swe_calc_ut, swe_get_denum, swe_houses_ex2,
    swe_julday, swe_set_astro_models,
};
use laminar_one::engine::parallel_get_chart_planets_batch;
use laminar_one::{clear_ephemeris_cache, get_ephemeris_cache_stats, swe_set_sid_mode_if_changed};
use parabola::analysis::{FullChartAnalysis, compute_full_chart_analysis};
use parabola::birthdata::{BirthData, BirthTime};
use parabola::bodies::DEFAULT_BODY_IDS;
use parabola::error::RecoveryResult;
use parabola::location::Location;
use parabola::ops::{
    Ayanamsa, ChartOptions, HouseSystem, ZodiacCalculation, compute_chart_from_birth,
};
use parabola::runtime::{ExecCtx, OperationType};

unsafe extern "C" {
    fn swi_echeb(x: f64, coef: *const f64, ncf: i32) -> f64;
    fn swi_edcheb(x: f64, coef: *const f64, ncf: i32) -> f64;
}

/// Serializes tests that mutate the global shared ephemeris cache.
static TEST_SERIAL_LOCK: Mutex<()> = Mutex::new(());

fn cstr_buf(buf: &[c_char]) -> String {
    unsafe { CStr::from_ptr(buf.as_ptr()) }
        .to_string_lossy()
        .into_owned()
}

fn ang_diff(a: f64, b: f64) -> f64 {
    let d = (a - b).rem_euclid(360.0);
    d.min(360.0 - d)
}

fn make_greenwich_utc() -> Location {
    Location {
        geonameid: 0,
        name: "Greenwich".to_string(),
        asciiname: "Greenwich".to_string(),
        alternatenames: vec![],
        latitude: 51.4769,
        longitude: -0.0005,
        feature_class: String::new(),
        feature_code: String::new(),
        country_code: "GB".to_string(),
        cc2: String::new(),
        admin1_code: String::new(),
        admin2_code: String::new(),
        admin3_code: String::new(),
        admin4_code: String::new(),
        population: 0,
        elevation: None,
        dem: None,
        timezone: "UTC".to_string(),
        modification_date: String::new(),
    }
}

#[test]
fn test_de441_auto_routing_and_range_bounds() {
    let _guard = TEST_SERIAL_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    laminar_one::ensure_ephe_blob_mounted();
    clear_ephemeris_cache();

    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let eph_mask = (SEFLG_JPLEPH | SEFLG_SWIEPH | SEFLG_MOSEPH) as i32;

    // 1. Epochs spanning upstream DE441 .se1 range: ~12652 BCE, 1551 CE, J2000, 2026, ~15822 CE
    let in_range_jds = [
        -2900000.5_f64, // ~12652 BCE
        2287600.5_f64,  // 1551 CE
        2451545.0_f64,  // J2000.0
        2461041.5_f64,  // 2026-01-01
        7500000.5_f64,  // ~15822 CE
    ];

    for &jd in &in_range_jds {
        for &ipl in &[SE_SUN as i32, SE_MOON as i32, SE_JUPITER as i32] {
            let mut xx_ut = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc_ut =
                unsafe { swe_calc_ut(jd, ipl, iflag, xx_ut.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(
                rc_ut >= 0,
                "swe_calc_ut failed at jd={jd}, ipl={ipl}, rc={rc_ut}, err={}",
                cstr_buf(&serr)
            );
            assert_eq!(
                rc_ut & eph_mask,
                SEFLG_SWIEPH as i32,
                "Expected SEFLG_SWIEPH (DE441 .se1) at jd={jd}, ipl={ipl}, rc={rc_ut}"
            );
            assert!(
                xx_ut[0].is_finite() && xx_ut[2] > 0.0 && xx_ut[3].is_finite(),
                "Non-finite output from swe_calc_ut at jd={jd}, ipl={ipl}: {xx_ut:?}"
            );

            let mut xx_et = [0.0f64; 6];
            let mut serr_et = [0 as c_char; 256];
            let rc_et =
                unsafe { swe_calc(jd, ipl, iflag, xx_et.as_mut_ptr(), serr_et.as_mut_ptr()) };
            assert!(
                rc_et >= 0,
                "swe_calc failed at jd={jd}, ipl={ipl}, rc={rc_et}, err={}",
                cstr_buf(&serr_et)
            );
            assert_eq!(
                rc_et & eph_mask,
                SEFLG_SWIEPH as i32,
                "Expected SEFLG_SWIEPH (DE441 .se1) from swe_calc at jd={jd}, ipl={ipl}, rc={rc_et}"
            );
            assert_eq!(
                unsafe { swe_get_denum() },
                441,
                "Expected swe_get_denum() == 441 at jd={jd}, ipl={ipl}"
            );
        }
    }

    // 2. Outside DE441 range: graceful fallback/error reporting without panics or crashes
    for &jd in &[-3500000.0_f64, 8500000.0_f64] {
        // Explicit and auto planetary calls beyond all DE441 / .se1 / Moshier limits
        // must fail cleanly with rc < 0 and informative serr, never panic or return JPLEPH.
        for &req_flag in &[iflag, (SEFLG_MOSEPH | SEFLG_SPEED) as i32] {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc_ut =
                unsafe { swe_calc_ut(jd, SE_SUN as i32, req_flag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(
                rc_ut < 0,
                "Expected clean out-of-range ERR for SE_SUN at jd={jd} (flag={req_flag}), got rc={rc_ut}"
            );
            assert!(
                !cstr_buf(&serr).is_empty(),
                "Expected non-empty diagnostic message at out-of-range jd={jd}"
            );

            let rc_et =
                unsafe { swe_calc(jd, SE_SUN as i32, req_flag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(
                rc_et < 0,
                "Expected clean out-of-range ERR from swe_calc at jd={jd}, got rc={rc_et}"
            );
        }

        // Nutation/obliquity (SE_ECL_NUT) stays graceful at extreme dates without panics
        let mut xx_nut = [0.0f64; 6];
        let mut serr_nut = [0 as c_char; 256];
        let rc_nut = unsafe {
            swe_calc_ut(
                jd,
                SE_ECL_NUT,
                0,
                xx_nut.as_mut_ptr(),
                serr_nut.as_mut_ptr(),
            )
        };
        assert!(
            rc_nut >= 0 && xx_nut[0].is_finite(),
            "Expected SE_ECL_NUT to remain graceful at jd={jd}, rc={rc_nut}"
        );
    }

    // Just outside DE441 bounds (within analytical node limits [-3100015.5, 8000016.5]):
    // routes away from DE441 to SEFLG_SWIEPH cleanly for analytical nodes.
    for &jd in &[-3050000.0_f64, 7950000.0_f64] {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc_node = unsafe {
            swe_calc_ut(
                jd,
                SE_MEAN_NODE as i32,
                iflag,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        assert!(
            rc_node >= 0,
            "Expected SE_MEAN_NODE fallback at jd={jd}, rc={rc_node}, err={}",
            cstr_buf(&serr)
        );
        assert_eq!(
            rc_node & eph_mask,
            SEFLG_SWIEPH as i32,
            "Expected SEFLG_SWIEPH fallback outside DE441 at jd={jd}, rc={rc_node}"
        );
        assert!(xx[0].is_finite() && xx[3].is_finite());
    }

    // Explicit Moshier within Moshier planetary bounds ([625000.5, 2818000.5]) routes to SEFLG_MOSEPH
    for &jd in &[700000.5_f64, 2451545.0_f64, 2800000.5_f64] {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_calc_ut(
                jd,
                SE_SUN as i32,
                (SEFLG_MOSEPH | SEFLG_SPEED) as i32,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        assert!(rc >= 0, "Moshier failed at jd={jd}: {}", cstr_buf(&serr));
        assert_eq!(rc & eph_mask, SEFLG_MOSEPH as i32);
    }

    // 3. Nodes, apsides, and asteroids at J2000 & 2026 under (SEFLG_SWIEPH | SEFLG_SPEED)
    //    AFTER calling swe_calc_ut(jd, SE_ECL_NUT, 0, ...) to guarantee no fidat desync.
    let special_bodies = [
        ("SE_MEAN_NODE", SE_MEAN_NODE as i32),
        ("SE_TRUE_NODE", SE_TRUE_NODE as i32),
        ("SE_MEAN_APOG", SE_MEAN_APOG as i32),
        ("SE_OSCU_APOG", SE_OSCU_APOG as i32),
        ("SE_CHIRON", SE_CHIRON as i32),
        ("SE_PHOLUS", SE_PHOLUS as i32),
        ("SE_CERES", SE_CERES as i32),
        ("SE_PALLAS", SE_PALLAS as i32),
        ("SE_JUNO", SE_JUNO as i32),
        ("SE_VESTA", SE_VESTA as i32),
    ];

    for &jd in &[2451545.0_f64, 2461041.5_f64] {
        // Uncached baseline without prior SE_ECL_NUT
        clear_ephemeris_cache();
        let mut baseline = Vec::with_capacity(special_bodies.len());
        for &(_name, ipl) in &special_bodies {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe { swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(
                rc >= 0,
                "Baseline failed for ipl={ipl} at jd={jd}: rc={rc}, err={}",
                cstr_buf(&serr)
            );
            baseline.push(xx);
        }

        // Now clear cache, call swe_calc_ut(jd, SE_ECL_NUT, 0, ...) BEFORE each body,
        // verifying zero fidat desync and exact agreement with baseline.
        clear_ephemeris_cache();
        for (idx, &(name, ipl)) in special_bodies.iter().enumerate() {
            let mut xx_nut = [0.0f64; 6];
            let mut serr_nut = [0 as c_char; 256];
            let rc_nut = unsafe {
                swe_calc_ut(
                    jd,
                    SE_ECL_NUT,
                    0,
                    xx_nut.as_mut_ptr(),
                    serr_nut.as_mut_ptr(),
                )
            };
            assert!(
                rc_nut >= 0 && (xx_nut[0] - 23.43).abs() < 0.2,
                "SE_ECL_NUT failed at jd={jd}: rc={rc_nut}, nut={xx_nut:?}"
            );

            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe { swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(
                rc >= 0,
                "{name} (ipl={ipl}) failed after SE_ECL_NUT at jd={jd}: rc={rc}, err={}",
                cstr_buf(&serr)
            );
            assert!(
                xx[0].is_finite()
                    && xx[1].is_finite()
                    && xx[2].is_finite()
                    && xx[3].is_finite()
                    && xx[3] != 0.0,
                "{name} invalid output at jd={jd}: {xx:?}"
            );
            for k in 0..6 {
                assert!(
                    (xx[k] - baseline[idx][k]).abs() < 1e-12,
                    "fidat desync for {name} component {k} at jd={jd}: baseline={} after_nut={}",
                    baseline[idx][k],
                    xx[k]
                );
            }
        }
    }
}

#[test]
fn test_de441_se1_upstream_reference_vectors_and_house_speeds() {
    let _guard = TEST_SERIAL_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    laminar_one::ensure_ephe_blob_mounted();
    // The vectors below were captured with the legacy library's default ΔT,
    // SMH 2016 (model 5). The engine's default is now the 2021 model 6, which
    // differs by ~2×10⁴ s at −12000, so pin model 5 for the comparison.
    struct ResetModels;
    impl Drop for ResetModels {
        fn drop(&mut self) {
            unsafe { swe_set_astro_models(std::ptr::null(), 0) };
            clear_ephemeris_cache();
        }
    }
    let _reset = ResetModels;
    unsafe { swe_set_astro_models(c"5,0,0,0,0,0,0,0".as_ptr(), 0) };
    clear_ephemeris_cache();

    // Vectors captured from the unpatched upstream legacy library
    // (43c9fe54fc, SWISSEPH 3 DE441 `.se1`) via
    // swe_calc_ut(jd_ut, ipl, SEFLG_SWIEPH | SEFLG_SPEED) across -12000..+16500:
    // (jd_ut, ipl, lon_deg, lat_deg, dist_au, speed_lon_deg_per_day)
    //
    // An earlier revision of this table was captured from this engine itself and
    // went stale after the ΔT / lunar-kernel changes (the deep-time rows drifted
    // by 0.018° Sun / 0.235° Moon while still agreeing with legacy to 2e-6°).
    // Re-capturing from legacy keeps the test an independent oracle instead of a
    // self-referential golden file. True accuracy is gated by
    // `tests/horizons_reference_test.rs` (JPL Horizons, not either engine).
    let upstream_planets: &[(f64, i32, f64, f64, f64, f64)] = &[
        (-2661634.5, SE_SUN as i32, 141.68136912624973, -0.007453842841707, 1.000286983119681, 0.984627268517271),
        (-2661634.5, SE_MOON as i32, 273.6004538980328, 5.004653615069193, 0.002578783412892, 13.116338643506497),
        (-2661634.5, SE_MERCURY as i32, 158.58699110222383, -0.456049167958532, 1.060534948618085, 1.528342587590247),
        (-2661634.5, SE_VENUS as i32, 157.40123123271962, -0.991222729212789, 1.635542020466797, 1.22708147912259),
        (-2661634.5, SE_MARS as i32, 166.7088169747883, -1.227987136894465, 2.394032743231808, 0.691541201311449),
        (-2661634.5, SE_JUPITER as i32, 139.3521948369916, 0.110811986006937, 6.096079147882486, 0.233955953181218),
        (-2661634.5, SE_SATURN as i32, 131.80242632555746, 1.52295736051425, 10.037660355025135, 0.130570634276247),
        (-2661634.5, SE_URANUS as i32, 252.2697601192658, -1.33100281029989, 18.450118989897188, -0.00740422079587),
        (-2661634.5, SE_NEPTUNE as i32, 126.4535564956944, 1.598585164417884, 31.029105358896096, 0.036688744121407),
        (-2661634.5, SE_PLUTO as i32, 158.44280496114442, -13.373220511846455, 44.47970564024256, 0.024839245649582),
        (-2661634.5, SE_TRUE_NODE as i32, 195.62214036537873, 0.0, 0.002463753231485, -0.116666450576992),
        (2451545.0, SE_SUN as i32, 280.3689186698997, 0.000227353475855, 0.983327625362506, 1.019434162927645),
        (2451545.0, SE_MOON as i32, 223.32375144634977, 5.170740538572741, 0.002689989158672, 12.021303767049027),
        (2451545.0, SE_MERCURY as i32, 271.88927704616657, -0.994828618952499, 1.415469448521539, 1.556258120765846),
        (2451545.0, SE_VENUS as i32, 241.5657883828867, 2.066349047943716, 1.137579213990461, 1.209043019928044),
        (2451545.0, SE_MARS as i32, 327.96330252578866, -1.067785441548476, 1.849687837631593, 0.775673957231979),
        (2451545.0, SE_JUPITER as i32, 25.253087178951848, -1.262187848845361, 4.621175073164305, 0.040761151923422),
        (2451545.0, SE_SATURN as i32, 40.39566349519944, -2.444854729493327, 8.65279633742836, -0.019945143881894),
        (2451545.0, SE_URANUS as i32, 314.8091877223818, -0.658334861508465, 20.72717069750097, 0.050343456290787),
        (2451545.0, SE_NEPTUNE as i32, 303.1930132253617, 0.234991844104079, 31.024497672257837, 0.035570131733916),
        (2451545.0, SE_PLUTO as i32, 251.45477929526984, 10.855231705106, 31.064360996926226, 0.035152931498059),
        (2451545.0, SE_TRUE_NODE as i32, 123.95402283857793, 0.0, 0.002445481940168, -0.05473848271737),
        (2451545.0, SE_CHIRON as i32, 251.61762642631956, 4.071726378965249, 10.663525197496812, 0.114307038886597),
        (2461041.5, SE_SUN as i32, 280.56858692476305, 0.000181177965371, 0.983326665243622, 1.018868227136564),
        (2461041.5, SE_MOON as i32, 66.71559967937905, 5.049102652977305, 0.002413437554965, 14.987745981748917),
        (2461041.5, SE_MERCURY as i32, 268.65161931372944, -0.570060992305748, 1.377558979457891, 1.52542290626109),
        (2461041.5, SE_VENUS as i32, 279.2064823164739, -0.505074539971233, 1.709952073752625, 1.258317387754338),
        (2461041.5, SE_MARS as i32, 282.6881578349968, -0.891113926784836, 2.410698768843153, 0.766362960209221),
        (2461041.5, SE_JUPITER as i32, 111.35759325153154, 0.239136889271955, 4.242665788991873, -0.130556785509344),
        (2461041.5, SE_SATURN as i32, 356.16724169135387, -2.258746930281539, 9.71523375314076, 0.058327725537452),
        (2461041.5, SE_URANUS as i32, 57.94925117725179, -0.197594622457701, 18.75529819029063, -0.027441007779737),
        (2461041.5, SE_NEPTUNE as i32, 359.50685377750824, -1.332415024937885, 30.057916776776192, 0.012442100783821),
        (2461041.5, SE_PLUTO as i32, 302.7186294479072, -3.770721439263803, 36.32806917059213, 0.030138828099826),
        (2461041.5, SE_TRUE_NODE as i32, 340.95871234604465, 0.0, 0.002591022402714, -0.146681001761312),
        (2461041.5, SE_CHIRON as i32, 22.600129865594397, 0.501976648446939, 18.180390089452445, -0.001526591060645),
        (7748706.5, SE_SUN as i32, 345.7139166902609, -0.003507314388698, 1.00825583356759, 0.969658405963721),
        (7748706.5, SE_MOON as i32, 266.34021015722703, 1.452727373477116, 0.002477856056577, 14.0520241081208),
        (7748706.5, SE_MERCURY as i32, 2.522275071019354, -5.219771152568086, 0.61282647377956, -0.201676347759121),
        (7748706.5, SE_VENUS as i32, 23.380374184255743, -5.625404199343186, 0.419005859849115, 0.394576194171391),
        (7748706.5, SE_MARS as i32, 83.60466716076502, -1.826830477788423, 1.10624339385246, 0.371241078466112),
        (7748706.5, SE_JUPITER as i32, 94.79836132548472, -0.374415684387555, 5.068279031583091, 0.015617035577651),
        (7748706.5, SE_SATURN as i32, 16.39093633081463, 0.985223619497825, 10.396073835124739, 0.11141963758951),
        (7748706.5, SE_URANUS as i32, 18.5143933486836, -0.238072308712119, 19.205544295023135, 0.054953958638614),
        (7748706.5, SE_NEPTUNE as i32, 155.64395469677658, -0.270217154708893, 29.163485227579116, -0.026820501438256),
        (7748706.5, SE_PLUTO as i32, 297.93870469796013, -4.346039649278183, 45.02958914462013, 0.017710160059447),
        (7748706.5, SE_TRUE_NODE as i32, 102.86977479506645, 0.0, 0.002628713399799, 0.009468863285157),

    ];

    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let mut max_lon_err = 0.0f64;
    let mut max_lat_err = 0.0f64;
    let mut max_dist_err = 0.0f64;
    let mut max_spd_err = 0.0f64;

    for &(jd_ut, ipl, ref_lon, ref_lat, ref_dist, ref_spd) in upstream_planets {
        let deep_time = !(-2_000_000.0..=7_000_000.0).contains(&jd_ut);
        // The upstream reference table was captured with the legacy 2016 ΔT
        // model.  Our default is now the 2020 solution, so at deep epochs the
        // UT→TT conversion deliberately shifts by hours.  Evaluate the
        // ephemeris at the reference TT instead; that isolates DE441/DE431
        // state parity from the (separately tested) ΔT model choice.
        let xx = if deep_time {
            let dt_ref = laminar_one::time::deltat_sec_with_model(
                jd_ut,
                SEMOD_DELTAT_STEPHENSON_ETC_2016 as i32,
                SEFLG_SWIEPH as i32,
            );
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe {
                swe_calc(
                    jd_ut + dt_ref / 86_400.0,
                    ipl,
                    iflag,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
            assert!(rc >= 0 && (rc & (SEFLG_SWIEPH as i32)) != 0, "rc={rc} err={}", cstr_buf(&serr));
            xx
        } else {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe { swe_calc_ut(jd_ut, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(rc >= 0 && (rc & (SEFLG_SWIEPH as i32)) != 0, "rc={rc} err={}", cstr_buf(&serr));
            xx
        };
        assert_eq!(unsafe { swe_get_denum() }, 441);

        let dl = ang_diff(xx[0], ref_lon);
        let db = (xx[1] - ref_lat).abs();
        let dr = (xx[2] - ref_dist).abs();
        let ds = (xx[3] - ref_spd).abs();
        // Deep epochs were captured with the legacy 2016 ΔT model and are
        // evaluated at that same reference TT above, so the remaining bounds
        // cover only DE441 state agreement (the default 2020 ΔT choice is
        // tested separately by suite 8 and the recorded vector table).
        //
        // Speeds use the documented central-difference convention (A3), which
        // includes the light-time/aberration derivative the legacy analytic
        // speed omits, so they cannot match the reference to sub-mas/day.
        // Positions still do.
        let max_dl = if deep_time {
            // 5e-4 d ≈ 43 s of ΔT-extrapolation headroom.
            5e-4 * ref_spd.abs() + 1e-5
        } else {
            // 1e-4 deg ≈ 0.36″. The Moon row is ~0.2 s ΔT-bound (IERS updates
            // since the capture); every other body sits near 1e-7 deg.
            1e-4
        };
        let max_db = if deep_time {
            1e-3
        } else if ipl == SE_CHIRON as i32 {
            // Chiron's Keplerian elements differ from the legacy asteroid
            // ephemeris by ~0.1″ in latitude.
            5e-5
        } else {
            1e-6
        };
        let max_dr = if deep_time {
            1e-5
        } else if ipl == SE_CHIRON as i32 {
            5e-6
        } else {
            1e-6
        };
        let max_ds = 1e-4;
        assert!(dl < max_dl, "lon diff {dl:.3e} at jd={jd_ut} ipl={ipl}");
        assert!(db < max_db, "lat diff {db:.3e} at jd={jd_ut} ipl={ipl}");
        assert!(dr < max_dr, "dist diff {dr:.3e} at jd={jd_ut} ipl={ipl}");
        assert!(ds < max_ds, "speed diff {ds:.3e} at jd={jd_ut} ipl={ipl}");
        max_lon_err = max_lon_err.max(dl);
        max_lat_err = max_lat_err.max(db);
        max_dist_err = max_dist_err.max(dr);
        max_spd_err = max_spd_err.max(ds);
    }

    // Verify Placidus cusps & upstream closed-form cusp speeds at J2000 (52.5N, 13.4E)
    let upstream_cusps: &[(usize, f64, f64)] = &[
        (1, 51.585015816198322, 600.72760254900504),
        (2, 77.134752639914836, 375.09424973309768),
        (3, 94.836148520720315, 324.8493006861263),
        (4, 112.08509683749223, 340.00116698607616),
        (5, 133.71505351246589, 423.45076971338619),
        (6, 169.30043498299869, 623.94131952803411),
        (7, 231.58501581619834, 600.72760254900504),
        (8, 257.13475263991484, 375.09424973309768),
        (9, 274.83614852072031, 324.8493006861263),
        (10, 292.08509683749224, 340.00116698607616),
        (11, 313.71505351246594, 423.45076971338619),
        (12, 349.30043498299869, 623.94131952803411),
    ];
    let upstream_ascmc: &[(usize, f64, f64)] = &[
        (0, 51.585015816198322, 600.72760254900504),
        (1, 292.08509683749224, 340.00116698607616),
        (2, 293.85707248108429, 360.98562765964743),
        (3, 199.46603216686296, 293.24991871488243),
    ];

    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    let mut cusp_sp = [0.0f64; 13];
    let mut ascmc_sp = [0.0f64; 10];
    let mut serr_h = [0 as c_char; 256];
    let rc_h = unsafe {
        swe_houses_ex2(
            2451545.0,
            SEFLG_SWIEPH as i32,
            52.5,
            13.4,
            b'P' as i32,
            cusps.as_mut_ptr(),
            ascmc.as_mut_ptr(),
            cusp_sp.as_mut_ptr(),
            ascmc_sp.as_mut_ptr(),
            serr_h.as_mut_ptr(),
        )
    };
    assert!(rc_h >= 0, "swe_houses_ex2 failed: {}", cstr_buf(&serr_h));
    let mut max_house_err = 0.0f64;
    for &(i, ref_c, ref_s) in upstream_cusps {
        let dc = ang_diff(cusps[i], ref_c);
        let ds = (cusp_sp[i] - ref_s).abs();
        // Cusp positions match to microarcseconds; cusp speeds use the same
        // central-difference convention as planet speeds (A3), so their legacy
        // analytic counterpart can differ by ~1e-4 deg/day.
        assert!(dc < 1e-6 && ds < 1e-4, "cusp {i}: dc={dc:.3e}, ds={ds:.3e}");
        max_house_err = max_house_err.max(dc).max(ds);
    }
    for &(i, ref_c, ref_s) in upstream_ascmc {
        let dc = ang_diff(ascmc[i], ref_c);
        let ds = (ascmc_sp[i] - ref_s).abs();
        assert!(dc < 1e-6 && ds < 1e-4, "ascmc {i}: dc={dc:.3e}, ds={ds:.3e}");
        max_house_err = max_house_err.max(dc).max(ds);
    }

    // Direct scalar Chebyshev smoke check (validates scalar/FFI linkage alongside SIMD swi_echeb3_simd)
    let coef = [0.25f64, -0.1, 0.03, -0.005, 0.001];
    let val = unsafe { swi_echeb(0.4, coef.as_ptr(), coef.len() as i32) };
    let dval = unsafe { swi_edcheb(0.4, coef.as_ptr(), coef.len() as i32) };
    assert!(val.is_finite() && dval.is_finite());

    println!(
        "Upstream DE441 .se1 parity verified ({} vectors + Placidus cusps/speeds): max_lon={:.3e} deg, max_lat={:.3e} deg, max_dist={:.3e} AU, max_spd={:.3e} deg/d, max_house={:.3e}",
        upstream_planets.len(),
        max_lon_err,
        max_lat_err,
        max_dist_err,
        max_spd_err,
        max_house_err
    );
}

#[derive(Clone)]
struct EpochRef {
    bd: BirthData,
    jd_ut: f64,
    valid_bodies: Vec<i32>,
    ecl_ref: Vec<[f64; 6]>,
    eq_ref: Vec<[f64; 6]>,
    ecl_sid_ref: Vec<[f64; 6]>,
    trop_chart_lon: Vec<(String, f64, f64)>, // (name, lon, speed)
    sid_chart_lon: Vec<(String, f64, f64)>,  // (name, lon, speed)
    trop_analysis: FullChartAnalysis,
    sid_analysis: FullChartAnalysis,
}

#[test]
fn test_12_thread_cache_concurrency_and_determinism() {
    let _guard = TEST_SERIAL_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    laminar_one::ensure_ephe_blob_mounted();

    let loc = make_greenwich_utc();
    let iflag_ecl = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let iflag_eq = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as i32;
    let iflag_sid = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL) as i32;

    let core_dates = [
        (-12000, 1u32, 1u32, "12000BCE"),
        (2000, 1, 1, "J2000"),
        (2026, 1, 1, "2026"),
    ];

    let trop_opts = ChartOptions {
        house_system: HouseSystem::WholeSign,
        zodiac: ZodiacCalculation::Tropical,
    };
    let sid_opts = ChartOptions {
        house_system: HouseSystem::WholeSign,
        zodiac: ZodiacCalculation::Sidereal {
            ayanamsa: Ayanamsa::Lahiri,
        },
    };

    // 1. Compute uncached single-threaded reference across 12000 BCE, J2000, and 2026
    clear_ephemeris_cache();
    let mut refs: Vec<EpochRef> = Vec::with_capacity(core_dates.len());

    for &(year, month, day, label) in &core_dates {
        let jd_ut = unsafe {
            swe_julday(
                year,
                month as i32,
                day as i32,
                12.0,
                SE_GREG_CAL as i32,
            )
        };
        let bd = BirthData {
            name: Some(label.to_string()),
            date: NaiveDate::from_ymd_opt(year, month, day).expect("valid NaiveDate"),
            time: BirthTime::Known {
                hour: 12,
                minute: 0,
                second: 0,
            },
            location: Some(loc.clone()),
            pronouns: None,
        };

        let valid_bodies: Vec<i32> = if year < 675 {
            DEFAULT_BODY_IDS
                .iter()
                .copied()
                .filter(|&id| id != SE_CHIRON as i32)
                .collect()
        } else {
            DEFAULT_BODY_IDS.to_vec()
        };

        let mut ecl_ref = Vec::with_capacity(valid_bodies.len());
        let mut eq_ref = Vec::with_capacity(valid_bodies.len());
        let mut ecl_sid_ref = Vec::with_capacity(valid_bodies.len());

        for &ipl in &valid_bodies {
            let mut xx_ecl = [0.0f64; 6];
            let mut xx_eq = [0.0f64; 6];
            let mut xx_sid = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];

            let rc1 = unsafe {
                swe_calc_ut(jd_ut, ipl, iflag_ecl, xx_ecl.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert!(rc1 >= 0, "Ref ecl failed {label} ipl={ipl}: {}", cstr_buf(&serr));

            let rc2 = unsafe {
                swe_calc_ut(jd_ut, ipl, iflag_eq, xx_eq.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert!(rc2 >= 0, "Ref eq failed {label} ipl={ipl}: {}", cstr_buf(&serr));

            unsafe {
                swe_set_sid_mode_if_changed(SE_SIDM_LAHIRI as i32, 0.0, 0.0);
            }
            let rc3 = unsafe {
                swe_calc_ut(jd_ut, ipl, iflag_sid, xx_sid.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert!(rc3 >= 0, "Ref sid failed {label} ipl={ipl}: {}", cstr_buf(&serr));

            ecl_ref.push(xx_ecl);
            eq_ref.push(xx_eq);
            ecl_sid_ref.push(xx_sid);
        }

        let ctx_trop = ExecCtx::root(OperationType::Other("RefTrop"));
        let (chart_trop, soa_trop) =
            match compute_chart_from_birth(&bd, Some(&loc), &trop_opts, &ctx_trop) {
                RecoveryResult::Success(res) => res,
                other => panic!("Tropical compute_chart_from_birth failed for {label}: {other:?}"),
            };
        assert!((chart_trop.jd_ut - jd_ut).abs() < 1e-12);

        let ctx_sid = ExecCtx::root(OperationType::Other("RefSid"));
        let (chart_sid, soa_sid) =
            match compute_chart_from_birth(&bd, Some(&loc), &sid_opts, &ctx_sid) {
                RecoveryResult::Success(res) => res,
                other => panic!("Sidereal compute_chart_from_birth failed for {label}: {other:?}"),
            };
        assert!((chart_sid.jd_ut - jd_ut).abs() < 1e-12);

        // Verify BodyState.speed is non-zero and matches swe_calc_ut xx_ecl[3]
        let mut trop_chart_lon = Vec::new();
        for body_state in &soa_trop.planets {
            if matches!(body_state.name.as_str(), "Ascendant" | "Midheaven" | "Descendant" | "IC" | "Vertex") {
                continue;
            }
            assert!(
                body_state.speed.is_finite() && body_state.speed != 0.0,
                "Expected non-zero Tropical BodyState.speed for {} at {label}",
                body_state.name
            );
            trop_chart_lon.push((body_state.name.clone(), body_state.lon, body_state.speed));
        }

        // Cross-check the first 10 major planets (Sun..Pluto) against swe_calc_ut speed directly
        for (idx, body_state) in soa_trop.planets.iter().take(10).enumerate() {
            assert!(
                (body_state.speed - ecl_ref[idx][3]).abs() < 1e-12,
                "Tropical BodyState.speed mismatch for {} at {label}: soa={} swe={}",
                body_state.name,
                body_state.speed,
                ecl_ref[idx][3]
            );
            assert!(
                ang_diff(body_state.lon, ecl_ref[idx][0]) < 1e-12,
                "Tropical BodyState.lon mismatch for {} at {label}: soa={} swe={}",
                body_state.name,
                body_state.lon,
                ecl_ref[idx][0]
            );
        }

        let mut sid_chart_lon = Vec::new();
        for body_state in &soa_sid.planets {
            if matches!(body_state.name.as_str(), "Ascendant" | "Midheaven" | "Descendant" | "IC" | "Vertex") {
                continue;
            }
            assert!(
                body_state.speed.is_finite() && body_state.speed != 0.0,
                "Expected non-zero Sidereal BodyState.speed for {} at {label}",
                body_state.name
            );
            sid_chart_lon.push((body_state.name.clone(), body_state.lon, body_state.speed));
        }

        for (idx, body_state) in soa_sid.planets.iter().take(10).enumerate() {
            assert!(
                (body_state.speed - ecl_sid_ref[idx][3]).abs() < 1e-12,
                "Sidereal BodyState.speed mismatch for {} at {label}: soa={} swe={}",
                body_state.name,
                body_state.speed,
                ecl_sid_ref[idx][3]
            );
            assert!(
                ang_diff(body_state.lon, ecl_sid_ref[idx][0]) < 1e-12,
                "Sidereal BodyState.lon mismatch for {} at {label}: soa={} swe={}",
                body_state.name,
                body_state.lon,
                ecl_sid_ref[idx][0]
            );
        }

        let trop_analysis =
            compute_full_chart_analysis(jd_ut, loc.latitude, loc.longitude, "W", None, &[])
                .expect("Tropical full chart analysis should succeed");
        assert!(
            trop_analysis.ephemeris_source.contains("DE441"),
            "Expected DE441 ephemeris_source, got {}",
            trop_analysis.ephemeris_source
        );

        let sid_analysis = compute_full_chart_analysis(
            jd_ut,
            loc.latitude,
            loc.longitude,
            "W",
            Some(Ayanamsa::Lahiri.code()),
            &[],
        )
        .expect("Sidereal Lahiri full chart analysis should succeed");
        assert!(
            sid_analysis.ephemeris_source.contains("DE441"),
            "Expected DE441 ephemeris_source in sidereal mode, got {}",
            sid_analysis.ephemeris_source
        );

        refs.push(EpochRef {
            bd,
            jd_ut,
            valid_bodies,
            ecl_ref,
            eq_ref,
            ecl_sid_ref,
            trop_chart_lon,
            sid_chart_lon,
            trop_analysis,
            sid_analysis,
        });
    }

    // Batch reference for 16 epochs (>= 16 activates Rayon time-sharded batch path)
    let batch_bodies: Vec<i32> = DEFAULT_BODY_IDS
        .iter()
        .copied()
        .filter(|&id| id != SE_CHIRON as i32)
        .collect();
    let mut batch_jds: Vec<f64> = refs.iter().map(|r| r.jd_ut).collect();
    for k in 0..13 {
        batch_jds.push(2451545.0 + (k as f64 + 1.0) * 19.25);
    }
    let mut batch_ref_lons = vec![0.0f64; batch_jds.len() * batch_bodies.len()];
    let mut batch_ref_lats = vec![0.0f64; batch_jds.len() * batch_bodies.len()];
    let mut batch_ref_dists = vec![0.0f64; batch_jds.len() * batch_bodies.len()];
    for (ji, &jd) in batch_jds.iter().enumerate() {
        for (bi, &ipl) in batch_bodies.iter().enumerate() {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe { swe_calc_ut(jd, ipl, iflag_ecl, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(rc >= 0);
            let idx = bi * batch_jds.len() + ji;
            batch_ref_lons[idx] = xx[0];
            batch_ref_lats[idx] = xx[1];
            batch_ref_dists[idx] = xx[2];
        }
    }

    // 2. Hammer concurrently with 12 OS threads on clean shared cache
    clear_ephemeris_cache();

    let max_diff_mutex = Mutex::new(0.0f64);
    std::thread::scope(|s| {
        for tid in 0..12usize {
            let refs = &refs;
            let loc = &loc;
            let trop_opts = &trop_opts;
            let sid_opts = &sid_opts;
            let batch_bodies = &batch_bodies;
            let batch_jds = &batch_jds;
            let batch_ref_lons = &batch_ref_lons;
            let batch_ref_lats = &batch_ref_lats;
            let batch_ref_dists = &batch_ref_dists;
            let max_diff_mutex = &max_diff_mutex;

            s.spawn(move || {
                let mut local_max_diff = 0.0f64;
                let distinct_jd = 2445000.5 + (tid as f64) * 137.5;

                for iter in 0..8usize {
                    // Mix shared core epochs (12000 BCE, J2000, 2026) and distinct per-thread epochs
                    let mut xx_distinct = [0.0f64; 6];
                    let mut serr = [0 as c_char; 256];
                    let rc_d = unsafe {
                        swe_calc_ut(
                            distinct_jd + (iter as f64) * 0.5,
                            SE_MOON as i32,
                            iflag_ecl,
                            xx_distinct.as_mut_ptr(),
                            serr.as_mut_ptr(),
                        )
                    };
                    assert!(rc_d >= 0 && xx_distinct[0].is_finite());

                    for r in refs.iter() {
                        // a) swe_calc_ut ecliptic, equatorial, and sidereal Lahiri
                        for (bi, &ipl) in r.valid_bodies.iter().enumerate() {
                            let mut xx_ecl = [0.0f64; 6];
                            let mut xx_eq = [0.0f64; 6];
                            let mut xx_sid = [0.0f64; 6];
                            let rc1 = unsafe {
                                swe_calc_ut(
                                    r.jd_ut,
                                    ipl,
                                    iflag_ecl,
                                    xx_ecl.as_mut_ptr(),
                                    serr.as_mut_ptr(),
                                )
                            };
                            assert!(rc1 >= 0);
                            let rc2 = unsafe {
                                swe_calc_ut(
                                    r.jd_ut,
                                    ipl,
                                    iflag_eq,
                                    xx_eq.as_mut_ptr(),
                                    serr.as_mut_ptr(),
                                )
                            };
                            assert!(rc2 >= 0);
                            unsafe {
                                swe_set_sid_mode_if_changed(SE_SIDM_LAHIRI as i32, 0.0, 0.0);
                            }
                            let rc3 = unsafe {
                                swe_calc_ut(
                                    r.jd_ut,
                                    ipl,
                                    iflag_sid,
                                    xx_sid.as_mut_ptr(),
                                    serr.as_mut_ptr(),
                                )
                            };
                            assert!(rc3 >= 0);

                            local_max_diff = local_max_diff
                                .max(ang_diff(xx_ecl[0], r.ecl_ref[bi][0]))
                                .max((xx_ecl[1] - r.ecl_ref[bi][1]).abs())
                                .max((xx_ecl[3] - r.ecl_ref[bi][3]).abs())
                                .max(ang_diff(xx_eq[0], r.eq_ref[bi][0]))
                                .max((xx_eq[1] - r.eq_ref[bi][1]).abs())
                                .max(ang_diff(xx_sid[0], r.ecl_sid_ref[bi][0]))
                                .max((xx_sid[1] - r.ecl_sid_ref[bi][1]).abs())
                                .max((xx_sid[3] - r.ecl_sid_ref[bi][3]).abs());
                        }

                        // b) compute_chart_from_birth Tropical & Sidereal Lahiri interleaved
                        let ctx = ExecCtx::root(OperationType::Other("MTChart"));
                        let (_, soa_trop) =
                            match compute_chart_from_birth(&r.bd, Some(loc), trop_opts, &ctx) {
                                RecoveryResult::Success(res) => res,
                                other => panic!("MT Tropical chart failed: {other:?}"),
                            };
                        let trop_bodies: Vec<_> = soa_trop
                            .planets
                            .iter()
                            .filter(|p| !matches!(p.name.as_str(), "Ascendant" | "Midheaven" | "Descendant" | "IC" | "Vertex"))
                            .collect();
                        assert_eq!(trop_bodies.len(), r.trop_chart_lon.len());
                        for (idx, bs) in trop_bodies.iter().enumerate() {
                            assert_eq!(bs.name, r.trop_chart_lon[idx].0);
                            assert!(bs.speed != 0.0 && bs.speed.is_finite());
                            local_max_diff = local_max_diff
                                .max(ang_diff(bs.lon, r.trop_chart_lon[idx].1))
                                .max((bs.speed - r.trop_chart_lon[idx].2).abs());
                        }

                        let (_, soa_sid) =
                            match compute_chart_from_birth(&r.bd, Some(loc), sid_opts, &ctx) {
                                RecoveryResult::Success(res) => res,
                                other => panic!("MT Sidereal chart failed: {other:?}"),
                            };
                        let sid_bodies: Vec<_> = soa_sid
                            .planets
                            .iter()
                            .filter(|p| !matches!(p.name.as_str(), "Ascendant" | "Midheaven" | "Descendant" | "IC" | "Vertex"))
                            .collect();
                        assert_eq!(sid_bodies.len(), r.sid_chart_lon.len());
                        for (idx, bs) in sid_bodies.iter().enumerate() {
                            assert_eq!(bs.name, r.sid_chart_lon[idx].0);
                            assert!(bs.speed != 0.0 && bs.speed.is_finite());
                            local_max_diff = local_max_diff
                                .max(ang_diff(bs.lon, r.sid_chart_lon[idx].1))
                                .max((bs.speed - r.sid_chart_lon[idx].2).abs());
                        }

                        // c) compute_full_chart_analysis Tropical & Sidereal
                        let ana_trop = compute_full_chart_analysis(
                            r.jd_ut,
                            loc.latitude,
                            loc.longitude,
                            "W",
                            None,
                            &[],
                        )
                        .expect("MT Tropical analysis failed");
                        assert!(ana_trop.ephemeris_source.contains("DE441"));
                        assert_eq!(ana_trop.planets.len(), r.trop_analysis.planets.len());
                        for (pa, pb) in ana_trop.planets.iter().zip(r.trop_analysis.planets.iter())
                        {
                            local_max_diff = local_max_diff
                                .max(ang_diff(pa.lon, pb.lon))
                                .max((pa.speed_lon - pb.speed_lon).abs())
                                .max(ang_diff(pa.ra, pb.ra))
                                .max((pa.dec - pb.dec).abs());
                        }

                        let ana_sid = compute_full_chart_analysis(
                            r.jd_ut,
                            loc.latitude,
                            loc.longitude,
                            "W",
                            Some(Ayanamsa::Lahiri.code()),
                            &[],
                        )
                        .expect("MT Sidereal analysis failed");
                        assert!(ana_sid.ephemeris_source.contains("DE441"));
                        assert_eq!(ana_sid.planets.len(), r.sid_analysis.planets.len());
                        for (pa, pb) in ana_sid.planets.iter().zip(r.sid_analysis.planets.iter()) {
                            local_max_diff = local_max_diff
                                .max(ang_diff(pa.lon, pb.lon))
                                .max((pa.speed_lon - pb.speed_lon).abs())
                                .max(ang_diff(pa.ra, pb.ra))
                                .max((pa.dec - pb.dec).abs());
                        }
                    }

                    // d) parallel_get_chart_planets_batch across 16 epochs concurrently
                    let mut b_lons = vec![0.0f64; batch_jds.len() * batch_bodies.len()];
                    let mut b_lats = vec![0.0f64; batch_jds.len() * batch_bodies.len()];
                    let mut b_dists = vec![0.0f64; batch_jds.len() * batch_bodies.len()];
                    let cnt = parallel_get_chart_planets_batch(
                        batch_jds,
                        batch_bodies,
                        &mut b_lons,
                        &mut b_lats,
                        &mut b_dists,
                    );
                    assert_eq!(cnt, batch_bodies.len());
                    for idx in 0..b_lons.len() {
                        local_max_diff = local_max_diff
                            .max(ang_diff(b_lons[idx], batch_ref_lons[idx]))
                            .max((b_lats[idx] - batch_ref_lats[idx]).abs())
                            .max((b_dists[idx] - batch_ref_dists[idx]).abs());
                    }
                }

                assert!(
                    local_max_diff < 1e-12,
                    "Thread {tid} exceeded 1e-12 deg tolerance: max_diff={local_max_diff:.3e}"
                );
                let mut gmax = max_diff_mutex.lock().unwrap();
                *gmax = gmax.max(local_max_diff);
            });
        }
    });

    let global_max_diff = *max_diff_mutex.lock().unwrap();
    let (pos_hits, pos_misses, frame_hits, frame_misses) = get_ephemeris_cache_stats();
    println!(
        "12-thread concurrency verified: max_diff={:.3e} deg, cache stats: pos_hits={}, pos_misses={}, frame_hits={}, frame_misses={}",
        global_max_diff, pos_hits, pos_misses, frame_hits, frame_misses
    );
    assert!(global_max_diff < 1e-12);
    assert!(
        pos_hits > 0 && frame_hits > 0,
        "Expected pos_hits > 0 && frame_hits > 0, got pos_hits={pos_hits}, pos_misses={pos_misses}, frame_hits={frame_hits}, frame_misses={frame_misses}"
    );
}
