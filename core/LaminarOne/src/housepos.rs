//! House position of a body (`swe_house_pos`) and Gauquelin sectors (`swe_gauquelin_sector`).
//!
//! Clean-room (Apache-2.0): every system is written from its published geometrical definition; the
//! list of systems that only get the simple cusp-distance method, the values in polar regions and the
//! warnings follow the programmer's manual and calls of the reference library's public functions.
//!
//! Inside this file a position is an angle in degrees: 0 at the Ascendant, 90 at the IC, 180 at the
//! Descendant, 270 at the MC.

use std::os::raw::{c_char, c_int};

use crate::astrometry::{calc_internal, swe_sidtime, write_c_err};
use crate::bindings::*;
use crate::blob::ensure_auto_mounted;
use crate::compat::{degnorm, difdeg2n};
use crate::houses::{swe_houses_armc, swe_rise_trans};

const POLAR_WARNING: &str = "Otto Ludwig procedure within circumpolar regions.";

struct Sky {
    armc: f64,
    lat: f64,
    eps: f64,
    asc: f64,
    mc: f64,
    /// Ecliptic longitude, right ascension and declination of the body.
    lon: f64,
    ra: f64,
    dec: f64,
    /// Unit vector of the body: east, north and up.
    enu: [f64; 3],
}

/// Equatorial direction (degrees) in the frame east, north, up.
fn horizon_vector(ra: f64, dec: f64, armc: f64, lat: f64) -> [f64; 3] {
    let (sh, ch) = (ra - armc).to_radians().sin_cos();
    let (sd, cd) = dec.to_radians().sin_cos();
    let (sp, cp) = lat.to_radians().sin_cos();
    [cd * sh, sd * cp - cd * ch * sp, sd * sp + cd * ch * cp]
}

fn equatorial(lon: f64, lat: f64, eps: f64) -> (f64, f64) {
    let mut out = [0.0; 3];
    unsafe { crate::compat::swe_cotrans([lon, lat, 1.0].as_ptr(), out.as_mut_ptr(), -eps) };
    (out[0], out[1])
}

fn asin_deg(x: f64) -> f64 {
    x.clamp(-1.0, 1.0).asin().to_degrees()
}

fn tand(x: f64) -> f64 {
    x.to_radians().tan()
}

/// Position of `x` between consecutive cusps, as `index + fraction` (0-based).
fn between_cusps(x: f64, cusps: &[f64]) -> f64 {
    for (i, &c) in cusps.iter().enumerate() {
        let size = degnorm(cusps[(i + 1) % cusps.len()] - c);
        let d = degnorm(x - c);
        if d < size {
            return i as f64 + d / size;
        }
    }
    0.0
}

/// Placidus: share of the body's own diurnal or nocturnal semi-arc.
fn placidus(s: &Sky, polar: &mut bool) -> f64 {
    let t = tand(s.lat) * tand(s.dec);
    *polar = t.abs() >= 1.0;
    let day = 90.0 + asin_deg(t); // a body that never sets has the whole circle for its day
    let md = difdeg2n(s.ra, s.armc);
    if md.abs() <= day {
        270.0 + if day > 0.0 { md / day * 90.0 } else { 0.0 }
    } else {
        90.0 + difdeg2n(md, 180.0) / (180.0 - day) * 90.0
    }
}

/// Root of an increasing function on `[a, b]`.
fn root(f: impl Fn(f64) -> f64, mut a: f64, mut b: f64) -> f64 {
    for _ in 0..60 {
        let m = 0.5 * (a + b);
        if f(m) > 0.0 { b = m } else { a = m }
    }
    a
}

/// Polich/Page: like Placidus, but the pole height grows with the tangent of the latitude.
fn topocentric(s: &Sky) -> f64 {
    let t = tand(s.lat) * tand(s.dec);
    let md = difdeg2n(s.ra, s.armc);
    if t.abs() <= 1.0 {
        // Solve md = x + ad(share of the quadrant) for x, the distance from the meridian.
        let rest = |x: f64| {
            let share = if x.abs() <= 90.0 { x / 90.0 } else { (180.0 * x.signum() - x) / 90.0 };
            x + asin_deg(share * t) - md
        };
        return 270.0 + root(rest, -180.0, 180.0);
    }
    // A body that never sets moves away from the MC and back to it; one that never rises, from the IC.
    let (base, md) = if t > 0.0 { (270.0, md) } else { (90.0, difdeg2n(md, 180.0)) };
    let (t, m, turn) = (t.abs(), md.abs(), 90.0 / t.abs());
    let x = if m <= turn + 90.0 {
        root(|x| x + asin_deg(x / 90.0 * t) - m, 0.0, turn)
    } else {
        root(|x| m - (180.0 - asin_deg(x / 90.0 * t) + x), 0.0, turn)
    };
    base + x * md.signum()
}

/// APC: the body's circle through the north and south points, met by the Ascendant's parallel.
fn apc(s: &Sky, prime: f64) -> f64 {
    let (_, dec) = equatorial(s.asc, 0.0, s.eps);
    let (sd, cd) = dec.to_radians().sin_cos();
    let (sp, cp) = s.lat.to_radians().sin_cos();
    let (sin_p, cos_p) = prime.sin_cos();
    let (a, b) = (cd * sin_p, cd * cp * cos_p);
    let spread = (-sd * sp * cos_p / a.hypot(b)).clamp(-1.0, 1.0).acos();
    // Of the two crossings, the one on the body's half of the circle.
    let on_half = |h: &f64| {
        let (sh, ch) = h.sin_cos();
        cd * sh * cos_p - (sd * sp + cd * ch * cp) * sin_p
    };
    let h = [a.atan2(b) + spread, a.atan2(b) - spread]
        .into_iter()
        .max_by(|x, y| on_half(x).total_cmp(&on_half(y)))
        .unwrap_or(0.0);
    let day = 90.0 + asin_deg(sd / cd * sp / cp);
    let h = difdeg2n(h.to_degrees(), 0.0);
    if h.abs() <= day {
        270.0 + if day > 0.0 { h / day * 90.0 } else { 0.0 }
    } else {
        90.0 + difdeg2n(h, 180.0) / (180.0 - day) * 90.0
    }
}

/// Savard-A: equal parts of the latitude set off on the prime vertical give the cusps; evenly between them.
fn savard(lat: f64, prime: f64) -> f64 {
    let phi = lat.to_radians();
    let cusp = |q: f64| {
        let share = if phi.abs() < 1e-10 { q } else { (q * phi).sin() / phi.sin() };
        asin_deg(share)
    };
    let height = asin_deg(prime.sin().abs());
    let cusps = [0.0, cusp(1.0 / 3.0), cusp(2.0 / 3.0), 90.0];
    let i = (0..2).find(|&i| height < cusps[i + 1]).unwrap_or(2);
    let part = (i as f64 + (height - cusps[i]) / (cusps[i + 1] - cusps[i])) * 30.0 * prime.sin().signum();
    if prime.cos() >= 0.0 { part } else { 180.0 - part }
}

/// Koch: the body's rising or setting, measured in the semi-arc of the MC's degree.
fn koch(s: &Sky, warning: &mut &'static str) -> f64 {
    let (_, mc_dec) = equatorial(s.mc, 0.0, s.eps);
    let (body, mc) = (tand(s.lat) * tand(s.dec), tand(s.lat) * tand(mc_dec));
    if body.abs() > 1.0 || mc.abs() > 1.0 {
        *warning = "Koch house position, doubtful result in circumpolar area";
    }
    let (ad, quadrant) = (asin_deg(body), 90.0 + asin_deg(mc));
    if quadrant <= 0.0 {
        return f64::NAN;
    }
    let md = difdeg2n(s.ra, s.armc);
    let (base, part) = if md >= 0.0 { (0.0, md - ad - 90.0) } else { (180.0, md + ad + 90.0) };
    if part.abs() > quadrant {
        *warning = "Koch house position failed in circumpolar area";
        return f64::NAN;
    }
    base + part / quadrant * 90.0
}

/// Alcabitius: hour circles that divide the semi-arcs of the Ascendant's degree.
fn alcabitius(s: &Sky) -> f64 {
    let (asc_ra, _) = equatorial(s.asc, 0.0, s.eps);
    let day = degnorm(asc_ra - s.armc);
    let md = degnorm(s.ra - s.armc);
    let (half, md) = if md >= 180.0 { (180.0, md - 180.0) } else { (0.0, md) };
    let quarter = if md < day { md / day * 90.0 } else { 90.0 + (md - day) / (180.0 - day) * 90.0 };
    270.0 + half + quarter
}

/// Krusinski: the circle through Ascendant and zenith, met by the body's hour circle.
fn krusinski(s: &Sky) -> f64 {
    let cross = |a: [f64; 3], b: [f64; 3]| {
        [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
    };
    let dot = |a: [f64; 3], b: [f64; 3]| a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    let (ra, dec) = equatorial(s.asc, 0.0, s.eps);
    let asc = horizon_vector(ra, dec, s.armc, s.lat); // on the horizon, so square to the zenith
    let (sp, cp) = s.lat.to_radians().sin_cos();
    let pole = [0.0, cp, sp];
    let mut v = cross(cross(pole, s.enu), cross(asc, [0.0, 0.0, 1.0]));
    // Of the two crossings, the one on the body's side of the pole.
    let side = horizon_vector(s.ra, 0.0, s.armc, s.lat);
    if dot(v, side) < 0.0 {
        v = v.map(|c| -c);
    }
    (-v[2]).atan2(dot(v, asc)).to_degrees()
}

fn position(hsys: u8, s: &Sky, cusps: &[f64; 12], warning: &mut &'static str) -> f64 {
    let md = s.ra - s.armc;
    // Angle of the circle through the body and the north and south points, on the prime vertical.
    let prime = (-s.enu[2]).atan2(s.enu[0]);
    match hsys {
        b'A' | b'E' => s.lon - s.asc,
        b'V' => s.lon - s.asc + 15.0,
        b'W' => s.lon - (s.asc / 30.0).floor() * 30.0,
        b'D' => s.lon - s.mc + 270.0,
        b'N' => s.lon,
        b'O' | b'S' => {
            let quadrants = [s.asc, s.mc + 180.0, s.asc + 180.0, s.mc].map(degnorm);
            between_cusps(s.lon, &quadrants) * 90.0 + if hsys == b'S' { 15.0 } else { 0.0 }
        }
        b'C' => prime.to_degrees(),
        // Without the Sun's declination Sunshine houses are those of Regiomontanus.
        b'R' | b'I' => (prime.sin() / s.lat.to_radians().cos()).atan2(prime.cos()).to_degrees(),
        b'X' => md + 270.0,
        b'F' => s.ra - equatorial(s.asc, 0.0, s.eps).0,
        b'M' => {
            let (sl, cl) = s.lon.to_radians().sin_cos();
            sl.atan2(cl * s.eps.to_radians().cos()).to_degrees() - s.armc + 270.0
        }
        b'H' => s.enu[0].atan2(-s.enu[1]).to_degrees() + 270.0,
        b'T' => topocentric(s),
        b'K' => koch(s, warning),
        b'B' => alcabitius(s),
        b'U' => krusinski(s),
        b'Y' => apc(s, prime),
        b'J' => savard(s.lat, prime),
        b'L' | b'Q' => {
            match hsys {
                b'L' => *warning = "swe_house_pos(): using simplified algorithm for system L",
                _ => *warning = "swe_house_pos(): using simplified algorithm for system Q",
            }
            between_cusps(s.lon, cusps) * 30.0
        }
        _ => {
            let mut polar = false;
            let p = placidus(s, &mut polar);
            if polar {
                *warning = POLAR_WARNING;
            }
            p
        }
    }
}

fn house_pos(armc: f64, lat: f64, eps: f64, hsys: u8, body: [f64; 2], warning: &mut &'static str) -> f64 {
    let hsys = hsys.to_ascii_uppercase();
    let (mut cusps, mut ascmc) = ([0.0; 37], [0.0; 10]);
    // Systems whose cusps fail near the poles still give the Ascendant and MC.
    let for_cusps = if matches!(hsys, b'L' | b'Q') { hsys } else { b'O' };
    unsafe { swe_houses_armc(armc, lat, eps, for_cusps as c_int, cusps.as_mut_ptr(), ascmc.as_mut_ptr()) };
    let (ra, dec) = equatorial(body[0], body[1], eps);
    let s = Sky {
        armc,
        lat,
        eps,
        asc: ascmc[0],
        mc: ascmc[1],
        lon: degnorm(body[0]),
        ra,
        dec,
        enu: horizon_vector(ra, dec, armc, lat),
    };
    let twelve: [f64; 12] = std::array::from_fn(|i| cusps[i + 1]);
    let p = position(hsys, &s, &twelve, warning);
    if !p.is_finite() {
        return 0.0;
    }
    let p = degnorm(p);
    if hsys == b'G' {
        return degnorm(-p) / 10.0 + 1.0;
    }
    p / 30.0 + 1.0
}

/// 1.0 up to 13.0 (37.0 for `G`, which counts clockwise); 0 when Koch's method has no answer.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_house_pos(
    armc: f64,
    geolat: f64,
    eps: f64,
    hsys: c_int,
    xpin: *const f64,
    serr: *mut c_char,
) -> f64 {
    if xpin.is_null() || ![armc, geolat, eps].iter().all(|v| v.is_finite()) {
        write_c_err(serr, "Invalid parameter in swe_house_pos");
        return 0.0;
    }
    let mut warning = "";
    let pos = house_pos(armc, geolat, eps, hsys as u8, unsafe { [*xpin, *xpin.add(1)] }, &mut warning);
    write_c_err(serr, warning);
    pos
}

struct SectorQuery<'a> {
    tjd_ut: f64,
    ipl: i32,
    star: *const c_char,
    iflag: i32,
    geopos: &'a [f64; 3],
}

/// Sector from the moments of rising and setting around `tjd_ut`.
fn sector_from_risings(q: &SectorQuery, imeth: i32, press: f64, temp: f64) -> Result<f64, String> {
    let bits = match imeth {
        2 => SE_BIT_DISC_CENTER | SE_BIT_NO_REFRACTION,
        3 => SE_BIT_DISC_CENTER,
        4 => SE_BIT_NO_REFRACTION,
        _ => 0,
    };
    let next = |event: u32, from: f64| -> Result<f64, String> {
        let (mut t, mut err) = (0.0, [0 as c_char; 256]);
        let rc = unsafe {
            swe_rise_trans(
                from,
                q.ipl,
                q.star,
                q.iflag & SEFLG_EPHE_FLAGS as i32,
                (event | bits) as c_int,
                q.geopos.as_ptr(),
                press,
                temp,
                &mut t,
                err.as_mut_ptr(),
            )
        };
        match rc {
            0.. => Ok(t),
            -2 => Err("rise or set not found (body is circumpolar)".to_string()),
            _ => Err(unsafe { std::ffi::CStr::from_ptr(err.as_ptr()) }.to_string_lossy().into_owned()),
        }
    };
    let (rise, set) = (next(SE_CALC_RISE, q.tjd_ut)?, next(SE_CALC_SET, q.tjd_ut)?);
    // The event that comes second belongs to the half now running; its beginning lies before.
    let (begin_event, end, first) = if set < rise { (SE_CALC_RISE, set, 1.0) } else { (SE_CALC_SET, rise, 19.0) };
    let mut begin = next(begin_event, q.tjd_ut - 1.2)?;
    while let Ok(t) = next(begin_event, begin + 0.1) {
        if t >= q.tjd_ut {
            break;
        }
        begin = t;
    }
    Ok(first + (q.tjd_ut - begin) / (end - begin) * 18.0)
}

fn gauquelin(q: &SectorQuery, imeth: i32, press: f64, temp: f64) -> Result<f64, String> {
    if imeth >= 2 {
        return sector_from_risings(q, imeth, press, temp);
    }
    let star = if q.star.is_null() { "".into() } else { unsafe { std::ffi::CStr::from_ptr(q.star) }.to_string_lossy() };
    let flags = q.iflag & !((SEFLG_EQUATORIAL | SEFLG_XYZ | SEFLG_RADIANS | SEFLG_SIDEREAL) as i32);
    let x = if star.is_empty() {
        calc_internal(q.tjd_ut, true, q.ipl, flags)?.0
    } else {
        let row = crate::compat::old_lookup(&star).ok_or_else(|| format!("star {star} not found"))?;
        let body = crate::eclipse::Body { ipl: -1, star: format!(",{}", row.key), radius_km: 0.0 };
        let p = body.position(q.tjd_ut, flags)?;
        [p[0], p[1], p[2], 0.0, 0.0, 0.0]
    };
    let eps = calc_internal(q.tjd_ut, true, SE_ECL_NUT, SEFLG_SWIEPH as i32)?.0[0];
    let armc = degnorm(unsafe { swe_sidtime(q.tjd_ut) } * 15.0 + q.geopos[0]);
    let lat = if imeth == 0 { x[1] } else { 0.0 };
    Ok(house_pos(armc, q.geopos[1], eps, b'G', [x[0], lat], &mut ""))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_gauquelin_sector(
    tjd_ut: f64,
    ipl: c_int,
    starname: *const c_char,
    iflag: c_int,
    imeth: c_int,
    geopos: *const f64,
    atpress: f64,
    attemp: f64,
    dgsect: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if geopos.is_null() || dgsect.is_null() || !tjd_ut.is_finite() {
        write_c_err(serr, "Invalid parameter in swe_gauquelin_sector");
        return -1;
    }
    if !(0..=5).contains(&imeth) {
        write_c_err(serr, &format!("invalid method: {imeth}"));
        return -1;
    }
    ensure_auto_mounted(None);
    let place = unsafe { [*geopos, *geopos.add(1), *geopos.add(2)] };
    let star = if starname.is_null() || unsafe { *starname } == 0 { std::ptr::null() } else { starname };
    let q = SectorQuery { tjd_ut, ipl, star, iflag, geopos: &place };
    match gauquelin(&q, imeth, atpress, attemp) {
        Ok(v) => {
            unsafe { *dgsect = v };
            0
        }
        Err(msg) => {
            unsafe { *dgsect = 0.0 };
            write_c_err(serr, &msg);
            -1
        }
    }
}
