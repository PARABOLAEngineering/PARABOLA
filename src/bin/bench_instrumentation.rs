use std::time::Instant;
use parabola::birthdata::{BirthData, BirthTime};
use parabola::ops::{ChartOptions, compute_chart_from_birth};
use parabola::location::Location;
use parabola::runtime::{ExecCtx, OperationType};
use chrono::NaiveDate;

fn make_location() -> Location {
    Location {
        geonameid: 0,
        name: "London".to_string(),
        asciiname: "London".to_string(),
        alternatenames: vec![],
        latitude: 51.5072,
        longitude: -0.1276,
        feature_class: "".to_string(),
        feature_code: "".to_string(),
        country_code: "GB".to_string(),
        cc2: "".to_string(),
        admin1_code: "".to_string(),
        admin2_code: "".to_string(),
        admin3_code: "".to_string(),
        admin4_code: "".to_string(),
        population: 0,
        elevation: None,
        dem: None,
        timezone: "Europe/London".to_string(),
        modification_date: "".to_string(),
    }
}

fn main() {
    parabola::ensure_ephe_blob_mounted();
    let loc = make_location();

    let bd = BirthData {
        name: Some("Test".to_string()),
        date: NaiveDate::from_ymd_opt(2000, 1, 1).unwrap(),
        time: BirthTime::Known { hour: 12, minute: 0, second: 0 },
        location: Some(loc.clone()),
        pronouns: None,
    };

    let loc_ref: Option<&Location> = Some(&loc);
    let options = ChartOptions::default();

    println!("Warming up...");
    {
        let ctx = ExecCtx::root(OperationType::Other("Warmup"));
        for _ in 0..10 {
            let _ = compute_chart_from_birth(&bd, loc_ref, &options, &ctx);
        }
    }

    let iters: u32 = 10_000;
    println!("Running {} iterations...", iters);
    let start = Instant::now();
    for _ in 0..iters {
        let ctx = ExecCtx::root(OperationType::Other("Bench"));
        let _ = compute_chart_from_birth(&bd, loc_ref, &options, &ctx);
    }
    let elapsed = start.elapsed();
    println!("Elapsed:        {:?}", elapsed);
    println!("Per iteration:  {:?}", elapsed / iters);
}
