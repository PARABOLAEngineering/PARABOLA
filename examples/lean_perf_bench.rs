use std::hint::black_box;
use std::time::Instant;

use parabola::analysis::{compute_full_chart_analysis_with_sidereal, search_cities};
use parabola::importer::parse_line_fuzzy;
use parabola::location::LOCATIONS_DB;

fn main() {
    // Warm lazy statics
    let _ = LOCATIONS_DB.count;
    let _ = compute_full_chart_analysis_with_sidereal(
        2451545.0,
        51.5072,
        -0.1276,
        "P",
        None,
        None,
        &[],
    );

    // 1. parse_line_fuzzy x 1,000
    let sample_lines = [
        "12 Ada Lovelace  Dec. 10, 1815  1:00 pm  London, England --cases \"math, computing\"",
        "Nikola Tesla\tJuly 10, 1856 12:00 AM\tSmiljan, Croatia --event",
        "Galileo Galilei  Feb 15, 1564 15:30  Pisa, Italy",
    ];
    let t_parse = Instant::now();
    let mut parse_hits = 0usize;
    for i in 0..1000 {
        let line = sample_lines[i % sample_lines.len()];
        if let Some(p) = parse_line_fuzzy(black_box(line)) {
            parse_hits += p.name.len();
        }
    }
    let dt_parse = t_parse.elapsed();

    // 2. search_cities x 200 across 5 city strings
    let queries = ["London", "New York, US", "Tokyo", "Fairfax, VA", "Zermatt"];
    let t_city = Instant::now();
    let mut city_hits = 0usize;
    for i in 0..200 {
        let q = queries[i % queries.len()];
        let res = search_cities(black_box(q), 15);
        city_hits += res.len();
    }
    let dt_city = t_city.elapsed();

    // 3a. compute_full_chart_analysis_with_sidereal (cached same JD x 1,000)
    let t_chart_cached = Instant::now();
    let mut lon_acc = 0.0f64;
    for _ in 0..1000 {
        let a = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            51.5072,
            -0.1276,
            "P",
            None,
            None,
            &[],
        )
        .unwrap();
        lon_acc += a.planets[0].lon + a.planets[0].ra;
    }
    let dt_chart_cached = t_chart_cached.elapsed();

    // 3b. compute_full_chart_analysis_with_sidereal (distinct JDs x 1,000)
    let t_chart_distinct = Instant::now();
    for i in 0..1000 {
        let jd = 2451545.0 + (i as f64) * 0.37;
        let a = compute_full_chart_analysis_with_sidereal(
            black_box(jd),
            51.5072,
            -0.1276,
            "P",
            None,
            None,
            &[],
        )
        .unwrap();
        lon_acc += a.planets[0].lon + a.planets[0].ra;
    }
    let dt_chart_distinct = t_chart_distinct.elapsed();

    println!(
        "BENCH parse_line_fuzzy_1000_ms={:.3} parse_hits={}",
        dt_parse.as_secs_f64() * 1000.0,
        parse_hits
    );
    println!(
        "BENCH search_cities_200_ms={:.3} city_hits={}",
        dt_city.as_secs_f64() * 1000.0,
        city_hits
    );
    println!(
        "BENCH chart_cached_1000_ms={:.3} chart_distinct_1000_ms={:.3} checksum={:.6}",
        dt_chart_cached.as_secs_f64() * 1000.0,
        dt_chart_distinct.as_secs_f64() * 1000.0,
        lon_acc
    );
}
