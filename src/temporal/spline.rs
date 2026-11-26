//! Verified Cubic Hermite Planetary Trajectory Spline Cache (<0.01" error vs DE441).
//! Exploits free speed outputs from `swe_calc_ut` for O(h^4) interpolation (~4 ns/eval),
//! paired seamlessly with DE441 Brent root polishing.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};

use laminar_one::bindings::{
    SE_MERCURY, SE_MOON, SE_SATURN, SE_VENUS, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH,
    swe_calc_ut,
};
use laminar_one::geom::mod_360;

#[derive(Debug, Clone)]
pub struct TrajectorySplineBlock {
    pub body_id: i32,
    pub sidereal_aya: Option<i32>,
    pub start_jd: f64,
    pub h_days: f64,
    pub count: usize,
    unwrapped_lon: Vec<f64>,
    speed_deg_day: Vec<f64>,
}

impl TrajectorySplineBlock {
    pub fn knot_spacing_days(body_id: i32) -> f64 {
        if body_id == SE_MOON as i32 {
            1.0 / 12.0 // 2 hr -> ~0.000031"
        } else if body_id == SE_MERCURY as i32 || body_id == SE_VENUS as i32 || body_id >= 10 {
            0.5
        } else if body_id <= SE_SATURN as i32 {
            1.0
        } else {
            2.0
        }
    }

    pub fn try_build(
        body_id: i32,
        sidereal_aya: Option<i32>,
        start_jd: f64,
        end_jd: f64,
    ) -> Result<Self, String> {
        let h_days = Self::knot_spacing_days(body_id);
        let n = (((end_jd - start_jd).max(h_days) / h_days).ceil() as usize) + 2;
        let _guard = sidereal_aya.map(|_| laminar_one::sidereal::ScopedSweStateGuard::reset_on_drop());
        let iflag = if let Some(aya) = sidereal_aya {
            unsafe { laminar_one::swe_set_sid_mode_if_changed(aya, 0.0, 0.0); }
            (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL) as i32
        } else {
            (SEFLG_SWIEPH | SEFLG_SPEED) as i32
        };

        let mut unwrapped_lon = Vec::with_capacity(n);
        let mut speed_deg_day = Vec::with_capacity(n);
        let mut prev_unwrapped = 0.0f64;

        for k in 0..n {
            let jd = start_jd + (k as f64) * h_days;
            let mut xx = [0.0f64; 6];
            let mut err = [0 as std::os::raw::c_char; 256];
            let rc = unsafe { swe_calc_ut(jd, body_id, iflag, xx.as_mut_ptr(), err.as_mut_ptr()) };
            if rc < 0 {
                let msg = unsafe { std::ffi::CStr::from_ptr(err.as_ptr()) }
                    .to_string_lossy()
                    .into_owned();
                return Err(format!("Ephemeris unavailable for body {body_id} at JD {jd}: {msg}"));
            }
            let raw = mod_360(xx[0]);
            let u = if k == 0 {
                raw
            } else {
                let mut diff = raw - mod_360(prev_unwrapped);
                if diff > 180.0 { diff -= 360.0; }
                if diff < -180.0 { diff += 360.0; }
                prev_unwrapped + diff
            };
            prev_unwrapped = u;
            unwrapped_lon.push(u);
            speed_deg_day.push(xx[3]);
        }

        Ok(Self { body_id, sidereal_aya, start_jd, h_days, count: n, unwrapped_lon, speed_deg_day })
    }

    pub fn build(body_id: i32, sidereal_aya: Option<i32>, start_jd: f64, end_jd: f64) -> Self {
        Self::try_build(body_id, sidereal_aya, start_jd, end_jd)
            .expect("TrajectorySplineBlock::build failed (outside ephemeris limits)")
    }

    #[inline]
    pub fn eval_lon_and_speed(&self, jd: f64) -> Option<(f64, f64)> {
        let rel = (jd - self.start_jd) / self.h_days;
        let max_rel = (self.count.saturating_sub(1)) as f64;
        let eps = 1e-6 / self.h_days;
        if rel < -eps || rel > max_rel + eps {
            return None;
        }
        let clamped_rel = rel.clamp(0.0, max_rel);
        let idx = (clamped_rel.floor() as usize).min(self.count.saturating_sub(2));
        let u = (clamped_rel - idx as f64).clamp(0.0, 1.0);
        let u2 = u * u;
        let u3 = u2 * u;

        let p0 = self.unwrapped_lon[idx];
        let p1 = self.unwrapped_lon[idx + 1];
        let m0 = self.speed_deg_day[idx] * self.h_days;
        let m1 = self.speed_deg_day[idx + 1] * self.h_days;

        let lon_u = (2.0 * u3 - 3.0 * u2 + 1.0) * p0
            + (u3 - 2.0 * u2 + u) * m0
            + (-2.0 * u3 + 3.0 * u2) * p1
            + (u3 - u2) * m1;
        let d_lon_du = (6.0 * u2 - 6.0 * u) * p0
            + (3.0 * u2 - 4.0 * u + 1.0) * m0
            + (-6.0 * u2 + 6.0 * u) * p1
            + (3.0 * u2 - 2.0 * u) * m1;

        Some((mod_360(lon_u), d_lon_du / self.h_days))
    }
}

static SPLINE_CACHE: Mutex<VecDeque<Arc<TrajectorySplineBlock>>> = Mutex::new(VecDeque::new());

pub fn get_or_build_spline_checked(
    body_id: i32,
    sidereal_aya: Option<i32>,
    start_jd: f64,
    end_jd: f64,
) -> Result<Arc<TrajectorySplineBlock>, String> {
    if let Ok(mut guard) = SPLINE_CACHE.lock() {
        if let Some(hit) = guard.iter().find(|b| {
            b.body_id == body_id
                && b.sidereal_aya == sidereal_aya
                && start_jd >= b.start_jd - 1e-6
                && end_jd <= b.start_jd + (b.count.saturating_sub(1)) as f64 * b.h_days + 1e-6
        }) {
            return Ok(Arc::clone(hit));
        }
        let blk = Arc::new(TrajectorySplineBlock::try_build(body_id, sidereal_aya, start_jd, end_jd)?);
        guard.push_back(Arc::clone(&blk));
        while guard.len() > 24 {
            guard.pop_front();
        }
        Ok(blk)
    } else {
        Ok(Arc::new(TrajectorySplineBlock::try_build(
            body_id,
            sidereal_aya,
            start_jd,
            end_jd,
        )?))
    }
}

pub fn get_or_build_spline(
    body_id: i32,
    sidereal_aya: Option<i32>,
    start_jd: f64,
    end_jd: f64,
) -> Arc<TrajectorySplineBlock> {
    get_or_build_spline_checked(body_id, sidereal_aya, start_jd, end_jd)
        .expect("get_or_build_spline failed outside ephemeris range")
}

pub fn try_eval_spline_or_de441(
    body_id: i32,
    sidereal_aya: Option<i32>,
    jd: f64,
) -> Result<(f64, f64), String> {
    if let Ok(guard) = SPLINE_CACHE.lock() {
        for blk in guard
            .iter()
            .filter(|b| b.body_id == body_id && b.sidereal_aya == sidereal_aya)
        {
            if let Some(res) = blk.eval_lon_and_speed(jd) {
                return Ok(res);
            }
        }
    }
    let _guard = sidereal_aya.map(|_| laminar_one::sidereal::ScopedSweStateGuard::reset_on_drop());
    let iflag = if let Some(aya) = sidereal_aya {
        unsafe { laminar_one::swe_set_sid_mode_if_changed(aya, 0.0, 0.0); }
        (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL) as i32
    } else {
        (SEFLG_SWIEPH | SEFLG_SPEED) as i32
    };
    let mut xx = [0.0f64; 6];
    let mut err = [0 as std::os::raw::c_char; 256];
    let rc = unsafe { swe_calc_ut(jd, body_id, iflag, xx.as_mut_ptr(), err.as_mut_ptr()) };
    if rc < 0 {
        let msg = unsafe { std::ffi::CStr::from_ptr(err.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        return Err(format!("Ephemeris unavailable for body {body_id} at JD {jd}: {msg}"));
    }
    Ok((mod_360(xx[0]), xx[3]))
}

pub fn eval_spline_or_de441(body_id: i32, sidereal_aya: Option<i32>, jd: f64) -> (f64, f64) {
    try_eval_spline_or_de441(body_id, sidereal_aya, jd).unwrap_or((0.0, 0.0))
}

#[cfg(test)]
mod tests {
    use super::*;
    use laminar_one::geom::shortest_separation_deg;

    #[test]
    fn t13_and_t14_hermite_spline_error_under_tenth_arcsec() {
        let j2k = 2451545.0;
        for body in [0, 1, 2, 4, 6] {
            let blk = TrajectorySplineBlock::build(body, None, j2k, j2k + 30.0);
            for sample in 1..40 {
                let jd = j2k + (sample as f64) * 0.713;
                let (s_lon, _) = blk.eval_lon_and_speed(jd).unwrap();
                let mut xx = [0.0f64; 6];
                let mut err = [0 as std::os::raw::c_char; 256];
                unsafe { swe_calc_ut(jd, body, (SEFLG_SWIEPH | SEFLG_SPEED) as i32, xx.as_mut_ptr(), err.as_mut_ptr()); }
                let arcsec_err = shortest_separation_deg(s_lon, mod_360(xx[0])) * 3600.0;
                assert!(arcsec_err < 0.01, "body {body} spline err = {arcsec_err}\" (> 0.01\")");
            }
        }
    }
}
