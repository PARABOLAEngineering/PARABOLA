use std::sync::{LazyLock, Mutex};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

#[derive(Clone, Debug)]
pub struct Event {
    pub label: String,
    pub duration: Duration,
}

static ENABLED: AtomicBool = AtomicBool::new(false);
static EVENTS: LazyLock<Mutex<Vec<Event>>> = LazyLock::new(|| Mutex::new(Vec::new()));

pub fn init(enabled: bool) {
    ENABLED.store(enabled, Ordering::Relaxed);
    if let Ok(mut evts) = EVENTS.lock() {
        evts.clear();
    }
}

pub fn enabled() -> bool {
    ENABLED.load(Ordering::Relaxed)
}

pub fn run<T, F, L>(label: L, f: F) -> T
where
    F: FnOnce() -> T,
    L: Into<String>,
{
    if !enabled() {
        return f();
    }
    let label = label.into();
    let start = Instant::now();
    let result = f();
    let duration = start.elapsed();
    if let Ok(mut evts) = EVENTS.lock() {
        evts.push(Event { label, duration });
    }
    result
}

fn snapshot() -> Vec<Event> {
    EVENTS
        .lock()
        .map(|events| events.clone())
        .unwrap_or_default()
}

pub fn print_report() {
    if !enabled() {
        return;
    }
    let events = snapshot();
    println!("\n=== Benchmark ===");
    if events.is_empty() {
        println!("(no benchmark entries recorded)");
        return;
    }
    let mut total = Duration::new(0, 0);
    for event in &events {
        total += event.duration;
        println!(
            "{:<32} {:>12}",
            event.label,
            format_duration(event.duration)
        );
    }
    println!("{:<32} {:>12}", "Total", format_duration(total));
}

fn format_duration(d: Duration) -> String {
    if d.as_secs_f64() >= 1.0 {
        format!("{:.3}s", d.as_secs_f64())
    } else if d.as_secs_f64() >= 0.001 {
        format!("{:.3}ms", d.as_secs_f64() * 1_000.0)
    } else {
        format!("{:.3}µs", d.as_secs_f64() * 1_000_000.0)
    }
}
