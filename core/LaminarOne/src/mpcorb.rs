//! Every minor planet in the Minor Planet Center's MPCORB catalogue (about 1.6 million),
//! read from the memory-mapped `mpcorb.bin` built by `scripts/pack_mpcorb.py`.
//!
//! MPCORB gives each object's osculating orbit at one epoch. A position at another
//! date comes from integrating that orbit numerically under the Sun and the planets,
//! whose positions come from the mounted DE441 blob, so charts decades from the
//! epoch stay close to the true sky rather than drifting like a fixed Kepler ellipse.
//! The 300 asteroids in `ast300_cheb.bin` still use JPL's own fit; this covers the rest.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock, RwLock};

use crate::bindings::{
    SE_EARTH, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_SATURN, SE_SUN,
    SE_URANUS, SE_VENUS,
};
use crate::blob::MappedRegion;

/// Keys at or above this are objects with only a provisional designation.
pub const PROV_KEY_BASE: u32 = 999_990_000;
const MAGIC: &[u8; 16] = b"PARABOLA-MPCORB1";
const HEADER: usize = 64;
const REC: usize = 48;
const HALF_MONTH: &[u8] = b"ABCDEFGHJKLMNOPQRSTUVWXY";
const ORDER: &[u8] = b"ABCDEFGHJKLMNOPQRSTUVWXYZ";
const ORBIT_TYPES: [&str; 11] = [
    "MBA", "Hungaria", "Object with perihelion distance < 1.665 AU", "Apollo", "Amor",
    "Jupiter Trojan", "Phocaea", "Distant Object", "Hilda", "Aten", "Atira",
];

/// Gaussian gravitational constant squared: the Sun's GM in AU³/day².
const GM_SUN: f64 = 0.01720209895 * 0.01720209895;
/// Sun/body mass ratios (IAU 2009 / DE430 values); Earth and Moon split by EMRAT 81.30056907.
const PERTURBERS: [(u32, f64); 9] = [
    (SE_MERCURY, 6_023_597.400),
    (SE_VENUS, 408_523.719),
    (SE_EARTH, 328_900.5596 * (82.30056907 / 81.30056907)),
    (SE_MOON, 328_900.5596 * 82.30056907),
    (SE_MARS, 3_098_703.59),
    (SE_JUPITER, 1_047.348644),
    (SE_SATURN, 3_497.9018),
    (SE_URANUS, 22_902.98),
    (SE_NEPTUNE, 19_412.26),
];
/// Mean obliquity of J2000, the frame of MPCORB's elements (84381.448″).
const EPS_J2000: f64 = 84381.448 / 3600.0 * std::f64::consts::PI / 180.0;
/// shortcut: positions further than this from the orbit's epoch are refused rather than
/// integrated for seconds; raise it if deep-time asteroid charts are wanted.
const MAX_SPAN_DAYS: f64 = 3000.0 * 365.25;

pub struct MpcorbCatalog {
    map: MappedRegion,
    count: usize,
    strings_off: usize,
    strings_len: usize,
    pub numbered: u32,
    pub build_date: u32,
    pub path: String,
    /// (record index, lowercased name) of every named object, built on the first search.
    names: OnceLock<Vec<(u32, Box<str>)>>,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MpcorbObject {
    pub key: u32,
    pub body_id: i32,
    pub number: Option<u32>,
    pub name: Option<String>,
    pub designation: String,
    /// Name if it has one, else "(number) designation" or the designation.
    pub label: String,
    pub epoch_jd: f64,
    pub a: f64,
    pub e: f64,
    pub i_deg: f64,
    pub node_deg: f64,
    pub peri_deg: f64,
    pub m_deg: f64,
    pub h_mag: Option<f64>,
    pub orbit_type: String,
    pub neo: bool,
    pub pha: bool,
}

fn u32_at(b: &[u8], o: usize) -> u32 {
    u32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

impl MpcorbCatalog {
    pub fn open(path: &Path) -> Result<Self, String> {
        let map = MappedRegion::open_with_env(path, "PARABOLA_MPCORB")?;
        let b = map.as_slice();
        if b.len() < HEADER || &b[..16] != MAGIC || u32_at(b, 16) != 1 || u32_at(b, 24) as usize != REC {
            return Err(format!("{} is not a PARABOLA-MPCORB1 catalogue", path.display()));
        }
        let count = u32_at(b, 20) as usize;
        let strings_off = u64::from_le_bytes(b[40..48].try_into().unwrap()) as usize;
        let strings_len = u64::from_le_bytes(b[48..56].try_into().unwrap()) as usize;
        let recs_end = count.checked_mul(REC).and_then(|n| n.checked_add(HEADER));
        if recs_end != Some(strings_off) || strings_off.checked_add(strings_len) != Some(b.len()) {
            return Err(format!("{} is truncated or corrupt", path.display()));
        }
        Ok(Self {
            count,
            strings_off,
            strings_len,
            numbered: u32_at(b, 56),
            build_date: u32_at(b, 60),
            path: path.display().to_string(),
            map,
            names: OnceLock::new(),
        })
    }

    pub fn len(&self) -> usize {
        self.count
    }

    /// Callers keep `idx < self.count`, which `open` proved fits inside the file.
    fn rec(&self, idx: usize) -> &[u8] {
        &self.map.as_slice()[HEADER + idx * REC..HEADER + (idx + 1) * REC]
    }

    fn key_at(&self, idx: usize) -> u32 {
        u32_at(self.rec(idx), 0)
    }

    fn string(&self, off: u32) -> Option<String> {
        if off == u32::MAX || off as usize >= self.strings_len {
            return None;
        }
        let s = &self.map.as_slice()[self.strings_off..];
        let at = off as usize;
        let n = *s.get(at)? as usize;
        s.get(at + 1..at + 1 + n).map(|b| String::from_utf8_lossy(b).into_owned())
    }

    pub fn index_of(&self, key: u32) -> Option<usize> {
        // Numbered objects are dense from 1, so try the direct slot first.
        if key >= 1 && (key as usize) <= self.count && self.key_at(key as usize - 1) == key {
            return Some(key as usize - 1);
        }
        let (mut lo, mut hi) = (0usize, self.count);
        while lo < hi {
            let mid = (lo + hi) / 2;
            match self.key_at(mid).cmp(&key) {
                std::cmp::Ordering::Less => lo = mid + 1,
                std::cmp::Ordering::Greater => hi = mid,
                std::cmp::Ordering::Equal => return Some(mid),
            }
        }
        None
    }

    /// `None` when `idx` is out of range or the record's key cannot be a body id.
    pub fn object(&self, idx: usize) -> Option<MpcorbObject> {
        if idx >= self.count {
            return None;
        }
        let r = self.rec(idx);
        let key = u32_at(r, 0);
        let body_id = i32::try_from(crate::bindings::SE_AST_OFFSET.checked_add(key)?).ok()?;
        let ang = |o: usize| u32_at(r, o) as f64 / 1e5;
        let h = i16::from_le_bytes([r[36], r[37]]);
        let name = self.string(u32_at(r, 40));
        let designation = self.string(u32_at(r, 44)).unwrap_or_default();
        let number = (key < PROV_KEY_BASE).then_some(key);
        let label = match (&name, number) {
            (Some(n), _) => n.clone(),
            (None, Some(num)) => format!("({num}) {designation}"),
            (None, None) => designation.clone(),
        };
        Some(MpcorbObject {
            key,
            body_id,
            number,
            name,
            designation,
            label,
            epoch_jd: i32::from_le_bytes(r[4..8].try_into().unwrap()) as f64 + 2_400_000.5,
            a: f64::from_le_bytes(r[8..16].try_into().unwrap()),
            m_deg: ang(16),
            peri_deg: ang(20),
            node_deg: ang(24),
            i_deg: ang(28),
            e: u32_at(r, 32) as f64 / 1e7,
            h_mag: (h != i16::MIN).then_some(h as f64 / 100.0),
            orbit_type: ORBIT_TYPES.get(r[38] as usize).copied().unwrap_or("Other").to_string(),
            neo: r[39] & 1 != 0,
            pha: r[39] & 2 != 0,
        })
    }

    pub fn lookup(&self, key: u32) -> Option<MpcorbObject> {
        self.index_of(key).and_then(|i| self.object(i))
    }

    /// Number ("433", "#433", "(433)"), designation ("2024 AB12") or part of a name.
    /// Exact matches come first; name matches are ordered by catalogue number.
    pub fn search(&self, query: &str, limit: usize) -> Vec<MpcorbObject> {
        let q = query.trim();
        let mut out = Vec::new();
        let bare = q.trim_start_matches('#').trim_start_matches('(').trim_end_matches(')');
        if let Ok(n) = bare.parse::<u32>() {
            out.extend(self.lookup(n));
        }
        if let Some(code) = provisional_code(&q.to_ascii_uppercase()) {
            out.extend(self.lookup(PROV_KEY_BASE + code));
        }
        let ql = q.to_lowercase();
        if ql.len() >= 2 {
            let names = self.names.get_or_init(|| {
                (0..self.count)
                    .filter_map(|i| Some((i as u32, self.string(u32_at(self.rec(i), 40))?.to_lowercase().into())))
                    .collect()
            });
            for (idx, name) in names {
                if out.len() >= limit {
                    break;
                }
                let idx = *idx as usize;
                if name.contains(&ql) && !out.iter().any(|o| o.key == self.key_at(idx)) {
                    out.extend(self.object(idx));
                }
            }
        }
        out.truncate(limit);
        out
    }
}

/// Code for a provisional designation "YYYY LLn" (matches `pack_mpcorb.py`).
pub fn provisional_code(desig: &str) -> Option<u32> {
    let b = desig.as_bytes();
    if b.len() < 7 || b[4] != b' ' {
        return None;
    }
    let year: u32 = desig.get(..4)?.parse().ok()?;
    let h = HALF_MONTH.iter().position(|&c| c == b[5])? as u32;
    let o = ORDER.iter().position(|&c| c == b[6])? as u32;
    let rest = &desig[7..];
    let cyc: u32 = if rest.is_empty() { 0 } else { rest.parse().ok()? };
    if !(1800..2200).contains(&year) || cyc >= 1000 {
        return None;
    }
    Some((((year - 1800) * 24 + h) * 25 + o) * 1000 + cyc)
}

static CATALOG: RwLock<Option<Arc<MpcorbCatalog>>> = RwLock::new(None);
static SEARCHED: Mutex<bool> = Mutex::new(false);

/// Where an installed or bundled `mpcorb.bin` may live, most specific first.
fn candidates() -> Vec<PathBuf> {
    let mut c = Vec::new();
    if let Some(d) = std::env::var_os("PARABOLA_DLC_DIR").filter(|v| !v.is_empty()) {
        c.push(PathBuf::from(d).join("mpcorb.bin"));
    }
    if let Some(p) = std::env::var_os("PARABOLA_MPCORB_PATH").filter(|v| !v.is_empty()) {
        c.push(PathBuf::from(p));
    }
    c.push(default_dlc_dir().join("mpcorb.bin"));
    if let Some(blob_dir) = crate::blob::mounted_blob_path().as_deref().and_then(|p| Path::new(p).parent()) {
        c.push(blob_dir.join("mpcorb.bin"));
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            c.push(dir.join("data/mpcorb.bin"));
            c.push(dir.join("../../core/LaminarOne/ephe/mpcorb.bin"));
            c.push(dir.join("../../../core/LaminarOne/ephe/mpcorb.bin"));
        }
    }
    // Source checkouts (debug builds and tests) use the freshly packed catalogue.
    c.push(PathBuf::from(concat!(env!("CARGO_MANIFEST_DIR"), "/ephe/mpcorb.bin")));
    c
}

/// Where downloaded catalogues are installed: `$PARABOLA_DLC_DIR`, else the platform's
/// local data directory + `PARABOLA/dlc`.
pub fn default_dlc_dir() -> PathBuf {
    if let Some(d) = std::env::var_os("PARABOLA_DLC_DIR").filter(|v| !v.is_empty()) {
        return PathBuf::from(d);
    }
    let home = std::env::var_os("HOME").or_else(|| std::env::var_os("USERPROFILE")).map(PathBuf::from);
    let base = if cfg!(target_os = "macos") {
        home.map(|h| h.join("Library/Application Support"))
    } else if cfg!(windows) {
        std::env::var_os("LOCALAPPDATA").map(PathBuf::from).or(home)
    } else {
        std::env::var_os("XDG_DATA_HOME")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
            .or_else(|| home.map(|h| h.join(".local/share")))
    };
    base.unwrap_or_else(std::env::temp_dir).join("PARABOLA").join("dlc")
}

/// The mounted catalogue, finding one on first use.
pub fn catalog() -> Option<Arc<MpcorbCatalog>> {
    if let Some(c) = CATALOG.read().unwrap_or_else(|e| e.into_inner()).as_ref() {
        return Some(c.clone());
    }
    let mut searched = SEARCHED.lock().unwrap_or_else(|e| e.into_inner());
    if !*searched {
        *searched = true;
        for p in candidates() {
            if p.is_file() && mount(&p).is_ok() {
                break;
            }
        }
    }
    CATALOG.read().unwrap_or_else(|e| e.into_inner()).clone()
}

/// Mounts `path` as the catalogue, replacing any other.
pub fn mount(path: &Path) -> Result<Arc<MpcorbCatalog>, String> {
    let cat = Arc::new(MpcorbCatalog::open(path)?);
    *CATALOG.write().unwrap_or_else(|e| e.into_inner()) = Some(cat.clone());
    *STATES.lock().unwrap_or_else(|e| e.into_inner()) = None;
    Ok(cat)
}

/// Releases the catalogue (before replacing its file on disk).
pub fn unmount() {
    *CATALOG.write().unwrap_or_else(|e| e.into_inner()) = None;
    *SEARCHED.lock().unwrap_or_else(|e| e.into_inner()) = true;
    *STATES.lock().unwrap_or_else(|e| e.into_inner()) = None;
}

// ── Orbit propagation ─────────────────────────────────────────────────────────

type State = [f64; 6];

/// Heliocentric ICRS (equatorial J2000) state from osculating ecliptic elements.
fn elements_to_state(o: &MpcorbObject) -> Result<State, String> {
    if !(0.0..1.0).contains(&o.e) || o.a <= 0.0 {
        return Err(format!("{} has no elliptical orbit in MPCORB", o.label));
    }
    let rad = std::f64::consts::PI / 180.0;
    let (e, a) = (o.e, o.a);
    let n = (GM_SUN / (a * a * a)).sqrt();
    let m = (o.m_deg * rad).rem_euclid(2.0 * std::f64::consts::PI);
    let mut ea = if e < 0.8 { m } else { std::f64::consts::PI };
    for _ in 0..50 {
        let d = (ea - e * ea.sin() - m) / (1.0 - e * ea.cos());
        ea -= d;
        if d.abs() < 1e-15 {
            break;
        }
    }
    let (se, ce) = ea.sin_cos();
    let q = (1.0 - e * e).sqrt();
    let rdot = n / (1.0 - e * ce);
    let (px, py) = (a * (ce - e), a * q * se);
    let (vx, vy) = (-a * se * rdot, a * q * ce * rdot);
    let (sw, cw) = (o.peri_deg * rad).sin_cos();
    let (sn, cn) = (o.node_deg * rad).sin_cos();
    let (si, ci) = (o.i_deg * rad).sin_cos();
    // Perifocal → ecliptic J2000 → equatorial J2000.
    let rot = |x: f64, y: f64| {
        let xe = (cw * cn - sw * sn * ci) * x + (-sw * cn - cw * sn * ci) * y;
        let ye = (cw * sn + sw * cn * ci) * x + (-sw * sn + cw * cn * ci) * y;
        let ze = (sw * si) * x + (cw * si) * y;
        let (se, ce) = EPS_J2000.sin_cos();
        [xe, ye * ce - ze * se, ye * se + ze * ce]
    };
    let p = rot(px, py);
    let v = rot(vx, vy);
    Ok([p[0], p[1], p[2], v[0], v[1], v[2]])
}

fn planet_helio(blob: &crate::blob::EpheBlob, ipl: u32, t: f64, sun: [f64; 3]) -> Result<[f64; 3], String> {
    crate::spk::eval_planet_in_blob(blob, ipl as i32, t)
        .map(|(p, _)| [p[0] - sun[0], p[1] - sun[1], p[2] - sun[2]])
        .ok_or_else(|| format!("JD {t:.1} is outside the loaded planetary ephemeris"))
}

/// Sun and perturber heliocentric positions at one time. They do not depend on the
/// asteroid, and Dormand-Prince asks for the same time twice per step (stages 5 and 7).
type Perturbers = Option<(f64, [[f64; 3]; 9])>;

fn perturbers_at<'a>(
    blob: &crate::blob::EpheBlob,
    t: f64,
    cache: &'a mut Perturbers,
) -> Result<&'a [[f64; 3]; 9], String> {
    if cache.as_ref().map(|c| c.0) != Some(t) {
        let sun = crate::spk::eval_planet_in_blob(blob, SE_SUN as i32, t)
            .map(|(p, _)| p)
            .ok_or_else(|| format!("JD {t:.1} is outside the loaded planetary ephemeris"))?;
        let mut pos = [[0.0; 3]; 9];
        for (slot, (ipl, _)) in pos.iter_mut().zip(PERTURBERS) {
            *slot = planet_helio(blob, ipl, t, sun)?;
        }
        *cache = Some((t, pos));
    }
    Ok(&cache.as_ref().expect("just filled").1)
}

fn deriv(blob: &crate::blob::EpheBlob, t: f64, y: &State, cache: &mut Perturbers) -> Result<State, String> {
    let pos = perturbers_at(blob, t, cache)?;
    let r = [y[0], y[1], y[2]];
    let r3 = (r[0] * r[0] + r[1] * r[1] + r[2] * r[2]).powf(1.5);
    let mut acc = [-GM_SUN * r[0] / r3, -GM_SUN * r[1] / r3, -GM_SUN * r[2] / r3];
    for ((_, ratio), &p) in PERTURBERS.iter().zip(pos) {
        let gm = GM_SUN / ratio;
        let d = [p[0] - r[0], p[1] - r[1], p[2] - r[2]];
        let d3 = (d[0] * d[0] + d[1] * d[1] + d[2] * d[2]).powf(1.5);
        let p3 = (p[0] * p[0] + p[1] * p[1] + p[2] * p[2]).powf(1.5);
        for k in 0..3 {
            // Direct pull minus the planet's pull on the Sun (heliocentric frame).
            acc[k] += gm * (d[k] / d3 - p[k] / p3);
        }
    }
    Ok([y[3], y[4], y[5], acc[0], acc[1], acc[2]])
}

/// Dormand–Prince 5(4) with adaptive steps, from (t0, y0) to t1.
fn integrate(blob: &crate::blob::EpheBlob, t0: f64, y0: State, t1: f64) -> Result<State, String> {
    const C: [f64; 6] = [1.0 / 5.0, 3.0 / 10.0, 4.0 / 5.0, 8.0 / 9.0, 1.0, 1.0];
    const A: [[f64; 6]; 6] = [
        [1.0 / 5.0, 0.0, 0.0, 0.0, 0.0, 0.0],
        [3.0 / 40.0, 9.0 / 40.0, 0.0, 0.0, 0.0, 0.0],
        [44.0 / 45.0, -56.0 / 15.0, 32.0 / 9.0, 0.0, 0.0, 0.0],
        [19372.0 / 6561.0, -25360.0 / 2187.0, 64448.0 / 6561.0, -212.0 / 729.0, 0.0, 0.0],
        [9017.0 / 3168.0, -355.0 / 33.0, 46732.0 / 5247.0, 49.0 / 176.0, -5103.0 / 18656.0, 0.0],
        [35.0 / 384.0, 0.0, 500.0 / 1113.0, 125.0 / 192.0, -2187.0 / 6784.0, 11.0 / 84.0],
    ];
    const E: [f64; 7] = [
        71.0 / 57600.0, 0.0, -71.0 / 16695.0, 71.0 / 1920.0, -17253.0 / 339200.0, 22.0 / 525.0, -1.0 / 40.0,
    ];
    const RTOL: f64 = 1e-11;
    const ATOL: f64 = 1e-13;
    let dir = if t1 >= t0 { 1.0 } else { -1.0 };
    let (mut t, mut y) = (t0, y0);
    let mut h = dir * 2.0_f64.min((t1 - t0).abs()).max(1e-6);
    let mut cache: Perturbers = None;
    let mut k1 = deriv(blob, t, &y, &mut cache)?;
    let mut steps = 0u32;
    while (t1 - t) * dir > 1e-9 {
        steps += 1;
        if steps > 2_000_000 {
            return Err("asteroid integration did not converge".into());
        }
        if (t + h - t1) * dir > 0.0 {
            h = t1 - t;
        }
        let mut k = [k1, [0.0; 6], [0.0; 6], [0.0; 6], [0.0; 6], [0.0; 6], [0.0; 6]];
        for s in 0..6 {
            let mut ys = y;
            for j in 0..=s {
                for (i, v) in ys.iter_mut().enumerate() {
                    *v += h * A[s][j] * k[j][i];
                }
            }
            if s == 5 {
                // Stage 7 is evaluated at the 5th-order solution (FSAL).
                k[6] = deriv(blob, t + h, &ys, &mut cache)?;
                let mut err = 0.0f64;
                for i in 0..6 {
                    let ei = h * (0..7).map(|j| E[j] * k[j][i]).sum::<f64>();
                    let sc = ATOL + RTOL * y[i].abs().max(ys[i].abs());
                    err = err.max((ei / sc).abs());
                }
                if err <= 1.0 {
                    t += h;
                    y = ys;
                    k1 = k[6];
                }
                let factor = if err == 0.0 { 5.0 } else { (0.9 * err.powf(-0.2)).clamp(0.2, 5.0) };
                h *= factor;
                break;
            }
            k[s + 1] = deriv(blob, t + C[s] * h, &ys, &mut cache)?;
        }
    }
    Ok(y)
}

/// The last few integrated states per object, so the nearby times a chart asks for
/// (light-time, speed, several dates) start from the closest one instead of the epoch.
static STATES: Mutex<Option<HashMap<u32, Vec<(f64, State)>>>> = Mutex::new(None);
const STATES_PER_KEY: usize = 4;

/// Heliocentric ICRS position (AU) and velocity (AU/day) of catalogue object `key` at TDB.
pub fn helio_icrs(key: u32, jd_tdb: f64) -> Result<([f64; 3], [f64; 3]), String> {
    let cat = catalog().ok_or("The MPCORB asteroid catalogue is not installed")?;
    let obj = cat.lookup(key).ok_or_else(|| format!("Minor planet {key} is not in MPCORB"))?;
    if (jd_tdb - obj.epoch_jd).abs() > MAX_SPAN_DAYS {
        return Err(format!("{} is only integrated within 3000 years of its orbit epoch", obj.label));
    }
    crate::blob::ensure_auto_mounted(None);
    let blob = crate::blob::mounted_blob().ok_or("Ephemeris blob not mounted")?;
    let (t0, y0) = {
        let g = STATES.lock().unwrap_or_else(|e| e.into_inner());
        let nearest = g.as_ref().and_then(|m| m.get(&key)).and_then(|v| {
            v.iter().copied().min_by(|a, b| (jd_tdb - a.0).abs().total_cmp(&(jd_tdb - b.0).abs()))
        });
        match nearest {
            Some((tc, yc)) if (jd_tdb - tc).abs() < (jd_tdb - obj.epoch_jd).abs() => (tc, yc),
            _ => (obj.epoch_jd, elements_to_state(&obj)?),
        }
    };
    let y = integrate(blob, t0, y0, jd_tdb)?;
    let mut g = STATES.lock().unwrap_or_else(|e| e.into_inner());
    let m = g.get_or_insert_with(HashMap::new);
    if m.len() > 50_000 {
        m.clear();
    }
    let v = m.entry(key).or_default();
    if v.len() >= STATES_PER_KEY {
        v.remove(0);
    }
    v.push((jd_tdb, y));
    Ok(([y[0], y[1], y[2]], [y[3], y[4], y[5]]))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn provisional_codes_match_the_packer() {
        assert_eq!(provisional_code("1800 AA"), Some(0));
        assert_eq!(provisional_code("2024 AB12"), Some((((224 * 24) * 25) + 1) * 1000 + 12));
        assert_eq!(provisional_code("2040 P-L"), None);
        assert_eq!(provisional_code("2024 IA1"), None, "no I half-month");
    }

    #[test]
    fn crafted_header_is_refused_not_wrapped() {
        let mut b = vec![0u8; HEADER + 16];
        b[..16].copy_from_slice(MAGIC);
        b[16..20].copy_from_slice(&1u32.to_le_bytes());
        b[24..28].copy_from_slice(&(REC as u32).to_le_bytes());
        // 0x0555_5556 * 48 wraps a 32-bit usize to 16, so the old check passed on such targets.
        b[20..24].copy_from_slice(&0x0555_5556u32.to_le_bytes());
        b[40..48].copy_from_slice(&(HEADER as u64).to_le_bytes());
        b[48..56].copy_from_slice(&16u64.to_le_bytes());
        let p = std::env::temp_dir().join(format!("parabola_bad_mpcorb_{}.bin", std::process::id()));
        std::fs::write(&p, &b).unwrap();
        let r = MpcorbCatalog::open(&p);
        let _ = std::fs::remove_file(&p);
        assert!(r.is_err());
    }

    #[test]
    fn out_of_range_object_is_none() {
        let Some(cat) = catalog() else { return };
        assert!(cat.object(cat.len()).is_none());
        assert!(cat.object(usize::MAX).is_none());
        assert!(cat.object(0).is_some());
    }

    /// The lazy name index must give the same hits, in the same order, as scanning every record.
    #[test]
    fn indexed_search_matches_a_full_scan() {
        let Some(cat) = catalog() else { return };
        let naive = |q: &str, limit: usize| -> Vec<u32> {
            let ql = q.trim().to_lowercase();
            let mut out = Vec::new();
            for idx in 0..cat.len() {
                if out.len() >= limit {
                    break;
                }
                let off = u32_at(cat.rec(idx), 40);
                if off != u32::MAX && cat.string(off).is_some_and(|n| n.to_lowercase().contains(&ql)) {
                    out.push(cat.key_at(idx));
                }
            }
            out
        };
        for q in ["ceres", "VES", "ta", "eri", "nessus", "zzzzqq", "a b", "ö", "pal", "Hygiea"] {
            // Names only: a query that is also a number or designation prepends exact matches.
            let got: Vec<u32> = cat.search(q, 40).iter().map(|o| o.key).collect();
            assert_eq!(got, naive(q, 40), "query {q:?}");
        }
    }

    /// Cached perturbers and several cached states per object must reproduce a cold integration.
    #[test]
    fn cached_integration_matches_cold_run() {
        if catalog().is_none() {
            return;
        }
        crate::blob::ensure_auto_mounted(None);
        let Some(blob) = crate::blob::mounted_blob() else { return };
        let key = 1234u32;
        let obj = catalog().unwrap().lookup(key).unwrap();
        let t = obj.epoch_jd + 4000.0;
        let y0 = elements_to_state(&obj).unwrap();
        // Perturber cache: a reused cache gives the same acceleration as a fresh one.
        let mut shared: Perturbers = None;
        let a = deriv(blob, t, &y0, &mut shared).unwrap();
        let b = deriv(blob, t, &y0, &mut shared).unwrap();
        let c = deriv(blob, t, &y0, &mut None).unwrap();
        assert_eq!(a, b);
        assert_eq!(a, c);
        // State cache: warm several nearby times, then ask again.
        *STATES.lock().unwrap_or_else(|e| e.into_inner()) = None;
        let cold = helio_icrs(key, t).unwrap();
        *STATES.lock().unwrap_or_else(|e| e.into_inner()) = None;
        for dt in [-900.0, 1500.0, 3000.0, 3800.0] {
            helio_icrs(key, obj.epoch_jd + 4000.0 + dt).unwrap();
        }
        let warm = helio_icrs(key, t).unwrap();
        // Restarting from another cached state differs only by the integrator's own tolerance
        // (RTOL 1e-11, so a few 1e-12 AU), the same spread the single-state cache always had.
        for i in 0..3 {
            assert!((cold.0[i] - warm.0[i]).abs() < 1e-10, "pos[{i}] {} vs {}", cold.0[i], warm.0[i]);
        }
    }

    #[test]
    fn kepler_state_is_on_the_ellipse() {
        let o = MpcorbObject {
            key: 1, body_id: 10001, number: Some(1), name: None, designation: String::new(),
            label: "t".into(), epoch_jd: 2461200.5, a: 2.7655526, e: 0.0796923, i_deg: 10.58803,
            node_deg: 80.24863, peri_deg: 73.2942, m_deg: 274.41935, h_mag: None,
            orbit_type: "MBA".into(), neo: false, pha: false,
        };
        let s = elements_to_state(&o).unwrap();
        let r = (s[0] * s[0] + s[1] * s[1] + s[2] * s[2]).sqrt();
        let v2 = s[3] * s[3] + s[4] * s[4] + s[5] * s[5];
        // vis-viva: v² = GM (2/r − 1/a)
        assert!((v2 - GM_SUN * (2.0 / r - 1.0 / o.a)).abs() < 1e-15);
        assert!(r > o.a * (1.0 - o.e) - 1e-9 && r < o.a * (1.0 + o.e) + 1e-9);
    }
}

#[cfg(test)]
mod jpl_agreement {
    use super::*;

    fn sep_arcsec(a: [f64; 3], b: [f64; 3]) -> f64 {
        let dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
        let cr = [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
        let c = (cr[0] * cr[0] + cr[1] * cr[1] + cr[2] * cr[2]).sqrt();
        c.atan2(dot).to_degrees() * 3600.0
    }

    /// Geocentric direction from the integrated MPCORB orbit vs JPL's fit in ast300.
    /// Run with `--ignored --nocapture` when mpcorb.bin is packed (it is not in git).
    #[test]
    #[ignore]
    fn mpcorb_integration_agrees_with_jpl() {
        if catalog().is_none() {
            eprintln!("mpcorb.bin not installed; skipping");
            return;
        }
        crate::blob::ensure_auto_mounted(None);
        let blob = crate::blob::mounted_blob().expect("blob");
        let mut worst = 0.0f64;
        for mpc in [1u32, 10, 433, 324, 16, 87] {
            for year in [1900.0, 1950.0, 1990.0, 2000.0, 2026.0, 2050.0, 2100.0] {
                let jd = 2451545.0 + (year - 2000.0) * 365.25;
                let started = std::time::Instant::now();
                *STATES.lock().unwrap_or_else(|e| e.into_inner()) = None;
                let (p, _) = helio_icrs(mpc, jd).unwrap();
                let ms = started.elapsed().as_secs_f64() * 1e3;
                let (j, _) = crate::spk::eval_ast300_helio_icrs(mpc, jd).unwrap();
                let sun = crate::spk::eval_planet_in_blob(blob, SE_SUN as i32, jd).unwrap().0;
                let earth = planet_helio(blob, SE_EARTH, jd, sun).unwrap();
                let g = |x: [f64; 3]| [x[0] - earth[0], x[1] - earth[1], x[2] - earth[2]];
                let s = sep_arcsec(g(p), g(j));
                eprintln!("MPC {mpc:>4} {year:.0}: {s:8.2}\"  ({ms:.1} ms)");
                if (1950.0..=2100.0).contains(&year) {
                    worst = worst.max(s);
                }
            }
        }
        eprintln!("worst 1950-2100: {worst:.2}\"");
        assert!(worst < 60.0, "integrated MPCORB orbits drift from JPL by {worst}\"");
    }
}

#[cfg(test)]
mod through_swe_calc {
    /// Eris and Sedna are not in the 300-asteroid table; they must come out of MPCORB.
    #[test]
    #[ignore]
    fn distant_objects_compute_and_name() {
        if super::catalog().is_none() {
            return;
        }
        use crate::bindings::*;
        for (num, name) in [(136199u32, "Eris"), (90377, "Sedna"), (7066, "Nessus")] {
            let ipl = (SE_AST_OFFSET + num) as i32;
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as std::os::raw::c_char; 256];
            let rc = unsafe {
                crate::astrometry::swe_calc_ut(2448000.5, ipl, (SEFLG_SWIEPH | SEFLG_SPEED) as i32, xx.as_mut_ptr(), serr.as_mut_ptr())
            };
            let err = unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }.to_string_lossy().into_owned();
            assert!(rc >= 0, "{name}: {err}");
            let mut nb = [0 as std::os::raw::c_char; 64];
            unsafe { crate::astrometry::swe_get_planet_name(ipl, nb.as_mut_ptr()) };
            let got = unsafe { std::ffi::CStr::from_ptr(nb.as_ptr()) }.to_string_lossy().into_owned();
            eprintln!("{got}: lon {:.4} lat {:.4} dist {:.2} AU speed {:.5}°/d", xx[0], xx[1], xx[2], xx[3]);
            assert_eq!(got, name);
            assert!(xx[2] > 10.0, "distant object");
        }
    }
}
