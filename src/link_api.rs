//! PARABOLA Link: a local-first API for scripts, other apps and the web.
//!
//! Off by default. When on, it listens on 127.0.0.1 only and PARABOLA itself
//! never calls out: user scripts push data in (a price, a sensor reading, a
//! step count) and read astrology out. Every request carries a scoped token;
//! tokens are stored only as BLAKE3 hashes and shown once. Browser pages are
//! refused unless their origin is allowed by name, and Host must be a loopback
//! name, so DNS rebinding cannot reach it. Nothing is served while the vault is
//! locked. Token management happens only in the app or CLI, never over HTTP.

use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU16, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use laminar_one::bindings::{
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN, SE_SUN, SE_URANUS, SE_VENUS,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

pub const DEFAULT_PORT: u16 = 47_123;
const MAX_HEADER: usize = 16 * 1024;
const MAX_BODY: usize = 1024 * 1024;
const MAX_POINTS_PER_PUSH: usize = 20_000;
const MAX_POINTS_PER_SERIES: usize = 500_000;
const MAX_ALERTS: usize = 500;
const MAX_CONNECTIONS: usize = 32;
const MAX_STREAMS: usize = 4;

/// What a token may do.
pub const SCOPES: &[(&str, &str)] = &[
    ("read", "Read charts, transits, series and alerts; run read-only commands"),
    ("series", "Push data series (prices, readings, anything with a time)"),
    ("rules", "Create and delete notification rules"),
    ("events", "Listen to the event stream, read its journal, add namespaced events"),
    ("intents", "Run any command except vault, files, tokens and shutdown"),
];

// ── Store ──────────────────────────────────────────────────────────────────

use crate::link_store::{alerts_path, dir, load};
pub use crate::link_store::{LinkAlert, list_alerts};

static STORE_LOCK: Mutex<()> = Mutex::new(());

fn save<T: Serialize>(path: &Path, v: &T) -> Result<(), String> {
    std::fs::create_dir_all(path.parent().unwrap_or(Path::new("."))).map_err(|e| e.to_string())?;
    let tmp = path.with_extension("tmp");
    std::fs::write(&tmp, serde_json::to_vec(v).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct LinkConfig {
    pub enabled: bool,
    pub port: u16,
    /// Web pages allowed to call (exact origins such as "http://localhost:5173").
    #[serde(default)]
    pub allowed_origins: Vec<String>,
}

impl Default for LinkConfig {
    fn default() -> Self {
        Self { enabled: false, port: DEFAULT_PORT, allowed_origins: Vec::new() }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct TokenRecord {
    pub id: String,
    pub name: String,
    pub scopes: Vec<String>,
    pub created_unix: f64,
    #[serde(default)]
    pub expires_unix: Option<f64>,
    #[serde(default)]
    pub last_used_unix: Option<f64>,
    /// BLAKE3 of the secret, hex. Never sent anywhere.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub hash: String,
    /// Set on a session invite: the token reaches only that session.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub session_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Point {
    pub t: f64,
    pub v: f64,
}

/// A chart to measure transits against: a saved one, or a raw moment (such
/// as Bitcoin's genesis block) for scripts that keep no case.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Default)]
#[serde(rename_all = "camelCase")]
pub struct ChartTarget {
    #[serde(default, alias = "case_id")]
    pub case_id: Option<String>,
    #[serde(default, alias = "chart_id")]
    pub chart_id: Option<String>,
    #[serde(default, alias = "jd_ut")]
    pub jd_ut: Option<f64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum RuleCondition {
    Above { value: f64 },
    Below { value: f64 },
    /// The series moved at least `pct` percent (either way) within `hours`.
    ChangePct { pct: f64, hours: f64 },
    /// A transit to the chart is exact within `hours` from now.
    Transit { hours: f64 },
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct LinkRule {
    #[serde(default)]
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub series: Option<String>,
    pub condition: RuleCondition,
    /// The chart for `transit` rules, or to require a transit nearby.
    #[serde(default)]
    pub chart: Option<ChartTarget>,
    /// With a series condition: fire only within this many hours of an exact transit to `chart`.
    #[serde(default)]
    pub near_transit_hours: Option<f64>,
    #[serde(default = "default_cooldown")]
    pub cooldown_hours: f64,
    #[serde(default = "yes")]
    pub enabled: bool,
    #[serde(default)]
    pub last_fired_unix: Option<f64>,
}

fn default_cooldown() -> f64 {
    24.0
}
fn yes() -> bool {
    true
}

fn now_unix() -> f64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}

fn unix_to_jd(t: f64) -> f64 {
    t / 86_400.0 + 2_440_587.5
}

fn jd_to_unix(jd: f64) -> f64 {
    (jd - 2_440_587.5) * 86_400.0
}

fn utc(t: f64) -> String {
    chrono::DateTime::from_timestamp(t as i64, 0).map(|d| d.to_rfc3339()).unwrap_or_default()
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn random_hex<const N: usize>() -> Result<String, String> {
    Ok(hex(&*crate::vault_crypto::random_bytes::<N>()?))
}

/// Seconds since 1970 from a number (seconds, or milliseconds when huge) or
/// an ISO date/time string.
pub fn parse_time(v: &Value) -> Option<f64> {
    match v {
        Value::Number(n) => n.as_f64().filter(|t| t.is_finite()).map(|t| if t > 1e11 { t / 1000.0 } else { t }),
        Value::String(s) => chrono::DateTime::parse_from_rfc3339(s.trim())
            .map(|d| d.timestamp() as f64 + d.timestamp_subsec_millis() as f64 / 1000.0)
            .ok()
            .or_else(|| {
                chrono::NaiveDate::parse_from_str(s.trim(), "%Y-%m-%d")
                    .ok()
                    .and_then(|d| d.and_hms_opt(0, 0, 0))
                    .map(|d| d.and_utc().timestamp() as f64)
            }),
        _ => None,
    }
}

fn series_name(raw: &str) -> Result<String, String> {
    let n = raw.trim().to_ascii_lowercase();
    if n.is_empty() || n.len() > 64 || !n.chars().all(|c| c.is_ascii_alphanumeric() || "_-.".contains(c)) || n.starts_with('.') {
        return Err("A series name is 1–64 letters, digits, '-', '_' or '.'".into());
    }
    Ok(n)
}

// ── Tokens ─────────────────────────────────────────────────────────────────

fn tokens_path(root: &Path) -> PathBuf {
    dir(root).join("tokens.json")
}

/// Makes a token. The secret is returned once and never stored.
pub fn create_token(root: &Path, name: &str, scopes: &[String], expires_days: Option<u32>) -> Result<(TokenRecord, String), String> {
    let name = name.trim();
    if name.is_empty() || name.len() > 80 {
        return Err("Give the token a name of up to 80 characters".into());
    }
    let mut scopes: Vec<String> = scopes.iter().map(|s| s.trim().to_ascii_lowercase()).collect();
    scopes.sort();
    scopes.dedup();
    if scopes.is_empty() {
        return Err("Choose at least one scope".into());
    }
    if let Some(bad) = scopes.iter().find(|s| !SCOPES.iter().any(|(k, _)| k == s)) {
        return Err(format!("Unknown scope '{bad}'"));
    }
    let secret = format!("plk_{}", random_hex::<32>()?);
    let now = now_unix();
    let rec = TokenRecord {
        id: random_hex::<6>()?,
        name: name.to_string(),
        scopes,
        created_unix: now,
        expires_unix: expires_days.map(|d| now + d as f64 * 86_400.0),
        last_used_unix: None,
        hash: hex(blake3::hash(secret.as_bytes()).as_bytes()),
        session_id: None,
    };
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<TokenRecord> = load(&tokens_path(root));
    all.push(rec.clone());
    save(&tokens_path(root), &all)?;
    Ok((TokenRecord { hash: String::new(), ..rec }, secret))
}

/// An invite to one collaborative session: only the `session` scope, bound to
/// the session, expiring after `hours`. Never creatable over HTTP or by scope name.
pub fn create_session_token(root: &Path, name: &str, session_id: &str, hours: f64) -> Result<(TokenRecord, String), String> {
    let secret = format!("plk_{}", random_hex::<32>()?);
    let now = now_unix();
    let rec = TokenRecord {
        id: random_hex::<6>()?,
        name: format!("Session guest: {}", name.trim()),
        scopes: vec!["session".into()],
        created_unix: now,
        expires_unix: Some(now + hours * 3600.0),
        last_used_unix: None,
        hash: hex(blake3::hash(secret.as_bytes()).as_bytes()),
        session_id: Some(session_id.to_string()),
    };
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<TokenRecord> = load(&tokens_path(root));
    all.push(rec.clone());
    save(&tokens_path(root), &all)?;
    Ok((TokenRecord { hash: String::new(), ..rec }, secret))
}

pub fn list_tokens(root: &Path) -> Vec<TokenRecord> {
    load::<Vec<TokenRecord>>(&tokens_path(root)).into_iter().map(|t| TokenRecord { hash: String::new(), ..t }).collect()
}

pub fn revoke_token(root: &Path, id: &str) -> Result<bool, String> {
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<TokenRecord> = load(&tokens_path(root));
    let before = all.len();
    all.retain(|t| t.id != id);
    save(&tokens_path(root), &all)?;
    Ok(all.len() != before)
}

fn ct_eq(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

/// The token a secret belongs to, if it is valid and unexpired. Compares with
/// every stored hash in constant time.
pub fn authenticate(root: &Path, secret: &str) -> Option<TokenRecord> {
    if !secret.starts_with("plk_") || secret.len() != 68 {
        return None;
    }
    let presented = hex(blake3::hash(secret.as_bytes()).as_bytes());
    let all: Vec<TokenRecord> = load(&tokens_path(root));
    let mut found = None;
    for t in &all {
        if ct_eq(t.hash.as_bytes(), presented.as_bytes()) {
            found = Some(t.clone());
        }
    }
    let t = found?;
    if t.expires_unix.is_some_and(|e| now_unix() > e) {
        return None;
    }
    Some(t)
}

fn touch_token(root: &Path, id: &str) {
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<TokenRecord> = load(&tokens_path(root));
    let now = now_unix();
    if let Some(t) = all.iter_mut().find(|t| t.id == id) {
        // Once a minute is enough, and keeps disk writes down.
        if t.last_used_unix.is_none_or(|l| now - l > 60.0) {
            t.last_used_unix = Some(now);
            let _ = save(&tokens_path(root), &all);
        }
    }
}

/// Commands an HTTP token may run: reads and pure computation only. Anything
/// not named here (files, settings, secrets, vault, backups, sync, network,
/// processes, `Link`) is refused, so a new command is closed until added.
const ALLOWED_INTENTS: &[&str] = &[
    "Ping", "ResolveLocalDateTime", "GetChartPlanets", "GetChartHouses", "GetChartAnalysis", "GetVargaChart",
    "TransitVargaOverlay",
    "GetCityCoordinates", "SearchCities", "FindPlanetIngress", "GetZrPeriods", "GetZrSubperiods", "GetBodyRegistry",
    "ListBodyCategories", "GetSystemCatalog", "GetZodiacCatalog", "GetLunarMansionStars", "GetAcgLines", "GetAcgMapData", "GetAcgParans",
    "ExplainAcgFeature", "GetLunations", "GetLunationContext", "ListCases", "GetCase", "FindCase", "GetCaseFamilyPatterns",
    "CompareCharts", "GetSparseChart", "GetYearEphemeris", "GetPlanetariumFrame", "GetActualSkyFrame", "GetCometEvents",
    "GetAlmanac", "FindAlmanacBestDays", "GetCyclicIndex",
    "GetHumanDesignChart", "ComputeNumerology", "EncodeChartCode", "GetTwilightReport", "GetSkyEvents",
    "GetNightSky", "GetStargazingOutlook", "FindPlanetParades", "GetMeteorShowers", "GetMilkyWaySeason",
    "GetSiderealCatalog", "InspectSiderealAyanamsha", "CompareSiderealConfigs", "ListSiderealPresets",
    "FindCelestialPatterns", "ExtractChartPattern", "ListKnowledgeArticles", "GetKnowledgeArticle", "GetYearOfLife",
    "GetSabianSymbol", "ListSabianSymbols", "GetChartSabianSymbols", "ListTraditionLenses", "GetPlanetaryPhenomena",
    "ParseTimelineDate", "ParseDateTimeInput", "LocalTimeAt", "WindChartByAngle", "BuildTransitRing",
    "ListArabicPartsCatalog", "GetArabicParts", "ListFixedStarsCatalog", "GetFixedStars", "GetAsteroidCatalog",
    "ComputeAsteroidPositions", "ScanChartAsteroids", "GetDashaTimeline", "GetDashaSubperiods", "NarrateChart",
    "NarrateCaseChart", "GetPlanetariumBodyFacts", "ValidateParabolaScript", "ListCalculationProfiles",
    "GetCalculationProfile", "EvaluateTimelineFrame", "BuildTimelineManifest",
    // Pure computation and static catalogues; nothing here reads the user's
    // location, files, backups, diagnostics or preferences.
    "GetCurrentSky",
    "EncodeChartShareQr",
    "EncodeTextQr",
    "BuildPresetPatternQuery",
    "ComputeWidgetTimeline",
    "GetDefaultChartSettings",
    "GetEphemerisStatus",
    "GetAsteroidCatalogStatus",
    "GetSiderealDiagnostics",
    "GetScriptCompletions",
    "GetScriptLanguageGuide",
    "GetLicenseInfo",
    "GetLotInfo",
    "GetTopicMatrix",
    "GetQrThemes",
    "ListImportFormats",
    "ListStickerTemplates",
    "ListWidgetPresets",
];

/// Which commands a scope may run. Matches the whole name, never a part of it.
pub fn intent_allowed(name: &str, scopes: &[String]) -> bool {
    const READ: &[&str] = &["Ping", "Get", "List", "Search", "Find", "Resolve", "Compare", "Explain", "Inspect", "Parse", "Local", "Narrate"];
    if !ALLOWED_INTENTS.contains(&name) {
        return false;
    }
    let has = |s: &str| scopes.iter().any(|x| x == s);
    has("intents") || (has("read") && READ.iter().any(|p| name.starts_with(p)))
}

/// Runs a `/v1/intent` body (a DSL string or a `Command` as JSON) and returns the
/// result as JSON, or an HTTP status and message. `allowed` says whether a
/// command name is open to the caller's token.
pub type IntentRunner = fn(&Value, &dyn Fn(&str) -> bool) -> Result<Value, (u16, String)>;

// Set by the intent dispatcher, which sits above this module and must not be named here.
static INTENT_RUNNER: OnceLock<IntentRunner> = OnceLock::new();

pub fn set_intent_runner(run: IntentRunner) {
    let _ = INTENT_RUNNER.set(run);
}

// ── Series ─────────────────────────────────────────────────────────────────

fn series_path(root: &Path, name: &str) -> PathBuf {
    dir(root).join("series").join(format!("{name}.json"))
}

/// Points from `[[t, v], …]`, `[{"t":…, "v":…}, …]` or `{"t":…, "v":…}`;
/// `t` may be seconds, milliseconds or an ISO string ("time"/"value" work too).
pub fn parse_points(v: &Value) -> Result<Vec<Point>, String> {
    let items: Vec<&Value> = match v {
        Value::Array(a) => a.iter().collect(),
        Value::Object(o) if o.contains_key("points") => return parse_points(&o["points"]),
        Value::Object(_) => vec![v],
        _ => return Err("Send points as [[time, value], …] or [{\"t\": time, \"v\": value}, …]".into()),
    };
    if items.len() > MAX_POINTS_PER_PUSH {
        return Err(format!("At most {MAX_POINTS_PER_PUSH} points per push"));
    }
    items
        .into_iter()
        .map(|p| {
            let (t, val) = match p {
                Value::Array(a) if a.len() == 2 => (&a[0], &a[1]),
                Value::Object(o) => (
                    o.get("t").or(o.get("time")).or(o.get("timestamp")).unwrap_or(&Value::Null),
                    o.get("v").or(o.get("value")).or(o.get("price")).unwrap_or(&Value::Null),
                ),
                _ => (&Value::Null, &Value::Null),
            };
            let t = parse_time(t).ok_or("Each point needs a time")?;
            let v = val.as_f64().or_else(|| val.as_str().and_then(|s| s.trim().parse().ok())).filter(|x: &f64| x.is_finite());
            Ok(Point { t, v: v.ok_or("Each point needs a finite number")? })
        })
        .collect()
}

/// Adds points (replacing any at the same second), then runs the rules that
/// watch this series. Returns the series length and any alerts fired.
pub fn push_series(root: &Path, name: &str, points: Vec<Point>) -> Result<(usize, Vec<LinkAlert>), String> {
    let name = series_name(name)?;
    let len = {
        let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut all: Vec<Point> = load(&series_path(root, &name));
        let in_order = all.last().zip(points.first()).is_none_or(|(l, f)| l.t <= f.t)
            && points.windows(2).all(|w| w[0].t <= w[1].t);
        all.extend(points);
        if !in_order {
            all.sort_by(|a, b| a.t.total_cmp(&b.t));
        }
        // Same second twice: keep the newer value.
        all.dedup_by(|later, kept| {
            let same = (later.t - kept.t).abs() < 0.5;
            if same {
                kept.v = later.v;
            }
            same
        });
        if all.len() > MAX_POINTS_PER_SERIES {
            all.drain(..all.len() - MAX_POINTS_PER_SERIES);
        }
        save(&series_path(root, &name), &all)?;
        all.len()
    };
    let _ = publish(root, "series", json!({"name": name, "count": len}));
    let fired = evaluate_rules(root, Some(&name))?;
    Ok((len, fired))
}

pub fn get_series(root: &Path, name: &str, from: Option<f64>, to: Option<f64>) -> Result<Vec<Point>, String> {
    let name = series_name(name)?;
    let all: Vec<Point> = load(&series_path(root, &name));
    Ok(all.into_iter().filter(|p| from.is_none_or(|f| p.t >= f) && to.is_none_or(|t| p.t <= t)).collect())
}

pub fn list_series(root: &Path) -> Vec<Value> {
    let mut out = Vec::new();
    if let Ok(rd) = std::fs::read_dir(dir(root).join("series")) {
        for e in rd.flatten() {
            let p = e.path();
            if p.extension().and_then(|x| x.to_str()) != Some("json") {
                continue;
            }
            let name = p.file_stem().and_then(|s| s.to_str()).unwrap_or_default().to_string();
            let pts: Vec<Point> = load(&p);
            out.push(json!({"name": name, "count": pts.len(), "first": pts.first(), "last": pts.last()}));
        }
    }
    out.sort_by(|a, b| a["name"].as_str().cmp(&b["name"].as_str()));
    out
}

pub fn delete_series(root: &Path, name: &str) -> Result<bool, String> {
    let p = series_path(root, &series_name(name)?);
    Ok(std::fs::remove_file(p).is_ok())
}

/// The value at `t`: the latest point at or before it, if one lies within `tol` seconds.
fn value_at(pts: &[Point], t: f64, tol: f64) -> Option<f64> {
    let i = pts.partition_point(|p| p.t <= t);
    let p = pts.get(i.checked_sub(1)?)?;
    (t - p.t <= tol).then_some(p.v)
}

// ── Transit events ─────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct TransitEvent {
    pub jd_ut: f64,
    pub utc: String,
    pub transiting: String,
    pub aspect: String,
    pub natal: String,
    pub title: String,
}

const BODIES: &[(u32, &str)] = &[
    (SE_SUN, "Sun"),
    (SE_MOON, "Moon"),
    (SE_MERCURY, "Mercury"),
    (SE_VENUS, "Venus"),
    (SE_MARS, "Mars"),
    (SE_JUPITER, "Jupiter"),
    (SE_SATURN, "Saturn"),
    (SE_URANUS, "Uranus"),
    (SE_NEPTUNE, "Neptune"),
    (SE_PLUTO, "Pluto"),
];

const ASPECTS: &[(f64, &str)] =
    &[(0.0, "conjunct"), (60.0, "sextile"), (90.0, "square"), (120.0, "trine"), (180.0, "opposite")];

fn body_id(name: &str) -> Option<i32> {
    BODIES.iter().find(|(_, n)| n.eq_ignore_ascii_case(name.trim())).map(|(id, _)| *id as i32)
}

struct Natal {
    jd_ut: f64,
    aya: Option<i32>,
    cfg: Option<laminar_one::sidereal::SiderealConfig>,
}

fn resolve_natal(t: &ChartTarget) -> Result<Natal, String> {
    if let Some(jd) = t.jd_ut {
        if !jd.is_finite() {
            return Err("jdUt must be a number".into());
        }
        return Ok(Natal { jd_ut: jd, aya: None, cfg: None });
    }
    let cid = t.case_id.as_deref().ok_or("Name a chart: caseId (and chartId), or jdUt")?;
    let case = crate::cases::get_case(cid).ok_or_else(|| format!("Case '{cid}' not found"))?;
    if case.is_locked {
        return Err("That case is locked".into());
    }
    let ch = match t.chart_id.as_deref().or(case.primary_chart_id.as_deref()) {
        Some(id) => case.charts.iter().find(|c| c.id == id),
        None => case.charts.first(),
    }
    .ok_or("Chart not found")?;
    if ch.is_locked {
        return Err("That chart is locked".into());
    }
    Ok(Natal { jd_ut: ch.jd_ut, aya: ch.sidereal_ayanamsa, cfg: ch.sidereal_config.clone() })
}

/// Every exact transit from `bodies` (default Sun to Pluto without the Moon)
/// to the natal Sun–Pluto, for the given aspects (default all five majors),
/// between two Julian days. At most 2 000 events.
pub fn transit_events(
    target: &ChartTarget,
    from_jd: f64,
    to_jd: f64,
    bodies: Option<&[String]>,
    aspects: Option<&[f64]>,
) -> Result<Vec<TransitEvent>, String> {
    use crate::notifications::{sample_body_lon_speed, signed_angular_delta};
    if !(from_jd.is_finite() && to_jd.is_finite()) || to_jd <= from_jd {
        return Err("The window needs a start before its end".into());
    }
    if to_jd - from_jd > 366.0 * 40.0 {
        return Err("Ask for at most 40 years at a time".into());
    }
    let natal = resolve_natal(target)?;
    let sample = |jd: f64, ipl: i32| sample_body_lon_speed(jd, ipl, natal.aya, natal.cfg.as_ref()).map(|x| x.0);
    let movers: Vec<(i32, &str)> = match bodies {
        Some(list) => list
            .iter()
            .map(|n| body_id(n).map(|id| (id, BODIES.iter().find(|b| b.0 as i32 == id).unwrap().1)).ok_or(format!("Unknown body '{n}'")))
            .collect::<Result<_, _>>()?,
        None => BODIES.iter().filter(|b| b.0 != SE_MOON).map(|b| (b.0 as i32, b.1)).collect(),
    };
    let aspects: Vec<(f64, String)> = match aspects {
        Some(a) => a
            .iter()
            .map(|&d| (d, ASPECTS.iter().find(|x| (x.0 - d).abs() < 1e-6).map(|x| x.1.to_string()).unwrap_or(format!("{d}°"))))
            .collect(),
        None => ASPECTS.iter().map(|&(d, n)| (d, n.to_string())).collect(),
    };
    let natal_pts: Vec<(&str, f64)> =
        BODIES.iter().filter_map(|&(id, n)| sample(natal.jd_ut, id as i32).map(|l| (n, l))).collect();

    let mut out = Vec::new();
    for &(ipl, mover) in &movers {
        let step = if ipl == SE_MOON as i32 { 0.25 } else { 1.0 };
        let mut track = Vec::new();
        let n = ((to_jd + step - from_jd) / step).floor().max(-1.0) as i64;
        for k in 0..=n {
            let t = from_jd + k as f64 * step;
            if let Some(l) = sample(t, ipl) {
                track.push((t, l));
            }
        }
        for &(natal_name, nlon) in &natal_pts {
            for (ang, asp) in &aspects {
                // Both sides of the natal point for every aspect but conjunction and opposition.
                let sides: &[f64] = if *ang == 0.0 || *ang == 180.0 { &[1.0] } else { &[1.0, -1.0] };
                for &side in sides {
                    let tgt = (nlon + side * ang).rem_euclid(360.0);
                    for w in track.windows(2) {
                        let (d0, d1) = (signed_angular_delta(w[0].1, tgt), signed_angular_delta(w[1].1, tgt));
                        if d0.abs() > 40.0 || d1.abs() > 40.0 || (d0 < 0.0) == (d1 < 0.0) {
                            continue;
                        }
                        let (mut lo, mut hi) = (w[0].0, w[1].0);
                        for _ in 0..20 {
                            let mid = 0.5 * (lo + hi);
                            match sample(mid, ipl) {
                                Some(m) if (signed_angular_delta(m, tgt) < 0.0) == (d0 < 0.0) => lo = mid,
                                Some(_) => hi = mid,
                                None => break,
                            }
                        }
                        let jd = 0.5 * (lo + hi);
                        if jd < from_jd || jd > to_jd {
                            continue;
                        }
                        out.push(TransitEvent {
                            jd_ut: jd,
                            utc: utc(jd_to_unix(jd)),
                            transiting: mover.to_string(),
                            aspect: asp.clone(),
                            natal: natal_name.to_string(),
                            title: format!("{mover} {asp} natal {natal_name}"),
                        });
                        if out.len() > 2000 {
                            return Err("More than 2 000 transits: narrow the window, bodies or aspects".into());
                        }
                    }
                }
            }
        }
    }
    out.sort_by(|a, b| a.jd_ut.total_cmp(&b.jd_ut));
    Ok(out)
}

// ── Correlation ────────────────────────────────────────────────────────────

/// How a series moved around each transit, against how it moves on any day.
pub fn correlate(
    root: &Path,
    series: &str,
    target: &ChartTarget,
    window_hours: f64,
    bodies: Option<&[String]>,
    aspects: Option<&[f64]>,
) -> Result<Value, String> {
    let pts = get_series(root, series, None, None)?;
    if pts.len() < 3 {
        return Err("The series needs at least 3 points".into());
    }
    let w = window_hours.clamp(1.0, 24.0 * 90.0) * 3600.0;
    let tol = w.max(86_400.0);
    let change = |t: f64| -> Option<f64> {
        let (a, b) = (value_at(&pts, t - w, tol)?, value_at(&pts, t + w, tol)?);
        (a != 0.0).then(|| (b - a) / a.abs() * 100.0)
    };
    let (start, end) = (pts[0].t, pts[pts.len() - 1].t);
    let events = transit_events(target, unix_to_jd(start), unix_to_jd(end), bodies, aspects)?;
    let mut rows = Vec::new();
    let mut near = Vec::new();
    for e in &events {
        let t = jd_to_unix(e.jd_ut);
        let c = change(t);
        if let Some(c) = c {
            near.push(c.abs());
        }
        rows.push(json!({"event": e, "changePct": c}));
    }
    let mut base = Vec::new();
    let mut t = start + w;
    while t <= end - w {
        if let Some(c) = change(t) {
            base.push(c.abs());
        }
        t += 86_400.0;
    }
    let mean = |v: &[f64]| (!v.is_empty()).then(|| v.iter().sum::<f64>() / v.len() as f64);
    let (mn, mb) = (mean(&near), mean(&base));
    Ok(json!({
        "series": series_name(series)?,
        "windowHours": w / 3600.0,
        "events": rows,
        "meanAbsChangeNearTransits": mn,
        "meanAbsChangeAnyDay": mb,
        "ratio": mn.zip(mb).and_then(|(a, b)| (b > 0.0).then(|| a / b)),
        "transitsMeasured": near.len(),
        "daysMeasured": base.len(),
        "note": "Overlapping windows and few events make chance patterns likely; read this as a lead, not proof.",
    }))
}

// ── Event journal ─────────────────────────────────────────────────────────
//
// Every change Link sees is an event with a sequence number, kept in order.
// Live listeners resume with Last-Event-ID; a recorder replays a range. This
// is the timeline that shared and recorded sessions (WebRTC, docs/LINK_API.md)
// build on: media tracks align to `atUnix`, state changes are the events.

const MAX_EVENTS: usize = 5_000;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct LinkEvent {
    pub seq: u64,
    pub at_unix: f64,
    /// "alert", "series", or a namespaced custom type such as "session.chart".
    #[serde(rename = "type")]
    pub kind: String,
    pub data: Value,
}

fn events_path(root: &Path) -> PathBuf {
    dir(root).join("events.json")
}

/// Appends an event and returns it with its sequence number.
pub fn publish(root: &Path, kind: &str, data: Value) -> Result<LinkEvent, String> {
    let ok_kind = !kind.is_empty() && kind.len() <= 64 && kind.chars().all(|c| c.is_ascii_alphanumeric() || "._-".contains(c));
    if !ok_kind {
        return Err("An event type is 1–64 letters, digits, '.', '_' or '-'".into());
    }
    if serde_json::to_vec(&data).map(|b| b.len()).unwrap_or(usize::MAX) > 64 * 1024 {
        return Err("An event's data is at most 64 KiB".into());
    }
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<LinkEvent> = load(&events_path(root));
    let ev = LinkEvent { seq: all.last().map_or(1, |e| e.seq + 1), at_unix: now_unix(), kind: kind.to_string(), data };
    all.push(ev.clone());
    if all.len() > MAX_EVENTS {
        all.drain(..all.len() - MAX_EVENTS);
    }
    save(&events_path(root), &all)?;
    Ok(ev)
}

/// Events after `after` (a sequence number), oldest first, at most `limit`.
pub fn events_since(root: &Path, after: u64, limit: usize) -> Vec<LinkEvent> {
    with_events(root, |all| all.iter().filter(|e| e.seq > after).take(limit).cloned().collect())
}

fn last_seq(root: &Path) -> u64 {
    with_events(root, |all| all.last().map_or(0, |e| e.seq))
}

/// Parsed events.json, re-read only when the file's length or mtime changes
/// (an SSE stream polls every 250 ms).
type EventCache = Option<(PathBuf, u64, Option<std::time::SystemTime>, Vec<LinkEvent>)>;
static EVENT_CACHE: Mutex<EventCache> = Mutex::new(None);

fn with_events<R>(root: &Path, f: impl FnOnce(&[LinkEvent]) -> R) -> R {
    let path = events_path(root);
    let stamp = std::fs::metadata(&path).ok().map(|m| (m.len(), m.modified().ok()));
    let mut c = EVENT_CACHE.lock().unwrap_or_else(|e| e.into_inner());
    let fresh = matches!((&*c, stamp), (Some((p, l, m, _)), Some((sl, sm))) if *p == path && *l == sl && *m == sm && sm.is_some());
    if !fresh {
        let all: Vec<LinkEvent> = load(&path);
        *c = Some((path, stamp.map_or(0, |s| s.0), stamp.and_then(|s| s.1), all));
    }
    f(&c.as_ref().map(|x| &x.3[..]).unwrap_or(&[]))
}

// ── Rules and alerts ───────────────────────────────────────────────────────

fn rules_path(root: &Path) -> PathBuf {
    dir(root).join("rules.json")
}

pub fn list_rules(root: &Path) -> Vec<LinkRule> {
    load(&rules_path(root))
}

pub fn save_rule(root: &Path, mut rule: LinkRule) -> Result<LinkRule, String> {
    if rule.name.trim().is_empty() || rule.name.len() > 120 {
        return Err("Give the rule a name of up to 120 characters".into());
    }
    if let Some(s) = &rule.series {
        rule.series = Some(series_name(s)?);
    }
    let needs_series = !matches!(rule.condition, RuleCondition::Transit { .. });
    if needs_series && rule.series.is_none() {
        return Err("This rule watches a series: name it".into());
    }
    let needs_chart = !needs_series || rule.near_transit_hours.is_some();
    if needs_chart {
        resolve_natal(rule.chart.as_ref().ok_or("This rule needs a chart")?)?;
    }
    let finite = match &rule.condition {
        RuleCondition::Above { value } | RuleCondition::Below { value } => value.is_finite(),
        RuleCondition::ChangePct { pct, hours } => pct.is_finite() && *pct > 0.0 && *hours > 0.0 && *hours <= 24.0 * 365.0,
        RuleCondition::Transit { hours } => *hours > 0.0 && *hours <= 24.0 * 60.0,
    };
    if !finite || !rule.cooldown_hours.is_finite() || rule.cooldown_hours < 0.0 {
        return Err("Rule numbers are out of range".into());
    }
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<LinkRule> = load(&rules_path(root));
    if rule.id.is_empty() {
        rule.id = random_hex::<6>()?;
    }
    let full = all.len() >= 200;
    match all.iter_mut().find(|r| r.id == rule.id) {
        Some(r) => *r = rule.clone(),
        None if full => return Err("At most 200 rules".into()),
        None => all.push(rule.clone()),
    }
    save(&rules_path(root), &all)?;
    Ok(rule)
}

pub fn delete_rule(root: &Path, id: &str) -> Result<bool, String> {
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<LinkRule> = load(&rules_path(root));
    let n = all.len();
    all.retain(|r| r.id != id);
    save(&rules_path(root), &all)?;
    Ok(n != all.len())
}

/// Marks alerts delivered so the notification bus shows each once.
pub fn mark_alerts_delivered(root: &Path, ids: &[String]) -> Result<(), String> {
    let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut all: Vec<LinkAlert> = load(&alerts_path(root));
    for a in all.iter_mut().filter(|a| ids.contains(&a.id)) {
        a.delivered = true;
    }
    save(&alerts_path(root), &all)
}

fn nearest_transit(target: &ChartTarget, now: f64, hours: f64) -> Result<Option<TransitEvent>, String> {
    let span = hours * 3600.0;
    let ev = transit_events(target, unix_to_jd(now - span), unix_to_jd(now + span), None, None)?;
    Ok(ev.into_iter().min_by(|a, b| (jd_to_unix(a.jd_ut) - now).abs().total_cmp(&(jd_to_unix(b.jd_ut) - now).abs())))
}

/// Runs the enabled rules (those on `series` only, when given) at the latest
/// data; fires each at most once per cooldown.
pub fn evaluate_rules(root: &Path, series: Option<&str>) -> Result<Vec<LinkAlert>, String> {
    let rules = list_rules(root);
    let now = now_unix();
    let mut fired = Vec::new();
    let mut updated = Vec::new();
    for r in rules.iter().filter(|r| r.enabled) {
        if series.is_some() && r.series.as_deref() != series {
            continue;
        }
        if r.last_fired_unix.is_some_and(|l| now - l < r.cooldown_hours * 3600.0) {
            continue;
        }
        let pts = match &r.series {
            Some(s) => get_series(root, s, None, None).unwrap_or_default(),
            None => Vec::new(),
        };
        let last = pts.last().cloned();
        let hit: Option<String> = match (&r.condition, &last) {
            (RuleCondition::Above { value }, Some(p)) if p.v > *value => Some(format!("{} is {} (above {value})", r.series.as_deref().unwrap_or(""), p.v)),
            (RuleCondition::Below { value }, Some(p)) if p.v < *value => Some(format!("{} is {} (below {value})", r.series.as_deref().unwrap_or(""), p.v)),
            (RuleCondition::ChangePct { pct, hours }, Some(p)) => {
                let earlier = pts.iter().find(|q| q.t >= p.t - hours * 3600.0).filter(|q| q.t < p.t && q.v != 0.0);
                earlier.and_then(|q| {
                    let c = (p.v - q.v) / q.v.abs() * 100.0;
                    (c.abs() >= *pct).then(|| format!("{} moved {c:+.1}% in {hours} h", r.series.as_deref().unwrap_or("")))
                })
            }
            (RuleCondition::Transit { hours }, _) => match &r.chart {
                Some(c) => nearest_transit(c, now, *hours)?.map(|e| format!("{} is exact {}", e.title, e.utc)),
                None => None,
            },
            _ => None,
        };
        let Some(mut body) = hit else { continue };
        if let (Some(h), Some(c), false) = (r.near_transit_hours, &r.chart, matches!(r.condition, RuleCondition::Transit { .. })) {
            match nearest_transit(c, last.as_ref().map_or(now, |p| p.t), h)? {
                Some(e) => body = format!("{body}, with {} exact {}", e.title, e.utc),
                None => continue,
            }
        }
        let alert = LinkAlert { id: format!("link:{}:{}", r.id, now as i64), rule_id: r.id.clone(), title: r.name.clone(), body, at_unix: now, delivered: false };
        fired.push(alert);
        updated.push(r.id.clone());
    }
    if !fired.is_empty() {
        let _g = STORE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut rules: Vec<LinkRule> = load(&rules_path(root));
        for r in rules.iter_mut().filter(|r| updated.contains(&r.id)) {
            r.last_fired_unix = Some(now);
        }
        save(&rules_path(root), &rules)?;
        let mut alerts: Vec<LinkAlert> = load(&alerts_path(root));
        alerts.extend(fired.iter().cloned());
        if alerts.len() > MAX_ALERTS {
            alerts.drain(..alerts.len() - MAX_ALERTS);
        }
        save(&alerts_path(root), &alerts)?;
        drop(_g);
        for a in &fired {
            let _ = publish(root, "alert", serde_json::to_value(a).unwrap_or(Value::Null));
        }
    }
    Ok(fired)
}

// ── Config and status ──────────────────────────────────────────────────────

fn config_path(root: &Path) -> PathBuf {
    dir(root).join("config.json")
}

pub fn get_config(root: &Path) -> LinkConfig {
    load(&config_path(root))
}

static RUNNING_PORT: AtomicU16 = AtomicU16::new(0);
/// The running server's own stop flag and thread, so `stop` waits for it to let
/// go of the port and a late-waking old server can never keep serving.
static SERVER: Mutex<Option<(Arc<AtomicBool>, u16, std::thread::JoinHandle<()>)>> = Mutex::new(None);

pub fn status(root: &Path) -> Value {
    json!({
        "config": get_config(root),
        "running": RUNNING_PORT.load(Ordering::SeqCst) != 0,
        "port": RUNNING_PORT.load(Ordering::SeqCst),
        "scopes": SCOPES.iter().map(|(k, d)| json!({"id": k, "description": d})).collect::<Vec<_>>(),
        "tokens": list_tokens(root),
        "series": list_series(root),
        "rules": list_rules(root),
        "alerts": list_alerts(root).into_iter().rev().take(50).collect::<Vec<_>>(),
    })
}

/// Saves the settings and starts or stops the gateway to match.
pub fn configure(root: &Path, enabled: Option<bool>, port: Option<u16>, origins: Option<Vec<String>>) -> Result<Value, String> {
    let mut c = get_config(root);
    if let Some(e) = enabled {
        c.enabled = e;
    }
    if let Some(p) = port {
        if p < 1024 {
            return Err("Use a port from 1024 up".into());
        }
        c.port = p;
    }
    if let Some(o) = origins {
        for x in &o {
            if !(x.starts_with("http://") || x.starts_with("https://")) || x.ends_with('/') || x.contains('*') {
                return Err(format!("'{x}' is not an exact origin like http://localhost:5173"));
            }
        }
        c.allowed_origins = o;
    }
    save(&config_path(root), &c)?;
    stop();
    if c.enabled {
        start(root.to_path_buf())?;
    }
    Ok(status(root))
}

/// Starts the gateway if settings say so (call at app or daemon start).
pub fn start_if_enabled(root: &Path) {
    if get_config(root).enabled && RUNNING_PORT.load(Ordering::SeqCst) == 0 {
        let _ = start(root.to_path_buf());
    }
}

pub fn stop() {
    let running = SERVER.lock().unwrap_or_else(|e| e.into_inner()).take();
    RUNNING_PORT.store(0, Ordering::SeqCst);
    if let Some((flag, port, thread)) = running {
        flag.store(true, Ordering::SeqCst);
        // Wake the accept loop so it sees the stop flag, then wait for it to close the port.
        let _ = TcpStream::connect_timeout(&([127, 0, 0, 1], port).into(), Duration::from_millis(200));
        let _ = thread.join();
    }
}

/// The app and CLI side of Link (the `Link` intent). Never reachable over HTTP.
pub fn run_action(root: &Path, action: &str, a: &Value) -> Result<Value, String> {
    let s = |k: &str| a.get(k).and_then(Value::as_str);
    let f = |k: &str| a.get(k).and_then(parse_time);
    let strs = |k: &str| a.get(k).and_then(Value::as_array).map(|v| v.iter().filter_map(Value::as_str).map(str::to_string).collect::<Vec<_>>());
    let nums = |k: &str| a.get(k).and_then(Value::as_array).map(|v| v.iter().filter_map(Value::as_f64).collect::<Vec<_>>());
    let chart = || -> Result<ChartTarget, String> {
        serde_json::from_value(a.get("chart").cloned().unwrap_or_else(|| a.clone())).map_err(|e| e.to_string())
    };
    match action {
        "status" => Ok(status(root)),
        "start" => {
            start_if_enabled(root);
            Ok(status(root))
        }
        // For `parabola intent 'link("serveForever")'` on a headless machine.
        "serveForever" => {
            let port = match RUNNING_PORT.load(Ordering::SeqCst) {
                0 => start(root.to_path_buf())?,
                p => p,
            };
            eprintln!("PARABOLA Link listening on http://127.0.0.1:{port} (Ctrl-C to stop)");
            loop {
                std::thread::sleep(Duration::from_secs(3600));
            }
        }
        "configure" => configure(
            root,
            a.get("enabled").and_then(Value::as_bool),
            a.get("port").and_then(Value::as_u64).map(|p| p.min(65_535) as u16),
            strs("allowedOrigins"),
        ),
        "createToken" => {
            let (token, secret) = create_token(
                root,
                s("name").unwrap_or(""),
                &strs("scopes").unwrap_or_default(),
                a.get("expiresDays").and_then(Value::as_u64).map(|d| d.min(3650) as u32),
            )?;
            Ok(json!({"token": token, "secret": secret}))
        }
        "revokeToken" => Ok(json!({"revoked": revoke_token(root, s("id").ok_or("Give id")?)?})),
        "pushSeries" => {
            let (count, fired) = push_series(root, s("name").ok_or("Give name")?, parse_points(a.get("points").unwrap_or(&Value::Null))?)?;
            Ok(json!({"count": count, "fired": fired}))
        }
        "getSeries" => Ok(json!({"points": get_series(root, s("name").ok_or("Give name")?, f("from"), f("to"))?})),
        "deleteSeries" => Ok(json!({"deleted": delete_series(root, s("name").ok_or("Give name")?)?})),
        "transits" => {
            let (from, to) = (f("from").ok_or("Give from")?, f("to").ok_or("Give to")?);
            Ok(json!({"events": transit_events(&chart()?, unix_to_jd(from), unix_to_jd(to), strs("bodies").as_deref(), nums("aspects").as_deref())?}))
        }
        "correlate" => correlate(
            root,
            s("series").ok_or("Give series")?,
            &chart()?,
            a.get("windowHours").and_then(Value::as_f64).unwrap_or(72.0),
            strs("bodies").as_deref(),
            nums("aspects").as_deref(),
        ),
        "saveRule" => {
            let rule = serde_json::from_value(a.get("rule").cloned().unwrap_or(Value::Null)).map_err(|e| e.to_string())?;
            Ok(json!({"rule": save_rule(root, rule)?}))
        }
        "deleteRule" => Ok(json!({"deleted": delete_rule(root, s("id").ok_or("Give id")?)?})),
        "alerts" => Ok(json!({"alerts": list_alerts(root)})),
        "evaluate" => Ok(json!({"fired": evaluate_rules(root, None)?})),
        "publish" => Ok(json!({"event": publish(root, s("type").unwrap_or(""), a.get("data").cloned().unwrap_or(Value::Null))?})),
        "journal" => Ok(json!({"events": events_since(root, a.get("after").and_then(Value::as_u64).unwrap_or(0), 5000)})),
        // Collaborative sessions (host side). Starting one turns Link on for it.
        "sessionStart" => {
            let mut port = RUNNING_PORT.load(Ordering::SeqCst);
            let started_link = port == 0;
            if started_link {
                port = start(root.to_path_buf())?;
            }
            crate::collab::start(root, s("title").unwrap_or(""), port, started_link).inspect_err(|_| {
                if started_link {
                    stop();
                }
            })
        }
        "sessionInvite" => crate::collab::invite(root, s("name").unwrap_or(""), RUNNING_PORT.load(Ordering::SeqCst)),
        "sessionRemoveGuest" => crate::collab::remove_guest(root, s("id").ok_or("Give id")?),
        "sessionPublish" => Ok(json!({"event": crate::collab::host_publish(s("type").unwrap_or(""), a.get("data").cloned().unwrap_or(Value::Null))?})),
        "sessionRecording" => crate::collab::set_recording(a.get("on").and_then(Value::as_bool).unwrap_or(false)),
        "sessionEvents" => Ok(json!({"events": crate::collab::host_events_since(a.get("after").and_then(Value::as_u64).unwrap_or(0), 2000)})),
        // Where screen recordings go: inside the vault, beside its backups.
        "recordingsDir" => {
            let d = root.join("recordings");
            std::fs::create_dir_all(&d).map_err(|e| e.to_string())?;
            Ok(json!({"dir": d.to_string_lossy()}))
        }
        "sessionStatus" => Ok(json!({"session": crate::collab::status(RUNNING_PORT.load(Ordering::SeqCst))})),
        "sessionEnd" => {
            if crate::collab::end(root)? && !get_config(root).enabled {
                stop();
            }
            Ok(json!({"ended": true}))
        }
        _ => Err(format!("Unknown Link action '{action}'")),
    }
}

// ── HTTP gateway ───────────────────────────────────────────────────────────

struct Gate {
    root: PathBuf,
    port: u16,
    origins: Vec<String>,
    stop: Arc<AtomicBool>,
    conns: AtomicUsize,
    streams: AtomicUsize,
    session_streams: AtomicUsize,
    buckets: Mutex<HashMap<String, (f64, Instant)>>,
    /// Bad tokens in the last minute: per presented-token prefix, a total, and the window start.
    failures: Mutex<(HashMap<String, u32>, u32, Instant)>,
}

/// Binds 127.0.0.1 and serves until `stop()`. Port 0 picks a free port.
pub fn start(root: PathBuf) -> Result<u16, String> {
    let cfg = get_config(&root);
    start_on(root, cfg.port, cfg.allowed_origins)
}

pub fn start_on(root: PathBuf, port: u16, origins: Vec<String>) -> Result<u16, String> {
    let listener = TcpListener::bind(("127.0.0.1", port)).map_err(|e| format!("Could not listen on 127.0.0.1:{port}: {e}"))?;
    let port = listener.local_addr().map_err(|e| e.to_string())?.port();
    let stop_flag = Arc::new(AtomicBool::new(false));
    let gate = Arc::new(Gate {
        root,
        port,
        origins,
        stop: stop_flag.clone(),
        conns: AtomicUsize::new(0),
        streams: AtomicUsize::new(0),
        session_streams: AtomicUsize::new(0),
        buckets: Mutex::new(HashMap::new()),
        failures: Mutex::new((HashMap::new(), 0, Instant::now())),
    });
    RUNNING_PORT.store(port, Ordering::SeqCst);
    let thread = std::thread::Builder::new()
        .name("parabola-link".into())
        .spawn(move || {
            // Transit rules have no data push to trigger them: check every 10 minutes.
            let ticker_gate = gate.clone();
            let _ = std::thread::Builder::new().name("parabola-link-rules".into()).spawn(move || {
                let mut last = Instant::now() - Duration::from_secs(600);
                while !ticker_gate.stop.load(Ordering::SeqCst) {
                    if last.elapsed() >= Duration::from_secs(600) {
                        last = Instant::now();
                        if vault_open(&ticker_gate.root) {
                            let _ = evaluate_rules(&ticker_gate.root, None);
                        }
                    }
                    std::thread::sleep(Duration::from_secs(1));
                }
            });
            for stream in listener.incoming() {
                if gate.stop.load(Ordering::SeqCst) {
                    break;
                }
                let Ok(stream) = stream else { continue };
                if gate.conns.load(Ordering::SeqCst) >= MAX_CONNECTIONS {
                    let _ = respond(&stream, 503, &json!({"error": "Busy"}), None);
                    continue;
                }
                // The guard gives the slot back even if the handler panics or never starts.
                let slot = ConnSlot::take(gate.clone());
                let _ = std::thread::Builder::new().name("parabola-link-conn".into()).spawn(move || {
                    handle(&slot.0, stream);
                });
            }
        })
        .map_err(|e| e.to_string())?;
    // Callers stop the old server first; tests run several side by side.
    *SERVER.lock().unwrap_or_else(|e| e.into_inner()) = Some((stop_flag, port, thread));
    Ok(port)
}

struct ConnSlot(Arc<Gate>);

impl ConnSlot {
    fn take(g: Arc<Gate>) -> Self {
        g.conns.fetch_add(1, Ordering::SeqCst);
        ConnSlot(g)
    }
}

impl Drop for ConnSlot {
    fn drop(&mut self) {
        self.0.conns.fetch_sub(1, Ordering::SeqCst);
    }
}

fn vault_open(root: &Path) -> bool {
    let s = crate::vault_crypto::get_vault_security_status_in_root(root);
    !s.vault_encrypted || s.unlocked
}

struct Request {
    method: String,
    path: String,
    query: HashMap<String, String>,
    headers: HashMap<String, String>,
    body: Vec<u8>,
}

fn pct_decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        match b[i] {
            b'+' => out.push(b' '),
            b'%' if i + 2 < b.len() => {
                match u8::from_str_radix(std::str::from_utf8(&b[i + 1..i + 3]).unwrap_or("zz"), 16) {
                    Ok(v) => {
                        out.push(v);
                        i += 2;
                    }
                    Err(_) => out.push(b'%'),
                }
            }
            c => out.push(c),
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn read_request(stream: &mut TcpStream) -> Result<Request, (u16, &'static str)> {
    let mut buf = Vec::with_capacity(2048);
    let mut chunk = [0u8; 4096];
    // A client dripping one byte at a time still gets 15 s in total.
    let deadline = Instant::now() + Duration::from_secs(15);
    let late = || Instant::now() > deadline;
    let head_end = loop {
        if late() {
            return Err((408, "Timed out"));
        }
        let n = stream.read(&mut chunk).map_err(|_| (408, "Timed out"))?;
        if n == 0 {
            return Err((400, "Closed"));
        }
        buf.extend_from_slice(&chunk[..n]);
        if let Some(i) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
            break i;
        }
        if buf.len() > MAX_HEADER {
            return Err((431, "Headers too large"));
        }
    };
    let head = std::str::from_utf8(&buf[..head_end]).map_err(|_| (400, "Bad request"))?;
    let mut lines = head.split("\r\n");
    let mut first = lines.next().unwrap_or("").split(' ');
    let (method, target, version) = (first.next().unwrap_or(""), first.next().unwrap_or(""), first.next().unwrap_or(""));
    if !version.starts_with("HTTP/1.") || !target.starts_with('/') {
        return Err((400, "Bad request"));
    }
    let mut headers = HashMap::new();
    for l in lines {
        let (k, v) = l.split_once(':').ok_or((400, "Bad header"))?;
        if headers.len() >= 64 {
            return Err((431, "Too many headers"));
        }
        let k = k.trim().to_ascii_lowercase();
        // A repeated security header is an attack, not a mistake.
        if headers.insert(k.clone(), v.trim().to_string()).is_some() && matches!(k.as_str(), "host" | "origin" | "authorization" | "content-length") {
            return Err((400, "Repeated header"));
        }
    }
    if headers.contains_key("transfer-encoding") {
        return Err((411, "Send Content-Length"));
    }
    let len: usize = match headers.get("content-length") {
        Some(v) => v.parse().map_err(|_| (400, "Bad Content-Length"))?,
        None => 0,
    };
    if len > MAX_BODY {
        return Err((413, "Body too large (1 MiB at most)"));
    }
    let mut body = buf[head_end + 4..].to_vec();
    body.truncate(len);
    while body.len() < len {
        if late() {
            return Err((408, "Timed out"));
        }
        let n = stream.read(&mut chunk).map_err(|_| (408, "Timed out"))?;
        if n == 0 {
            break;
        }
        body.extend_from_slice(&chunk[..n.min(len - body.len())]);
    }
    let (path, qs) = target.split_once('?').unwrap_or((target, ""));
    let query = qs
        .split('&')
        .filter(|p| !p.is_empty())
        .map(|p| {
            let (k, v) = p.split_once('=').unwrap_or((p, ""));
            (pct_decode(k), pct_decode(v))
        })
        .collect();
    Ok(Request { method: method.to_string(), path: pct_decode(path), query, headers, body })
}

fn respond(mut stream: &TcpStream, code: u16, body: &Value, cors: Option<&str>) -> std::io::Result<()> {
    respond_raw(&mut stream, code, "application/json", &serde_json::to_vec(body).unwrap_or_default(), cors)
}

fn respond_raw(stream: &mut &TcpStream, code: u16, ctype: &str, body: &[u8], cors: Option<&str>) -> std::io::Result<()> {
    let reason = match code {
        200 => "OK",
        201 => "Created",
        204 => "No Content",
        400 => "Bad Request",
        401 => "Unauthorized",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        408 => "Request Timeout",
        411 => "Length Required",
        413 => "Payload Too Large",
        421 => "Misdirected Request",
        423 => "Locked",
        429 => "Too Many Requests",
        431 => "Request Header Fields Too Large",
        503 => "Service Unavailable",
        _ => "Error",
    };
    let cors = cors
        .map(|o| format!("Access-Control-Allow-Origin: {o}\r\nVary: Origin\r\nAccess-Control-Allow-Headers: Authorization, Content-Type\r\nAccess-Control-Allow-Methods: GET, POST, PUT, DELETE\r\n"))
        .unwrap_or_default();
    write!(
        stream,
        "HTTP/1.1 {code} {reason}\r\nContent-Type: {ctype}\r\nContent-Length: {}\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n{cors}Connection: close\r\n\r\n",
        body.len()
    )?;
    stream.write_all(body)?;
    stream.flush()
}

fn audit(root: &Path, token: &str, method: &str, path: &str, code: u16) {
    let p = dir(root).join("audit.jsonl");
    if std::fs::metadata(&p).map(|m| m.len() > 1 << 20).unwrap_or(false) {
        let _ = std::fs::rename(&p, p.with_extension("jsonl.1"));
    }
    let path: String = path.chars().filter(|c| !c.is_control()).take(256).collect();
    let line = json!({"at": utc(now_unix()), "token": token, "method": method, "path": path, "status": code});
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(&p) {
        let _ = writeln!(f, "{line}");
    }
}

fn handle(g: &Gate, mut stream: TcpStream) {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(10)));
    let req = match read_request(&mut stream) {
        Ok(r) => r,
        Err((code, msg)) => {
            let _ = respond(&stream, code, &json!({"error": msg}), None);
            return;
        }
    };
    // DNS rebinding: only loopback names may address us.
    let host_ok = req.headers.get("host").is_some_and(|h| {
        let p = g.port;
        [format!("127.0.0.1:{p}"), format!("localhost:{p}"), format!("[::1]:{p}")].iter().any(|ok| h.eq_ignore_ascii_case(ok))
    });
    if !host_ok {
        let _ = respond(&stream, 421, &json!({"error": "Use http://127.0.0.1 or http://localhost"}), None);
        return;
    }
    // Browsers: refuse any page whose origin was not allowed by name.
    let origin = req.headers.get("origin").cloned();
    let cors = match &origin {
        None if req.headers.get("sec-fetch-site").is_some_and(|s| s == "cross-site" || s == "same-site") => {
            let _ = respond(&stream, 403, &json!({"error": "Cross-site requests are refused"}), None);
            return;
        }
        None => None,
        Some(o) if g.origins.iter().any(|a| a == o) => Some(o.as_str()),
        Some(_) => {
            let _ = respond(&stream, 403, &json!({"error": "This web page's origin is not allowed in PARABOLA Link settings"}), None);
            return;
        }
    };
    if req.method == "OPTIONS" {
        let _ = respond_raw(&mut &stream, 204, "text/plain", b"", cors);
        return;
    }
    if req.path == "/v1/health" {
        let _ = respond(&stream, 200, &json!({"ok": true, "api": 1, "name": "PARABOLA Link"}), cors);
        return;
    }
    // Brute force: 20 bad tokens a minute from one token prefix, or 500 in all, lock that out for a minute.
    let secret = req.headers.get("authorization").and_then(|a| a.strip_prefix("Bearer ")).map(str::trim);
    let fail_key: String = secret.unwrap_or("").chars().take(12).collect();
    {
        let mut f = g.failures.lock().unwrap_or_else(|e| e.into_inner());
        if f.2.elapsed() > Duration::from_secs(60) {
            *f = (HashMap::new(), 0, Instant::now());
        }
        if f.0.get(&fail_key).is_some_and(|&n| n >= 20) || f.1 >= 500 {
            drop(f);
            let _ = respond(&stream, 429, &json!({"error": "Too many bad tokens; wait a minute"}), cors);
            return;
        }
    }
    let Some(token) = secret.and_then(|s| authenticate(&g.root, s)) else {
        {
            let mut f = g.failures.lock().unwrap_or_else(|e| e.into_inner());
            *f.0.entry(fail_key).or_insert(0) += 1;
            f.1 += 1;
        }
        let _ = respond(&stream, 401, &json!({"error": "Send Authorization: Bearer <token> (make one in PARABOLA → Settings → Link)"}), cors);
        return;
    };
    // 10 requests a second, bursts of 40, per token.
    {
        let mut b = g.buckets.lock().unwrap_or_else(|e| e.into_inner());
        let e = b.entry(token.id.clone()).or_insert((40.0, Instant::now()));
        e.0 = (e.0 + e.1.elapsed().as_secs_f64() * 10.0).min(40.0);
        e.1 = Instant::now();
        if e.0 < 1.0 {
            drop(b);
            let _ = respond(&stream, 429, &json!({"error": "Slow down"}), cors);
            return;
        }
        e.0 -= 1.0;
    }
    if !vault_open(&g.root) {
        let _ = respond(&stream, 423, &json!({"error": "The vault is locked; unlock PARABOLA first"}), cors);
        audit(&g.root, &token.id, &req.method, &req.path, 423);
        return;
    }
    touch_token(&g.root, &token.id);
    // A session invite reaches its session and nothing else.
    if token.scopes.iter().any(|s| s == "session") {
        session_route(g, stream, &req, &token, cors);
        return;
    }
    if req.method == "GET" && req.path == "/v1/events" {
        if !token.scopes.iter().any(|s| s == "events") {
            let _ = respond(&stream, 403, &json!({"error": "This token lacks the 'events' scope"}), cors);
            return;
        }
        audit(&g.root, &token.id, &req.method, &req.path, 200);
        let after = req.headers.get("last-event-id").or(req.query.get("after")).and_then(|s| s.parse().ok());
        stream_events(g, stream, cors.map(str::to_string), after);
        return;
    }
    let (code, body) = route(g, &req, &token);
    audit(&g.root, &token.id, &req.method, &req.path, code);
    match body {
        Reply::Json(v) => {
            let _ = respond(&stream, code, &v, cors);
        }
        Reply::Raw(ctype, bytes) => {
            let _ = respond_raw(&mut &stream, code, ctype, &bytes, cors);
        }
    }
}

const MAX_SESSION_STREAMS: usize = 24;

fn session_route(g: &Gate, stream: TcpStream, req: &Request, token: &TokenRecord, cors: Option<&str>) {
    let Some(sid) = token.session_id.as_deref() else {
        let _ = respond(&stream, 403, &json!({"error": "This token is not a session invite"}), cors);
        return;
    };
    let gone = || json!({"error": "This session has ended"});
    let (code, body) = match (req.method.as_str(), req.path.trim_end_matches('/')) {
        ("GET", "/v1/session") => match crate::collab::guest_view(&token.id, sid, g.port) {
            Some(v) => (200, v),
            None => (410, gone()),
        },
        ("GET", "/v1/session/journal") => {
            let after = req.query.get("after").and_then(|x| x.parse().ok()).unwrap_or(0);
            match crate::collab::events_since(sid, after, 2000) {
                Some(e) => (200, json!({"events": e})),
                None => (410, gone()),
            }
        }
        ("GET", "/v1/session/events") => {
            audit(&g.root, &token.id, &req.method, &req.path, 200);
            let after = req.headers.get("last-event-id").or(req.query.get("after")).and_then(|s| s.parse().ok()).unwrap_or(0);
            stream_session(g, stream, cors.map(str::to_string), sid, after);
            return;
        }
        ("POST", "/v1/session/events") => {
            let body: Value = serde_json::from_slice(&req.body).unwrap_or(Value::Null);
            let kind = body.get("type").and_then(Value::as_str).unwrap_or("");
            match crate::collab::guest_publish(&token.id, sid, kind, body.get("data").cloned().unwrap_or(Value::Null)) {
                Ok(e) => (200, json!({"event": e})),
                Err((c, e)) => (c, json!({"error": e})),
            }
        }
        _ => (404, json!({"error": "A session invite reaches only /v1/session, /v1/session/events and /v1/session/journal"})),
    };
    audit(&g.root, &token.id, &req.method, &req.path, code);
    let _ = respond(&stream, code, &body, cors);
}

/// Server-sent session events; ends when the session does.
fn stream_session(g: &Gate, mut stream: TcpStream, cors: Option<String>, sid: &str, after: u64) {
    if g.session_streams.fetch_add(1, Ordering::SeqCst) >= MAX_SESSION_STREAMS {
        g.session_streams.fetch_sub(1, Ordering::SeqCst);
        let _ = respond(&stream, 429, &json!({"error": "Too many people are following this session"}), cors.as_deref());
        return;
    }
    let cors = cors.map(|o| format!("Access-Control-Allow-Origin: {o}\r\nVary: Origin\r\n")).unwrap_or_default();
    let head = format!("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n{cors}Connection: close\r\n\r\nretry: 1000\n\n");
    let mut cursor = after;
    let mut ok = stream.write_all(head.as_bytes()).is_ok();
    let mut beat = Instant::now();
    while ok && !g.stop.load(Ordering::SeqCst) && vault_open(&g.root) {
        let Some(events) = crate::collab::events_since(sid, cursor, 500) else {
            let _ = stream.write_all(b"event: session.end\ndata: {}\n\n");
            break;
        };
        for e in events {
            cursor = e.seq;
            ok &= write!(stream, "id: {}\nevent: {}\ndata: {}\n\n", e.seq, e.kind, serde_json::to_string(&e).unwrap_or_default()).is_ok();
        }
        if beat.elapsed() > Duration::from_secs(15) {
            beat = Instant::now();
            ok &= stream.write_all(b": ping\n\n").is_ok();
        }
        // Pointers should feel live; 50 ms keeps a class of guests cheap.
        std::thread::sleep(Duration::from_millis(50));
    }
    g.session_streams.fetch_sub(1, Ordering::SeqCst);
}

enum Reply {
    Json(Value),
    Raw(&'static str, Vec<u8>),
}

fn err(code: u16, msg: impl Into<String>) -> (u16, Reply) {
    (code, Reply::Json(json!({"error": msg.into()})))
}

fn ok(v: Value) -> (u16, Reply) {
    (200, Reply::Json(v))
}

fn route(g: &Gate, req: &Request, token: &TokenRecord) -> (u16, Reply) {
    let has = |s: &str| token.scopes.iter().any(|x| x == s);
    let root = &g.root;
    let body: Value = if req.body.is_empty() {
        Value::Null
    } else {
        match serde_json::from_slice(&req.body) {
            Ok(v) => v,
            Err(_) if req.path == "/v1/intent" => Value::String(String::from_utf8_lossy(&req.body).into_owned()),
            Err(e) => return err(400, format!("Body is not JSON: {e}")),
        }
    };
    let q = |k: &str| req.query.get(k).map(String::as_str);
    let qtime = |k: &str| q(k).and_then(|s| parse_time(&s.parse::<f64>().map(Value::from).unwrap_or(Value::String(s.into()))));
    let target = || ChartTarget {
        case_id: q("case").map(str::to_string),
        chart_id: q("chart").map(str::to_string),
        jd_ut: q("jd").and_then(|s| s.parse().ok()),
    };
    let list = |k: &str| q(k).map(|s| s.split(',').map(|x| x.trim().to_string()).filter(|x| !x.is_empty()).collect::<Vec<_>>());
    let aspects = || list("aspects").map(|v| v.iter().filter_map(|x| x.parse::<f64>().ok()).collect::<Vec<_>>());
    let segs: Vec<&str> = req.path.trim_matches('/').split('/').collect();
    let need = |s: &str| -> Option<(u16, Reply)> { (!has(s)).then(|| err(403, format!("This token lacks the '{s}' scope"))) };
    let res = |r: Result<Value, String>| match r {
        Ok(v) => ok(v),
        Err(e) => err(400, e),
    };
    match (req.method.as_str(), segs.as_slice()) {
        ("GET", ["v1", "me"]) => ok(json!({"token": token})),
        ("POST", ["v1", "intent"]) => match INTENT_RUNNER.get() {
            Some(run) => match run(&body, &|name| intent_allowed(name, &token.scopes)) {
                Ok(v) => ok(v),
                Err((code, e)) => err(code, e),
            },
            None => err(503, "The intent bus is not running"),
        },
        ("GET", ["v1", "series"]) => need("read").unwrap_or_else(|| ok(json!({"series": list_series(root)}))),
        ("GET", ["v1", "series", name]) => need("read").unwrap_or_else(|| match get_series(root, name, qtime("from"), qtime("to")) {
            Ok(p) if q("format") == Some("csv") => {
                let mut s = String::from("time,unix,value\n");
                for x in p {
                    s.push_str(&format!("{},{},{}\n", utc(x.t), x.t, x.v));
                }
                (200, Reply::Raw("text/csv; charset=utf-8", s.into_bytes()))
            }
            Ok(p) => ok(json!({"name": name, "points": p})),
            Err(e) => err(400, e),
        }),
        ("POST" | "PUT", ["v1", "series", name]) => need("series").unwrap_or_else(|| {
            res(parse_points(&body).and_then(|p| push_series(root, name, p)).map(|(n, f)| json!({"count": n, "fired": f})))
        }),
        ("DELETE", ["v1", "series", name]) => need("series").unwrap_or_else(|| res(delete_series(root, name).map(|d| json!({"deleted": d})))),
        ("GET", ["v1", "transits"]) => need("read").unwrap_or_else(|| {
            let (Some(from), Some(to)) = (qtime("from"), qtime("to")) else { return err(400, "Give from and to") };
            res(transit_events(&target(), unix_to_jd(from), unix_to_jd(to), list("bodies").as_deref(), aspects().as_deref())
                .map(|e| json!({"events": e})))
        }),
        ("GET", ["v1", "correlate"]) => need("read").unwrap_or_else(|| {
            let Some(s) = q("series") else { return err(400, "Give series") };
            let w = q("window_hours").and_then(|x| x.parse().ok()).unwrap_or(72.0);
            res(correlate(root, s, &target(), w, list("bodies").as_deref(), aspects().as_deref()))
        }),
        ("GET", ["v1", "journal"]) => need("events").unwrap_or_else(|| {
            let after = q("after").and_then(|x| x.parse().ok()).unwrap_or(0);
            let limit = q("limit").and_then(|x| x.parse().ok()).unwrap_or(500).min(5000);
            ok(json!({"events": events_since(root, after, limit)}))
        }),
        // Scripts and companion apps add their own events (namespaced, e.g. "session.note").
        ("POST", ["v1", "events"]) => need("events").unwrap_or_else(|| {
            let kind = body.get("type").and_then(Value::as_str).unwrap_or("");
            if !kind.contains('.') || kind.starts_with("alert") || kind.starts_with("series") {
                return err(400, "Custom event types need a namespace such as \"session.note\"");
            }
            res(publish(root, kind, body.get("data").cloned().unwrap_or(Value::Null)).map(|e| json!({"event": e})))
        }),
        ("GET", ["v1", "rules"]) => need("read").unwrap_or_else(|| ok(json!({"rules": list_rules(root)}))),
        ("POST" | "PUT", ["v1", "rules"]) => need("rules").unwrap_or_else(|| {
            res(serde_json::from_value::<LinkRule>(body.clone()).map_err(|e| e.to_string()).and_then(|r| save_rule(root, r)).map(|r| json!({"rule": r})))
        }),
        ("DELETE", ["v1", "rules", id]) => need("rules").unwrap_or_else(|| res(delete_rule(root, id).map(|d| json!({"deleted": d})))),
        ("GET", ["v1", "alerts"]) => need("read").unwrap_or_else(|| {
            let a = list_alerts(root);
            if q("format") == Some("ics") {
                (200, Reply::Raw("text/calendar; charset=utf-8", alerts_ics(&a).into_bytes()))
            } else {
                ok(json!({"alerts": a}))
            }
        }),
        (_, ["v1", ..]) => err(404, "No such endpoint; see GET /v1/health and docs/LINK_API.md"),
        _ => err(404, "Not found"),
    }
}

fn ics_escape(s: &str) -> String {
    s.replace('\\', "\\\\").replace(';', "\\;").replace(',', "\\,").replace(['\r', '\n'], " ")
}

/// Fired alerts as an iCalendar feed.
pub fn alerts_ics(alerts: &[LinkAlert]) -> String {
    let mut s = String::from("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//PARABOLA//Link//EN\r\n");
    for a in alerts {
        let dt = chrono::DateTime::from_timestamp(a.at_unix as i64, 0).map(|d| d.format("%Y%m%dT%H%M%SZ").to_string()).unwrap_or_default();
        s.push_str(&format!(
            "BEGIN:VEVENT\r\nUID:{}@parabola.link\r\nDTSTAMP:{dt}\r\nDTSTART:{dt}\r\nSUMMARY:{}\r\nDESCRIPTION:{}\r\nEND:VEVENT\r\n",
            ics_escape(&a.id),
            ics_escape(&a.title),
            ics_escape(&a.body)
        ));
    }
    s.push_str("END:VCALENDAR\r\n");
    s
}

/// Server-sent events from the journal: `id:` is the sequence number, so a
/// client that reconnects with Last-Event-ID (or `?after=`) misses nothing.
fn stream_events(g: &Gate, mut stream: TcpStream, cors: Option<String>, after: Option<u64>) {
    if g.streams.fetch_add(1, Ordering::SeqCst) >= MAX_STREAMS {
        g.streams.fetch_sub(1, Ordering::SeqCst);
        let _ = respond(&stream, 429, &json!({"error": "Too many open event streams"}), cors.as_deref());
        return;
    }
    let cors = cors.map(|o| format!("Access-Control-Allow-Origin: {o}\r\nVary: Origin\r\n")).unwrap_or_default();
    let head = format!("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n{cors}Connection: close\r\n\r\nretry: 2000\n\n");
    let mut cursor = after.unwrap_or_else(|| last_seq(&g.root));
    let mut ok = stream.write_all(head.as_bytes()).is_ok();
    let mut beat = Instant::now();
    while ok && !g.stop.load(Ordering::SeqCst) {
        if !vault_open(&g.root) {
            break;
        }
        for e in events_since(&g.root, cursor, 500) {
            cursor = e.seq;
            ok &= write!(stream, "id: {}\nevent: {}\ndata: {}\n\n", e.seq, e.kind, serde_json::to_string(&e).unwrap_or_default()).is_ok();
        }
        if beat.elapsed() > Duration::from_secs(15) {
            beat = Instant::now();
            ok &= stream.write_all(b": ping\n\n").is_ok();
        }
        std::thread::sleep(Duration::from_millis(250));
    }
    g.streams.fetch_sub(1, Ordering::SeqCst);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn root(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("parabola_link_{tag}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    // Bitcoin's genesis block: 2009-01-03 18:15:05 UTC.
    const GENESIS_JD: f64 = 2_454_835.260_474;

    #[test]
    fn tokens_are_hashed_scoped_and_revocable() {
        let r = root("tok");
        let (rec, secret) = create_token(&r, "btc script", &["series".into(), "read".into()], None).unwrap();
        assert!(secret.starts_with("plk_") && secret.len() == 68);
        let disk = std::fs::read_to_string(tokens_path(&r)).unwrap();
        assert!(!disk.contains(&secret), "secret must not be stored");
        assert_eq!(authenticate(&r, &secret).unwrap().id, rec.id);
        // Change the last hex digit (a fixed "0" matched the real secret 1 time in 16).
        let wrong = if secret.ends_with('0') { '1' } else { '0' };
        assert!(authenticate(&r, &format!("{}{wrong}", &secret[..67])).is_none());
        assert!(create_token(&r, "x", &["root".into()], None).is_err());
        assert!(revoke_token(&r, &rec.id).unwrap());
        assert!(authenticate(&r, &secret).is_none());
    }

    #[test]
    fn scopes_gate_commands() {
        let read = vec!["read".to_string()];
        let all = vec!["intents".to_string()];
        assert!(intent_allowed("GetCase", &read));
        assert!(intent_allowed("GetCurrentSky", &all), "the docs' sky example");
        assert!(!intent_allowed("DeleteCase", &read));
        assert!(intent_allowed("GetChartPlanets", &all));
        // Writes, secrets and look-alike names are refused even with the broad scope.
        for no in ["DeleteCase", "ChangeVaultPassphrase", "GetChartPlanetsAndWriteFile", "Get", "Link", "RunParabolaScript", "ping"] {
            assert!(!intent_allowed(no, &all), "{no}");
        }
        for never in ["UnlockVault", "LinkCreateToken", "ExportShareBundleFile", "Shutdown", "DecodeQrImage", "DecodeChartCode", "SetKeymap"] {
            assert!(!intent_allowed(never, &all), "{never}");
        }
    }

    #[test]
    fn points_parse_in_every_shape() {
        let a = parse_points(&json!([[1_700_000_000, 42000.5], {"time": "2024-01-01T00:00:00Z", "price": "43000"}, {"t": 1_700_000_000_000u64, "v": 1}])).unwrap();
        assert_eq!(a.len(), 3);
        assert_eq!(a[1].t, 1_704_067_200.0);
        assert_eq!(a[2].t, 1_700_000_000.0);
        assert!(parse_points(&json!([[1, "NaN"]])).is_err());
        assert!(series_name("../etc").is_err());
    }

    #[test]
    fn transits_to_the_bitcoin_chart_are_found() {
        let t = ChartTarget { jd_ut: Some(GENESIS_JD), ..Default::default() };
        // Saturn returns to its genesis place (~19° Virgo) about 29.5 years on; in
        // a two-year window we must at least see Sun conjunct natal Sun once a year.
        let ev = transit_events(&t, GENESIS_JD + 365.0, GENESIS_JD + 365.0 * 3.0, Some(&["Sun".into()]), Some(&[0.0])).unwrap();
        let solar: Vec<_> = ev.iter().filter(|e| e.natal == "Sun").collect();
        assert_eq!(solar.len(), 2, "{ev:?}");
        // Each solar return lands near 3 January.
        assert!(solar.iter().all(|e| e.utc.contains("-01-0")), "{solar:?}");
    }

    #[test]
    fn rules_fire_once_per_cooldown_and_correlation_reports() {
        let r = root("rules");
        let rule = LinkRule {
            id: String::new(),
            name: "BTC jumped".into(),
            series: Some("BTC".into()),
            condition: RuleCondition::ChangePct { pct: 5.0, hours: 48.0 },
            chart: None,
            near_transit_hours: None,
            cooldown_hours: 24.0,
            enabled: true,
            last_fired_unix: None,
        };
        save_rule(&r, rule).unwrap();
        let now = now_unix();
        let (_, fired) = push_series(&r, "btc", vec![Point { t: now - 7200.0, v: 100.0 }]).unwrap();
        assert!(fired.is_empty());
        let (n, fired) = push_series(&r, "btc", vec![Point { t: now, v: 107.0 }]).unwrap();
        assert_eq!((n, fired.len()), (2, 1));
        assert!(fired[0].body.contains("+7.0%"), "{}", fired[0].body);
        let (_, again) = push_series(&r, "btc", vec![Point { t: now + 60.0, v: 120.0 }]).unwrap();
        assert!(again.is_empty(), "cooldown");
        assert!(alerts_ics(&list_alerts(&r)).contains("SUMMARY:BTC jumped"));

        // A year of daily prices; correlation must report on every day and transit.
        let start = jd_to_unix(GENESIS_JD + 400.0);
        let pts: Vec<Point> = (0..365).map(|d| Point { t: start + d as f64 * 86_400.0, v: 100.0 + (d as f64 * 0.3).sin() * 5.0 }).collect();
        push_series(&r, "sine", pts).unwrap();
        let t = ChartTarget { jd_ut: Some(GENESIS_JD), ..Default::default() };
        let rep = correlate(&r, "sine", &t, 48.0, Some(&["Sun".into(), "Mars".into()]), None).unwrap();
        assert!(rep["transitsMeasured"].as_u64().unwrap() > 5, "{rep}");
        assert!(rep["daysMeasured"].as_u64().unwrap() > 300);
        assert!(rep["ratio"].as_f64().is_some());
    }

    #[test]
    fn journal_numbers_events_and_resumes() {
        let r = root("journal");
        let a = publish(&r, "session.chart", json!({"jd": 2451545.0})).unwrap();
        push_series(&r, "btc", vec![Point { t: 1.7e9, v: 1.0 }]).unwrap();
        let b = publish(&r, "session.note", json!({"text": "Mars hits the Ascendant"})).unwrap();
        assert_eq!((a.seq, b.seq), (1, 3));
        let after_a: Vec<String> = events_since(&r, a.seq, 10).into_iter().map(|e| e.kind).collect();
        assert_eq!(after_a, ["series", "session.note"]);
        assert!(publish(&r, "bad type!", Value::Null).is_err());
    }

    fn http(port: u16, raw: &str) -> (u16, String) {
        let mut s = TcpStream::connect(("127.0.0.1", port)).unwrap();
        s.write_all(raw.as_bytes()).unwrap();
        let mut out = String::new();
        let _ = s.read_to_string(&mut out);
        let code = out.get(9..12).and_then(|c| c.parse().ok()).unwrap_or(0);
        (code, out)
    }

    #[test]
    fn gateway_refuses_strangers_and_serves_tokens() {
        let r = root("http");
        let (_, secret) = create_token(&r, "t", &["read".into(), "series".into()], None).unwrap();
        let port = start_on(r.clone(), 0, vec!["http://localhost:5173".into()]).unwrap();
        let h = format!("127.0.0.1:{port}");
        assert_eq!(http(port, &format!("GET /v1/health HTTP/1.1\r\nHost: {h}\r\n\r\n")).0, 200);
        // DNS rebinding.
        assert_eq!(http(port, "GET /v1/health HTTP/1.1\r\nHost: evil.example:80\r\n\r\n").0, 421);
        // A web page we did not allow.
        assert_eq!(http(port, &format!("GET /v1/series HTTP/1.1\r\nHost: {h}\r\nOrigin: https://evil.example\r\nAuthorization: Bearer {secret}\r\n\r\n")).0, 403);
        // No token, bad token.
        assert_eq!(http(port, &format!("GET /v1/series HTTP/1.1\r\nHost: {h}\r\n\r\n")).0, 401);
        assert_eq!(http(port, &format!("GET /v1/series HTTP/1.1\r\nHost: {h}\r\nAuthorization: Bearer plk_{}\r\n\r\n", "0".repeat(64))).0, 401);
        // Push, read back as CSV from an allowed page.
        let body = r#"[[1700000000, 37000], [1700086400, 37500]]"#;
        let (c, out) = http(port, &format!("POST /v1/series/btc HTTP/1.1\r\nHost: {h}\r\nAuthorization: Bearer {secret}\r\nContent-Length: {}\r\n\r\n{body}", body.len()));
        assert_eq!(c, 200, "{out}");
        let (c, out) = http(port, &format!("GET /v1/series/btc?format=csv HTTP/1.1\r\nHost: {h}\r\nOrigin: http://localhost:5173\r\nAuthorization: Bearer {secret}\r\n\r\n"));
        assert_eq!(c, 200);
        assert!(out.contains("Access-Control-Allow-Origin: http://localhost:5173") && out.contains(",37500\n"), "{out}");
        // Scope: read+series cannot write rules or run write commands, nor any vault command.
        let rule = r#"{"name":"x","series":"btc","condition":{"kind":"above","value":1}}"#;
        assert_eq!(http(port, &format!("POST /v1/rules HTTP/1.1\r\nHost: {h}\r\nAuthorization: Bearer {secret}\r\nContent-Length: {}\r\n\r\n{rule}", rule.len())).0, 403);
        // /v1/intent is tested in intent::bus_tests, which can register the runner.
        // Oversized and smuggled bodies.
        assert_eq!(http(port, &format!("POST /v1/series/btc HTTP/1.1\r\nHost: {h}\r\nContent-Length: 99999999\r\n\r\n")).0, 413);
        assert_eq!(http(port, &format!("POST /v1/series/btc HTTP/1.1\r\nHost: {h}\r\nTransfer-Encoding: chunked\r\n\r\n")).0, 411);
        assert_eq!(http(port, &format!("GET /v1/health HTTP/1.1\r\nHost: {h}\r\nHost: evil.example\r\n\r\n")).0, 400);
        // The audit log records who did what, never the secret.
        let log = std::fs::read_to_string(dir(&r).join("audit.jsonl")).unwrap();
        assert!(log.contains("/v1/series/btc") && !log.contains(&secret));
    }
}
