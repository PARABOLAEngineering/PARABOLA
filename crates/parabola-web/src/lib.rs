//! parabola-web — the browser engine behind deptoftheunseen.science's chart calculator.
//!
//! Every export is a plain function returning a JSON string, so the exact same code
//! runs under `cargo test` on the host (mounting a blob from disk) and compiled to
//! WebAssembly for the page (mounting fetched bytes). The astronomy is Laminar One's;
//! the Vimshottari and Zodiacal Releasing engines are ports of `parabola-astro`'s,
//! to be checked against the app CLI by the parity tests below.
//!
//! Conventions mirror the app (crates/parabola-astro/src/ops.rs):
//! - positions: apparent place, tropical, ecliptic of date, degrees (SEFLG_SWIEPH|SEFLG_SPEED)
//! - retrograde: speed < 0
//! - sect: is_day = (sun_lon - asc) mod 360 >= 180
//! - ZR: 360-day symbolic years, sign lengths, Valens IV.4 Spirit shift, LoB once per parent
//! - exports: parabola-bundle-v1 (compact payload JSON -> BLAKE3-8 -> DEFLATE -> base64url)

use base64::Engine;
use flate2::{write::DeflateEncoder, Compression};
use serde_json::{json, Map, Value};
use std::io::Write;
use wasm_bindgen::prelude::*;

use laminar_one::bindings::{
    swe_calc_ut, swe_get_ayanamsa_ex_ut, swe_houses_ex2, swe_revjul, swe_set_sid_mode_if_changed,
    SE_GREG_CAL, SE_SIDM_LAHIRI, SEFLG_SPEED, SEFLG_SWIEPH,
};
use laminar_one::sidereal::{nakshatra_from_sidereal_lon_rad, NakshatraInfo};

type CChar = std::os::raw::c_char;

fn c_err(buf: &[CChar]) -> String {
    unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) }
        .to_string_lossy()
        .into_owned()
}

/// Julian date -> "YYYY-MM-DDTHH:MM:SSZ" (UTC), via the engine's own calendar.
fn jd_utc_string(jd: f64) -> String {
    let mut y = 0i32;
    let mut m = 0i32;
    let mut d = 0i32;
    let mut h = 0.0f64;
    unsafe {
        swe_revjul(jd, SE_GREG_CAL as i32, &mut y, &mut m, &mut d, &mut h);
    }
    let ns = (h * 3.6e12).round().clamp(0.0, 8.63999e13) as i64;
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}Z",
        y,
        m,
        d,
        ns / 3_600_000_000_000,
        (ns / 60_000_000_000) % 60,
        (ns / 1_000_000_000) % 60
    )
}

// Date.now() without pulling in js-sys (the workspace lock carries an old
// js-sys that does not build against current wasm-bindgen).
#[wasm_bindgen]
extern "C" {
    #[wasm_bindgen(js_namespace = Date, js_name = now)]
    fn date_now() -> f64;
}

fn now_rfc3339() -> String {
    #[cfg(target_arch = "wasm32")]
    let ms = date_now();
    #[cfg(not(target_arch = "wasm32"))]
    let ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as f64)
        .unwrap_or(0.0);
    jd_utc_string(ms / 86_400_000.0 + 2_440_587.5)
}

// ---------------------------------------------------------------- chart

/// The bodies a web chart shows. Chiron (15) needs the centaurs entry and is
/// skipped gracefully when a blob lacks it; everything else is DE441.
const BODY_IDS: [(i32, &str); 12] = [
    (0, "Sun"),
    (1, "Moon"),
    (2, "Mercury"),
    (3, "Venus"),
    (4, "Mars"),
    (5, "Jupiter"),
    (6, "Saturn"),
    (7, "Uranus"),
    (8, "Neptune"),
    (9, "Pluto"),
    (11, "True Node"),
    (15, "Chiron"),
];

struct BodyPos {
    id: i32,
    name: &'static str,
    lon: f64,
    speed: f64,
}

struct Chart {
    jd_ut: f64,
    bodies: Vec<BodyPos>,
    cusps: [f64; 13],
    ascmc: [f64; 10],
    ayanamsa: f64,
    moon_sidereal: f64,
    nak: NakshatraInfo,
    is_day: bool,
    hsys: u8,
    polar_fallback: bool,
}

fn compute_chart(jd_ut: f64, lat: f64, lon: f64, hsys: u8) -> Result<Chart, String> {
    let mut serr = [0 as CChar; 256];
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let mut bodies = Vec::with_capacity(BODY_IDS.len());
    for &(id, name) in &BODY_IDS {
        let mut xx = [0.0f64; 6];
        let rc = unsafe { swe_calc_ut(jd_ut, id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
        if rc < 0 {
            // Chiron/Pholus live in the optional centaurs entry; a blob without it
            // still casts a full classical chart.
            if id >= 15 {
                continue;
            }
            return Err(format!("{name}: {}", c_err(&serr)));
        }
        bodies.push(BodyPos {
            id,
            name,
            lon: xx[0].rem_euclid(360.0),
            speed: xx[3],
        });
    }

    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    let mut cspeed = [0.0f64; 13];
    let mut aspeed = [0.0f64; 10];
    let rc = unsafe {
        swe_houses_ex2(
            jd_ut,
            0,
            lat,
            lon,
            hsys as i32,
            cusps.as_mut_ptr(),
            ascmc.as_mut_ptr(),
            cspeed.as_mut_ptr(),
            aspeed.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    // rc == -1: polar Placidus/Koch fell back to Porphyry (Swiss Ephemeris convention).
    let polar_fallback = rc < 0;
    if polar_fallback && !cusps.iter().all(|c| c.is_finite()) {
        return Err(format!("houses: {}", c_err(&serr)));
    }

    // Lahiri ayanamsa + sidereal Moon (the dasha seed), then back to tropical mode.
    unsafe {
        swe_set_sid_mode_if_changed(SE_SIDM_LAHIRI as i32, 0.0, 0.0);
    }
    let mut daya = 0.0;
    let rc = unsafe { swe_get_ayanamsa_ex_ut(jd_ut, SEFLG_SWIEPH as i32, &mut daya, serr.as_mut_ptr()) };
    unsafe {
        swe_set_sid_mode_if_changed(0, 0.0, 0.0);
    }
    if rc < 0 {
        return Err(format!("ayanamsa: {}", c_err(&serr)));
    }
    let moon = bodies.iter().find(|b| b.id == 1).ok_or("no Moon in chart")?;
    let moon_sidereal = (moon.lon - daya).rem_euclid(360.0);
    let nak = nakshatra_from_sidereal_lon_rad(moon_sidereal.to_radians());

    // Sect, by the app's convention (ops.rs zr_periods_for_chart).
    let sun = bodies[0].lon;
    let asc = ascmc[0].rem_euclid(360.0);
    let is_day = (sun - asc).rem_euclid(360.0) >= 180.0;

    Ok(Chart {
        jd_ut,
        bodies,
        cusps,
        ascmc,
        ayanamsa: daya,
        moon_sidereal,
        nak,
        is_day,
        hsys,
        polar_fallback,
    })
}

fn chart_to_json(c: &Chart) -> Value {
    json!({
        "jdUt": c.jd_ut,
        "utc": jd_utc_string(c.jd_ut),
        "bodies": c.bodies.iter().map(|b| json!({
            "id": b.id,
            "name": b.name,
            "lon": b.lon,
            "speed": b.speed,
            "retro": b.speed < 0.0,
        })).collect::<Vec<_>>(),
        "houses": {
            "system": (c.hsys as char).to_string(),
            "cusps": &c.cusps[1..13],
            "asc": c.ascmc[0].rem_euclid(360.0),
            "mc": c.ascmc[1].rem_euclid(360.0),
            "polarFallback": c.polar_fallback,
        },
        "ayanamsa": c.ayanamsa,
        "moonSidereal": c.moon_sidereal,
        "nakshatra": {
            "index": c.nak.index,
            "name": &c.nak.name,
            "pada": c.nak.pada,
            "lord": &c.nak.lord,
            "degInNakshatra": c.nak.deg_in_nakshatra,
        },
        "sect": if c.is_day { "day" } else { "night" },
    })
}

/// Mount the ephemeris pack the page fetched (a WASM host has no filesystem;
/// the bytes live for the page's lifetime, like a mounted file on desktop).
#[wasm_bindgen]
pub fn mount_ephe(bytes: &[u8]) -> Result<(), JsError> {
    laminar_one::mount_ephe_blob_bytes(bytes.to_vec()).map_err(|e| JsError::new(&e))
}

/// Chart for the browser: positions, houses, ayanamsa, nakshatra, sect — one JSON object.
#[wasm_bindgen]
pub fn chart_json(jd_ut: f64, lat: f64, lon: f64, hsys: &str) -> Result<String, JsError> {
    let hsys_code = hsys.as_bytes().first().copied().unwrap_or(b'W');
    let c = compute_chart(jd_ut, lat, lon, hsys_code).map_err(|e| JsError::new(&e))?;
    Ok(chart_to_json(&c).to_string())
}

/// Moon-only helper shared by the dasha engine: sidereal Moon + Lahiri ayanamsa.
fn moon_sidereal(jd_ut: f64) -> Result<(f64, f64, NakshatraInfo), String> {
    let mut serr = [0 as CChar; 256];
    let mut xx = [0.0f64; 6];
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let rc = unsafe { swe_calc_ut(jd_ut, 1, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc < 0 {
        return Err(format!("Moon: {}", c_err(&serr)));
    }
    unsafe {
        swe_set_sid_mode_if_changed(SE_SIDM_LAHIRI as i32, 0.0, 0.0);
    }
    let mut daya = 0.0;
    let rc = unsafe { swe_get_ayanamsa_ex_ut(jd_ut, SEFLG_SWIEPH as i32, &mut daya, serr.as_mut_ptr()) };
    unsafe {
        swe_set_sid_mode_if_changed(0, 0.0, 0.0);
    }
    if rc < 0 {
        return Err(format!("ayanamsa: {}", c_err(&serr)));
    }
    let moon_trop = xx[0].rem_euclid(360.0);
    let moon_sid = (moon_trop - daya).rem_euclid(360.0);
    let nak = nakshatra_from_sidereal_lon_rad(moon_sid.to_radians());
    Ok((moon_sid, daya, nak))
}

// ---------------------------------------------------------------- Vimshottari dasha

/// VIMSHOTTARI_TABLE (dasha.rs): lord and years, indexed by nakshatra % 9.
const LORDS: [(&str, f64); 9] = [
    ("Ketu", 7.0),
    ("Venus", 20.0),
    ("Sun", 6.0),
    ("Moon", 10.0),
    ("Mars", 7.0),
    ("Rahu", 18.0),
    ("Jupiter", 16.0),
    ("Saturn", 19.0),
    ("Mercury", 17.0),
];

/// tropical_365_2422 — the app's default year basis (365.242199 days).
const DPY: f64 = 365.242199;

/// Antardashas tile the mahadasha from its UNCLIPPED start (the app expands
/// subperiods on the unclipped chain); displayed starts clip to birth, with the
/// true start kept in unclippedStartJd — the app's DashaPeriod convention.
/// `isActive` is judged against `as_of_jd` (the viewer's present), never against
/// birth: the period running at birth is not the period running now.
fn antardashas(md_lord_idx: usize, md_start: f64, md_end: f64, birth_jd: f64, as_of_jd: f64) -> Vec<Value> {
    let md_years = LORDS[md_lord_idx].1;
    let mut out = Vec::with_capacity(9);
    let mut cursor = md_start;
    for k in 0..9 {
        let j = (md_lord_idx + k) % 9;
        let (lord, years) = LORDS[j];
        let len = md_years * years / 120.0 * DPY;
        let end = if k == 8 { md_end } else { cursor + len };
        let shown = cursor.max(birth_jd);
        out.push(json!({
            "level": 2,
            "lord": lord,
            "lordIndex": j,
            "startJd": shown,
            "unclippedStartJd": cursor,
            "endJd": end,
            "startUtc": jd_utc_string(shown),
            "endUtc": jd_utc_string(end),
            "durationYears": md_years * years / 120.0,
            "isActive": cursor <= as_of_jd && as_of_jd < end,
        }));
        cursor = end;
    }
    out
}

/// Vimshottari timeline from the sidereal Moon: birth balance, then one full
/// 120-year cycle of mahadashas with antardashas nested (dasha.rs conventions:
/// the first MD starts *before* birth by lord_years × f_elapsed; the chain is
/// measured from that unclipped start).
///
/// `birth_jd` seeds the chain; `as_of_jd` is the instant to report running
/// periods for (the app's `reference_jd_ut`). The two differ by design: one cycle
/// is 120 years long, so a chart born decades ago has a different period running
/// now than ran at birth.
fn dasha_timeline(birth_jd: f64, as_of_jd: f64) -> Result<Value, String> {
    let (moon_sid, ayanamsa, nak) = moon_sidereal(birth_jd)?;

    // compute_nakshatra_arc: exact 27-fold scaling avoids boundary jitter.
    let scaled = moon_sid * 3.0 / 40.0;
    let index = (scaled.floor() as usize).min(26);
    let f_elapsed = (scaled - index as f64).clamp(0.0, 1.0);
    let f_remaining = (1.0 - f_elapsed).clamp(0.0, 1.0);

    let start_idx = index % 9;
    let (start_lord, start_years) = LORDS[start_idx];
    let first_unclipped = birth_jd - start_years * f_elapsed * DPY;
    let target_end = first_unclipped + 120.0 * DPY; // one full cycle, always

    let mut mahadashas = Vec::with_capacity(9);
    let mut cursor = first_unclipped;
    for step in 0..9 {
        let li = (start_idx + step) % 9;
        let (lord, years) = LORDS[li];
        let end = cursor + years * DPY;
        let is_balance = step == 0 && cursor < birth_jd - 1e-9;
        let shown = cursor.max(birth_jd);
        mahadashas.push(json!({
            "level": 1,
            "lord": lord,
            "lordIndex": li,
            "startJd": shown,
            "unclippedStartJd": cursor,
            "endJd": end,
            "startUtc": jd_utc_string(shown),
            "endUtc": jd_utc_string(end),
            "durationYears": years,
            "isBirthBalance": is_balance,
            "isActive": cursor <= as_of_jd && as_of_jd < end,
            "subperiods": antardashas(li, cursor, end, birth_jd, as_of_jd),
        }));
        cursor = end;
        if cursor >= target_end {
            break;
        }
    }

    Ok(json!({
        "system": "vimshottari",
        "yearBasis": "tropical_365_2422",
        "daysPerYear": DPY,
        "seed": "moon_sidereal",
        "ayanamsaName": "Lahiri",
        "ayanamsaDeg": ayanamsa,
        "birthJdUt": birth_jd,
        "birthUtc": jd_utc_string(birth_jd),
        "asOfJdUt": as_of_jd,
        "asOfUtc": jd_utc_string(as_of_jd),
        // False when the viewer's present falls outside the 120 years shown, so the
        // page can say so instead of marking nothing as current.
        "asOfWithinCycle": as_of_jd >= first_unclipped && as_of_jd < target_end,
        "moonSidereal": moon_sid,
        "nakshatra": {
            "index": index,
            "name": &nak.name,
            "pada": ((f_elapsed * 4.0).floor() as u8 + 1).clamp(1, 4),
            "lord": start_lord,
            "elapsedDeg": f_elapsed * (360.0 / 27.0),
            "remainingDeg": f_remaining * (360.0 / 27.0),
        },
        "birthBalanceYears": start_years * f_remaining,
        "birthBalanceDays": start_years * f_remaining * DPY,
        "mahadashas": mahadashas,
    }))
}

/// Vimshottari dasha timeline for the browser: `jd_ut` is the birth instant,
/// `as_of_jd` the instant to report running periods for (pass the visitor's
/// present, not the birth moment).
#[wasm_bindgen]
pub fn dasha_json(jd_ut: f64, as_of_jd: f64) -> Result<String, JsError> {
    Ok(dasha_timeline(jd_ut, as_of_jd).map_err(|e| JsError::new(&e))?.to_string())
}

// ---------------------------------------------------------------- Zodiacal Releasing

/// Sign lengths in symbolic (360-day) years — zr.rs sign_period_years.
const SIGN_YEARS: [u128; 12] = [15, 8, 20, 25, 19, 20, 8, 15, 12, 27, 30, 12];
const SIGN_NAMES: [&str; 12] = [
    "Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo", "Libra", "Scorpio", "Sagittarius",
    "Capricorn", "Aquarius", "Pisces",
];
const SIGN_RULERS: [&str; 12] = [
    "Mars", "Venus", "Mercury", "Moon", "Sun", "Mercury", "Venus", "Mars", "Jupiter", "Saturn",
    "Saturn", "Jupiter",
];

/// 360-day year in ninth-nanosecond ticks, ×9 — divisible by 12^7 (zr.rs).
const L1_NINTH_NS: u128 = 31_104_000_000_000_000 * 9;
const NS_PER_DAY: f64 = 86_400e9;

struct ZrPeriod {
    level: u8,
    index: u8,
    sign: usize,
    start_jd: f64,
    end_jd: f64,
    parent: Option<usize>,
    is_lob: bool,
}

impl ZrPeriod {
    fn json(&self) -> Value {
        json!({
            "level": self.level,
            "index": self.index,
            "sign": SIGN_NAMES[self.sign],
            "ruler": SIGN_RULERS[self.sign],
            "startJd": self.start_jd,
            "endJd": self.end_jd,
            "startUtc": jd_utc_string(self.start_jd),
            "endUtc": jd_utc_string(self.end_jd),
            "parent": self.parent,
            "isLob": self.is_lob,
        })
    }
}

/// L1: linear zodiacal order from the lot's sign, 360-day symbolic years, the
/// last period clipped to the span. No Loosing of the Bond at L1 (zr.rs).
fn zr_l1(birth_jd: f64, lot_sign: usize, span_years: f64) -> Vec<ZrPeriod> {
    let target = birth_jd + span_years * 360.0;
    let mut out = Vec::new();
    let mut cur = birth_jd;
    let mut sign = lot_sign;
    while cur < target {
        let years = SIGN_YEARS[sign] as f64;
        let end = (cur + years * 360.0).min(target);
        out.push(ZrPeriod {
            level: 1,
            index: out.len() as u8,
            sign,
            start_jd: cur,
            end_jd: end,
            parent: None,
            is_lob: false,
        });
        cur = end;
        if cur >= target {
            break;
        }
        sign = (sign + 1) % 12;
    }
    out
}

/// L2..: each parent divided by 12 in ninth-nanosecond ticks; subperiods start
/// at the parent's sign in zodiacal order; if the cycle would re-enter the
/// parent sign a second time while time remains, jump to its opposite and mark
/// that period is_lob — once per parent per level (zr.rs compute_subperiods).
fn zr_subperiods(parents: &[ZrPeriod], level: u8) -> Vec<ZrPeriod> {
    let divisor: u128 = match level {
        2 => 12,
        3 => 144,
        4 => 1_728,
        5 => 20_736,
        6 => 248_832,
        7 => 2_985_984,
        8 => 35_831_808,
        _ => return Vec::new(),
    };
    let mult = L1_NINTH_NS / divisor;
    let mut out = Vec::new();

    for (pidx, p) in parents.iter().enumerate() {
        let p_dur_ns = (((p.end_jd - p.start_jd) * NS_PER_DAY).round() as i128).max(0) as u128;
        let p_dur_ninth = p_dur_ns * 9;
        let start_sign = p.sign;
        let mut sub = start_sign;
        let mut current_ninth: u128 = 0;
        let mut seen = 0u8;
        let mut lob_done = false;
        let mut idx = 0u8;
        let mut is_lob = false;

        loop {
            let years = SIGN_YEARS[sub];
            let next = (current_ninth + years * mult).min(p_dur_ninth);
            let start_ns = (current_ninth / 9) as f64;
            let end_jd = if next >= p_dur_ninth {
                p.end_jd
            } else {
                p.start_jd + (next / 9) as f64 / NS_PER_DAY
            };
            out.push(ZrPeriod {
                level,
                index: idx,
                sign: sub,
                start_jd: p.start_jd + start_ns / NS_PER_DAY,
                end_jd,
                parent: Some(pidx),
                is_lob,
            });
            if sub == start_sign {
                seen = seen.saturating_add(1);
            }
            current_ninth = next;
            idx = idx.wrapping_add(1);
            if current_ninth >= p_dur_ninth {
                break;
            }
            let mut next_sign = (sub + 1) % 12;
            let mut next_lob = false;
            if !lob_done && seen >= 1 && next_sign == start_sign {
                next_sign = (start_sign + 6) % 12;
                next_lob = true;
                lob_done = true;
            }
            sub = next_sign;
            is_lob = next_lob;
        }
    }
    out
}

/// Zodiacal releasing L1+L2 from the Lot of Fortune (or Spirit with the Valens
/// IV.4 same-sign shift), by the app's chart-level recipe (ops.rs).
fn zr_timeline(jd_ut: f64, lat: f64, lon: f64, hsys: u8, span_years: f64, use_spirit: bool) -> Result<Value, String> {
    let c = compute_chart(jd_ut, lat, lon, hsys)?;
    let sun = c.bodies.iter().find(|b| b.id == 0).map(|b| b.lon).ok_or("no Sun")?;
    let moon = c.bodies.iter().find(|b| b.id == 1).map(|b| b.lon).ok_or("no Moon")?;
    let asc = c.ascmc[0].rem_euclid(360.0);

    // Hermetic lots (lots.rs): day Fortune = ASC + Moon - Sun, night = ASC + Sun - Moon;
    // Spirit swaps the significator and trigger.
    let fortune = if c.is_day { asc + moon - sun } else { asc + sun - moon };
    let spirit = if c.is_day { asc + sun - moon } else { asc + moon - sun };
    let fortune_sign = (fortune.rem_euclid(360.0) / 30.0) as usize % 12;
    let mut lot_sign = fortune_sign;
    if use_spirit {
        lot_sign = (spirit.rem_euclid(360.0) / 30.0) as usize % 12;
        // Valens Anthologies IV.4: Spirit in Fortune's sign shifts +1 sign.
        if lot_sign == fortune_sign {
            lot_sign = (lot_sign + 1) % 12;
        }
    }

    let span = span_years.clamp(1.0, 150.0);
    let l1 = zr_l1(jd_ut, lot_sign, span);
    let l2 = zr_subperiods(&l1, 2);

    Ok(json!({
        "lot": if use_spirit { "Spirit" } else { "Fortune" },
        "lotSign": SIGN_NAMES[lot_sign],
        "fortuneSign": SIGN_NAMES[fortune_sign],
        "sect": if c.is_day { "day" } else { "night" },
        "spanYears": span,
        "l1": l1.iter().map(ZrPeriod::json).collect::<Vec<_>>(),
        "l2": l2.iter().map(ZrPeriod::json).collect::<Vec<_>>(),
    }))
}

/// Zodiacal releasing L1+L2 for the browser.
#[wasm_bindgen]
pub fn zr_json(jd_ut: f64, lat: f64, lon: f64, hsys: &str, span_years: f64, use_spirit: bool) -> Result<String, JsError> {
    let hsys_code = hsys.as_bytes().first().copied().unwrap_or(b'W');
    Ok(zr_timeline(jd_ut, lat, lon, hsys_code, span_years, use_spirit).map_err(|e| JsError::new(&e))?.to_string())
}

// ---------------------------------------------------------------- PARABOLA share export

/// "HH:MM" or "HH:MM:SS" -> "HH:MM:SS"; required unless the time is approximate.
fn normalize_time(s: Option<&str>, time_type: &str) -> Result<Option<String>, String> {
    match s.map(str::trim).filter(|t| !t.is_empty()) {
        None if time_type == "EXACT" => Err("an exact time is required (HH:MM)".to_string()),
        None => Ok(None),
        Some(t) => {
            let parts: Vec<&str> = t.split(':').collect();
            if parts.len() < 2 || parts.len() > 3 {
                return Err(format!("time '{t}' is not HH:MM or HH:MM:SS"));
            }
            let (h, m, sec) = (parts[0], parts[1], parts.get(2).copied().unwrap_or("00"));
            let ok = |x: &str| x.len() == 2 && x.chars().all(|c| c.is_ascii_digit());
            if !ok(h) || !ok(m) || !ok(sec) || h.parse::<u32>().map_or(false, |v| v > 23) || m.parse::<u32>().map_or(false, |v| v > 59) || sec.parse::<u32>().map_or(false, |v| v > 59) {
                return Err(format!("time '{t}' is not HH:MM:SS"));
            }
            Ok(Some(format!("{h}:{m}:{sec}")))
        }
    }
}

fn slug(s: &str) -> String {
    let mut out = String::new();
    for c in s.chars() {
        if c.is_ascii_alphanumeric() {
            out.push(c.to_ascii_lowercase());
        } else if (c == ' ' || c == '-' || c == '_') && !out.ends_with('-') && !out.is_empty() {
            out.push('-');
        }
    }
    while out.ends_with('-') {
        out.pop();
    }
    if out.is_empty() {
        out.push_str("chart");
    }
    out
}

/// The keys CaseChartInput carries from the page; anything else is dropped.
const CHART_KEYS: [&str; 15] = [
    "label", "role", "pronouns", "year", "month", "day", "timeType", "timeStr", "locationName",
    "timezone", "lat", "lon", "hsys", "siderealAyanamsa", "zodiacMode",
];

/// Builds a `parabola-bundle-v1` share bundle (the app's own `.parabola` format)
/// for a chart cast on the page, so it opens in PARABOLA: compact payload JSON,
/// BLAKE3-8 hash, DEFLATE, base64url-no-pad — plus the `parabola://v1/s/` deep
/// link when the payload is small enough for one frame.
fn export_bundle(input: &str) -> Result<String, String> {
    let v: Value = serde_json::from_str(input).map_err(|e| format!("input JSON: {e}"))?;
    let label = v
        .get("label")
        .and_then(|x| x.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or("a chart needs a label")?;
    let year = v.get("year").and_then(|x| x.as_i64()).ok_or("a chart needs a year")?;
    if !(1..=9999).contains(&year) {
        return Err("year must be between 1 and 9999".to_string());
    }
    let time_type = v.get("timeType").and_then(|x| x.as_str()).unwrap_or("EXACT");
    if !["EXACT", "SUNRISE", "NOON", "UNKNOWN"].contains(&time_type) {
        return Err(format!("unknown timeType '{time_type}'"));
    }
    let time_str = normalize_time(v.get("timeStr").and_then(|x| x.as_str()), time_type)?;

    let mut chart = Map::new();
    for key in CHART_KEYS {
        if let Some(val) = v.get(key) {
            if !val.is_null() {
                chart.insert(key.to_string(), val.clone());
            }
        }
    }
    chart.insert("label".into(), json!(label));
    chart.insert("year".into(), json!(year));
    chart.insert("role".into(), v.get("role").and_then(|x| x.as_str()).unwrap_or("natal").to_string().into());
    chart.insert("timeType".into(), json!(time_type));
    match time_str {
        Some(t) => {
            chart.insert("timeStr".into(), json!(t));
        }
        None => {
            chart.insert("timeStr".into(), Value::Null);
        }
    }
    chart.insert("hsys".into(), v.get("hsys").and_then(|x| x.as_str()).unwrap_or("W").to_string().into());

    let exported_utc = now_rfc3339();
    let payload = json!({ "kind": "chart", "chart": Value::Object(chart), "exportedUtc": exported_utc });
    let payload_bytes = serde_json::to_vec(&payload).map_err(|e| e.to_string())?;

    let hash8 = blake3::hash(&payload_bytes).to_hex()[..8].to_string();
    let mut enc = DeflateEncoder::new(Vec::new(), Compression::best());
    enc.write_all(&payload_bytes).map_err(|e| e.to_string())?;
    let deflated = enc.finish().map_err(|e| e.to_string())?;
    let b64 = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(&deflated);

    let date_suffix = match (v.get("month").and_then(|x| x.as_u64()), v.get("day").and_then(|x| x.as_u64())) {
        (Some(m), Some(d)) => format!(" · {year:04}-{m:02}-{d:02}"),
        _ => String::new(),
    };
    let envelope = json!({
        "format": "parabola-bundle-v1",
        "kind": "chart",
        "title": label,
        "subtitle": format!("natal chart · cast on deptoftheunseen.science{date_suffix}"),
        "hash8": hash8,
        "exportedUtc": exported_utc,
        "payloadB64": b64,
    });
    // One URI frame holds ~1200 base64 chars (share.rs parse_single_uri bounds).
    let uri = if b64.len() <= 1150 { Some(format!("parabola://v1/s/{hash8}/{b64}")) } else { None };

    Ok(json!({
        "envelope": envelope,
        "envelopeText": serde_json::to_string_pretty(&envelope).map_err(|e| e.to_string())?,
        "uri": uri,
        "filename": format!("{}.parabola", slug(label)),
    }).to_string())
}

/// PARABOLA share export for the browser.
#[wasm_bindgen]
pub fn export_bundle_json(input: &str) -> Result<String, JsError> {
    Ok(export_bundle(input).map_err(|e| JsError::new(&e))?)
}

#[wasm_bindgen]
pub fn version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

// ---------------------------------------------------------------- tests

#[cfg(test)]
mod tests {
    use super::*;

    fn ephe(path: &str) -> Option<Vec<u8>> {
        std::fs::read(format!("{}/../../core/LaminarOne/ephe/{}", env!("CARGO_MANIFEST_DIR"), path)).ok()
    }

    fn mount_web() -> bool {
        ephe("ephe_web_blob.bin").map(|b| laminar_one::mount_ephe_blob_bytes(b).is_ok()).unwrap_or(false)
    }

    fn body<'a>(v: &'a Value, name: &str) -> &'a Value {
        v["bodies"].as_array().unwrap().iter().find(|b| b["name"] == *name).unwrap()
    }

    // 1990-06-15 12:00 UT, London — a stable test chart.
    const TEST_JD: f64 = 2448058.0;

    #[test]
    fn sun_at_j2000_matches_known_value() {
        if !mount_web() {
            eprintln!("web blob missing — skipped");
            return;
        }
        let v: Value = serde_json::from_str(&chart_json(2451545.0, 51.5, 0.0, "W").unwrap()).unwrap();
        let lon = body(&v, "Sun")["lon"].as_f64().unwrap();
        // Apparent Sun longitude at J2000: mean longitude 280.464 deg (the figure
        // usually quoted) MINUS the equation of center (~-0.082 deg, Earth near
        // perihelion) MINUS aberration (~-0.006) = ~280.37. swe_calc_ut returns the
        // apparent place, so 280.37 is the right anchor here.
        assert!((lon - 280.37).abs() < 0.02, "Sun lon {lon}");
    }

    #[test]
    fn whole_sign_house_one_contains_the_ascendant() {
        if !mount_web() {
            eprintln!("web blob missing — skipped");
            return;
        }
        let v: Value = serde_json::from_str(&chart_json(TEST_JD, 51.5, 0.0, "W").unwrap()).unwrap();
        let asc = v["houses"]["asc"].as_f64().unwrap();
        let cusp1 = v["houses"]["cusps"][0].as_f64().unwrap();
        let delta = (asc - cusp1).rem_euclid(360.0);
        assert!(delta < 30.0, "house 1 cusp {cusp1} not in ASC ({asc})'s sign");
    }

    #[test]
    fn dasha_is_grounded_in_the_nakshatra() {
        if !mount_web() {
            eprintln!("web blob missing — skipped");
            return;
        }
        let chart: Value = serde_json::from_str(&chart_json(TEST_JD, 51.5, 0.0, "W").unwrap()).unwrap();
        let d: Value = serde_json::from_str(&dasha_json(TEST_JD, TEST_JD).unwrap()).unwrap();
        let mds = d["mahadashas"].as_array().unwrap();
        assert_eq!(mds.len(), 9, "one full 120-year cycle");
        // First mahadasha lord = nakshatra index % 9, and the balance fits inside it.
        let nak_idx = chart["nakshatra"]["index"].as_u64().unwrap() as usize;
        assert_eq!(mds[0]["lord"].as_str().unwrap(), LORDS[nak_idx % 9].0);
        let balance = d["birthBalanceYears"].as_f64().unwrap();
        assert!(balance >= 0.0 && balance <= LORDS[nak_idx % 9].1 + 1e-9);
        // Antardashas nest nine deep and tile their parent.
        for md in mds {
            let ads = md["subperiods"].as_array().unwrap();
            assert_eq!(ads.len(), 9);
            let first = ads[0]["startJd"].as_f64().unwrap();
            let last = ads[8]["endJd"].as_f64().unwrap();
            assert!((first - md["startJd"].as_f64().unwrap()).abs() < 1e-6);
            assert!((last - md["endJd"].as_f64().unwrap()).abs() < 1e-6);
        }
    }

    /// The period running *now* must be reported as current, not the one that ran
    /// at birth. These two are a century apart at most, so conflating them is a
    /// visible wrong answer on the calculator page.
    #[test]
    fn the_current_dasha_follows_the_present_not_the_birth() {
        if !mount_web() {
            eprintln!("web blob missing — skipped");
            return;
        }
        let birth = 2448058.0; // 1990-06-15
        let as_of = birth + 40.0 * DPY; // four decades later — past any single mahadasha
        let d: Value = serde_json::from_str(&dasha_json(birth, as_of).unwrap()).unwrap();
        assert!(d["asOfWithinCycle"].as_bool().unwrap(), "40 years on is still inside the cycle");
        let mds = d["mahadashas"].as_array().unwrap();

        let current: Vec<&Value> = mds.iter().filter(|m| m["isActive"].as_bool().unwrap()).collect();
        assert_eq!(current.len(), 1, "exactly one mahadasha runs at the present");
        let cur = current[0];
        let cur_start = cur["unclippedStartJd"].as_f64().unwrap();
        let cur_end = cur["endJd"].as_f64().unwrap();
        assert!(cur_start <= as_of && as_of < cur_end, "current MD [{cur_start}, {cur_end}) must hold the present");

        // The regression: the mahadasha containing the birth instant used to be the
        // one flagged current.
        let at_birth = mds.iter().find(|m| {
            let s = m["unclippedStartJd"].as_f64().unwrap();
            let e = m["endJd"].as_f64().unwrap();
            s <= birth && birth < e
        });
        assert!(at_birth.is_some(), "a mahadasha must contain the birth instant");
        assert!(
            !at_birth.unwrap()["isActive"].as_bool().unwrap(),
            "the birth-era mahadasha must not also be current"
        );

        // Exactly one antardasha runs at the present, and it sits inside the current MD.
        let active_ads: Vec<&Value> = mds
            .iter()
            .flat_map(|m| m["subperiods"].as_array().unwrap())
            .filter(|ad| ad["isActive"].as_bool().unwrap())
            .collect();
        assert_eq!(active_ads.len(), 1, "exactly one antardasha runs at the present");
        let ad = active_ads[0];
        assert!(
            ad["startJd"].as_f64().unwrap() >= cur_start - 1e-6
                && ad["endJd"].as_f64().unwrap() <= cur_end + 1e-6,
            "the current antardasha must nest inside the current mahadasha"
        );
    }

    /// A present beyond the 120 years shown must be reported as such rather than
    /// leaving the page with nothing marked current and no explanation.
    #[test]
    fn a_present_past_the_shown_cycle_is_reported() {
        if !mount_web() {
            eprintln!("web blob missing — skipped");
            return;
        }
        let birth = 2448058.0;
        let d: Value = serde_json::from_str(&dasha_json(birth, birth + 200.0 * DPY).unwrap()).unwrap();
        assert!(!d["asOfWithinCycle"].as_bool().unwrap(), "200 years on is past one cycle");
        assert!(
            d["mahadashas"]
                .as_array()
                .unwrap()
                .iter()
                .all(|m| !m["isActive"].as_bool().unwrap()),
            "nothing may claim to be current outside the cycle"
        );
    }

    #[test]
    fn zr_starts_at_the_lot_sign_and_looses_the_bond() {
        if !mount_web() {
            eprintln!("web blob missing — skipped");
            return;
        }
        let v: Value = serde_json::from_str(&zr_json(TEST_JD, 51.5, 0.0, "W", 150.0, false).unwrap()).unwrap();
        let l1 = v["l1"].as_array().unwrap();
        assert!(!l1.is_empty());
        assert_eq!(l1[0]["sign"].as_str().unwrap(), v["lotSign"].as_str().unwrap());
        // L1 periods run in zodiacal order with the classical sign lengths.
        for (i, p) in l1.iter().enumerate() {
            let sign = SIGN_NAMES.iter().position(|s| *s == p["sign"].as_str().unwrap()).unwrap();
            let years = p["endJd"].as_f64().unwrap() - p["startJd"].as_f64().unwrap();
            if i + 1 < l1.len() {
                assert!((years - SIGN_YEARS[sign] as f64 * 360.0).abs() < 1e-6, "L1[{}] len {years}", i);
            }
        }
        let l2 = v["l2"].as_array().unwrap();
        assert!(!l2.is_empty());
        assert_eq!(l2[0]["sign"].as_str().unwrap(), l1[0]["sign"].as_str().unwrap());
        // A 150-year span must exercise the LoB somewhere in L2.
        assert!(l2.iter().any(|p| p["isLob"].as_bool().unwrap()), "no LoB in 150 years");
    }

    #[test]
    fn export_bundle_round_trips_and_verifies() {
        let input = json!({
            "label": "Test Chart", "year": 1990, "month": 6, "day": 15,
            "timeType": "EXACT", "timeStr": "12:00", "locationName": "London",
            "timezone": "Europe/London", "lat": 51.5, "lon": 0.0, "hsys": "W",
        })
        .to_string();
        let out: Value = serde_json::from_str(&export_bundle(&input).unwrap()).unwrap();
        let env = &out["envelope"];
        assert_eq!(env["format"].as_str().unwrap(), "parabola-bundle-v1");
        assert_eq!(env["kind"].as_str().unwrap(), "chart");

        // Decode the payload the way the app's inspector does and verify hash8.
        let b64 = env["payloadB64"].as_str().unwrap();
        let deflated = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(b64).unwrap();
        let mut dec = flate2::read::DeflateDecoder::new(&deflated[..]);
        let mut payload = Vec::new();
        std::io::Read::read_to_end(&mut dec, &mut payload).unwrap();
        let hash = blake3::hash(&payload).to_hex()[..8].to_string();
        assert_eq!(env["hash8"].as_str().unwrap(), hash);

        let p: Value = serde_json::from_slice(&payload).unwrap();
        assert_eq!(p["kind"].as_str().unwrap(), "chart");
        assert_eq!(p["chart"]["label"].as_str().unwrap(), "Test Chart");
        assert_eq!(p["chart"]["timeStr"].as_str().unwrap(), "12:00:00");
        assert_eq!(p["chart"]["hsys"].as_str().unwrap(), "W");
        assert!(p["chart"]["year"].as_i64().unwrap() == 1990);

        // Small payload -> single-frame deep link.
        let uri = out["uri"].as_str().unwrap();
        assert!(uri.starts_with(&format!("parabola://v1/s/{}", env["hash8"].as_str().unwrap())));
        assert_eq!(out["filename"].as_str().unwrap(), "test-chart.parabola");
    }

    #[test]
    fn export_rejects_incomplete_charts() {
        assert!(export_bundle("{}").is_err());
        assert!(export_bundle(r#"{"label":"X"}"#).is_err());
        assert!(export_bundle(r#"{"label":"X","year":1990,"timeType":"EXACT"}"#).is_err());
        assert!(export_bundle(r#"{"label":"X","year":99999,"timeStr":"12:00"}"#).is_err());
        // Approximate times need no clock string.
        let ok = export_bundle(r#"{"label":"X","year":1990,"timeType":"UNKNOWN"}"#);
        assert!(ok.is_ok(), "{:?}", ok.err());
    }

    /// The app CLI is the reference: the web engines are ports of parabola-astro,
    /// so they must agree with `parabola dasha compute` / `parabola export zr`
    /// on the same chart. Skipped when the CLI hasn't been built.
    fn app_cli() -> Option<std::process::Command> {
        let bin = format!("{}/../../target/release/parabola", env!("CARGO_MANIFEST_DIR"));
        if std::path::Path::new(&bin).exists() {
            Some(std::process::Command::new(bin))
        } else {
            eprintln!("app CLI not built — parity skipped");
            None
        }
    }

    #[test]
    fn dasha_parity_with_app_cli() {
        let Some(mut cli) = app_cli() else { return };
        let out = cli
            .args(["dasha", "compute", "--jd", "2448058.0", "--seed", "moon", "--levels", "2", "--json"])
            .output()
            .expect("run CLI");
        assert!(out.status.success(), "CLI failed: {}", String::from_utf8_lossy(&out.stderr));
        let app: Value = serde_json::from_slice(&out.stdout).expect("CLI JSON");
        let mine: Value = dasha_timeline(2448058.0, 2448058.0).unwrap();

        assert_eq!(mine["nakshatra"]["name"], app["nakshatraName"]);
        assert_eq!(mine["nakshatra"]["index"], app["nakshatraIndex"]);
        assert_eq!(mine["nakshatra"]["pada"], app["nakshatraPada"]);
        // Engine ayanamsa vs the app's pure Lahiri formula: arcseconds must agree.
        assert!(
            (mine["ayanamsaDeg"].as_f64().unwrap() - app["ayanamsaDeg"].as_f64().unwrap()).abs() < 1e-3,
            "ayanamsa {} vs {}", mine["ayanamsaDeg"], app["ayanamsaDeg"]
        );
        assert!(
            (mine["birthBalanceYears"].as_f64().unwrap() - app["birthBalanceYears"].as_f64().unwrap()).abs() < 1e-6
        );

        let app_mds = app["mahadashas"].as_array().unwrap();
        let mine_mds = mine["mahadashas"].as_array().unwrap();
        assert_eq!(app_mds.len(), mine_mds.len());
        for (a, m) in app_mds.iter().zip(mine_mds) {
            assert_eq!(a["lord"], m["lord"], "MD lord");
            for field in ["startJd", "unclippedStartJd", "endJd"] {
                assert!(
                    (a[field].as_f64().unwrap() - m[field].as_f64().unwrap()).abs() < 1e-4,
                    "MD {field}: {} vs {}", a[field], m[field]
                );
            }
            let a_ads = a["subperiods"].as_array().unwrap();
            let m_ads = m["subperiods"].as_array().unwrap();
            assert_eq!(a_ads.len(), m_ads.len(), "AD count under {}", a["lord"]);
            for (x, y) in a_ads.iter().zip(m_ads) {
                assert_eq!(x["lord"], y["lord"], "AD lord under {}", a["lord"]);
                for field in ["startJd", "endJd"] {
                    assert!(
                        (x[field].as_f64().unwrap() - y[field].as_f64().unwrap()).abs() < 1e-4,
                        "AD {} {field}: {} vs {}", x["lord"], x[field], y[field]
                    );
                }
            }
        }
    }

    #[test]
    fn zr_parity_with_app_cli() {
        let Some(mut cli) = app_cli() else { return };
        let dest = std::env::temp_dir().join("parabola-web-zr-parity.json");
        let out = cli
            .args([
                "export", "zr", "--jd", "2448058.0", "--lat", "51.5", "--lon", "0.0",
                "--hsys", "W", "--lot", "0", "-f", "json", "-o", dest.to_str().unwrap(),
            ])
            .output()
            .expect("run CLI");
        assert!(out.status.success(), "CLI failed: {}", String::from_utf8_lossy(&out.stderr));
        let app: Value = serde_json::from_str(&std::fs::read_to_string(&dest).unwrap()).expect("CLI JSON");
        let mine: Value = zr_timeline(2448058.0, 51.5, 0.0, b'W', 84.0, false).unwrap();
        let _ = std::fs::remove_file(&dest);

        assert_eq!(mine["lotSign"], app["l1"][0]["sign"], "lot sign (L1[0] starts at the lot)");
        let a_l1 = app["l1"].as_array().unwrap();
        let m_l1 = mine["l1"].as_array().unwrap();
        assert_eq!(a_l1.len(), m_l1.len(), "L1 count");
        for (a, m) in a_l1.iter().zip(m_l1) {
            assert_eq!(a["sign"], m["sign"], "L1 sign");
            for field in ["startJd", "endJd"] {
                assert!((a[field].as_f64().unwrap() - m[field].as_f64().unwrap()).abs() < 1e-6, "L1 {field}: {} vs {}", a[field], m[field]);
            }
        }
        let a_l2 = app["l2"].as_array().unwrap();
        let m_l2 = mine["l2"].as_array().unwrap();
        assert_eq!(a_l2.len(), m_l2.len(), "L2 count");
        for (a, m) in a_l2.iter().zip(m_l2) {
            assert_eq!(a["sign"], m["sign"], "L2[{}] sign", a["index"]);
            assert_eq!(a["isLob"], m["isLob"], "L2[{}] isLob", a["index"]);
            assert_eq!(a["parent"], m["parent"], "L2[{}] parent", a["index"]);
            for field in ["startJd", "endJd"] {
                assert!((a[field].as_f64().unwrap() - m[field].as_f64().unwrap()).abs() < 1e-6, "L2[{}] {field}: {} vs {}", a["index"], a[field], m[field]);
            }
        }
    }

    #[test]
    fn web_slice_agrees_with_the_full_blob() {
        let Some(web) = ephe("ephe_web_blob.bin") else { eprintln!("web blob missing — skipped"); return };
        let Some(full) = ephe("ephe_blob.bin") else { eprintln!("full blob missing — skipped"); return };
        assert!(laminar_one::mount_ephe_blob_bytes(web).is_ok());
        let web: Value = serde_json::from_str(&chart_json(TEST_JD, 51.5, 0.0, "W").unwrap()).unwrap();
        assert!(laminar_one::mount_ephe_blob_bytes(full).is_ok());
        let full: Value = serde_json::from_str(&chart_json(TEST_JD, 51.5, 5.0, "W").unwrap()).unwrap();
        // Same DE441 behind both slices; CZ re-encoding keeps them within micro-arcseconds.
        for name in ["Sun", "Moon", "Jupiter", "Saturn"] {
            let a = body(&web, name)["lon"].as_f64().unwrap();
            let b = body(&full, name)["lon"].as_f64().unwrap();
            assert!((a - b).abs() < 1e-4, "{name}: web {a} vs full {b}");
        }
    }
}
