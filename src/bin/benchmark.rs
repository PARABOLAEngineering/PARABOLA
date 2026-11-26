use std::time::Instant;
use std::os::raw::c_char;

use chrono::NaiveDate;
use laminar_one::bindings::{
    SE_SUN, SE_MOON, SE_MERCURY, SE_VENUS, SE_MARS, SE_JUPITER, SE_SATURN, SE_URANUS, SE_NEPTUNE, SE_PLUTO, SE_CHIRON,
    SEFLG_SWIEPH, SEFLG_SPEED, swe_calcvec_ut, swe_houses_ex2
};
use laminar_one::engine::{parallel_get_chart_planets_batch, parallel_get_chart_houses_batch, init_engine};
use laminar_one::{clear_ephemeris_cache, get_ephemeris_cache_stats};
use parabola::birthdata::{BirthData, BirthTime};
use parabola::location::Location;
use parabola::ops::{ChartOptions, compute_chart_from_birth};
use parabola::runtime::{ExecCtx, OperationType};
use rayon::prelude::*;

fn make_london() -> Location {
    Location {
        geonameid: 0,
        name: "London".to_string(),
        asciiname: "London".to_string(),
        alternatenames: vec![],
        latitude: 51.5072,
        longitude: -0.1276,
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
        timezone: "Europe/London".to_string(),
        modification_date: String::new(),
    }
}

fn main() {
    parabola::ensure_ephe_blob_mounted();
    let n_jds = 100_000;
    let max_planets = 11;
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    
    // Default system: Placidus ('P')
    let hsys = b'P' as i32;

    println!("Initializing engine & LocationDB...");
    init_engine("data"); // Ensures cities500.tsv is loaded if it exists

    println!("Generating {} Julian Dates...", n_jds);
    let mut jd_uts = Vec::with_capacity(n_jds);
    let mut geolats = Vec::with_capacity(n_jds);
    let mut geolons = Vec::with_capacity(n_jds);
    for i in 0..n_jds {
        // Start around JD 2451545.0 (Jan 1, 2000) and step by 1 hour
        jd_uts.push(2451545.0 + (i as f64) / 24.0);
        geolats.push(51.5072); // London latitude
        geolons.push(-0.1276); // London longitude
    }

    // ============================================
    // PLANETS BENCHMARK
    // ============================================
    println!("\n=== PLANETS BENCHMARK ===");
    println!("Running baseline Swiss Ephemeris (Sequential planets)...");
    
    let mut seq_lons = vec![0.0; n_jds * max_planets];
    let mut seq_lats = vec![0.0; n_jds * max_planets];
    let mut seq_dists = vec![0.0; n_jds * max_planets];

    let planets = [
        SE_SUN, SE_MOON, SE_MERCURY, SE_VENUS, SE_MARS, SE_JUPITER, SE_SATURN, SE_URANUS, SE_NEPTUNE, SE_PLUTO, SE_CHIRON
    ];
    let planets_i32: Vec<i32> = planets.iter().map(|&p| p as i32).collect();

    clear_ephemeris_cache();
    let start_seq = Instant::now();
    for i in 0..max_planets {
        let mut serr = [0 as c_char; 256];
        unsafe {
            let p_lons = seq_lons.as_mut_ptr().add(i * n_jds);
            let p_lats = seq_lats.as_mut_ptr().add(i * n_jds);
            let p_dists = seq_dists.as_mut_ptr().add(i * n_jds);

            swe_calcvec_ut(
                planets_i32[i],
                iflag,
                jd_uts.as_ptr(),
                n_jds as i32,
                p_lons,
                p_lats,
                p_dists,
                1,
                serr.as_mut_ptr(),
            );
        }
    }
    let seq_duration_planets = start_seq.elapsed();
    let seq_calcs_planets = (n_jds * max_planets) as f64;
    let seq_cps_planets = seq_calcs_planets / seq_duration_planets.as_secs_f64();
    println!("Baseline (Sequential) planets took: {:?}", seq_duration_planets);
    println!("Baseline Planets Calcs/sec: {:.2}", seq_cps_planets);

    println!("\nRunning New Engine (Parallel time-sharded planets, cold cache)...");
    
    let mut par_lons = vec![0.0; n_jds * max_planets];
    let mut par_lats = vec![0.0; n_jds * max_planets];
    let mut par_dists = vec![0.0; n_jds * max_planets];

    clear_ephemeris_cache();
    let start_par = Instant::now();
    parallel_get_chart_planets_batch(
        &jd_uts,
        &planets_i32,
        &mut par_lons,
        &mut par_lats,
        &mut par_dists,
    );
    let par_duration_planets = start_par.elapsed();
    let par_cps_planets = seq_calcs_planets / par_duration_planets.as_secs_f64();
    println!("New Engine (Parallel) planets took: {:?}", par_duration_planets);
    println!("New Engine Planets Calcs/sec: {:.2}", par_cps_planets);
    
    println!("\nPlanets Speedup: {:.2}x", seq_duration_planets.as_secs_f64() / par_duration_planets.as_secs_f64());

    println!("\nVerifying planets accuracy (< 1e-12)...");
    let mut is_accurate = true;
    let mut max_diff = 0.0f64;
    for i in 0..seq_lons.len() {
        let d = (seq_lons[i] - par_lons[i]).abs();
        if d > max_diff {
            max_diff = d;
        }
        if d > 1e-12 {
            println!("Mismatch at index {}: seq={} par={} diff={}", i, seq_lons[i], par_lons[i], d);
            is_accurate = false;
            break;
        }
    }

    if is_accurate {
        println!("Planets Accuracy Verified! (max diff = {:.3e})", max_diff);
    } else {
        println!("Planets Accuracy Check Failed!");
    }

    // ============================================
    // HOUSES BENCHMARK
    // ============================================
    println!("\n=== HOUSES BENCHMARK ===");
    println!("Running baseline Swiss Ephemeris (Sequential houses)...");

    let mut seq_cusps = vec![0.0; n_jds * 13];
    let mut seq_ascmc = vec![0.0; n_jds * 10];

    let start_seq_houses = Instant::now();
    for i in 0..n_jds {
        let mut cusps = [0.0; 13];
        let mut ascmc = [0.0; 10];
        let mut cusp_speed = [0.0; 13];
        let mut ascmc_speed = [0.0; 10];
        let mut serr = [0 as c_char; 256];

        let jd = jd_uts[i];
        let geolat = geolats[i];
        let geolon = geolons[i];

        unsafe {
            swe_houses_ex2(
                jd,
                iflag,
                geolat,
                geolon,
                hsys,
                cusps.as_mut_ptr(),
                ascmc.as_mut_ptr(),
                cusp_speed.as_mut_ptr(),
                ascmc_speed.as_mut_ptr(),
                serr.as_mut_ptr(),
            );
        }

        for j in 0..13 {
            seq_cusps[i * 13 + j] = cusps[j];
        }
        for j in 0..10 {
            seq_ascmc[i * 10 + j] = ascmc[j];
        }
    }
    let seq_duration_houses = start_seq_houses.elapsed();
    let seq_calcs_houses = n_jds as f64;
    let seq_cps_houses = seq_calcs_houses / seq_duration_houses.as_secs_f64();
    println!("Baseline (Sequential) houses took: {:?}", seq_duration_houses);
    println!("Baseline Houses Calcs/sec: {:.2}", seq_cps_houses);

    println!("\nRunning New Engine (Parallel houses)...");

    let mut par_cusps = vec![0.0; n_jds * 13];
    let mut par_ascmc = vec![0.0; n_jds * 10];

    let start_par_houses = Instant::now();
    parallel_get_chart_houses_batch(
        &jd_uts,
        &geolats,
        &geolons,
        hsys,
        &mut par_cusps,
        &mut par_ascmc,
    );
    let par_duration_houses = start_par_houses.elapsed();
    let par_cps_houses = seq_calcs_houses / par_duration_houses.as_secs_f64();
    println!("New Engine (Parallel) houses took: {:?}", par_duration_houses);
    println!("New Engine Houses Calcs/sec: {:.2}", par_cps_houses);

    println!("\nHouses Speedup: {:.2}x", seq_duration_houses.as_secs_f64() / par_duration_houses.as_secs_f64());

    println!("\nVerifying houses accuracy (< 1e-12)...");
    let mut is_accurate = true;
    for i in 0..seq_cusps.len() {
        if (seq_cusps[i] - par_cusps[i]).abs() > 1e-12 {
            println!("Mismatch at cusp index {}: seq={} par={}", i, seq_cusps[i], par_cusps[i]);
            is_accurate = false;
            break;
        }
    }
    for i in 0..seq_ascmc.len() {
        if (seq_ascmc[i] - par_ascmc[i]).abs() > 1e-12 {
            println!("Mismatch at ascmc index {}: seq={} par={}", i, seq_ascmc[i], par_ascmc[i]);
            is_accurate = false;
            break;
        }
    }

    if is_accurate {
        println!("Houses Accuracy Verified!");
    } else {
        println!("Houses Accuracy Check Failed!");
    }

    // ============================================
    // 10,000 COLD DISTINCT-JD FULL CHARTS
    // ============================================
    println!("\n=== 10,000 COLD DISTINCT-JD FULL CHARTS ===");
    let loc = make_london();
    let options = ChartOptions::default();
    let base_date = NaiveDate::from_ymd_opt(1950, 1, 1).unwrap();
    let births: Vec<BirthData> = (0..10_000)
        .map(|i| {
            let d = base_date + chrono::Duration::days(i as i64);
            BirthData {
                name: None,
                date: d,
                time: BirthTime::Known {
                    hour: (i % 24) as u8,
                    minute: ((i * 7) % 60) as u8,
                    second: 0,
                },
                location: Some(loc.clone()),
                pronouns: None,
            }
        })
        .collect();

    clear_ephemeris_cache();
    let start_cold_seq = Instant::now();
    let ctx_seq = ExecCtx::root(OperationType::Other("ColdChartSeq"));
    let mut min_planets_seq = usize::MAX;
    for bd in &births {
        if let parabola::error::RecoveryResult::Success((chart, _)) =
            compute_chart_from_birth(bd, Some(&loc), &options, &ctx_seq)
        {
            if chart.planets.len() < min_planets_seq {
                min_planets_seq = chart.planets.len();
            }
        }
    }
    let cold_seq_dur = start_cold_seq.elapsed();
    println!(
        "Single-thread 10,000 cold distinct charts: {:?} ({:?}/chart, min_bodies={})",
        cold_seq_dur,
        cold_seq_dur / 10_000,
        min_planets_seq
    );
    assert_eq!(min_planets_seq, 16, "Expected all 16 bodies (Sun..Vesta) in seq charts");

    clear_ephemeris_cache();
    let start_cold_par = Instant::now();
    let min_planets_par = std::sync::atomic::AtomicUsize::new(usize::MAX);
    births.par_iter().for_each(|bd| {
        let ctx_par = ExecCtx::root(OperationType::Other("ColdChartPar"));
        if let parabola::error::RecoveryResult::Success((chart, _)) =
            compute_chart_from_birth(bd, Some(&loc), &options, &ctx_par)
        {
            min_planets_par.fetch_min(chart.planets.len(), std::sync::atomic::Ordering::Relaxed);
        }
    });
    let cold_par_dur = start_cold_par.elapsed();
    let min_par_val = min_planets_par.load(std::sync::atomic::Ordering::Relaxed);
    println!(
        "12-thread Rayon 10,000 cold distinct charts: {:?} ({:?}/chart, speedup {:.2}x, min_bodies={})",
        cold_par_dur,
        cold_par_dur / 10_000,
        cold_seq_dur.as_secs_f64() / cold_par_dur.as_secs_f64(),
        min_par_val
    );
    assert_eq!(min_par_val, 16, "Expected all 16 bodies (Sun..Vesta) in par charts");

    // ============================================
    // 12-THREAD CONTENDED SHARED-EPOCH BENCHMARK
    // ============================================
    println!("\n=== 12-THREAD CONTENDED SHARED-EPOCH BENCHMARK ===");
    clear_ephemeris_cache();
    let shared_epochs: Vec<f64> = (0..128).map(|i| 2451545.0 + (i as f64) * 0.25).collect();
    let total_outer = 12 * 2000;
    let start_shared = Instant::now();
    (0..total_outer).into_par_iter().for_each(|iter_idx| {
        let jd = shared_epochs[iter_idx % shared_epochs.len()];
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        for &body_id in &planets_i32 {
            unsafe {
                laminar_one::bindings::swe_calc_ut(
                    jd,
                    body_id,
                    iflag,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                );
            }
        }
    });
    let shared_dur = start_shared.elapsed();
    let total_calcs = (total_outer * planets_i32.len()) as f64;
    let (pos_hits, pos_misses, frame_hits, frame_misses) = get_ephemeris_cache_stats();
    println!(
        "12-thread contended shared-epoch ({} calcs across {} epochs): {:?} ({:.2} M calcs/sec)",
        total_calcs as u64,
        shared_epochs.len(),
        shared_dur,
        (total_calcs / shared_dur.as_secs_f64()) / 1e6
    );
    println!(
        "Cache stats: pos_hits={}, pos_misses={}, frame_hits={}, frame_misses={}",
        pos_hits, pos_misses, frame_hits, frame_misses
    );
    (0..total_outer).into_par_iter().for_each(|iter_idx| {
        let jd = shared_epochs[iter_idx % shared_epochs.len()];
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        for &body_id in &planets_i32 {
            unsafe {
                laminar_one::bindings::swe_calc_ut(
                    jd,
                    body_id,
                    iflag,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                );
            }
        }
    });
    let (ph2, pm2, fh2, fm2) = get_ephemeris_cache_stats();
    println!(
        "Warm pass delta: pos_hits={}, pos_misses={}, frame_hits={}, frame_misses={}",
        ph2 - pos_hits, pm2 - pos_misses, fh2 - frame_hits, fm2 - frame_misses
    );
}
