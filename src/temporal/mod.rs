//! Unified Temporal Query Engine: Disjoint Half-Open `IntervalSet<E>`,
//! Cubic Hermite Trajectory Spline Cache (<0.01" error + DE441 Brent polish),
//! Smith's-Rule Lazy Predicate Pushdown Planner, & Vault Persistence (`queries/`).

pub mod interval;
pub mod planner;
pub mod spline;

pub use interval::{IntervalSet, TimeInterval};
pub use planner::{
    TemporalPredicate, TemporalQueryReport, TemporalQuerySpec, delete_temporal_query,
    delete_temporal_query_in_dir, export_query_results_csv, export_query_results_markdown,
    list_temporal_queries, list_temporal_queries_in_dir, run_temporal_query, save_temporal_query,
    save_temporal_query_in_dir,
};
pub use spline::{TrajectorySplineBlock, eval_spline_or_de441};
