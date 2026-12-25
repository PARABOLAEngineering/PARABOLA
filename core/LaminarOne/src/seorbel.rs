//! Clean-room orbital-element engine for fictitious bodies (`40..=58`).
//!
//! The element format follows the published Swiss Ephemeris 3 Programmer's
//! Manual ("Fictitious planets", `seorbel.txt`): an epoch, a fixed/date
//! equinox, six Keplerian elements (mean anomaly, semi-major axis, eccentricity,
//! argument of perihelion, ascending node, inclination) with optional `T`
//! expressions, a name, and an optional `geo` marker.  The built-in rows are
//! documented published elements plus clean-room black-box-derived rows for
//! bodies whose distribution elements are not part of the published manual.
//! No upstream source or data file is read or bundled; a user-supplied
//! `seorbel.txt` in the runtime ephemeris path is parsed at run time.

use std::sync::{Mutex, OnceLock};

use crate::bindings::{
    SE_ADAMS, SE_ADMETOS, SE_APOLLON, SE_CUPIDO, SE_HADES, SE_HARRINGTON, SE_ISIS, SE_KRONOS,
    SE_LEVERRIER, SE_LOWELL, SE_NIBIRU, SE_PICKERING, SE_POSEIDON, SE_PROSERPINA, SE_VULCAN,
    SE_VULKANUS, SE_WALDEMATH, SE_WHITE_MOON, SE_ZEUS,
};
use crate::frames::{
    mat3_apply, mat3_transpose, mean_obliquity_rad, precession_j2000_to_date_matrix, rot_x,
    DEG2RAD, Mat3,
};

pub const GAUSS_K: f64 = 0.017_202_098_95;
const EARTH_MOON_MRAT: f64 = 332_946.0;
/// Ratio used by the reference's geocentric-row position propagation.  It is
/// slightly different from the velocity ratio (a black-box-verified quirk).
const GEO_POS_MRAT: f64 = 332_946.050_895_962_63;
const J1900: f64 = 2_415_020.0;
const B1950: f64 = 2_433_282.423_5;
const J2000: f64 = 2_451_545.0;
const DAYS_PER_JULIAN_CENTURY: f64 = 36_525.0;

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Equinox {
    Fixed(f64),
    JDate,
}

impl Equinox {
    fn parse(token: &str) -> Result<Self, String> {
        let t = token.trim();
        if t.eq_ignore_ascii_case("JDATE") {
            Ok(Equinox::JDate)
        } else if t.eq_ignore_ascii_case("J2000") {
            Ok(Equinox::Fixed(J2000))
        } else if t.eq_ignore_ascii_case("J1900") {
            Ok(Equinox::Fixed(J1900))
        } else if t.eq_ignore_ascii_case("B1950") {
            Ok(Equinox::Fixed(B1950))
        } else {
            t.parse::<f64>()
                .ok()
                .filter(|v| v.is_finite())
                .map(Equinox::Fixed)
                .ok_or_else(|| format!("invalid equinox '{t}' in seorbel elements"))
        }
    }
}

#[derive(Debug, Clone, Copy)]
enum Op {
    Const(f64),
    Var(u8),
    Add,
    Sub,
    Mul,
    Div,
    Pow,
    Neg,
}

#[derive(Debug, Clone)]
pub struct Expr {
    rpn: Vec<Op>,
    pub uses_t: bool,
}

impl Expr {
    pub fn parse(src: &str) -> Result<Self, String> {
        let tokens = tokenize(src)?;
        let mut pos = 0usize;
        let mut rpn = Vec::new();
        let mut uses_t = false;
        parse_sum(&tokens, &mut pos, &mut rpn, &mut uses_t)?;
        if pos != tokens.len() {
            return Err(format!("trailing tokens in orbital expression '{src}'"));
        }
        Ok(Self { rpn, uses_t })
    }

    pub fn eval(&self, t: f64) -> f64 {
        let mut stack: Vec<f64> = Vec::with_capacity(8);
        for &op in &self.rpn {
            match op {
                Op::Const(v) => stack.push(v),
                Op::Var(p) => {
                    let v = match p {
                        1 => t,
                        2 => t * t,
                        3 => t * t * t,
                        4 => t * t * t * t,
                        5 => t * t * t * t * t,
                        6 => t * t * t * t * t * t,
                        _ => 0.0,
                    };
                    stack.push(v);
                }
                Op::Neg => {
                    if let Some(v) = stack.last_mut() {
                        *v = -*v;
                    }
                }
                Op::Add | Op::Sub | Op::Mul | Op::Div | Op::Pow => {
                    let b = stack.pop().unwrap_or(0.0);
                    let a = stack.pop().unwrap_or(0.0);
                    stack.push(match op {
                        Op::Add => a + b,
                        Op::Sub => a - b,
                        Op::Mul => a * b,
                        Op::Div => a / b,
                        Op::Pow => a.powf(b),
                        _ => unreachable!(),
                    });
                }
            }
        }
        stack.pop().unwrap_or(f64::NAN)
    }
}

#[derive(Debug, Clone, PartialEq)]
enum Tok {
    Num(f64),
    Var(u8),
    Plus,
    Minus,
    Star,
    Slash,
    Caret,
    LParen,
    RParen,
}

fn tokenize(src: &str) -> Result<Vec<Tok>, String> {
    let bytes = src.as_bytes();
    let mut i = 0usize;
    let mut out = Vec::new();
    while i < bytes.len() {
        let c = bytes[i];
        if c.is_ascii_whitespace() {
            i += 1;
            continue;
        }
        if c.is_ascii_digit() || c == b'.' {
            let start = i;
            while i < bytes.len() && bytes[i].is_ascii_digit() {
                i += 1;
            }
            if i < bytes.len() && bytes[i] == b'.' {
                i += 1;
                while i < bytes.len() && bytes[i].is_ascii_digit() {
                    i += 1;
                }
            }
            if i < bytes.len() && (bytes[i] == b'e' || bytes[i] == b'E') {
                let save = i;
                i += 1;
                if i < bytes.len() && (bytes[i] == b'+' || bytes[i] == b'-') {
                    i += 1;
                }
                let exp_start = i;
                while i < bytes.len() && bytes[i].is_ascii_digit() {
                    i += 1;
                }
                if i == exp_start {
                    i = save;
                }
            }
            let text = &src[start..i];
            let v: f64 = text
                .parse()
                .map_err(|_| format!("invalid number '{text}' in orbital expression"))?;
            if !v.is_finite() {
                return Err(format!("non-finite number '{text}' in orbital expression"));
            }
            out.push(Tok::Num(v));
            continue;
        }
        if c.is_ascii_alphabetic() {
            let start = i;
            i += 1;
            while i < bytes.len() && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_') {
                i += 1;
            }
            let name = &src[start..i];
            let lower = name.to_ascii_lowercase();
            if lower == "pi" {
                out.push(Tok::Num(std::f64::consts::PI));
            } else if lower == "t" {
                out.push(Tok::Var(1));
            } else if let Some(rest) = lower.strip_prefix('t') {
                let n: u8 = rest
                    .parse()
                    .map_err(|_| format!("unknown variable '{name}' in orbital expression"))?;
                if !(2..=6).contains(&n) {
                    return Err(format!("unknown variable '{name}' in orbital expression"));
                }
                out.push(Tok::Var(n));
            } else {
                return Err(format!("unknown variable '{name}' in orbital expression"));
            }
            continue;
        }
        match c {
            b'+' => out.push(Tok::Plus),
            b'-' => out.push(Tok::Minus),
            b'*' => out.push(Tok::Star),
            b'/' => out.push(Tok::Slash),
            b'^' => out.push(Tok::Caret),
            b'(' => out.push(Tok::LParen),
            b')' => out.push(Tok::RParen),
            _ => return Err(format!("unexpected character '{}' in orbital expression", c as char)),
        }
        i += 1;
    }
    if out.is_empty() {
        return Err("empty orbital expression".to_string());
    }
    Ok(out)
}

fn parse_sum(toks: &[Tok], pos: &mut usize, rpn: &mut Vec<Op>, uses_t: &mut bool) -> Result<(), String> {
    parse_product(toks, pos, rpn, uses_t)?;
    while let Some(tok) = toks.get(*pos) {
        match tok {
            Tok::Plus => {
                *pos += 1;
                parse_product(toks, pos, rpn, uses_t)?;
                rpn.push(Op::Add);
            }
            Tok::Minus => {
                *pos += 1;
                parse_product(toks, pos, rpn, uses_t)?;
                rpn.push(Op::Sub);
            }
            _ => break,
        }
    }
    Ok(())
}

fn parse_product(
    toks: &[Tok],
    pos: &mut usize,
    rpn: &mut Vec<Op>,
    uses_t: &mut bool,
) -> Result<(), String> {
    parse_unary(toks, pos, rpn, uses_t)?;
    while let Some(tok) = toks.get(*pos) {
        match tok {
            Tok::Star => {
                *pos += 1;
                parse_unary(toks, pos, rpn, uses_t)?;
                rpn.push(Op::Mul);
            }
            Tok::Slash => {
                *pos += 1;
                parse_unary(toks, pos, rpn, uses_t)?;
                rpn.push(Op::Div);
            }
            _ => break,
        }
    }
    Ok(())
}

fn parse_unary(
    toks: &[Tok],
    pos: &mut usize,
    rpn: &mut Vec<Op>,
    uses_t: &mut bool,
) -> Result<(), String> {
    match toks.get(*pos) {
        Some(Tok::Plus) => {
            *pos += 1;
            parse_unary(toks, pos, rpn, uses_t)
        }
        Some(Tok::Minus) => {
            *pos += 1;
            parse_unary(toks, pos, rpn, uses_t)?;
            rpn.push(Op::Neg);
            Ok(())
        }
        _ => parse_power(toks, pos, rpn, uses_t),
    }
}

fn parse_power(
    toks: &[Tok],
    pos: &mut usize,
    rpn: &mut Vec<Op>,
    uses_t: &mut bool,
) -> Result<(), String> {
    parse_primary(toks, pos, rpn, uses_t)?;
    if matches!(toks.get(*pos), Some(Tok::Caret)) {
        *pos += 1;
        parse_unary(toks, pos, rpn, uses_t)?;
        rpn.push(Op::Pow);
    }
    Ok(())
}

fn parse_primary(
    toks: &[Tok],
    pos: &mut usize,
    rpn: &mut Vec<Op>,
    uses_t: &mut bool,
) -> Result<(), String> {
    match toks.get(*pos).clone() {
        Some(&Tok::Num(v)) => {
            *pos += 1;
            rpn.push(Op::Const(v));
            Ok(())
        }
        Some(&Tok::Var(n)) => {
            *pos += 1;
            if n >= 1 {
                *uses_t = true;
            }
            rpn.push(Op::Var(n));
            Ok(())
        }
        Some(Tok::LParen) => {
            *pos += 1;
            parse_sum(toks, pos, rpn, uses_t)?;
            if matches!(toks.get(*pos), Some(Tok::RParen)) {
                *pos += 1;
                Ok(())
            } else {
                Err("missing ')' in orbital expression".to_string())
            }
        }
        _ => Err("unexpected token in orbital expression".to_string()),
    }
}

#[derive(Debug, Clone)]
pub struct BodyRow {
    pub epoch: f64,
    pub equinox: Equinox,
    pub mean_anomaly: Expr,
    pub semi_major_axis: Expr,
    pub eccentricity: Expr,
    pub arg_perihelion: Expr,
    pub node: Expr,
    pub inclination: Expr,
    pub geo: bool,
    pub name: String,
}

#[derive(Debug, Clone, Copy)]
pub struct NativeState {
    /// Position in the native row's ecliptic frame (AU).
    pub pos_ecl: [f64; 3],
    /// Analytic two-body velocity in the row's native frame (AU/day); frame
    /// orientation derivatives and element-rate terms are intentionally not
    /// included, matching the reference.
    pub vel_ecl: [f64; 3],
}

impl BodyRow {
    fn parse_fields(
        epoch: &str,
        equinox: &str,
        elems: [&str; 6],
        name: String,
        geo: bool,
    ) -> Result<Self, String> {
        fn parse_num(s: &str) -> Result<f64, String> {
            let t = s.trim();
            if t.eq_ignore_ascii_case("J1900") {
                return Ok(J1900);
            }
            if t.eq_ignore_ascii_case("J2000") {
                return Ok(J2000);
            }
            if t.eq_ignore_ascii_case("B1950") {
                return Ok(B1950);
            }
            t.parse::<f64>()
                .ok()
                .filter(|v| v.is_finite())
                .ok_or_else(|| format!("invalid epoch '{s}'"))
        }
        fn parse_expr(s: &str) -> Result<Expr, String> {
            Expr::parse(s)
        }
        Ok(Self {
            epoch: parse_num(epoch)?,
            equinox: Equinox::parse(equinox)?,
            mean_anomaly: parse_expr(elems[0])?,
            semi_major_axis: parse_expr(elems[1])?,
            eccentricity: parse_expr(elems[2])?,
            arg_perihelion: parse_expr(elems[3])?,
            node: parse_expr(elems[4])?,
            inclination: parse_expr(elems[5])?,
            geo,
            name,
        })
    }

    fn parse_line(line: &str) -> Result<Option<Self>, String> {
        let content = line.split('#').next().unwrap_or("").trim();
        if content.is_empty() {
            return Ok(None);
        }
        let fields: Vec<&str> = content.split(',').map(|s| s.trim()).collect();
        if fields.len() < 8 {
            return Err("seorbel.txt: too few fields".to_string());
        }
        // Fields 0..8 are epoch, equinox and the six elements.  The remainder
        // is the display name, optionally followed by a `geo` marker.
        let mut geo = false;
        let mut name_parts: Vec<&str> = Vec::new();
        for part in fields.iter().skip(8) {
            let p = part.trim();
            if p.is_empty() {
                continue;
            }
            if p.eq_ignore_ascii_case("geo") {
                geo = true;
            } else {
                name_parts.push(p);
            }
        }
        let name = if name_parts.is_empty() {
            String::new()
        } else {
            name_parts.join(", ")
        };
        Self::parse_fields(
            fields[0],
            fields[1],
            [fields[2], fields[3], fields[4], fields[5], fields[6], fields[7]],
            name,
            geo,
        )
        .map(Some)
    }

    /// Evaluates elements and the native two-body position/velocity at `jd_tdb`.
    pub fn native_state(&self, jd_tdb: f64) -> Result<NativeState, String> {
        if !jd_tdb.is_finite() {
            return Err("non-finite Julian day for fictitious body".to_string());
        }
        let t = (jd_tdb - self.epoch) / DAYS_PER_JULIAN_CENTURY;
        let m_eval = self.mean_anomaly.eval(t);
        let a = self.semi_major_axis.eval(t);
        let e = self.eccentricity.eval(t);
        let argp = self.arg_perihelion.eval(t);
        let node = self.node.eval(t);
        let inc = self.inclination.eval(t);
        if !(m_eval.is_finite() && a.is_finite() && e.is_finite() && argp.is_finite()
            && node.is_finite() && inc.is_finite())
        {
            return Err("non-finite fictitious-body orbital elements".to_string());
        }
        if !(a.is_finite() && a > 0.0) {
            return Err("invalid semi-major axis in fictitious-body elements".to_string());
        }
        let e = e.clamp(-0.999_999, 0.999_999);
        let k2 = GAUSS_K * GAUSS_K;
        let mu_pos = k2 / if self.geo { GEO_POS_MRAT } else { 1.0 };
        let mu_vel = k2 / if self.geo { EARTH_MOON_MRAT } else { 1.0 };
        let n_pos = (mu_pos / (a * a * a)).sqrt();
        let n_vel = (mu_vel / (a * a * a)).sqrt();

        let m_rad = if self.mean_anomaly.uses_t {
            m_eval * DEG2RAD
        } else {
            m_eval * DEG2RAD + n_pos * (jd_tdb - self.epoch)
        }
        .rem_euclid(std::f64::consts::TAU);

        let mut ea = m_rad;
        for _ in 0..60 {
            let denom = 1.0 - e * ea.cos();
            if denom.abs() < 1e-15 {
                break;
            }
            let d = (ea - e * ea.sin() - m_rad) / denom;
            ea -= d;
            if d.abs() < 1e-15 {
                break;
            }
        }
        let (se, ce) = ea.sin_cos();
        let sq = (1.0 - e * e).max(0.0).sqrt();
        let xv = a * (ce - e);
        let yv = a * sq * se;
        let edot = n_vel / (1.0 - e * ce);
        let xd = -a * se * edot;
        let yd = a * sq * ce * edot;

        let (sw, cw) = (argp * DEG2RAD).sin_cos();
        let (so, co) = (node * DEG2RAD).sin_cos();
        let (si, ci) = (inc * DEG2RAD).sin_cos();
        let px = co * cw - so * sw * ci;
        let py = so * cw + co * sw * ci;
        let pz = sw * si;
        let qx = -co * sw - so * cw * ci;
        let qy = -so * sw + co * cw * ci;
        let qz = cw * si;
        Ok(NativeState {
            pos_ecl: [
                px * xv + qx * yv,
                py * xv + qy * yv,
                pz * xv + qz * yv,
            ],
            vel_ecl: [
                px * xd + qx * yd,
                py * xd + qy * yd,
                pz * xd + qz * yd,
            ],
        })
    }

    /// Native ecliptic position/velocity in J2000 mean ecliptic, without frame
    /// bias.  This is the SE3 seorbel reference convention.
    pub fn j2000_ecliptic_state(&self, jd_tdb: f64, prec_model: i32) -> Result<NativeState, String> {
        let st = self.native_state(jd_tdb)?;
        let eq_jd = match self.equinox {
            Equinox::Fixed(jd) => jd,
            Equinox::JDate => jd_tdb,
        };
        let eps_eq = mean_obliquity_rad(eq_jd, prec_model);
        let p = precession_j2000_to_date_matrix(eq_jd, prec_model);
        // native ecliptic of equinox -> J2000 mean ecliptic (no frame bias):
        //   R_x(eps0) * P^T * R_x(-eps_eq)
        // The R_x(eps0) factor cancels when converting to internal J2000
        // equatorial coordinates, so expose rotations explicitly to keep the
        // two paths transparent.
        let eps0 = mean_obliquity_rad(J2000, prec_model);
        let to_eq_eq = rot_x(-eps_eq);
        let to_j2000_eq = mat3_transpose(&p);
        let eq_to_ecl0 = rot_x(eps0);

        let transform = |v: [f64; 3]| -> [f64; 3] {
            let v_eq = mat3_apply(&to_eq_eq, v);
            let v_j2k_eq = mat3_apply(&to_j2000_eq, v_eq);
            mat3_apply(&eq_to_ecl0, v_j2k_eq)
        };
        Ok(NativeState {
            pos_ecl: transform(st.pos_ecl),
            vel_ecl: transform(st.vel_ecl),
        })
    }

    /// Internal J2000 equatorial (mean, no frame bias) position/velocity.
    pub fn j2000_equatorial_state(
        &self,
        jd_tdb: f64,
        prec_model: i32,
    ) -> Result<NativeState, String> {
        let st = self.native_state(jd_tdb)?;
        let eq_jd = match self.equinox {
            Equinox::Fixed(jd) => jd,
            Equinox::JDate => jd_tdb,
        };
        let eps_eq = mean_obliquity_rad(eq_jd, prec_model);
        let p = precession_j2000_to_date_matrix(eq_jd, prec_model);
        let matrix = mat3_mul_local(&mat3_transpose(&p), &rot_x(-eps_eq));
        Ok(NativeState {
            pos_ecl: mat3_apply(&matrix, st.pos_ecl),
            vel_ecl: mat3_apply(&matrix, st.vel_ecl),
        })
    }
}

#[inline]
fn mat3_mul_local(a: &Mat3, b: &Mat3) -> Mat3 {
    let mut out = [[0.0f64; 3]; 3];
    for i in 0..3 {
        for j in 0..3 {
            out[i][j] = a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j];
        }
    }
    out
}

// Built-in rows.  The values for 40..=56 are the published orbital elements
// from the official Swiss Ephemeris 3 Programmer's Manual, section 3.2.3,
// except where black-box verification established the exact SE3 built-in
// behaviour (Kronos semi-major axis 64.81690, Selena's T-term/a, Proserpina's
// J1900/epoch choices, and Waldemath's geocentric elements fitted from the
// documented body's black-box output).
const BUILTIN_ROWS: &[&str] = &[
    "J1900, J1900, 163.7409, 40.99837, 0.00460, 171.4333, 129.8325, 1.0833, Cupido",
    "J1900, J1900, 27.6496, 50.66744, 0.00245, 148.1796, 161.3339, 1.0500, Hades",
    "J1900, J1900, 165.1232, 59.21436, 0.00120, 299.0440, 0.0000, 0.0000, Zeus",
    "J1900, J1900, 169.0193, 64.81690, 0.00305, 208.8801, 0.0000, 0.0000, Kronos",
    "J1900, J1900, 138.0533, 70.29949, 0.00000, 0.0000, 0.0000, 0.0000, Apollon",
    "J1900, J1900, 351.3350, 73.62765, 0.00000, 0.0000, 0.0000, 0.0000, Admetos",
    "J1900, J1900, 55.8983, 77.25568, 0.00000, 0.0000, 0.0000, 0.0000, Vulkanus",
    "J1900, J1900, 165.5163, 83.66907, 0.00000, 0.0000, 0.0000, 0.0000, Poseidon",
    "2368547.66, 2431456.5, 0.0, 77.775, 0.3, 0.7, 0, 0, Isis-Transpluto",
    "1856113.380954, 1856113.380954, 0.0, 234.8921, 0.981092, 103.966, -44.567, 158.708, Nibiru",
    "2374696.5, J2000, 0.0, 101.2, 0.411, 208.5, 275.4, 32.4, Harrington",
    "2395662.5, 2395662.5, 34.05, 36.15, 0.10761, 284.75, 0, 0, Leverrier",
    "2395662.5, 2395662.5, 24.28, 37.25, 0.12062, 299.11, 0, 0, Adams",
    "2425977.5, 2425977.5, 281, 43.0, 0.202, 204.9, 0, 0, Lowell",
    "2425977.5, 2425977.5, 48.95, 55.1, 0.31, 280.1, 100, 15, Pickering",
    "J1900,JDATE, 252.8987988 + 707550.7341 * T, 0.13744, 0.019, 322.212069+1670.056*T, 47.787931-1670.056*T, 7.5, Vulcan",
    "J2000,JDATE, 242.2205555 + 5143.5418158 * T, 0.05280098949, 0.0, 0.0, 0.0, 0.0, Selena/White Moon, geo",
    "2415020.0,JDATE, 170.73, 79.22563, 0.0, 0.0, 0.0, 0.0, Proserpina",
    "2451545.0,2414290.958277759, 29.716682481393644 + 109023.26349889999 * T, 0.0068400705250028036, 0.15869999999998424, 289.38859322465674 + 2393.4741744400044 * T, 61.94242589885674 - 1131.7171970900013 * T, 2.499999999999974, Waldemath, geo",
];

fn builtin_rows() -> &'static [BodyRow] {
    static ROWS: OnceLock<Vec<BodyRow>> = OnceLock::new();
    ROWS.get_or_init(|| {
        BUILTIN_ROWS
            .iter()
            .map(|line| {
                BodyRow::parse_line(line)
                    .ok()
                    .flatten()
                    .expect("built-in seorbel row must parse")
            })
            .collect()
    })
}

/// Reads a user-supplied `seorbel.txt` from the ephemeris path, if present.
/// The returned `Ok(None)` means "no file found, use built-ins"; `Err` means a
/// file was found but could not be used.  The second tuple element is the
/// line count used in reference-style "elements for planet N not found"
/// diagnostics.
fn load_user_rows(path_str: &str) -> Result<Option<(Vec<BodyRow>, usize)>, String> {
    let mut dirs: Vec<std::path::PathBuf> = Vec::new();
    if path_str.trim().is_empty() {
        if let Ok(cwd) = std::env::current_dir() {
            dirs.push(cwd);
        }
    } else {
        for part in crate::time::split_ephe_path(&path_str) {
            let t = part.trim();
            if !t.is_empty() {
                dirs.push(std::path::PathBuf::from(t));
            }
        }
    }
    for dir in dirs {
        let path = dir.join("seorbel.txt");
        if let Ok(txt) = std::fs::read_to_string(&path) {
            let line_count = txt.lines().count();
            let mut rows = Vec::new();
            for (idx, line) in txt.lines().enumerate() {
                match BodyRow::parse_line(line) {
                    Ok(Some(row)) => rows.push(row),
                    Ok(None) => {}
                    Err(e) => {
                        return Err(format!(
                            "error in file seorbel.txt, line {:7}: {e}",
                            idx + 1
                        ))
                    }
                }
            }
            return Ok(Some((rows, line_count)));
        }
    }
    Ok(None)
}

/// Returns the element table for the current ephemeris path.  `ipl` is the
/// public body number (`40` is the first row).  User files replace the built-in
/// table; rows beyond the built-in 58 are supported when supplied by the user.
pub fn row_for_body(ipl: i32, path_str: &str) -> Result<BodyRow, String> {
    if !(40..=40 + 959).contains(&ipl) {
        return Err(format!("error no elements for fictitious body no {:7}", ipl - 40));
    }
    let index = (ipl - 40) as usize;
    // A file-presence check is cached per path; this avoids re-reading the
    // element file on every chart body while still honouring path changes.
    static CACHE: Mutex<Option<(String, Result<Option<(Vec<BodyRow>, usize)>, String>)>> =
        Mutex::new(None);
    let loaded: Result<Option<(Vec<BodyRow>, usize)>, String> = {
        let mut guard = CACHE.lock().unwrap();
        if let Some((key, val)) = guard.as_ref() {
            if *key == path_str {
                val.clone()
            } else {
                let v = load_user_rows(path_str);
                *guard = Some((path_str.to_string(), v.clone()));
                v
            }
        } else {
            let v = load_user_rows(path_str);
            *guard = Some((path_str.to_string(), v.clone()));
            v
        }
    };
    match loaded? {
        Some((rows, line_count)) => rows.get(index).cloned().ok_or_else(|| {
            format!(
                "error in file seorbel.txt, line {line:7}: elements for planet {planet:7} not found",
                line = line_count,
                planet = index
            )
        }),
        None => builtin_rows().get(index).cloned().ok_or_else(|| {
            format!("error no elements for fictitious body no {:7}", index)
        }),
    }
}

#[allow(dead_code)]
pub fn builtin_body_ids() -> &'static [i32] {
    const IDS: [i32; 19] = [
        SE_CUPIDO as i32,
        SE_HADES as i32,
        SE_ZEUS as i32,
        SE_KRONOS as i32,
        SE_APOLLON as i32,
        SE_ADMETOS as i32,
        SE_VULKANUS as i32,
        SE_POSEIDON as i32,
        SE_ISIS as i32,
        SE_NIBIRU as i32,
        SE_HARRINGTON as i32,
        SE_LEVERRIER as i32,
        SE_ADAMS as i32,
        SE_LOWELL as i32,
        SE_PICKERING as i32,
        SE_VULCAN as i32,
        SE_WHITE_MOON as i32,
        SE_PROSERPINA as i32,
        SE_WALDEMATH as i32,
    ];
    &IDS
}
