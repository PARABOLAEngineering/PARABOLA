use crate::lots::normalize_deg;
use crate::ops::ZodiacCalculation;
use laminar_one::bindings::{
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_SATURN, SE_SIDM_FAGAN_BRADLEY, SE_SUN, SE_VENUS,
    SEFLG_EQUATORIAL, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, int32, swe_calcvec_ut,
    swe_set_sid_mode,
};
use laminar_one::geom::{brent_root_angle_offset, signed_angle_diff_deg};
use laminar_one::sidereal::{
    JulianDate, ScopedSweStateGuard, SiderealConfig, calculate_planets_sidereal,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LunationKind {
    New,
    Full,
    SolarEclipse,
    LunarEclipse,
}

#[derive(Debug, Clone, Copy)]
pub struct Lunation {
    pub jd: f64,
    pub kind: LunationKind,
    pub ecliptic_longitude: f64,
    pub sign: u8, // 0..11
    pub is_eclipse: bool,
    pub node_orb: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LunationLinkKind {
    CurrentCycleNew,
    CurrentCycleFull,
    PreviousSameSign,
    PreviousEclipseOnAxis,
    Prenatal,
}

#[derive(Debug, Clone)]
pub struct LunationLink {
    pub kind: LunationLinkKind,
    pub lunation: Lunation,
    pub orb_days: f32,
}

#[derive(Debug, Clone)]
pub struct LunationContext {
    pub event_jd: f64,
    pub links: Vec<LunationLink>,
}

#[derive(Debug, Clone, Copy)]
pub struct ScanOptions {
    pub eclipse_node_orb_deg: f64,
    pub step_days: f64,
}

impl Default for ScanOptions {
    fn default() -> Self {
        Self {
            eclipse_node_orb_deg: 1.5,
            step_days: 0.5,
        }
    }
}

#[derive(Debug, Clone)]
pub struct EphemerisConfig {
    pub zodiac: ZodiacCalculation,
    pub sidereal_config: Option<SiderealConfig>,
}

impl Default for EphemerisConfig {
    fn default() -> Self {
        Self {
            zodiac: ZodiacCalculation::Tropical,
            sidereal_config: None,
        }
    }
}

pub fn scan_lunations(
    jd_start: f64,
    jd_end: f64,
    eph: &EphemerisConfig,
    opts: ScanOptions,
) -> Vec<Lunation> {
    use rayon::prelude::*;

    if jd_end <= jd_start || opts.step_days <= 0.0 {
        return Vec::new();
    }

    let steps = ((jd_end - jd_start) / opts.step_days).ceil() as usize;

    let mut out: Vec<Lunation> = (0..steps)
        .into_par_iter()
        .flat_map(|i| {
            let t = jd_start + (i as f64) * opts.step_days;
            let t_next = (t + opts.step_days).min(jd_end);
            if t_next <= t {
                return Vec::new();
            }
            let phase_now = phase_angle(t, eph);
            let phase_next = phase_angle(t_next, eph);

            let mut local_out = Vec::new();

            // Check for New (phase crossing 0)
            if crosses(phase_now, phase_next, 0.0) {
                if let Some(lun) = refine_lunation(
                    t,
                    t_next,
                    0.0,
                    LunationKind::New,
                    opts.eclipse_node_orb_deg,
                    eph,
                ) {
                    local_out.push(lun);
                }
            }

            // Check for Full (phase crossing 180)
            if crosses(phase_now, phase_next, 180.0) {
                if let Some(lun) = refine_lunation(
                    t,
                    t_next,
                    180.0,
                    LunationKind::Full,
                    opts.eclipse_node_orb_deg,
                    eph,
                ) {
                    local_out.push(lun);
                }
            }

            local_out
        })
        .collect();

    out.sort_by(|a, b| a.jd.partial_cmp(&b.jd).unwrap_or(std::cmp::Ordering::Equal));
    out
}

/// Build a lunation context around an event JD (past 40d local scan, callbacks in past 400d).
pub fn build_lunation_context(
    jd_event: f64,
    eph: &EphemerisConfig,
    prenatal: Option<&[Lunation]>,
) -> LunationContext {
    let local = scan_lunations(
        jd_event - 40.0,
        jd_event,
        eph,
        ScanOptions::default(),
    );
    let past = scan_lunations(jd_event - 400.0, jd_event, eph, ScanOptions::default());

    let mut links = Vec::new();

    if let Some(last_new) = local
        .iter()
        .filter(|l| l.jd <= jd_event && matches!(l.kind, LunationKind::New | LunationKind::SolarEclipse))
        .max_by(|a, b| a.jd.partial_cmp(&b.jd).unwrap())
    {
        links.push(LunationLink {
            kind: LunationLinkKind::CurrentCycleNew,
            lunation: *last_new,
            orb_days: (jd_event - last_new.jd).abs() as f32,
        });
    }

    if let Some(last_full) = local
        .iter()
        .filter(|l| l.jd <= jd_event && matches!(l.kind, LunationKind::Full | LunationKind::LunarEclipse))
        .max_by(|a, b| a.jd.partial_cmp(&b.jd).unwrap())
    {
        links.push(LunationLink {
            kind: LunationLinkKind::CurrentCycleFull,
            lunation: *last_full,
            orb_days: (jd_event - last_full.jd).abs() as f32,
        });
    }

    let event_sign = ((normalize_deg(sun_lon(jd_event, eph)) / 30.0).floor() as u8) % 12;
    let event_axis = event_sign % 6;
    if let Some(prev_same_sign) = past
        .iter()
        .filter(|l| l.jd <= jd_event && l.sign == event_sign)
        .max_by(|a, b| a.jd.partial_cmp(&b.jd).unwrap())
    {
        links.push(LunationLink {
            kind: LunationLinkKind::PreviousSameSign,
            lunation: *prev_same_sign,
            orb_days: (jd_event - prev_same_sign.jd).abs() as f32,
        });
    }

    if let Some(prev_eclipse) = past
        .iter()
        .filter(|l| l.jd <= jd_event && l.is_eclipse && (l.sign % 6) == event_axis)
        .max_by(|a, b| a.jd.partial_cmp(&b.jd).unwrap())
    {
        links.push(LunationLink {
            kind: LunationLinkKind::PreviousEclipseOnAxis,
            lunation: *prev_eclipse,
            orb_days: (jd_event - prev_eclipse.jd).abs() as f32,
        });
    }

    if let Some(prenatal_list) = prenatal {
        if let Some(last_pre) = prenatal_list
            .iter()
            .filter(|l| l.jd <= jd_event)
            .max_by(|a, b| a.jd.partial_cmp(&b.jd).unwrap())
        {
            links.push(LunationLink {
                kind: LunationLinkKind::Prenatal,
                lunation: *last_pre,
                orb_days: (jd_event - last_pre.jd).abs() as f32,
            });
        }
    }

    LunationContext {
        event_jd: jd_event,
        links,
    }
}

/// Determine out-of-bounds based on instantaneous declination vs true obliquity of date.
pub fn is_out_of_bounds(jd: f64, ipl: i32) -> bool {
    let eph = EphemerisConfig::default();
    let (_, _, _, _, dec, _) = planet_vector(jd, ipl, &eph);
    dec.abs() > crate::analysis::true_obliquity_deg(jd)
}

/// Hellenistic void-of-course Moon check: scan until exact Moon sign ingress for any
/// perfecting Ptolemaic aspect (waxing or waning: 0°, 60°, 90°, 120°, 180°, 240°, 270°, 300°)
/// with Sun..Saturn.
pub fn is_moon_void_of_course(jd: f64) -> bool {
    is_moon_void_of_course_with_eph(jd, &EphemerisConfig::default())
}

fn find_next_moon_sign_ingress(jd: f64, start_sign: i32, eph: &EphemerisConfig) -> f64 {
    let target = (((start_sign + 1).rem_euclid(12)) as f64) * 30.0;
    let step = 0.25;
    let mut t0 = jd;
    let mut lon0 = moon_lon(t0, eph);
    while t0 < jd + 4.5 {
        let t1 = (t0 + step).min(jd + 4.5);
        let lon1 = moon_lon(t1, eph);
        let d0 = signed_angle_diff_deg(target, lon0);
        let d1 = signed_angle_diff_deg(target, lon1);
        if d0.abs() < 90.0 && d1.abs() < 90.0 && d0 * d1 <= 0.0 && (d0 != 0.0 || d1 != 0.0) {
            if let Some(root) = brent_root_angle_offset(t0, 0.0, t1 - t0, 1e-6, 48, |t| {
                signed_angle_diff_deg(target, moon_lon(t, eph))
            }) {
                if root > jd {
                    return root;
                }
            }
            return t1;
        }
        t0 = t1;
        lon0 = lon1;
    }
    jd + 3.0
}

/// Void-of-course Moon scan respecting the provided ephemeris/sidereal configuration.
pub fn is_moon_void_of_course_with_eph(jd: f64, eph: &EphemerisConfig) -> bool {
    const ASPECT_OFFSETS: [f64; 8] = [0.0, 60.0, 90.0, 120.0, 180.0, 240.0, 270.0, 300.0];
    const CLASSICAL_TARGETS: [i32; 6] = [
        SE_SUN as i32,
        SE_MERCURY as i32,
        SE_VENUS as i32,
        SE_MARS as i32,
        SE_JUPITER as i32,
        SE_SATURN as i32,
    ];

    let moon_start = moon_lon(jd, eph);
    let start_sign = ((moon_start / 30.0).floor() as i32).rem_euclid(12);
    let jd_ingress = find_next_moon_sign_ingress(jd, start_sign, eph);
    if jd_ingress <= jd {
        return true;
    }

    let step = 1.0 / 24.0;
    let mut t0 = jd;
    while t0 < jd_ingress {
        let t1 = (t0 + step).min(jd_ingress);
        let m0 = moon_lon(t0, eph);
        let m1 = moon_lon(t1, eph);
        for &planet in &CLASSICAL_TARGETS {
            let p0 = planet_lon(t0, planet, eph);
            let p1 = planet_lon(t1, planet, eph);
            let diff0 = normalize_deg(m0 - p0);
            let diff1 = normalize_deg(m1 - p1);
            for &offset in &ASPECT_OFFSETS {
                let d0 = signed_angle_diff_deg(offset, diff0);
                let d1 = signed_angle_diff_deg(offset, diff1);
                if d0.abs() < 90.0 && d1.abs() < 90.0 && d0 * d1 <= 0.0 && (d0 != 0.0 || d1 != 0.0) {
                    let t_hit = brent_root_angle_offset(t0, 0.0, t1 - t0, 1e-6, 40, |t| {
                        let m = moon_lon(t, eph);
                        let p = planet_lon(t, planet, eph);
                        signed_angle_diff_deg(offset, normalize_deg(m - p))
                    })
                    .unwrap_or((t0 + t1) * 0.5);
                    if t_hit > jd && t_hit <= jd_ingress {
                        let m_hit = moon_lon(t_hit, eph);
                        let hit_sign = ((m_hit / 30.0).floor() as i32).rem_euclid(12);
                        if hit_sign == start_sign || (t_hit - jd_ingress).abs() < 1e-5 {
                            return false;
                        }
                    }
                }
            }
        }
        t0 = t1;
    }
    true
}

pub fn prenatal_lunations(birth_jd: f64, eph: &EphemerisConfig) -> Vec<Lunation> {
    let window_start = birth_jd - 370.0;
    scan_lunations(window_start, birth_jd, eph, ScanOptions::default())
        .into_iter()
        .filter(|l| l.jd < birth_jd)
        .collect()
}

// --- internals ---

fn apply_sidereal_mode(eph: &EphemerisConfig) {
    unsafe {
        match eph.zodiac {
            ZodiacCalculation::Tropical => {
                swe_set_sid_mode(SE_SIDM_FAGAN_BRADLEY as i32, 0.0, 0.0);
            }
            ZodiacCalculation::Sidereal { ayanamsa } => {
                swe_set_sid_mode(ayanamsa.code(), 0.0, 0.0);
            }
        }
    }
}

fn phase_angle(jd: f64, eph: &EphemerisConfig) -> f64 {
    normalize_deg(moon_lon(jd, eph) - sun_lon(jd, eph))
}

fn crosses(a: f64, b: f64, target: f64) -> bool {
    let d0 = signed_angle_diff_deg(target, a);
    let d1 = signed_angle_diff_deg(target, b);
    d0.abs() < 90.0 && d1.abs() < 90.0 && ((d0 <= 0.0 && d1 >= 0.0) || d0 == 0.0)
}

fn refine_lunation(
    t0: f64,
    t1: f64,
    target: f64,
    base_kind: LunationKind,
    _eclipse_orb: f64,
    eph: &EphemerisConfig,
) -> Option<Lunation> {
    let mid = brent_root_angle_offset(
        t0,
        0.0,
        t1 - t0,
        1e-7,
        32,
        |jd| {
            let phase = phase_angle(jd, eph);
            signed_angle_diff_deg(target, phase)
        },
    )?;

    let lon = moon_lon(mid, eph);
    let sign = ((lon / 30.0).floor() as u8).min(11);
    let node_orb = moon_lat(mid, eph).abs();

    // Verify eclipses natively using vendored legacy ephemeris Besselian eclipse routines
    let mut tret = [0.0f64; 10];
    let mut serr_ecl = [0 as std::os::raw::c_char; 256];
    let native_eclipse = unsafe {
        match base_kind {
            LunationKind::New | LunationKind::SolarEclipse => {
                let rc = laminar_one::bindings::swe_sol_eclipse_when_glob(
                    mid - 1.5,
                    SEFLG_SWIEPH as int32,
                    0,
                    tret.as_mut_ptr(),
                    0,
                    serr_ecl.as_mut_ptr(),
                );
                rc > 0 && (tret[0] - mid).abs() < 0.25
            }
            LunationKind::Full | LunationKind::LunarEclipse => {
                let rc = laminar_one::bindings::swe_lun_eclipse_when(
                    mid - 1.5,
                    SEFLG_SWIEPH as int32,
                    0,
                    tret.as_mut_ptr(),
                    0,
                    serr_ecl.as_mut_ptr(),
                );
                rc > 0 && (tret[0] - mid).abs() < 0.25
            }
        }
    };
    let is_eclipse = native_eclipse;
    let kind = match base_kind {
        LunationKind::New if is_eclipse => LunationKind::SolarEclipse,
        LunationKind::Full if is_eclipse => LunationKind::LunarEclipse,
        _ => base_kind,
    };
    Some(Lunation {
        jd: mid,
        kind,
        ecliptic_longitude: lon,
        sign,
        is_eclipse,
        node_orb: node_orb as f32,
    })
}

fn shortest_delta(angle: f64, target: f64) -> f64 {
    let mut d = normalize_deg(angle - target);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

fn planet_vector(jd: f64, ipl: i32, eph: &EphemerisConfig) -> (f64, f64, f64, f64, f64, f64) {
    let mut ra = [0f64; 1];
    let mut dec = [0f64; 1];
    let mut r_eq = [0f64; 1];
    let mut serr_eq = [0 as std::os::raw::c_char; 256];
    let eq_iflag: int32 = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as int32;

    unsafe {
        swe_calcvec_ut(
            ipl,
            eq_iflag,
            &jd as *const f64,
            1,
            ra.as_mut_ptr(),
            dec.as_mut_ptr(),
            r_eq.as_mut_ptr(),
            1,
            serr_eq.as_mut_ptr(),
        );
    }

    if let Some(ref cfg) = eph.sidereal_config {
        if let Ok(rows) = calculate_planets_sidereal(JulianDate::from_f64(jd), &[ipl], cfg) {
            if let Some((_, st)) = rows.first() {
                let (lon_deg, lat_deg, dist_au) = st.position.to_degrees();
                return (lon_deg, lat_deg, dist_au, ra[0], dec[0], 0.0);
            }
        }
    }

    let _swe_guard = ScopedSweStateGuard::reset_on_drop();
    apply_sidereal_mode(eph);

    let mut iflag: int32 = (SEFLG_SWIEPH | SEFLG_SPEED) as int32;
    if matches!(eph.zodiac, ZodiacCalculation::Sidereal { .. }) || eph.sidereal_config.is_some() {
        iflag |= SEFLG_SIDEREAL as int32;
    }

    let mut lon = [0f64; 1];
    let mut lat = [0f64; 1];
    let mut r = [0f64; 1];
    let mut serr = [0 as std::os::raw::c_char; 256];

    unsafe {
        swe_calcvec_ut(
            ipl,
            iflag,
            &jd as *const f64,
            1,
            lon.as_mut_ptr(),
            lat.as_mut_ptr(),
            r.as_mut_ptr(),
            1,
            serr.as_mut_ptr(),
        );
    }

    (lon[0], lat[0], r[0], ra[0], dec[0], 0.0)
}

fn sun_lon(jd: f64, eph: &EphemerisConfig) -> f64 {
    let (lon, _, _, _, _, _) = planet_vector(jd, SE_SUN as i32, eph);
    normalize_deg(lon)
}

fn moon_lon(jd: f64, eph: &EphemerisConfig) -> f64 {
    let (lon, _, _, _, _, _) = planet_vector(jd, SE_MOON as i32, eph);
    normalize_deg(lon)
}

fn planet_lon(jd: f64, ipl: i32, eph: &EphemerisConfig) -> f64 {
    let (lon, _, _, _, _, _) = planet_vector(jd, ipl, eph);
    normalize_deg(lon)
}

fn moon_lat(jd: f64, eph: &EphemerisConfig) -> f64 {
    let (_, lat, _, _, _, _) = planet_vector(jd, SE_MOON as i32, eph);
    lat
}
