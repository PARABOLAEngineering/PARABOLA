//! Planetary cyclic index (H.-J. Gouchon, tested and popularised by André
//! Barbault): the sum of the ten angular distances (each 0..180°) between
//! every pair of Jupiter, Saturn, Uranus, Neptune and Pluto. The formula's
//! bound is 0..1800°, but five points can't all be pairwise opposite, so the
//! index never exceeds 1080° (and sits on that ceiling whenever the five are
//! evenly spread). Low values mean the five are bunched together and their
//! cycles restart together; high values mean they are spread out.
//!
//! The index uses only longitude differences, so it is the same in the
//! tropical and sidereal zodiacs. Geocentric longitudes come from the engine,
//! which takes ~2 ms per fresh position; monthly values for 1800-2100 are
//! therefore read from a table generated from the engine (see the ignored
//! `regenerate_monthly_table` test), and everything else is computed live.

use laminar_one::bindings::{SE_JUPITER, SE_NEPTUNE, SE_PLUTO, SE_SATURN, SE_URANUS};
use laminar_one::engine::parallel_get_chart_planets_batch;
use serde::{Deserialize, Serialize};

/// The five bodies, fastest mean motion first: in each pair the first body is
/// the faster one, which decides waxing (moving away from conjunction) or waning.
pub const CYCLIC_BODIES: [i32; 5] = [
    SE_JUPITER as i32,
    SE_SATURN as i32,
    SE_URANUS as i32,
    SE_NEPTUNE as i32,
    SE_PLUTO as i32,
];

/// Most samples one series request may ask for.
pub const MAX_SERIES_SAMPLES: usize = 200_000;
/// Most samples computed live (not from the table): about 40 s of engine time.
pub const MAX_LIVE_SAMPLES: usize = 4_000;

/// The bundled monthly table: 1 Jan 1800 0h UT, every 365.25/12 days, through 2100.
pub const TABLE_START_JD: f64 = 2_378_496.5;
pub const TABLE_STEP_DAYS: f64 = 365.25 / 12.0;
pub const TABLE_COUNT: usize = 3601;
const TABLE_TEXT: &str = include_str!("../data/cyclic_index_monthly_1800_2100.dat");

/// Default extremum window: a turning point must be the lowest (or highest)
/// value within this many days either side. Five years keeps the major
/// troughs and crests and drops the ripples of Jupiter's yearly retrogrades.
pub const DEFAULT_EXTREMUM_WINDOW_DAYS: f64 = 5.0 * 365.25;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CyclicPair {
    /// Faster body of the pair (English name, as `bodies::body_name`).
    pub a: String,
    pub b: String,
    /// Shortest angular distance, 0..=180°.
    pub angle: f64,
    /// True from conjunction to opposition (the faster body pulling ahead).
    pub waxing: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CyclicIndexAt {
    pub jd_ut: f64,
    /// Sum of the ten pair angles, 0..=1800°.
    pub value: f64,
    /// Smallest arc of the zodiac holding all five bodies, 0..360°.
    pub span: f64,
    pub longitudes: Vec<f64>,
    pub pairs: Vec<CyclicPair>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CyclicExtremum {
    /// Sample date; accurate to the series step.
    pub jd_ut: f64,
    pub value: f64,
    pub is_max: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CyclicIndexSeries {
    pub start_jd: f64,
    pub step_days: f64,
    /// Sample `i` is at `start_jd + i * step_days`.
    pub values: Vec<f64>,
    pub extrema: Vec<CyclicExtremum>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CyclicIndexReport {
    pub at: CyclicIndexAt,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub series: Option<CyclicIndexSeries>,
}

/// Shortest angular distance between two longitudes, 0..=180°.
pub fn separation(a: f64, b: f64) -> f64 {
    let d = (a - b).rem_euclid(360.0);
    if d > 180.0 { 360.0 - d } else { d }
}

/// Cyclic index of five longitudes (any order).
pub fn index_of(lons: &[f64; 5]) -> f64 {
    let mut sum = 0.0;
    for i in 0..5 {
        for j in i + 1..5 {
            sum += separation(lons[i], lons[j]);
        }
    }
    sum
}

/// Smallest arc holding every longitude: 360° minus the widest empty gap.
pub fn span_of(lons: &[f64]) -> f64 {
    let mut s: Vec<f64> = lons.iter().map(|l| l.rem_euclid(360.0)).collect();
    s.sort_by(f64::total_cmp);
    let mut gap = s[0] + 360.0 - s[s.len() - 1];
    for w in s.windows(2) {
        gap = gap.max(w[1] - w[0]);
    }
    360.0 - gap
}

fn longitudes(jds: &[f64]) -> Result<Vec<f64>, String> {
    let mut lons = Vec::with_capacity(jds.len() * CYCLIC_BODIES.len());
    let (mut lon, mut lat, mut dist) = ([f64::NAN], [f64::NAN], [f64::NAN]);
    // One body and one date per call: multi-date batches were no faster here.
    for id in CYCLIC_BODIES {
        for &jd in jds {
            lon[0] = f64::NAN;
            parallel_get_chart_planets_batch(&[jd], &[id], &mut lon, &mut lat, &mut dist);
            lons.push(lon[0]);
        }
    }
    if lons.iter().any(|l| !l.is_finite()) {
        return Err("The ephemeris has no outer-planet positions for part of this range".into());
    }
    Ok(lons) // body-major: body b, sample k at b * jds.len() + k
}

fn live_values(jds: &[f64]) -> Result<Vec<f64>, String> {
    let n = jds.len();
    let l = longitudes(jds)?;
    Ok((0..n).map(|k| index_of(&[l[k], l[n + k], l[2 * n + k], l[3 * n + k], l[4 * n + k]])).collect())
}

fn table() -> &'static [f64] {
    static TABLE: std::sync::OnceLock<Vec<f64>> = std::sync::OnceLock::new();
    TABLE.get_or_init(|| {
        TABLE_TEXT
            .lines()
            .filter(|l| !l.starts_with('#') && !l.trim().is_empty())
            .filter_map(|l| l.trim().parse().ok())
            .collect()
    })
}

/// The table's value when `jd` falls on one of its monthly nodes.
fn table_value(jd: f64) -> Option<f64> {
    let k = (jd - TABLE_START_JD) / TABLE_STEP_DAYS;
    let r = k.round();
    if (k - r).abs() > 1e-6 || r < 0.0 {
        return None;
    }
    table().get(r as usize).copied()
}

/// The index, the span and the ten pairs at one moment.
pub fn cyclic_index_at(jd_ut: f64) -> Result<CyclicIndexAt, String> {
    let l = longitudes(&[jd_ut])?;
    let lons = [l[0], l[1], l[2], l[3], l[4]];
    let mut pairs = Vec::with_capacity(10);
    for i in 0..5 {
        for j in i + 1..5 {
            pairs.push(CyclicPair {
                a: crate::bodies::body_name(CYCLIC_BODIES[i]),
                b: crate::bodies::body_name(CYCLIC_BODIES[j]),
                angle: separation(lons[i], lons[j]),
                waxing: (lons[i] - lons[j]).rem_euclid(360.0) < 180.0,
            });
        }
    }
    Ok(CyclicIndexAt { jd_ut, value: index_of(&lons), span: span_of(&lons), longitudes: lons.to_vec(), pairs })
}

/// Index values from `start_jd` to `end_jd` (inclusive) every `step_days`.
pub fn cyclic_index_values(start_jd: f64, end_jd: f64, step_days: f64) -> Result<Vec<f64>, String> {
    if !(start_jd.is_finite() && end_jd.is_finite() && step_days.is_finite()) || step_days <= 0.0 || end_jd < start_jd {
        return Err("The range needs a start before its end and a positive step".into());
    }
    let count = ((end_jd - start_jd) / step_days).floor() as usize + 1;
    if count > MAX_SERIES_SAMPLES {
        return Err(format!("That range needs {count} samples; use a larger step (at most {MAX_SERIES_SAMPLES})"));
    }
    let jds: Vec<f64> = (0..count).map(|k| start_jd + k as f64 * step_days).collect();
    let mut values: Vec<Option<f64>> = jds.iter().map(|&jd| table_value(jd)).collect();
    let missing: Vec<usize> = (0..count).filter(|&k| values[k].is_none()).collect();
    if missing.len() > MAX_LIVE_SAMPLES {
        return Err(format!(
            "That range needs {} samples computed one by one; use a larger step (at most {MAX_LIVE_SAMPLES}), \
             or monthly steps from 1 Jan 1800, which are ready-made through 2100",
            missing.len()
        ));
    }
    let live = live_values(&missing.iter().map(|&k| jds[k]).collect::<Vec<_>>())?;
    for (k, v) in missing.into_iter().zip(live) {
        values[k] = Some(v);
    }
    Ok(values.into_iter().flatten().collect())
}

/// Turning points: samples that are the lowest (or highest) within `window`
/// samples either side. Points closer than `window` to either end are left
/// out, since the series cannot show what lies beyond them.
pub fn find_extrema(values: &[f64], start_jd: f64, step_days: f64, window: usize) -> Vec<CyclicExtremum> {
    let w = window.max(1);
    let mut out = Vec::new();
    if values.len() <= 2 * w {
        return out;
    }
    // The index often sits flat on its 1080° ceiling, so equal within EPS
    // counts as level and a level top or bottom is dated at its middle.
    const EPS: f64 = 1e-6;
    let mut i = w;
    while i < values.len() - w {
        let v = values[i];
        // Strict on the left, loose on the right: a level stretch yields one point.
        let left = &values[i - w..i];
        let right = &values[i + 1..=i + w];
        let is_min = left.iter().all(|&x| x > v + EPS) && right.iter().all(|&x| x >= v - EPS);
        let is_max = left.iter().all(|&x| x < v - EPS) && right.iter().all(|&x| x <= v + EPS);
        if is_min || is_max {
            let mut end = i;
            while end + 1 < values.len() && (values[end + 1] - v).abs() <= EPS {
                end += 1;
            }
            let mid = (i + end) as f64 / 2.0;
            out.push(CyclicExtremum { jd_ut: start_jd + mid * step_days, value: v, is_max });
            i = end;
        }
        i += 1;
    }
    out
}

/// The moment `jd_ut`, plus a series with its turning points when a range is given.
pub fn cyclic_index_report(
    jd_ut: f64,
    range: Option<(f64, f64, f64)>,
    extremum_window_days: Option<f64>,
) -> Result<CyclicIndexReport, String> {
    let at = cyclic_index_at(jd_ut)?;
    let series = match range {
        None => None,
        Some((start_jd, end_jd, step_days)) => {
            let values = cyclic_index_values(start_jd, end_jd, step_days)?;
            let wdays = extremum_window_days.filter(|d| d.is_finite() && *d > 0.0).unwrap_or(DEFAULT_EXTREMUM_WINDOW_DAYS);
            let window = (wdays / step_days).round() as usize;
            let extrema = find_extrema(&values, start_jd, step_days, window);
            Some(CyclicIndexSeries { start_jd, step_days, values, extrema })
        }
    };
    Ok(CyclicIndexReport { at, series })
}

#[cfg(test)]
mod tests {
    use super::*;

    const J2000: f64 = 2_451_545.0;
    const YEAR: f64 = 365.25;

    fn jd_of_year(y: f64) -> f64 {
        J2000 + (y - 2000.0) * YEAR
    }

    fn year_of(jd: f64) -> f64 {
        2000.0 + (jd - J2000) / YEAR
    }

    #[test]
    fn separation_is_symmetric_and_bounded() {
        for &(a, b) in &[(10.0, 350.0), (0.0, 180.0), (359.9, 0.1), (-30.0, 400.0), (123.4, 123.4)] {
            let d = separation(a, b);
            assert_eq!(d, separation(b, a));
            assert!((0.0..=180.0).contains(&d), "{d}");
        }
        assert!((separation(10.0, 350.0) - 20.0).abs() < 1e-12);
        assert!((separation(0.0, 180.0) - 180.0).abs() < 1e-12);
    }

    #[test]
    fn index_bounds_and_order_independence() {
        assert_eq!(index_of(&[42.0; 5]), 0.0);
        // Two opposite clusters (3 + 2) give the 6 cross pairs 180° each.
        assert!((index_of(&[0.0, 0.0, 0.0, 180.0, 180.0]) - 1080.0).abs() < 1e-9);
        let lons = [12.0, 250.0, 77.0, 301.0, 160.0];
        let mut rev = lons;
        rev.reverse();
        assert!((index_of(&lons) - index_of(&rev)).abs() < 1e-9);
        // A common rotation changes nothing.
        let rot = lons.map(|l| l + 97.0);
        assert!((index_of(&lons) - index_of(&rot)).abs() < 1e-9);
        // Five points can't all be pairwise opposite: the reachable maximum
        // is floor(5²/4) x 180 = 1080, met by a 3+2 opposition and by a
        // regular pentagon (5x72 + 5x144). 1800 is only the formula's bound.
        let pent = [0.0, 72.0, 144.0, 216.0, 288.0];
        assert!((index_of(&pent) - 1080.0).abs() < 1e-9);
        let mut seed = 0x9E37_79B9u32;
        for _ in 0..2000 {
            let lons = [0; 5].map(|_| {
                seed ^= seed << 13;
                seed ^= seed >> 17;
                seed ^= seed << 5;
                seed as f64 / u32::MAX as f64 * 360.0
            });
            assert!((0.0..=1080.0 + 1e-9).contains(&index_of(&lons)));
        }
    }

    #[test]
    fn span_examples() {
        assert!((span_of(&[350.0, 10.0, 20.0, 5.0, 0.0]) - 30.0).abs() < 1e-9);
        assert!((span_of(&[0.0, 72.0, 144.0, 216.0, 288.0]) - 288.0).abs() < 1e-9);
    }

    #[test]
    fn j2000_matches_hand_sum_of_engine_longitudes() {
        let at = cyclic_index_at(J2000).unwrap();
        let l = &at.longitudes;
        // Hand-written out, pair by pair, from the engine's own longitudes.
        let hand = separation(l[0], l[1]) + separation(l[0], l[2]) + separation(l[0], l[3]) + separation(l[0], l[4])
            + separation(l[1], l[2]) + separation(l[1], l[3]) + separation(l[1], l[4])
            + separation(l[2], l[3]) + separation(l[2], l[4])
            + separation(l[3], l[4]);
        assert!((at.value - hand).abs() < 1e-9);
        assert_eq!(at.pairs.len(), 10);
        assert!((at.pairs.iter().map(|p| p.angle).sum::<f64>() - at.value).abs() < 1e-9);
        // Known sky at J2000: Jupiter ~25° Aries, Saturn ~10° Taurus,
        // Uranus ~15° Aquarius, Neptune ~3° Aquarius, Pluto ~11° Sagittarius.
        for (got, want) in l.iter().zip([25.2, 40.4, 314.8, 303.2, 251.5]) {
            assert!(separation(*got, want) < 1.0, "{got} vs {want}");
        }
        // Jupiter-Saturn conjoined May 2000, so at J2000 Jupiter still trails.
        let js = &at.pairs[0];
        assert_eq!((js.a.as_str(), js.b.as_str()), ("Jupiter", "Saturn"));
        assert!(!js.waxing && js.angle < 20.0);
        assert!((at.value - 750.0).abs() < 40.0, "J2000 index {}", at.value);
    }

    #[test]
    fn table_is_complete_in_bounds_and_matches_the_engine() {
        let t = table();
        assert_eq!(t.len(), TABLE_COUNT);
        assert!(t.iter().all(|v| (0.0..=1080.0 + 1e-3).contains(v)));
        // The last node reaches 1 Jan 2100 (JD 2488069.5).
        assert!(TABLE_START_JD + (TABLE_COUNT - 1) as f64 * TABLE_STEP_DAYS >= 2_488_069.5);
        for k in [0usize, 977, 2201, 3600] {
            let live = cyclic_index_at(TABLE_START_JD + k as f64 * TABLE_STEP_DAYS).unwrap().value;
            assert!((live - t[k]).abs() < 2e-3, "node {k}: table {} vs engine {live}", t[k]);
        }
    }

    #[test]
    fn series_uses_the_table_on_nodes_and_the_engine_between_them() {
        let on = cyclic_index_values(TABLE_START_JD, TABLE_START_JD + 3600.0 * TABLE_STEP_DAYS, TABLE_STEP_DAYS).unwrap();
        assert_eq!(on, table());
        // Off the nodes: computed live, and equal to the point value.
        let start = J2000 + 0.25;
        let off = cyclic_index_values(start, start + 11.0 * 17.0, 17.0).unwrap();
        assert_eq!(off.len(), 12);
        for (k, v) in off.iter().enumerate().step_by(5) {
            assert!((cyclic_index_at(start + k as f64 * 17.0).unwrap().value - v).abs() < 1e-9);
        }
    }

    #[test]
    fn rejects_bad_ranges() {
        assert!(cyclic_index_values(10.0, 5.0, 1.0).is_err());
        assert!(cyclic_index_values(0.0, 10.0, 0.0).is_err());
        assert!(cyclic_index_values(0.0, 10.0, f64::NAN).is_err());
        assert!(cyclic_index_values(J2000, J2000 + 1e7, 1.0).is_err());
        // Too many live samples (off the table's nodes) is refused up front.
        assert!(cyclic_index_values(J2000 + 0.5, J2000 + 0.5 + 5000.0, 1.0).is_err());
    }

    #[test]
    fn extrema_on_a_synthetic_wave() {
        // Two periods of a sine: one interior min and one interior max per period.
        let n = 400;
        let v: Vec<f64> = (0..n).map(|i| (i as f64 / 100.0 * std::f64::consts::TAU).sin()).collect();
        let ex = find_extrema(&v, 0.0, 1.0, 20);
        let maxes: Vec<_> = ex.iter().filter(|e| e.is_max).map(|e| e.jd_ut).collect();
        let mins: Vec<_> = ex.iter().filter(|e| !e.is_max).map(|e| e.jd_ut).collect();
        assert_eq!(maxes, vec![25.0, 125.0, 225.0, 325.0]);
        assert_eq!(mins, vec![75.0, 175.0, 275.0, 375.0]);
        // A flat line has no turning points.
        assert!(find_extrema(&[1.0; 50], 0.0, 1.0, 5).is_empty());
    }

    #[test]
    fn modern_troughs_fall_in_early_1980s_and_early_2020s() {
        let from_1900 = TABLE_START_JD + 1200.0 * TABLE_STEP_DAYS;
        let rep = cyclic_index_report(J2000, Some((from_1900, from_1900 + 2400.0 * TABLE_STEP_DAYS, TABLE_STEP_DAYS)), None).unwrap();
        let s = rep.series.unwrap();
        let mins: Vec<(f64, f64)> = s.extrema.iter().filter(|e| !e.is_max).map(|e| (year_of(e.jd_ut), e.value)).collect();
        let lowest_in = |a: f64, b: f64| {
            mins.iter().filter(|(y, _)| (a..b).contains(y)).min_by(|x, y| x.1.total_cmp(&y.1)).copied()
        };
        // Our own series: the 1980s trough bottoms in 1983 (~300°), the deepest
        // of 1900-2100; the next is broad, 2020-2023, bottoming in 2022 (~480°).
        let (y80, v80) = lowest_in(1978.0, 1988.0).expect("a trough in the 1980s");
        let (y20, v20) = lowest_in(2015.0, 2025.0).expect("a trough around 2020");
        assert!((1981.0..1985.0).contains(&y80), "1980s trough at {y80}");
        assert!((2020.0..2023.0).contains(&y20), "2020s trough at {y20}");
        assert!(v80 < v20, "1980s {v80}, 2020s {v20}");
        // Barbault's claim: the 2020s low is the lowest of the 21st century.
        let deepest_21st = lowest_in(2000.0, 2100.0).unwrap();
        assert_eq!(deepest_21st.0, y20, "{mins:?}");
        // Throughout 2020 the index stays near its trough, and in spring 2020
        // all five sat within about a hundred degrees, as Barbault wrote.
        let spring_2020 = cyclic_index_at(jd_of_year(2020.25)).unwrap();
        assert!(spring_2020.value < 560.0 && spring_2020.span < 110.0, "{} {}", spring_2020.value, spring_2020.span);
        // Highs reach the 1080° ceiling and are dated mid-plateau.
        assert!(s.extrema.iter().any(|e| e.is_max && (e.value - 1080.0).abs() < 1e-6));
    }

    #[test]
    fn level_top_is_dated_at_its_middle() {
        let v = [0.0, 1.0, 2.0, 3.0, 3.0, 3.0, 3.0, 2.0, 1.0, 0.0, 0.0];
        let ex = find_extrema(&v, 100.0, 1.0, 2);
        assert_eq!(ex.len(), 1);
        assert!(ex[0].is_max && (ex[0].jd_ut - 104.5).abs() < 1e-9);
    }
}

#[cfg(test)]
mod regenerate {
    /// Rewrites the bundled table from the engine (about a minute):
    /// `cargo test --release -p parabola-astro --lib regenerate_monthly_table -- --ignored`
    #[test]
    #[ignore]
    fn regenerate_monthly_table() {
        use super::*;
        let jds: Vec<f64> = (0..TABLE_COUNT).map(|k| TABLE_START_JD + k as f64 * TABLE_STEP_DAYS).collect();
        let values = live_values(&jds).unwrap();
        let mut out = format!(
            "# Barbault cyclic index (degrees), engine geocentric longitudes.\n\
             # Sample k is at JD {TABLE_START_JD} + k * 365.25/12 (1 Jan 1800 0h UT onward), {TABLE_COUNT} samples.\n\
             # Generated by the ignored test regenerate_monthly_table in src/cyclic_index.rs.\n"
        );
        for v in values {
            out.push_str(&format!("{v:.4}\n"));
        }
        std::fs::write(concat!(env!("CARGO_MANIFEST_DIR"), "/data/cyclic_index_monthly_1800_2100.dat"), out).unwrap();
    }
}
