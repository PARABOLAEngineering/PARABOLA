//! Canonical Half-Open Disjoint Temporal Interval Algebra `[start_jd, end_jd)`.

use serde::{Deserialize, Serialize};

fn default_empty_vec<E>() -> Vec<E> {
    Vec::new()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimeInterval<E> {
    pub start_jd: f64,
    pub end_jd: f64,
    #[serde(default = "default_empty_vec", skip_serializing_if = "Vec::is_empty")]
    pub evidence: Vec<E>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IntervalSet<E> {
    pub intervals: Vec<TimeInterval<E>>,
}

impl<E: Clone> Default for IntervalSet<E> {
    fn default() -> Self {
        Self { intervals: Vec::new() }
    }
}

impl<E: Clone> IntervalSet<E> {
    pub fn empty() -> Self {
        Self { intervals: Vec::new() }
    }

    pub fn from_single(start_jd: f64, end_jd: f64, ev: Option<E>) -> Self {
        if !(start_jd.is_finite() && end_jd.is_finite()) || end_jd <= start_jd {
            return Self::empty();
        }
        Self {
            intervals: vec![TimeInterval {
                start_jd,
                end_jd,
                evidence: ev.into_iter().collect(),
            }],
        }
    }

    /// Normalizes arbitrary possibly-overlapping intervals into sorted disjoint form.
    pub fn normalize(mut raw: Vec<TimeInterval<E>>) -> Self {
        raw.retain(|i| i.start_jd.is_finite() && i.end_jd.is_finite() && i.end_jd > i.start_jd);
        raw.sort_by(|a, b| a.start_jd.partial_cmp(&b.start_jd).unwrap_or(std::cmp::Ordering::Equal));
        let mut out: Vec<TimeInterval<E>> = Vec::with_capacity(raw.len());
        for item in raw {
            if let Some(last) = out.last_mut() {
                if item.start_jd <= last.end_jd + 1e-12 {
                    if item.end_jd > last.end_jd {
                        last.end_jd = item.end_jd;
                    }
                    last.evidence.extend(item.evidence);
                    continue;
                }
            }
            out.push(item);
        }
        Self { intervals: out }
    }

    pub fn total_days(&self) -> f64 {
        self.intervals.iter().map(|i| i.end_jd - i.start_jd).sum()
    }

    /// O(log N) membership test.
    pub fn contains(&self, jd: f64) -> bool {
        let idx = self.intervals.partition_point(|i| i.start_jd <= jd);
        idx > 0 && jd < self.intervals[idx - 1].end_jd
    }

    /// O(N + M) two-pointer intersection merging evidence from surviving spans.
    pub fn intersect_with<F: Clone>(&self, other: &IntervalSet<F>) -> IntervalSet<(Option<E>, Option<F>)> {
        let mut out = Vec::new();
        let (mut i, mut j) = (0usize, 0usize);
        while i < self.intervals.len() && j < other.intervals.len() {
            let a = &self.intervals[i];
            let b = &other.intervals[j];
            let s = a.start_jd.max(b.start_jd);
            let e = a.end_jd.min(b.end_jd);
            if e > s + 1e-12 {
                let mut ev = Vec::new();
                for ea in &a.evidence { ev.push((Some(ea.clone()), None)); }
                for eb in &b.evidence { ev.push((None, Some(eb.clone()))); }
                out.push(TimeInterval { start_jd: s, end_jd: e, evidence: ev });
            }
            if a.end_jd <= b.end_jd { i += 1; } else { j += 1; }
        }
        IntervalSet { intervals: out }
    }

    /// O(N + M) same-evidence intersection keeping combined evidence flat.
    pub fn intersect_same(&self, other: &IntervalSet<E>) -> IntervalSet<E> {
        let mut out = Vec::new();
        let (mut i, mut j) = (0usize, 0usize);
        while i < self.intervals.len() && j < other.intervals.len() {
            let a = &self.intervals[i];
            let b = &other.intervals[j];
            let s = a.start_jd.max(b.start_jd);
            let e = a.end_jd.min(b.end_jd);
            if e > s + 1e-12 {
                let mut ev = a.evidence.clone();
                ev.extend(b.evidence.iter().cloned());
                out.push(TimeInterval { start_jd: s, end_jd: e, evidence: ev });
            }
            if a.end_jd <= b.end_jd { i += 1; } else { j += 1; }
        }
        IntervalSet { intervals: out }
    }

    /// O(N + M) union coalescing overlapping/abutting spans.
    pub fn union_boolean(&self, other: &IntervalSet<E>) -> IntervalSet<E> {
        let mut merged = self.intervals.clone();
        merged.extend(other.intervals.iter().cloned());
        Self::normalize(merged)
    }

    /// O(N + M) set difference `self \ other` (used for Not(...) & Rahu Kalam exclusions).
    pub fn difference<F>(&self, exclude: &IntervalSet<F>) -> IntervalSet<E> {
        let mut out = Vec::new();
        let mut j = 0usize;
        for a in &self.intervals {
            let mut cur_s = a.start_jd;
            while j < exclude.intervals.len() && exclude.intervals[j].end_jd <= cur_s {
                j += 1;
            }
            let mut k = j;
            while k < exclude.intervals.len() && exclude.intervals[k].start_jd < a.end_jd {
                let ex = &exclude.intervals[k];
                if ex.start_jd > cur_s + 1e-12 {
                    out.push(TimeInterval {
                        start_jd: cur_s,
                        end_jd: ex.start_jd.min(a.end_jd),
                        evidence: a.evidence.clone(),
                    });
                }
                if ex.end_jd > cur_s {
                    cur_s = ex.end_jd;
                }
                if cur_s >= a.end_jd {
                    break;
                }
                k += 1;
            }
            if cur_s < a.end_jd - 1e-12 {
                out.push(TimeInterval {
                    start_jd: cur_s,
                    end_jd: a.end_jd,
                    evidence: a.evidence.clone(),
                });
            }
        }
        IntervalSet { intervals: out }
    }

    pub fn complement(&self, domain_start: f64, domain_end: f64) -> IntervalSet<()> {
        let dom = IntervalSet::from_single(domain_start, domain_end, None);
        dom.difference(self)
    }

    pub fn min_duration_filter(mut self, min_days: f64) -> Self {
        self.intervals.retain(|i| (i.end_jd - i.start_jd) >= min_days);
        self
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn t8_interval_algebra_operations_hold() {
        let a = IntervalSet::normalize(vec![
            TimeInterval { start_jd: 10.0, end_jd: 20.0, evidence: vec!["A1"] },
            TimeInterval { start_jd: 30.0, end_jd: 40.0, evidence: vec!["A2"] },
        ]);
        let b = IntervalSet::normalize(vec![
            TimeInterval { start_jd: 15.0, end_jd: 35.0, evidence: vec!["B1"] },
        ]);
        let inter = a.intersect_same(&b);
        assert_eq!(inter.intervals.len(), 2);
        assert!((inter.intervals[0].start_jd - 15.0).abs() < 1e-12);
        assert!((inter.intervals[0].end_jd - 20.0).abs() < 1e-12);
        assert!((inter.intervals[1].start_jd - 30.0).abs() < 1e-12);
        assert!((inter.intervals[1].end_jd - 35.0).abs() < 1e-12);

        let diff = a.difference(&b);
        assert!((diff.total_days() - 10.0).abs() < 1e-12);
        assert!(a.contains(15.0) && !a.contains(25.0));
    }
}
