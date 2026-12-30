use serde::{Deserialize, Serialize};

fn default_city_limit() -> usize {
    20
}

fn default_varga_window_days() -> f64 {
    365.0
}

fn default_person_cat() -> String {
    "person".to_string()
}

fn default_hsys_str() -> String {
    "W".to_string()
}

fn default_placidus() -> String {
    "P".to_string()
}

fn default_true() -> bool {
    true
}

fn default_almanac_limit() -> usize {
    10
}

fn default_comet_window_days() -> f64 {
    365.0
}

fn default_parade_planets() -> u32 {
    4
}

fn default_milky_way_limit() -> usize {
    12
}

/// Commands represent deterministic requests that mutate state or return a specific response.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub enum Command {
    /// Request to open a chart for computation or display.
    OpenChart { name: String, datetime: String },

    /// Request to fetch the current cached transits/now sky.
    GetCurrentSky,

    /// Request to subscribe to broadcasted events. (IPC connection remains open)
    SubscribeEvents,

    /// Request to get the backend diagnostics and metrics.
    GetDiagnostics,

    /// Request the daemon's flight recorder: a bounded history of recent
    /// operations (intents dispatched, chart/house computations, etc.) for
    /// debugging and self-repair.
    GetFlightRecord,

    /// Request to completely shut down the daemon.
    Shutdown,

    /// Health check / Ping
    Ping,

    // ── Core queries ────────────────────────────────────────────────────
    // Every PARABOLA computation should be reachable as an intent — not
    // just via direct FFI — so the GUI, CLI, and scripts/plugins can all
    // drive the same core through one uniform surface (see AGENTS.md).
    /// Resolves a local calendar date/time at a named location (e.g.
    /// "1998-05-12 05:00" in "Fairfax, VA") into a true UT Julian Day +
    /// coordinates, using the location's real IANA timezone.
    ResolveLocalDateTime {
        year: i32,
        month: u32,
        day: u32,
        hour: u32,
        minute: u32,
        second: u32,
        location_name: String,
    },

    /// Ecliptic lon/lat/distance of `body_ids` at `jd_ut`.
    GetChartPlanets {
        jd_ut: f64,
        #[serde(default)]
        body_ids: Vec<i32>,
    },

    /// House cusps + angles (ASC/MC/...) for a JD/location/house-system.
    GetChartHouses {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        hsys: String,
    },

    /// Full mathematical chart analysis: planets (with speed, RA/Dec, OOB,
    /// retrograde, house, essential dignity), houses & angles, sect, all 7
    /// Hermetic Lots, aspects (with applying/separating), and midpoints.
    GetChartAnalysis {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        options: Option<crate::ui_theme::DefaultChartSettings>,
    },

    /// Graphical Vedic Divisional Chart (`D1`–`D150`) returned as a full chart
    /// analysis with projected cusps, longitudes, dignities & divisional aspects.
    GetVargaChart {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        options: Option<crate::ui_theme::DefaultChartSettings>,
        division: crate::vedic::varga::VargaDivision,
        #[serde(default)]
        conventions: Option<crate::vedic::varga::VargaConventions>,
    },

    /// Transits projected onto a stored case chart's natal varga (divisional)
    /// chart: whole-sign houses from the varga lagna, conjunctions with the
    /// varga lagna and its lord, and exact ingress times into the varga
    /// lagna / 7th / 10th signs inside the scan window. Modern practice —
    /// see `kb://transits/transits-to-varga-charts`.
    TransitVargaOverlay {
        case_id: String,
        chart_id: String,
        /// Division code, e.g. `"D9"` or `"D10"`.
        varga: String,
        /// The transit moment, Julian Day UT.
        date: f64,
        /// Ingress scan window in days after `date`.
        #[serde(default = "default_varga_window_days")]
        window_days: f64,
    },

    /// Looks up a city by name (exact, case-insensitive) in the bundled
    /// cities500 database.
    GetCityCoordinates { name: String },

    /// Searches the bundled cities database ranked by exact/prefix/substring,
    /// region hints, and log10(population).
    SearchCities {
        query: String,
        #[serde(default = "default_city_limit")]
        limit: usize,
    },

    /// Finds the next (or previous, if `!forward`) time `planet_id` (an SE
    /// planet ID) crosses `target_lon` within `[jd_start, jd_end]`.
    FindPlanetIngress {
        jd_start: f64,
        jd_end: f64,
        planet_id: i32,
        target_lon: f64,
        forward: bool,
    },

    /// Zodiacal Releasing L1 (major) and L2 (sub) periods from any of the
    /// 7 Hermetic Lots (`lot_index` 0..=6; if `None`, falls back to
    /// `if use_spirit { 1 } else { 0 }`).
    GetZrPeriods {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        hsys: String,
        span_years: f64,
        #[serde(default)]
        use_spirit: bool,
        #[serde(default)]
        lot_index: Option<u8>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },

    /// The level-`level` subperiods of a *single* ZR period (levels 2..=8).
    GetZrSubperiods {
        parent_start_jd: f64,
        parent_end_jd: f64,
        parent_sign: String,
        level: u8,
    },

    /// Lists every body PARABOLA has a built-in name for, plus the default set.
    GetBodyRegistry,
    /// Built-in and custom body categories; `body_ids` (e.g. the current
    /// selection) adds its midpoints and asteroids to the built-in families.
    ListBodyCategories {
        #[serde(default)]
        body_ids: Vec<i32>,
    },
    /// Creates (no `id`) or edits a custom category: rename, replace
    /// members, or sort bodies into (`add`) and out of (`remove`) it.
    SaveBodyCategory(crate::body_categories::CategoryEdit),
    DeleteBodyCategory {
        id: String,
    },
    /// A selection after showing (`add`), hiding (`remove`), toggling or
    /// isolating (`only`) a category; any body can be re-added afterwards.
    ApplyBodyCategory {
        id: String,
        #[serde(default)]
        mode: crate::body_categories::CategoryMode,
        #[serde(default)]
        body_ids: Vec<i32>,
    },

    /// Lists all supported house systems, sidereal ayanamsas, Hermetic lots,
    /// and tracked bodies dynamically from the Rust core.
    GetSystemCatalog,

    /// Sign, house, nakshatra, varga and Egyptian-bound tables for the UI.
    GetZodiacCatalog,
    /// Tropical longitudes where the 28 star-based lunar mansions begin at a moment.
    GetLunarMansionStars { jd_ut: f64 },

    /// Astrocartography crossings for the chart at `jd_ut`.
    GetAcgLines {
        jd_ut: f64,
        max_orb_deg: f64,
        #[serde(default)]
        body_ids: Vec<i32>,
    },

    /// Astrocartography world curves (MC/IC/ASC/DSC polylines) and geocoded
    /// city hits for interactive map rendering.
    GetAcgMapData {
        jd_ut: f64,
        max_orb_deg: f64,
        #[serde(default)]
        body_ids: Vec<i32>,
    },
    /// Closed-form spherical Astrocartography Paran crossings & latitude-band cities.
    GetAcgParans {
        jd_ut: f64,
        #[serde(default)]
        body_ids: Vec<i32>,
    },
    /// Structured Astrocartography astronomical + astrological explainer with KB link stub.
    ExplainAcgFeature {
        topic: String,
        #[serde(default)]
        planet_a: Option<String>,
        #[serde(default)]
        angle_a: Option<String>,
        #[serde(default)]
        planet_b: Option<String>,
        #[serde(default)]
        angle_b: Option<String>,
        #[serde(default)]
        lat_deg: Option<f64>,
    },

    /// New/Full Moons and eclipses within `days_before`/`days_after` of
    /// `jd_center` (each clamped to 400 days).
    GetLunations {
        jd_center: f64,
        days_before: f64,
        days_after: f64,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },

    /// Lunation forensics around `jd_event`: timeline events, prenatal
    /// syzygy, cycle New/Full, previous eclipse on axis, Moon phase, and
    /// Void-of-Course status.
    GetLunationContext {
        jd_event: f64,
        days_before: f64,
        days_after: f64,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },

    // ── Investigative Multi-Item Case Vault ─────────────────────────────
    ListCases,
    GetCase { case_id: String },
    /// Finds a saved case by id, title or chart label, as the user would say
    /// it ("Noah Kahan", "Ana", "Declaration of Independence").
    FindCase { query: String },
    CreateCase {
        title: String,
        #[serde(default = "default_person_cat")]
        category: String,
        #[serde(default)]
        summary: String,
        #[serde(default)]
        tags: Vec<String>,
        #[serde(default)]
        subject_pronouns: Option<String>,
        #[serde(default)]
        initial_chart: Option<crate::cases::CaseChartInput>,
    },
    UpdateCaseMeta {
        case_id: String,
        #[serde(default)]
        title: Option<String>,
        #[serde(default)]
        category: Option<String>,
        #[serde(default)]
        summary: Option<String>,
        #[serde(default)]
        tags: Option<Vec<String>>,
        #[serde(default)]
        primary_chart_id: Option<String>,
    },
    DeleteCase { case_id: String },
    UpsertCaseChart {
        case_id: String,
        chart: crate::cases::CaseChartInput,
    },
    DeleteCaseChart {
        case_id: String,
        chart_id: String,
    },
    UpsertCaseNote {
        case_id: String,
        #[serde(default)]
        note_id: Option<String>,
        title: String,
        content: String,
        #[serde(default)]
        linked_chart_id: Option<String>,
        #[serde(default)]
        pinned: bool,
    },
    DeleteCaseNote {
        case_id: String,
        note_id: String,
    },
    /// Replaces a case's family tree (parent / partner / sibling links between its charts).
    SetCaseFamilyLinks {
        case_id: String,
        links: Vec<crate::cases::FamilyLink>,
    },
    /// Generations and placements repeating down a case's family tree.
    GetCaseFamilyPatterns {
        case_id: String,
    },
    UpsertCaseSheet {
        case_id: String,
        #[serde(default)]
        sheet_id: Option<String>,
        title: String,
        #[serde(default)]
        columns: Vec<String>,
        #[serde(default)]
        rows: Vec<Vec<String>>,
        #[serde(default)]
        source: Option<crate::cases::SheetSource>,
    },
    DeleteCaseSheet {
        case_id: String,
        sheet_id: String,
    },
    /// One row per case chart with the requested fields (not saved).
    BuildCaseChartSheet {
        case_id: String,
        fields: Vec<String>,
    },
    SaveCaseZrPage {
        case_id: String,
        #[serde(default)]
        zr_id: Option<String>,
        title: String,
        chart_id: String,
        lot_index: u8,
        lot_name: String,
        span_years: f64,
        #[serde(default)]
        expanded_keys: Vec<String>,
        #[serde(default)]
        notes: String,
    },
    DeleteCaseZrPage {
        case_id: String,
        zr_id: String,
    },
    AttachCaseMedia {
        case_id: String,
        source_path: String,
        #[serde(default)]
        caption: String,
        #[serde(default)]
        display_name: Option<String>,
    },
    DeleteCaseMedia {
        case_id: String,
        media_id: String,
    },
    CompareCharts {
        query_a: crate::sparse::SparseChartQuery,
        query_b: crate::sparse::SparseChartQuery,
    },

    // ── Sparse-Data Charts & Annual Ephemeris Breakdown ─────────────────
    GetSparseChart {
        query: crate::sparse::SparseChartQuery,
    },
    GetYearEphemeris {
        year: i32,
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },

    // ── PARABOLA Planetarium ────────────────────────────────────────────
    GetPlanetariumFrame {
        jd_ut: f64,
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
        #[serde(default = "default_hsys_str")]
        hsys: String,
        #[serde(default)]
        body_ids: Vec<i32>,
    },

    /// The ecliptic sky band for Actual-Sky mode: each body's IAU constellation, plus
    /// stars, boundaries, labels and figures to draw. Refused until the mode is unlocked.
    GetActualSkyFrame {
        jd_ut: f64,
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
        #[serde(default)]
        topocentric: bool,
        #[serde(default)]
        body_ids: Option<Vec<i32>>,
        #[serde(default)]
        band_deg: Option<f64>,
        #[serde(default)]
        bodies_only: bool,
    },

    /// Historical comet / guest-star events from guest-stars.csv that fall
    /// within `window_days` of `jd_ut`, flagged with nighttime visibility at
    /// `(lat, lon)`.
    GetCometEvents {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_comet_window_days")]
        window_days: f64,
    },

    /// Planting-by-the-signs almanac: one page per local day from `start` ("YYYY-MM-DD")
    /// in the IANA time zone `tz`. `sidereal_ayanamsa` gives sidereal Moon signs.
    GetAlmanac {
        start: String,
        days: u32,
        tz: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
    },
    /// The almanac's "best days" for one job (see `almanac::JOBS`), best first.
    FindAlmanacBestDays {
        job: String,
        start: String,
        days: u32,
        tz: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default = "default_almanac_limit")]
        limit: usize,
    },
    /// Barbault's planetary cyclic index (sum of the ten Jupiter..Pluto pair
    /// angles) at `jd_ut` with its pair breakdown, plus a series with turning
    /// points from `start_jd` to `end_jd` every `step_days` when all three are set.
    GetCyclicIndex {
        jd_ut: f64,
        #[serde(default)]
        start_jd: Option<f64>,
        #[serde(default)]
        end_jd: Option<f64>,
        #[serde(default)]
        step_days: Option<f64>,
        /// Half-width of the turning-point window; default five years.
        #[serde(default)]
        extremum_window_days: Option<f64>,
    },

    /// Human Design bodygraph for a birth moment. Refused until the lens is unlocked.
    GetHumanDesignChart { jd_ut: f64 },
    /// Numerology lens (hidden experiment): numbers for a birth date and optional typed name.
    ComputeNumerology {
        year: i32,
        #[serde(default)]
        month: Option<u32>,
        #[serde(default)]
        day: Option<u32>,
        tradition: String,
        #[serde(default)]
        name: Option<String>,
    },
    /// Saves (recomputed from the chart's own date) or removes (`profile: null`) a chart's numerology.
    SetChartNumerology {
        case_id: String,
        chart_id: String,
        #[serde(default)]
        profile: Option<crate::numerology::NumerologyProfile>,
    },

    // ── Portable QR Sharing & Decoding ──────────────────────────────────
    EncodeChartShareQr {
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        chart: Option<crate::cases::CaseChartInput>,
    },
    /// A Chart Code for a saved chart, or for raw chart data.
    EncodeChartCode {
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        data: Option<crate::chart_code::ChartCodeData>,
        #[serde(default)]
        dark: bool,
        #[serde(default)]
        caption: Option<String>,
    },
    /// Reads a Chart Code from a photo or screenshot.
    DecodeChartCode {
        image_path: String,
    },
    EncodeCaseShareQr {
        case_id: String,
        #[serde(default = "default_true")]
        include_notes: bool,
        #[serde(default = "default_true")]
        include_zr: bool,
    },
    EncodeTextQr {
        text: String,
    },
    DecodeQrImage {
        image_path: String,
    },
    InspectSharePayload {
        payloads: Vec<String>,
    },
    ImportSharePayload {
        payloads: Vec<String>,
        #[serde(default)]
        target_case_id: Option<String>,
    },
    GetQrThemes,
    RenderShareQrPng {
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        chart: Option<crate::cases::CaseChartInput>,
        #[serde(default = "default_true")]
        include_notes: bool,
        #[serde(default = "default_true")]
        include_zr: bool,
        #[serde(default)]
        frame_index: usize,
        #[serde(default)]
        theme_id: Option<String>,
        output_path: String,
    },

    // ── Quick Share / AirDrop (.parabola) & Wide-Display Cast Stage ─────
    ExportShareBundleFile {
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        chart: Option<crate::cases::CaseChartInput>,
        #[serde(default = "default_true")]
        include_notes: bool,
        #[serde(default = "default_true")]
        include_zr: bool,
        /// Carry chart photos (bundles only; QR can't hold images).
        #[serde(default = "default_true")]
        include_photos: bool,
        output_path: String,
    },
    InspectShareBundleFile {
        file_path: String,
    },
    ImportShareBundleFile {
        file_path: String,
        #[serde(default)]
        target_case_id: Option<String>,
    },
    GetCastStageState,
    UpdateCastStageState {
        patch: serde_json::Value,
    },
    ApplyCastRemoteAction {
        action: String,
        #[serde(default)]
        delta_days: Option<f64>,
        #[serde(default)]
        delta_x: Option<f64>,
        #[serde(default)]
        delta_y: Option<f64>,
        #[serde(default)]
        zoom_factor: Option<f64>,
        #[serde(default)]
        view_mode: Option<String>,
        #[serde(default)]
        planet_index: Option<usize>,
    },
    GetEphemerisStatus,
    MountEphemerisBlob {
        file_path: String,
    },
    /// The optional full MPCORB asteroid catalogue (downloadable content).
    GetAsteroidCatalogStatus,
    /// Sample rate, channels, duration and a min/max waveform of an audio file.
    ProbeAudio {
        path: String,
        #[serde(default = "default_audio_buckets")]
        buckets: usize,
    },
    /// Renders an audio edit (clips, fades, gain, tones, overlays) to a file.
    RenderAudio {
        project: crate::audio_edit::AudioProject,
        output_path: String,
    },
    /// Sun altitude, twilight phase, rise/set and dawn/dusk times, and lots under
    /// both sects, for a chart cast near the horizon.
    GetTwilightReport {
        jd_ut: f64,
        lat: f64,
        lon: f64,
    },
    /// Stations, ingresses, new / full Moons, eclipses, heliacal events and occultations between two dates.
    GetSkyEvents {
        jd_start: f64,
        jd_end: f64,
        /// "station", "ingress", "lunation", "moon_ingress"; empty = all but Moon ingresses.
        #[serde(default)]
        kinds: Vec<String>,
        /// Observer; heliacal events, occultations and local eclipse visibility need it.
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
        #[serde(default)]
        alt_m: Option<f64>,
    },
    /// One night at a place: Sun and Moon times, the truly dark window, the Milky Way core and
    /// the planets that are up (the night containing `jd_ut`, from local noon to local noon).
    GetNightSky {
        jd_ut: f64,
        lat: f64,
        lon: f64,
    },
    /// Everything worth going out for between two dates at a place: planet parades, meteor
    /// showers, Milky Way nights, new-moon weekends, local eclipses, occultations, lunations.
    GetStargazingOutlook {
        jd_start: f64,
        jd_end: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_parade_planets")]
        min_planets: u32,
        /// Empty = all kinds.
        #[serde(default)]
        kinds: Vec<String>,
    },
    /// Evenings and mornings with at least `min_planets` bright planets up together.
    FindPlanetParades {
        jd_start: f64,
        jd_end: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_parade_planets")]
        min_planets: u32,
        #[serde(default)]
        include_moon: bool,
    },
    /// The year's major meteor showers at a place, with radiant height and Moon interference.
    GetMeteorShowers {
        year: i32,
        lat: f64,
        lon: f64,
    },
    /// The best Milky Way core nights between two dates, best first.
    GetMilkyWaySeason {
        jd_start: f64,
        jd_end: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_milky_way_limit")]
        limit: usize,
    },
    /// Verifies and installs the shards the app downloaded into the status's `stagingDir`.
    InstallAsteroidCatalog,
    RemoveAsteroidCatalog,
    GetSupportLinks,

    // ── Advanced Sidereal Engine (Laminar One) ──────────────────────────
    GetSiderealCatalog {
        #[serde(default)]
        ayanamsha: Option<String>,
    },
    InspectSiderealAyanamsha {
        key: String,
        #[serde(default)]
        jd_ut: Option<f64>,
        #[serde(default)]
        config: Option<laminar_one::sidereal::SiderealConfig>,
    },
    CompareSiderealConfigs {
        jd_ut: f64,
        #[serde(default)]
        configs: Vec<laminar_one::sidereal::SiderealConfig>,
        #[serde(default)]
        specs: Vec<String>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default)]
        sweep_start_year: Option<f64>,
        #[serde(default)]
        sweep_end_year: Option<f64>,
        #[serde(default)]
        sweep_steps: Option<usize>,
    },
    GetSiderealDiagnostics {
        jd_ut: f64,
        config: laminar_one::sidereal::SiderealConfig,
    },
    RunSiderealBenchmark,
    ListSiderealPresets,
    SaveSiderealPreset {
        preset: laminar_one::sidereal::SiderealPresetEntry,
    },
    DeleteSiderealPreset {
        id: String,
    },

    // ── Internal Headless Media Production Pipeline ─────────────────────
    ProbeMediaCapabilities,
    StartMediaSession {
        config: crate::media_production::MediaSessionConfig,
    },
    StepMediaClock {
        session_id: String,
        frames: i64,
    },
    SeekMediaClock {
        session_id: String,
        #[serde(default)]
        timestamp_sec: Option<f64>,
        #[serde(default)]
        frame_index: Option<u64>,
    },
    SetMediaPlaybackState {
        session_id: String,
        paused: bool,
        #[serde(default)]
        frame_rate: Option<crate::media_production::FrameRate>,
    },
    UpsertMediaOverlay {
        session_id: String,
        overlay: crate::media_production::MediaOverlaySpec,
    },
    RemoveMediaOverlay {
        session_id: String,
        overlay_id: String,
    },
    UpdateMediaScene {
        session_id: String,
        patch: crate::media_production::MediaScenePatch,
    },
    StopMediaSession {
        session_id: String,
    },
    RenderMediaProduction {
        spec: crate::media_production::MediaProductionSpec,
    },
    /// Motion Studio script → MediaProductionSpec (errors name the line).
    CompileMotionScript {
        source: String,
        options: crate::motion_script::MotionCompileOptions,
    },
    RunMediaFeasibilitySuite {
        options: crate::media_production::MediaBenchmarkOptions,
    },
    RunMediaDeterminismSuite {
        #[serde(default)]
        surface: Option<crate::media_production::RenderSurfaceMode>,
    },
    // ── Celestial Pattern Search, Moon-Phase Split, Alerts & Knowledgebase ──
    FindCelestialPatterns {
        query: crate::patterns::CelestialPatternQuery,
    },
    BuildPresetPatternQuery {
        preset_key: String,
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        reference_jd_ut: Option<f64>,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },
    ExtractChartPattern {
        jd_ut: f64,
        #[serde(default = "default_pattern_extract_mode")]
        mode: String,
        #[serde(default = "default_pattern_max_clauses")]
        max_clauses: usize,
        #[serde(default = "default_pattern_orb")]
        orb_deg: f64,
        #[serde(default)]
        include_moon: bool,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },
    EvaluatePatternAlerts {
        #[serde(default = "default_alert_lookahead_days")]
        lookahead_days: f64,
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default = "default_true_flag")]
        include_natal_returns: bool,
        #[serde(default)]
        reference_jd_ut: Option<f64>,
    },
    ListPatternWatches,
    SavePatternWatch {
        watch: crate::patterns::PatternWatchRule,
    },
    DeletePatternWatch {
        id: String,
    },
    ListKnowledgeArticles {
        #[serde(default)]
        category: Option<String>,
        #[serde(default)]
        search: Option<String>,
        #[serde(default)]
        lenses: Option<Vec<String>>,
        #[serde(default)]
        tag: Option<String>,
        #[serde(default)]
        lang: Option<String>,
    },
    /// The one best next step from what is in view (the suggestion spot, F9).
    /// `focus` is a node: `body:venus`, `house:7`, `sign:libra`,
    /// `lot:eros_hermetic`, `aspect:trine` or a `kb://` slug.
    SuggestNext {
        focus: String,
        #[serde(default)]
        seed: Option<u64>,
    },
    /// Records that a node was looked at (`focus`), a suggestion followed
    /// (`follow`) or passed over (`ignore`). Stays in the vault.
    RecordInterest {
        node: String,
        kind: String,
    },
    /// What a lot (Arabic part) represents, by catalogue id or chart name.
    GetLotInfo {
        lot: String,
    },
    /// The knowledge base's 15 topics and their weighted members.
    GetTopicMatrix,
    GetKnowledgeArticle {
        slug: String,
        #[serde(default)]
        lang: Option<String>,
    },
    GetYearOfLife {
        age: u32,
    },
    GetSabianSymbol {
        #[serde(default)]
        lon_deg: Option<f64>,
        #[serde(default)]
        sign: Option<String>,
        #[serde(default)]
        degree: Option<u8>,
        #[serde(default)]
        index: Option<u16>,
        #[serde(default)]
        reference: Option<String>,
    },
    ListSabianSymbols {
        #[serde(default)]
        sign: Option<String>,
        #[serde(default)]
        query: Option<String>,
    },
    GetChartSabianSymbols {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_placidus")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<String>,
        #[serde(default)]
        body_ids: Option<Vec<i32>>,
    },
    UpsertUserKnowledgeArticle {
        article: crate::knowledge::UserKnowledgeArticleInput,
    },
    DeleteUserKnowledgeArticle {
        slug: String,
    },
    AddKnowledgeFactoid {
        slug: String,
        factoid: crate::knowledge::KnowledgeFactoidInput,
    },
    DeleteKnowledgeFactoid {
        slug: String,
        factoid_id: String,
    },
    ListTraditionLenses,
    SetKnowledgeLenses {
        show_all_lenses: bool,
        #[serde(default)]
        enabled_lenses: Vec<String>,
    },
    /// Switches a hidden mode (such as `human_design`) on or off.
    SetExperimentUnlocked {
        id: String,
        unlocked: bool,
    },
    /// Debug builds only (the Flutter shell sends it under kDebugMode): treat every
    /// hidden experiment as unlocked for this process. Not saved.
    SetDebugUnlockAll {
        on: bool,
    },
    SetTimelineLenses {
        #[serde(default)]
        enabled_lenses: Vec<String>,
    },
    GetPlanetaryPhenomena {
        #[serde(default = "default_utc_now_jd")]
        jd_ut: f64,
        #[serde(default)]
        body_id: Option<i32>,
        #[serde(default)]
        body_ids: Vec<i32>,
        /// Observer place; with both, results add real visibility and the 7-day phasis.
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
    },
    ListLibraryBooks,
    ReadLibraryBook {
        book_id: String,
        #[serde(default)]
        offset_chars: usize,
        #[serde(default = "default_book_max_chars")]
        max_chars: usize,
        #[serde(default)]
        search: Option<String>,
    },
    ExportLibraryBook {
        book_id: String,
        #[serde(default = "default_epub_format")]
        format: String,
        #[serde(default)]
        out_path: Option<String>,
    },
    // ── Apple/Colorblind/Custom UI Themes, WCAG Audit, Accessibility & AR Facts ──
    GetUiPreferences,
    SetActiveTheme {
        theme_id: String,
    },
    SaveCustomTheme {
        theme: crate::ui_theme::ThemePalette,
        #[serde(default = "default_true_flag")]
        activate: bool,
    },
    DeleteCustomTheme {
        theme_id: String,
    },
    ImportThemeJson {
        raw_json: String,
        #[serde(default)]
        activate: bool,
    },
    AuditThemeContrast {
        theme: crate::ui_theme::ThemePalette,
    },
    SetAccessibilityPreferences {
        preferences: crate::accessibility::AccessibilityPreferences,
    },
    SetDeveloperOptions {
        enabled: bool,
    },
    SetChartAppearance {
        appearance: crate::ui_theme::ChartAppearancePreferences,
    },
    ImportChartWallpaper {
        source_path: String,
        #[serde(default)]
        label: Option<String>,
    },
    RemoveChartWallpaper {
        id: String,
    },
    SetGlyphPreferences {
        glyphs: crate::ui_theme::GlyphPreferences,
    },
    ImportGlyphImage {
        source_path: String,
        body: String,
        #[serde(default)]
        label: Option<String>,
    },
    GetDefaultChartSettings,
    SetDefaultChartSettings {
        settings: crate::ui_theme::DefaultChartSettings,
    },
    ApplyChartSettingsPreset {
        preset_id: String,
    },
    ResetDefaultChartSettings,
    GetInvestigatorProfile,
    SetInvestigatorProfile {
        profile: crate::ui_theme::InvestigatorProfile,
    },
    CreateInvestigatorCase {
        display_name: String,
        #[serde(default)]
        handle: String,
        #[serde(default)]
        pronouns: String,
        #[serde(default = "default_eclectic_tradition")]
        focus_tradition: String,
        #[serde(default)]
        bio: String,
        #[serde(default)]
        primary_language: Option<String>,
        #[serde(default)]
        secondary_language: Option<String>,
        #[serde(default)]
        chart: Option<crate::cases::CaseChartInput>,
        #[serde(default)]
        chart_settings: Option<crate::ui_theme::DefaultChartSettings>,
    },
    DismissInvestigatorPrompt,
    SetActiveLanguage {
        language: String,
    },
    ToggleSecondaryLanguage,
    GetWorkspacePreferences,
    SetWorkspacePreferences {
        preferences: crate::ui_theme::WorkspacePreferences,
    },
    ToggleMultiTab {
        enabled: bool,
    },
    ToggleMultiWindow {
        enabled: bool,
    },
    SaveWorkspaceSession {
        #[serde(default)]
        tabs: Vec<crate::ui_theme::SavedWorkspaceTab>,
        #[serde(default)]
        active_tab_index: usize,
    },
    OpenWorkspaceWindow {
        #[serde(default)]
        route: Option<String>,
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        deep_link: Option<String>,
        #[serde(default)]
        title: Option<String>,
        #[serde(default)]
        args_json: Option<String>,
    },
    GetUserLocation,
    SetUserLocation {
        lat: f64,
        lon: f64,
        #[serde(default)]
        location_name: Option<String>,
        #[serde(default)]
        timezone: Option<String>,
        #[serde(default)]
        source: Option<String>,
    },
    DetectUserLocation {
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
        #[serde(default)]
        timezone_hint: Option<String>,
        #[serde(default)]
        source: Option<String>,
        #[serde(default = "default_true_flag")]
        persist: bool,
    },
    ListImportFormats,
    PreviewChartImport {
        #[serde(default)]
        file_path: Option<String>,
        #[serde(default)]
        raw_text: Option<String>,
        #[serde(default)]
        raw_bytes_base64: Option<String>,
        #[serde(default)]
        file_name: Option<String>,
        #[serde(default)]
        format_hint: Option<String>,
    },
    CommitChartImport {
        #[serde(default)]
        file_path: Option<String>,
        #[serde(default)]
        raw_text: Option<String>,
        #[serde(default)]
        raw_bytes_base64: Option<String>,
        #[serde(default)]
        file_name: Option<String>,
        #[serde(default)]
        format_hint: Option<String>,
        #[serde(default = "default_smart_import_mode")]
        mode: String,
        #[serde(default)]
        target_case_id: Option<String>,
        #[serde(default)]
        inbox_title: Option<String>,
        #[serde(default)]
        force_save: bool,
    },
    /// The user's keyboard shortcut overrides (action id -> bindings).
    GetKeymap,
    /// Stores shortcut overrides; `merge` keeps the others.
    SetKeymap {
        bindings: crate::keymap::Bindings,
        #[serde(default)]
        merge: bool,
    },
    /// Compatibility between two people, by name or case id. Without
    /// `person_a` (or with "me") it is the user's own chart.
    ReadCompatibility {
        #[serde(default)]
        person_a: Option<String>,
        person_b: String,
    },
    /// The full Synastry suite for two people: overlay synastry (cross
    /// aspects, house overlays, sign bonds, luminary checks), the scored
    /// verdict with Vedic guna milan, and optionally the composite and
    /// Davison relationship charts.
    GetSynastrySuite {
        #[serde(default)]
        person_a: Option<String>,
        #[serde(default)]
        person_b: Option<String>,
        /// Explicit charts (saved case/chart ids or raw birth data); when
        /// both are given they win over the person names.
        #[serde(default)]
        chart_a: Option<crate::synastry_suite::SynastryChartRef>,
        #[serde(default)]
        chart_b: Option<crate::synastry_suite::SynastryChartRef>,
        #[serde(default = "default_true")]
        composite: bool,
        #[serde(default)]
        davison: bool,
    },
    /// Saves a person from free text ("Ana, born 3 March 1991 at 7:30 pm in
    /// Lagos"), as spoken to a voice assistant. [`category`] is normally
    /// "person", or "celebrity" for a public figure.
    AddPersonFromText {
        text: String,
        #[serde(default)]
        name: Option<String>,
        #[serde(default)]
        is_self: bool,
        #[serde(default = "default_person_cat")]
        category: String,
    },
    /// Names and saves the chart of a moment (default: now, at the user's
    /// saved location).
    SaveMoment {
        #[serde(default)]
        name: Option<String>,
        #[serde(default)]
        jd_ut: Option<f64>,
        #[serde(default)]
        place: Option<crate::connections::MomentPlace>,
    },
    /// Names and saves the chart of a moment described in free text
    /// ("4 July 1776 at 12:00 pm in Philadelphia").
    SaveMomentFromText {
        text: String,
        #[serde(default)]
        name: Option<String>,
    },
    ExtractChartsFromText {
        text: String,
        #[serde(default)]
        source_hint: Option<String>,
    },
    MoveCaseChart {
        from_case_id: String,
        chart_id: String,
        to_case_id: String,
        #[serde(default)]
        copy: bool,
    },
    /// Shows a chart of `source_case_id` in `case_id` too, without copying it.
    LinkChartToCase {
        case_id: String,
        source_case_id: String,
        chart_id: String,
    },
    /// Removes a linked chart from `case_id`; its home case keeps it.
    UnlinkChartFromCase {
        case_id: String,
        chart_id: String,
    },
    /// Every unlocked chart in the vault, once each, with its case (chart pickers).
    ListVaultCharts,
    AttachChartToNewCase {
        #[serde(default)]
        from_case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        chart: crate::cases::CaseChartInput,
        new_case_title: String,
        #[serde(default = "default_person_cat")]
        category: String,
        #[serde(default)]
        tags: Vec<String>,
        #[serde(default)]
        summary: String,
        #[serde(default = "default_true")]
        remove_from_source: bool,
    },
    AttachCaseMediaBytes {
        case_id: String,
        filename: String,
        data_base64: String,
        #[serde(default)]
        caption: String,
    },
    SaveReconDossier {
        dossier: crate::recon::ReconDossierInput,
    },
    LaunchParabolaGui {
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        deep_link_uri: Option<String>,
    },
    NarrateChart {
        jd_ut: f64,
        #[serde(default = "default_greenwich_lat")]
        lat: f64,
        #[serde(default = "default_greenwich_lon")]
        lon: f64,
        #[serde(default = "default_a11y_hsys")]
        hsys: String,
        #[serde(default)]
        chart_title: Option<String>,
        #[serde(default)]
        verbosity: Option<crate::accessibility::NarrationVerbosity>,
        #[serde(default)]
        clock_face: Option<bool>,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },
    NarrateCaseChart {
        case_id: String,
        #[serde(default)]
        chart_id: Option<String>,
        #[serde(default)]
        verbosity: Option<crate::accessibility::NarrationVerbosity>,
    },
    GetPlanetariumBodyFacts {
        name: String,
    },
    // ── Vault Backup & Cloud Sync (Manual File / iCloud / Google Drive) ──
    GetBackupStatus,
    UpdateBackupSettings {
        settings: crate::backup::BackupSettings,
    },
    CreateVaultBackup {
        #[serde(default)]
        output_path: Option<String>,
        #[serde(default)]
        label: Option<String>,
        #[serde(default)]
        include_media: Option<bool>,
        #[serde(default)]
        provider_tag: Option<String>,
        #[serde(default)]
        encrypt: Option<bool>,
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        use_vault_key: Option<bool>,
        #[serde(default)]
        platform_key_b64: Option<String>,
        #[serde(default)]
        key_hint: Option<String>,
        #[serde(default)]
        case_ids: Vec<String>,
        #[serde(default)]
        chart_ids: Vec<String>,
        #[serde(default)]
        note_ids: Vec<String>,
        #[serde(default)]
        zr_ids: Vec<String>,
        #[serde(default)]
        include_preferences: Option<bool>,
    },
    InspectVaultBackup {
        path: String,
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
    },
    RestoreVaultBackup {
        path: String,
        #[serde(default)]
        mode: Option<String>,
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
    },
    ListLocalBackups {
        #[serde(default)]
        dir: Option<String>,
    },
    DeleteLocalBackup {
        path: String,
    },
    SyncCloudFolderBackup {
        #[serde(default)]
        folder_path: Option<String>,
        #[serde(default)]
        provider_tag: Option<String>,
        #[serde(default)]
        include_media: Option<bool>,
    },
    ListTrash,
    RestoreTrashItem {
        trash_id: String,
    },
    PurgeTrashItem {
        trash_id: String,
    },
    EmptyTrash,
    // ── Reusable Interactive Chart Timeline Scrubber ──────────────────────
    BuildTimelineManifest {
        spec: crate::timeline::TimelineSpec,
    },
    EvaluateTimelineFrame {
        spec: crate::timeline::TimelineSpec,
        jd_ut: f64,
    },
    GenerateAutoTimeline {
        request: crate::timeline::AutoTimelineRequest,
    },
    ParseTimelineDate {
        raw: String,
    },
    /// Reads a typed date/time ("Dec 2 2026 6:12 pm", "12/2/98", "JD 2451545",
    /// "tomorrow noon EST"...) as a UT Julian Day, in the zone the text names,
    /// else the context's zone/place, else the device's offset.
    ParseDateTimeInput {
        raw: String,
        #[serde(default)]
        context: crate::datetime_input::DateTimeInputContext,
    },
    /// The wall-clock time at a zone or place for a UT Julian Day.
    LocalTimeAt {
        jd_ut: f64,
        #[serde(default)]
        timezone: Option<String>,
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
    },
    // ── Continuous Watch-Hand Chart Winding ───────────────────────────────
    WindChartByAngle {
        request: crate::winding::WindChartRequest,
    },
    /// Attach a wound/target epoch as an outer transit ring over a base/natal chart.
    BuildTransitRing {
        request: crate::winding::TransitRingRequest,
    },
    // ── Rich Stickers, Messaging Packs & HD Cast Stage Frames ─────────────
    ListStickerTemplates,
    RenderAstroSticker {
        request: crate::stickers::RenderStickerRequest,
    },
    StageStickerPack {
        /// Sticker Studio creations appended to the pack.
        #[serde(default)]
        custom: Vec<crate::stickers::RenderStickerRequest>,
        output_dir: String,
        jd_ut: f64,
        #[serde(default = "default_true")]
        has_location: bool,
        #[serde(default = "default_greenwich_lat")]
        lat: f64,
        #[serde(default = "default_greenwich_lon")]
        lon: f64,
        #[serde(default = "default_hsys_str")]
        hsys: String,
        #[serde(default)]
        title: Option<String>,
    },
    RenderCastStagePng {
        #[serde(default)]
        state: Option<crate::cast::CastStageState>,
        #[serde(default = "default_cast_stage_width")]
        width: u32,
        #[serde(default = "default_cast_stage_height")]
        height: u32,
    },
    // ── Arabic Parts & Fixed Stars ───────────────────────────────────────
    ListArabicPartsCatalog {
        #[serde(default)]
        query: Option<String>,
        #[serde(default)]
        category: Option<String>,
        #[serde(default)]
        traditional_only: bool,
    },
    GetArabicParts {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_a11y_hsys")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        query: Option<String>,
        #[serde(default)]
        category: Option<String>,
        #[serde(default)]
        traditional_only: bool,
        #[serde(default)]
        lot_polarity_mode: Option<String>,
        #[serde(default)]
        include_ids: Vec<String>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        options: Option<crate::ui_theme::DefaultChartSettings>,
    },
    ListFixedStarsCatalog {
        #[serde(default)]
        catalog: Option<String>,
    },
    GetFixedStars {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_a11y_hsys")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        catalog: Option<String>,
        #[serde(default)]
        orb_deg: Option<f64>,
        #[serde(default)]
        conjunctions_only: Option<bool>,
        #[serde(default)]
        max_magnitude: Option<f64>,
        #[serde(default)]
        pinned_ids: Vec<String>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        options: Option<crate::ui_theme::DefaultChartSettings>,
    },
    GetAsteroidCatalog {
        #[serde(default)]
        tier: Option<String>,
        #[serde(default)]
        query: Option<String>,
        #[serde(default)]
        orbit_class: Option<String>,
        #[serde(default)]
        limit: Option<usize>,
    },
    ComputeAsteroidPositions {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_a11y_hsys")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        tier: Option<String>,
        #[serde(default)]
        asteroid_ids: Vec<i32>,
        #[serde(default)]
        orb_deg: Option<f64>,
        #[serde(default)]
        conjunctions_only: Option<bool>,
        #[serde(default)]
        pinned_ids: Vec<i32>,
        #[serde(default)]
        body_ids: Vec<i32>,
        #[serde(default = "default_true_flag")]
        include_contacts: bool,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        options: Option<crate::ui_theme::DefaultChartSettings>,
    },
    ScanChartAsteroids {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_a11y_hsys")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        max_orb_deg: Option<f64>,
        #[serde(default)]
        aspect_mode: Option<String>,
        #[serde(default)]
        top_n: Option<usize>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        options: Option<crate::ui_theme::DefaultChartSettings>,
    },
    SetAsteroidPreferences {
        #[serde(default)]
        show_overlay: Option<bool>,
        #[serde(default)]
        tier: Option<String>,
        #[serde(default)]
        orb_deg: Option<f64>,
        #[serde(default)]
        conjunctions_only: Option<bool>,
        #[serde(default)]
        pinned_ids: Option<Vec<i32>>,
        #[serde(default)]
        promoted_body_ids: Option<Vec<i32>>,
        #[serde(default)]
        add_pinned_ids: Vec<i32>,
        #[serde(default)]
        remove_pinned_ids: Vec<i32>,
        #[serde(default)]
        add_promoted_ids: Vec<i32>,
        #[serde(default)]
        remove_promoted_ids: Vec<i32>,
    },
    GetLicenseInfo,
    // ── Vault & Selective Item Encryption (Argon2id + XChaCha20-Poly1305) ─
    GetVaultSecurityStatus,
    EnableVaultEncryption {
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
        #[serde(default)]
        platform_key_alias: Option<String>,
        #[serde(default)]
        encrypt_backups_by_default: Option<bool>,
        #[serde(default)]
        auto_lock_minutes: Option<u32>,
    },
    DisableVaultEncryption {
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
    },
    UnlockVault {
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
    },
    /// PARABOLA Link, the local API: tokens, series, rules, transits. Local only.
    Link {
        action: String,
        #[serde(default)]
        args: serde_json::Value,
    },
    LockVault,
    ChangeVaultPassphrase {
        #[serde(default)]
        current_passphrase: Option<String>,
        #[serde(default)]
        current_platform_key_b64: Option<String>,
        #[serde(default)]
        new_passphrase: Option<String>,
        #[serde(default)]
        new_platform_key_b64: Option<String>,
        #[serde(default)]
        new_platform_key_alias: Option<String>,
        #[serde(default)]
        clear_passphrase: bool,
        #[serde(default)]
        clear_platform_lock: bool,
        #[serde(default)]
        auto_lock_minutes: Option<u32>,
        #[serde(default)]
        encrypt_backups_by_default: Option<bool>,
    },
    EncryptVaultItem {
        scope_kind: String,
        case_id: String,
        #[serde(default)]
        item_id: Option<String>,
        #[serde(default)]
        use_vault_key: bool,
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
        #[serde(default)]
        platform_key_alias: Option<String>,
        #[serde(default)]
        label_hint: Option<String>,
    },
    DecryptVaultItem {
        scope_kind: String,
        case_id: String,
        #[serde(default)]
        item_id: Option<String>,
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
    },
    UnlockVaultItem {
        scope_kind: String,
        case_id: String,
        #[serde(default)]
        item_id: Option<String>,
        #[serde(default)]
        passphrase: Option<String>,
        #[serde(default)]
        platform_key_b64: Option<String>,
    },
    LockVaultItem {
        scope_kind: String,
        case_id: String,
        #[serde(default)]
        item_id: Option<String>,
    },
    // ── Cross-Platform Notification Bus ────────────────────────────────────
    GetNotificationPreferences,
    UpdateNotificationPreferences {
        preferences: crate::notifications::NotificationPreferences,
    },
    EvaluateNotificationBus {
        #[serde(default)]
        reference_jd_ut: Option<f64>,
    },
    SetChartAlertSubscription {
        case_id: String,
        chart_id: String,
        enabled: bool,
        #[serde(default)]
        lead_days: Option<u32>,
    },
    /// Per-chart alert categories; `categories: null` restores the defaults.
    SetChartAlertCategories {
        case_id: String,
        chart_id: String,
        #[serde(default)]
        categories: Option<Vec<String>>,
    },
    SubscribeChartDashaAlerts {
        case_id: String,
        chart_id: String,
        #[serde(default = "default_true")]
        enabled: bool,
        #[serde(default)]
        system: Option<String>,
        #[serde(default)]
        min_level: Option<u8>,
        #[serde(default)]
        year_basis: Option<String>,
        #[serde(default)]
        lead_days: Option<u32>,
    },
    GetDashaTimeline {
        jd_ut: f64,
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
        #[serde(default = "default_hsys_str")]
        hsys: String,
        #[serde(default)]
        system: Option<String>,
        #[serde(default)]
        year_basis: Option<String>,
        #[serde(default)]
        seed: Option<String>,
        #[serde(default)]
        max_level: Option<u8>,
        #[serde(default)]
        span_years: Option<f64>,
        #[serde(default)]
        reference_jd_ut: Option<f64>,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    },
    GetDashaSubperiods {
        #[serde(default)]
        system: Option<String>,
        #[serde(default)]
        year_basis: Option<String>,
        birth_jd_ut: f64,
        parent_lord_index: u8,
        parent_unclipped_start_jd: f64,
        parent_end_jd: f64,
        #[serde(default)]
        parent_path: String,
        child_level: u8,
        #[serde(default)]
        reference_jd_ut: Option<f64>,
    },
    MarkNotificationsDelivered {
        ids: Vec<String>,
    },
    DismissNotification {
        alert_id: String,
    },
    SnoozeNotification {
        alert_id: String,
        hours: u32,
    },
    // ── Chart Metadata, Contacts & Decrypted Case Media Bytes ───────────────
    UpdateChartMetadata {
        case_id: String,
        chart_id: String,
        #[serde(default)]
        subject_designation: Option<String>,
        #[serde(default)]
        alerts_opt_in: Option<bool>,
        #[serde(default)]
        clear_alerts_opt_in: bool,
        #[serde(default)]
        contact_info: Option<crate::contacts::ChartContactInfo>,
        #[serde(default)]
        clear_contact_info: bool,
        #[serde(default)]
        prefer_user_defaults: Option<bool>,
    },
    SetChartVarga {
        case_id: String,
        chart_id: String,
        varga_division: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        varga_conventions: Option<crate::vedic::varga::VargaConventions>,
    },
    ExportChartVCard {
        case_id: String,
        chart_id: String,
    },
    ImportContactsVcf {
        vcf_raw: String,
        #[serde(default)]
        default_designation: Option<String>,
        #[serde(default)]
        attach_case_id: Option<String>,
    },
    ReadCaseMediaBytes {
        case_id: String,
        media_id: String,
    },
    /// Sets a chart's photo to an image already in the case media; no `media_id` clears it.
    SetChartPhoto {
        case_id: String,
        chart_id: String,
        #[serde(default)]
        media_id: Option<String>,
        #[serde(default)]
        alt_text: String,
    },
    /// Imports an image file into the case media and makes it the chart's photo.
    ImportChartPhoto {
        case_id: String,
        chart_id: String,
        source_path: String,
        #[serde(default)]
        display_name: Option<String>,
        #[serde(default)]
        alt_text: String,
    },
    // ── PARABOLA PowerGlove Engine & `.pcalc.json` Case Calculations ───────────
    RunParabolaScript {
        script: String,
        #[serde(default)]
        max_steps: Option<usize>,
        #[serde(default)]
        max_hits: Option<usize>,
    },
    ValidateParabolaScript {
        script: String,
    },
    GetScriptCompletions {
        prefix: String,
        #[serde(default)]
        context: Option<String>,
    },
    GetScriptLanguageGuide,
    RunScriptToCase {
        script: String,
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        case_title: Option<String>,
        #[serde(default)]
        calc_title: Option<String>,
        #[serde(default)]
        notes: Option<String>,
        #[serde(default)]
        max_steps: Option<usize>,
        #[serde(default)]
        max_hits: Option<usize>,
    },
    SaveCaseCalculation {
        case_id: String,
        calculation: crate::cases::SavedCalculationRecord,
    },
    DeleteCaseCalculation {
        case_id: String,
        calc_id: String,
    },
    ExportCaseCalculation {
        case_id: String,
        calc_id: String,
        output_path: String,
    },
    ImportCaseCalculation {
        case_id: String,
        path: String,
    },
    // ── Unified Multi-Format Document Export ───────────────────────────────
    ExportDocument {
        artifact_kind: String,
        format: String,
        #[serde(default)]
        case_id: Option<String>,
        #[serde(default)]
        item_id: Option<String>,
        #[serde(default)]
        jd_ut: Option<f64>,
        #[serde(default)]
        lat: Option<f64>,
        #[serde(default)]
        lon: Option<f64>,
        #[serde(default)]
        hsys: Option<String>,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        title: Option<String>,
        #[serde(default)]
        year: Option<i32>,
        #[serde(default)]
        lot_index: Option<u8>,
        #[serde(default)]
        varga_division: Option<String>,
        #[serde(default)]
        output_path: Option<String>,
    },
    // ── LAN WebSocket Pairing & Bidirectional Sync (`parabola-lan-v1`) ─────
    LanGetStatus,
    LanSetDeviceConfig {
        #[serde(default)]
        device_name: Option<String>,
        #[serde(default)]
        listen_port: Option<u16>,
        #[serde(default)]
        auto_start_on_desktop: Option<bool>,
    },
    LanOpenPairingSession {
        #[serde(default)]
        ws_url: Option<String>,
        #[serde(default)]
        ttl_secs: Option<u64>,
    },
    LanCancelPairingSession,
    LanParsePairingUri {
        uri: String,
    },
    LanBuildPairRequest {
        uri: String,
    },
    LanHandlePairRequest {
        request: crate::lan_sync::PairRequestPayload,
    },
    LanCompleteClientPairing {
        uri: String,
        accepted: crate::lan_sync::PairAcceptedPayload,
    },
    LanListPeers,
    LanRevokePeer {
        peer_id: String,
    },
    LanUpdatePeerPermissions {
        peer_id: String,
        #[serde(default)]
        allow_open_remote: Option<bool>,
        #[serde(default)]
        allow_receive_documents: Option<bool>,
        #[serde(default)]
        allow_vault_sync: Option<bool>,
        #[serde(default)]
        ws_url: Option<String>,
    },
    LanCreateAuthChallenge,
    LanComputeClientAuth {
        peer_id: String,
        server_challenge_b64: String,
    },
    LanVerifyClientAuth {
        peer_id: String,
        server_challenge_b64: String,
        client_auth_tag: String,
        client_challenge_b64: String,
    },
    LanVerifyServerAuth {
        peer_id: String,
        client_challenge_b64: String,
        server_challenge_b64: String,
        server_auth_tag: String,
    },
    LanSealPeerMessage {
        peer_id: String,
        seq: u64,
        msg_type: String,
        payload: serde_json::Value,
    },
    LanOpenPeerMessage {
        peer_id: String,
        envelope: crate::vault_crypto::EncryptedEnvelope,
    },
    LanBuildVaultSnapshot {
        #[serde(default)]
        case_ids: Vec<String>,
        #[serde(default)]
        include_media: bool,
    },
    LanApplyVaultSnapshot {
        archive_b64: String,
    },
    LanIngestDocumentHandoff {
        handoff: crate::lan_sync::LanDocumentHandoff,
    },
    ListCalculationProfiles,
    GetCalculationProfile {
        id: String,
    },
    SaveCalculationProfile {
        profile: crate::profiles::CalculationProfile,
    },
    DeleteCalculationProfile {
        id: String,
    },
    ListWidgetPresets,
    ListWidgetConfigs,
    SaveWidgetConfig {
        config: crate::widgets::WidgetConfig,
    },
    DeleteWidgetConfig {
        id: String,
    },
    EvaluateWidget {
        #[serde(default)]
        widget_id: Option<String>,
        #[serde(default)]
        config: Option<crate::widgets::WidgetConfig>,
        #[serde(default)]
        jd_ut: Option<f64>,
    },
    /// Phone-to-watch snapshot (`parabola-watch-v1`, src/watch.rs).
    ComputeWatchSnapshot {
        #[serde(default)]
        start_jd_ut: Option<f64>,
    },
    /// A command from a paired watch, as the JSON it sent (src/watch.rs).
    ApplyWatchCommand {
        command: String,
    },
    ComputeWidgetTimeline {
        #[serde(default)]
        widget_id: Option<String>,
        #[serde(default)]
        config: Option<crate::widgets::WidgetConfig>,
        #[serde(default)]
        start_jd_ut: Option<f64>,
        #[serde(default)]
        hours: Option<u32>,
    },
    ExportWidgetAdaptiveCard {
        #[serde(default)]
        widget_id: Option<String>,
        #[serde(default)]
        config: Option<crate::widgets::WidgetConfig>,
        #[serde(default)]
        jd_ut: Option<f64>,
    },
    RenderWidgetShareCard {
        #[serde(default)]
        widget_id: Option<String>,
        #[serde(default)]
        config: Option<crate::widgets::WidgetConfig>,
        #[serde(default)]
        aspect: Option<String>,
        #[serde(default)]
        jd_ut: Option<f64>,
        #[serde(default)]
        output_path: Option<String>,
    },
    ListDesktopChartWidgets,
    SaveDesktopChartWidget {
        widget: crate::widget_wheel::DesktopChartWidget,
    },
    DeleteDesktopChartWidget {
        id: String,
    },
    /// Live chart-wheel widget frame: PNG + accessibility summary + next refresh time.
    RenderChartWheelPng {
        #[serde(flatten)]
        request: crate::widget_wheel::ChartWheelRequest,
    },
    /// Widget timeline frames at `jds`, or `count` frames `step_minutes` apart (no step: chained
    /// on each frame's `next_change_jd`).
    RenderChartWheelTimeline {
        #[serde(flatten)]
        request: crate::widget_wheel::ChartWheelRequest,
        #[serde(default)]
        jds: Option<Vec<f64>>,
        #[serde(default)]
        count: Option<u32>,
        #[serde(default)]
        step_minutes: Option<f64>,
    },
    Research(Box<crate::research_intent::ResearchCommand>),
}

fn default_cast_stage_width() -> u32 {
    1280
}

fn default_cast_stage_height() -> u32 {
    720
}

fn default_utc_now_jd() -> f64 {
    crate::ops::utc_now_jd()
}

fn default_book_max_chars() -> usize {
    12_000
}

fn default_epub_format() -> String {
    "epub".to_string()
}

fn default_greenwich_lat() -> f64 {
    51.4779
}

fn default_greenwich_lon() -> f64 {
    -0.0015
}

fn default_a11y_hsys() -> String {
    "W".to_string()
}

fn default_pattern_extract_mode() -> String {
    "mundane_sky".to_string()
}

fn default_pattern_max_clauses() -> usize {
    2
}

fn default_pattern_orb() -> f64 {
    3.0
}

fn default_alert_lookahead_days() -> f64 {
    365.0
}

fn default_true_flag() -> bool {
    true
}

fn default_eclectic_tradition() -> String {
    "eclectic".to_string()
}

fn default_smart_import_mode() -> String {
    "smart".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct EphemerisStatusInfo {
    pub loaded: bool,
    pub is_external: bool,
    pub profile: String,
    pub codec: String,
    pub allow_moseph_fallback: bool,
    pub start_year: i32,
    pub end_year: i32,
    pub entry_count: u32,
    pub size_bytes: u64,
    pub size_mib: f64,
    pub ephemeris_source: String,
}

fn infer_ephemeris_profile(info: laminar_one::EphemerisBlobInfo) -> &'static str {
    if !info.loaded {
        "moshier"
    } else if info.entry_count >= 180 {
        "satellites"
    } else if info.start_year <= -13000 && info.end_year >= 17000 {
        "full"
    } else if info.start_year <= -3000 && info.end_year >= 3000 {
        "historical"
    } else if info.start_year >= 1800 && info.end_year <= 2200 {
        "modern"
    } else if info.start_year >= 1500 && info.end_year <= 2700 {
        "mobile"
    } else {
        "custom"
    }
}

fn build_ephemeris_status_info() -> EphemerisStatusInfo {
    let info = laminar_one::get_ephemeris_blob_info();
    let codec = if !info.loaded {
        "none"
    } else if info.is_cz01 {
        "PARABOLA-CZ-01"
    } else {
        "PARABOLA-DE-01"
    };
    EphemerisStatusInfo {
        loaded: info.loaded,
        is_external: info.is_external,
        profile: infer_ephemeris_profile(info).to_string(),
        codec: codec.to_string(),
        allow_moseph_fallback: info.allow_moseph_fallback,
        start_year: info.start_year,
        end_year: info.end_year,
        entry_count: info.entry_count,
        size_bytes: info.size_bytes,
        size_mib: (info.size_bytes as f64 / 1048576.0 * 100.0).round() / 100.0,
        ephemeris_source: crate::analysis::detect_ephemeris_source(),
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct SiderealOptionInfo {
    pub id: String,
    pub label: String,
    pub description: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct SiderealComparisonConfigSummary {
    pub index: usize,
    pub label: String,
    pub ayanamsha_deg: f64,
    pub ayanamsha_dms: String,
    pub frame: String,
    pub projection: String,
    pub precession: String,
    pub nutation: String,
    pub fingerprint: String,
    pub config: laminar_one::sidereal::SiderealConfig,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct SiderealComparisonCell {
    pub config_index: usize,
    pub lon_deg: f64,
    pub lat_deg: f64,
    pub speed_deg_day: f64,
    pub sign_name: String,
    pub deg: u8,
    pub min: u8,
    pub sec: u8,
    pub nakshatra: String,
    pub nakshatra_pada: u8,
    pub nakshatra_lord: String,
    pub delta_lon_from_base_deg: f64,
    pub delta_lat_from_base_arcsec: f64,
    pub angular_sep_from_base_arcsec: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct SiderealComparisonBodyRow {
    pub body_id: i32,
    pub name: String,
    pub tropical_lon_deg: f64,
    pub entries: Vec<SiderealComparisonCell>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct SiderealDriftSeries {
    pub config_index: usize,
    pub label: String,
    pub years: Vec<f64>,
    pub jds: Vec<f64>,
    pub ayanamsha_deg: Vec<Option<f64>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct LicenseComponentEntry {
    pub name: String,
    pub license: String,
    pub notice: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct LicenseInfoPayload {
    pub spdx: String,
    pub title: String,
    pub copyright: String,
    pub version: String,
    pub warranty_notice: String,
    pub source_offer_notice: String,
    pub ephemeris_notices: Vec<String>,
    pub components: Vec<LicenseComponentEntry>,
}

pub fn build_license_info() -> LicenseInfoPayload {
    LicenseInfoPayload {
        spdx: "Apache-2.0".to_string(),
        title: "Apache License, Version 2.0".to_string(),
        copyright: "Copyright (C) PARABOLA Contributors".to_string(),
        version: env!("CARGO_PKG_VERSION").to_string(),
        warranty_notice: "Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an \"AS IS\" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.".to_string(),
        source_offer_notice: "Complete source code (including the clean-room Rust Laminar One core, ephemeris packers, and build scripts) is licensed under Apache License, Version 2.0 (Apache-2.0).".to_string(),
        ephemeris_notices: vec![
            "Laminar One clean-room Rust ephemeris engine (PARABOLA-CZ-01 & PARABOLA-DE-01) — Apache-2.0.".to_string(),
            "NASA/JPL DE440, DE441, SB441 & NAIF CODES 300-Asteroid Ephemeris (`codes_300ast_20100725.bsp`, Boris V. Semenov / NAIF & Jim Baer / CODES-BC405.2) packed via clean-room PARABOLA-CZ-01; Public Domain U.S. Gov (17 U.S.C. 105).".to_string(),
        ],
        components: vec![
            LicenseComponentEntry {
                name: "PARABOLA Core, Daemon & Flutter GUI".to_string(),
                license: "Apache-2.0".to_string(),
                notice: "Complete source code, build scripts, and verification suite included.".to_string(),
            },
            LicenseComponentEntry {
                name: "LaminarOne (Clean-Room Ephemeris Engine)".to_string(),
                license: "Apache-2.0".to_string(),
                notice: "Independent pure-Rust implementation (no third-party ephemeris code; legacy-compatible API for interoperability): DE441 SPK/Chebyshev & PARABOLA-CZ-01 evaluator, IAU 2006/2000A + Vondrak 2011 frames, and 300-asteroid AST300 evaluator.".to_string(),
            },
            LicenseComponentEntry {
                name: "GeoNames Cities Gazetteer (cities500)".to_string(),
                license: "CC BY 4.0".to_string(),
                notice: "Copyright (c) GeoNames (https://www.geonames.org) — Creative Commons Attribution 4.0 International.".to_string(),
            },
            LicenseComponentEntry {
                name: "Natural Earth Vector Coastlines".to_string(),
                license: "CC0-1.0".to_string(),
                notice: "Made with Natural Earth (Public Domain Dedication CC0 1.0).".to_string(),
            },
            LicenseComponentEntry {
                name: "DejaVu Sans Fonts".to_string(),
                license: "Bitstream Vera / Arev".to_string(),
                notice: "Copyright (c) 2003 Bitstream, Inc.; Copyright (c) 2006 Tavmjong Bah (assets/fonts/DEJAVU-LICENSE.txt).".to_string(),
            },
            LicenseComponentEntry {
                name: "Mononoki Nerd Font".to_string(),
                license: "SIL OFL-1.1".to_string(),
                notice: "Copyright (c) 2015-2023 Matthias Tellen; Nerd Fonts 3.4.0 patch set (Ryan L McIntyre) — SIL Open Font License 1.1.".to_string(),
            },
            LicenseComponentEntry {
                name: "Rust & Flutter Dependencies".to_string(),
                license: "MIT / Apache-2.0 / BSD-2-Clause / BSD-3-Clause / Zlib / Unicode-3.0 / CC0-1.0".to_string(),
                notice: "See THIRD_PARTY_NOTICES.md and NOTICE for complete component attribution.".to_string(),
            },
        ],
    }
}

/// The result of executing a Command.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub enum CommandResult {
    Success { message: String },
    CurrentSky { timestamp: i64, summary: String },
    Diagnostics { metrics: std::collections::HashMap<String, String> },
    FlightRecord { entries: Vec<crate::runtime::FlightRecordEntry> },
    Error { reason: String },
    Pong,

    ResolvedDateTime(crate::ops::ResolvedDateTime),
    ChartPlanets { planets: Vec<crate::ops::PlanetLonLatDist> },
    ChartHouses { houses: crate::ops::HousesResult },
    ChartAnalysis { analysis: crate::analysis::FullChartAnalysis },
    CityCoordinates { lat: f64, lon: f64 },
    Cities { cities: Vec<crate::analysis::CityInfo> },
    PlanetIngress { jd: f64 },
    ZrPeriods { l1: Vec<crate::zr::ZRPeriod>, l2: Vec<crate::zr::ZRPeriod> },
    ZrSubperiods { periods: Vec<crate::zr::ZRPeriod> },
    BodyRegistry { bodies: Vec<(i32, String)>, default_body_ids: Vec<i32> },
    BodyCategories { categories: Vec<crate::body_categories::BodyCategory> },
    BodyCategory { category: crate::body_categories::BodyCategory },
    Keymap { bindings: crate::keymap::Bindings },
    Compatibility { reading: crate::connections::CompatibilityReading },
    SynastrySuite { suite: crate::synastry_suite::SynastrySuiteReport },
    BodySelection { body_ids: Vec<i32> },
    SystemCatalog { catalog: crate::analysis::SystemCatalog },
    ZodiacCatalog { catalog: serde_json::Value },
    LunarMansionStars { starts: Vec<f64> },
    AcgLines { lines: Vec<crate::ops::AcgHit> },
    AcgMapData { map: crate::analysis::AcgMapData },
    AcgParans { parans: Vec<crate::acg::AcgParan> },
    AcgExplanation { explanation: crate::acg::AcgExplanation },
    Lunations { events: Vec<crate::ops::LunationOut> },
    LunationContext { context: crate::analysis::LunationForensicsOut },
    CasesList { cases: Vec<crate::cases::CaseSummary> },
    CaseDetail { case: crate::cases::InvestigationCase },
    AsteroidCatalogStatus {
        status: crate::asteroid_dlc::AsteroidCatalogStatus,
    },
    SkyEvents {
        events: Vec<crate::sky_events::SkyEvent>,
    },
    NightSky {
        report: crate::stargazing::NightReport,
    },
    StargazingOutlook {
        events: Vec<crate::stargazing::StargazingEvent>,
    },
    PlanetParades {
        parades: Vec<crate::stargazing::PlanetParade>,
    },
    MeteorShowers {
        showers: Vec<crate::stargazing::MeteorShowerNight>,
    },
    MilkyWaySeason {
        season: crate::stargazing::MilkyWaySeason,
    },
    TwilightReport {
        report: crate::twilight::TwilightReport,
    },
    AudioProbed {
        info: crate::audio_edit::AudioInfo,
    },
    AudioRendered {
        result: crate::audio_edit::AudioRendered,
    },
    CaseFamilyPatterns {
        generations: Vec<(String, u32)>,
        patterns: Vec<crate::family_patterns::FamilyPattern>,
    },
    CaseChartSheet {
        columns: Vec<String>,
        rows: Vec<Vec<String>>,
    },
    ChartComparisonResult { comparison: crate::sparse::ChartComparison },
    SparseChart { analysis: crate::sparse::SparseChartAnalysis },
    YearEphemeris { breakdown: crate::sparse::YearEphemerisBreakdown },
    PlanetariumFrame { frame: crate::planetarium::PlanetariumFrame },
    ActualSkyFrame { frame: crate::actual_sky::ActualSkyFrame },
    CometEvents { events: Vec<crate::guest_stars::CometEvent> },
    Almanac { days: Vec<crate::almanac::AlmanacDay> },
    AlmanacBestDays { days: Vec<crate::almanac::AlmanacBestDay> },
    CyclicIndex { report: crate::cyclic_index::CyclicIndexReport },
    HumanDesignChart { chart: crate::human_design::Bodygraph },
    Numerology { profile: crate::numerology::NumerologyProfile },
    ShareQr { bundle: crate::share::ShareQrBundle },
    TextQr { frame: crate::share::QrFrameOut },
    ChartCode {
        code: crate::chart_code::ChartCode,
        data: crate::chart_code::ChartCodeData,
        svg: String,
    },
    ChartCodeDecoded {
        data: crate::chart_code::ChartCodeData,
        chart: crate::cases::CaseChartInput,
    },
    LinkResult { data: serde_json::Value },
    DecodedQrPayloads { payloads: Vec<String> },
    ShareInspection { inspection: crate::share::ShareInspection },
    QrThemes { themes: Vec<crate::share::QrThemeSpec> },
    QrPngExported { path: String, theme_id: String, hash8: String },
    ShareBundleExported { path: String, title: String, hash8: String },
    CastStage { state: crate::cast::CastStageState },
    EphemerisStatus { status: EphemerisStatusInfo },
    SupportLinks { links: Vec<crate::support::SupportLinkOption> },

    // ── Advanced Sidereal Engine (Laminar One) ──────────────────────────
    #[serde(rename_all = "camelCase")]
    SiderealCatalog {
        presets: Vec<laminar_one::sidereal::SiderealPresetEntry>,
        ayanamshas: Vec<laminar_one::sidereal::AyanamshaMetadata>,
        precession_models: Vec<laminar_one::sidereal::PrecessionModelMetadata>,
        nutation_models: Vec<laminar_one::sidereal::NutationModelMetadata>,
        reference_frames: Vec<SiderealOptionInfo>,
        projection_methods: Vec<SiderealOptionInfo>,
        stellar_anchors: Vec<laminar_one::sidereal::StellarCatalogEntry>,
        saved_presets: Vec<laminar_one::sidereal::SiderealPresetEntry>,
    },
    #[serde(rename_all = "camelCase")]
    SiderealAyanamshaInspection {
        metadata: laminar_one::sidereal::AyanamshaMetadata,
        jd_ut: f64,
        utc_datetime: String,
        ayanamsha_deg: f64,
        ayanamsha_dms: String,
        ayanamsha_rad: f64,
        config: laminar_one::sidereal::SiderealConfig,
        diagnostics: laminar_one::sidereal::SiderealDiagnosticReport,
    },
    #[serde(rename_all = "camelCase")]
    SiderealComparison {
        jd_ut: f64,
        utc_datetime: String,
        configs: Vec<SiderealComparisonConfigSummary>,
        body_rows: Vec<SiderealComparisonBodyRow>,
        ayanamsha_drift_series: Vec<SiderealDriftSeries>,
    },
    SiderealDiagnostics {
        report: laminar_one::sidereal::SiderealDiagnosticReport,
    },
    SiderealBenchmark {
        suite: laminar_one::sidereal::SiderealBenchmarkSuiteResult,
    },
    SiderealPresets {
        presets: Vec<laminar_one::sidereal::SiderealPresetEntry>,
    },

    // ── Internal Headless Media Production Pipeline ─────────────────────
    MediaCapabilities {
        report: crate::media_production::MediaCapabilitiesReport,
    },
    MediaSession {
        snapshot: crate::media_production::MediaSessionSnapshot,
    },
    MediaFrame {
        frame: crate::media_production::MediaFrameResult,
    },
    MediaProduction {
        result: crate::media_production::MediaProductionResult,
    },
    MotionScriptCompiled {
        compiled: crate::motion_script::CompiledMotionScript,
    },
    MediaFeasibilitySuite {
        suite: crate::media_production::MediaFeasibilitySuiteResult,
    },
    MediaDeterminismSuite {
        report: crate::media_production::MediaDeterminismSuiteResult,
    },
    // ── Celestial Pattern Search, Alerts & Knowledgebase ──────────────────
    CelestialPatternSearch {
        result: crate::patterns::CelestialPatternSearchResult,
    },
    PresetPatternQuery {
        query: crate::patterns::CelestialPatternQuery,
    },
    ExtractedPattern {
        query: crate::patterns::CelestialPatternQuery,
    },
    PatternAlerts {
        evaluation: crate::patterns::PatternAlertsEvaluation,
    },
    PatternWatches {
        watches: Vec<crate::patterns::PatternWatchRule>,
    },
    KnowledgeArticles {
        articles: Vec<crate::knowledge::KnowledgeArticle>,
    },
    SuggestionResult {
        suggestion: Option<crate::kb_index::Suggestion>,
    },
    LotInfoResult {
        lot: crate::kb_index::LotInfo,
    },
    TopicMatrixResult {
        topics: Vec<crate::kb_index::Topic>,
    },
    KnowledgeArticleResult {
        article: crate::knowledge::KnowledgeArticle,
    },
    KnowledgeDeleted {
        slug: String,
        deleted: bool,
    },
    TraditionLensesListed {
        lenses: Vec<crate::knowledge::TraditionLensInfo>,
        preferences: crate::ui_theme::KnowledgeLensPreferences,
    },
    PlanetaryPhenomenaResult {
        jd_ut: f64,
        items: Vec<crate::phenomena::PlanetaryPhenomena>,
    },
    LibraryBooksListed {
        books: Vec<crate::knowledge::PublicDomainBookMeta>,
    },
    LibraryBookExcerpt {
        excerpt: crate::knowledge::LibraryBookExcerpt,
    },
    LibraryBookExported {
        export: crate::knowledge::LibraryBookExport,
    },
    // ── UI Themes, Accessibility & AR Body Facts ───────────────────────────
    UiPreferences {
        preferences: crate::ui_theme::UiPreferencesPayload,
    },
    ThemeContrast {
        report: crate::ui_theme::ThemeContrastReport,
    },
    ChartNarration {
        narration: crate::accessibility::ChartScreenReaderNarration,
    },
    PlanetariumBodyFactsResult {
        facts: crate::planetarium::PlanetariumBodyFacts,
    },
    // ── Vault Backup & Cloud Sync ──────────────────────────────────────────
    BackupStatusResult {
        status: crate::backup::BackupSystemStatus,
    },
    BackupArchiveCreated {
        summary: crate::backup::BackupArchiveSummary,
    },
    BackupInspectionResult {
        inspection: crate::backup::BackupInspection,
    },
    BackupRestored {
        report: crate::backup::BackupRestoreReport,
    },
    BackupListResult {
        backups: Vec<crate::backup::BackupArchiveSummary>,
    },
    BackupDeleted {
        deleted: bool,
        path: String,
    },
    // ── Reusable Interactive Chart Timeline Scrubber ──────────────────────
    TimelineManifestResult {
        manifest: crate::timeline::TimelineManifest,
    },
    TimelineFrameResult {
        frame: crate::timeline::TimelineFrame,
    },
    TimelineDateParsed {
        jd_ut: f64,
        display_utc: String,
    },
    DateTimeInputResolved {
        resolved: crate::datetime_input::ResolvedDateTimeInput,
    },
    LocalTime {
        info: crate::datetime_input::LocalTimeInfo,
    },
    WoundChart {
        result: Box<crate::winding::WindChartResult>,
    },
    TransitRingBuilt {
        result: Box<crate::winding::TransitRingResult>,
    },
    VargaTransitOverlay {
        report: Box<crate::vedic::varga_transits::VargaTransitOverlayReport>,
    },
    StickerTemplatesListed {
        templates: Vec<crate::stickers::StickerTemplateInfo>,
    },
    StickerRendered {
        payload: Box<crate::stickers::RichAstroMessagePayload>,
    },
    StickerPackStaged {
        manifest: crate::stickers::StickerPackManifest,
    },
    CastStagePngRendered {
        width: u32,
        height: u32,
        png_base64: String,
        blake3_hex: String,
    },
    TrashListResult {
        items: Vec<crate::cases::TrashEntry>,
    },
    TrashRestoredResult {
        result: crate::cases::TrashRestoreResult,
    },
    TrashPurgedResult {
        removed_count: usize,
    },
    DefaultChartSettingsResult {
        settings: crate::ui_theme::DefaultChartSettings,
        presets: Vec<crate::ui_theme::ChartSettingsPresetInfo>,
    },
    InvestigatorProfileResult {
        profile: crate::ui_theme::InvestigatorProfile,
    },
    InvestigatorProfileSaved {
        case: Option<crate::cases::InvestigationCase>,
        preferences: crate::ui_theme::UiPreferencesPayload,
    },
    ImportFormatsResult {
        formats: Vec<crate::rival_import::ImportFormatDescriptor>,
    },
    ImportPreviewResult {
        batch: crate::rival_import::ParsedImportBatch,
    },
    ImportCommitResult {
        report: crate::rival_import::MassImportCommitReport,
    },
    CaseChartMoved {
        result: crate::cases::MoveChartResult,
    },
    VaultCharts {
        charts: Vec<crate::cases::VaultChartEntry>,
    },
    ReconDossierSaved {
        result: crate::recon::ReconDossierResult,
    },
    GuiLaunched {
        result: crate::recon::GuiLaunchResult,
    },
    UserLocationResult {
        location: crate::ui_theme::DetectedUserLocation,
        preferences: crate::ui_theme::UiPreferencesPayload,
    },
    ArabicPartsCatalogResult {
        parts: Vec<crate::arabic_parts::ArabicPartCatalogEntry>,
    },
    ArabicPartsResult {
        result: crate::arabic_parts::ArabicPartsResult,
    },
    FixedStarsCatalogResult {
        stars: Vec<crate::fixed_stars::FixedStarCatalogEntry>,
    },
    FixedStarsResult {
        result: crate::fixed_stars::FixedStarsResult,
    },
    AsteroidCatalogResult {
        asteroids: Vec<crate::asteroids::AsteroidCatalogItem>,
        total_count: usize,
    },
    AsteroidPositionsResult {
        result: crate::asteroids::AsteroidAnalysisResult,
    },
    AsteroidScanResult {
        result: crate::asteroids::AsteroidScanResult,
    },
    LicenseInfoResult {
        license: LicenseInfoPayload,
    },
    SabianSymbolResult {
        symbol: crate::sabian::SabianSymbol,
    },
    SabianSymbolsListed {
        symbols: Vec<crate::sabian::SabianSymbol>,
    },
    ChartSabianSymbolsResult {
        jd_ut: f64,
        placements: Vec<crate::sabian::ChartSabianPlacement>,
    },
    DashaTimeline {
        timeline: crate::dasha::DashaTimelineResult,
    },
    DashaSubperiods {
        periods: Vec<crate::dasha::DashaPeriod>,
    },
    // ── Vault Security, Notification Bus, Contacts & Media Bytes ───────────
    VaultSecurityStatus {
        status: crate::vault_crypto::VaultSecurityStatus,
    },
    NotificationPreferences {
        preferences: crate::notifications::NotificationPreferences,
    },
    NotificationBusSnapshot {
        snapshot: crate::notifications::NotificationBusSnapshot,
    },
    VCardData {
        vcard: String,
        case_id: String,
        chart_id: String,
    },
    ImportedCases {
        cases: Vec<crate::cases::InvestigationCase>,
    },
    MediaBytes {
        item: crate::cases::CaseMediaItem,
        data_base64: String,
    },
    // ── PARABOLA PowerGlove Engine & `.pcalc.json` Case Calculations ───────────
    ParabolaScriptExecuted {
        result: crate::script::ScriptExecutionResult,
    },
    ParabolaScriptValidated {
        report: crate::script::ScriptValidationReport,
    },
    ScriptCompletions {
        items: Vec<crate::script::ScriptCompletionItem>,
    },
    ScriptLanguageGuide {
        guide: crate::script::ScriptLanguageGuideDoc,
    },
    #[serde(rename_all = "camelCase")]
    ScriptSavedToCase {
        case: crate::cases::InvestigationCase,
        calculation: crate::cases::SavedCalculationRecord,
        created_new_case: bool,
    },
    CalculationExported {
        path: String,
        bytes: usize,
    },
    DocumentExported {
        document: crate::export::ExportedDocumentPayload,
    },
    // ── LAN WebSocket Pairing & Bidirectional Sync (`parabola-lan-v1`) ─────
    LanStatus {
        status: crate::lan_sync::LanStatusPayload,
    },
    LanPairingSessionOpened {
        offer: crate::lan_sync::PairingSessionOffer,
    },
    LanPairingUriParsed {
        parsed: crate::lan_sync::ParsedPairingUri,
    },
    LanPairRequestBuilt {
        parsed: crate::lan_sync::ParsedPairingUri,
        request: crate::lan_sync::PairRequestPayload,
    },
    LanPairAccepted {
        accepted: crate::lan_sync::PairAcceptedPayload,
    },
    LanPeersList {
        peers: Vec<crate::lan_sync::PublicPeerSummary>,
    },
    LanPeerUpdated {
        peer: crate::lan_sync::PublicPeerSummary,
    },
    LanPeerRevoked {
        peer_id: String,
        revoked: bool,
    },
    LanChallengeCreated {
        challenge_b64: String,
    },
    LanClientAuthComputed {
        hello: crate::lan_sync::ClientAuthHello,
    },
    LanClientAuthVerified {
        verified: crate::lan_sync::ServerAuthVerified,
    },
    LanServerAuthVerified {
        valid: bool,
    },
    LanMessageSealed {
        envelope: crate::vault_crypto::EncryptedEnvelope,
    },
    LanMessageOpened {
        frame: crate::lan_sync::LanMessageFrame,
    },
    LanVaultSnapshotBuilt {
        snapshot: crate::lan_sync::LanVaultSnapshotBundle,
    },
    LanHandoffIngested {
        result: crate::lan_sync::LanHandoffIngestResult,
    },
    CalculationProfiles {
        profiles: Vec<crate::profiles::CalculationProfile>,
    },
    CalculationProfile {
        profile: crate::profiles::CalculationProfile,
        digest: String,
    },
    CalculationProfileDeleted {
        deleted: bool,
    },
    WidgetPresets {
        presets: Vec<crate::widgets::WidgetPresetMeta>,
        slots: Vec<crate::widgets::WidgetSlotMeta>,
    },
    WidgetConfigs {
        configs: Vec<crate::widgets::WidgetConfig>,
    },
    WidgetConfigSaved {
        config: crate::widgets::WidgetConfig,
    },
    WidgetConfigDeleted {
        deleted: bool,
    },
    WidgetSnapshot {
        snapshot: crate::widgets::WidgetSnapshot,
    },
    WidgetTimeline {
        bundle: crate::widgets::WidgetTimelineBundle,
    },
    WatchSnapshot {
        snapshot: crate::watch::WatchSnapshot,
    },
    WatchCommandOutcome {
        outcome: crate::watch::WatchCommandOutcome,
    },
    WidgetAdaptiveCard {
        widget_id: String,
        card: serde_json::Value,
    },
    WidgetCardRendered {
        card: crate::widgets::WidgetRenderCardResult,
    },
    DesktopChartWidgets {
        widgets: Vec<crate::widget_wheel::DesktopChartWidget>,
    },
    DesktopChartWidgetSaved {
        widget: crate::widget_wheel::DesktopChartWidget,
    },
    ChartWheelRendered {
        frame: crate::widget_wheel::ChartWheelFrame,
    },
    ChartWheelTimeline {
        frames: Vec<crate::widget_wheel::ChartWheelFrame>,
    },
    Research(Box<crate::research_intent::ResearchResult>),
}

/// Events are broadcasted to all subscribers. They have no return value.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub enum Event {
    ChartOpened { name: String },
    DaemonSleeping,
    CurrentSkyUpdated { timestamp: i64 },
    NotificationAlertDue {
        alert_id: String,
        title: String,
        body: String,
        deep_link_uri: String,
    },
}

/// Intent wraps either a Command or an Event for IPC transport.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum Intent {
    Command(Command),
    Event(Event),
}

/// For the outer IPC layer
#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum IntentResult {
    CommandResult(CommandResult),
    Error { reason: String },
}

// ─────────────────────────────────────────────────────────────────────────────
// Single-String Intent Parser & In-Process Execution
// ─────────────────────────────────────────────────────────────────────────────

fn resolve_body_ids(body_ids: &[i32]) -> &[i32] {
    if body_ids.is_empty() {
        crate::bodies::DEFAULT_BODY_IDS
    } else {
        body_ids
    }
}

fn resolve_sabian_ayanamsa_id(raw: Option<&str>) -> Result<Option<i32>, String> {
    let Some(s) = raw.map(str::trim).filter(|v| !v.is_empty()) else {
        return Ok(None);
    };
    if s.eq_ignore_ascii_case("tropical")
        || s.eq_ignore_ascii_case("none")
        || s.eq_ignore_ascii_case("null")
    {
        return Ok(None);
    }
    if let Ok(code) = s.parse::<i32>() {
        return Ok(Some(code));
    }
    let lower = s.to_ascii_lowercase();
    for ay in crate::ops::Ayanamsa::all() {
        if ay.label().to_ascii_lowercase() == lower
            || ay.label().to_ascii_lowercase().contains(&lower)
        {
            return Ok(Some(ay.code()));
        }
    }
    Err(format!("Unknown sidereal ayanamsha '{s}'"))
}

fn execute_get_sabian_symbol(
    lon_deg: Option<f64>,
    sign: Option<&str>,
    degree: Option<u8>,
    index: Option<u16>,
    reference: Option<&str>,
) -> CommandResult {
    if let Some(ref_str) = reference.map(str::trim).filter(|s| !s.is_empty()) {
        if let Some(idx) = crate::sabian::parse_sabian_ref(ref_str)
            && let Some(sym) = crate::sabian::sabian_by_index(idx)
        {
            return CommandResult::SabianSymbolResult { symbol: sym };
        }
        return CommandResult::Error {
            reason: format!("Invalid Sabian reference '{ref_str}' (expected e.g. '15° Leo', 'aries-1', 'kb://sabian/aries-1', or 1..=360)"),
        };
    }
    if let Some(idx) = index {
        return match crate::sabian::sabian_by_index(idx) {
            Some(sym) => CommandResult::SabianSymbolResult { symbol: sym },
            None => CommandResult::Error {
                reason: format!("Sabian index {idx} out of valid range 1..=360"),
            },
        };
    }
    if let (Some(sign_str), Some(deg)) = (sign, degree) {
        return match crate::sabian::sabian_by_sign_degree(sign_str, deg) {
            Some(sym) => CommandResult::SabianSymbolResult { symbol: sym },
            None => CommandResult::Error {
                reason: format!("Invalid Sabian sign/degree '{sign_str}' {deg} (degree must be 1..=30)"),
            },
        };
    }
    if let Some(lon) = lon_deg {
        if !lon.is_finite() {
            return CommandResult::Error {
                reason: "Sabian longitude must be finite".to_string(),
            };
        }
        return CommandResult::SabianSymbolResult {
            symbol: crate::sabian::sabian_for_longitude(lon),
        };
    }
    CommandResult::Error {
        reason: "GetSabianSymbol requires one of: reference, index, (sign + degree), or lon_deg"
            .to_string(),
    }
}

#[allow(clippy::too_many_arguments)]
fn execute_get_dasha_timeline(
    jd_ut: f64,
    lat: Option<f64>,
    lon: Option<f64>,
    hsys: &str,
    system: Option<&str>,
    year_basis: Option<&str>,
    seed: Option<&str>,
    max_level: Option<u8>,
    span_years: Option<f64>,
    reference_jd_ut: Option<f64>,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&laminar_one::sidereal::SiderealConfig>,
) -> CommandResult {
    let sys = match crate::dasha::DashaSystem::parse_loose(system.unwrap_or("vimshottari")) {
        Ok(s) => s,
        Err(reason) => return CommandResult::Error { reason },
    };
    let basis = match crate::dasha::DashaYearBasis::parse_loose(
        year_basis.unwrap_or("tropical_365_2422"),
    ) {
        Ok(b) => b,
        Err(reason) => return CommandResult::Error { reason },
    };
    let seed_kind = match crate::dasha::DashaSeed::parse_loose(seed.unwrap_or("moon")) {
        Ok(k) => k,
        Err(reason) => return CommandResult::Error { reason },
    };
    let eff_levels = max_level.unwrap_or(2).clamp(1, 5);
    let eff_span = span_years.unwrap_or(match sys {
        crate::dasha::DashaSystem::Vimshottari => 120.0,
        crate::dasha::DashaSystem::Yogini => 144.0,
        crate::dasha::DashaSystem::Ashtottari => 108.0,
        crate::dasha::DashaSystem::DwisaptatiSama => 72.0,
        crate::dasha::DashaSystem::ShattrimshatSama => 36.0,
    });
    match crate::dasha::compute_chart_dasha_timeline(
        jd_ut,
        lat,
        lon,
        hsys,
        sys,
        basis,
        seed_kind,
        eff_levels,
        eff_span,
        reference_jd_ut,
        sidereal_ayanamsa,
        sidereal_config,
    ) {
        Ok(timeline) => CommandResult::DashaTimeline { timeline },
        Err(reason) => CommandResult::Error { reason },
    }
}

#[allow(clippy::too_many_arguments)]
fn execute_get_dasha_subperiods(
    system: Option<&str>,
    year_basis: Option<&str>,
    birth_jd_ut: f64,
    parent_lord_index: u8,
    parent_unclipped_start_jd: f64,
    parent_end_jd: f64,
    parent_path: &str,
    child_level: u8,
    reference_jd_ut: Option<f64>,
) -> CommandResult {
    let sys = match crate::dasha::DashaSystem::parse_loose(system.unwrap_or("vimshottari")) {
        Ok(s) => s,
        Err(reason) => return CommandResult::Error { reason },
    };
    let basis = match crate::dasha::DashaYearBasis::parse_loose(
        year_basis.unwrap_or("tropical_365_2422"),
    ) {
        Ok(b) => b,
        Err(reason) => return CommandResult::Error { reason },
    };
    match crate::dasha::compute_dasha_subperiods(
        sys,
        basis,
        birth_jd_ut,
        parent_lord_index,
        parent_unclipped_start_jd,
        parent_end_jd,
        parent_path,
        child_level,
        reference_jd_ut,
    ) {
        Ok(periods) => CommandResult::DashaSubperiods { periods },
        Err(reason) => CommandResult::Error { reason },
    }
}

fn execute_get_chart_sabian_symbols(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<&str>,
    body_ids: Option<&[i32]>,
) -> CommandResult {
    let ay_id = match resolve_sabian_ayanamsa_id(sidereal_ayanamsa) {
        Ok(id) => id,
        Err(reason) => return CommandResult::Error { reason },
    };
    let req_bodies = body_ids.unwrap_or(&[]);
    let analysis = match crate::analysis::compute_full_chart_analysis_with_options(
        jd_ut,
        lat,
        lon,
        hsys,
        ay_id,
        None,
        resolve_body_ids(req_bodies),
        None,
    ) {
        Ok(a) => a,
        Err(reason) => return CommandResult::Error { reason },
    };

    let mut placements: Vec<crate::sabian::ChartSabianPlacement> = analysis
        .planets
        .iter()
        .map(|p| crate::sabian::chart_placement(&p.name, p.lon))
        .collect();

    let has_houses = !analysis.cusps.is_empty()
        && !hsys.trim().eq_ignore_ascii_case("0")
        && !hsys.trim().eq_ignore_ascii_case("none");
    if has_houses {
        placements.push(crate::sabian::chart_placement("Ascendant", analysis.asc));
        placements.push(crate::sabian::chart_placement("Descendant", analysis.dsc));
        placements.push(crate::sabian::chart_placement("Midheaven", analysis.mc));
        placements.push(crate::sabian::chart_placement("IC", analysis.ic));
        placements.push(crate::sabian::chart_placement("Vertex", analysis.vertex));
        if let Some(fortune) = analysis.lots.iter().find(|l| l.name == "Fortune") {
            placements.push(crate::sabian::chart_placement("Lot of Fortune", fortune.lon));
        }
    }

    CommandResult::ChartSabianSymbolsResult { jd_ut, placements }
}

/// Executes core computational and lookup commands directly in-process.
/// Daemon-only commands (`OpenChart`, `Shutdown`, `GetDiagnostics`,
/// `GetCurrentSky`) provide clean local behavior/fallbacks here, while
/// `apheliond` adds persistence, scheduler cache, and IPC metrics on top.
pub fn execute_command_core(cmd: &Command) -> CommandResult {
    macro_rules! ok_res {
        ($expr:expr, $variant:ident { $field:ident }) => {
            match $expr {
                Ok($field) => CommandResult::$variant { $field },
                Err(reason) => CommandResult::Error { reason },
            }
        };
        ($expr:expr, box $variant:ident { $field:ident }) => {
            match $expr {
                Ok(val) => CommandResult::$variant { $field: Box::new(val) },
                Err(reason) => CommandResult::Error { reason },
            }
        };
        ($expr:expr, $pat:pat => $variant:ident { $($body:tt)* }) => {
            match $expr {
                Ok($pat) => CommandResult::$variant { $($body)* },
                Err(reason) => CommandResult::Error { reason },
            }
        };
    }
    macro_rules! some_res {
        ($expr:expr, $variant:ident { $field:ident }, $err:expr) => {
            match $expr {
                Some($field) => CommandResult::$variant { $field },
                None => CommandResult::Error { reason: $err.into() },
            }
        };
    }
    macro_rules! ui_prefs {
        ($expr:expr) => {
            ok_res!($expr, UiPreferences { preferences })
        };
    }
    macro_rules! with_vault_root {
        (|$root:ident| $body:expr) => {{
            let $root = crate::ui_theme::resolve_vault_root_dir();
            $body
        }};
    }

    match cmd {
        Command::Ping => CommandResult::Pong,

        Command::OpenChart { name, datetime: _ } => CommandResult::Success {
            message: format!("Opened chart {name} (in-process)"),
        },

        Command::GetCurrentSky => {
            let jd_ut = crate::ops::utc_now_jd();
            let longitudes =
                crate::ops::compute_planet_longitudes(jd_ut, crate::bodies::DEFAULT_BODY_IDS);
            let (_, phase_name) = crate::analysis::moon_phase_info(jd_ut);
            let sun_str = longitudes
                .iter()
                .find(|(n, _)| n == "Sun")
                .map(|(_, l)| {
                    let zp = crate::zodiac::ZodiacPosition::from_lon(*l);
                    format!("{}° {:?}", zp.degrees, zp.sign)
                })
                .unwrap_or_else(|| "?".to_string());
            let moon_str = longitudes
                .iter()
                .find(|(n, _)| n == "Moon")
                .map(|(_, l)| {
                    let zp = crate::zodiac::ZodiacPosition::from_lon(*l);
                    format!("{}° {:?}", zp.degrees, zp.sign)
                })
                .unwrap_or_else(|| "?".to_string());
            CommandResult::CurrentSky {
                timestamp: chrono::Utc::now().timestamp(),
                summary: format!("Sun {sun_str} • Moon {moon_str} ({phase_name})"),
            }
        }

        Command::SubscribeEvents => CommandResult::Error {
            reason: "SubscribeEvents is only supported over an apheliond IPC stream".to_string(),
        },

        Command::GetDiagnostics => {
            let recent = crate::runtime::get_flight_record_summary();
            let recent_errors = recent
                .iter()
                .filter(|e| e.status.starts_with("Error"))
                .count();
            let ephe_status = build_ephemeris_status_info();
            let mut metrics = std::collections::HashMap::new();
            metrics.insert("mode".to_string(), "in-process".to_string());
            metrics.insert("ephemeris_source".to_string(), ephe_status.ephemeris_source);
            metrics.insert("ephemeris_profile".to_string(), ephe_status.profile);
            metrics.insert(
                "ephemeris_blob_mib".to_string(),
                format!("{:.2} MiB", ephe_status.size_mib),
            );
            metrics.insert(
                "ephemeris_span".to_string(),
                format!("{}..{}", ephe_status.start_year, ephe_status.end_year),
            );
            metrics.insert(
                "ephemeris_entries".to_string(),
                ephe_status.entry_count.to_string(),
            );
            metrics.insert(
                "swe_version".to_string(),
                crate::analysis::swe_version_string(),
            );
            metrics.insert(
                "cities_loaded".to_string(),
                crate::location::LOCATIONS_DB.count.to_string(),
            );
            metrics.insert(
                "flight_record_entries".to_string(),
                recent.len().to_string(),
            );
            metrics.insert(
                "flight_record_recent_errors".to_string(),
                recent_errors.to_string(),
            );
            CommandResult::Diagnostics { metrics }
        }

        Command::GetFlightRecord => CommandResult::FlightRecord {
            entries: crate::runtime::get_flight_record_summary(),
        },

        Command::Shutdown => CommandResult::Success {
            message: "In-process mode (no daemon running)".to_string(),
        },

        Command::ResolveLocalDateTime {
            year,
            month,
            day,
            hour,
            minute,
            second,
            location_name,
        } => {
            match crate::analysis::resolve_local_datetime_smart(
                *year,
                *month,
                *day,
                *hour,
                *minute,
                *second,
                location_name,
            ) {
                Some(resolved) => CommandResult::ResolvedDateTime(resolved),
                None => CommandResult::Error {
                    reason: format!(
                        "Could not resolve \"{location_name}\" (or the date/time is invalid)"
                    ),
                },
            }
        }

        Command::GetChartPlanets { jd_ut, body_ids } => CommandResult::ChartPlanets {
            planets: crate::ops::compute_planet_positions(*jd_ut, resolve_body_ids(body_ids)),
        },

        Command::GetChartHouses {
            jd_ut,
            lat,
            lon,
            hsys,
        } => {
            let hsys_code = hsys.chars().next().map(|c| c as i32).unwrap_or('W' as i32);
            some_res!(
                crate::ops::compute_houses_at(*jd_ut, *lat, *lon, hsys_code),
                ChartHouses { houses },
                "Could not compute houses for this chart"
            )
        }

        Command::GetChartAnalysis {
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            body_ids,
            sidereal_config,
            options,
        } => ok_res!(
            crate::analysis::compute_full_chart_analysis_with_options(
                *jd_ut,
                *lat,
                *lon,
                hsys,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
                if body_ids.is_empty() && options.is_some() {
                    &[]
                } else {
                    resolve_body_ids(body_ids)
                },
                options.as_ref(),
            ),
            ChartAnalysis { analysis }
        ),

        Command::GetVargaChart {
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            body_ids,
            sidereal_config,
            options,
            division,
            conventions,
        } => {
            let eff_aya = sidereal_ayanamsa.or_else(|| {
                if options.as_ref().is_some_and(|o| o.zodiac_mode == "tropical")
                    && sidereal_config.is_none()
                {
                    None
                } else if sidereal_config.is_none() {
                    Some(laminar_one::bindings::SE_SIDM_LAHIRI as i32)
                } else {
                    None
                }
            });
            let mut opts_eff = options.clone().unwrap_or_default();
            opts_eff.varga_division = division.code().to_string();
            if let Some(conv) = conventions {
                opts_eff.varga_conventions = conv.clone();
            }
            if eff_aya.is_some() || sidereal_config.is_some() {
                opts_eff.zodiac_mode = "sidereal".to_string();
                if let Some(a) = eff_aya {
                    opts_eff.sidereal_ayanamsa = Some(a);
                }
            }
            ok_res!(
                crate::analysis::compute_full_chart_analysis_with_options(
                    *jd_ut,
                    *lat,
                    *lon,
                    hsys,
                    eff_aya,
                    sidereal_config.as_ref(),
                    if body_ids.is_empty() {
                        crate::bodies::DEFAULT_BODY_IDS
                    } else {
                        resolve_body_ids(body_ids)
                    },
                    Some(&opts_eff),
                )
                .map(|mut a| {
                    if *division == crate::vedic::varga::VargaDivision::D1 && a.varga_division.is_none() {
                        a = crate::vedic::varga::project_analysis_to_varga(
                            &a,
                            *division,
                            &opts_eff.varga_conventions,
                            Some(&opts_eff),
                        );
                    }
                    a
                }),
                ChartAnalysis { analysis }
            )
        }

        Command::GetCityCoordinates { name } => {
            if let Some((lat, lon)) = crate::ops::lookup_city(name) {
                CommandResult::CityCoordinates { lat, lon }
            } else if let Some(city) = crate::analysis::search_cities(name, 1).into_iter().next() {
                CommandResult::CityCoordinates {
                    lat: city.lat,
                    lon: city.lon,
                }
            } else {
                CommandResult::Error {
                    reason: format!("City not found: {name}"),
                }
            }
        }

        Command::SearchCities { query, limit } => CommandResult::Cities {
            cities: crate::analysis::search_cities(query, *limit),
        },

        Command::FindPlanetIngress {
            jd_start,
            jd_end,
            planet_id,
            target_lon,
            forward,
        } => some_res!(
            crate::ops::find_planet_ingress(*jd_start, *jd_end, *planet_id, *target_lon, *forward),
            PlanetIngress { jd },
            "No ingress found in the given window"
        ),

        Command::GetZrPeriods {
            jd_ut,
            lat,
            lon,
            hsys,
            span_years,
            use_spirit,
            lot_index,
            body_ids,
            sidereal_ayanamsa,
            sidereal_config,
        } => {
            let hsys_code = hsys.chars().next().map(|c| c as i32).unwrap_or('P' as i32);
            let resolved_lot = lot_index.unwrap_or(if *use_spirit { 1 } else { 0 });
            ok_res!(
                crate::analysis::zr_periods_for_chart_lot_with_sidereal(
                    *jd_ut,
                    *lat,
                    *lon,
                    hsys_code,
                    *span_years,
                    resolved_lot,
                    *sidereal_ayanamsa,
                    sidereal_config.as_ref(),
                    resolve_body_ids(body_ids),
                ),
                (l1, l2) => ZrPeriods { l1, l2 }
            )
        }

        Command::GetZrSubperiods {
            parent_start_jd,
            parent_end_jd,
            parent_sign,
            level,
        } => some_res!(
            crate::ops::zr_subperiods_for_period(*parent_start_jd, *parent_end_jd, parent_sign, *level),
            ZrSubperiods { periods },
            format!("Could not compute L{level} subperiods (bad level or sign \"{parent_sign}\")")
        ),

        Command::GetBodyRegistry => CommandResult::BodyRegistry {
            bodies: crate::bodies::KNOWN_BODIES
                .iter()
                .map(|b| (b.id, b.name.to_string()))
                .collect(),
            default_body_ids: crate::bodies::DEFAULT_BODY_IDS.to_vec(),
        },

        Command::ListBodyCategories { body_ids } => with_vault_root!(|root| CommandResult::BodyCategories {
            categories: crate::body_category_store::list_in_root(&root, body_ids),
        }),
        Command::SaveBodyCategory(edit) => with_vault_root!(|root| ok_res!(
            crate::body_category_store::save_in_root(&root, edit.clone()),
            BodyCategory { category }
        )),
        Command::DeleteBodyCategory { id } => with_vault_root!(|root| ok_res!(
            crate::body_category_store::delete_in_root(&root, id)
                .map(|()| crate::body_category_store::list_in_root(&root, &[])),
            BodyCategories { categories }
        )),
        Command::ApplyBodyCategory { id, mode, body_ids } => with_vault_root!(|root| ok_res!(
            crate::body_category_store::apply_in_root(&root, id, *mode, body_ids),
            BodySelection { body_ids }
        )),

        Command::GetSystemCatalog => CommandResult::SystemCatalog {
            catalog: crate::analysis::get_system_catalog(),
        },
        Command::GetZodiacCatalog => CommandResult::ZodiacCatalog {
            catalog: crate::knowledge_zodiac::zodiac_catalog(),
        },
        Command::GetLunarMansionStars { jd_ut } => ok_res!(
            crate::lunar_mansions::star_mansion_starts(*jd_ut),
            LunarMansionStars { starts }
        ),

        Command::GetAcgLines {
            jd_ut,
            max_orb_deg,
            body_ids,
        } => CommandResult::AcgLines {
            lines: crate::ops::acg_lines_for_chart(
                *jd_ut,
                *max_orb_deg,
                resolve_body_ids(body_ids),
            ),
        },

        Command::GetAcgMapData {
            jd_ut,
            max_orb_deg,
            body_ids,
        } => CommandResult::AcgMapData {
            map: crate::analysis::compute_acg_map_data(
                *jd_ut,
                *max_orb_deg,
                resolve_body_ids(body_ids),
            ),
        },

        Command::GetAcgParans { jd_ut, body_ids } => CommandResult::AcgParans {
            parans: crate::analysis::compute_acg_parans(*jd_ut, resolve_body_ids(body_ids)),
        },

        Command::ExplainAcgFeature {
            topic,
            planet_a,
            angle_a,
            planet_b,
            angle_b,
            lat_deg,
        } => CommandResult::AcgExplanation {
            explanation: crate::acg::explain_acg_feature(
                topic,
                planet_a.as_deref(),
                angle_a.as_deref(),
                planet_b.as_deref(),
                angle_b.as_deref(),
                *lat_deg,
            ),
        },

        Command::GetLunations {
            jd_center,
            days_before,
            days_after,
            sidereal_ayanamsa,
            sidereal_config,
        } => ok_res!(
            crate::analysis::compute_lunation_context_out_with_sidereal(
                *jd_center,
                *days_before,
                *days_after,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
            ),
            out => Lunations { events: out.events }
        ),

        Command::GetLunationContext {
            jd_event,
            days_before,
            days_after,
            sidereal_ayanamsa,
            sidereal_config,
        } => ok_res!(
            crate::analysis::compute_lunation_context_out_with_sidereal(
                *jd_event,
                *days_before,
                *days_after,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
            ),
            LunationContext { context }
        ),

        Command::ListCases => CommandResult::CasesList {
            cases: crate::cases::list_cases(),
        },

        Command::GetCase { case_id } => some_res!(
            crate::cases::get_case(case_id),
            CaseDetail { case },
            format!("Case '{case_id}' not found")
        ),

        Command::FindCase { query } => some_res!(
            crate::connections::find_case(&crate::cases::resolve_vault_cases_dir(), query),
            CaseDetail { case },
            format!("No saved chart matches '{query}'")
        ),

        Command::CreateCase {
            title,
            category,
            summary,
            tags,
            subject_pronouns,
            initial_chart,
        } => ok_res!(
            crate::cases::create_case(
                title,
                category,
                summary,
                tags.clone(),
                subject_pronouns.clone(),
                initial_chart.clone(),
            ),
            CaseDetail { case }
        ),

        Command::UpdateCaseMeta {
            case_id,
            title,
            category,
            summary,
            tags,
            primary_chart_id,
        } => ok_res!(
            crate::cases::update_case_meta(
                case_id,
                title.clone(),
                category.clone(),
                summary.clone(),
                tags.clone(),
                primary_chart_id.clone(),
            ),
            CaseDetail { case }
        ),

        Command::DeleteCase { case_id } => ok_res!(
            crate::cases::delete_case(case_id),
            () => Success { message: format!("Deleted case '{case_id}'") }
        ),

        Command::UpsertCaseChart { case_id, chart } => ok_res!(
            crate::cases::upsert_case_chart(case_id, chart.clone()),
            CaseDetail { case }
        ),

        Command::DeleteCaseChart { case_id, chart_id } => ok_res!(
            crate::cases::delete_case_chart(case_id, chart_id),
            CaseDetail { case }
        ),

        Command::UpsertCaseNote {
            case_id,
            note_id,
            title,
            content,
            linked_chart_id,
            pinned,
        } => ok_res!(
            crate::cases::upsert_case_note(
                case_id,
                note_id.clone(),
                title,
                content,
                linked_chart_id.clone(),
                *pinned,
            ),
            CaseDetail { case }
        ),

        Command::DeleteCaseNote { case_id, note_id } => ok_res!(
            crate::cases::delete_case_note(case_id, note_id),
            CaseDetail { case }
        ),

        Command::SetCaseFamilyLinks { case_id, links } => ok_res!(
            crate::cases::set_case_family_links(case_id, links.clone()),
            CaseDetail { case }
        ),

        Command::GetCaseFamilyPatterns { case_id } => match crate::cases::get_case(case_id) {
            Some(case) => CommandResult::CaseFamilyPatterns {
                generations: crate::cases::family_generations(&case),
                patterns: crate::family_patterns::compute_family_patterns(&case),
            },
            None => CommandResult::Error { reason: format!("Case '{case_id}' not found") },
        },

        Command::UpsertCaseSheet { case_id, sheet_id, title, columns, rows, source } => ok_res!(
            crate::cases::upsert_case_sheet(case_id, sheet_id.clone(), title, columns.clone(), rows.clone(), source.clone()),
            CaseDetail { case }
        ),

        Command::DeleteCaseSheet { case_id, sheet_id } => ok_res!(
            crate::cases::delete_case_sheet(case_id, sheet_id),
            CaseDetail { case }
        ),

        Command::BuildCaseChartSheet { case_id, fields } => match crate::cases::get_case(case_id) {
            Some(case) => match crate::family_patterns::build_case_chart_sheet(&case, fields) {
                Ok((columns, rows)) => CommandResult::CaseChartSheet { columns, rows },
                Err(reason) => CommandResult::Error { reason },
            },
            None => CommandResult::Error { reason: format!("Case '{case_id}' not found") },
        },

        Command::SaveCaseZrPage {
            case_id,
            zr_id,
            title,
            chart_id,
            lot_index,
            lot_name,
            span_years,
            expanded_keys,
            notes,
        } => ok_res!(
            crate::cases::save_case_zr_page(
                case_id,
                zr_id.clone(),
                title,
                chart_id,
                *lot_index,
                lot_name,
                *span_years,
                expanded_keys.clone(),
                notes,
            ),
            CaseDetail { case }
        ),

        Command::DeleteCaseZrPage { case_id, zr_id } => ok_res!(
            crate::cases::delete_case_zr_page(case_id, zr_id),
            CaseDetail { case }
        ),

        Command::AttachCaseMedia {
            case_id,
            source_path,
            caption,
            display_name,
        } => ok_res!(
            crate::cases::attach_case_media_with_name(
                case_id,
                source_path,
                caption,
                display_name.as_deref(),
            ),
            CaseDetail { case }
        ),

        Command::DeleteCaseMedia { case_id, media_id } => ok_res!(
            crate::cases::delete_case_media(case_id, media_id),
            CaseDetail { case }
        ),

        Command::CompareCharts { query_a, query_b } => CommandResult::ChartComparisonResult {
            comparison: crate::sparse::compute_chart_comparison(query_a, query_b),
        },

        Command::GetSparseChart { query } => ok_res!(
            crate::sparse::compute_sparse_chart_checked(query),
            SparseChart { analysis }
        ),

        Command::GetYearEphemeris {
            year,
            lat,
            lon,
            sidereal_ayanamsa,
            body_ids,
            sidereal_config,
        } => ok_res!(
            crate::sparse::compute_year_ephemeris_with_sidereal(
                *year,
                *lat,
                *lon,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
                body_ids,
            ),
            YearEphemeris { breakdown }
        ),

        Command::GetActualSkyFrame { jd_ut, lat, lon, topocentric, body_ids, band_deg, bodies_only } => {
            ok_res!(
                crate::actual_sky::compute_actual_sky_frame(*jd_ut, *lat, *lon, *topocentric, body_ids.as_deref(), *band_deg, *bodies_only),
                ActualSkyFrame { frame }
            )
        }

        Command::GetCometEvents { jd_ut, lat, lon, window_days } => {
            ok_res!(
                Ok(crate::guest_stars::visible_comet_events(*jd_ut, *lat, *lon, *window_days)),
                CometEvents { events }
            )
        }

        Command::GetAlmanac { start, days, tz, sidereal_ayanamsa } => ok_res!(
            crate::almanac::compute_almanac(start, *days, tz, *sidereal_ayanamsa),
            Almanac { days }
        ),

        Command::FindAlmanacBestDays { job, start, days, tz, sidereal_ayanamsa, limit } => ok_res!(
            crate::almanac::best_days(job, start, *days, tz, *sidereal_ayanamsa, *limit),
            AlmanacBestDays { days }
        ),
        Command::GetCyclicIndex { jd_ut, start_jd, end_jd, step_days, extremum_window_days } => {
            let range = match (start_jd, end_jd, step_days) {
                (Some(a), Some(b), Some(s)) => Some((*a, *b, *s)),
                _ => None,
            };
            ok_res!(
                crate::cyclic_index::cyclic_index_report(*jd_ut, range, *extremum_window_days),
                CyclicIndex { report }
            )
        }

        Command::GetHumanDesignChart { jd_ut } => {
            if crate::ui_theme::is_experiment_unlocked("human_design") {
                ok_res!(crate::human_design::compute_human_design(*jd_ut), HumanDesignChart { chart })
            } else {
                CommandResult::Error { reason: "The Human Design lens is not switched on".into() }
            }
        }

        Command::ComputeNumerology { year, month, day, tradition, name } => {
            if crate::ui_theme::is_experiment_unlocked(crate::numerology::EXPERIMENT_ID) {
                ok_res!(
                    crate::numerology::compute(*year, *month, *day, tradition, name.as_deref()),
                    Numerology { profile }
                )
            } else {
                CommandResult::Error { reason: "The numerology lens is not switched on".into() }
            }
        }

        // Removing stays possible after the lens is switched off; saving does not.
        Command::SetChartNumerology { case_id, chart_id, profile } => {
            if profile.is_some() && !crate::ui_theme::is_experiment_unlocked(crate::numerology::EXPERIMENT_ID) {
                CommandResult::Error { reason: "The numerology lens is not switched on".into() }
            } else {
                ok_res!(
                    crate::cases::set_chart_numerology(case_id, chart_id, profile.as_ref()),
                    CaseDetail { case }
                )
            }
        }

        Command::GetPlanetariumFrame {
            jd_ut,
            lat,
            lon,
            hsys,
            body_ids,
        } => CommandResult::PlanetariumFrame {
            frame: crate::planetarium::compute_planetarium_frame(
                *jd_ut,
                *lat,
                *lon,
                hsys,
                resolve_body_ids(body_ids),
            ),
        },

        Command::EncodeChartShareQr {
            case_id,
            chart_id,
            chart,
        } => ok_res!(
            crate::share::encode_chart_share_qr(
                case_id.as_deref(),
                chart_id.as_deref(),
                chart.clone(),
            ),
            ShareQr { bundle }
        ),

        Command::EncodeChartCode { case_id, chart_id, data, dark, caption } => {
            let resolved = match (data, case_id) {
                (Some(d), _) => Ok((d.clone(), caption.clone().unwrap_or_default())),
                (None, Some(cid)) => crate::chart_code::data_for_case(cid, chart_id.as_deref()),
                (None, None) => Err("EncodeChartCode needs a case_id or chart data".to_string()),
            };
            match resolved.and_then(|(d, title)| {
                let code = crate::chart_code::encode(&d)?;
                let cap = caption.clone().or(Some(title)).filter(|c| !c.trim().is_empty());
                let svg = crate::chart_code::to_svg(&code, 512.0, *dark, cap.as_deref());
                Ok(CommandResult::ChartCode { code, data: d, svg })
            }) {
                Ok(r) => r,
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::DecodeChartCode { image_path } => match image::open(image_path)
            .map_err(|e| format!("Could not open that picture: {e}"))
            .and_then(|img| crate::chart_code::decode_image(&img))
            .and_then(|d| Ok((crate::chart_code::to_chart_input(&d, "From a Chart Code")?, d)))
        {
            Ok((chart, data)) => CommandResult::ChartCodeDecoded { data, chart },
            Err(reason) => CommandResult::Error { reason },
        },

        Command::EncodeCaseShareQr {
            case_id,
            include_notes,
            include_zr,
        } => ok_res!(
            crate::share::encode_case_share_qr(case_id, *include_notes, *include_zr),
            ShareQr { bundle }
        ),

        Command::EncodeTextQr { text } => {
            ok_res!(crate::share::encode_text_qr_matrix(text), TextQr { frame })
        }

        Command::DecodeQrImage { image_path } => {
            ok_res!(crate::share::decode_qr_image_file(image_path), DecodedQrPayloads { payloads })
        }

        Command::InspectSharePayload { payloads } => {
            ok_res!(crate::share::inspect_share_payload(payloads), ShareInspection { inspection })
        }

        Command::ImportSharePayload {
            payloads,
            target_case_id,
        } => ok_res!(
            crate::share::import_share_payload(payloads, target_case_id.as_deref()),
            CaseDetail { case }
        ),

        Command::GetQrThemes => CommandResult::QrThemes {
            themes: crate::share::get_qr_themes(),
        },

        Command::RenderShareQrPng {
            case_id,
            chart_id,
            chart,
            include_notes,
            include_zr,
            frame_index,
            theme_id,
            output_path,
        } => {
            let bundle_res = if chart.is_some() || chart_id.is_some() {
                crate::share::encode_chart_share_qr(
                    case_id.as_deref(),
                    chart_id.as_deref(),
                    chart.clone(),
                )
            } else if let Some(cid) = case_id {
                crate::share::encode_case_share_qr(cid, *include_notes, *include_zr)
            } else {
                Err("RenderShareQrPng requires case_id, chart_id, or chart".to_string())
            };
            ok_res!(
                bundle_res.and_then(|bundle| {
                    let resolved = crate::share::resolve_qr_theme(theme_id.as_deref());
                    crate::share::render_qr_themed_png_file(
                        &bundle,
                        *frame_index,
                        Some(&resolved.id),
                        output_path,
                    )
                    .map(|path| (path, resolved.id, bundle.hash8))
                }),
                (path, theme_id, hash8) => QrPngExported { path, theme_id, hash8 }
            )
        }

        Command::ExportShareBundleFile {
            case_id,
            chart_id,
            chart,
            include_notes,
            include_zr,
            include_photos,
            output_path,
        } => ok_res!(
            crate::share::export_share_bundle_file_with_photos(
                case_id.as_deref(),
                chart_id.as_deref(),
                chart.clone(),
                *include_notes,
                *include_zr,
                *include_photos,
                output_path,
            ),
            (path, title, hash8) => ShareBundleExported { path, title, hash8 }
        ),

        Command::InspectShareBundleFile { file_path } => ok_res!(
            crate::share::inspect_share_bundle_file(file_path),
            ShareInspection { inspection }
        ),

        Command::ImportShareBundleFile {
            file_path,
            target_case_id,
        } => ok_res!(
            crate::share::import_share_bundle_file(file_path, target_case_id.as_deref()),
            CaseDetail { case }
        ),

        Command::GetCastStageState => CommandResult::CastStage {
            state: crate::cast::get_cast_stage_state(),
        },

        Command::UpdateCastStageState { patch } => {
            ok_res!(crate::cast::update_cast_stage_state(patch), CastStage { state })
        }

        Command::ApplyCastRemoteAction {
            action,
            delta_days,
            delta_x,
            delta_y,
            zoom_factor,
            view_mode,
            planet_index,
        } => ok_res!(
            crate::cast::apply_cast_remote_action(
                action,
                *delta_days,
                *delta_x,
                *delta_y,
                *zoom_factor,
                view_mode.as_deref(),
                *planet_index,
            ),
            CastStage { state }
        ),

        Command::GetEphemerisStatus => CommandResult::EphemerisStatus {
            status: build_ephemeris_status_info(),
        },

        Command::MountEphemerisBlob { file_path } => ok_res!(
            laminar_one::mount_external_ephe_blob(file_path),
            _ => EphemerisStatus { status: build_ephemeris_status_info() }
        ),

        Command::GetAsteroidCatalogStatus => CommandResult::AsteroidCatalogStatus {
            status: crate::asteroid_dlc::status(),
        },
        Command::ProbeAudio { path, buckets } => ok_res!(
            crate::audio_edit::probe_audio(path, (*buckets).clamp(1, 20_000)),
            AudioProbed { info }
        ),
        Command::RenderAudio { project, output_path } => ok_res!(
            crate::audio_edit::render_audio(project, output_path),
            AudioRendered { result }
        ),
        Command::GetTwilightReport { jd_ut, lat, lon } => ok_res!(
            crate::twilight::analyze_twilight(*jd_ut, *lat, *lon),
            TwilightReport { report }
        ),
        Command::GetSkyEvents { jd_start, jd_end, kinds, lat, lon, alt_m } => {
            laminar_one::ensure_ephe_blob_mounted();
            let obs = match (lat, lon) {
                (Some(lat), Some(lon)) => Some(crate::sky_events::Observer { lat: *lat, lon: *lon, alt_m: alt_m.unwrap_or(0.0) }),
                _ => None,
            };
            ok_res!(
                crate::sky_events::scan_sky_events(*jd_start, *jd_end, kinds, obs),
                SkyEvents { events }
            )
        }
        Command::GetNightSky { jd_ut, lat, lon } => {
            laminar_one::ensure_ephe_blob_mounted();
            ok_res!(crate::stargazing::night_report(*jd_ut, *lat, *lon), NightSky { report })
        }
        Command::GetStargazingOutlook { jd_start, jd_end, lat, lon, min_planets, kinds } => {
            laminar_one::ensure_ephe_blob_mounted();
            ok_res!(
                crate::stargazing::stargazing_outlook(*jd_start, *jd_end, *lat, *lon, *min_planets, kinds),
                StargazingOutlook { events }
            )
        }
        Command::FindPlanetParades { jd_start, jd_end, lat, lon, min_planets, include_moon } => {
            laminar_one::ensure_ephe_blob_mounted();
            ok_res!(
                crate::stargazing::find_planet_parades(*jd_start, *jd_end, *lat, *lon, *min_planets, *include_moon),
                PlanetParades { parades }
            )
        }
        Command::GetMeteorShowers { year, lat, lon } => {
            laminar_one::ensure_ephe_blob_mounted();
            ok_res!(crate::stargazing::meteor_showers(*year, *lat, *lon), MeteorShowers { showers })
        }
        Command::GetMilkyWaySeason { jd_start, jd_end, lat, lon, limit } => {
            laminar_one::ensure_ephe_blob_mounted();
            ok_res!(
                crate::stargazing::milky_way_season(*jd_start, *jd_end, *lat, *lon, *limit),
                MilkyWaySeason { season }
            )
        }
        Command::InstallAsteroidCatalog => ok_res!(
            crate::asteroid_dlc::install_from_staging(),
            AsteroidCatalogStatus { status }
        ),
        Command::RemoveAsteroidCatalog => ok_res!(
            crate::asteroid_dlc::remove(),
            AsteroidCatalogStatus { status }
        ),

        Command::GetSupportLinks => CommandResult::SupportLinks {
            links: crate::support::default_support_links(),
        },

        Command::GetSiderealCatalog { ayanamsha } => {
            execute_get_sidereal_catalog(ayanamsha.as_deref())
        }

        Command::InspectSiderealAyanamsha {
            key,
            jd_ut,
            config,
        } => execute_inspect_sidereal_ayanamsha(key, *jd_ut, config.as_ref()),

        Command::CompareSiderealConfigs {
            jd_ut,
            configs,
            specs,
            body_ids,
            sweep_start_year,
            sweep_end_year,
            sweep_steps,
        } => execute_compare_sidereal_configs(
            *jd_ut,
            configs,
            specs,
            resolve_body_ids(body_ids),
            *sweep_start_year,
            *sweep_end_year,
            *sweep_steps,
        ),

        Command::GetSiderealDiagnostics { jd_ut, config } => {
            execute_get_sidereal_diagnostics(*jd_ut, config)
        }

        Command::RunSiderealBenchmark => CommandResult::SiderealBenchmark {
            suite: laminar_one::sidereal::run_sidereal_benchmarks(),
        },

        Command::ListSiderealPresets => CommandResult::SiderealPresets {
            presets: crate::cases::list_saved_sidereal_presets(),
        },

        Command::SaveSiderealPreset { preset } => ok_res!(
            crate::cases::save_sidereal_preset(preset.clone()),
            SiderealPresets { presets }
        ),

        Command::DeleteSiderealPreset { id } => ok_res!(
            crate::cases::delete_sidereal_preset(id),
            SiderealPresets { presets }
        ),

        Command::ProbeMediaCapabilities => CommandResult::MediaCapabilities {
            report: crate::media_production::probe_media_capabilities(),
        },

        Command::StartMediaSession { config } => ok_res!(
            crate::media_production::start_media_session(config.clone()),
            MediaSession { snapshot }
        ),

        Command::StepMediaClock { session_id, frames } => ok_res!(
            crate::media_production::step_media_clock_and_render(session_id, *frames),
            MediaFrame { frame }
        ),

        Command::SeekMediaClock {
            session_id,
            timestamp_sec,
            frame_index,
        } => ok_res!(
            crate::media_production::seek_media_clock_and_render(
                session_id,
                *timestamp_sec,
                *frame_index,
            ),
            MediaFrame { frame }
        ),

        Command::SetMediaPlaybackState {
            session_id,
            paused,
            frame_rate,
        } => ok_res!(
            crate::media_production::set_media_playback_state(session_id, *paused, *frame_rate),
            MediaSession { snapshot }
        ),

        Command::UpsertMediaOverlay {
            session_id,
            overlay,
        } => ok_res!(
            crate::media_production::upsert_media_overlay(session_id, overlay.clone()),
            MediaFrame { frame }
        ),

        Command::RemoveMediaOverlay {
            session_id,
            overlay_id,
        } => ok_res!(
            crate::media_production::remove_media_overlay(session_id, overlay_id),
            MediaFrame { frame }
        ),

        Command::UpdateMediaScene { session_id, patch } => ok_res!(
            crate::media_production::update_media_scene(session_id, patch.clone()),
            MediaFrame { frame }
        ),

        Command::StopMediaSession { session_id } => ok_res!(
            crate::media_production::stop_media_session(session_id),
            MediaSession { snapshot }
        ),

        Command::RenderMediaProduction { spec } => ok_res!(
            crate::media_production::render_media_production(spec),
            MediaProduction { result }
        ),
        Command::CompileMotionScript { source, options } => ok_res!(
            crate::motion_script::compile_motion_script(source, options),
            MotionScriptCompiled { compiled }
        ),

        Command::RunMediaFeasibilitySuite { options } => ok_res!(
            crate::media_production::run_media_feasibility_suite(options),
            MediaFeasibilitySuite { suite }
        ),

        Command::RunMediaDeterminismSuite { surface } => ok_res!(
            crate::media_production::run_determinism_and_reliability_suite(*surface),
            MediaDeterminismSuite { report }
        ),

        Command::FindCelestialPatterns { query } => ok_res!(
            crate::patterns::find_celestial_patterns(query),
            CelestialPatternSearch { result }
        ),

        Command::BuildPresetPatternQuery {
            preset_key,
            case_id,
            chart_id,
            reference_jd_ut,
            sidereal_ayanamsa,
            sidereal_config,
        } => ok_res!(
            crate::patterns::build_preset_pattern_query(
                preset_key,
                case_id.as_deref(),
                chart_id.as_deref(),
                *reference_jd_ut,
                *sidereal_ayanamsa,
                sidereal_config.clone(),
            ),
            PresetPatternQuery { query }
        ),

        Command::ExtractChartPattern {
            jd_ut,
            mode,
            max_clauses,
            orb_deg,
            include_moon,
            sidereal_ayanamsa,
            sidereal_config,
        } => ok_res!(
            crate::patterns::extract_chart_pattern(
                *jd_ut,
                mode,
                *max_clauses,
                *orb_deg,
                *include_moon,
                *sidereal_ayanamsa,
                sidereal_config.clone(),
            ),
            ExtractedPattern { query }
        ),

        Command::EvaluatePatternAlerts {
            lookahead_days,
            case_id,
            include_natal_returns,
            reference_jd_ut,
        } => ok_res!(
            crate::patterns::evaluate_pattern_alerts(
                *lookahead_days,
                case_id.as_deref(),
                *include_natal_returns,
                *reference_jd_ut,
            ),
            PatternAlerts { evaluation }
        ),

        Command::ListPatternWatches => CommandResult::PatternWatches {
            watches: crate::patterns::list_pattern_watches(),
        },

        Command::SavePatternWatch { watch } => ok_res!(
            crate::patterns::save_pattern_watch(watch.clone()),
            PatternWatches { watches }
        ),

        Command::DeletePatternWatch { id } => ok_res!(
            crate::patterns::delete_pattern_watch(id),
            PatternWatches { watches }
        ),

        Command::ListKnowledgeArticles {
            category,
            search,
            lenses,
            tag,
            lang,
        } => CommandResult::KnowledgeArticles {
            articles: crate::knowledge_i18n::list_knowledge_articles_filtered_localized(
                category.as_deref(),
                search.as_deref(),
                lenses.as_deref(),
                tag.as_deref(),
                true,
                lang.as_deref(),
            ),
        },

        Command::SuggestNext { focus, seed } => CommandResult::SuggestionResult {
            suggestion: crate::kb_index::suggest_in_root(
                &crate::ui_theme::resolve_vault_root_dir(),
                focus,
                chrono::Utc::now().timestamp(),
                *seed,
            ),
        },
        Command::RecordInterest { node, kind } => {
            let kind = match kind.as_str() {
                "focus" => crate::kb_index::InterestKind::Focus,
                "follow" => crate::kb_index::InterestKind::Follow,
                "ignore" => crate::kb_index::InterestKind::Ignore,
                other => {
                    return CommandResult::Error {
                        reason: format!("RecordInterest kind is focus, follow or ignore, not '{other}'"),
                    }
                }
            };
            match crate::kb_index::record_in_root(
                &crate::ui_theme::resolve_vault_root_dir(),
                node,
                kind,
                chrono::Utc::now().timestamp(),
            ) {
                Ok(()) => CommandResult::Success { message: "Recorded".into() },
                Err(reason) => CommandResult::Error { reason },
            }
        }
        Command::GetLotInfo { lot } => some_res!(
            crate::kb_index::lot_info(lot),
            LotInfoResult { lot },
            format!("Unknown lot '{lot}'")
        ),
        Command::GetTopicMatrix => CommandResult::TopicMatrixResult {
            topics: crate::kb_index::topics().to_vec(),
        },

        Command::GetKnowledgeArticle { slug, lang } => some_res!(
            crate::knowledge_i18n::get_knowledge_article_localized(slug, lang.as_deref()),
            KnowledgeArticleResult { article },
            format!("Knowledgebase article '{slug}' not found")
        ),

        Command::GetYearOfLife { age } => some_res!(
            crate::knowledge::get_year_of_life_article(*age),
            KnowledgeArticleResult { article },
            format!("Year of life age {age} out of supported range 0..={}", crate::knowledge::MAX_YEAR_OF_LIFE_AGE)
        ),

        Command::GetSabianSymbol {
            lon_deg,
            sign,
            degree,
            index,
            reference,
        } => execute_get_sabian_symbol(
            *lon_deg,
            sign.as_deref(),
            *degree,
            *index,
            reference.as_deref(),
        ),

        Command::ListSabianSymbols { sign, query } => CommandResult::SabianSymbolsListed {
            symbols: crate::sabian::list_sabian_symbols(sign.as_deref(), query.as_deref()),
        },

        Command::GetChartSabianSymbols {
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            body_ids,
        } => execute_get_chart_sabian_symbols(
            *jd_ut,
            *lat,
            *lon,
            hsys,
            sidereal_ayanamsa.as_deref(),
            body_ids.as_deref(),
        ),

        Command::UpsertUserKnowledgeArticle { article } => ok_res!(
            crate::knowledge::upsert_user_knowledge_article(article.clone()),
            KnowledgeArticleResult { article }
        ),

        Command::DeleteUserKnowledgeArticle { slug } => ok_res!(
            crate::knowledge::delete_user_knowledge_article(slug),
            deleted => KnowledgeDeleted { slug: slug.clone(), deleted }
        ),

        Command::AddKnowledgeFactoid { slug, factoid } => ok_res!(
            crate::knowledge::add_knowledge_factoid(slug, factoid.clone()),
            KnowledgeArticleResult { article }
        ),

        Command::DeleteKnowledgeFactoid { slug, factoid_id } => ok_res!(
            crate::knowledge::delete_knowledge_factoid(slug, factoid_id),
            KnowledgeArticleResult { article }
        ),

        Command::ListTraditionLenses => {
            let prefs = crate::ui_theme::get_ui_preferences();
            let eff_lang = prefs.investigator_profile.effective_language().to_string();
            let mut lenses = crate::knowledge::list_tradition_lenses();
            for lens in &mut lenses {
                crate::knowledge_i18n::localize_tradition_lens(lens, &eff_lang);
            }
            CommandResult::TraditionLensesListed {
                lenses,
                preferences: prefs.knowledge_lenses,
            }
        }

        Command::SetKnowledgeLenses {
            show_all_lenses,
            enabled_lenses,
        } => ui_prefs!(crate::ui_theme::set_knowledge_lenses(*show_all_lenses, enabled_lenses.clone())),

        Command::SetExperimentUnlocked { id, unlocked } => {
            ui_prefs!(crate::ui_theme::set_experiment_unlocked(id, *unlocked))
        }

        Command::SetDebugUnlockAll { on } => {
            crate::ui_theme::set_debug_unlock_all(*on);
            CommandResult::UiPreferences { preferences: crate::ui_theme::get_ui_preferences() }
        }

        Command::SetTimelineLenses { enabled_lenses } => {
            ui_prefs!(crate::ui_theme::set_timeline_lenses(enabled_lenses.clone()))
        }

        Command::GetPlanetaryPhenomena {
            jd_ut,
            body_id,
            body_ids,
            lat,
            lon,
        } => {
            let place = lat.zip(*lon).map(|(la, lo)| (lo, la));
            if let Some(id) = body_id {
                match crate::phenomena::compute_body_phenomena_at(*jd_ut, *id, place) {
                    Ok(item) => CommandResult::PlanetaryPhenomenaResult {
                        jd_ut: *jd_ut,
                        items: vec![item],
                    },
                    Err(reason) => CommandResult::Error { reason },
                }
            } else {
                CommandResult::PlanetaryPhenomenaResult {
                    jd_ut: *jd_ut,
                    items: crate::phenomena::compute_sky_phenomena_at(*jd_ut, body_ids, place),
                }
            }
        }

        Command::ListLibraryBooks => CommandResult::LibraryBooksListed {
            books: crate::knowledge::list_library_books(),
        },

        Command::ReadLibraryBook {
            book_id,
            offset_chars,
            max_chars,
            search,
        } => ok_res!(
            crate::knowledge::read_library_book(book_id, *offset_chars, *max_chars, search.as_deref()),
            LibraryBookExcerpt { excerpt }
        ),

        Command::ExportLibraryBook {
            book_id,
            format,
            out_path,
        } => ok_res!(
            crate::knowledge::export_library_book(book_id, format, out_path.as_deref()),
            LibraryBookExported { export }
        ),

        Command::GetUiPreferences => CommandResult::UiPreferences {
            preferences: crate::ui_theme::get_ui_preferences(),
        },

        Command::SetActiveTheme { theme_id } => {
            ui_prefs!(crate::ui_theme::set_active_theme(theme_id))
        }

        Command::SaveCustomTheme { theme, activate } => {
            ui_prefs!(crate::ui_theme::save_custom_theme(theme.clone(), *activate))
        }

        Command::DeleteCustomTheme { theme_id } => {
            ui_prefs!(crate::ui_theme::delete_custom_theme(theme_id))
        }

        Command::ImportThemeJson { raw_json, activate } => {
            ui_prefs!(crate::ui_theme::import_theme_json(raw_json, *activate))
        }

        Command::AuditThemeContrast { theme } => CommandResult::ThemeContrast {
            report: crate::ui_theme::audit_theme_contrast(theme),
        },

        Command::SetAccessibilityPreferences { preferences } => {
            ui_prefs!(crate::ui_theme::set_accessibility_preferences(preferences.clone()))
        }

        Command::SetDeveloperOptions { enabled } => {
            ui_prefs!(crate::ui_theme::set_developer_options(*enabled))
        }

        Command::SetChartAppearance { appearance } => {
            ui_prefs!(crate::ui_theme::set_chart_appearance(appearance.clone()))
        }

        Command::ImportChartWallpaper { source_path, label } => {
            ui_prefs!(crate::ui_theme::import_chart_wallpaper(source_path, label.as_deref()))
        }

        Command::RemoveChartWallpaper { id } => {
            ui_prefs!(crate::ui_theme::remove_chart_wallpaper(id))
        }

        Command::SetGlyphPreferences { glyphs } => {
            ui_prefs!(crate::ui_theme::set_glyph_preferences(glyphs.clone()))
        }

        Command::ImportGlyphImage { source_path, body, label } => {
            ui_prefs!(crate::ui_theme::import_glyph_image(source_path, body, label.as_deref()))
        }

        Command::GetDefaultChartSettings => {
            let prefs = crate::ui_theme::get_ui_preferences();
            CommandResult::DefaultChartSettingsResult {
                settings: prefs.default_chart_settings,
                presets: prefs.chart_settings_presets,
            }
        }

        Command::SetDefaultChartSettings { settings } => {
            ui_prefs!(crate::ui_theme::set_default_chart_settings(settings.clone()))
        }

        Command::ApplyChartSettingsPreset { preset_id } => {
            ui_prefs!(crate::ui_theme::apply_chart_settings_preset(preset_id))
        }

        Command::ResetDefaultChartSettings => {
            ui_prefs!(crate::ui_theme::reset_default_chart_settings())
        }

        Command::GetInvestigatorProfile => CommandResult::InvestigatorProfileResult {
            profile: crate::ui_theme::get_ui_preferences().investigator_profile,
        },

        Command::SetInvestigatorProfile { profile } => {
            ui_prefs!(crate::ui_theme::set_investigator_profile(profile.clone()))
        }

        Command::CreateInvestigatorCase {
            display_name,
            handle,
            pronouns,
            focus_tradition,
            bio,
            primary_language,
            secondary_language,
            chart,
            chart_settings,
        } => {
            let clean_name = display_name.trim();
            if clean_name.is_empty() {
                return CommandResult::Error {
                    reason: "Investigator display_name cannot be empty".to_string(),
                };
            }
            if let Some(settings) = chart_settings {
                if let Err(reason) = crate::ui_theme::set_default_chart_settings(settings.clone()) {
                    return CommandResult::Error { reason };
                }
            }
            let prev_profile = crate::ui_theme::get_ui_preferences().investigator_profile;
            let pronouns_opt = (!pronouns.trim().is_empty()).then(|| pronouns.trim().to_string());
            let mut created_case: Option<crate::cases::InvestigationCase> = None;
            let mut linked_case_id = prev_profile.case_id.clone();
            let mut linked_chart_id = prev_profile.chart_id.clone();

            if let Some(ch_in) = chart.clone() {
                let summary = if bio.trim().is_empty() {
                    format!("Personal Investigator Case for {clean_name} ({focus_tradition})")
                } else {
                    bio.trim().to_string()
                };
                match crate::cases::create_case(
                    clean_name,
                    "person",
                    &summary,
                    vec![
                        "investigator".to_string(),
                        "self".to_string(),
                        focus_tradition.trim().to_ascii_lowercase(),
                    ],
                    pronouns_opt,
                    Some(ch_in),
                ) {
                    Ok(c) => {
                        linked_case_id = Some(c.id.clone());
                        linked_chart_id = c.primary_chart_id.clone();
                        created_case = Some(c);
                    }
                    Err(reason) => return CommandResult::Error { reason },
                }
            }

            let resolved_primary = primary_language
                .as_deref()
                .map(crate::ui_theme::normalize_language_code)
                .unwrap_or_else(|| prev_profile.primary_language.clone());
            let resolved_secondary = match secondary_language {
                Some(raw) => crate::ui_theme::normalize_optional_language_code(Some(raw)),
                None => prev_profile.secondary_language.clone(),
            };
            let profile = crate::ui_theme::InvestigatorProfile {
                display_name: clean_name.to_string(),
                handle: handle.clone(),
                pronouns: pronouns.clone(),
                focus_tradition: focus_tradition.clone(),
                bio: bio.clone(),
                primary_language: resolved_primary.clone(),
                secondary_language: resolved_secondary,
                active_language: resolved_primary,
                case_id: linked_case_id,
                chart_id: linked_chart_id,
                prompt_completed: true,
                welcome_completed: prev_profile.welcome_completed,
                created_utc: prev_profile.created_utc,
                updated_utc: None,
            };
            ok_res!(
                crate::ui_theme::set_investigator_profile(profile),
                preferences => InvestigatorProfileSaved { case: created_case, preferences }
            )
        }

        Command::DismissInvestigatorPrompt => {
            ui_prefs!(crate::ui_theme::dismiss_investigator_prompt())
        }

        Command::SetActiveLanguage { language } => {
            ui_prefs!(crate::ui_theme::set_active_language(language))
        }

        Command::ToggleSecondaryLanguage => {
            ui_prefs!(crate::ui_theme::toggle_secondary_language())
        }

        Command::ListImportFormats => CommandResult::ImportFormatsResult {
            formats: crate::rival_import::list_supported_import_formats(),
        },

        Command::PreviewChartImport {
            file_path,
            raw_text,
            raw_bytes_base64,
            file_name,
            format_hint,
        } => ok_res!(
            resolve_import_payload(
                file_path.as_deref(),
                raw_text.as_deref(),
                raw_bytes_base64.as_deref(),
                file_name.as_deref(),
                format_hint.as_deref(),
            ),
            ImportPreviewResult { batch }
        ),

        Command::CommitChartImport {
            file_path,
            raw_text,
            raw_bytes_base64,
            file_name,
            format_hint,
            mode,
            target_case_id,
            inbox_title,
            force_save,
        } => ok_res!(
            resolve_import_payload(
                file_path.as_deref(),
                raw_text.as_deref(),
                raw_bytes_base64.as_deref(),
                file_name.as_deref(),
                format_hint.as_deref(),
            )
            .and_then(|batch| crate::rival_import::commit_import_batch(
                &batch,
                mode,
                target_case_id.as_deref(),
                inbox_title.as_deref(),
                *force_save,
            )),
            ImportCommitResult { report }
        ),

        Command::GetKeymap => with_vault_root!(|root| CommandResult::Keymap {
            bindings: crate::keymap::load_in_root(&root),
        }),
        Command::SetKeymap { bindings, merge } => with_vault_root!(|root| ok_res!(
            crate::keymap::set_in_root(&root, bindings, *merge),
            Keymap { bindings }
        )),
        Command::ReadCompatibility { person_a, person_b } => {
            let prefs = crate::ui_theme::get_ui_preferences();
            let p = &prefs.investigator_profile;
            let link = p.case_id.as_deref().zip(p.chart_id.as_deref());
            ok_res!(
                crate::connections::compatibility_between(
                    &crate::cases::resolve_vault_cases_dir(),
                    link,
                    person_a.as_deref(),
                    person_b,
                ),
                Compatibility { reading }
            )
        }
        Command::GetSynastrySuite { person_a, person_b, chart_a, chart_b, composite, davison } => {
            let options = crate::synastry_suite::SynastryOptions {
                composite: *composite,
                davison: *davison,
            };
            let root = crate::cases::resolve_vault_cases_dir();
            let result = match (chart_a, chart_b) {
                (Some(a), Some(b)) => crate::synastry_suite::synastry_suite_from_refs(
                    &root, a, b, &options,
                ),
                _ => {
                    let prefs = crate::ui_theme::get_ui_preferences();
                    let p = &prefs.investigator_profile;
                    let link = p.case_id.as_deref().zip(p.chart_id.as_deref());
                    let Some(person_b) = person_b.as_deref() else {
                        return CommandResult::Error {
                            reason: "Synastry needs a second person, or two charts.".to_string(),
                        };
                    };
                    crate::synastry_suite::synastry_suite_between(
                        &root, link, person_a.as_deref(), person_b, &options,
                    )
                }
            };
            ok_res!(result, SynastrySuite { suite })
        }
        Command::AddPersonFromText { text, name, is_self, category } => ok_res!(
            crate::connections::add_person_from_text(
                &crate::cases::resolve_vault_cases_dir(),
                text,
                name.as_deref(),
                *is_self,
                category,
            ),
            CaseDetail { case }
        ),
        Command::SaveMomentFromText { text, name } => ok_res!(
            crate::connections::save_moment_from_text(
                &crate::cases::resolve_vault_cases_dir(),
                text,
                name.as_deref(),
            ),
            CaseDetail { case }
        ),
        Command::SaveMoment { name, jd_ut, place } => {
            let place = place.clone().or_else(|| {
                crate::ui_theme::get_ui_preferences().user_location.map(|l| {
                    crate::connections::MomentPlace {
                        lat: l.lat,
                        lon: l.lon,
                        location_name: l.location_name,
                        timezone: l.timezone,
                    }
                })
            });
            match place {
                Some(place) => ok_res!(
                    crate::connections::save_moment(
                        &crate::cases::resolve_vault_cases_dir(),
                        name.as_deref(),
                        jd_ut.unwrap_or_else(crate::ops::utc_now_jd),
                        &place,
                    ),
                    CaseDetail { case }
                ),
                None => CommandResult::Error {
                    reason: "I don't know where you are yet. Set your location in PARABOLA first.".to_string(),
                },
            }
        }
        Command::ExtractChartsFromText { text, source_hint } => ok_res!(
            crate::rival_import::parse_import_text(text, source_hint.as_deref(), None),
            ImportPreviewResult { batch }
        ),

        Command::MoveCaseChart {
            from_case_id,
            chart_id,
            to_case_id,
            copy,
        } => ok_res!(
            crate::cases::move_chart_between_cases(from_case_id, chart_id, to_case_id, *copy),
            CaseChartMoved { result }
        ),

        Command::LinkChartToCase { case_id, source_case_id, chart_id } => ok_res!(
            crate::cases::link_chart_to_case(case_id, source_case_id, chart_id),
            CaseDetail { case }
        ),

        Command::UnlinkChartFromCase { case_id, chart_id } => ok_res!(
            crate::cases::unlink_chart_from_case(case_id, chart_id),
            CaseDetail { case }
        ),

        Command::ListVaultCharts => CommandResult::VaultCharts {
            charts: crate::cases::list_vault_charts(),
        },

        Command::AttachChartToNewCase {
            from_case_id,
            chart_id,
            chart,
            new_case_title,
            category,
            tags,
            summary,
            remove_from_source,
        } => ok_res!(
            crate::cases::attach_chart_to_new_case(
                from_case_id.as_deref(),
                chart_id.as_deref(),
                chart.clone(),
                new_case_title,
                category,
                tags.clone(),
                summary,
                *remove_from_source,
            ),
            CaseChartMoved { result }
        ),

        Command::AttachCaseMediaBytes {
            case_id,
            filename,
            data_base64,
            caption,
        } => ok_res!(
            crate::cases::attach_case_media_bytes(case_id, filename, data_base64, caption),
            CaseDetail { case }
        ),

        Command::SaveReconDossier { dossier } => ok_res!(
            crate::recon::save_recon_dossier(dossier),
            ReconDossierSaved { result }
        ),

        Command::LaunchParabolaGui {
            case_id,
            chart_id,
            deep_link_uri,
        } => {
            let result = crate::recon::launch_parabola_gui(
                case_id.as_deref(),
                chart_id.as_deref(),
                deep_link_uri.as_deref(),
            );
            CommandResult::GuiLaunched { result }
        }

        Command::GetWorkspacePreferences => CommandResult::UiPreferences {
            preferences: crate::ui_theme::get_ui_preferences(),
        },

        Command::SetWorkspacePreferences { preferences } => {
            ui_prefs!(crate::ui_theme::set_workspace_preferences(preferences.clone()))
        }

        Command::ToggleMultiTab { enabled } => {
            ui_prefs!(crate::ui_theme::set_multi_tab_enabled(*enabled))
        }

        Command::ToggleMultiWindow { enabled } => {
            ui_prefs!(crate::ui_theme::set_multi_window_enabled(*enabled))
        }

        Command::SaveWorkspaceSession {
            tabs,
            active_tab_index,
        } => ui_prefs!(crate::ui_theme::save_workspace_session(tabs.clone(), *active_tab_index)),

        Command::OpenWorkspaceWindow {
            route,
            case_id,
            chart_id,
            deep_link,
            title,
            args_json,
        } => {
            let result = crate::recon::launch_parabola_gui_window(
                route.as_deref(),
                title.as_deref(),
                args_json.as_deref(),
                case_id.as_deref(),
                chart_id.as_deref(),
                deep_link.as_deref(),
                true,
            );
            CommandResult::GuiLaunched { result }
        }

        Command::GetUserLocation => {
            let prefs = crate::ui_theme::get_ui_preferences();
            if let Some(location) = prefs.user_location.clone() {
                CommandResult::UserLocationResult {
                    location,
                    preferences: prefs,
                }
            } else {
                let (location, preferences) =
                    crate::ui_theme::detect_or_resolve_user_location(None, None, None, None, false);
                CommandResult::UserLocationResult {
                    location,
                    preferences,
                }
            }
        }

        Command::SetUserLocation {
            lat,
            lon,
            location_name,
            timezone,
            source,
        } => {
            let nearest = crate::location::nearest_city(*lat, *lon);
            let resolved_name = location_name
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .or_else(|| {
                    nearest
                        .as_ref()
                        .map(crate::location::format_location_display)
                        .filter(|s| !s.is_empty())
                })
                .unwrap_or_else(|| format!("{lat:.2}°, {lon:.2}°"));
            let resolved_tz = timezone
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .or_else(|| nearest.as_ref().map(|c| c.timezone.clone()))
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| "UTC".to_string());
            let loc = crate::ui_theme::DetectedUserLocation {
                lat: *lat,
                lon: *lon,
                location_name: resolved_name,
                timezone: resolved_tz,
                source: source
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .unwrap_or("manual")
                    .to_string(),
                detected_at_utc: chrono::Utc::now().to_rfc3339(),
                auto_detect_enabled: true,
            };
            ok_res!(
                crate::ui_theme::set_user_location(loc),
                (location, preferences) => UserLocationResult { location, preferences }
            )
        }

        Command::DetectUserLocation {
            lat,
            lon,
            timezone_hint,
            source,
            persist,
        } => {
            let (location, preferences) = crate::ui_theme::detect_or_resolve_user_location(
                *lat,
                *lon,
                timezone_hint.as_deref(),
                source.as_deref(),
                *persist,
            );
            CommandResult::UserLocationResult {
                location,
                preferences,
            }
        }

        Command::NarrateChart {
            jd_ut,
            lat,
            lon,
            hsys,
            chart_title,
            verbosity,
            clock_face,
            sidereal_ayanamsa,
            sidereal_config,
        } => {
            let prefs = crate::ui_theme::get_ui_preferences().accessibility;
            ok_res!(
                crate::accessibility::narrate_chart_at(
                    *jd_ut,
                    *lat,
                    *lon,
                    hsys,
                    chart_title.as_deref(),
                    verbosity.unwrap_or(prefs.verbosity),
                    clock_face.unwrap_or(prefs.clock_face_wheel_navigation),
                    *sidereal_ayanamsa,
                    sidereal_config.as_ref(),
                ),
                ChartNarration { narration }
            )
        }

        Command::NarrateCaseChart {
            case_id,
            chart_id,
            verbosity,
        } => {
            let prefs = crate::ui_theme::get_ui_preferences().accessibility;
            ok_res!(
                crate::accessibility::narrate_case_chart(
                    case_id,
                    chart_id.as_deref(),
                    verbosity.unwrap_or(prefs.verbosity),
                    prefs.clock_face_wheel_navigation,
                ),
                ChartNarration { narration }
            )
        }

        Command::GetPlanetariumBodyFacts { name } => some_res!(
            crate::planetarium::get_planetarium_body_facts(name),
            PlanetariumBodyFactsResult { facts },
            format!("No planetarium facts found for '{name}'")
        ),

        Command::GetBackupStatus => CommandResult::BackupStatusResult {
            status: crate::backup::get_backup_system_status(),
        },

        Command::UpdateBackupSettings { settings } => ok_res!(
            crate::backup::save_backup_settings(settings.clone()),
            _ => BackupStatusResult { status: crate::backup::get_backup_system_status() }
        ),

        Command::CreateVaultBackup {
            output_path,
            label,
            include_media,
            provider_tag,
            encrypt,
            passphrase,
            use_vault_key,
            platform_key_b64,
            key_hint,
            case_ids,
            chart_ids,
            note_ids,
            zr_ids,
            include_preferences,
        } => {
            let scope = crate::backup::BackupScope {
                case_ids: case_ids.clone(),
                chart_ids: chart_ids.clone(),
                note_ids: note_ids.clone(),
                zr_ids: zr_ids.clone(),
                calculation_ids: Vec::new(),
                include_preferences: include_preferences.unwrap_or(true),
            };
            let has_enc = encrypt.unwrap_or(false)
                || passphrase.is_some()
                || use_vault_key.unwrap_or(false)
                || platform_key_b64.is_some();
            let enc = crate::backup::BackupEncryptionOptions {
                encrypt: has_enc,
                passphrase: passphrase.clone(),
                use_vault_key: use_vault_key.unwrap_or(false),
                platform_key_b64: platform_key_b64.clone(),
                key_hint: key_hint.clone(),
            };
            match crate::backup::create_vault_backup_with_options(
                output_path.as_deref(),
                label.as_deref(),
                *include_media,
                provider_tag.as_deref(),
                if scope.is_selective() { Some(scope) } else { None },
                if has_enc || enc.key_hint.is_some() {
                    Some(enc)
                } else {
                    None
                },
            ) {
                Ok(summary) => CommandResult::BackupArchiveCreated { summary },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::InspectVaultBackup {
            path,
            passphrase,
            platform_key_b64,
        } => ok_res!(
            crate::backup::inspect_vault_backup_with_auth(
                path,
                passphrase.as_deref(),
                platform_key_b64.as_deref(),
            ),
            BackupInspectionResult { inspection }
        ),

        Command::RestoreVaultBackup {
            path,
            mode,
            passphrase,
            platform_key_b64,
        } => {
            let parsed_mode = match mode.as_deref() {
                Some(m) => match crate::backup::RestoreMode::from_str_lossy(m) {
                    Ok(v) => v,
                    Err(reason) => return CommandResult::Error { reason },
                },
                None => crate::backup::RestoreMode::Merge,
            };
            ok_res!(
                crate::backup::restore_vault_backup_with_auth(
                    path,
                    parsed_mode,
                    passphrase.as_deref(),
                    platform_key_b64.as_deref(),
                ),
                BackupRestored { report }
            )
        }

        Command::ListLocalBackups { dir } => CommandResult::BackupListResult {
            backups: crate::backup::list_local_backups(dir.as_deref()),
        },

        Command::DeleteLocalBackup { path } => ok_res!(
            crate::backup::delete_local_backup(path),
            deleted => BackupDeleted { deleted, path: path.clone() }
        ),

        Command::SyncCloudFolderBackup {
            folder_path,
            provider_tag,
            include_media,
        } => ok_res!(
            crate::backup::sync_cloud_folder_backup(
                folder_path.as_deref(),
                provider_tag.as_deref(),
                *include_media,
            ),
            BackupArchiveCreated { summary }
        ),

        Command::ListTrash => CommandResult::TrashListResult {
            items: crate::cases::list_trash(),
        },

        Command::RestoreTrashItem { trash_id } => ok_res!(
            crate::cases::restore_trash_item(trash_id),
            TrashRestoredResult { result }
        ),

        Command::PurgeTrashItem { trash_id } => ok_res!(
            crate::cases::purge_trash_item(trash_id),
            () => TrashPurgedResult { removed_count: 1 }
        ),

        Command::EmptyTrash => ok_res!(
            crate::cases::empty_trash(),
            TrashPurgedResult { removed_count }
        ),

        Command::BuildTimelineManifest { spec } => ok_res!(
            crate::timeline::build_timeline_manifest(spec.clone()),
            TimelineManifestResult { manifest }
        ),

        Command::EvaluateTimelineFrame { spec, jd_ut } => ok_res!(
            crate::timeline::evaluate_timeline_frame(spec, *jd_ut),
            TimelineFrameResult { frame }
        ),

        Command::GenerateAutoTimeline { request } => ok_res!(
            crate::timeline::generate_auto_timeline(request),
            TimelineManifestResult { manifest }
        ),

        Command::ParseDateTimeInput { raw, context } => match crate::datetime_input::resolve_datetime_input(
            raw,
            context,
            chrono::Local::now().date_naive(),
        ) {
            Ok(resolved) => CommandResult::DateTimeInputResolved { resolved },
            Err(reason) => CommandResult::Error { reason },
        },

        Command::LocalTimeAt { jd_ut, timezone, lat, lon } => CommandResult::LocalTime {
            info: crate::datetime_input::local_time_at(*jd_ut, timezone.as_deref(), *lat, *lon),
        },

        Command::ParseTimelineDate { raw } => ok_res!(
            crate::timeline::parse_flexible_timeline_date(raw),
            jd_ut => TimelineDateParsed {
                jd_ut,
                display_utc: crate::patterns::format_deep_time_jd(jd_ut).display_utc,
            }
        ),

        Command::WindChartByAngle { request } => ok_res!(
            crate::winding::wind_chart_by_angle(request),
            box WoundChart { result }
        ),

        Command::BuildTransitRing { request } => ok_res!(
            crate::winding::build_transit_ring(request),
            box TransitRingBuilt { result }
        ),

        Command::TransitVargaOverlay {
            case_id,
            chart_id,
            varga,
            date,
            window_days,
        } => {
            let build = || -> Result<crate::vedic::varga_transits::VargaTransitOverlayReport, String> {
                let division = crate::vedic::varga::VargaDivision::from_code(varga)?;
                let case = crate::cases::get_case(case_id)
                    .ok_or_else(|| format!("Case '{case_id}' not found"))?;
                let ch = case
                    .charts
                    .iter()
                    .find(|c| c.id == *chart_id || c.label.eq_ignore_ascii_case(chart_id))
                    .ok_or_else(|| format!("Chart '{chart_id}' not found in case '{case_id}'"))?;
                let natal = crate::analysis::compute_full_chart_analysis_with_sidereal(
                    ch.jd_ut,
                    ch.lat.unwrap_or(0.0),
                    ch.lon.unwrap_or(0.0),
                    &ch.hsys,
                    ch.sidereal_ayanamsa,
                    ch.sidereal_config.as_ref(),
                    &[],
                )
                .map_err(|e| format!("Natal chart '{chart_id}' failed to compute: {e}"))?;
                let conv = ch.varga_conventions.clone().unwrap_or_default();
                let window_days = window_days.clamp(1.0, 3650.0);
                Ok(crate::vedic::varga_transits::compute_varga_transit_overlay(
                    &crate::vedic::varga_transits::VargaTransitOverlayRequest {
                        natal: &natal,
                        transit_jd_ut: *date,
                        division,
                        conventions: &conv,
                        window: (*date, *date + window_days),
                        bodies: &crate::vedic::varga_transits::DEFAULT_VARGA_TRANSIT_BODIES,
                        ingress_bodies: &crate::vedic::varga_transits::DEFAULT_VARGA_INGRESS_BODIES,
                    },
                ))
            };
            ok_res!(build(), box VargaTransitOverlay { report })
        }

        Command::ListStickerTemplates => CommandResult::StickerTemplatesListed {
            templates: crate::stickers::list_sticker_templates(),
        },

        Command::RenderAstroSticker { request } => ok_res!(
            crate::stickers::render_astro_sticker(request),
            box StickerRendered { payload }
        ),

        Command::StageStickerPack {
            output_dir,
            jd_ut,
            has_location,
            lat,
            lon,
            hsys,
            title,
            custom,
        } => ok_res!(
            crate::stickers::stage_sticker_pack(
                output_dir,
                *jd_ut,
                *has_location,
                *lat,
                *lon,
                hsys,
                title.as_deref(),
                custom,
            ),
            StickerPackStaged { manifest }
        ),

        Command::RenderCastStagePng {
            state,
            width,
            height,
        } => {
            let stage = state
                .clone()
                .unwrap_or_else(crate::cast::get_cast_stage_state);
            let clamped_w = (*width).clamp(320, 1920);
            let clamped_h = (*height).clamp(240, 1080);
            ok_res!(
                crate::stickers::render_cast_stage_png(&stage, clamped_w, clamped_h),
                png_bytes => CastStagePngRendered {
                    width: clamped_w,
                    height: clamped_h,
                    png_base64: crate::codec::encode_base64_standard(&png_bytes),
                    blake3_hex: blake3::hash(&png_bytes).to_hex().to_string(),
                }
            )
        }

        Command::ListArabicPartsCatalog {
            query,
            category,
            traditional_only,
        } => CommandResult::ArabicPartsCatalogResult {
            parts: crate::arabic_parts::list_arabic_parts_catalog(
                query.as_deref(),
                category.as_deref(),
                *traditional_only,
            ),
        },

        Command::GetArabicParts {
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            query,
            category,
            traditional_only,
            lot_polarity_mode,
            include_ids,
            body_ids: _,
            sidereal_config,
            options,
        } => ok_res!(
            crate::arabic_parts::compute_arabic_parts(
                *jd_ut,
                *lat,
                *lon,
                hsys,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
                options.as_ref(),
                query.as_deref(),
                category.as_deref(),
                *traditional_only,
                lot_polarity_mode.as_deref(),
                include_ids,
            ),
            ArabicPartsResult { result }
        ),

        Command::ListFixedStarsCatalog { catalog } => CommandResult::FixedStarsCatalogResult {
            stars: crate::fixed_stars::list_fixed_stars_catalog(catalog.as_deref()),
        },

        Command::GetFixedStars {
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            catalog,
            orb_deg,
            conjunctions_only,
            max_magnitude,
            pinned_ids,
            body_ids,
            sidereal_config,
            options,
        } => ok_res!(
            crate::fixed_stars::compute_fixed_stars(
                *jd_ut,
                *lat,
                *lon,
                hsys,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
                options.as_ref(),
                body_ids,
                catalog.as_deref(),
                *orb_deg,
                *conjunctions_only,
                *max_magnitude,
                pinned_ids,
            ),
            FixedStarsResult { result }
        ),

        Command::GetAsteroidCatalog {
            tier,
            query,
            orbit_class,
            limit,
        } => {
            let asteroids = crate::asteroids::list_asteroid_catalog(
                tier.as_deref(),
                query.as_deref(),
                orbit_class.as_deref(),
                *limit,
            );
            CommandResult::AsteroidCatalogResult {
                asteroids,
                total_count: crate::asteroids::total_asteroid_count(),
            }
        }

        Command::ComputeAsteroidPositions {
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            tier,
            asteroid_ids,
            orb_deg,
            conjunctions_only,
            pinned_ids,
            body_ids,
            include_contacts,
            sidereal_config,
            options,
        } => ok_res!(
            crate::asteroids::compute_asteroids(
                *jd_ut,
                *lat,
                *lon,
                hsys,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
                options.as_ref(),
                body_ids,
                tier.as_deref(),
                asteroid_ids,
                *orb_deg,
                *conjunctions_only,
                pinned_ids,
                *include_contacts,
            ),
            AsteroidPositionsResult { result }
        ),

        Command::ScanChartAsteroids {
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            max_orb_deg,
            aspect_mode,
            top_n,
            sidereal_config,
            options,
        } => ok_res!(
            crate::asteroids::scan_chart_asteroids(
                *jd_ut,
                *lat,
                *lon,
                hsys,
                *sidereal_ayanamsa,
                sidereal_config.as_ref(),
                options.as_ref(),
                *max_orb_deg,
                aspect_mode.as_deref(),
                *top_n,
            ),
            AsteroidScanResult { result }
        ),

        Command::SetAsteroidPreferences {
            show_overlay,
            tier,
            orb_deg,
            conjunctions_only,
            pinned_ids,
            promoted_body_ids,
            add_pinned_ids,
            remove_pinned_ids,
            add_promoted_ids,
            remove_promoted_ids,
        } => ui_prefs!(crate::ui_theme::set_asteroid_preferences(
            *show_overlay,
            tier.as_deref(),
            *orb_deg,
            *conjunctions_only,
            pinned_ids.clone(),
            promoted_body_ids.clone(),
            add_pinned_ids,
            remove_pinned_ids,
            add_promoted_ids,
            remove_promoted_ids,
        )),

        Command::GetLicenseInfo => CommandResult::LicenseInfoResult {
            license: build_license_info(),
        },

        // ── Vault & Selective Item Encryption ───────────────────────────────
        Command::GetVaultSecurityStatus => CommandResult::VaultSecurityStatus {
            status: crate::vault_crypto::get_vault_security_status(),
        },

        Command::EnableVaultEncryption {
            passphrase,
            platform_key_b64,
            platform_key_alias,
            encrypt_backups_by_default,
            auto_lock_minutes,
        } => ok_res!(
            crate::vault_crypto::enable_vault_encryption(
                passphrase.as_deref(),
                platform_key_b64.as_deref(),
                platform_key_alias.as_deref(),
                *encrypt_backups_by_default,
                *auto_lock_minutes,
            ),
            VaultSecurityStatus { status }
        ),

        Command::DisableVaultEncryption {
            passphrase,
            platform_key_b64,
        } => ok_res!(
            crate::vault_crypto::disable_vault_encryption(
                passphrase.as_deref(),
                platform_key_b64.as_deref(),
            ),
            VaultSecurityStatus { status }
        ),

        Command::UnlockVault {
            passphrase,
            platform_key_b64,
        } => ok_res!(
            crate::vault_crypto::unlock_vault(
                passphrase.as_deref(),
                platform_key_b64.as_deref(),
            ),
            VaultSecurityStatus { status }
        ),

        Command::Link { action, args } => {
            // The gateway can only be started from here, so this registers in time.
            crate::link_api::set_intent_runner(link_intent);
            ok_res!(crate::link_api::run_action(&crate::ui_theme::resolve_vault_root_dir(), action, args), LinkResult { data })
        }

        Command::LockVault => CommandResult::VaultSecurityStatus {
            status: crate::vault_crypto::lock_vault(),
        },

        Command::ChangeVaultPassphrase {
            current_passphrase,
            current_platform_key_b64,
            new_passphrase,
            new_platform_key_b64,
            new_platform_key_alias,
            clear_passphrase,
            clear_platform_lock,
            auto_lock_minutes,
            encrypt_backups_by_default,
        } => with_vault_root!(|root| ok_res!(
            crate::vault_crypto::change_vault_passphrase_in_root(
                &root,
                current_passphrase.as_deref(),
                current_platform_key_b64.as_deref(),
                new_passphrase.as_deref(),
                new_platform_key_b64.as_deref(),
                new_platform_key_alias.as_deref(),
                *clear_passphrase,
                *clear_platform_lock,
                *auto_lock_minutes,
                *encrypt_backups_by_default,
            ),
            VaultSecurityStatus { status }
        )),

        Command::EncryptVaultItem {
            scope_kind,
            case_id,
            item_id,
            use_vault_key,
            passphrase,
            platform_key_b64,
            platform_key_alias,
            label_hint,
        } => ok_res!(
            crate::vault_crypto::encrypt_vault_item(
                scope_kind,
                case_id,
                item_id.as_deref(),
                *use_vault_key,
                passphrase.as_deref(),
                platform_key_b64.as_deref(),
                platform_key_alias.as_deref(),
                label_hint.as_deref(),
            ),
            VaultSecurityStatus { status }
        ),

        Command::DecryptVaultItem {
            scope_kind,
            case_id,
            item_id,
            passphrase,
            platform_key_b64,
        } => ok_res!(
            crate::vault_crypto::decrypt_vault_item(
                scope_kind,
                case_id,
                item_id.as_deref(),
                passphrase.as_deref(),
                platform_key_b64.as_deref(),
            ),
            VaultSecurityStatus { status }
        ),

        Command::UnlockVaultItem {
            scope_kind,
            case_id,
            item_id,
            passphrase,
            platform_key_b64,
        } => ok_res!(
            crate::vault_crypto::unlock_vault_item(
                scope_kind,
                case_id,
                item_id.as_deref(),
                passphrase.as_deref(),
                platform_key_b64.as_deref(),
            ),
            VaultSecurityStatus { status }
        ),

        Command::LockVaultItem {
            scope_kind,
            case_id,
            item_id,
        } => CommandResult::VaultSecurityStatus {
            status: crate::vault_crypto::lock_vault_item(
                scope_kind,
                case_id,
                item_id.as_deref(),
            ),
        },

        // ── Cross-Platform Notification Bus ─────────────────────────────────
        Command::GetNotificationPreferences => CommandResult::NotificationPreferences {
            preferences: crate::notifications::load_notification_preferences(),
        },

        Command::UpdateNotificationPreferences { preferences } => ok_res!(
            crate::notifications::save_notification_preferences(preferences.clone()),
            NotificationPreferences { preferences }
        ),

        Command::EvaluateNotificationBus { reference_jd_ut } => ok_res!(
            crate::notifications::evaluate_notification_bus(*reference_jd_ut),
            NotificationBusSnapshot { snapshot }
        ),

        Command::SetChartAlertSubscription {
            case_id,
            chart_id,
            enabled,
            lead_days,
        } => ok_res!(
            crate::notifications::set_chart_alert_subscription(
                case_id,
                chart_id,
                *enabled,
                *lead_days,
            ),
            NotificationPreferences { preferences }
        ),

        Command::SetChartAlertCategories {
            case_id,
            chart_id,
            categories,
        } => ok_res!(
            crate::notifications::set_chart_alert_categories(case_id, chart_id, categories.clone()),
            NotificationPreferences { preferences }
        ),

        Command::SubscribeChartDashaAlerts {
            case_id,
            chart_id,
            enabled,
            system,
            min_level,
            year_basis,
            lead_days,
        } => ok_res!(
            crate::notifications::subscribe_chart_dasha_alerts(
                case_id,
                chart_id,
                *enabled,
                system.as_deref(),
                *min_level,
                year_basis.as_deref(),
                *lead_days,
            ),
            NotificationPreferences { preferences }
        ),

        Command::GetDashaTimeline {
            jd_ut,
            lat,
            lon,
            hsys,
            system,
            year_basis,
            seed,
            max_level,
            span_years,
            reference_jd_ut,
            sidereal_ayanamsa,
            sidereal_config,
        } => execute_get_dasha_timeline(
            *jd_ut,
            *lat,
            *lon,
            hsys,
            system.as_deref(),
            year_basis.as_deref(),
            seed.as_deref(),
            *max_level,
            *span_years,
            *reference_jd_ut,
            *sidereal_ayanamsa,
            sidereal_config.as_ref(),
        ),

        Command::GetDashaSubperiods {
            system,
            year_basis,
            birth_jd_ut,
            parent_lord_index,
            parent_unclipped_start_jd,
            parent_end_jd,
            parent_path,
            child_level,
            reference_jd_ut,
        } => execute_get_dasha_subperiods(
            system.as_deref(),
            year_basis.as_deref(),
            *birth_jd_ut,
            *parent_lord_index,
            *parent_unclipped_start_jd,
            *parent_end_jd,
            parent_path,
            *child_level,
            *reference_jd_ut,
        ),

        Command::MarkNotificationsDelivered { ids } => ok_res!(
            crate::notifications::mark_notifications_delivered(ids),
            () => Success { message: format!("Marked {} notification(s) delivered", ids.len()) }
        ),

        Command::DismissNotification { alert_id } => ok_res!(
            crate::notifications::dismiss_notification(alert_id),
            () => Success { message: format!("Dismissed alert '{alert_id}'") }
        ),

        Command::SnoozeNotification { alert_id, hours } => ok_res!(
            crate::notifications::snooze_notification(alert_id, *hours),
            until => Success { message: format!("Snoozed alert '{alert_id}' until {until}") }
        ),

        // ── Chart Metadata, Contacts & Decrypted Case Media Bytes ────────────
        Command::UpdateChartMetadata {
            case_id,
            chart_id,
            subject_designation,
            alerts_opt_in,
            clear_alerts_opt_in,
            contact_info,
            clear_contact_info,
            prefer_user_defaults,
        } => {
            let opt_arg = if *clear_alerts_opt_in {
                Some(None)
            } else {
                alerts_opt_in.map(Some)
            };
            let contact_arg = if *clear_contact_info {
                Some(None)
            } else {
                contact_info.clone().map(Some)
            };
            ok_res!(
                crate::cases::update_chart_metadata(
                    case_id,
                    chart_id,
                    subject_designation.as_deref(),
                    opt_arg,
                    contact_arg,
                    *prefer_user_defaults,
                ),
                CaseDetail { case }
            )
        }

        Command::SetChartVarga {
            case_id,
            chart_id,
            varga_division,
            varga_conventions,
        } => ok_res!(
            crate::cases::set_chart_varga(
                case_id,
                chart_id,
                varga_division,
                varga_conventions.as_ref(),
            ),
            CaseDetail { case }
        ),

        Command::ExportChartVCard { case_id, chart_id } => ok_res!(
            crate::cases::export_chart_vcard(case_id, chart_id),
            vcard => VCardData {
                vcard,
                case_id: case_id.clone(),
                chart_id: chart_id.clone(),
            }
        ),

        Command::ImportContactsVcf {
            vcf_raw,
            default_designation,
            attach_case_id,
        } => ok_res!(
            crate::cases::import_contacts_vcf_to_cases(
                vcf_raw,
                default_designation.as_deref(),
                attach_case_id.as_deref(),
            ),
            ImportedCases { cases }
        ),

        Command::ReadCaseMediaBytes { case_id, media_id } => ok_res!(
            crate::cases::read_case_media_bytes(case_id, media_id),
            (item, bytes) => MediaBytes {
                item,
                data_base64: crate::codec::encode_base64_standard(&bytes),
            }
        ),

        Command::SetChartPhoto { case_id, chart_id, media_id, alt_text } => ok_res!(
            crate::cases::set_chart_photo(case_id, chart_id, media_id.as_deref(), alt_text),
            CaseDetail { case }
        ),

        Command::ImportChartPhoto { case_id, chart_id, source_path, display_name, alt_text } => ok_res!(
            crate::cases::import_chart_photo(
                case_id,
                chart_id,
                source_path,
                display_name.as_deref(),
                alt_text,
            ),
            CaseDetail { case }
        ),

        Command::RunParabolaScript {
            script,
            max_steps,
            max_hits,
        } => {
            let cases_root = crate::cases::resolve_vault_cases_dir();
            let resolver = |cid: &str, chid: &str| -> Result<crate::script::ResolvedExternalChart, String> {
                let case = crate::cases::get_case_in_dir(&cases_root, cid)
                    .ok_or_else(|| format!("Case '{cid}' not found"))?;
                if case.is_locked {
                    return Err(format!("Case '{cid}' is locked"));
                }
                let ch = if chid.trim().is_empty() {
                    case.primary_chart_id
                        .as_deref()
                        .and_then(|pid| case.charts.iter().find(|c| c.id == pid))
                        .or_else(|| case.charts.first())
                } else {
                    case.charts
                        .iter()
                        .find(|c| c.id == chid || c.label.eq_ignore_ascii_case(chid))
                }
                .ok_or_else(|| format!("Chart '{chid}' not found in case '{cid}'"))?;
                Ok(crate::script::ResolvedExternalChart {
                    label: ch.label.clone(),
                    jd_ut: ch.jd_ut,
                    lat: ch.lat.unwrap_or(51.4769),
                    lon: ch.lon.unwrap_or(0.0),
                    hsys: Some(ch.hsys.clone()),
                    location_name: ch.location_name.clone().unwrap_or_else(|| "Chart Location".to_string()),
                    sidereal_ayanamsa: ch.sidereal_ayanamsa,
                })
            };
            let intent_exec = |raw: &str| -> Result<serde_json::Value, String> {
                let c = parse_intent_string(raw)?;
                let res = execute_command_core(&c);
                if let CommandResult::Error { reason } = &res {
                    return Err(reason.clone());
                }
                serde_json::to_value(res).map_err(|e| e.to_string())
            };
            let hooks = crate::script::ScriptHooks {
                case_chart_resolver: Some(&resolver),
                intent_executor: Some(&intent_exec),
            };
            ok_res!(
                crate::script::execute_script_with_hooks(script, *max_steps, *max_hits, &hooks),
                ParabolaScriptExecuted { result }
            )
        }

        Command::ValidateParabolaScript { script } => CommandResult::ParabolaScriptValidated {
            report: crate::script::validate_script(script),
        },

        Command::GetScriptCompletions { prefix, context } => CommandResult::ScriptCompletions {
            items: crate::script::get_script_completions(prefix, context.as_deref()),
        },

        Command::GetScriptLanguageGuide => CommandResult::ScriptLanguageGuide {
            guide: crate::script::get_script_language_guide(),
        },

        Command::RunScriptToCase {
            script,
            case_id,
            case_title,
            calc_title,
            notes,
            max_steps,
            max_hits,
        } => ok_res!(
            run_script_and_save_to_case(
                script,
                case_id.as_deref(),
                case_title.as_deref(),
                calc_title.as_deref(),
                notes.as_deref(),
                *max_steps,
                *max_hits,
            ),
            (case, calculation, created_new_case) => ScriptSavedToCase {
                case,
                calculation,
                created_new_case,
            }
        ),

        Command::SaveCaseCalculation {
            case_id,
            calculation,
        } => ok_res!(
            crate::cases::save_case_calculation(case_id, calculation.clone()),
            CaseDetail { case }
        ),

        Command::DeleteCaseCalculation { case_id, calc_id } => ok_res!(
            crate::cases::delete_case_calculation(case_id, calc_id),
            CaseDetail { case }
        ),

        Command::ExportCaseCalculation {
            case_id,
            calc_id,
            output_path,
        } => ok_res!(
            crate::cases::export_case_calculation(case_id, calc_id, output_path),
            (path, bytes) => CalculationExported { path, bytes }
        ),

        Command::ImportCaseCalculation { case_id, path } => ok_res!(
            crate::cases::import_case_calculation(case_id, path),
            CaseDetail { case }
        ),

        Command::ExportDocument {
            artifact_kind,
            format,
            case_id,
            item_id,
            jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            title,
            year,
            lot_index,
            varga_division,
            output_path,
        } => ok_res!(
            crate::export::export_artifact_document(
                artifact_kind,
                format,
                case_id.as_deref(),
                item_id.as_deref(),
                *jd_ut,
                *lat,
                *lon,
                hsys.as_deref(),
                *sidereal_ayanamsa,
                title.as_deref(),
                *year,
                *lot_index,
                varga_division.as_deref(),
                output_path.as_deref(),
            ),
            DocumentExported { document }
        ),

        Command::LanGetStatus => ok_res!(crate::lan_sync::get_lan_status(), LanStatus { status }),

        Command::LanSetDeviceConfig {
            device_name,
            listen_port,
            auto_start_on_desktop,
        } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::set_device_config_in_root(
                &root,
                device_name.as_deref(),
                *listen_port,
                *auto_start_on_desktop,
            ),
            LanStatus { status }
        )),

        Command::LanOpenPairingSession { ws_url, ttl_secs } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::open_pairing_session_in_root(&root, ws_url.as_deref(), *ttl_secs),
            LanPairingSessionOpened { offer }
        )),

        Command::LanCancelPairingSession => with_vault_root!(|root| {
            crate::lan_sync::cancel_pairing_session_in_root(&root);
            ok_res!(crate::lan_sync::get_lan_status_in_root(&root), LanStatus { status })
        }),

        Command::LanParsePairingUri { uri } => ok_res!(
            crate::lan_sync::parse_pairing_uri(uri),
            LanPairingUriParsed { parsed }
        ),

        Command::LanBuildPairRequest { uri } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::build_pair_request_in_root(&root, uri),
            (parsed, request) => LanPairRequestBuilt { parsed, request }
        )),

        Command::LanHandlePairRequest { request } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::handle_pair_request_in_root(&root, request),
            LanPairAccepted { accepted }
        )),

        Command::LanCompleteClientPairing { uri, accepted } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::complete_client_pairing_in_root(&root, uri, accepted),
            LanPeerUpdated { peer }
        )),

        Command::LanListPeers => ok_res!(
            crate::lan_sync::get_lan_status(),
            st => LanPeersList { peers: st.peers }
        ),

        Command::LanRevokePeer { peer_id } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::revoke_paired_peer_in_root(&root, peer_id),
            revoked => LanPeerRevoked { peer_id: peer_id.clone(), revoked }
        )),

        Command::LanUpdatePeerPermissions {
            peer_id,
            allow_open_remote,
            allow_receive_documents,
            allow_vault_sync,
            ws_url,
        } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::update_peer_permissions_in_root(
                &root,
                peer_id,
                *allow_open_remote,
                *allow_receive_documents,
                *allow_vault_sync,
                ws_url.as_deref(),
            ),
            LanPeerUpdated { peer }
        )),

        Command::LanCreateAuthChallenge => {
            ok_res!(crate::lan_sync::create_auth_challenge(), LanChallengeCreated { challenge_b64 })
        }

        Command::LanComputeClientAuth {
            peer_id,
            server_challenge_b64,
        } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::compute_client_auth_in_root(&root, peer_id, server_challenge_b64),
            LanClientAuthComputed { hello }
        )),

        Command::LanVerifyClientAuth {
            peer_id,
            server_challenge_b64,
            client_auth_tag,
            client_challenge_b64,
        } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::verify_client_auth_in_root(
                &root,
                peer_id,
                server_challenge_b64,
                client_auth_tag,
                client_challenge_b64,
            ),
            LanClientAuthVerified { verified }
        )),

        Command::LanVerifyServerAuth {
            peer_id,
            client_challenge_b64,
            server_challenge_b64,
            server_auth_tag,
        } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::verify_server_auth_in_root(
                &root,
                peer_id,
                client_challenge_b64,
                server_challenge_b64,
                server_auth_tag,
            ),
            LanServerAuthVerified { valid }
        )),

        Command::LanSealPeerMessage {
            peer_id,
            seq,
            msg_type,
            payload,
        } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::seal_peer_message_in_root(&root, peer_id, *seq, msg_type, payload),
            LanMessageSealed { envelope }
        )),

        Command::LanOpenPeerMessage { peer_id, envelope } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::open_peer_message_in_root(&root, peer_id, envelope),
            LanMessageOpened { frame }
        )),

        Command::LanBuildVaultSnapshot {
            case_ids,
            include_media,
        } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::build_lan_vault_snapshot_in_root(&root, case_ids.clone(), *include_media),
            LanVaultSnapshotBuilt { snapshot }
        )),

        Command::LanApplyVaultSnapshot { archive_b64 } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::apply_lan_vault_snapshot_in_root(&root, archive_b64),
            BackupRestored { report }
        )),

        Command::LanIngestDocumentHandoff { handoff } => with_vault_root!(|root| ok_res!(
            crate::lan_sync::ingest_lan_document_handoff_in_root(&root, handoff),
            LanHandoffIngested { result }
        )),

        Command::ListCalculationProfiles => CommandResult::CalculationProfiles {
            profiles: crate::profiles::list_calculation_profiles(),
        },

        Command::GetCalculationProfile { id } => match crate::profiles::get_calculation_profile(id) {
            Ok(profile) => {
                let digest = profile.compute_digest();
                CommandResult::CalculationProfile { profile, digest }
            }
            Err(reason) => CommandResult::Error { reason },
        },

        Command::SaveCalculationProfile { profile } => {
            ok_res!(
                crate::profiles::save_calculation_profile(profile.clone()),
                (saved, digest) => CalculationProfile {
                    profile: saved,
                    digest,
                }
            )
        }

        Command::DeleteCalculationProfile { id } => {
            ok_res!(
                crate::profiles::delete_calculation_profile(id),
                CalculationProfileDeleted { deleted }
            )
        }

        Command::ListWidgetPresets => CommandResult::WidgetPresets {
            presets: crate::widgets::list_widget_presets(),
            slots: crate::widgets::list_widget_slots(),
        },

        Command::ListWidgetConfigs => CommandResult::WidgetConfigs {
            configs: crate::widgets::list_widget_configs(),
        },

        Command::SaveWidgetConfig { config } => {
            ok_res!(
                crate::widgets::save_widget_config(config.clone()),
                WidgetConfigSaved { config }
            )
        }

        Command::DeleteWidgetConfig { id } => {
            ok_res!(
                crate::widgets::delete_widget_config(id),
                WidgetConfigDeleted { deleted }
            )
        }

        Command::EvaluateWidget {
            widget_id,
            config,
            jd_ut,
        } => {
            match resolve_widget_cfg(widget_id.as_deref(), config.as_ref())
                .and_then(|cfg| crate::widgets::evaluate_widget(&cfg, *jd_ut))
            {
                Ok(snapshot) => CommandResult::WidgetSnapshot { snapshot },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::ComputeWatchSnapshot { start_jd_ut } => match crate::watch::compute_watch_snapshot(*start_jd_ut) {
            Ok(snapshot) => CommandResult::WatchSnapshot { snapshot },
            Err(reason) => CommandResult::Error { reason },
        },

        Command::ApplyWatchCommand { command } => CommandResult::WatchCommandOutcome {
            outcome: crate::watch::apply_watch_command(command),
        },

        Command::ComputeWidgetTimeline {
            widget_id,
            config,
            start_jd_ut,
            hours,
        } => {
            match resolve_widget_cfg(widget_id.as_deref(), config.as_ref())
                .and_then(|cfg| crate::widgets::compute_widget_timeline(&cfg, *start_jd_ut, hours.unwrap_or(24)))
            {
                Ok(bundle) => CommandResult::WidgetTimeline { bundle },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::ExportWidgetAdaptiveCard {
            widget_id,
            config,
            jd_ut,
        } => {
            match resolve_widget_cfg(widget_id.as_deref(), config.as_ref())
                .and_then(|cfg| {
                    let snap = crate::widgets::evaluate_widget(&cfg, *jd_ut)?;
                    let card = crate::widgets::to_adaptive_card_v15(&snap);
                    Ok((snap.widget_id, card))
                }) {
                Ok((wid, card)) => CommandResult::WidgetAdaptiveCard { widget_id: wid, card },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::RenderWidgetShareCard {
            widget_id,
            config,
            aspect,
            jd_ut,
            output_path,
        } => {
            match resolve_widget_cfg(widget_id.as_deref(), config.as_ref()).and_then(|cfg| {
                crate::widgets::render_widget_share_card_png(
                    &cfg,
                    aspect.as_deref().unwrap_or("story_9x16"),
                    *jd_ut,
                    output_path.as_deref(),
                )
            }) {
                Ok(card) => CommandResult::WidgetCardRendered { card },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::ListDesktopChartWidgets => CommandResult::DesktopChartWidgets {
            widgets: crate::widget_wheel::list_desktop_chart_widgets_in_root(&crate::ui_theme::resolve_vault_root_dir()),
        },

        Command::SaveDesktopChartWidget { widget } => {
            match crate::widget_wheel::save_desktop_chart_widget_in_root(&crate::ui_theme::resolve_vault_root_dir(), widget.clone()) {
                Ok(widget) => CommandResult::DesktopChartWidgetSaved { widget },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::DeleteDesktopChartWidget { id } => {
            match crate::widget_wheel::delete_desktop_chart_widget_in_root(&crate::ui_theme::resolve_vault_root_dir(), id) {
                Ok(deleted) => CommandResult::WidgetConfigDeleted { deleted },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::RenderChartWheelPng { request } => {
            match crate::widget_wheel::render_chart_wheel(request) {
                Ok(frame) => CommandResult::ChartWheelRendered { frame },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::RenderChartWheelTimeline { request, jds, count, step_minutes } => {
            match crate::widget_wheel::render_chart_wheel_timeline(request, jds.as_deref(), *count, *step_minutes) {
                Ok(frames) => CommandResult::ChartWheelTimeline { frames },
                Err(reason) => CommandResult::Error { reason },
            }
        }

        Command::Research(rcmd) => {
            match crate::research_intent::dispatch_research_command(rcmd) {
                Ok(rres) => CommandResult::Research(Box::new(rres)),
                Err(reason) => CommandResult::Error { reason },
            }
        }
    }
}

fn resolve_widget_cfg(
    widget_id: Option<&str>,
    config: Option<&crate::widgets::WidgetConfig>,
) -> Result<crate::widgets::WidgetConfig, String> {
    if let Some(c) = config {
        return Ok(c.clone());
    }
    let id = widget_id
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "Widget command requires widget_id or config".to_string())?;
    crate::widgets::resolve_widget_config_in_root(&crate::ui_theme::resolve_vault_root_dir(), id)
}

fn format_ayanamsha_dms(deg_val: f64) -> String {
    let sign = if deg_val < 0.0 { "-" } else { "" };
    let abs = deg_val.abs();
    let d = abs.floor() as u32;
    let rem_m = (abs - d as f64) * 60.0;
    let m = rem_m.floor() as u32;
    let s = (rem_m - m as f64) * 60.0;
    format!("{sign}{d:02}°{m:02}'{s:06.3}\"")
}

fn execute_get_sidereal_catalog(ayanamsha_key: Option<&str>) -> CommandResult {
    use laminar_one::sidereal::{
        Ayanamsha, builtin_ayanamsha_catalog, builtin_sidereal_presets, builtin_stellar_catalog,
        nutation_model_catalog, precession_model_catalog,
    };

    let base_aya = ayanamsha_key
        .and_then(Ayanamsha::parse_key)
        .unwrap_or(Ayanamsha::Lahiri);
    let reference_frames = vec![
        SiderealOptionInfo {
            id: "eclipticOfDate".to_string(),
            label: "True Ecliptic of Date".to_string(),
            description: "True equinox and ecliptic of date (precession + nutation).".to_string(),
        },
        SiderealOptionInfo {
            id: "meanEclipticOfDate".to_string(),
            label: "Mean Ecliptic of Date".to_string(),
            description: "Mean precessed ecliptic of date (zero nutation).".to_string(),
        },
        SiderealOptionInfo {
            id: "j2000".to_string(),
            label: "J2000.0 Ecliptic".to_string(),
            description: "Fixed mean ecliptic and equinox of J2000.0 (JD 2451545.0 TT).".to_string(),
        },
        SiderealOptionInfo {
            id: "b1950".to_string(),
            label: "B1950.0 Ecliptic".to_string(),
            description: "Fixed Besselian 1950.0 ecliptic reference frame.".to_string(),
        },
        SiderealOptionInfo {
            id: "fixedEpoch".to_string(),
            label: "Fixed Epoch (t0)".to_string(),
            description: "Custom reference epoch ecliptic for precession-corrected charts.".to_string(),
        },
        SiderealOptionInfo {
            id: "solarSystemInvariable".to_string(),
            label: "Solar-System Invariable Plane".to_string(),
            description: "Souami & Souchay (2012) solar-system angular-momentum plane (SE_SIDBIT_SSY_PLANE).".to_string(),
        },
        SiderealOptionInfo {
            id: "experimentalInstantaneousInvariable".to_string(),
            label: "Instantaneous Angular-Momentum Plane (Experimental)".to_string(),
            description: "Dynamically computed instantaneous DE441 planetary L = Σ GM r×v plane.".to_string(),
        },
        SiderealOptionInfo {
            id: "galactic".to_string(),
            label: "IAU Galactic Frame".to_string(),
            description: "IAU Galactic (l, b) triad anchored via Murray/Hipparcos J2000 rotation.".to_string(),
        },
    ];
    let projection_methods = vec![
        SiderealOptionInfo {
            id: "traditionalAyanamshaSubtraction".to_string(),
            label: "Traditional Ayanamsha Subtraction".to_string(),
            description: "Compute tropical ecliptic of date and subtract ayanamsha longitude.".to_string(),
        },
        SiderealOptionInfo {
            id: "eclipticOfDateConsistent".to_string(),
            label: "Consistent Ecliptic of Date (3D)".to_string(),
            description: "Consistent 3D frame projection matching SE_SIDBIT_ECL_DATE.".to_string(),
        },
        SiderealOptionInfo {
            id: "referenceEpochProjection".to_string(),
            label: "Fixed Reference Epoch (t0)".to_string(),
            description: "3D rotation onto a fixed epoch ecliptic (SE_SIDBIT_ECL_T0).".to_string(),
        },
        SiderealOptionInfo {
            id: "fixedStarBound".to_string(),
            label: "Fixed-Star-Bound Ecliptic".to_string(),
            description: "Lock zero point dynamically to propagated ICRS stellar coordinates.".to_string(),
        },
        SiderealOptionInfo {
            id: "solarSystemPlaneProjection".to_string(),
            label: "Solar-System Plane Projection".to_string(),
            description: "3D projection onto the invariant/invariable plane.".to_string(),
        },
    ];

    CommandResult::SiderealCatalog {
        presets: builtin_sidereal_presets(base_aya),
        ayanamshas: builtin_ayanamsha_catalog(),
        precession_models: precession_model_catalog(),
        nutation_models: nutation_model_catalog(),
        reference_frames,
        projection_methods,
        stellar_anchors: builtin_stellar_catalog(),
        saved_presets: crate::cases::list_saved_sidereal_presets(),
    }
}

fn execute_inspect_sidereal_ayanamsha(
    key: &str,
    jd_ut_opt: Option<f64>,
    config_opt: Option<&laminar_one::sidereal::SiderealConfig>,
) -> CommandResult {
    use laminar_one::sidereal::{
        Ayanamsha, JulianDate, PreparedSiderealTransform, SiderealConfig, SiderealPreset,
    };

    let jd_ut = jd_ut_opt.unwrap_or(2451545.0);
    if !jd_ut.is_finite() {
        return CommandResult::Error {
            reason: "jd_ut must be finite".to_string(),
        };
    }

    let cfg = if let Some(c) = config_opt {
        c.clone()
    } else if let Some(ay) = Ayanamsha::parse_key(key) {
        SiderealConfig::from_preset(SiderealPreset::ModernIau2006A, ay)
    } else {
        match SiderealConfig::from_short_spec(key) {
            Ok(c) => c,
            Err(e) => {
                return CommandResult::Error {
                    reason: e.to_string(),
                };
            }
        }
    };

    let date = JulianDate::from_f64(jd_ut);
    let prep = match PreparedSiderealTransform::prepare(date, &cfg) {
        Ok(p) => p,
        Err(e) => {
            return CommandResult::Error {
                reason: e.to_string(),
            };
        }
    };
    let aya_deg = prep.ayanamsha_rad.to_degrees();
    let iflag = (laminar_one::bindings::SEFLG_SWIEPH
        | laminar_one::bindings::SEFLG_SPEED
        | laminar_one::bindings::SEFLG_SIDEREAL) as i32;
    let diagnostics = prep.diagnostic_report(iflag);
    let dt = crate::ops::jd_to_utc(jd_ut);

    CommandResult::SiderealAyanamshaInspection {
        metadata: cfg.ayanamsha.metadata(),
        jd_ut,
        utc_datetime: format!("{} UTC", dt.format("%Y-%m-%d %H:%M:%S")),
        ayanamsha_deg: aya_deg,
        ayanamsha_dms: format_ayanamsha_dms(aya_deg),
        ayanamsha_rad: prep.ayanamsha_rad,
        config: cfg,
        diagnostics,
    }
}

fn execute_get_sidereal_diagnostics(
    jd_ut: f64,
    config: &laminar_one::sidereal::SiderealConfig,
) -> CommandResult {
    if !jd_ut.is_finite() {
        return CommandResult::Error {
            reason: "jd_ut must be finite".to_string(),
        };
    }
    let iflag = (laminar_one::bindings::SEFLG_SWIEPH
        | laminar_one::bindings::SEFLG_SPEED
        | laminar_one::bindings::SEFLG_SIDEREAL) as i32;
    match laminar_one::sidereal::PreparedSiderealTransform::prepare(
        laminar_one::sidereal::JulianDate::from_f64(jd_ut),
        config,
    ) {
        Ok(prep) => CommandResult::SiderealDiagnostics {
            report: prep.diagnostic_report(iflag),
        },
        Err(e) => CommandResult::Error {
            reason: e.to_string(),
        },
    }
}

fn execute_compare_sidereal_configs(
    jd_ut: f64,
    configs: &[laminar_one::sidereal::SiderealConfig],
    specs: &[String],
    body_ids: &[i32],
    sweep_start_year: Option<f64>,
    sweep_end_year: Option<f64>,
    sweep_steps: Option<usize>,
) -> CommandResult {
    use laminar_one::sidereal::{
        JulianDate, PreparedSiderealTransform, RAD_TO_ARCSEC, SiderealConfig,
        calculate_ayanamsha, calculate_planets_sidereal, nakshatra_from_sidereal_lon_rad,
        signed_angle_diff_rad,
    };

    if !jd_ut.is_finite() {
        return CommandResult::Error {
            reason: "jd_ut must be finite".to_string(),
        };
    }

    let mut resolved_cfgs: Vec<SiderealConfig> = configs.to_vec();
    for sp in specs {
        match SiderealConfig::from_short_spec(sp) {
            Ok(c) => resolved_cfgs.push(c),
            Err(e) => {
                return CommandResult::Error {
                    reason: format!("Invalid sidereal spec '{sp}': {e}"),
                };
            }
        }
    }
    if resolved_cfgs.is_empty() {
        return CommandResult::Error {
            reason: "CompareSiderealConfigs requires at least one configuration or spec"
                .to_string(),
        };
    }

    let date = JulianDate::from_f64(jd_ut);
    let base_iflag = (laminar_one::bindings::SEFLG_SWIEPH
        | laminar_one::bindings::SEFLG_SPEED
        | laminar_one::bindings::SEFLG_SIDEREAL) as i32;

    let mut summaries = Vec::with_capacity(resolved_cfgs.len());
    let mut per_cfg_states = Vec::with_capacity(resolved_cfgs.len());

    for (idx, cfg) in resolved_cfgs.iter().enumerate() {
        let prep = match PreparedSiderealTransform::prepare(date, cfg) {
            Ok(p) => p,
            Err(e) => {
                return CommandResult::Error {
                    reason: format!("Config #{idx} failed validation: {e}"),
                };
            }
        };
        let states = match calculate_planets_sidereal(date, body_ids, cfg) {
            Ok(s) => s,
            Err(e) => {
                return CommandResult::Error {
                    reason: format!("Config #{idx} planetary calculation failed: {e}"),
                };
            }
        };
        let diag = prep.diagnostic_report(base_iflag);
        let aya_deg = prep.ayanamsha_rad.to_degrees();
        let label = cfg
            .preset_name
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| {
                format!(
                    "{} ({})",
                    cfg.ayanamsha.metadata().name,
                    cfg.frame.label()
                )
            });
        summaries.push(SiderealComparisonConfigSummary {
            index: idx,
            label,
            ayanamsha_deg: aya_deg,
            ayanamsha_dms: format_ayanamsha_dms(aya_deg),
            frame: cfg.frame.label(),
            projection: cfg.projection.label().to_string(),
            precession: cfg.precession.metadata().name,
            nutation: cfg.nutation.metadata().name,
            fingerprint: diag.reproducibility_fingerprint,
            config: cfg.clone(),
        });
        per_cfg_states.push(states);
    }

    let trop_pos = crate::ops::compute_planet_positions(jd_ut, body_ids);
    let mut body_rows = Vec::with_capacity(body_ids.len());

    for &id in body_ids {
        let Some(base_st) = per_cfg_states[0]
            .iter()
            .find(|(bid, _)| *bid == id)
            .map(|(_, st)| *st)
        else {
            continue;
        };
        let trop_lon_deg = trop_pos
            .iter()
            .find(|p| p.name == crate::bodies::body_name(id))
            .map(|p| p.lon.rem_euclid(360.0))
            .unwrap_or(0.0);

        let mut entries = Vec::with_capacity(resolved_cfgs.len());
        for (c_idx, states) in per_cfg_states.iter().enumerate() {
            let st = states
                .iter()
                .find(|(bid, _)| *bid == id)
                .map(|(_, s)| *s)
                .unwrap_or(base_st);
            let (lon_raw, lat_deg, _) = st.position.to_degrees();
            let lon_deg = lon_raw.rem_euclid(360.0);
            let zp = crate::zodiac::ZodiacPosition::from_lon(lon_deg);
            let nak = nakshatra_from_sidereal_lon_rad(st.position.longitude);
            let d_lon_deg =
                signed_angle_diff_rad(base_st.position.longitude, st.position.longitude)
                    .to_degrees();
            let d_lat_arcsec = (st.position.latitude - base_st.position.latitude) * RAD_TO_ARCSEC;
            let sep_arcsec = st.position.angular_separation(base_st.position) * RAD_TO_ARCSEC;

            entries.push(SiderealComparisonCell {
                config_index: c_idx,
                lon_deg,
                lat_deg,
                speed_deg_day: st.lon_speed.to_degrees(),
                sign_name: format!("{:?}", zp.sign),
                deg: zp.degrees,
                min: zp.minutes,
                sec: zp.seconds,
                nakshatra: nak.name,
                nakshatra_pada: nak.pada,
                nakshatra_lord: nak.lord,
                delta_lon_from_base_deg: d_lon_deg,
                delta_lat_from_base_arcsec: d_lat_arcsec,
                angular_sep_from_base_arcsec: sep_arcsec,
            });
        }

        body_rows.push(SiderealComparisonBodyRow {
            body_id: id,
            name: crate::bodies::body_name(id),
            tropical_lon_deg: trop_lon_deg,
            entries,
        });
    }

    let mut drift_series = Vec::new();
    if sweep_start_year.is_some() || sweep_end_year.is_some() {
        let y0 = sweep_start_year.unwrap_or(-2000.0);
        let y1 = sweep_end_year.unwrap_or(2500.0);
        let steps = sweep_steps.unwrap_or(46).clamp(2, 500);
        let years: Vec<f64> = (0..steps)
            .map(|i| y0 + (y1 - y0) * (i as f64) / ((steps - 1) as f64))
            .collect();
        let jds: Vec<f64> = years
            .iter()
            .map(|&yr| JulianDate::from_julian_year(yr).to_f64())
            .collect();

        for (c_idx, cfg) in resolved_cfgs.iter().enumerate() {
            let ayan_vals: Vec<Option<f64>> = years
                .iter()
                .map(|&yr| {
                    calculate_ayanamsha(JulianDate::from_julian_year(yr), cfg)
                        .ok()
                        .map(|rad| rad.to_degrees())
                })
                .collect();
            drift_series.push(SiderealDriftSeries {
                config_index: c_idx,
                label: summaries[c_idx].label.clone(),
                years: years.clone(),
                jds: jds.clone(),
                ayanamsha_deg: ayan_vals,
            });
        }
    }

    let dt = crate::ops::jd_to_utc(jd_ut);
    CommandResult::SiderealComparison {
        jd_ut,
        utc_datetime: format!("{} UTC", dt.format("%Y-%m-%d %H:%M:%S")),
        configs: summaries,
        body_rows,
        ayanamsha_drift_series: drift_series,
    }
}

/// Dispatches a `Command` in-process while recording its execution in the
/// runtime flight recorder.
pub fn dispatch_intent_traced(cmd: &Command) -> CommandResult {
    let ctx = crate::runtime::ExecCtx::root(crate::runtime::OperationType::Intent(
        std::sync::Arc::new(Intent::Command(cmd.clone())),
    ));
    let res = execute_command_core(cmd);
    let status = match &res {
        CommandResult::Error { reason } => crate::runtime::Status::Error(reason.clone()),
        _ => crate::runtime::Status::Ok,
    };
    ctx.record(status);
    res
}

/// Parses a single-string intent expression (either JSON `Command`/`Intent`
/// or a human-friendly DSL like `SearchCities("Fairfax", 5)` or `ping`).
pub fn parse_intent_string(input: &str) -> Result<Command, String> {
    let trimmed = input.trim();
    if trimmed.is_empty() {
        return Err("Empty intent string".to_string());
    }

    if trimmed.starts_with('{') || trimmed.starts_with('"') {
        if let Ok(cmd) = serde_json::from_str::<Command>(trimmed) {
            return Ok(cmd);
        }
        if let Ok(intent) = serde_json::from_str::<Intent>(trimmed) {
            return match intent {
                Intent::Command(cmd) => Ok(cmd),
                Intent::Event(_) => Err("Events cannot be dispatched as commands".to_string()),
            };
        }
        if let Ok(serde_json::Value::Object(mut map)) =
            serde_json::from_str::<serde_json::Value>(trimmed)
        {
            if let Some(cmd_name) = map
                .remove("command")
                .or_else(|| map.remove("intent"))
                .and_then(|v| v.as_str().map(str::to_string))
            {
                let wrapped = if map.is_empty() {
                    serde_json::Value::String(cmd_name)
                } else {
                    let mut outer = serde_json::Map::new();
                    outer.insert(cmd_name, serde_json::Value::Object(map));
                    serde_json::Value::Object(outer)
                };
                if let Ok(cmd) = serde_json::from_value::<Command>(wrapped) {
                    return Ok(cmd);
                }
            }
        }
        return Err(format!(
            "Invalid JSON Command: {}",
            serde_json::from_str::<Command>(trimmed).unwrap_err()
        ));
    }

    parse_dsl_command(trimmed)
}

/// Parses an ASCII IPC payload (`Intent` JSON, `Command` JSON, or single-string DSL).
pub fn parse_ipc_text_intent(input: &str) -> Result<Intent, String> {
    let trimmed = input.trim();
    if trimmed.starts_with('{') {
        if let Ok(intent) = serde_json::from_str::<Intent>(trimmed) {
            return Ok(intent);
        }
    }
    parse_intent_string(trimmed).map(Intent::Command)
}

pub fn serialize_intent_result_json(res: &IntentResult) -> Result<String, String> {
    serde_json::to_string(res).map_err(|e| e.to_string())
}

pub fn serialize_intent_json(intent: &Intent) -> Result<String, String> {
    serde_json::to_string(intent).map_err(|e| e.to_string())
}

// ─────────────────────────────────────────────────────────────────────────────
// DSL Parser Helpers
// ─────────────────────────────────────────────────────────────────────────────

fn canonical_name(raw: &str) -> String {
    raw.chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .flat_map(|c| c.to_lowercase())
        .collect()
}

fn split_delimited_args(s: &str, on_comma: bool) -> Result<Vec<String>, String> {
    let mut args = Vec::new();
    let mut cur = String::new();
    let mut in_quotes: Option<char> = None;
    let mut bracket_depth: i32 = 0;
    let mut escape = false;

    for ch in s.chars() {
        if escape {
            cur.push(match ch {
                '\\' => '\\',
                '"' => '"',
                '\'' => '\'',
                'n' => '\n',
                't' => '\t',
                'r' => '\r',
                other => other,
            });
            escape = false;
            continue;
        }
        if let Some(q) = in_quotes {
            if ch == '\\' {
                escape = true;
            } else {
                if ch == q {
                    in_quotes = None;
                }
                cur.push(ch);
            }
            continue;
        }
        let is_sep = bracket_depth == 0 && if on_comma { ch == ',' } else { ch.is_whitespace() };
        match ch {
            '"' | '\'' => {
                in_quotes = Some(ch);
                cur.push(ch);
            }
            '[' | '{' => {
                bracket_depth += 1;
                cur.push(ch);
            }
            ']' | '}' => {
                bracket_depth -= 1;
                cur.push(ch);
            }
            _ if is_sep => {
                let t = cur.trim();
                if !t.is_empty() {
                    args.push(t.to_string());
                }
                cur.clear();
            }
            _ => cur.push(ch),
        }
    }
    if in_quotes.is_some() {
        return Err("Unterminated string literal in intent".to_string());
    }
    let t = cur.trim();
    if !t.is_empty() {
        args.push(t.to_string());
    }
    Ok(args)
}

fn split_dsl_args(s: &str) -> Result<Vec<String>, String> {
    split_delimited_args(s, true)
}

fn split_whitespace_args(s: &str) -> Result<Vec<String>, String> {
    split_delimited_args(s, false)
}

fn unquote(raw: &str) -> String {
    let t = raw.trim();
    if t.len() >= 2
        && ((t.starts_with('"') && t.ends_with('"')) || (t.starts_with('\'') && t.ends_with('\'')))
    {
        t[1..t.len() - 1].to_string()
    } else {
        t.to_string()
    }
}

fn parse_num<T: std::str::FromStr>(raw: &str, expected: &str, name: &str) -> Result<T, String> {
    unquote(raw)
        .parse::<T>()
        .map_err(|_| format!("Expected {expected} for {name}, got '{raw}'"))
}

fn parse_f64(raw: &str, name: &str) -> Result<f64, String> { parse_num(raw, "number", name) }
fn parse_i32(raw: &str, name: &str) -> Result<i32, String> { parse_num(raw, "integer", name) }
fn parse_u32(raw: &str, name: &str) -> Result<u32, String> { parse_num(raw, "unsigned integer", name) }
fn parse_u8(raw: &str, name: &str) -> Result<u8, String> { parse_num(raw, "byte integer", name) }

fn parse_bool(raw: &str, name: &str) -> Result<bool, String> {
    match unquote(raw).to_ascii_lowercase().as_str() {
        "true" | "1" | "yes" => Ok(true),
        "false" | "0" | "no" => Ok(false),
        _ => Err(format!("Expected boolean for {name}, got '{raw}'")),
    }
}

fn parse_string_list(raw: &str) -> Vec<String> {
    let t = unquote(raw);
    let trimmed = t.trim();
    if trimmed.is_empty() || trimmed == "[]" {
        return Vec::new();
    }
    if trimmed.starts_with('[') {
        if let Ok(arr) = serde_json::from_str::<Vec<String>>(trimmed) {
            return arr;
        }
    }
    trimmed
        .split(|c: char| c.is_whitespace() || c == ';')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .collect()
}

fn parse_i32_list(raw: &str, name: &str) -> Result<Vec<i32>, String> {
    let t = raw.trim();
    if t.is_empty() || t == "[]" || t.eq_ignore_ascii_case("default") {
        return Ok(Vec::new());
    }
    if t.starts_with('[') {
        return serde_json::from_str::<Vec<i32>>(t)
            .map_err(|_| format!("Expected integer list for {name}, got '{raw}'"));
    }
    t.split(',')
        .map(|s| parse_i32(s, name))
        .collect()
}

fn parse_opt_i32(raw: &str, name: &str) -> Result<Option<i32>, String> {
    let t = unquote(raw);
    if t.is_empty() || t.eq_ignore_ascii_case("null") || t.eq_ignore_ascii_case("none") || t.eq_ignore_ascii_case("tropical") {
        Ok(None)
    } else {
        parse_i32(&t, name).map(Some)
    }
}

fn strip_named_prefix(arg: &str) -> (&str, &str) {
    // Only treat as `key=value` if not inside quotes and left side is alphanumeric/_
    let trimmed = arg.trim();
    if !trimmed.starts_with('"') && !trimmed.starts_with('\'') {
        if let Some(eq) = trimmed.find('=') {
            let k = trimmed[..eq].trim();
            if !k.is_empty() && k.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
                return (k, trimmed[eq + 1..].trim());
            }
        }
    }
    ("", trimmed)
}

fn arg_val<'a>(args: &'a [String], idx: usize, keys: &[&str]) -> Option<&'a str> {
    DslArgs(args).named_raw(keys).or_else(|| {
        args.get(idx).and_then(|s| {
            let (k, v) = strip_named_prefix(s);
            k.is_empty().then_some(v)
        })
    })
}

struct DslArgs<'a>(&'a [String]);

impl<'a> DslArgs<'a> {
    fn raw(&self, idx: usize, keys: &[&str]) -> Option<&'a str> {
        arg_val(self.0, idx, keys)
    }
    fn named_raw(&self, keys: &[&str]) -> Option<&'a str> {
        for a in self.0 {
            let (k, v) = strip_named_prefix(a);
            if !k.is_empty() && keys.iter().any(|cand| cand.eq_ignore_ascii_case(k)) {
                return Some(v);
            }
        }
        None
    }
    fn named_str(&self, keys: &[&str]) -> Option<String> {
        self.named_raw(keys).map(unquote)
    }
    fn opt_str(&self, idx: usize, keys: &[&str]) -> Option<String> {
        self.raw(idx, keys).map(unquote)
    }
    fn opt_non_null(&self, idx: usize, keys: &[&str]) -> Option<String> {
        self.opt_str(idx, keys)
            .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("null") && !s.eq_ignore_ascii_case("none"))
    }
    fn str_or(&self, idx: usize, keys: &[&str], default: &str) -> String {
        self.opt_str(idx, keys).unwrap_or_else(|| default.to_string())
    }
    fn non_empty_or(&self, idx: usize, keys: &[&str], default: &str) -> String {
        self.opt_str(idx, keys).filter(|s| !s.is_empty()).unwrap_or_else(|| default.to_string())
    }
    fn req_str(&self, idx: usize, keys: &[&str], err: &str) -> Result<String, String> {
        self.opt_str(idx, keys).ok_or_else(|| err.to_string())
    }
    fn opt_num<T: std::str::FromStr>(&self, idx: usize, keys: &[&str], expected: &str, name: &str) -> Result<Option<T>, String> {
        self.raw(idx, keys).map(|v| parse_num(v, expected, name)).transpose()
    }
    fn opt_num_non_null<T: std::str::FromStr>(&self, idx: usize, keys: &[&str], expected: &str, name: &str) -> Result<Option<T>, String> {
        self.opt_non_null(idx, keys).map(|s| parse_num(&s, expected, name)).transpose()
    }
    fn num_or<T: std::str::FromStr>(&self, idx: usize, keys: &[&str], expected: &str, name: &str, default: T) -> Result<T, String> {
        Ok(self.opt_num(idx, keys, expected, name)?.unwrap_or(default))
    }
    fn req_num<T: std::str::FromStr>(&self, idx: usize, keys: &[&str], expected: &str, name: &str, err: &str) -> Result<T, String> {
        let v = self.raw(idx, keys).ok_or_else(|| err.to_string())?;
        parse_num(v, expected, name)
    }
    fn opt_opt_i32(&self, idx: usize, keys: &[&str], name: &str) -> Result<Option<i32>, String> {
        self.raw(idx, keys).map(|v| parse_opt_i32(v, name)).transpose().map(Option::flatten)
    }
    fn opt_i32_list(&self, idx: usize, keys: &[&str], name: &str) -> Result<Vec<i32>, String> {
        Ok(self.opt_i32_list_opt(idx, keys, name)?.unwrap_or_default())
    }
    fn opt_i32_list_opt(&self, idx: usize, keys: &[&str], name: &str) -> Result<Option<Vec<i32>>, String> {
        self.raw(idx, keys).map(|v| parse_i32_list(v, name)).transpose()
    }
    fn opt_id_list(&self, idx: usize, keys: &[&str]) -> Vec<String> {
        self.raw(idx, keys).map(parse_id_list_dsl).unwrap_or_default()
    }
    fn opt_csv_opt(&self, idx: usize, keys: &[&str]) -> Option<Vec<String>> {
        self.opt_str(idx, keys).map(|raw| {
            raw.split(',').map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).collect()
        })
    }
    fn opt_bool(&self, idx: usize, keys: &[&str], name: &str) -> Result<Option<bool>, String> {
        self.raw(idx, keys).map(|v| parse_bool(v, name)).transpose()
    }
    fn opt_bool_non_null(&self, idx: usize, keys: &[&str], name: &str) -> Result<Option<bool>, String> {
        self.opt_non_null(idx, keys).map(|s| parse_bool(&s, name)).transpose()
    }
    fn bool_or(&self, idx: usize, keys: &[&str], name: &str, default: bool) -> Result<bool, String> {
        Ok(self.opt_bool(idx, keys, name)?.unwrap_or(default))
    }
    fn req_date(&self, idx: usize, keys: &[&str], err: &str) -> Result<f64, String> {
        let raw = self.req_str(idx, keys, err)?;
        crate::timeline::parse_flexible_timeline_date(&raw)
    }
    fn opt_date(&self, idx: usize, keys: &[&str]) -> Result<Option<f64>, String> {
        self.opt_str(idx, keys).map(|s| crate::timeline::parse_flexible_timeline_date(&s)).transpose()
    }
    fn json_first<T: serde::de::DeserializeOwned>(&self, name: &str) -> Option<Result<T, String>> {
        let first = self.0.first()?.trim();
        first.starts_with('{').then(|| serde_json::from_str(first).map_err(|e| format!("Invalid {name} JSON: {e}")))
    }
    fn geo_hsys(&self, start_idx: usize, default_has_loc: Option<bool>, default_hsys: &str) -> Result<(bool, f64, f64, String), String> {
        let has_location = match self.opt_bool(start_idx, &["has_location", "located"], "has_location")? {
            Some(b) => b,
            None => default_has_loc.unwrap_or_else(|| self.raw(start_idx + 1, &["lat"]).is_some()),
        };
        let lat = self.num_or::<f64>(start_idx + 1, &["lat"], "number", "lat", 51.4779)?;
        let lon = self.num_or::<f64>(start_idx + 2, &["lon"], "number", "lon", -0.0015)?;
        let hsys = self.str_or(start_idx + 3, &["hsys"], default_hsys);
        Ok((has_location, lat, lon, hsys))
    }
}

fn parse_lot_spec(raw: &str) -> Result<(bool, Option<u8>), String> {
    let val = unquote(raw).to_ascii_lowercase();
    match val.as_str() {
        "false" | "0" | "fortune" => Ok((false, Some(0))),
        "true" | "1" | "spirit" => Ok((true, Some(1))),
        "2" | "eros" => Ok((false, Some(2))),
        "3" | "victory" | "nike" => Ok((false, Some(3))),
        "4" | "necessity" | "ananke" => Ok((false, Some(4))),
        "5" | "courage" | "tharsos" => Ok((false, Some(5))),
        "6" | "nemesis" => Ok((false, Some(6))),
        _ => Err(format!("Unknown lot/use_spirit '{raw}' (use 0..6 or Fortune/Spirit/Eros/Victory/Necessity/Courage/Nemesis)")),
    }
}

fn parse_dsl_command(input: &str) -> Result<Command, String> {
    let trimmed = input.trim();
    let cmd_end = trimmed
        .find(|c: char| c.is_whitespace() || c == '(')
        .unwrap_or(trimmed.len());
    let after_ws = trimmed[cmd_end..].trim_start();
    let (cmd_raw, args) = if after_ws.starts_with('(') {
        if !trimmed.ends_with(')') {
            return Err("Missing closing ')' in intent call".to_string());
        }
        let open = trimmed.len() - after_ws.len();
        let head = trimmed[..open].trim();
        let inner = &trimmed[open + 1..trimmed.len() - 1];
        (head.to_string(), split_dsl_args(inner)?)
    } else {
        let mut parts = split_whitespace_args(trimmed)?;
        if parts.is_empty() {
            return Err("Empty intent".to_string());
        }
        let head = parts.remove(0);
        (head, parts)
    };
    let d = DslArgs(&args);
    macro_rules! dsl_req_str {
        ($variant:ident { $field:ident : $keys:expr, $err:expr }) => {
            Ok(Command::$variant {
                $field: d.req_str(0, $keys, $err)?,
            })
        };
    }

    match canonical_name(&cmd_raw).as_str() {
        "ping" => Ok(Command::Ping),
        "shutdown" => Ok(Command::Shutdown),
        "subscribeevents" | "subscribe" => Ok(Command::SubscribeEvents),
        "getcurrentsky" | "currentsky" | "sky" => Ok(Command::GetCurrentSky),
        "getdiagnostics" | "diagnostics" => Ok(Command::GetDiagnostics),
        "getflightrecord" | "flightrecord" => Ok(Command::GetFlightRecord),
        "getbodyregistry" | "bodyregistry" | "bodies" => Ok(Command::GetBodyRegistry),
        "getsystemcatalog" | "systemcatalog" | "catalog" => Ok(Command::GetSystemCatalog),
        "getzodiaccatalog" | "zodiaccatalog" => Ok(Command::GetZodiacCatalog),
        "listbodycategories" | "bodycategories" => Ok(Command::ListBodyCategories {
            body_ids: body_spec_list(&d.opt_id_list(0, &["body_ids", "bodies"]))?,
        }),
        "savebodycategory" | "bodycategory" => {
            let id = d.named_str(&["id"]);
            Ok(Command::SaveBodyCategory(crate::body_categories::CategoryEdit {
                // Positional form: SaveBodyCategory("Name", "Sun, Moon, ASC")
                name: d.named_str(&["name"]).or_else(|| if id.is_none() { d.opt_str(0, &[]) } else { None }),
                body_ids: match d.raw(1, &["body_ids", "bodies"]) {
                    Some(_) => Some(body_spec_list(&d.opt_id_list(1, &["body_ids", "bodies"]))?),
                    None => None,
                },
                add: body_spec_list(&d.opt_id_list(usize::MAX, &["add"]))?,
                remove: body_spec_list(&d.opt_id_list(usize::MAX, &["remove"]))?,
                id,
            }))
        }
        "deletebodycategory" => dsl_req_str!(DeleteBodyCategory {
            id: &["id", "category"],
            "DeleteBodyCategory requires id"
        }),
        "applybodycategory" | "showcategory" => Ok(Command::ApplyBodyCategory {
            id: d.req_str(0, &["id", "category"], "ApplyBodyCategory requires (category, mode, bodies)")?,
            mode: crate::body_categories::CategoryMode::parse(&d.str_or(1, &["mode"], "add"))?,
            body_ids: body_spec_list(&d.opt_id_list(2, &["body_ids", "bodies", "selection"]))?,
        }),

        "openchart" => Ok(Command::OpenChart {
            name: d.req_str(0, &["name"], "OpenChart requires (name, datetime)")?,
            datetime: d.str_or(1, &["datetime"], "now"),
        }),

        "searchcities" | "cities" => Ok(Command::SearchCities {
            query: d.req_str(0, &["query", "q"], "SearchCities requires (query[, limit])")?,
            limit: d.num_or(1, &["limit"], "positive integer", "limit", 20)?,
        }),

        "getcitycoordinates" | "city" => dsl_req_str!(GetCityCoordinates {
            name: &["name", "city"],
            "GetCityCoordinates requires (name)"
        }),

        "resolvelocaldatetime" | "resolve" => Ok(Command::ResolveLocalDateTime {
            year: d.req_num(0, &["year"], "integer", "year", "ResolveLocalDateTime requires (year, month, day, hour, minute, second, location)")?,
            month: d.req_num(1, &["month"], "unsigned integer", "month", "Missing month")?,
            day: d.req_num(2, &["day"], "unsigned integer", "day", "Missing day")?,
            hour: d.req_num(3, &["hour"], "unsigned integer", "hour", "Missing hour")?,
            minute: d.req_num(4, &["minute"], "unsigned integer", "minute", "Missing minute")?,
            second: d.req_num(5, &["second"], "unsigned integer", "second", "Missing second")?,
            location_name: d.req_str(6, &["location_name", "location"], "Missing location_name")?,
        }),

        "getchartplanets" | "planets" => Ok(Command::GetChartPlanets {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetChartPlanets requires (jd_ut[, body_ids])")?,
            body_ids: d.opt_i32_list(1, &["body_ids", "bodies"], "body_ids")?,
        }),

        "getcharthouses" | "houses" => Ok(Command::GetChartHouses {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetChartHouses requires (jd_ut, lat, lon[, hsys])")?,
            lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
            lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
            hsys: d.str_or(3, &["hsys"], "W"),
        }),

        "getchartanalysis" | "chartanalysis" | "chart" => Ok(Command::GetChartAnalysis {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetChartAnalysis requires (jd_ut, lat, lon[, hsys, sidereal_ayanamsa, body_ids])")?,
            lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
            lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
            hsys: d.str_or(3, &["hsys"], "W"),
            sidereal_ayanamsa: d.opt_opt_i32(4, &["sidereal_ayanamsa", "ayanamsa"], "sidereal_ayanamsa")?,
            body_ids: d.opt_i32_list(5, &["body_ids", "bodies"], "body_ids")?,
            sidereal_config: None,
            options: None,
        }),

        "getvargachart" | "vargachart" => {
            let div_raw = d.str_or(5, &["division", "varga"], "D9");
            let division = crate::vedic::varga::VargaDivision::from_code(&div_raw)?;
            Ok(Command::GetVargaChart {
                jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetVargaChart requires (jd_ut, lat, lon[, hsys, sidereal_ayanamsa, division])")?,
                lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
                lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
                hsys: d.str_or(3, &["hsys"], "W"),
                sidereal_ayanamsa: d.opt_opt_i32(4, &["sidereal_ayanamsa", "ayanamsa"], "sidereal_ayanamsa")?,
                body_ids: vec![],
                sidereal_config: None,
                options: None,
                division,
                conventions: None,
            })
        }

        "transitvargaoverlay" | "vargatransitoverlay" => {
            let d = DslArgs(&args);
            let varga = d.str_or(2, &["varga", "division"], "D9");
            Ok(Command::TransitVargaOverlay {
                case_id: d.req_str(0, &["case_id", "case"], "TransitVargaOverlay requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "TransitVargaOverlay requires chart_id")?,
                varga,
                date: d.req_date(3, &["date", "jd", "transit_jd"], "TransitVargaOverlay requires date")?,
                window_days: d.num_or(4, &["window_days", "window"], "number", "window_days", default_varga_window_days())?,
            })
        }

        "findplanetingress" | "ingress" => Ok(Command::FindPlanetIngress {
            jd_start: d.req_num(0, &["jd_start"], "number", "jd_start", "FindPlanetIngress requires (jd_start, jd_end, planet_id, target_lon[, forward])")?,
            jd_end: d.req_num(1, &["jd_end"], "number", "jd_end", "Missing jd_end")?,
            planet_id: d.req_num(2, &["planet_id"], "integer", "planet_id", "Missing planet_id")?,
            target_lon: d.req_num(3, &["target_lon"], "number", "target_lon", "Missing target_lon")?,
            forward: d.bool_or(4, &["forward"], "forward", true)?,
        }),

        "getzrperiods" | "zrperiods" | "zr" => {
            let jd_ut = d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetZrPeriods requires (jd_ut, lat, lon[, hsys, span_years, lot_index, body_ids])")?;
            let lat = d.req_num(1, &["lat"], "number", "lat", "Missing lat")?;
            let lon = d.req_num(2, &["lon"], "number", "lon", "Missing lon")?;
            let hsys = d.str_or(3, &["hsys"], "P");
            let span_years = d.num_or(4, &["span_years", "span"], "number", "span_years", 100.0)?;
            let (use_spirit, lot_index) = match d.raw(5, &["lot_index", "lot", "use_spirit"]) {
                Some(v) => parse_lot_spec(v)?,
                None => (false, Some(0)),
            };
            let body_ids = d.opt_i32_list(6, &["body_ids", "bodies"], "body_ids")?;
            Ok(Command::GetZrPeriods {
                jd_ut,
                lat,
                lon,
                hsys,
                span_years,
                use_spirit,
                lot_index,
                body_ids,
                sidereal_ayanamsa: None,
                sidereal_config: None,
            })
        }

        "getzrsubperiods" | "zrsubperiods" | "zrsub" => Ok(Command::GetZrSubperiods {
            parent_start_jd: d.req_num(0, &["parent_start_jd", "start_jd"], "number", "parent_start_jd", "GetZrSubperiods requires (parent_start_jd, parent_end_jd, parent_sign, level)")?,
            parent_end_jd: d.req_num(1, &["parent_end_jd", "end_jd"], "number", "parent_end_jd", "Missing parent_end_jd")?,
            parent_sign: d.req_str(2, &["parent_sign", "sign"], "Missing parent_sign")?,
            level: d.req_num(3, &["level"], "byte integer", "level", "Missing level")?,
        }),

        "getacglines" | "acglines" | "acg" => Ok(Command::GetAcgLines {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetAcgLines requires (jd_ut[, max_orb_deg, body_ids])")?,
            max_orb_deg: d.num_or(1, &["max_orb_deg", "orb"], "number", "max_orb_deg", 5.0)?,
            body_ids: d.opt_i32_list(2, &["body_ids", "bodies"], "body_ids")?,
        }),

        "getacgmapdata" | "acgmapdata" | "acgmap" => Ok(Command::GetAcgMapData {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetAcgMapData requires (jd_ut[, max_orb_deg, body_ids])")?,
            max_orb_deg: d.num_or(1, &["max_orb_deg", "orb"], "number", "max_orb_deg", 5.0)?,
            body_ids: d.opt_i32_list(2, &["body_ids", "bodies"], "body_ids")?,
        }),

        "getacgparans" | "acgparans" | "parans" => Ok(Command::GetAcgParans {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetAcgParans requires (jd_ut[, body_ids])")?,
            body_ids: d.opt_i32_list(1, &["body_ids", "bodies"], "body_ids")?,
        }),

        "explainacgfeature" | "explainacg" | "acgexplain" => Ok(Command::ExplainAcgFeature {
            topic: d.req_str(0, &["topic"], "ExplainAcgFeature requires (topic[, planet_a, angle_a, planet_b, angle_b, lat_deg])")?,
            planet_a: d.opt_str(1, &["planet_a", "planet"]),
            angle_a: d.opt_str(2, &["angle_a", "angle"]),
            planet_b: d.opt_str(3, &["planet_b"]),
            angle_b: d.opt_str(4, &["angle_b"]),
            lat_deg: d.opt_num(5, &["lat_deg", "lat"], "number", "lat_deg")?,
        }),

        "getlunations" | "lunations" => Ok(Command::GetLunations {
            jd_center: d.req_num(0, &["jd_center", "jd"], "number", "jd_center", "GetLunations requires (jd_center[, days_before, days_after])")?,
            days_before: d.num_or(1, &["days_before", "before"], "number", "days_before", 60.0)?,
            days_after: d.num_or(2, &["days_after", "after"], "number", "days_after", 60.0)?,
            sidereal_ayanamsa: None,
            sidereal_config: None,
        }),

        "getlunationcontext" | "lunationcontext" => Ok(Command::GetLunationContext {
            jd_event: d.req_num(0, &["jd_event", "jd"], "number", "jd_event", "GetLunationContext requires (jd_event[, days_before, days_after])")?,
            days_before: d.num_or(1, &["days_before", "before"], "number", "days_before", 60.0)?,
            days_after: d.num_or(2, &["days_after", "after"], "number", "days_after", 60.0)?,
            sidereal_ayanamsa: None,
            sidereal_config: None,
        }),

        "listcases" | "cases" => Ok(Command::ListCases),

        "getcase" | "case" => dsl_req_str!(GetCase {
            case_id: &["case_id", "id"],
            "GetCase requires (case_id)"
        }),

        "findcase" | "findchart" | "searchcases" => dsl_req_str!(FindCase {
            query: &["query", "name", "q"],
            "FindCase requires a name, title or case id"
        }),

        "deletecase" => dsl_req_str!(DeleteCase {
            case_id: &["case_id", "id"],
            "DeleteCase requires (case_id)"
        }),

        "getsparsechart" | "sparsechart" => Ok(Command::GetSparseChart {
            query: crate::sparse::SparseChartQuery {
                zodiac_mode: None,
                year: d.req_num(0, &["year"], "integer", "year", "GetSparseChart requires (year[, month, day, time_type, time_str, location_name])")?,
                month: d.opt_num(1, &["month"], "unsigned integer", "month")?,
                day: d.opt_num(2, &["day"], "unsigned integer", "day")?,
                time_type: d.str_or(3, &["time_type"], "UNKNOWN"),
                time_str: d.opt_str(4, &["time_str", "time"]),
                location_name: d.opt_str(5, &["location_name", "location"]),
                lat: None,
                lon: None,
                timezone: None,
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                body_ids: vec![],
                sidereal_config: None,
            },
        }),

        "getyearephemeris" | "yearephemeris" => Ok(Command::GetYearEphemeris {
            year: d.req_num(0, &["year"], "integer", "year", "GetYearEphemeris requires (year[, lat, lon, body_ids])")?,
            lat: d.opt_num(1, &["lat"], "number", "lat")?,
            lon: d.opt_num(2, &["lon"], "number", "lon")?,
            sidereal_ayanamsa: None,
            body_ids: d.opt_i32_list(3, &["body_ids", "bodies"], "body_ids")?,
            sidereal_config: None,
        }),

        "getplanetariumframe" | "planetarium" => Ok(Command::GetPlanetariumFrame {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetPlanetariumFrame requires (jd_ut[, lat, lon, hsys, body_ids])")?,
            lat: d.opt_num(1, &["lat"], "number", "lat")?,
            lon: d.opt_num(2, &["lon"], "number", "lon")?,
            hsys: d.str_or(3, &["hsys"], "W"),
            body_ids: d.opt_i32_list(4, &["body_ids", "bodies"], "body_ids")?,
        }),

        "getactualskyframe" | "actualsky" => Ok(Command::GetActualSkyFrame {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetActualSkyFrame requires (jd_ut[, lat, lon, topocentric])")?,
            lat: d.opt_num(1, &["lat"], "number", "lat")?,
            lon: d.opt_num(2, &["lon"], "number", "lon")?,
            topocentric: d.bool_or(3, &["topocentric", "topo"], "topocentric", false)?,
            body_ids: d.opt_i32_list_opt(4, &["body_ids", "bodies"], "body_ids")?,
            band_deg: d.opt_num(5, &["band_deg", "band"], "number", "band_deg")?,
            bodies_only: d.bool_or(6, &["bodies_only"], "bodies_only", false)?,
        }),

        "gethumandesignchart" | "humandesign" => Ok(Command::GetHumanDesignChart {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetHumanDesignChart requires (jd_ut)")?,
        }),

        "attachcasemedia" | "attachmedia" => Ok(Command::AttachCaseMedia {
            case_id: d.req_str(0, &["case_id", "id"], "AttachCaseMedia requires (case_id, source_path[, caption, display_name])")?,
            source_path: d.req_str(1, &["source_path", "path"], "AttachCaseMedia requires (case_id, source_path)")?,
            caption: d.opt_str(2, &["caption"]).unwrap_or_default(),
            display_name: d.opt_str(3, &["display_name", "name"]),
        }),

        "encodechartshareqr" | "sharechartqr" => Ok(Command::EncodeChartShareQr {
            case_id: d.opt_str(0, &["case_id"]),
            chart_id: d.opt_str(1, &["chart_id"]),
            chart: None,
        }),

        "encodecaseshareqr" | "sharecaseqr" => Ok(Command::EncodeCaseShareQr {
            case_id: d.req_str(0, &["case_id", "id"], "EncodeCaseShareQr requires (case_id[, include_notes, include_zr])")?,
            include_notes: d.bool_or(1, &["include_notes"], "include_notes", true)?,
            include_zr: d.bool_or(2, &["include_zr"], "include_zr", true)?,
        }),

        "link" => Ok(Command::Link {
            action: d.opt_str(0, &["action"]).unwrap_or_else(|| "status".into()),
            args: serde_json::Value::Null,
        }),
        "encodechartcode" | "chartcode" => Ok(Command::EncodeChartCode {
            case_id: d.opt_str(0, &["case_id", "case"]),
            chart_id: d.opt_str(1, &["chart_id"]),
            data: None,
            dark: d.opt_bool(2, &["dark"], "dark")?.unwrap_or(false),
            caption: d.opt_str(3, &["caption"]),
        }),
        "decodechartcode" | "scanchartcode" => dsl_req_str!(DecodeChartCode {
            image_path: &["image_path", "path"],
            "DecodeChartCode requires (image_path)"
        }),

        "encodetextqr" | "textqr" => dsl_req_str!(EncodeTextQr {
            text: &["text", "url"],
            "EncodeTextQr requires (text)"
        }),

        "decodeqrimage" | "decodeqr" => dsl_req_str!(DecodeQrImage {
            image_path: &["image_path", "path"],
            "DecodeQrImage requires (image_path)"
        }),

        "inspectsharepayload" | "inspectshare" => {
            let raw = d.raw(0, &["payloads", "uri", "payload"]).ok_or("InspectSharePayload requires (payloads)")?;
            Ok(Command::InspectSharePayload {
                payloads: parse_string_list(raw),
            })
        }

        "importsharepayload" | "importshare" => {
            let raw = d.raw(0, &["payloads", "uri", "payload"]).ok_or("ImportSharePayload requires (payloads[, target_case_id])")?;
            Ok(Command::ImportSharePayload {
                payloads: parse_string_list(raw),
                target_case_id: d.opt_str(1, &["target_case_id", "case_id"]),
            })
        }

        "getqrthemes" | "qrthemes" => Ok(Command::GetQrThemes),

        "rendershareqrpng" | "exportqrpng" => Ok(Command::RenderShareQrPng {
            case_id: d.opt_str(0, &["case_id", "id"]),
            chart_id: None,
            chart: None,
            include_notes: true,
            include_zr: true,
            frame_index: d.num_or(3, &["frame_index", "frame"], "positive integer", "frame_index", 0)?,
            theme_id: d.opt_str(2, &["theme_id", "theme"]),
            output_path: d.req_str(1, &["output_path", "path"], "RenderShareQrPng requires (case_id, output_path[, theme_id, frame_index])")?,
        }),

        "exportsharebundlefile" | "exportbundle" => Ok(Command::ExportShareBundleFile {
            case_id: d.opt_str(0, &["case_id", "id"]),
            chart_id: None,
            chart: None,
            include_notes: d.bool_or(2, &["include_notes"], "include_notes", true)?,
            include_zr: d.bool_or(3, &["include_zr"], "include_zr", true)?,
            include_photos: d.bool_or(4, &["include_photos", "photos"], "include_photos", true)?,
            output_path: d.req_str(1, &["output_path", "path"], "ExportShareBundleFile requires (case_id, output_path[, include_notes, include_zr])")?,
        }),

        "inspectsharebundlefile" | "inspectbundle" => dsl_req_str!(InspectShareBundleFile {
            file_path: &["file_path", "path"],
            "InspectShareBundleFile requires (file_path)"
        }),

        "importsharebundlefile" | "importbundle" => Ok(Command::ImportShareBundleFile {
            file_path: d.req_str(0, &["file_path", "path"], "ImportShareBundleFile requires (file_path[, target_case_id])")?,
            target_case_id: d.opt_str(1, &["target_case_id", "case_id"]),
        }),

        "getephemerisstatus" | "ephemerisstatus" => Ok(Command::GetEphemerisStatus),
        "getasteroidcatalogstatus" => Ok(Command::GetAsteroidCatalogStatus),
        "installasteroidcatalog" => Ok(Command::InstallAsteroidCatalog),
        "removeasteroidcatalog" => Ok(Command::RemoveAsteroidCatalog),

        "mountephemerisblob" | "mountephe" => dsl_req_str!(MountEphemerisBlob {
            file_path: &["file_path", "path"],
            "MountEphemerisBlob requires (file_path)"
        }),

        "getcaststagestate" | "caststate" => Ok(Command::GetCastStageState),

        "getsupportlinks" | "supportlinks" => Ok(Command::GetSupportLinks),

        "applycastremoteaction" | "castaction" => Ok(Command::ApplyCastRemoteAction {
            action: d.req_str(0, &["action"], "ApplyCastRemoteAction requires (action[, ...])")?,
            delta_days: d.opt_num(1, &["delta_days"], "number", "delta_days")?,
            delta_x: d.opt_num(2, &["delta_x"], "number", "delta_x")?,
            delta_y: d.opt_num(3, &["delta_y"], "number", "delta_y")?,
            zoom_factor: d.opt_num(4, &["zoom_factor"], "number", "zoom_factor")?,
            view_mode: d.opt_str(5, &["view_mode", "mode"]),
            planet_index: d.opt_num(6, &["planet_index"], "positive integer", "planet_index")?,
        }),

        "getsiderealcatalog" | "siderealcatalog" => Ok(Command::GetSiderealCatalog {
            ayanamsha: d.opt_str(0, &["ayanamsha", "key"]),
        }),

        "inspectsiderealayanamsha" | "inspectayanamsha" => Ok(Command::InspectSiderealAyanamsha {
            key: d.req_str(0, &["key", "ayanamsha"], "InspectSiderealAyanamsha requires (key[, jd_ut])")?,
            jd_ut: d.opt_num(1, &["jd_ut", "jd"], "number", "jd_ut")?,
            config: None,
        }),

        "comparesiderealconfigs" | "comparesidereal" => {
            let jd_ut = d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "CompareSiderealConfigs requires (jd_ut[, specs_csv])")?;
            let raw_specs = d.str_or(1, &["specs", "configs"], "lahiri,fagan,true_citra,invariable");
            let specs: Vec<String> = raw_specs
                .split([',', ';'])
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .collect();
            Ok(Command::CompareSiderealConfigs {
                jd_ut,
                configs: Vec::new(),
                specs,
                body_ids: Vec::new(),
                sweep_start_year: d.opt_num(2, &["sweep_start_year", "start_year"], "number", "sweep_start_year")?,
                sweep_end_year: d.opt_num(3, &["sweep_end_year", "end_year"], "number", "sweep_end_year")?,
                sweep_steps: None,
            })
        }

        "getsiderealdiagnostics" | "siderealdiagnostics" => {
            let jd_ut = d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetSiderealDiagnostics requires (jd_ut[, spec])")?;
            let spec = d.str_or(1, &["spec", "key"], "lahiri");
            let config = laminar_one::sidereal::SiderealConfig::from_short_spec(&spec)
                .map_err(|e| e.to_string())?;
            Ok(Command::GetSiderealDiagnostics { jd_ut, config })
        }

        "runsiderealbenchmark" | "siderealbenchmark" => Ok(Command::RunSiderealBenchmark),

        "listsiderealpresets" | "siderealpresets" => Ok(Command::ListSiderealPresets),

        "probemediacapabilities" | "mediaprobe" => Ok(Command::ProbeMediaCapabilities),

        "runmediadeterminismsuite" | "mediadeterminism" => Ok(Command::RunMediaDeterminismSuite {
            surface: d
                .opt_str(0, &["surface"])
                .map(|s| crate::media_production::RenderSurfaceMode::parse_loose(&s))
                .transpose()?,
        }),

        "listknowledgearticles" | "listknowledge" | "kb" => Ok(Command::ListKnowledgeArticles {
            category: d.opt_str(0, &["category"]),
            search: d.opt_str(1, &["search"]),
            lenses: d.opt_csv_opt(2, &["lenses", "lens"]),
            tag: d.opt_str(3, &["tag"]),
            lang: d.opt_str(4, &["lang", "language"]),
        }),

        "getknowledgearticle" | "knowledge" => Ok(Command::GetKnowledgeArticle {
            slug: d.req_str(0, &["slug"], "GetKnowledgeArticle requires slug")?,
            lang: d.opt_str(1, &["lang", "language"]),
        }),

        "getyearoflife" | "yearoflife" | "age" => Ok(Command::GetYearOfLife {
            age: d.req_num(0, &["age", "year"], "unsigned integer", "age", "GetYearOfLife requires numeric age (0..=120)")?,
        }),

        "getsabiansymbol" | "sabian" => {
            let named = |names: &[&str]| -> Option<&str> {
                for a in &args {
                    if let Some((k, v)) = a.split_once('=') {
                        let kl = k.trim().to_ascii_lowercase();
                        if names.iter().any(|n| n.eq_ignore_ascii_case(&kl)) {
                            return Some(v.trim());
                        }
                    }
                }
                None
            };
            if let Some(v) = named(&["reference", "ref", "slug"]) {
                return Ok(Command::GetSabianSymbol {
                    lon_deg: None,
                    sign: None,
                    degree: None,
                    index: None,
                    reference: Some(unquote(v)),
                });
            }
            if let Some(v) = named(&["index", "idx"]) {
                let parsed = parse_u32(v, "index")? as u16;
                return Ok(Command::GetSabianSymbol {
                    lon_deg: None,
                    sign: None,
                    degree: None,
                    index: Some(parsed),
                    reference: None,
                });
            }
            if let (Some(s), Some(d)) = (named(&["sign"]), named(&["degree", "deg"])) {
                return Ok(Command::GetSabianSymbol {
                    lon_deg: None,
                    sign: Some(unquote(s)),
                    degree: Some(parse_u8(d, "degree")?),
                    index: None,
                    reference: None,
                });
            }
            if let Some(v) = named(&["lon_deg", "lon"]) {
                return Ok(Command::GetSabianSymbol {
                    lon_deg: Some(parse_f64(v, "lon_deg")?),
                    sign: None,
                    degree: None,
                    index: None,
                    reference: None,
                });
            }
            if args.len() >= 2 {
                let s = unquote(&args[0]);
                let deg = parse_u8(&args[1], "degree")?;
                return Ok(Command::GetSabianSymbol {
                    lon_deg: None,
                    sign: Some(s),
                    degree: Some(deg),
                    index: None,
                    reference: None,
                });
            }
            let raw0 = args
                .first()
                .map(|s| s.trim())
                .ok_or("GetSabianSymbol requires (lon_deg | reference | sign, degree)")?;
            let quoted = (raw0.starts_with('"') && raw0.ends_with('"'))
                || (raw0.starts_with('\'') && raw0.ends_with('\''));
            if !quoted {
                if let Ok(lon) = raw0.parse::<f64>() {
                    return Ok(Command::GetSabianSymbol {
                        lon_deg: Some(lon),
                        sign: None,
                        degree: None,
                        index: None,
                        reference: None,
                    });
                }
            }
            Ok(Command::GetSabianSymbol {
                lon_deg: None,
                sign: None,
                degree: None,
                index: None,
                reference: Some(unquote(raw0)),
            })
        }

        "listsabiansymbols" | "listsabian" | "sabians" => Ok(Command::ListSabianSymbols {
            sign: d.opt_non_null(0, &["sign"]),
            query: d.opt_non_null(1, &["query", "search"]),
        }),

        "getchartsabiansymbols" | "chartsabian" | "chartsabiansymbols" => Ok(Command::GetChartSabianSymbols {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetChartSabianSymbols requires (jd_ut, lat, lon[, hsys, sidereal_ayanamsa, body_ids])")?,
            lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
            lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
            hsys: d.non_empty_or(3, &["hsys"], &default_placidus()),
            sidereal_ayanamsa: d.opt_non_null(4, &["sidereal_ayanamsa", "ayanamsa"]),
            body_ids: d.opt_i32_list_opt(5, &["body_ids", "bodies"], "body_ids")?,
        }),

        "upsertuserknowledgearticle" | "addknowledge" | "kbadd" => Ok(Command::UpsertUserKnowledgeArticle {
            article: crate::knowledge::UserKnowledgeArticleInput {
                title: d.req_str(0, &["title"], "UpsertUserKnowledgeArticle requires title")?,
                body: d.req_str(1, &["body"], "UpsertUserKnowledgeArticle requires body")?,
                traditions: d.opt_csv_opt(2, &["traditions", "tradition"]).unwrap_or_default(),
                tags: d.opt_csv_opt(3, &["tags", "tag"]).unwrap_or_default(),
                category: d.str_or(4, &["category"], "user_notes"),
                ..Default::default()
            },
        }),

        "deleteuserknowledgearticle" | "deleteknowledge" | "kbdelete" => {
            dsl_req_str!(DeleteUserKnowledgeArticle {
                slug: &["slug"],
                "DeleteUserKnowledgeArticle requires slug"
            })
        }

        "addknowledgefactoid" | "kbfactoidadd" => Ok(Command::AddKnowledgeFactoid {
            slug: d.req_str(0, &["slug"], "AddKnowledgeFactoid requires slug")?,
            factoid: crate::knowledge::KnowledgeFactoidInput {
                id: None,
                tradition: d.str_or(1, &["tradition"], "personal"),
                term: d.opt_str(2, &["term"]).unwrap_or_default(),
                text: d.req_str(3, &["text"], "AddKnowledgeFactoid requires text")?,
                tags: Vec::new(),
            },
        }),

        "deleteknowledgefactoid" | "kbfactoiddelete" => Ok(Command::DeleteKnowledgeFactoid {
            slug: d.req_str(0, &["slug"], "DeleteKnowledgeFactoid requires slug")?,
            factoid_id: d.req_str(1, &["factoid_id", "id"], "DeleteKnowledgeFactoid requires factoid_id")?,
        }),

        "listtraditionlenses" | "traditionlenses" | "lenses" => Ok(Command::ListTraditionLenses),

        "setknowledgelenses" | "kblenses" => Ok(Command::SetKnowledgeLenses {
            show_all_lenses: d.bool_or(0, &["show_all_lenses", "all"], "show_all_lenses", true)?,
            enabled_lenses: d.opt_csv_opt(1, &["enabled_lenses", "lenses"]).unwrap_or_default(),
        }),

        "setexperimentunlocked" | "unlockexperiment" => Ok(Command::SetExperimentUnlocked {
            id: d.req_str(0, &["id", "experiment"], "id")?,
            unlocked: d.bool_or(1, &["unlocked", "on"], "unlocked", true)?,
        }),

        "settimelinelenses" | "timelinelenses" => Ok(Command::SetTimelineLenses {
            enabled_lenses: d.opt_csv_opt(0, &["enabled_lenses", "lenses"]).unwrap_or_default(),
        }),

        "setchartappearance" | "chartappearance" => {
            let mut appearance = crate::ui_theme::get_ui_preferences().chart_appearance;
            if let Some(norm) = d.opt_str(0, &["preset", "wallpaper_preset_id"]).map(|s| s.to_ascii_lowercase()) {
                appearance.wallpaper_kind = if norm == "none" { "none" } else { "preset" }.to_string();
                appearance.wallpaper_preset_id = norm;
            }
            if let Some(f) = d.opt_bool(1, &["frosted", "wheel_frosted_glass"], "frosted")? {
                appearance.wheel_frosted_glass = f;
            }
            if let Some(b) = d.opt_num(2, &["blur", "wheel_blur_sigma"], "number", "blur")? {
                appearance.wheel_blur_sigma = b;
            }
            if let Some(o) = d.opt_num(3, &["opacity", "wheel_glass_opacity"], "number", "opacity")? {
                appearance.wheel_glass_opacity = o;
            }
            if let Some(dim) = d.opt_num(4, &["dim", "wallpaper_dim"], "number", "dim")? {
                appearance.wallpaper_dim = dim;
            }
            Ok(Command::SetChartAppearance { appearance })
        }

        "importchartwallpaper" | "chartwallpaper" => Ok(Command::ImportChartWallpaper {
            source_path: d.req_str(0, &["source_path", "path"], "ImportChartWallpaper requires source_path")?,
            label: d.opt_str(1, &["label"]),
        }),

        "removechartwallpaper" => Ok(Command::RemoveChartWallpaper {
            id: d.req_str(0, &["id", "wallpaper_id"], "RemoveChartWallpaper requires id")?,
        }),

        "setglyphpreferences" | "glyphpreferences" | "glyphsettings" | "glyphs" => {
            match d.json_first::<crate::ui_theme::GlyphPreferences>("GlyphPreferences") {
                Some(res) => Ok(Command::SetGlyphPreferences { glyphs: res? }),
                None => Err("SetGlyphPreferences requires a JSON object as the first argument".to_string()),
            }
        }

        "importglyphimage" | "glyphimage" | "glyphimport" => Ok(Command::ImportGlyphImage {
            source_path: d.req_str(0, &["source_path", "path"], "ImportGlyphImage requires source_path")?,
            body: d.req_str(1, &["body", "planet"], "ImportGlyphImage requires body")?,
            label: d.opt_str(2, &["label"]),
        }),

        "getplanetaryphenomena" | "planetaryphenomena" | "phenomena" => Ok(Command::GetPlanetaryPhenomena {
            jd_ut: d.opt_date(0, &["jd_ut", "jd"])?.unwrap_or_else(crate::ops::utc_now_jd),
            body_id: d.opt_num(1, &["body_id", "body"], "integer", "body_id")?,
            body_ids: Vec::new(),
            lat: d.opt_num(2, &["lat"], "number", "lat")?,
            lon: d.opt_num(3, &["lon"], "number", "lon")?,
        }),

        "listlibrarybooks" | "librarybooks" => Ok(Command::ListLibraryBooks),

        "readlibrarybook" | "readbook" => Ok(Command::ReadLibraryBook {
            book_id: d.req_str(0, &["book_id", "id"], "ReadLibraryBook requires book_id")?,
            offset_chars: d.num_or(1, &["offset_chars", "offset"], "positive integer", "offset_chars", 0)?,
            max_chars: d.num_or(2, &["max_chars", "limit"], "positive integer", "max_chars", 8000)?,
            search: d.opt_str(3, &["search", "q"]),
        }),

        "exportlibrarybook" | "exportbook" => Ok(Command::ExportLibraryBook {
            book_id: d.req_str(0, &["book_id", "id"], "ExportLibraryBook requires book_id")?,
            format: d.str_or(1, &["format", "fmt"], "epub"),
            out_path: d.opt_str(2, &["out_path", "out"]),
        }),

        "evaluatepatternalerts" | "patternalerts" => Ok(Command::EvaluatePatternAlerts {
            lookahead_days: d.raw(0, &["lookahead_days", "lookahead"]).and_then(|s| s.parse::<f64>().ok()).unwrap_or(365.0),
            case_id: d.opt_str(1, &["case_id", "case"]),
            include_natal_returns: true,
            reference_jd_ut: None,
        }),

        "listpatternwatches" | "patternwatches" => Ok(Command::ListPatternWatches),

        "buildpresetpatternquery" | "presetpattern" => Ok(Command::BuildPresetPatternQuery {
            preset_key: d.req_str(0, &["preset_key", "preset"], "BuildPresetPatternQuery requires preset_key")?,
            case_id: d.opt_str(1, &["case_id", "case"]),
            chart_id: None,
            reference_jd_ut: None,
            sidereal_ayanamsa: None,
            sidereal_config: None,
        }),

        "getuipreferences" | "uiprefs" => Ok(Command::GetUiPreferences),

        "getdefaultchartsettings" | "defaultchartsettings" | "chartdefaults" => {
            Ok(Command::GetDefaultChartSettings)
        }

        "applychartsettingspreset" | "chartdefaultpreset" => {
            dsl_req_str!(ApplyChartSettingsPreset {
                preset_id: &["preset_id", "preset", "id"],
                "ApplyChartSettingsPreset requires preset_id"
            })
        }

        "resetdefaultchartsettings" | "resetdefaults" => Ok(Command::ResetDefaultChartSettings),

        "getinvestigatorprofile" | "investigatorprofile" | "profile" => {
            Ok(Command::GetInvestigatorProfile)
        }

        "dismissinvestigatorprompt" | "dismissprompt" => Ok(Command::DismissInvestigatorPrompt),

        "setactivelanguage" | "setlanguage" | "language" => Ok(Command::SetActiveLanguage {
            language: d.req_str(0, &["language", "lang"], "SetActiveLanguage requires language code")?,
        }),

        "togglesecondarylanguage" | "togglelanguage" => Ok(Command::ToggleSecondaryLanguage),

        "listimportformats" | "importformats" => Ok(Command::ListImportFormats),

        "previewchartimport" | "importpreview" => Ok(Command::PreviewChartImport {
            file_path: d.opt_str(0, &["file_path", "file", "path"]),
            raw_text: d.opt_str(1, &["raw_text", "text"]),
            raw_bytes_base64: None,
            file_name: None,
            format_hint: d.opt_str(2, &["format_hint", "format"]),
        }),

        "commitchartimport" | "importmass" | "massimport" => Ok(Command::CommitChartImport {
            file_path: d.opt_str(0, &["file_path", "file", "path"]),
            raw_text: None,
            raw_bytes_base64: None,
            file_name: None,
            format_hint: None,
            mode: d.str_or(1, &["mode"], &default_smart_import_mode()),
            target_case_id: d.opt_str(2, &["target_case_id", "case_id", "case"]),
            inbox_title: None,
            force_save: false,
        }),

        "getkeymap" | "keymap" => Ok(Command::GetKeymap),
        // BindKey("chart.wind_forward", "l, shift+arrowright"); no keys unbinds.
        "bindkey" | "setkeybinding" => {
            let action = d.req_str(0, &["action", "id"], "BindKey requires an action id")?;
            let keys = d.opt_str(1, &["keys", "bindings"]).unwrap_or_default();
            let mut bindings = crate::keymap::Bindings::new();
            bindings.insert(
                action,
                keys.split(',').map(str::trim).filter(|k| !k.is_empty()).map(str::to_string).collect(),
            );
            Ok(Command::SetKeymap { bindings, merge: true })
        }
        "readcompatibility" | "compatibility" | "compat" => Ok(Command::ReadCompatibility {
            // Compatibility("Ana") is me with Ana; Compatibility("Ana", "Ben") is the pair.
            person_a: d.opt_str(1, &["person_b", "with"]).and(d.opt_str(0, &["person_a"])),
            person_b: d
                .opt_str(1, &["person_b", "with"])
                .or_else(|| d.opt_str(0, &["person"]))
                .ok_or("Compatibility requires a person")?,
        }),
        "synastrysuite" | "synastry" => Ok(Command::GetSynastrySuite {
            // Synastry("Ana") is me with Ana; Synastry("Ana", "Ben") is the pair.
            // davison=true adds the Davison chart; composite=false skips it.
            person_a: d.opt_str(1, &["person_b", "with"]).and(d.opt_str(0, &["person_a"])),
            person_b: Some(
                d.opt_str(1, &["person_b", "with"])
                    .or_else(|| d.opt_str(0, &["person"]))
                    .ok_or("Synastry requires a person")?,
            ),
            chart_a: None,
            chart_b: None,
            composite: match d.opt_bool(2, &["composite"], "composite")? {
                Some(v) => v,
                None => d
                    .named_str(&["composite"])
                    .map(|v| v.eq_ignore_ascii_case("true") || v == "1")
                    .unwrap_or(true),
            },
            davison: match d.opt_bool(3, &["davison"], "davison")? {
                Some(v) => v,
                None => d
                    .named_str(&["davison"])
                    .map(|v| v.eq_ignore_ascii_case("true") || v == "1")
                    .unwrap_or(false),
            },
        }),
        "addpersonfromtext" | "addperson" => Ok(Command::AddPersonFromText {
            text: d.req_str(0, &["text", "details"], "AddPerson requires birth details")?,
            name: d.opt_str(1, &["name"]),
            is_self: d.opt_bool(2, &["is_self", "me"], "is_self")?.unwrap_or(false),
            category: d.str_or(3, &["category"], "person"),
        }),
        "savemoment" | "moment" | "savenow" => Ok(Command::SaveMoment {
            name: d.opt_str(0, &["name"]),
            jd_ut: d.raw(1, &["jd_ut", "jd"]).and_then(|v| v.parse::<f64>().ok()),
            place: None,
        }),
        "savemomentfromtext" | "saveeventfromtext" | "momentfromtext" => Ok(Command::SaveMomentFromText {
            text: d.req_str(0, &["text", "when", "details"], "SaveMomentFromText requires a date, time and place")?,
            name: d.opt_str(1, &["name", "title"]),
        }),
        "extractchartsfromtext" | "importextracttext" => Ok(Command::ExtractChartsFromText {
            text: d.req_str(0, &["text", "raw_text"], "ExtractChartsFromText requires text")?,
            source_hint: d.opt_str(1, &["source_hint", "source"]),
        }),

        "movecasechart" | "casemovechart" => Ok(Command::MoveCaseChart {
            from_case_id: d.req_str(0, &["from_case_id", "from"], "MoveCaseChart requires from_case_id")?,
            chart_id: d.req_str(1, &["chart_id", "chart"], "MoveCaseChart requires chart_id")?,
            to_case_id: d.req_str(2, &["to_case_id", "to"], "MoveCaseChart requires to_case_id")?,
            copy: d.bool_or(3, &["copy"], "copy", false)?,
        }),

        "linkcharttocase" | "caselinkchart" => Ok(Command::LinkChartToCase {
            case_id: d.req_str(0, &["case_id", "case"], "LinkChartToCase requires case_id")?,
            source_case_id: d.req_str(1, &["source_case_id", "from"], "LinkChartToCase requires source_case_id")?,
            chart_id: d.req_str(2, &["chart_id", "chart"], "LinkChartToCase requires chart_id")?,
        }),

        "unlinkchartfromcase" | "caseunlinkchart" => Ok(Command::UnlinkChartFromCase {
            case_id: d.req_str(0, &["case_id", "case"], "UnlinkChartFromCase requires case_id")?,
            chart_id: d.req_str(1, &["chart_id", "chart"], "UnlinkChartFromCase requires chart_id")?,
        }),

        "listvaultcharts" => Ok(Command::ListVaultCharts),

        "attachcharttonewcase" | "caseattachnew" => {
            let new_case_title = d.req_str(0, &["new_case_title", "title"], "AttachChartToNewCase requires new_case_title")?;
            Ok(Command::AttachChartToNewCase {
                from_case_id: d.opt_str(1, &["from_case_id", "from"]),
                chart_id: d.opt_str(2, &["chart_id", "chart"]),
                chart: crate::cases::CaseChartInput {
                    label: new_case_title.clone(),
                    ..Default::default()
                },
                new_case_title,
                category: default_person_cat(),
                tags: Vec::new(),
                summary: String::new(),
                remove_from_source: true,
            })
        }

        "attachcasemediabytes" | "caseattachmediabytes" => Ok(Command::AttachCaseMediaBytes {
            case_id: d.req_str(0, &["case_id", "case"], "AttachCaseMediaBytes requires case_id")?,
            filename: d.req_str(1, &["filename", "name"], "AttachCaseMediaBytes requires filename")?,
            data_base64: d.req_str(2, &["data_base64", "data", "base64"], "AttachCaseMediaBytes requires data_base64")?,
            caption: d.opt_str(3, &["caption"]).unwrap_or_default(),
        }),

        "launchparabolagui" | "reconlaunch" => Ok(Command::LaunchParabolaGui {
            case_id: d.opt_str(0, &["case_id", "case"]),
            chart_id: d.opt_str(1, &["chart_id", "chart"]),
            deep_link_uri: d.opt_str(2, &["deep_link_uri", "uri"]),
        }),

        "setdeveloperoptions" | "developeroptions" | "devoptions" => Ok(Command::SetDeveloperOptions {
            enabled: d.bool_or(0, &["enabled", "dev"], "enabled", true)?,
        }),

        "getworkspacepreferences" | "workspacestatus" | "workspace" => {
            Ok(Command::GetWorkspacePreferences)
        }

        "togglemultitab" | "multitab" => {
            let enabled = match arg_val(&args, 0, &["enabled", "multi_tab"]) {
                Some(v) => match unquote(v).to_ascii_lowercase().as_str() {
                    "on" => true,
                    "off" => false,
                    _ => parse_bool(v, "enabled")?,
                },
                None => true,
            };
            Ok(Command::ToggleMultiTab { enabled })
        }

        "togglemultiwindow" | "multiwindow" => {
            let enabled = match arg_val(&args, 0, &["enabled", "multi_window"]) {
                Some(v) => match unquote(v).to_ascii_lowercase().as_str() {
                    "on" => true,
                    "off" => false,
                    _ => parse_bool(v, "enabled")?,
                },
                None => true,
            };
            Ok(Command::ToggleMultiWindow { enabled })
        }

        "openworkspacewindow" | "newwindow" => {
            let route_named = d.named_str(&["route"]);
            let deep_link_named = d.named_str(&["deep_link", "uri"]);
            let positional = d.opt_str(0, &["route", "uri"]);
            let (route, deep_link) = match (route_named, deep_link_named, positional) {
                (Some(r), dl, _) => (Some(r), dl),
                (None, Some(dl), _) => (None, Some(dl)),
                (None, None, Some(pos)) if pos.starts_with("parabola://") => (None, Some(pos)),
                (None, None, Some(pos)) => (Some(pos), None),
                (None, None, None) => (None, None),
            };
            Ok(Command::OpenWorkspaceWindow {
                route,
                case_id: d.named_str(&["case_id", "case"]),
                chart_id: d.named_str(&["chart_id", "chart"]),
                deep_link,
                title: d.named_str(&["title"]),
                args_json: d.named_str(&["args_json", "args"]),
            })
        }

        "getuserlocation" | "userlocation" => Ok(Command::GetUserLocation),

        "detectuserlocation" | "detectlocation" => Ok(Command::DetectUserLocation {
            lat: d.raw(0, &["lat"]).and_then(|v| v.parse::<f64>().ok()),
            lon: d.raw(1, &["lon"]).and_then(|v| v.parse::<f64>().ok()),
            timezone_hint: d.opt_str(2, &["timezone_hint", "tz", "timezone"]),
            source: d.opt_str(3, &["source"]),
            persist: d.bool_or(4, &["persist"], "persist", true)?,
        }),

        "setactivetheme" | "themeset" => dsl_req_str!(SetActiveTheme {
            theme_id: &["theme_id", "id"],
            "SetActiveTheme requires theme_id"
        }),

        "deletecustomtheme" | "themedelete" => dsl_req_str!(DeleteCustomTheme {
            theme_id: &["theme_id", "id"],
            "DeleteCustomTheme requires theme_id"
        }),

        "auditthemecontrast" | "themeaudit" => {
            let theme_id = d.str_or(0, &["theme_id", "id"], crate::ui_theme::DEFAULT_THEME_ID);
            let theme = crate::ui_theme::find_theme_by_id(&theme_id)
                .ok_or_else(|| format!("Theme '{theme_id}' not found"))?;
            Ok(Command::AuditThemeContrast { theme })
        }

        "narratechart" | "a11ynarrate" => {
            let (lat, lon, hsys) = (
                d.num_or(1, &["lat"], "number", "lat", 51.4779)?,
                d.num_or(2, &["lon"], "number", "lon", -0.0015)?,
                d.str_or(3, &["hsys"], "W"),
            );
            Ok(Command::NarrateChart {
                jd_ut: d.opt_num(0, &["jd_ut", "jd"], "number", "jd_ut")?.unwrap_or_else(crate::patterns::current_utc_jd),
                lat,
                lon,
                hsys,
                chart_title: d.opt_str(4, &["chart_title", "title"]),
                verbosity: None,
                clock_face: None,
                sidereal_ayanamsa: None,
                sidereal_config: None,
            })
        }

        "narratecasechart" | "a11ynarratecase" => Ok(Command::NarrateCaseChart {
            case_id: d.req_str(0, &["case_id", "case"], "NarrateCaseChart requires case_id")?,
            chart_id: d.opt_str(1, &["chart_id", "chart"]),
            verbosity: None,
        }),

        "getplanetariumbodyfacts" | "planetariumfacts" => {
            dsl_req_str!(GetPlanetariumBodyFacts {
                name: &["name", "body"],
                "GetPlanetariumBodyFacts requires body or star name"
            })
        }

        "getbackupstatus" | "backupstatus" => Ok(Command::GetBackupStatus),

        "updatebackupsettings" => {
            let raw = d.req_str(0, &["settings", "json"], "UpdateBackupSettings requires settings JSON")?;
            let settings: crate::backup::BackupSettings = serde_json::from_str(&raw)
                .map_err(|e| format!("Invalid BackupSettings JSON: {e}"))?;
            Ok(Command::UpdateBackupSettings { settings })
        }

        "createvaultbackup" | "backupcreate" => Ok(Command::CreateVaultBackup {
            output_path: d.opt_str(0, &["output_path", "output", "path"]),
            label: d.opt_str(1, &["label"]),
            include_media: d.opt_bool(2, &["include_media", "media"], "include_media")?,
            provider_tag: d.opt_str(3, &["provider_tag", "provider"]),
            encrypt: d.opt_bool(4, &["encrypt"], "encrypt")?,
            passphrase: d.opt_str(5, &["passphrase"]),
            use_vault_key: d.opt_bool(6, &["use_vault_key"], "use_vault_key")?,
            platform_key_b64: d.opt_str(7, &["platform_key_b64"]),
            key_hint: d.opt_str(8, &["key_hint"]),
            case_ids: d.opt_id_list(9, &["case_ids", "cases"]),
            chart_ids: d.opt_id_list(10, &["chart_ids", "charts"]),
            note_ids: d.opt_id_list(11, &["note_ids", "notes"]),
            zr_ids: d.opt_id_list(12, &["zr_ids", "zr"]),
            include_preferences: d.opt_bool(13, &["include_preferences", "prefs"], "include_preferences")?,
        }),

        "inspectvaultbackup" | "backupinspect" => Ok(Command::InspectVaultBackup {
            path: d.req_str(0, &["path", "file"], "InspectVaultBackup requires path")?,
            passphrase: d.opt_str(1, &["passphrase"]),
            platform_key_b64: d.opt_str(2, &["platform_key_b64"]),
        }),

        "restorevaultbackup" | "backuprestore" => Ok(Command::RestoreVaultBackup {
            path: d.req_str(0, &["path", "file"], "RestoreVaultBackup requires path")?,
            mode: d.opt_str(1, &["mode"]),
            passphrase: d.opt_str(2, &["passphrase"]),
            platform_key_b64: d.opt_str(3, &["platform_key_b64"]),
        }),

        "listlocalbackups" | "backuplist" => Ok(Command::ListLocalBackups {
            dir: d.opt_str(0, &["dir", "folder"]),
        }),

        "deletelocalbackup" | "backupdelete" => dsl_req_str!(DeleteLocalBackup {
            path: &["path", "file"],
            "DeleteLocalBackup requires path"
        }),

        "synccloudfolderbackup" | "backupsync" => Ok(Command::SyncCloudFolderBackup {
            folder_path: d.opt_str(0, &["folder_path", "folder"]),
            provider_tag: d.opt_str(1, &["provider_tag", "provider"]),
            include_media: d.opt_bool(2, &["include_media", "media"], "include_media")?,
        }),

        "listtrash" | "trashlist" => Ok(Command::ListTrash),

        "restoretrashitem" | "restoretrash" => dsl_req_str!(RestoreTrashItem {
            trash_id: &["trash_id", "id"],
            "RestoreTrashItem requires trash_id"
        }),

        "purgetrashitem" | "purgetrash" => dsl_req_str!(PurgeTrashItem {
            trash_id: &["trash_id", "id"],
            "PurgeTrashItem requires trash_id"
        }),

        "emptytrash" | "trashempty" => Ok(Command::EmptyTrash),

        "buildtimelinemanifest" | "timelinebuild" => {
            if let Some(res) = d.json_first::<crate::timeline::TimelineSpec>("TimelineSpec") {
                return Ok(Command::BuildTimelineManifest { spec: res? });
            }
            let jd_start_ut = d.req_date(0, &["start", "jd_start_ut", "jd_start"], "BuildTimelineManifest requires start date or JD")?;
            let jd_end_ut = d.req_date(1, &["end", "jd_end_ut", "jd_end"], "BuildTimelineManifest requires end date or JD")?;
            let (has_location, lat, lon, hsys) = d.geo_hsys(2, None, "W")?;
            Ok(Command::BuildTimelineManifest {
                spec: crate::timeline::TimelineSpec {
                    title: d.opt_str(6, &["title"]),
                    jd_start_ut,
                    jd_end_ut,
                    has_location,
                    lat,
                    lon,
                    hsys,
                    ..Default::default()
                },
            })
        }

        "evaluatetimelineframe" | "timelineframe" => {
            if let Some(res) = d.json_first::<crate::timeline::TimelineSpec>("TimelineSpec") {
                return Ok(Command::EvaluateTimelineFrame {
                    spec: res?,
                    jd_ut: d.req_date(1, &["jd_ut", "jd"], "EvaluateTimelineFrame requires jd_ut")?,
                });
            }
            let jd_ut = d.req_date(0, &["jd_ut", "jd"], "EvaluateTimelineFrame requires jd")?;
            let (has_location, lat, lon, _) = d.geo_hsys(1, None, "W")?;
            Ok(Command::EvaluateTimelineFrame {
                spec: crate::timeline::TimelineSpec {
                    jd_start_ut: jd_ut - 0.5,
                    jd_end_ut: jd_ut + 0.5,
                    has_location,
                    lat,
                    lon,
                    ..Default::default()
                },
                jd_ut,
            })
        }

        "generateautotimeline" | "timelineauto" => {
            if let Some(res) = d.json_first::<crate::timeline::AutoTimelineRequest>("AutoTimelineRequest") {
                return Ok(Command::GenerateAutoTimeline { request: res? });
            }
            Ok(Command::GenerateAutoTimeline {
                request: crate::timeline::AutoTimelineRequest {
                    kind: d.str_or(0, &["kind"], "current_year"),
                    year: d.opt_num(1, &["year"], "integer", "year")?,
                    center_jd_ut: d.opt_date(3, &["center_jd_ut", "jd"])?,
                    case_id: d.opt_str(2, &["case_id", "case"]),
                    ..Default::default()
                },
            })
        }

        // `parsedatetime Dec 2 2026 6pm EST` (the whole rest of the line).
        "parsedatetime" | "parsedate" | "readdate" => {
            let raw = args.join(" ");
            if raw.trim().is_empty() {
                return Err("ParseDateTimeInput requires a date/time, e.g. parsedatetime Dec 2 2026 6pm".into());
            }
            Ok(Command::ParseDateTimeInput { raw, context: Default::default() })
        }

        "parsetimelinedate" | "timelinedate" => dsl_req_str!(ParseTimelineDate {
            raw: &["raw", "date"],
            "ParseTimelineDate requires a date/JD string"
        }),

        "windchartbyangle" | "windchart" | "windplanet" => {
            if let Some(res) = d.json_first::<crate::winding::WindChartRequest>("WindChartRequest") {
                return Ok(Command::WindChartByAngle { request: res? });
            }
            let start_jd_ut = d.req_date(0, &["start_jd_ut", "jd"], "WindChartByAngle requires (start_jd_ut, planet_id, delta_lon_deg)")?;
            let planet_id = d.req_num(1, &["planet_id", "planet"], "integer", "planet_id", "Missing planet_id")?;
            let delta_lon_deg = d.req_num(2, &["delta_lon_deg", "delta"], "number", "delta_lon_deg", "Missing delta_lon_deg")?;
            let (has_location, lat, lon, hsys) = d.geo_hsys(3, Some(true), "W")?;
            Ok(Command::WindChartByAngle {
                request: crate::winding::WindChartRequest {
                    start_jd_ut,
                    planet_id,
                    delta_lon_deg,
                    has_location,
                    lat,
                    lon,
                    hsys,
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    body_ids: Vec::new(),
                    cached_rate_deg_per_day: None,
                    prev_jd_ut: None,
                    chart_options: None,
                },
            })
        }

        "buildtransitring" | "addoutertransitring" | "transitring" => {
            if let Some(res) = d.json_first::<crate::winding::TransitRingRequest>("TransitRingRequest") {
                return Ok(Command::BuildTransitRing { request: res? });
            }
            let base_jd_ut = d.req_date(0, &["base_jd_ut", "base_jd", "natal_jd"], "BuildTransitRing requires (base_jd_ut, transit_jd_ut)")?;
            let transit_jd_ut = d.req_date(1, &["transit_jd_ut", "transit_jd", "wound_jd"], "BuildTransitRing requires transit_jd_ut")?;
            let (has_location, lat, lon, hsys) = d.geo_hsys(2, Some(true), "W")?;
            Ok(Command::BuildTransitRing {
                request: crate::winding::TransitRingRequest {
                    base_jd_ut,
                    transit_jd_ut,
                    has_location,
                    lat,
                    lon,
                    hsys,
                    transit_lat: None,
                    transit_lon: None,
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    body_ids: Vec::new(),
                    chart_options: None,
                    ring_label: d.opt_str(6, &["ring_label", "label"]).filter(|s| !s.is_empty()),
                },
            })
        }

        "liststickertemplates" | "stickertemplates" => Ok(Command::ListStickerTemplates),

        "renderastrosticker" | "rendersticker" => {
            if let Some(res) = d.json_first::<crate::stickers::RenderStickerRequest>("RenderStickerRequest") {
                return Ok(Command::RenderAstroSticker { request: res? });
            }
            let (has_location, lat, lon, hsys) = d.geo_hsys(2, Some(true), "W")?;
            Ok(Command::RenderAstroSticker {
                request: crate::stickers::RenderStickerRequest {
                    template: d.str_or(0, &["template"], "natal_wheel"),
                    jd_ut: d.opt_date(1, &["jd_ut", "jd"])?.unwrap_or_else(crate::patterns::current_utc_jd),
                    has_location,
                    lat,
                    lon,
                    hsys,
                    title: d.opt_str(6, &["title"]),
                    transparent_die_cut: d.bool_or(7, &["transparent_die_cut", "die_cut"], "transparent_die_cut", true)?,
                    ..Default::default()
                },
            })
        }

        "stagestickerpack" | "stickerpack" => {
            let (has_location, lat, lon, hsys) = d.geo_hsys(2, Some(true), "W")?;
            Ok(Command::StageStickerPack {
                output_dir: d.req_str(0, &["output_dir", "dir"], "StageStickerPack requires (output_dir, [jd_ut, ...])")?,
                jd_ut: d.opt_date(1, &["jd_ut", "jd"])?.unwrap_or_else(crate::patterns::current_utc_jd),
                has_location,
                lat,
                lon,
                hsys,
                title: d.opt_str(6, &["title"]),
                custom: Vec::new(),
            })
        }

        "rendercaststagepng" | "caststagepng" => {
            if let Some(res) = d.json_first::<serde_json::Value>("RenderCastStagePng") {
                let parsed = res?;
                let state = parsed
                    .get("state")
                    .cloned()
                    .map(serde_json::from_value)
                    .transpose()
                    .map_err(|e| format!("Invalid CastStageState JSON: {e}"))?;
                return Ok(Command::RenderCastStagePng {
                    state,
                    width: parsed.get("width").and_then(|v| v.as_u64()).map(|v| v as u32).unwrap_or(1280),
                    height: parsed.get("height").and_then(|v| v.as_u64()).map(|v| v as u32).unwrap_or(720),
                });
            }
            Ok(Command::RenderCastStagePng {
                state: None,
                width: d.num_or(0, &["width", "w"], "unsigned integer", "width", 1280)?,
                height: d.num_or(1, &["height", "h"], "unsigned integer", "height", 720)?,
            })
        }

        "listarabicpartscatalog" | "arabicpartscatalog" => Ok(Command::ListArabicPartsCatalog {
            query: d.opt_non_null(0, &["query", "q"]),
            category: d.opt_non_null(1, &["category", "cat"]),
            traditional_only: d.bool_or(2, &["traditional_only", "traditional"], "traditional_only", false)?,
        }),

        "getarabicparts" | "arabicparts" => Ok(Command::GetArabicParts {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetArabicParts requires (jd_ut, lat, lon[, hsys, sidereal_ayanamsa, query, category, traditional_only, lot_polarity_mode, include_ids, body_ids])")?,
            lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
            lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
            hsys: d.non_empty_or(3, &["hsys"], "W"),
            sidereal_ayanamsa: d.opt_opt_i32(4, &["sidereal_ayanamsa", "ayanamsa"], "sidereal_ayanamsa")?,
            query: d.opt_non_null(5, &["query", "q"]),
            category: d.opt_non_null(6, &["category", "cat"]),
            traditional_only: d.bool_or(7, &["traditional_only", "traditional"], "traditional_only", false)?,
            lot_polarity_mode: d.opt_non_null(8, &["lot_polarity_mode", "polarity"]),
            include_ids: d.opt_id_list(9, &["include_ids", "ids", "pinned_ids"]),
            body_ids: d.opt_i32_list(10, &["body_ids", "bodies"], "body_ids")?,
            sidereal_config: None,
            options: None,
        }),

        "listfixedstarscatalog" | "fixedstarscatalog" => Ok(Command::ListFixedStarsCatalog {
            catalog: d.opt_non_null(0, &["catalog", "preset"]),
        }),

        "getfixedstars" | "fixedstars" => Ok(Command::GetFixedStars {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "GetFixedStars requires (jd_ut, lat, lon[, hsys, sidereal_ayanamsa, catalog, orb_deg, conjunctions_only, max_magnitude, pinned_ids, body_ids])")?,
            lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
            lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
            hsys: d.non_empty_or(3, &["hsys"], "W"),
            sidereal_ayanamsa: d.opt_opt_i32(4, &["sidereal_ayanamsa", "ayanamsa"], "sidereal_ayanamsa")?,
            catalog: d.opt_non_null(5, &["catalog", "preset"]),
            orb_deg: d.opt_num_non_null(6, &["orb_deg", "orb"], "number", "orb_deg")?,
            conjunctions_only: d.opt_bool_non_null(7, &["conjunctions_only", "conjunctions"], "conjunctions_only")?,
            max_magnitude: d.opt_num_non_null(8, &["max_magnitude", "max_mag"], "number", "max_magnitude")?,
            pinned_ids: d.opt_id_list(9, &["pinned_ids", "ids", "include_ids"]),
            body_ids: d.opt_i32_list(10, &["body_ids", "bodies"], "body_ids")?,
            sidereal_config: None,
            options: None,
        }),

        "getasteroidcatalog" | "listasteroidcatalog" | "asteroidcatalog" | "asteroids" => {
            Ok(Command::GetAsteroidCatalog {
                tier: d.opt_non_null(0, &["tier", "catalog"]),
                query: d.opt_non_null(1, &["query", "q"]),
                orbit_class: d.opt_non_null(2, &["orbit_class", "class"]),
                limit: d.opt_num_non_null(3, &["limit"], "unsigned integer", "limit")?,
            })
        }

        "computeasteroidpositions" | "computeasteroids" | "getasteroids" => {
            Ok(Command::ComputeAsteroidPositions {
                jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "ComputeAsteroidPositions requires (jd_ut, lat, lon[, hsys, sidereal_ayanamsa, tier, asteroid_ids, orb_deg, conjunctions_only, pinned_ids, body_ids, include_contacts])")?,
                lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
                lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
                hsys: d.non_empty_or(3, &["hsys"], "W"),
                sidereal_ayanamsa: d.opt_opt_i32(4, &["sidereal_ayanamsa", "ayanamsa"], "sidereal_ayanamsa")?,
                tier: d.opt_non_null(5, &["tier", "catalog"]),
                asteroid_ids: d.opt_i32_list(6, &["asteroid_ids", "ids"], "asteroid_ids")?,
                orb_deg: d.opt_num_non_null(7, &["orb_deg", "orb"], "number", "orb_deg")?,
                conjunctions_only: d.opt_bool_non_null(8, &["conjunctions_only", "conjunctions"], "conjunctions_only")?,
                pinned_ids: d.opt_i32_list(9, &["pinned_ids", "pinned"], "pinned_ids")?,
                body_ids: d.opt_i32_list(10, &["body_ids", "bodies"], "body_ids")?,
                include_contacts: d.bool_or(11, &["include_contacts", "contacts"], "include_contacts", true)?,
                sidereal_config: None,
                options: None,
            })
        }

        "scanchartasteroids" | "scanasteroids" => Ok(Command::ScanChartAsteroids {
            jd_ut: d.req_num(0, &["jd_ut", "jd"], "number", "jd_ut", "ScanChartAsteroids requires (jd_ut, lat, lon[, hsys, sidereal_ayanamsa, max_orb_deg, aspect_mode, top_n])")?,
            lat: d.req_num(1, &["lat"], "number", "lat", "Missing lat")?,
            lon: d.req_num(2, &["lon"], "number", "lon", "Missing lon")?,
            hsys: d.non_empty_or(3, &["hsys"], "W"),
            sidereal_ayanamsa: d.opt_opt_i32(4, &["sidereal_ayanamsa", "ayanamsa"], "sidereal_ayanamsa")?,
            max_orb_deg: d.opt_num_non_null(5, &["max_orb_deg", "orb"], "number", "max_orb_deg")?,
            aspect_mode: d.opt_non_null(6, &["aspect_mode", "mode"]),
            top_n: d.opt_num_non_null(7, &["top_n", "top", "limit"], "unsigned integer", "top_n")?,
            sidereal_config: None,
            options: None,
        }),

        "setasteroidpreferences" | "setasteroidprefs" | "asteroidprefs" => {
            Ok(Command::SetAsteroidPreferences {
                show_overlay: d.opt_bool_non_null(0, &["show_overlay", "overlay"], "show_overlay")?,
                tier: d.opt_non_null(1, &["tier", "catalog"]),
                orb_deg: d.opt_num_non_null(2, &["orb_deg", "orb"], "number", "orb_deg")?,
                conjunctions_only: d.opt_bool_non_null(3, &["conjunctions_only", "conjunctions"], "conjunctions_only")?,
                pinned_ids: d.opt_i32_list_opt(4, &["pinned_ids"], "pinned_ids")?,
                promoted_body_ids: d.opt_i32_list_opt(5, &["promoted_body_ids", "promoted_ids"], "promoted_body_ids")?,
                add_pinned_ids: d.named_raw(&["add_pinned_ids"]).map(|v| parse_i32_list(v, "add_pinned_ids")).transpose()?.unwrap_or_default(),
                remove_pinned_ids: d.named_raw(&["remove_pinned_ids"]).map(|v| parse_i32_list(v, "remove_pinned_ids")).transpose()?.unwrap_or_default(),
                add_promoted_ids: d.named_raw(&["add_promoted_ids"]).map(|v| parse_i32_list(v, "add_promoted_ids")).transpose()?.unwrap_or_default(),
                remove_promoted_ids: d.named_raw(&["remove_promoted_ids"]).map(|v| parse_i32_list(v, "remove_promoted_ids")).transpose()?.unwrap_or_default(),
            })
        }

        "getlicenseinfo" | "license" | "aboutlicense" => Ok(Command::GetLicenseInfo),

        // ── Vault & Selective Item Encryption DSL ───────────────────────────
        "getvaultsecuritystatus" | "vaultstatus" => Ok(Command::GetVaultSecurityStatus),

        "enablevaultencryption" | "vaultencrypt" => Ok(Command::EnableVaultEncryption {
            passphrase: d.opt_str(0, &["passphrase"]),
            platform_key_b64: d.opt_str(1, &["platform_key_b64"]),
            platform_key_alias: d.opt_str(2, &["platform_key_alias", "alias"]),
            encrypt_backups_by_default: d.opt_bool(3, &["encrypt_backups_by_default", "encrypt_backups"], "encrypt_backups_by_default")?,
            auto_lock_minutes: d.opt_num_non_null(4, &["auto_lock_minutes", "auto_lock"], "unsigned integer", "auto_lock_minutes")?,
        }),

        "disablevaultencryption" | "vaultdecrypt" => Ok(Command::DisableVaultEncryption {
            passphrase: d.opt_str(0, &["passphrase"]),
            platform_key_b64: d.opt_str(1, &["platform_key_b64"]),
        }),

        "unlockvault" | "vaultunlock" => Ok(Command::UnlockVault {
            passphrase: d.opt_str(0, &["passphrase"]),
            platform_key_b64: d.opt_str(1, &["platform_key_b64"]),
        }),

        "lockvault" | "vaultlock" => Ok(Command::LockVault),

        "encryptvaultitem" => Ok(Command::EncryptVaultItem {
            scope_kind: d.req_str(0, &["scope_kind", "scope"], "EncryptVaultItem requires scope_kind")?,
            case_id: d.req_str(1, &["case_id", "case"], "EncryptVaultItem requires case_id")?,
            item_id: d.opt_str(2, &["item_id", "item"]),
            use_vault_key: d.bool_or(3, &["use_vault_key"], "use_vault_key", false)?,
            passphrase: d.opt_str(4, &["passphrase"]),
            platform_key_b64: d.opt_str(5, &["platform_key_b64"]),
            platform_key_alias: d.opt_str(6, &["platform_key_alias"]),
            label_hint: d.opt_str(7, &["label_hint", "hint"]),
        }),

        "decryptvaultitem" => {
            let d = DslArgs(&args);
            Ok(Command::DecryptVaultItem {
                scope_kind: d.req_str(0, &["scope_kind", "scope"], "DecryptVaultItem requires scope_kind")?,
                case_id: d.req_str(1, &["case_id", "case"], "DecryptVaultItem requires case_id")?,
                item_id: d.opt_str(2, &["item_id", "item"]),
                passphrase: d.opt_str(3, &["passphrase"]),
                platform_key_b64: d.opt_str(4, &["platform_key_b64"]),
            })
        }

        "unlockvaultitem" => {
            let d = DslArgs(&args);
            Ok(Command::UnlockVaultItem {
                scope_kind: d.req_str(0, &["scope_kind", "scope"], "UnlockVaultItem requires scope_kind")?,
                case_id: d.req_str(1, &["case_id", "case"], "UnlockVaultItem requires case_id")?,
                item_id: d.opt_str(2, &["item_id", "item"]),
                passphrase: d.opt_str(3, &["passphrase"]),
                platform_key_b64: d.opt_str(4, &["platform_key_b64"]),
            })
        }

        "lockvaultitem" => {
            let d = DslArgs(&args);
            Ok(Command::LockVaultItem {
                scope_kind: d.req_str(0, &["scope_kind", "scope"], "LockVaultItem requires scope_kind")?,
                case_id: d.req_str(1, &["case_id", "case"], "LockVaultItem requires case_id")?,
                item_id: d.opt_str(2, &["item_id", "item"]),
            })
        }

        // ── Notification Bus DSL ────────────────────────────────────────────
        "getnotificationpreferences" | "notifyprefs" => Ok(Command::GetNotificationPreferences),

        "updatenotificationpreferences" => {
            let raw = arg_val(&args, 0, &["preferences", "json"])
                .ok_or("UpdateNotificationPreferences requires JSON")?;
            let preferences: crate::notifications::NotificationPreferences =
                serde_json::from_str(&unquote(raw))
                    .map_err(|e| format!("Invalid NotificationPreferences JSON: {e}"))?;
            Ok(Command::UpdateNotificationPreferences { preferences })
        }

        "evaluatenotificationbus" | "notifyeval" => Ok(Command::EvaluateNotificationBus {
            reference_jd_ut: d.opt_num_non_null::<f64>(0, &["reference_jd_ut", "jd"], "number", "reference_jd_ut")?,
        }),

        "setchartalertsubscription" | "notifysubscribe" => {
            let d = DslArgs(&args);
            Ok(Command::SetChartAlertSubscription {
                case_id: d.req_str(0, &["case_id", "case"], "SetChartAlertSubscription requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "SetChartAlertSubscription requires chart_id")?,
                enabled: d.bool_or(2, &["enabled"], "enabled", true)?,
                lead_days: d.opt_num::<u32>(3, &["lead_days"], "unsigned integer", "lead_days")?,
            })
        }

        "subscribechartdashaalerts" | "dashasubscribe" => {
            let d = DslArgs(&args);
            Ok(Command::SubscribeChartDashaAlerts {
                case_id: d.req_str(0, &["case_id", "case"], "SubscribeChartDashaAlerts requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "SubscribeChartDashaAlerts requires chart_id")?,
                enabled: d.bool_or(2, &["enabled"], "enabled", true)?,
                system: d.opt_str(3, &["system"]),
                min_level: d.opt_num::<u8>(4, &["min_level", "depth"], "byte integer", "min_level")?,
                year_basis: d.opt_str(5, &["year_basis", "basis"]),
                lead_days: d.opt_num::<u32>(6, &["lead_days"], "unsigned integer", "lead_days")?,
            })
        }

        "getdashatimeline" | "dashas" | "vimshottari" => {
            let d = DslArgs(&args);
            let jd_ut = d.req_num::<f64>(
                0,
                &["jd_ut", "jd"],
                "number",
                "jd_ut",
                "GetDashaTimeline requires (jd_ut[, system, sidereal_ayanamsa, year_basis, max_level])",
            )?;
            let sidereal_ayanamsa = match d.opt_str(2, &["sidereal_ayanamsa", "ayanamsa"]) {
                Some(v) => resolve_sabian_ayanamsa_id(Some(&v))?,
                None => None,
            };
            Ok(Command::GetDashaTimeline {
                jd_ut,
                lat: d.opt_num::<f64>(6, &["lat"], "number", "lat")?,
                lon: d.opt_num::<f64>(7, &["lon"], "number", "lon")?,
                hsys: default_hsys_str(),
                system: d.opt_non_null(1, &["system"]),
                year_basis: d.opt_non_null(3, &["year_basis", "basis"]),
                seed: d.opt_non_null(5, &["seed"]),
                max_level: d.opt_num::<u8>(4, &["max_level", "levels"], "byte integer", "max_level")?,
                span_years: None,
                reference_jd_ut: d.opt_num::<f64>(8, &["reference_jd_ut", "ref_jd"], "number", "reference_jd_ut")?,
                sidereal_ayanamsa,
                sidereal_config: None,
            })
        }

        "getdashasubperiods" | "dashasubperiods" | "dashasub" => {
            let d = DslArgs(&args);
            Ok(Command::GetDashaSubperiods {
                system: d.opt_str(0, &["system"]),
                year_basis: d.opt_str(7, &["year_basis", "basis"]),
                birth_jd_ut: d.req_num::<f64>(
                    1,
                    &["birth_jd_ut", "birth_jd"],
                    "number",
                    "birth_jd_ut",
                    "GetDashaSubperiods requires (system, birth_jd_ut, parent_lord_index, parent_unclipped_start_jd, parent_end_jd, parent_path, child_level[, year_basis, reference_jd_ut])",
                )?,
                parent_lord_index: d.req_num::<u8>(2, &["parent_lord_index", "lord_index"], "byte integer", "parent_lord_index", "Missing parent_lord_index")?,
                parent_unclipped_start_jd: d.req_num::<f64>(3, &["parent_unclipped_start_jd", "start_jd"], "number", "parent_unclipped_start_jd", "Missing parent_unclipped_start_jd")?,
                parent_end_jd: d.req_num::<f64>(4, &["parent_end_jd", "end_jd"], "number", "parent_end_jd", "Missing parent_end_jd")?,
                parent_path: d.opt_str(5, &["parent_path", "path"]).unwrap_or_default(),
                child_level: d.req_num::<u8>(6, &["child_level", "level"], "byte integer", "child_level", "Missing child_level")?,
                reference_jd_ut: d.opt_num::<f64>(8, &["reference_jd_ut", "ref_jd"], "number", "reference_jd_ut")?,
            })
        }

        "marknotificationsdelivered" => Ok(Command::MarkNotificationsDelivered {
            ids: d.opt_id_list(0, &["ids"]),
        }),

        "dismissnotification" => dsl_req_str!(DismissNotification {
            alert_id: &["alert_id", "id"],
            "DismissNotification requires alert_id"
        }),

        "snoozenotification" => {
            let d = DslArgs(&args);
            Ok(Command::SnoozeNotification {
                alert_id: d.req_str(0, &["alert_id", "id"], "SnoozeNotification requires alert_id")?,
                hours: d.opt_num::<u32>(1, &["hours"], "unsigned integer", "hours")?.unwrap_or(24),
            })
        }

        // ── Chart Metadata, Contacts & Media Bytes DSL ──────────────────────
        "updatechartmetadata" => {
            let d = DslArgs(&args);
            Ok(Command::UpdateChartMetadata {
                case_id: d.req_str(0, &["case_id", "case"], "UpdateChartMetadata requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "UpdateChartMetadata requires chart_id")?,
                subject_designation: d.opt_str(2, &["subject_designation", "designation"]),
                alerts_opt_in: d.opt_bool(3, &["alerts_opt_in", "alerts"], "alerts_opt_in")?,
                clear_alerts_opt_in: d.bool_or(4, &["clear_alerts_opt_in"], "clear_alerts_opt_in", false)?,
                contact_info: None,
                clear_contact_info: d.bool_or(5, &["clear_contact_info"], "clear_contact_info", false)?,
                prefer_user_defaults: d.opt_bool(6, &["prefer_user_defaults"], "prefer_user_defaults")?,
            })
        }

        "setchartvarga" | "chartvarga" => {
            let d = DslArgs(&args);
            Ok(Command::SetChartVarga {
                case_id: d.req_str(0, &["case_id", "case"], "SetChartVarga requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "SetChartVarga requires chart_id")?,
                varga_division: d.req_str(2, &["varga_division", "varga", "division"], "SetChartVarga requires varga_division")?,
                varga_conventions: None,
            })
        }

        "exportchartvcard" => {
            let d = DslArgs(&args);
            Ok(Command::ExportChartVCard {
                case_id: d.req_str(0, &["case_id", "case"], "ExportChartVCard requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "ExportChartVCard requires chart_id")?,
            })
        }

        "importcontactsvcf" => {
            let d = DslArgs(&args);
            Ok(Command::ImportContactsVcf {
                vcf_raw: d.req_str(0, &["vcf_raw", "vcf"], "ImportContactsVcf requires vcf_raw")?,
                default_designation: d.opt_str(1, &["default_designation", "designation"]),
                attach_case_id: d.opt_str(2, &["attach_case_id", "attach_case"]),
            })
        }

        "readcasemediabytes" => {
            let d = DslArgs(&args);
            Ok(Command::ReadCaseMediaBytes {
                case_id: d.req_str(0, &["case_id", "case"], "ReadCaseMediaBytes requires case_id")?,
                media_id: d.req_str(1, &["media_id", "media"], "ReadCaseMediaBytes requires media_id")?,
            })
        }

        "setchartphoto" | "chartphoto" => {
            let d = DslArgs(&args);
            Ok(Command::SetChartPhoto {
                case_id: d.req_str(0, &["case_id", "case"], "SetChartPhoto requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "SetChartPhoto requires chart_id")?,
                media_id: d.opt_str(2, &["media_id", "media"]),
                alt_text: d.opt_str(3, &["alt_text", "alt"]).unwrap_or_default(),
            })
        }

        "importchartphoto" => {
            let d = DslArgs(&args);
            Ok(Command::ImportChartPhoto {
                case_id: d.req_str(0, &["case_id", "case"], "ImportChartPhoto requires case_id")?,
                chart_id: d.req_str(1, &["chart_id", "chart"], "ImportChartPhoto requires chart_id")?,
                source_path: d.req_str(2, &["source_path", "path"], "ImportChartPhoto requires source_path")?,
                display_name: d.opt_str(3, &["display_name", "name"]),
                alt_text: d.opt_str(4, &["alt_text", "alt"]).unwrap_or_default(),
            })
        }

        "runparabolascript" | "runscript" => {
            let d = DslArgs(&args);
            Ok(Command::RunParabolaScript {
                script: d.req_str(0, &["script", "src", "code"], "RunParabolaScript requires script")?,
                max_steps: d.opt_num::<u32>(1, &["max_steps"], "unsigned integer", "max_steps")?.map(|n| n as usize),
                max_hits: d.opt_num::<u32>(2, &["max_hits"], "unsigned integer", "max_hits")?.map(|n| n as usize),
            })
        }

        "validateparabolascript" | "validatescript" => Ok(Command::ValidateParabolaScript {
            script: DslArgs(&args).req_str(0, &["script", "src", "code"], "ValidateParabolaScript requires script")?,
        }),

        "getscriptcompletions" | "scriptcompletions" => {
            let d = DslArgs(&args);
            Ok(Command::GetScriptCompletions {
                prefix: d.opt_str(0, &["prefix", "query"]).unwrap_or_default(),
                context: d.opt_str(1, &["context", "mode"]),
            })
        }

        "getscriptlanguageguide" | "scriptguide" => Ok(Command::GetScriptLanguageGuide),

        "runscripttocase" => {
            let d = DslArgs(&args);
            Ok(Command::RunScriptToCase {
                script: d.req_str(0, &["script", "src", "code"], "RunScriptToCase requires script")?,
                case_id: d.opt_str(1, &["case_id", "case"]),
                case_title: d.opt_str(2, &["case_title"]),
                calc_title: d.opt_str(3, &["calc_title", "title"]),
                notes: d.opt_str(4, &["notes"]),
                max_steps: None,
                max_hits: None,
            })
        }

        "deletecasecalculation" => {
            let d = DslArgs(&args);
            Ok(Command::DeleteCaseCalculation {
                case_id: d.req_str(0, &["case_id", "case"], "DeleteCaseCalculation requires case_id")?,
                calc_id: d.req_str(1, &["calc_id", "id"], "DeleteCaseCalculation requires calc_id")?,
            })
        }

        "exportcasecalculation" => {
            let d = DslArgs(&args);
            Ok(Command::ExportCaseCalculation {
                case_id: d.req_str(0, &["case_id", "case"], "ExportCaseCalculation requires case_id")?,
                calc_id: d.req_str(1, &["calc_id", "id"], "ExportCaseCalculation requires calc_id")?,
                output_path: d.req_str(2, &["output_path", "out", "path"], "ExportCaseCalculation requires output_path")?,
            })
        }

        "importcasecalculation" => {
            let d = DslArgs(&args);
            Ok(Command::ImportCaseCalculation {
                case_id: d.req_str(0, &["case_id", "case"], "ImportCaseCalculation requires case_id")?,
                path: d.req_str(1, &["path", "file"], "ImportCaseCalculation requires path")?,
            })
        }

        "exportdocument" | "export" => {
            let d = DslArgs(&args);
            Ok(Command::ExportDocument {
                artifact_kind: d.opt_str(0, &["artifact_kind", "kind"]).unwrap_or_else(|| "chart".to_string()),
                format: d.opt_str(1, &["format", "fmt"]).unwrap_or_else(|| "md".to_string()),
                case_id: d.opt_str(2, &["case_id", "case"]),
                item_id: d.opt_str(3, &["item_id", "chart_id", "calc_id"]),
                jd_ut: None,
                lat: None,
                lon: None,
                hsys: None,
                sidereal_ayanamsa: None,
                title: None,
                year: None,
                lot_index: None,
                varga_division: d.opt_str(5, &["varga_division", "varga"]),
                output_path: d.opt_str(4, &["output_path", "out"]),
            })
        }

        "langetstatus" | "lanstatus" => Ok(Command::LanGetStatus),

        "lansetdeviceconfig" => {
            let d = DslArgs(&args);
            Ok(Command::LanSetDeviceConfig {
                device_name: d.opt_str(0, &["device_name", "name"]),
                listen_port: d.opt_num::<u32>(1, &["listen_port", "port"], "unsigned integer", "listen_port")?.map(|n| n as u16),
                auto_start_on_desktop: d.opt_bool(2, &["auto_start_on_desktop", "auto_start"], "auto_start_on_desktop")?,
            })
        }

        "lanopenpairingsession" | "lanpairopen" => {
            let d = DslArgs(&args);
            Ok(Command::LanOpenPairingSession {
                ws_url: d.opt_str(0, &["ws_url", "url"]),
                ttl_secs: d.opt_num::<u32>(1, &["ttl_secs", "ttl"], "unsigned integer", "ttl_secs")?.map(|n| n as u64),
            })
        }

        "lancancelpairingsession" => Ok(Command::LanCancelPairingSession),

        "lanparsepairinguri" => dsl_req_str!(LanParsePairingUri {
            uri: &["uri"],
            "LanParsePairingUri requires uri"
        }),

        "lanbuildpairrequest" => dsl_req_str!(LanBuildPairRequest {
            uri: &["uri"],
            "LanBuildPairRequest requires uri"
        }),

        "lanlistpeers" | "lanpeers" => Ok(Command::LanListPeers),

        "lanrevokepeer" => dsl_req_str!(LanRevokePeer {
            peer_id: &["peer_id", "id"],
            "LanRevokePeer requires peer_id"
        }),

        "lancreateauthchallenge" => Ok(Command::LanCreateAuthChallenge),

        "lanbuildvaultsnapshot" => Ok(Command::LanBuildVaultSnapshot {
            case_ids: d.opt_id_list(0, &["case_ids"]),
            include_media: d.bool_or(1, &["include_media"], "include_media", true)?,
        }),

        "listcalculationprofiles" | "profilecalclist" => Ok(Command::ListCalculationProfiles),

        "getcalculationprofile" | "profilecalcget" => dsl_req_str!(GetCalculationProfile {
            id: &["id", "profile_id"],
            "GetCalculationProfile requires id"
        }),

        "deletecalculationprofile" | "profilecalcdelete" => dsl_req_str!(DeleteCalculationProfile {
            id: &["id", "profile_id"],
            "DeleteCalculationProfile requires id"
        }),

        "listwidgetpresets" | "widgetpresets" => Ok(Command::ListWidgetPresets),

        "listwidgetconfigs" | "widgetlist" => Ok(Command::ListWidgetConfigs),

        "deletewidgetconfig" | "widgetdelete" => dsl_req_str!(DeleteWidgetConfig {
            id: &["id", "widget_id"],
            "DeleteWidgetConfig requires id"
        }),

        "evaluatewidget" | "widgeteval" | "widgetshow" => Ok(Command::EvaluateWidget {
            widget_id: d.opt_str(0, &["widget_id", "id", "preset"]),
            config: None,
            jd_ut: d.opt_num::<f64>(1, &["jd_ut", "jd"], "number", "jd_ut")?,
        }),

        "computewidgettimeline" | "widgettimeline" => Ok(Command::ComputeWidgetTimeline {
            widget_id: d.opt_str(0, &["widget_id", "id", "preset"]),
            config: None,
            start_jd_ut: d.opt_num::<f64>(1, &["start_jd_ut", "jd_ut", "jd"], "number", "start_jd_ut")?,
            hours: d.opt_num::<u32>(2, &["hours"], "integer", "hours")?,
        }),

        "exportwidgetadaptivecard" | "widgetadaptivecard" => Ok(Command::ExportWidgetAdaptiveCard {
            widget_id: d.opt_str(0, &["widget_id", "id", "preset"]),
            config: None,
            jd_ut: d.opt_num::<f64>(1, &["jd_ut", "jd"], "number", "jd_ut")?,
        }),

        "renderwidgetsharecard" | "widgetrendercard" => Ok(Command::RenderWidgetShareCard {
            widget_id: d.opt_str(0, &["widget_id", "id", "preset"]),
            config: None,
            aspect: d.opt_str(1, &["aspect"]),
            jd_ut: d.opt_num::<f64>(2, &["jd_ut", "jd"], "number", "jd_ut")?,
            output_path: d.opt_str(3, &["output_path", "out"]),
        }),

        "research" => {
            let rcmd: crate::research_intent::ResearchCommand = d
                .json_first("Research")
                .ok_or_else(|| "Research requires a JSON object argument with 'op'".to_string())??;
            Ok(Command::Research(Box::new(rcmd)))
        }

        other => Err(format!(
            "Unknown intent '{other}'. Supported: Ping, GetCurrentSky, GetDiagnostics, GetFlightRecord, \
             GetBodyRegistry, ListBodyCategories, SaveBodyCategory, DeleteBodyCategory, ApplyBodyCategory, GetSystemCatalog, GetZodiacCatalog, GetLunarMansionStars, SearchCities, GetCityCoordinates, ResolveLocalDateTime, \
             GetChartPlanets, GetChartHouses, GetChartAnalysis, GetVargaChart, TransitVargaOverlay, SetChartVarga, FindPlanetIngress, GetZrPeriods, \
             GetZrSubperiods, GetAcgLines, GetAcgMapData, GetAcgParans, ExplainAcgFeature, \
             GetLunations, GetLunationContext, ListCases, GetCase, FindCase, CreateCase, UpdateCaseMeta, \
             DeleteCase, UpsertCaseChart, DeleteCaseChart, UpsertCaseNote, DeleteCaseNote, \
             SaveCaseZrPage, DeleteCaseZrPage, AttachCaseMedia, DeleteCaseMedia, CompareCharts, \
             GetSparseChart, GetYearEphemeris, GetPlanetariumFrame, GetActualSkyFrame, GetHumanDesignChart, EncodeChartShareQr, \
             EncodeCaseShareQr, EncodeChartCode, DecodeChartCode, Link, ReadCompatibility, GetSynastrySuite, AddPersonFromText, SaveMoment, SaveMomentFromText, GetKeymap, SetKeymap, EncodeTextQr, DecodeQrImage, InspectSharePayload, ImportSharePayload, \
             GetQrThemes, RenderShareQrPng, ExportShareBundleFile, InspectShareBundleFile, \
             ImportShareBundleFile, GetCastStageState, UpdateCastStageState, ApplyCastRemoteAction, \
             GetEphemerisStatus, MountEphemerisBlob, GetSupportLinks, OpenChart, GetSiderealCatalog, \
             InspectSiderealAyanamsha, CompareSiderealConfigs, GetSiderealDiagnostics, \
             RunSiderealBenchmark, ListSiderealPresets, SaveSiderealPreset, DeleteSiderealPreset, \
             FindCelestialPatterns, BuildPresetPatternQuery, ExtractChartPattern, \
             EvaluatePatternAlerts, ListPatternWatches, SavePatternWatch, DeletePatternWatch, \
             ListKnowledgeArticles, GetKnowledgeArticle, GetYearOfLife, GetSabianSymbol, ListSabianSymbols, GetChartSabianSymbols, UpsertUserKnowledgeArticle, \
             DeleteUserKnowledgeArticle, AddKnowledgeFactoid, DeleteKnowledgeFactoid, \
             ListTraditionLenses, SetKnowledgeLenses, SetExperimentUnlocked, SetDebugUnlockAll, SetTimelineLenses, GetPlanetaryPhenomena, ListLibraryBooks, \
             ReadLibraryBook, ExportLibraryBook, GetUiPreferences, SetActiveTheme, \
             SaveCustomTheme, DeleteCustomTheme, ImportThemeJson, AuditThemeContrast, \
             SetAccessibilityPreferences, SetDeveloperOptions, SetChartAppearance, ImportChartWallpaper, \
             RemoveChartWallpaper, \
             SetGlyphPreferences, ImportGlyphImage, \
             GetDefaultChartSettings, SetDefaultChartSettings, ApplyChartSettingsPreset, ResetDefaultChartSettings, \
             GetInvestigatorProfile, SetInvestigatorProfile, CreateInvestigatorCase, DismissInvestigatorPrompt, SetActiveLanguage, ToggleSecondaryLanguage, \
             GetWorkspacePreferences, SetWorkspacePreferences, ToggleMultiTab, ToggleMultiWindow, SaveWorkspaceSession, OpenWorkspaceWindow, \
             GetUserLocation, SetUserLocation, DetectUserLocation, \
             ListImportFormats, PreviewChartImport, CommitChartImport, ExtractChartsFromText, MoveCaseChart, LinkChartToCase, UnlinkChartFromCase, ListVaultCharts, AttachChartToNewCase, AttachCaseMediaBytes, SaveReconDossier, LaunchParabolaGui, NarrateChart, NarrateCaseChart, GetPlanetariumBodyFacts, \
             GetBackupStatus, UpdateBackupSettings, CreateVaultBackup, InspectVaultBackup, \
             RestoreVaultBackup, ListLocalBackups, DeleteLocalBackup, SyncCloudFolderBackup, \
             ListTrash, RestoreTrashItem, PurgeTrashItem, EmptyTrash, \
             BuildTimelineManifest, EvaluateTimelineFrame, GenerateAutoTimeline, ParseTimelineDate, \
             WindChartByAngle, BuildTransitRing, ListStickerTemplates, RenderAstroSticker, StageStickerPack, RenderCastStagePng, \
             ListArabicPartsCatalog, GetArabicParts, ListFixedStarsCatalog, GetFixedStars, \
             GetAsteroidCatalog, ComputeAsteroidPositions, ScanChartAsteroids, SetAsteroidPreferences, GetLicenseInfo, \
             GetVaultSecurityStatus, EnableVaultEncryption, DisableVaultEncryption, UnlockVault, LockVault, \
             ChangeVaultPassphrase, EncryptVaultItem, DecryptVaultItem, UnlockVaultItem, LockVaultItem, \
             GetNotificationPreferences, UpdateNotificationPreferences, EvaluateNotificationBus, \
             SetChartAlertSubscription, SubscribeChartDashaAlerts, GetDashaTimeline, GetDashaSubperiods, \
             MarkNotificationsDelivered, DismissNotification, SnoozeNotification, \
             UpdateChartMetadata, ExportChartVCard, ImportContactsVcf, ReadCaseMediaBytes, SetChartPhoto, ImportChartPhoto, \
             RunParabolaScript, ValidateParabolaScript, GetScriptCompletions, GetScriptLanguageGuide, \
             RunScriptToCase, SaveCaseCalculation, DeleteCaseCalculation, ExportCaseCalculation, \
             ImportCaseCalculation, ExportDocument, LanGetStatus, LanSetDeviceConfig, \
             LanOpenPairingSession, LanCancelPairingSession, LanParsePairingUri, LanBuildPairRequest, \
             LanHandlePairRequest, LanCompleteClientPairing, LanListPeers, LanRevokePeer, \
             LanUpdatePeerPermissions, LanCreateAuthChallenge, LanComputeClientAuth, LanVerifyClientAuth, \
             LanVerifyServerAuth, LanSealPeerMessage, LanOpenPeerMessage, LanBuildVaultSnapshot, \
             LanApplyVaultSnapshot, LanIngestDocumentHandoff, \
             ListCalculationProfiles, GetCalculationProfile, SaveCalculationProfile, DeleteCalculationProfile, \
             ListWidgetPresets, ListWidgetConfigs, SaveWidgetConfig, DeleteWidgetConfig, EvaluateWidget, ComputeWidgetTimeline, ExportWidgetAdaptiveCard, RenderWidgetShareCard"
        )),
    }
}

/// Body names, midpoints ("Sun/ASC") or numeric IDs, as parsed anywhere else.
fn body_spec_list(raw: &[String]) -> Result<Vec<i32>, String> {
    raw.iter().map(|r| crate::bodies::parse_body_spec(r)).collect()
}

fn parse_id_list_dsl(raw: &str) -> Vec<String> {
    let t = unquote(raw);
    let trimmed = t.trim();
    if trimmed.is_empty() || trimmed == "[]" {
        return Vec::new();
    }
    if trimmed.starts_with('[') {
        if let Ok(arr) = serde_json::from_str::<Vec<String>>(trimmed) {
            return arr;
        }
    }
    trimmed
        .split([',', ';'])
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn numerology_commands_parse_and_stay_gated() {
        let c: Command = serde_json::from_str(
            r#"{"ComputeNumerology":{"year":1990,"month":5,"day":15,"tradition":"western","name":"Ada"}}"#,
        )
        .unwrap();
        assert!(matches!(&c, Command::ComputeNumerology { year: 1990, month: Some(5), day: Some(15), name: Some(n), .. } if n == "Ada"));
        let partial: Command = serde_json::from_str(r#"{"ComputeNumerology":{"year":1990,"tradition":"hindu"}}"#).unwrap();
        let remove: Command =
            serde_json::from_str(r#"{"SetChartNumerology":{"case_id":"c","chart_id":"x","profile":null}}"#).unwrap();
        assert!(matches!(remove, Command::SetChartNumerology { profile: None, .. }));
        if crate::ui_theme::is_experiment_unlocked("numerology") {
            assert!(matches!(execute_command_core(&c), CommandResult::Numerology { profile } if profile.life_path == 3));
            assert!(matches!(execute_command_core(&partial), CommandResult::Error { reason } if reason.contains("full birth date")));
        } else {
            assert!(matches!(execute_command_core(&c), CommandResult::Error { reason } if reason.contains("not switched on")));
        }
    }

    // Moved from body_categories' tests: scripts reach body categories by name.
    #[test]
    fn parses_body_category_intents() {
        use crate::body_categories::CategoryMode;
        use crate::points::ASC_ID;
        let sun_asc = crate::midpoints::midpoint_id(0, ASC_ID).unwrap();
        match parse_intent_string(r#"SaveBodyCategory("Fate", "Sun, ASC, Sun/ASC, Vertex")"#).unwrap() {
            Command::SaveBodyCategory(e) => {
                assert_eq!(e.name.as_deref(), Some("Fate"));
                assert_eq!(e.body_ids, Some(vec![0, ASC_ID, sun_asc, crate::points::VERTEX_ID]));
            }
            other => panic!("{other:?}"),
        }
        match parse_intent_string(r#"SaveBodyCategory(id="custom:fate", add="Moon", remove="Sun")"#).unwrap() {
            Command::SaveBodyCategory(e) => {
                assert_eq!((e.id.as_deref(), e.name, e.body_ids), (Some("custom:fate"), None, None));
                assert_eq!((e.add, e.remove), (vec![1], vec![0]));
            }
            other => panic!("{other:?}"),
        }
        assert_eq!(
            parse_intent_string(r#"ShowCategory("angle", "only", "Sun, Moon")"#).unwrap(),
            Command::ApplyBodyCategory { id: "angle".into(), mode: CategoryMode::Only, body_ids: vec![0, 1] }
        );
        assert!(parse_intent_string(r#"{"ApplyBodyCategory":{"id":"lot","mode":"toggle"}}"#).is_ok());
    }

    #[test]
    fn parses_json_and_dsl_intents() {
        assert_eq!(parse_intent_string("ping").unwrap(), Command::Ping);
        assert_eq!(parse_intent_string("\"Ping\"").unwrap(), Command::Ping);
        assert_eq!(
            parse_intent_string("SearchCities(\"Fairfax, VA\", 5)").unwrap(),
            Command::SearchCities {
                query: "Fairfax, VA".to_string(),
                limit: 5
            }
        );
        assert_eq!(
            parse_intent_string("GetZrPeriods(2451545.0, 38.8, -77.3, \"P\", 80, Eros)").unwrap(),
            Command::GetZrPeriods {
                jd_ut: 2451545.0,
                lat: 38.8,
                lon: -77.3,
                hsys: "P".to_string(),
                span_years: 80.0,
                use_spirit: false,
                lot_index: Some(2),
                body_ids: vec![],
                sidereal_ayanamsa: None,
                sidereal_config: None,
            }
        );
        // Backward compatibility: JSON without lot_index still deserializes
        let legacy_json = r#"{"GetZrPeriods":{"jd_ut":2451545.0,"lat":38.8,"lon":-77.3,"hsys":"P","span_years":100.0,"use_spirit":true}}"#;
        let cmd = parse_intent_string(legacy_json).unwrap();
        assert!(matches!(cmd, Command::GetZrPeriods { use_spirit: true, lot_index: None, .. }));

        // Transit-to-varga overlay: dotted/named DSL form plus serde round-trip.
        let overlay = parse_intent_string(
            r#"transit.varga_overlay(case_id="demo_case", chart_id="natal", varga="D9", date=2460000.5)"#,
        )
        .unwrap();
        match &overlay {
            Command::TransitVargaOverlay {
                case_id,
                chart_id,
                varga,
                date,
                window_days,
            } => {
                assert_eq!(case_id, "demo_case");
                assert_eq!(chart_id, "natal");
                assert_eq!(varga, "D9");
                assert_eq!(*date, 2460000.5);
                assert_eq!(*window_days, 365.0);
            }
            other => panic!("Expected TransitVargaOverlay, got {other:?}"),
        }
        let overlay_json = serde_json::to_value(&overlay).unwrap();
        assert_eq!(overlay_json.get("TransitVargaOverlay").unwrap().get("varga").unwrap(), "D9");
        let back: Command = serde_json::from_value(overlay_json).unwrap();
        assert_eq!(back, overlay);
        assert!(matches!(
            &parse_intent_string(r#"TransitVargaOverlay("c", "n", "D10", 2460000.5, 30)"#).unwrap(),
            Command::TransitVargaOverlay { varga, window_days, .. } if varga == "D10" && *window_days == 30.0
        ));

        assert_eq!(
            parse_intent_string("EncodeCaseShareQr(\"demo_case\", true, false)").unwrap(),
            Command::EncodeCaseShareQr {
                case_id: "demo_case".to_string(),
                include_notes: true,
                include_zr: false,
            }
        );
        assert_eq!(
            parse_intent_string("DecodeQrImage(\"/tmp/qr.png\")").unwrap(),
            Command::DecodeQrImage {
                image_path: "/tmp/qr.png".to_string(),
            }
        );
        assert_eq!(parse_intent_string("GetQrThemes").unwrap(), Command::GetQrThemes);
        assert_eq!(
            parse_intent_string("RenderShareQrPng(\"demo\", \"/tmp/out.png\", \"kawaii\", 1)").unwrap(),
            Command::RenderShareQrPng {
                case_id: Some("demo".to_string()),
                chart_id: None,
                chart: None,
                include_notes: true,
                include_zr: true,
                frame_index: 1,
                theme_id: Some("kawaii".to_string()),
                output_path: "/tmp/out.png".to_string(),
            }
        );
    }

    #[test]
    fn cyclic_index_intent_from_json() {
        let point: Command = serde_json::from_str(r#"{"GetCyclicIndex":{"jd_ut":2451545.0}}"#).unwrap();
        match execute_command_core(&point) {
            CommandResult::CyclicIndex { report } => {
                assert_eq!(report.at.pairs.len(), 10);
                assert!(report.series.is_none());
            }
            other => panic!("{other:?}"),
        }
        let ranged: Command = serde_json::from_str(
            r#"{"GetCyclicIndex":{"jd_ut":2451545.0,"start_jd":2415021.5,"end_jd":2469809.0,"step_days":30.4375}}"#,
        )
        .unwrap();
        match execute_command_core(&ranged) {
            CommandResult::CyclicIndex { report } => {
                let s = report.series.expect("series");
                assert_eq!(s.values.len(), 1801);
                assert!(s.extrema.iter().any(|e| !e.is_max) && s.extrema.iter().any(|e| e.is_max));
            }
            other => panic!("{other:?}"),
        }
        let bad: Command =
            serde_json::from_str(r#"{"GetCyclicIndex":{"jd_ut":2451545.0,"start_jd":10.0,"end_jd":5.0,"step_days":1.0}}"#).unwrap();
        assert!(matches!(execute_command_core(&bad), CommandResult::Error { .. }));
    }

    #[test]
    fn executes_core_intents_in_process() {
        assert_eq!(execute_command_core(&Command::Ping), CommandResult::Pong);
        let (lon_lat, lon_lon) =
            crate::ops::lookup_city("London").expect("embedded London fallback");
        assert!((lon_lat - 51.5085).abs() < 0.2);
        assert!((lon_lon - (-0.1257)).abs() < 0.2);
        let city_cmd = parse_intent_string("GetCityCoordinates(\"London\")").unwrap();
        match execute_command_core(&city_cmd) {
            CommandResult::CityCoordinates { lat, lon } => {
                assert!((lat - 51.5085).abs() < 0.2);
                assert!((lon - (-0.1257)).abs() < 0.2);
            }
            other => panic!("Expected CityCoordinates, got {other:?}"),
        }

        let cat = execute_command_core(&Command::GetSystemCatalog);
        match cat {
            CommandResult::SystemCatalog { catalog } => {
                assert!(catalog.house_systems.len() >= 12);
                assert!(catalog.ayanamsas.len() >= 47);
                assert_eq!(catalog.lots.len(), 7);
            }
            other => panic!("Expected SystemCatalog, got {other:?}"),
        }

        let parans_cmd = parse_intent_string("GetAcgParans(2451545.0)").unwrap();
        match execute_command_core(&parans_cmd) {
            CommandResult::AcgParans { parans } => {
                assert!(!parans.is_empty());
            }
            other => panic!("Expected AcgParans, got {other:?}"),
        }

        let explain_cmd =
            parse_intent_string("ExplainAcgFeature(\"line\", \"Venus\", \"MC\")").unwrap();
        match execute_command_core(&explain_cmd) {
            CommandResult::AcgExplanation { explanation } => {
                assert!(explanation.title.contains("Venus"));
                assert_eq!(explanation.kb_slug, "kb://acg/lines/venus-mc");
            }
            other => panic!("Expected AcgExplanation, got {other:?}"),
        }

        let sparse_cmd = parse_intent_string("GetSparseChart(1998, 5, 12, \"UNKNOWN\")").unwrap();
        match execute_command_core(&sparse_cmd) {
            CommandResult::SparseChart { analysis } => {
                assert!(!analysis.has_houses);
                assert!((analysis.window_hours - 24.0).abs() < 0.1);
            }
            other => panic!("Expected SparseChart, got {other:?}"),
        }

        let year_cmd = parse_intent_string("GetYearEphemeris(2024, 38.85, -77.31)").unwrap();
        match execute_command_core(&year_cmd) {
            CommandResult::YearEphemeris { breakdown } => {
                assert_eq!(breakdown.months.len(), 12);
                assert!(!breakdown.annual_bodies.is_empty());
            }
            other => panic!("Expected YearEphemeris, got {other:?}"),
        }

        let plan_cmd =
            parse_intent_string("GetPlanetariumFrame(2451545.0, 38.85, -77.31, \"W\")").unwrap();
        match execute_command_core(&plan_cmd) {
            CommandResult::PlanetariumFrame { frame } => {
                assert!(frame.has_observer);
                assert!(!frame.stars.is_empty());
                assert!(!frame.bodies.is_empty());
            }
            other => panic!("Expected PlanetariumFrame, got {other:?}"),
        }

        let chart_share_cmd = Command::EncodeChartShareQr {
            case_id: None,
            chart_id: None,
            chart: Some(crate::cases::CaseChartInput {
                id: None,
                label: "Intent Test Chart".to_string(),
                role: "natal".to_string(),
                pronouns: None,
                year: 2000,
                month: Some(1),
                day: Some(1),
                time_type: "EXACT".to_string(),
                time_str: Some("12:00:00".to_string()),
                location_name: Some("London, UK".to_string()),
                timezone: Some("Europe/London".to_string()),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: None,
                ..Default::default()
            }),
        };
        let uri = match execute_command_core(&chart_share_cmd) {
            CommandResult::ShareQr { bundle } => {
                assert!(!bundle.frames.is_empty());
                bundle.primary_uri
            }
            other => panic!("Expected ShareQr, got {other:?}"),
        };
        let insp_cmd = parse_intent_string(&format!("InspectSharePayload(\"{uri}\")")).unwrap();
        match execute_command_core(&insp_cmd) {
            CommandResult::ShareInspection {
                inspection: crate::share::ShareInspection::Ready { title, .. },
            } => assert_eq!(title, "Intent Test Chart"),
            other => panic!("Expected Ready ShareInspection, got {other:?}"),
        }

        match execute_command_core(&Command::GetQrThemes) {
            CommandResult::QrThemes { themes } => assert_eq!(themes.len(), 6),
            other => panic!("Expected QrThemes, got {other:?}"),
        }

        let tmp_png = std::env::temp_dir().join(format!("parabola_intent_qr_{}.png", std::process::id()));
        let render_cmd = Command::RenderShareQrPng {
            case_id: None,
            chart_id: None,
            chart: Some(crate::cases::CaseChartInput {
                id: None,
                label: "Intent Theme Card".to_string(),
                role: "natal".to_string(),
                pronouns: None,
                year: 2000,
                month: Some(1),
                day: Some(1),
                time_type: "EXACT".to_string(),
                time_str: Some("12:00:00".to_string()),
                location_name: Some("London, UK".to_string()),
                timezone: Some("Europe/London".to_string()),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: None,
                ..Default::default()
            }),
            include_notes: true,
            include_zr: true,
            frame_index: 0,
            theme_id: Some("mystical".to_string()),
            output_path: tmp_png.to_string_lossy().to_string(),
        };
        match execute_command_core(&render_cmd) {
            CommandResult::QrPngExported { path, theme_id, .. } => {
                assert_eq!(theme_id, "mystical");
                let decoded = crate::share::decode_qr_image_file(&path).unwrap();
                assert!(!decoded.is_empty());
                let _ = std::fs::remove_file(&path);
            }
            other => panic!("Expected QrPngExported, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetCastStageState").unwrap()) {
            CommandResult::CastStage { state } => {
                assert!(!state.view_mode.is_empty());
            }
            other => panic!("Expected CastStage, got {other:?}"),
        }
        match execute_command_core(
            &parse_intent_string("ApplyCastRemoteAction(\"set_mode\", view_mode=\"acg_globe\")").unwrap(),
        ) {
            CommandResult::CastStage { state } => assert_eq!(state.view_mode, "acg_globe"),
            other => panic!("Expected CastStage after set_mode, got {other:?}"),
        }
        let tmp_bundle =
            std::env::temp_dir().join(format!("parabola_intent_bundle_{}.parabola", std::process::id()));
        let exp_bundle = Command::ExportShareBundleFile {
            case_id: None,
            chart_id: None,
            chart: Some(crate::cases::CaseChartInput {
                id: None,
                label: "Bundle Intent Chart".to_string(),
                role: "natal".to_string(),
                pronouns: None,
                year: 1990,
                month: Some(4),
                day: Some(2),
                time_type: "EXACT".to_string(),
                time_str: Some("10:00:00".to_string()),
                location_name: Some("London, UK".to_string()),
                timezone: Some("Europe/London".to_string()),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: None,
                ..Default::default()
            }),
            include_notes: true,
            include_zr: true,
            include_photos: true,
            output_path: tmp_bundle.to_string_lossy().to_string(),
        };
        match execute_command_core(&exp_bundle) {
            CommandResult::ShareBundleExported { path, title, .. } => {
                assert_eq!(title, "Bundle Intent Chart");
                match execute_command_core(
                    &parse_intent_string(&format!("InspectShareBundleFile(\"{path}\")")).unwrap(),
                ) {
                    CommandResult::ShareInspection {
                        inspection: crate::share::ShareInspection::Ready { title: t2, .. },
                    } => assert_eq!(t2, "Bundle Intent Chart"),
                    other => panic!("Expected Ready ShareInspection for bundle, got {other:?}"),
                }
                let _ = std::fs::remove_file(&path);
            }
            other => panic!("Expected ShareBundleExported, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetEphemerisStatus").unwrap()) {
            CommandResult::EphemerisStatus { status } => {
                assert!(status.loaded);
                assert_eq!(status.profile, "full");
                assert_eq!(status.start_year, -13000);
                assert_eq!(status.end_year, 17000);
                assert_eq!(status.entry_count, 10);
                assert!(
                    status.size_bytes < 1100 * 1024 * 1024,
                    "Expected core DE441 + ast300 blob < 1100 MiB, got {}",
                    status.size_bytes
                );
            }
            other => panic!("Expected EphemerisStatus, got {other:?}"),
        }
        match execute_command_core(
            &parse_intent_string("MountEphemerisBlob(\"/nonexistent/missing_ephe_blob.bin\")")
                .unwrap(),
        ) {
            CommandResult::Error { .. } => {}
            other => panic!("Expected Error for nonexistent ephemeris blob, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetSupportLinks").unwrap()) {
            CommandResult::SupportLinks { links } => {
                assert!(links.len() >= 6);
                assert!(links.iter().any(|l| l.id == "patreon"));
                assert!(links.iter().any(|l| l.id == "kofi"));
                assert!(links.iter().any(|l| l.id == "strike"));
                assert!(links.iter().any(|l| l.id == "cashapp" && l.handle == "$horrorpunkwizard"));
                assert!(links.iter().any(|l| l.id == "github_sponsors"));
                assert!(links.iter().any(|l| l.id == "x_social" && l.handle == "@deptoftheunseen"));
            }
            other => panic!("Expected SupportLinks for GetSupportLinks, got {other:?}"),
        }
        match execute_command_core(
            &parse_intent_string("EncodeTextQr(\"http://192.168.1.42:8080/\")").unwrap(),
        ) {
            CommandResult::TextQr { frame } => {
                assert_eq!(frame.uri, "http://192.168.1.42:8080/");
                assert!(frame.size >= 21);
                assert_eq!(frame.rows.len(), frame.size);
            }
            other => panic!("Expected TextQr for EncodeTextQr, got {other:?}"),
        }
    }

    #[test]
    fn sidereal_config_resolves_preset_id_ayanamsha_to_the_named_kind() {
        use laminar_one::sidereal::{Ayanamsha, SiderealConfig};
        let with = |aya: &str| -> Result<SiderealConfig, serde_json::Error> {
            let mut v = serde_json::to_value(SiderealConfig::default()).unwrap();
            v["ayanamsha"] = serde_json::from_str(aya).unwrap();
            serde_json::from_value(v)
        };
        let cfg = with(r#"{"kind":"presetId","params":27}"#).unwrap();
        assert_eq!(cfg.ayanamsha, Ayanamsha::TrueChitrapaksha);
        assert_eq!(cfg.ayanamsha.preset_id(), 27);
        // 8 is J.N. Bhasin, which has no named kind: it stays a preset id.
        assert_eq!(with(r#"{"kind":"presetId","params":8}"#).unwrap().ayanamsha, Ayanamsha::PresetId(8));
        assert!(with(r#"{"kind":"presetId","params":99}"#).is_err());
        assert_eq!(with(r#"{"kind":"lahiri"}"#).unwrap().ayanamsha, Ayanamsha::Lahiri);
    }

    #[test]
    fn executes_advanced_sidereal_intents_and_enforces_strict_errors() {
        use laminar_one::sidereal::{
            Ayanamsha, NutationModel, PrecessionModel, ReferenceFrame, SiderealConfig,
            SiderealPreset,
        };

        // 1. Dynamic Sidereal Catalog discovery
        match execute_command_core(&parse_intent_string("GetSiderealCatalog").unwrap()) {
            CommandResult::SiderealCatalog {
                presets,
                ayanamshas,
                precession_models,
                nutation_models,
                reference_frames,
                projection_methods,
                stellar_anchors,
                ..
            } => {
                assert!(presets.len() >= 8);
                assert!(ayanamshas.len() >= 25);
                assert!(precession_models.len() >= 5);
                assert!(nutation_models.len() >= 4);
                assert!(reference_frames.len() >= 7);
                assert!(projection_methods.len() >= 5);
                assert!(stellar_anchors.len() >= 8);
            }
            other => panic!("Expected SiderealCatalog, got {other:?}"),
        }

        // 2. Inspect ayanamsha + CompareSiderealConfigs with sweep curves
        match execute_command_core(
            &parse_intent_string("InspectSiderealAyanamsha(\"true_citra\", 2451545.0)").unwrap(),
        ) {
            CommandResult::SiderealAyanamshaInspection {
                ayanamsha_deg,
                diagnostics,
                ..
            } => {
                assert!((ayanamsha_deg - 23.85).abs() < 0.25);
                assert!(diagnostics.reproducibility_fingerprint.starts_with("L1SID-v1-"));
            }
            other => panic!("Expected SiderealAyanamshaInspection, got {other:?}"),
        }

        match execute_command_core(
            &parse_intent_string(
                "CompareSiderealConfigs(2451545.0, \"lahiri,fagan,invariable\", 1900, 2100)",
            )
            .unwrap(),
        ) {
            CommandResult::SiderealComparison {
                configs,
                body_rows,
                ayanamsha_drift_series,
                ..
            } => {
                assert_eq!(configs.len(), 3);
                assert!(!body_rows.is_empty());
                assert_eq!(body_rows[0].entries.len(), 3);
                assert_eq!(ayanamsha_drift_series.len(), 3);
                assert_eq!(ayanamsha_drift_series[0].years.len(), 46);
            }
            other => panic!("Expected SiderealComparison, got {other:?}"),
        }

        // 3. Full chart analysis with ModernIau2006A propagates Nakshatra + fingerprint + coherent Whole-Sign houses
        let cfg = SiderealConfig::from_preset(SiderealPreset::ModernIau2006A, Ayanamsha::Lahiri);
        match execute_command_core(&Command::GetChartAnalysis {
            jd_ut: 2451545.0,
            lat: 38.84622,
            lon: -77.30637,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            body_ids: vec![],
            sidereal_config: Some(cfg.clone()),
            options: None,
        }) {
            CommandResult::ChartAnalysis { analysis } => {
                assert!(analysis.reproducibility_fingerprint.as_deref().unwrap_or("").starts_with("L1SID-v1-"));
                assert!(analysis.sidereal_diagnostics.is_some());
                assert!(analysis.planets.iter().all(|p| p.nakshatra.is_some() && p.nakshatra_pada.is_some()));
                // Whole sign house cusps must start at 0° of Ascendant sign
                let expected_h1 = (analysis.asc / 30.0).floor() * 30.0;
                assert!((analysis.cusps[1] - expected_h1).abs() < 1e-6);
            }
            other => panic!("Expected ChartAnalysis with sidereal_config, got {other:?}"),
        }

        // 4. Strict error enforcement: LegacyIau1976 + Iau2000A must FAIL explicitly, never silently fallback!
        let mut incompatible = cfg.clone();
        incompatible.precession = PrecessionModel::LegacyIau1976;
        incompatible.nutation = NutationModel::Iau2000A;
        match execute_command_core(&Command::GetChartAnalysis {
            jd_ut: 2451545.0,
            lat: 38.84622,
            lon: -77.30637,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            body_ids: vec![],
            sidereal_config: Some(incompatible),
            options: None,
        }) {
            CommandResult::Error { reason } => {
                assert!(reason.contains("Incompatible") || reason.contains("1976"));
            }
            other => panic!("Expected Error on incompatible model combination, got {other:?}"),
        }

        // 5. Out-of-bounds epoch without allow_extrapolated_epochs fails explicitly
        let mut laskar = SiderealConfig::from_preset(SiderealPreset::LegacyDefault, Ayanamsha::Lahiri);
        laskar.precession = PrecessionModel::Laskar1986;
        laskar.frame = ReferenceFrame::EclipticOfDate;
        match execute_command_core(&Command::GetSiderealDiagnostics {
            jd_ut: laminar_one::sidereal::JulianDate::from_julian_year(50_000.0).to_f64(),
            config: laskar,
        }) {
            CommandResult::Error { reason } => {
                assert!(reason.contains("Unsupported") || reason.contains("bounds") || reason.contains("Laskar"));
            }
            other => panic!("Expected UnsupportedEpoch Error for Laskar1986 at +50k CE, got {other:?}"),
        }
    }

    #[test]
    fn executes_media_capabilities_and_session_error_handling_via_intent_bus() {
        match execute_command_core(&parse_intent_string("ProbeMediaCapabilities").unwrap()) {
            CommandResult::MediaCapabilities { report } => {
                assert!(report.release_bundle_path.ends_with("flutter_ui"));
            }
            other => panic!("Expected MediaCapabilities, got {other:?}"),
        }

        match execute_command_core(&Command::StepMediaClock {
            session_id: "nonexistent_session".to_string(),
            frames: 1,
        }) {
            CommandResult::Error { reason } => assert!(reason.contains("not found")),
            other => panic!("Expected missing session Error, got {other:?}"),
        }
    }

    #[test]
    fn parses_and_routes_chart_photo_commands() {
        let json: Command = serde_json::from_str(
            r#"{"SetChartPhoto":{"case_id":"c","chart_id":"n","media_id":"media_1","alt_text":"Ada"}}"#,
        )
        .unwrap();
        assert!(matches!(json, Command::SetChartPhoto { media_id: Some(ref m), .. } if m == "media_1"));
        let clear: Command =
            serde_json::from_str(r#"{"SetChartPhoto":{"case_id":"c","chart_id":"n"}}"#).unwrap();
        assert!(matches!(clear, Command::SetChartPhoto { media_id: None, .. }));
        assert!(matches!(
            parse_intent_string("ImportChartPhoto(case_id=\"c\", chart_id=\"n\", source_path=\"/x.png\")").unwrap(),
            Command::ImportChartPhoto { ref source_path, .. } if source_path == "/x.png"
        ));
        match execute_command_core(&Command::SetChartPhoto {
            case_id: "no_such_case_photo".to_string(),
            chart_id: "n".to_string(),
            media_id: Some("media_1".to_string()),
            alt_text: String::new(),
        }) {
            CommandResult::Error { reason } => assert!(reason.contains("not found")),
            other => panic!("Expected Error, got {other:?}"),
        }
    }

    #[test]
    fn executes_pattern_search_alerts_and_knowledgebase_via_intent_bus() {
        match execute_command_core(&parse_intent_string("GetKnowledgeArticle(\"kb://transits/saturn-return\")").unwrap()) {
            CommandResult::KnowledgeArticleResult { article } => {
                assert_eq!(article.slug, "kb://transits/saturn-return");
                assert!(article.deep_link_uri.starts_with("parabola://v1/knowledge/"));
            }
            other => panic!("Expected KnowledgeArticleResult, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetYearOfLife(29)").unwrap()) {
            CommandResult::KnowledgeArticleResult { article } => {
                assert_eq!(article.slug, "kb://years/age-29");
                assert!(article.title.contains("6th House Profection"));
                assert!(article.subtitle.contains("Mercury–Sun -> Mercury–Venus"));
                assert!(article.subtitle.contains("Jupiter–Moon"));
                assert!(article.subtitle.contains("Saturn Return"));
            }
            other => panic!("Expected KnowledgeArticleResult for GetYearOfLife(29), got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetYearOfLife(150)").unwrap()) {
            CommandResult::Error { reason } => {
                assert!(reason.contains("out of supported range"));
            }
            other => panic!("Expected Error for out-of-range age, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetSabianSymbol(134.5)").unwrap()) {
            CommandResult::SabianSymbolResult { symbol } => {
                assert_eq!(symbol.index, 135);
                assert_eq!(symbol.label, "15° Leo");
                assert_eq!(symbol.polarity_label, "15° Aquarius");
            }
            other => panic!("Expected SabianSymbolResult for GetSabianSymbol(134.5), got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetSabianSymbol(\"1° Aries\")").unwrap()) {
            CommandResult::SabianSymbolResult { symbol } => {
                assert_eq!(symbol.index, 1);
                assert_eq!(symbol.slug, "kb://sabian/aries-1");
            }
            other => panic!("Expected SabianSymbolResult for 1° Aries ref, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetSabianSymbol(\"Leo\", 15)").unwrap()) {
            CommandResult::SabianSymbolResult { symbol } => {
                assert_eq!(symbol.index, 135);
            }
            other => panic!("Expected SabianSymbolResult for (Leo, 15), got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("ListSabianSymbols(\"Scorpio\")").unwrap()) {
            CommandResult::SabianSymbolsListed { symbols } => {
                assert_eq!(symbols.len(), 30);
                assert_eq!(symbols[0].label, "1° Scorpio");
            }
            other => panic!("Expected SabianSymbolsListed, got {other:?}"),
        }

        match execute_command_core(
            &parse_intent_string("GetChartSabianSymbols(2451545.0, 51.5074, -0.1278, \"W\")").unwrap(),
        ) {
            CommandResult::ChartSabianSymbolsResult { placements, .. } => {
                assert!(placements.len() >= 12);
                assert!(placements.iter().any(|p| p.point_name == "Sun"));
                assert!(placements.iter().any(|p| p.point_name == "Ascendant"));
                assert!(placements.iter().any(|p| p.point_name == "Midheaven"));
                for angle in ["Descendant", "IC", "Vertex"] {
                    assert!(placements.iter().any(|p| p.point_name == angle), "missing {angle}");
                }
                assert!(placements.iter().any(|p| p.point_name == "Lot of Fortune"));
            }
            other => panic!("Expected ChartSabianSymbolsResult, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetPlanetaryPhenomena(2461213.0, 0)").unwrap()) {
            CommandResult::PlanetaryPhenomenaResult { items, .. } => {
                assert_eq!(items.len(), 1);
                assert_eq!(items[0].north_season.as_deref(), Some("Earth N. Summer"));
            }
            other => panic!("Expected PlanetaryPhenomenaResult, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("ReadLibraryBook(\"ptolemy_tetrabiblos\", 0, 500, \"Saturn\")").unwrap()) {
            CommandResult::LibraryBookExcerpt { excerpt } => {
                assert!(excerpt.available);
                assert!(!excerpt.text.is_empty());
            }
            other => panic!("Expected LibraryBookExcerpt, got {other:?}"),
        }

        let tmp_book = std::env::temp_dir().join(format!(
            "parabola_intent_book_export_{}.html",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let export_cmd = format!(
            "ExportLibraryBook(\"surya_siddhanta_1860\", \"html\", \"{}\")",
            tmp_book.display()
        );
        match execute_command_core(&parse_intent_string(&export_cmd).unwrap()) {
            CommandResult::LibraryBookExported { export } => {
                assert_eq!(export.format, "html");
                assert_eq!(export.mime_type, "text/html");
                assert!(export.size_bytes > 50_000);
            }
            other => panic!("Expected LibraryBookExported, got {other:?}"),
        }
        let _ = std::fs::remove_file(&tmp_book);

        let preset_q = match execute_command_core(
            &parse_intent_string("BuildPresetPatternQuery(\"great_conjunction\")").unwrap(),
        ) {
            CommandResult::PresetPatternQuery { mut query } => {
                query.max_results = 4;
                query
            }
            other => panic!("Expected PresetPatternQuery, got {other:?}"),
        };

        match execute_command_core(&Command::FindCelestialPatterns { query: preset_q }) {
            CommandResult::CelestialPatternSearch { result } => {
                assert!(result.full_de441_all_time);
                assert!(!result.matches.is_empty());
            }
            other => panic!("Expected CelestialPatternSearch, got {other:?}"),
        }
    }

    #[test]
    fn executes_themes_accessibility_and_planetarium_facts_via_intent_bus() {
        match execute_command_core(&parse_intent_string("GetUiPreferences").unwrap()) {
            CommandResult::UiPreferences { preferences } => {
                assert!(preferences.themes.len() >= 5);
                assert!(preferences.themes.iter().any(|t| t.id == "colorblind_okabe_ito"));
            }
            other => panic!("Expected UiPreferences, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("NarrateChart(2451545.0, 51.4779, -0.0015, \"W\", \"J2000\")").unwrap()) {
            CommandResult::ChartNarration { narration } => {
                assert!(narration.has_houses);
                assert!(narration.full_spoken_script.contains("o'clock on the wheel"));
            }
            other => panic!("Expected ChartNarration, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("GetPlanetariumBodyFacts(\"Jupiter\")").unwrap()) {
            CommandResult::PlanetariumBodyFactsResult { facts } => {
                assert_eq!(facts.symbol, "♃");
                assert_eq!(facts.kb_slug, "kb://planetarium/bodies/jupiter");
            }
            other => panic!("Expected PlanetariumBodyFactsResult, got {other:?}"),
        }
    }

    #[test]
    fn executes_vault_backup_dsl_and_inspect_via_intent_bus() {
        let tmp = std::env::temp_dir().join(format!("parabola_intent_bak_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        let vault = tmp.join("vault");
        let backups_dir = tmp.join("exports");
        std::fs::create_dir_all(vault.join("cases/sample")).unwrap();
        std::fs::create_dir_all(&backups_dir).unwrap();
        std::fs::write(
            vault.join("cases/sample/case.toml"),
            "id = \"sample\"\ntitle = \"Intent Backup Case\"\ncategory = \"person\"\ncreated_utc = \"2026-01-01T00:00:00Z\"\nupdated_utc = \"2026-01-01T00:00:00Z\"\n",
        )
        .unwrap();

        let archive_path = backups_dir.join("intent_test.parabola-backup");
        let created = crate::backup::create_vault_backup_in_root(
            &vault,
            Some(archive_path.to_str().unwrap()),
            Some("Intent Test"),
            Some(true),
            Some("manual_file"),
        )
        .unwrap();

        assert!(matches!(
            parse_intent_string("GetBackupStatus").unwrap(),
            Command::GetBackupStatus
        ));
        assert!(matches!(
            parse_intent_string("CreateVaultBackup(path=\"a.parabola-backup\", label=\"Test\", include_media=false)").unwrap(),
            Command::CreateVaultBackup { include_media: Some(false), .. }
        ));
        assert!(matches!(
            parse_intent_string("RestoreVaultBackup(\"a.parabola-backup\", \"replace\")").unwrap(),
            Command::RestoreVaultBackup { mode: Some(ref m), .. } if m == "replace"
        ));
        assert!(matches!(
            parse_intent_string("SyncCloudFolderBackup(\"/tmp/icloud\", \"icloud\", true)").unwrap(),
            Command::SyncCloudFolderBackup { include_media: Some(true), .. }
        ));

        let inspect_cmd = parse_intent_string(&format!(
            "InspectVaultBackup(\"{}\")",
            archive_path.to_string_lossy()
        ))
        .unwrap();
        match execute_command_core(&inspect_cmd) {
            CommandResult::BackupInspectionResult { inspection } => {
                assert!(inspection.verified);
                assert_eq!(inspection.summary.hash8, created.hash8);
                assert_eq!(inspection.case_titles, vec!["Intent Backup Case"]);
            }
            other => panic!("Expected BackupInspectionResult, got {other:?}"),
        }

        let list_cmd = parse_intent_string(&format!(
            "ListLocalBackups(\"{}\")",
            backups_dir.to_string_lossy()
        ))
        .unwrap();
        match execute_command_core(&list_cmd) {
            CommandResult::BackupListResult { backups } => {
                assert_eq!(backups.len(), 1);
                assert_eq!(backups[0].file_name, "intent_test.parabola-backup");
            }
            other => panic!("Expected BackupListResult, got {other:?}"),
        }

        let del_cmd = parse_intent_string(&format!(
            "DeleteLocalBackup(\"{}\")",
            archive_path.to_string_lossy()
        ))
        .unwrap();
        // Deletes are confined to the vault's backup folders; deleting inside
        // them is covered in parabola-store's backup tests.
        match execute_command_core(&del_cmd) {
            CommandResult::Error { reason } => assert!(reason.contains("outside the backup folders"), "{reason}"),
            other => panic!("Expected a refusal, got {other:?}"),
        }
        assert!(archive_path.exists(), "a refused delete must leave the file");

        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn executes_timeline_scrubber_and_auto_generators_via_intent_bus() {
        match execute_command_core(&parse_intent_string("ParseTimelineDate(\"J2000\")").unwrap()) {
            CommandResult::TimelineDateParsed { jd_ut, display_utc } => {
                assert!((jd_ut - 2451545.0).abs() < 1e-6);
                assert!(display_utc.contains("2000-01-01"));
            }
            other => panic!("Expected TimelineDateParsed, got {other:?}"),
        }

        match execute_command_core(
            &parse_intent_string("BuildTimelineManifest(\"2020-01-01\", \"2030-01-01\", false)")
                .unwrap(),
        ) {
            CommandResult::TimelineManifestResult { manifest } => {
                assert_eq!(manifest.keyframes.len(), 129);
                assert!(!manifest.chapters.is_empty());
                assert!(!manifest.spec.has_location);
            }
            other => panic!("Expected TimelineManifestResult, got {other:?}"),
        }

        match execute_command_core(
            &parse_intent_string("EvaluateTimelineFrame(2451545.0, true, 51.5074, -0.1278)").unwrap(),
        ) {
            CommandResult::TimelineFrameResult { frame } => {
                assert!(frame.has_houses);
                assert_eq!(frame.cusps.len(), 13);
            }
            other => panic!("Expected TimelineFrameResult, got {other:?}"),
        }

        match execute_command_core(
            &parse_intent_string("GenerateAutoTimeline(\"lunation_window\")").unwrap(),
        ) {
            CommandResult::TimelineManifestResult { manifest } => {
                assert!(manifest.span_days >= 29.0 && manifest.span_days <= 31.0);
                assert!(!manifest.chapters.is_empty());
            }
            other => panic!("Expected TimelineManifestResult, got {other:?}"),
        }
    }

    #[test]
    fn executes_wind_chart_by_angle_via_intent_bus() {
        match execute_command_core(
            &parse_intent_string("WindChartByAngle(2461041.5, 1, 90.0, true, 51.4779, -0.0015, \"P\")")
                .unwrap(),
        ) {
            CommandResult::WoundChart { result } => {
                assert_eq!(result.planet_id, 1);
                assert!(result.exact_finger_locked);
                assert!(result.analysis.jd_ut > 2461045.0);
                assert_eq!(result.analysis.cusps.len(), 13);
            }
            other => panic!("Expected WoundChart, got {other:?}"),
        }
    }

    #[test]
    fn executes_build_transit_ring_via_intent_bus() {
        match execute_command_core(
            &parse_intent_string(
                "BuildTransitRing(2449884.0, 2461041.5, true, 51.5074, -0.1278, \"W\", \"Wound Ring\")",
            )
            .unwrap(),
        ) {
            CommandResult::TransitRingBuilt { result } => {
                assert_eq!(result.ring_label, "Wound Ring");
                assert!(result.has_houses);
                assert_eq!(result.base_analysis.cusps.len(), 13);
                assert!(!result.transit_analysis.planets.is_empty());
                assert!(!result.transit_in_base_houses.is_empty());
            }
            other => panic!("Expected TransitRingBuilt, got {other:?}"),
        }
    }

    #[test]
    fn executes_sticker_and_cast_stage_intents() {
        match execute_command_core(&parse_intent_string("ListStickerTemplates").unwrap()) {
            CommandResult::StickerTemplatesListed { templates } => {
                assert_eq!(templates.len(), 16);
            }
            other => panic!("Expected StickerTemplatesListed, got {other:?}"),
        }

        match execute_command_core(
            &parse_intent_string("RenderAstroSticker(\"big_three_badge\", 2451545.0)").unwrap(),
        ) {
            CommandResult::StickerRendered { payload } => {
                assert_eq!(payload.template, "big_three_badge");
                assert_eq!(payload.width, 512);
                assert!(payload.deep_link_uri.starts_with("parabola://v1/sticker?"));
                assert!(!payload.png_base64.is_empty());
            }
            other => panic!("Expected StickerRendered, got {other:?}"),
        }

        match execute_command_core(&parse_intent_string("RenderCastStagePng(640, 360)").unwrap()) {
            CommandResult::CastStagePngRendered {
                width,
                height,
                png_base64,
                blake3_hex,
            } => {
                assert_eq!(width, 640);
                assert_eq!(height, 360);
                assert_eq!(blake3_hex.len(), 64);
                let png = crate::codec::decode_base64_standard(&png_base64).unwrap();
                assert!(png.starts_with(b"\x89PNG\r\n\x1a\n"));
            }
            other => panic!("Expected CastStagePngRendered, got {other:?}"),
        }
    }

    #[test]
    fn parses_and_executes_set_developer_options_intent() {
        let cmd_true = parse_intent_string("SetDeveloperOptions(true)").unwrap();
        assert_eq!(cmd_true, Command::SetDeveloperOptions { enabled: true });

        let json_cmd: Command =
            serde_json::from_str(r#"{"SetDeveloperOptions":{"enabled":false}}"#).unwrap();
        assert_eq!(json_cmd, Command::SetDeveloperOptions { enabled: false });

        let cases_dir = crate::cases::resolve_vault_cases_dir();
        let vault_root = cases_dir
            .parent()
            .unwrap_or_else(|| std::path::Path::new("PARABOLA_VAULT"));
        let pref_path = vault_root.join("ui_preferences.json");
        let prev_raw = std::fs::read_to_string(&pref_path).ok();

        match execute_command_core(&cmd_true) {
            CommandResult::UiPreferences { preferences } => {
                assert!(preferences.developer.developer_options_enabled);
                assert!(preferences.feature_gates.developer_tools_enabled);
                assert!(!preferences.feature_gates.casting_enabled);
                assert!(preferences.feature_gates.knowledge_library_enabled);
            }
            other => panic!("Expected UiPreferences, got {other:?}"),
        }

        if let Some(prev) = prev_raw {
            let _ = std::fs::write(&pref_path, prev);
        } else {
            let _ = std::fs::remove_file(&pref_path);
        }
    }

    #[test]
    fn parses_and_executes_kb_lenses_contrib_and_wallpaper_intents() {
        let cmd_list =
            parse_intent_string(r#"ListKnowledgeArticles("bodies", "saturn", "vedic,astronomy", "")"#)
                .unwrap();
        assert_eq!(
            cmd_list,
            Command::ListKnowledgeArticles {
                category: Some("bodies".to_string()),
                search: Some("saturn".to_string()),
                lenses: Some(vec!["vedic".to_string(), "astronomy".to_string()]),
                tag: Some(String::new()),
                lang: None,
            }
        );

        let cmd_lenses = parse_intent_string("ListTraditionLenses").unwrap();
        assert_eq!(cmd_lenses, Command::ListTraditionLenses);
        match execute_command_core(&cmd_lenses) {
            CommandResult::TraditionLensesListed { lenses, preferences } => {
                assert!(lenses.iter().any(|l| l.id == "astronomy"));
                assert!(lenses.iter().any(|l| l.id == "hellenistic"));
                assert!(lenses.iter().any(|l| l.id == "vedic"));
                assert!(lenses.iter().any(|l| l.id == "uranian"));
                assert!(!preferences.enabled_lenses.is_empty());
            }
            other => panic!("Expected TraditionLensesListed, got {other:?}"),
        }

        let cmd_wp =
            parse_intent_string(r#"SetChartAppearance("galactic_center", true, 16.0, 0.58, 0.4)"#)
                .unwrap();
        match cmd_wp {
            Command::SetChartAppearance { appearance } => {
                assert_eq!(appearance.wallpaper_kind, "preset");
                assert_eq!(appearance.wallpaper_preset_id, "galactic_center");
                assert!(appearance.wheel_frosted_glass);
                assert!((appearance.wheel_blur_sigma - 16.0).abs() < 1e-6);
            }
            other => panic!("Expected SetChartAppearance, got {other:?}"),
        }

        let json_add: Command = serde_json::from_str(
            r#"{"UpsertUserKnowledgeArticle":{"article":{"title":"My Study","body":"Custom note","traditions":["modern"],"tags":["study"]}}}"#,
        )
        .unwrap();
        assert!(matches!(
            json_add,
            Command::UpsertUserKnowledgeArticle { .. }
        ));

        assert_eq!(parse_intent_string("ListTrash").unwrap(), Command::ListTrash);
        assert_eq!(
            parse_intent_string(r#"RestoreTrashItem("20261120T000000Z_case_demo_001")"#).unwrap(),
            Command::RestoreTrashItem {
                trash_id: "20261120T000000Z_case_demo_001".to_string()
            }
        );
        assert_eq!(
            parse_intent_string(r#"PurgeTrashItem("20261120T000000Z_chart_a_001")"#).unwrap(),
            Command::PurgeTrashItem {
                trash_id: "20261120T000000Z_chart_a_001".to_string()
            }
        );
        assert_eq!(
            parse_intent_string("EmptyTrash").unwrap(),
            Command::EmptyTrash
        );
        assert_eq!(
            parse_intent_string(r#"SetTimelineLenses("transits,zr_spirit,progressions")"#)
                .unwrap(),
            Command::SetTimelineLenses {
                enabled_lenses: vec![
                    "transits".to_string(),
                    "zr_spirit".to_string(),
                    "progressions".to_string(),
                ],
            }
        );

        assert_eq!(
            parse_intent_string("GetDefaultChartSettings").unwrap(),
            Command::GetDefaultChartSettings
        );
        assert_eq!(
            parse_intent_string(r#"ApplyChartSettingsPreset("uranian_cosmobiology")"#).unwrap(),
            Command::ApplyChartSettingsPreset {
                preset_id: "uranian_cosmobiology".to_string()
            }
        );
        assert_eq!(
            parse_intent_string("ResetDefaultChartSettings").unwrap(),
            Command::ResetDefaultChartSettings
        );
        assert_eq!(
            parse_intent_string("GetInvestigatorProfile").unwrap(),
            Command::GetInvestigatorProfile
        );
        assert_eq!(
            parse_intent_string("DismissInvestigatorPrompt").unwrap(),
            Command::DismissInvestigatorPrompt
        );
        assert_eq!(
            parse_intent_string("import.formats").unwrap(),
            Command::ListImportFormats
        );
        match execute_command_core(&parse_intent_string("ListImportFormats").unwrap()) {
            CommandResult::ImportFormatsResult { formats } => {
                assert!(formats.len() >= 10);
            }
            other => panic!("Expected ImportFormatsResult, got {other:?}"),
        }
        match execute_command_core(
            &parse_intent_string(
                r#"ExtractChartsFromText("Ada Lovelace born 1815-12-10 13:00 in London, UK")"#,
            )
            .unwrap(),
        ) {
            CommandResult::ImportPreviewResult { batch } => {
                assert_eq!(batch.entries.len(), 1);
                assert_eq!(batch.entries[0].year, 1815);
            }
            other => panic!("Expected ImportPreviewResult, got {other:?}"),
        }
        assert_eq!(
            parse_intent_string(r#"recon.launch(case_id="case_1", chart_id="c1")"#).unwrap(),
            Command::LaunchParabolaGui {
                case_id: Some("case_1".to_string()),
                chart_id: Some("c1".to_string()),
                deep_link_uri: None,
            }
        );
        let save_cmd = serde_json::json!({
            "SaveReconDossier": {
                "dossier": {
                    "title": "Browser Case",
                    "category": "person",
                    "charts": []
                }
            }
        });
        assert!(matches!(
            parse_ipc_text_intent(&save_cmd.to_string()).unwrap(),
            Intent::Command(Command::SaveReconDossier { .. })
        ));

        assert_eq!(
            parse_intent_string("GetWorkspacePreferences").unwrap(),
            Command::GetWorkspacePreferences
        );
        assert_eq!(
            parse_intent_string("ToggleMultiTab(true)").unwrap(),
            Command::ToggleMultiTab { enabled: true }
        );
        assert_eq!(
            parse_intent_string("ToggleMultiWindow(false)").unwrap(),
            Command::ToggleMultiWindow { enabled: false }
        );
        assert_eq!(
            parse_intent_string(r#"OpenWorkspaceWindow(route="/planetarium", title="Sky")"#)
                .unwrap(),
            Command::OpenWorkspaceWindow {
                route: Some("/planetarium".to_string()),
                case_id: None,
                chart_id: None,
                deep_link: None,
                title: Some("Sky".to_string()),
                args_json: None,
            }
        );
        let sess_cmd = serde_json::json!({
            "SaveWorkspaceSession": {
                "tabs": [{
                    "id": "tab_1",
                    "kind": "chart",
                    "title": "Natal",
                    "route": "/chart_view",
                    "argsJson": "{}",
                    "pinned": true,
                    "linkedTime": true
                }],
                "activeTabIndex": 0
            }
        });
        assert!(matches!(
            parse_ipc_text_intent(&sess_cmd.to_string()).unwrap(),
            Intent::Command(Command::SaveWorkspaceSession { active_tab_index: 0, .. })
        ));
        assert_eq!(
            parse_intent_string("GetUserLocation").unwrap(),
            Command::GetUserLocation
        );
        assert_eq!(
            parse_intent_string(r#"DetectUserLocation(lat=40.71, lon=-74.01, timezone_hint="America/New_York")"#).unwrap(),
            Command::DetectUserLocation {
                lat: Some(40.71),
                lon: Some(-74.01),
                timezone_hint: Some("America/New_York".to_string()),
                source: None,
                persist: true,
            }
        );

        assert_eq!(
            parse_intent_string(r#"ListArabicPartsCatalog(query="Fortune", category="Core", traditional_only=true)"#).unwrap(),
            Command::ListArabicPartsCatalog {
                query: Some("Fortune".to_string()),
                category: Some("Core".to_string()),
                traditional_only: true,
            }
        );
        assert_eq!(
            parse_intent_string(r#"GetArabicParts(2451545.0, 40.7128, -74.006, "W", null, "Fortune", "all", true, "day_night", "part_of_fortune;part_of_spirit")"#).unwrap(),
            Command::GetArabicParts {
                jd_ut: 2451545.0,
                lat: 40.7128,
                lon: -74.006,
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                query: Some("Fortune".to_string()),
                category: Some("all".to_string()),
                traditional_only: true,
                lot_polarity_mode: Some("day_night".to_string()),
                include_ids: vec!["part_of_fortune".to_string(), "part_of_spirit".to_string()],
                body_ids: vec![],
                sidereal_config: None,
                options: None,
            }
        );
        assert_eq!(
            parse_intent_string(r#"ListFixedStarsCatalog(catalog="royal_4")"#).unwrap(),
            Command::ListFixedStarsCatalog {
                catalog: Some("royal_4".to_string()),
            }
        );
        assert_eq!(
            parse_intent_string(r#"GetFixedStars(2451545.0, 40.7128, -74.006, "W", null, "behenian_15", 1.5, true, 3.0, "regulus;spica")"#).unwrap(),
            Command::GetFixedStars {
                jd_ut: 2451545.0,
                lat: 40.7128,
                lon: -74.006,
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                catalog: Some("behenian_15".to_string()),
                orb_deg: Some(1.5),
                conjunctions_only: Some(true),
                max_magnitude: Some(3.0),
                pinned_ids: vec!["regulus".to_string(), "spica".to_string()],
                body_ids: vec![],
                sidereal_config: None,
                options: None,
            }
        );

        let ap_cat = execute_command_core(&Command::ListArabicPartsCatalog {
            query: Some("Fortune".to_string()),
            category: None,
            traditional_only: true,
        });
        assert!(matches!(ap_cat, CommandResult::ArabicPartsCatalogResult { parts } if !parts.is_empty()));

        let ap_res = execute_command_core(&Command::GetArabicParts {
            jd_ut: 2451545.0,
            lat: 40.7128,
            lon: -74.006,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            query: Some("Fortune".to_string()),
            category: None,
            traditional_only: true,
            lot_polarity_mode: None,
            include_ids: vec![],
            body_ids: vec![],
            sidereal_config: None,
            options: None,
        });
        assert!(matches!(ap_res, CommandResult::ArabicPartsResult { result } if !result.parts.is_empty()));

        let fs_cat = execute_command_core(&Command::ListFixedStarsCatalog {
            catalog: Some("royal_4".to_string()),
        });
        assert!(matches!(fs_cat, CommandResult::FixedStarsCatalogResult { stars } if stars.len() == 4));

        let fs_res = execute_command_core(&Command::GetFixedStars {
            jd_ut: 2451545.0,
            lat: 40.7128,
            lon: -74.006,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            catalog: Some("behenian_15".to_string()),
            orb_deg: Some(1.5),
            conjunctions_only: Some(false),
            max_magnitude: None,
            pinned_ids: vec![],
            body_ids: vec![],
            sidereal_config: None,
            options: None,
        });
        assert!(matches!(fs_res, CommandResult::FixedStarsResult { result } if result.stars.len() == 15));

        assert_eq!(
            parse_intent_string(r#"GetAsteroidCatalog(tier="goddess_4", limit=4)"#).unwrap(),
            Command::GetAsteroidCatalog {
                tier: Some("goddess_4".to_string()),
                query: None,
                orbit_class: None,
                limit: Some(4),
            }
        );
        let ast_cat = execute_command_core(&Command::GetAsteroidCatalog {
            tier: Some("all_300".to_string()),
            query: None,
            orbit_class: None,
            limit: Some(300),
        });
        assert!(matches!(ast_cat, CommandResult::AsteroidCatalogResult { asteroids, total_count } if asteroids.len() == 300 && total_count >= 300), "the full MPCORB catalogue counts when installed");

        let ast_pos = execute_command_core(&Command::ComputeAsteroidPositions {
            jd_ut: 2451545.0,
            lat: 40.7128,
            lon: -74.006,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            tier: Some("goddess_4".to_string()),
            asteroid_ids: vec![],
            orb_deg: Some(2.0),
            conjunctions_only: Some(false),
            pinned_ids: vec![10433],
            body_ids: vec![],
            include_contacts: true,
            sidereal_config: None,
            options: None,
        });
        assert!(matches!(ast_pos, CommandResult::AsteroidPositionsResult { result } if result.asteroids.len() == 5 && result.coverage_available));

        let ast_scan = execute_command_core(&Command::ScanChartAsteroids {
            jd_ut: 2451545.0,
            lat: 40.7128,
            lon: -74.006,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            max_orb_deg: Some(1.0),
            aspect_mode: Some("conjunction".to_string()),
            top_n: Some(10),
            sidereal_config: None,
            options: None,
        });
        assert!(matches!(ast_scan, CommandResult::AsteroidScanResult { result } if result.total_scanned == 300));

        assert_eq!(
            parse_intent_string("GetLicenseInfo").unwrap(),
            Command::GetLicenseInfo
        );
        let lic = execute_command_core(&Command::GetLicenseInfo);
        assert!(matches!(lic, CommandResult::LicenseInfoResult { license } if license.spdx == "Apache-2.0"));

        assert_eq!(
            parse_intent_string("GetVaultSecurityStatus").unwrap(),
            Command::GetVaultSecurityStatus
        );
        assert_eq!(
            parse_intent_string("SetChartAlertSubscription(\"c1\", \"natal\", true, 10)").unwrap(),
            Command::SetChartAlertSubscription {
                case_id: "c1".to_string(),
                chart_id: "natal".to_string(),
                enabled: true,
                lead_days: Some(10),
            }
        );
        assert_eq!(
            parse_intent_string("ExportChartVCard(\"c1\", \"natal\")").unwrap(),
            Command::ExportChartVCard {
                case_id: "c1".to_string(),
                chart_id: "natal".to_string(),
            }
        );
        let enc_json = r#"{"CreateVaultBackup":{"output_path":"x.parabola-backup","encrypt":true,"passphrase":"pw","case_ids":["c1"],"include_preferences":false}}"#;
        let parsed_bk = parse_intent_string(enc_json).unwrap();
        assert!(matches!(
            parsed_bk,
            Command::CreateVaultBackup {
                encrypt: Some(true),
                include_preferences: Some(false),
                ..
            }
        ));

        let script_cmd = parse_intent_string(
            "RunParabolaScript(\"SCAN FROM 2020-01-01 TO 2020-03-01 STEP 2d WHERE aspect(Saturn, Pluto, 0, 2.0)\")",
        )
        .unwrap();
        let CommandResult::ParabolaScriptExecuted { result: sres } =
            execute_command_core(&script_cmd)
        else {
            panic!("Expected ParabolaScriptExecuted");
        };
        assert!(sres.hit_count >= 1);

        assert!(matches!(
            execute_command_core(&Command::GetScriptLanguageGuide),
            CommandResult::ScriptLanguageGuide { .. }
        ));
        assert!(matches!(
            execute_command_core(&Command::ExportDocument {
                artifact_kind: "chart".to_string(),
                format: "html".to_string(),
                case_id: None,
                item_id: None,
                jd_ut: Some(2451545.0),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                hsys: Some("W".to_string()),
                sidereal_ayanamsa: None,
                title: Some("Intent Export Test".to_string()),
                year: None,
                lot_index: None,
                varga_division: Some("D9".to_string()),
                output_path: None,
            }),
            CommandResult::DocumentExported { document } if document.filename.ends_with(".html") && document.text_preview.contains("D9")
        ));

        let CommandResult::ChartAnalysis { analysis: d9_chart } = execute_command_core(
            &parse_intent_string("GetVargaChart(2451545.0, 28.6139, 77.2090, \"W\", 1, \"D9\")").unwrap(),
        ) else {
            panic!("Expected ChartAnalysis for GetVargaChart D9");
        };
        assert_eq!(d9_chart.varga_division.as_deref(), Some("D9"));
        assert_eq!(d9_chart.hsys, "W");
        assert!(d9_chart.varga_meta.as_ref().map(|m| m.divisor) == Some(9));
        assert!(matches!(
            execute_command_core(&Command::LanCreateAuthChallenge),
            CommandResult::LanChallengeCreated { .. }
        ));

        let CommandResult::DashaTimeline { timeline: dtl } = dispatch_intent_traced(
            &parse_intent_string("GetDashaTimeline(2451545.0, \"vimshottari\", 1)").unwrap(),
        ) else {
            panic!("Expected DashaTimeline");
        };
        assert_eq!(dtl.mahadashas.len(), 9);
        assert_eq!(dtl.nakshatra_name, "Swati");

        let first_md = &dtl.mahadashas[0];
        let CommandResult::DashaSubperiods { periods: sub_ads } = dispatch_intent_traced(
            &Command::GetDashaSubperiods {
                system: Some("vimshottari".to_string()),
                year_basis: Some("tropical_365_2422".to_string()),
                birth_jd_ut: 2451545.0,
                parent_lord_index: first_md.lord_index,
                parent_unclipped_start_jd: first_md.unclipped_start_jd,
                parent_end_jd: first_md.end_jd,
                parent_path: first_md.path.clone(),
                child_level: 2,
                reference_jd_ut: Some(2451545.0),
            },
        ) else {
            panic!("Expected DashaSubperiods");
        };
        assert_eq!(sub_ads.len(), first_md.subperiods.len());
    }

    #[test]
    fn dsl_named_args_do_not_bleed_into_omitted_positional_slots_and_unescapes_quotes() {
        let cmd = parse_intent_string("GetDashaTimeline(2451545.0, \"vimshottari\", max_level=3)").unwrap();
        assert_eq!(
            cmd,
            Command::GetDashaTimeline {
                jd_ut: 2451545.0,
                lat: None,
                lon: None,
                hsys: default_hsys_str(),
                system: Some("vimshottari".to_string()),
                year_basis: None,
                seed: None,
                max_level: Some(3),
                span_years: None,
                reference_jd_ut: None,
                sidereal_ayanamsa: None,
                sidereal_config: None,
            }
        );

        let search = parse_intent_string("SearchCities(limit=5, query=\"Fairfax\")").unwrap();
        assert_eq!(
            search,
            Command::SearchCities {
                query: "Fairfax".to_string(),
                limit: 5,
            }
        );

        let script = parse_intent_string(
            "RunParabolaScript \"SCAN FROM 2020-01-01 TO 2020-02-01 STEP 1d\\nWHERE aspect(Sun, Moon, 0)\"",
        )
        .unwrap();
        assert_eq!(
            script,
            Command::RunParabolaScript {
                script: "SCAN FROM 2020-01-01 TO 2020-02-01 STEP 1d\nWHERE aspect(Sun, Moon, 0)".to_string(),
                max_steps: None,
                max_hits: None,
            }
        );
    }
}

fn resolve_import_payload(
    file_path: Option<&str>,
    raw_text: Option<&str>,
    raw_bytes_base64: Option<&str>,
    file_name: Option<&str>,
    format_hint: Option<&str>,
) -> Result<crate::rival_import::ParsedImportBatch, String> {
    if let Some(b64) = raw_bytes_base64.filter(|s| !s.trim().is_empty()) {
        let bytes = crate::rival_import::decode_base64url(b64)
            .ok_or_else(|| "Invalid base64 payload for import".to_string())?;
        return crate::rival_import::parse_import_bytes(&bytes, file_name, format_hint);
    }
    if let Some(txt) = raw_text.filter(|s| !s.trim().is_empty()) {
        return crate::rival_import::parse_import_text(txt, file_name, format_hint);
    }
    if let Some(path) = file_path.filter(|s| !s.trim().is_empty()) {
        return crate::rival_import::parse_import_file(path, format_hint);
    }
    Err("Provide raw_bytes_base64, raw_text, or file_path for chart import".to_string())
}

/// The Link gateway's `/v1/intent` runner (see `link_api::IntentRunner`).
fn link_intent(body: &serde_json::Value, allowed: &dyn Fn(&str) -> bool) -> Result<serde_json::Value, (u16, String)> {
    let cmd = match body {
        serde_json::Value::String(s) => parse_intent_string(s),
        v => serde_json::from_value::<Command>(v.clone()).map_err(|e| e.to_string()),
    }
    .map_err(|e| (400, e))?;
    let name = match serde_json::to_value(&cmd) {
        Ok(serde_json::Value::String(s)) => s,
        Ok(serde_json::Value::Object(m)) => m.keys().next().cloned().unwrap_or_default(),
        _ => String::new(),
    };
    if !allowed(&name) {
        return Err((403, format!("'{name}' is not open to this token")));
    }
    Ok(serde_json::to_value(dispatch_intent_traced(&cmd)).unwrap_or(serde_json::Value::Null))
}

/// Runs a CLI command through the intent bus and maps its result (lives here, not in `error`, because it names intent types).
#[macro_export]
macro_rules! cli_dispatch {
    ($cmd:expr, $pat:pat => $body:expr, $unexp:expr $(,)?) => {
        $crate::cli_dispatch!(
            $cmd,
            $crate::error::ParabolaErrorKind::CalculationError,
            $pat => $body,
            $unexp
        )
    };
    ($cmd:expr, $err_kind:expr, $pat:pat => $body:expr, $unexp:expr $(,)?) => {
        match $crate::intent::dispatch_intent_traced($cmd) {
            $pat => {
                $body;
                $crate::error::RecoveryResult::Success(())
            }
            $crate::intent::CommandResult::Error { reason } => {
                $crate::error::RecoveryResult::Fatal($crate::error::ParabolaError::new(
                    $err_kind,
                    &reason,
                ))
            }
            _ => $crate::error::cli_err($unexp),
        }
    };
}

/// Tests that exercise the intent bus from lower modules' features; they live
/// here because the lower modules must not depend on `intent`.
#[cfg(test)]
mod bus_tests {
    use super::*;
    use crate::runtime::redact_debug;

    #[test]
    fn every_secret_bearing_command_is_redacted() {
        // Serialize every Command variant carrying a secret through serde to
        // avoid hand-building them; any variant whose JSON has a secret field
        // must come out redacted.
        for json in [
            r#"{"UnlockVault":{"passphrase":"TOPSECRET1","platform_key_b64":"TOPSECRET2"}}"#,
        ] {
            if let Ok(cmd) = serde_json::from_str::<Command>(json) {
                let s = redact_debug(&format!("{cmd:?}"));
                assert!(!s.contains("TOPSECRET"), "{s}");
            }
        }
    }

    #[test]
    fn intent_bus_dispatches_and_parses_widget_commands() {
        let cmd = parse_intent_string("widget.presets").unwrap();
        assert!(matches!(cmd, Command::ListWidgetPresets));
        match dispatch_intent_traced(&cmd) {
            CommandResult::WidgetPresets { presets, slots } => {
                assert_eq!(presets.len(), 11);
                assert!(slots.len() >= 24);
            }
            other => panic!("Unexpected result: {other:?}"),
        }

        let ev = parse_intent_string("widget.eval id=daily_sky_pulse").unwrap();
        match dispatch_intent_traced(&ev) {
            CommandResult::WidgetSnapshot { snapshot } => {
                assert_eq!(snapshot.preset_id, "daily_sky_pulse");
                assert!(!snapshot.headline.is_empty());
            }
            other => panic!("Unexpected eval result: {other:?}"),
        }
    }

    #[test]
    fn connections_dsl_forms_parse() {
        match parse_intent_string(r#"Compatibility("Ana")"#).unwrap() {
            Command::ReadCompatibility { person_a, person_b } => {
                assert_eq!(person_a, None);
                assert_eq!(person_b, "Ana");
            }
            c => panic!("{c:?}"),
        }
        match parse_intent_string(r#"Compatibility("Ana", "Ben")"#).unwrap() {
            Command::ReadCompatibility { person_a, person_b } => {
                assert_eq!(person_a.as_deref(), Some("Ana"));
                assert_eq!(person_b, "Ben");
            }
            c => panic!("{c:?}"),
        }
        assert!(matches!(
            parse_intent_string(r#"AddPerson("born 3 March 1991 in Lagos", "Ana")"#).unwrap(),
            Command::AddPersonFromText { is_self: false, .. }
        ));
        assert!(matches!(
            parse_intent_string(r#"SaveMoment("Our first date")"#).unwrap(),
            Command::SaveMoment { name: Some(_), jd_ut: None, place: None }
        ));
        match parse_intent_string(r#"AddPerson("born 11 January 1757 in Nevis", "Alexander Hamilton", false, "celebrity")"#).unwrap() {
            Command::AddPersonFromText { name, category, is_self, .. } => {
                assert_eq!(name.as_deref(), Some("Alexander Hamilton"));
                assert_eq!(category, "celebrity");
                assert!(!is_self);
            }
            c => panic!("{c:?}"),
        }
        match parse_intent_string(r#"FindCase("Noah Kahan")"#).unwrap() {
            Command::FindCase { query } => assert_eq!(query, "Noah Kahan"),
            c => panic!("{c:?}"),
        }
        match parse_intent_string(r#"SaveMomentFromText("4 July 1776 at 12:00 pm in Philadelphia", "Declaration")"#).unwrap() {
            Command::SaveMomentFromText { text, name } => {
                assert_eq!(text, "4 July 1776 at 12:00 pm in Philadelphia");
                assert_eq!(name.as_deref(), Some("Declaration"));
            }
            c => panic!("{c:?}"),
        }
    }

    #[test]
    fn synastry_suite_dsl_forms_parse() {
        match parse_intent_string(r#"Synastry("Ana")"#).unwrap() {
            Command::GetSynastrySuite { person_a, person_b, composite, davison, .. } => {
                assert_eq!(person_a, None);
                assert_eq!(person_b.as_deref(), Some("Ana"));
                assert!(composite);
                assert!(!davison);
            }
            c => panic!("{c:?}"),
        }
        match parse_intent_string(r#"SynastrySuite("Ana", "Ben", davison=true)"#).unwrap() {
            Command::GetSynastrySuite { person_a, person_b, composite, davison, .. } => {
                assert_eq!(person_a.as_deref(), Some("Ana"));
                assert_eq!(person_b.as_deref(), Some("Ben"));
                assert!(composite);
                assert!(davison);
            }
            c => panic!("{c:?}"),
        }
        match parse_intent_string(r#"Synastry("Ana", "Ben", composite=false)"#).unwrap() {
            Command::GetSynastrySuite { composite, .. } => assert!(!composite),
            c => panic!("{c:?}"),
        }
        // JSON form rides the same door.
        match parse_intent_string(
            r#"{"GetSynastrySuite": {"person_b": "Ben", "davison": true}}"#,
        )
        .unwrap()
        {
            Command::GetSynastrySuite { person_a, person_b, davison, .. } => {
                assert_eq!(person_a, None);
                assert_eq!(person_b.as_deref(), Some("Ben"));
                assert!(davison);
            }
            c => panic!("{c:?}"),
        }
        // Chart refs ride the JSON form too.
        match parse_intent_string(
            r#"{"GetSynastrySuite": {"chart_a": {"case_id": "c1", "chart_id": "x"}, "chart_b": {"jd_ut": 2448000.5, "lat": 40.0, "lon": -74.0}}}"#,
        )
        .unwrap()
        {
            Command::GetSynastrySuite { chart_a, chart_b, .. } => {
                let a = chart_a.expect("chart_a");
                assert_eq!(a.case_id.as_deref(), Some("c1"));
                assert_eq!(a.chart_id.as_deref(), Some("x"));
                let b = chart_b.expect("chart_b");
                assert_eq!(b.jd_ut, Some(2448000.5));
            }
            c => panic!("{c:?}"),
        }
    }

    #[test]
    fn research_ping_and_intent_bus_roundtrip() {
        let json = r#"{"op":"ping"}"#;
        let cmd: crate::research_intent::ResearchCommand = serde_json::from_str(json).unwrap();
        let res = crate::research_intent::dispatch_research_command(&cmd).unwrap();
        assert_eq!(
            res,
            crate::research_intent::ResearchResult::Pong {
                subsystem: "observatory_research_v1".to_string()
            }
        );

        let wrapped = Command::Research(Box::new(crate::research_intent::ResearchCommand::SearchUniversal {
            query: "nadiamsa".to_string(),
            category_filter: None,
            include_kb: true,
            include_cases: false,
            include_saved_queries: false,
        }));
        let round_json = serde_json::to_string(&wrapped).unwrap();
        let parsed: Command = serde_json::from_str(&round_json).unwrap();
        match dispatch_intent_traced(&parsed) {
            CommandResult::Research(boxed) => match *boxed {
                crate::research_intent::ResearchResult::UniversalSearchHits { hits } => {
                    assert!(hits.iter().any(|h| h.id == "varga_d150"));
                    assert!(hits.iter().any(|h| h.kb_slug.as_deref() == Some("kb://traditions/d150-nadiamsa")));
                }
                other => panic!("Unexpected research result: {other:?}"),
            },
            other => panic!("Unexpected command result: {other:?}"),
        }
    }

    #[test]
    fn link_gateway_runs_intents_within_token_scope() {
        use std::io::{Read, Write};
        let http = |port: u16, raw: &str| -> u16 {
            let mut s = std::net::TcpStream::connect(("127.0.0.1", port)).unwrap();
            s.write_all(raw.as_bytes()).unwrap();
            let mut out = String::new();
            let _ = s.read_to_string(&mut out);
            out.get(9..12).and_then(|c| c.parse().ok()).unwrap_or(0)
        };
        let r = std::env::temp_dir().join(format!("parabola_link_intent_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&r);
        std::fs::create_dir_all(&r).unwrap();
        crate::link_api::set_intent_runner(link_intent);
        let (_, secret) = crate::link_api::create_token(&r, "t", &["read".into(), "series".into()], None).unwrap();
        let port = crate::link_api::start_on(r.clone(), 0, vec![]).unwrap();
        let h = format!("127.0.0.1:{port}");
        // read+series may not run vault commands, but may ping.
        let cmd = "LockVault";
        assert_eq!(http(port, &format!("POST /v1/intent HTTP/1.1\r\nHost: {h}\r\nAuthorization: Bearer {secret}\r\nContent-Length: {}\r\n\r\n{cmd}", cmd.len())), 403);
        let cmd = "ping";
        assert_eq!(http(port, &format!("POST /v1/intent HTTP/1.1\r\nHost: {h}\r\nAuthorization: Bearer {secret}\r\nContent-Length: {}\r\n\r\n{cmd}", cmd.len())), 200);
    }
}

// Running a script for a case needs the intent bus, so it lives here, above script and cases.
pub fn run_script_and_save_to_case(
    script: &str,
    case_id: Option<&str>,
    case_title: Option<&str>,
    calc_title: Option<&str>,
    notes: Option<&str>,
    max_steps: Option<usize>,
    max_hits: Option<usize>,
) -> Result<(crate::cases::InvestigationCase, crate::cases::SavedCalculationRecord, bool), String> {
    run_script_and_save_to_case_in_dir(
        &crate::cases::resolve_vault_cases_dir(),
        script,
        case_id,
        case_title,
        calc_title,
        notes,
        max_steps,
        max_hits,
    )
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn run_script_and_save_to_case_in_dir(
    cases_root: &std::path::Path,
    script: &str,
    case_id: Option<&str>,
    case_title: Option<&str>,
    calc_title: Option<&str>,
    notes: Option<&str>,
    max_steps: Option<usize>,
    max_hits: Option<usize>,
) -> Result<(crate::cases::InvestigationCase, crate::cases::SavedCalculationRecord, bool), String> {
    let resolver = |cid: &str, chid: &str| -> Result<crate::script::ResolvedExternalChart, String> {
        let case = crate::cases::get_case_in_dir(cases_root, cid)
            .ok_or_else(|| format!("Case '{cid}' not found for CHART reference"))?;
        if case.is_locked {
            return Err(format!("Case '{cid}' is locked; unlock before referencing in script"));
        }
        let ch = if chid.trim().is_empty() {
            case.primary_chart_id
                .as_deref()
                .and_then(|pid| case.charts.iter().find(|c| c.id == pid))
                .or_else(|| case.charts.first())
        } else {
            case.charts
                .iter()
                .find(|c| c.id == chid || c.label.eq_ignore_ascii_case(chid))
        }
        .ok_or_else(|| format!("Chart '{chid}' not found in case '{cid}'"))?;
        if ch.is_locked {
            return Err(format!("Chart '{}' is locked", ch.label));
        }
        Ok(crate::script::ResolvedExternalChart {
            label: ch.label.clone(),
            jd_ut: ch.jd_ut,
            lat: ch.lat.unwrap_or(51.4769),
            lon: ch.lon.unwrap_or(0.0),
            hsys: Some(ch.hsys.clone()),
            location_name: ch
                .location_name
                .clone()
                .unwrap_or_else(|| "Chart Location".to_string()),
            sidereal_ayanamsa: ch.sidereal_ayanamsa,
        })
    };
    let intent_exec = |raw: &str| -> Result<serde_json::Value, String> {
        let cmd = crate::intent::parse_intent_string(raw)?;
        let res = crate::intent::execute_command_core(&cmd);
        if let crate::intent::CommandResult::Error { reason } = &res {
            return Err(reason.clone());
        }
        serde_json::to_value(res).map_err(|e| e.to_string())
    };
    let hooks = crate::script::ScriptHooks {
        case_chart_resolver: Some(&resolver),
        intent_executor: Some(&intent_exec),
    };
    let exec_res = crate::script::execute_script_with_hooks(script, max_steps, max_hits, &hooks)?;
    crate::cases::save_script_result_to_case_in_dir(cases_root, exec_res, case_id, case_title, calc_title, notes)
}

#[cfg(test)]
mod script_case_tests {
    use super::*;

    #[test]
    fn pcalc_calculation_save_encrypt_delete_and_trash_restore_work() {
        use crate::cases::{
            delete_case_calculation_in_dir, export_case_calculation_in_dir, get_case_in_dir,
            import_case_calculation_in_dir, list_trash_in_cases_dir, restore_trash_item_in_cases_dir,
        };
        use std::fs;

        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_pcalc_test_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        fs::create_dir_all(&cases_root).unwrap();

        let script = r#"
            TITLE "Saturn-Pluto 2020 Audit"
            SCAN FROM 2019-11-01 TO 2020-03-01 STEP 2d WHERE
                aspect(Saturn, Pluto, 0, 2.0) AND in_sign(Saturn, "Capricorn")
            SELECT sign(Saturn), sep(Saturn, Pluto)
        "#;

        let (case_rec, calc_rec, created_new) = run_script_and_save_to_case_in_dir(
            &cases_root,
            script,
            None,
            None,
            None,
            Some("Verified historical window"),
            None,
            None,
        )
        .expect("run_script_and_save_to_case succeeds");
        assert!(created_new);
        assert_eq!(case_rec.calculations.len(), 1);
        assert_eq!(calc_rec.format, "parabola-calc-v1");
        assert!(calc_rec.hit_count >= 1);
        assert!(
            cases_root
                .join(&case_rec.id)
                .join("calculations")
                .join(format!("{}.pcalc.json", calc_rec.id))
                .is_file()
        );

        // Selective encryption of calculation item
        crate::vault_crypto::encrypt_vault_item_in_root(
            &tmp,
            "calculation",
            &case_rec.id,
            Some(&calc_rec.id),
            false,
            Some("calc-key-99"),
            None,
            None,
            Some("Saturn-Pluto Audit"),
        )
        .unwrap();
        crate::vault_crypto::lock_vault_item_in_root(
            &tmp,
            "calculation",
            &case_rec.id,
            Some(&calc_rec.id),
        );
        let locked_case = get_case_in_dir(&cases_root, &case_rec.id).unwrap();
        assert!(locked_case.calculations[0].is_locked);
        assert!(locked_case.calculations[0].sections.is_empty());

        crate::vault_crypto::unlock_vault_item_in_root(
            &tmp,
            "calculation",
            &case_rec.id,
            Some(&calc_rec.id),
            Some("calc-key-99"),
            None,
        )
        .unwrap();
        let unlocked_case = get_case_in_dir(&cases_root, &case_rec.id).unwrap();
        assert!(!unlocked_case.calculations[0].is_locked);
        assert!(!unlocked_case.calculations[0].sections.is_empty());

        // Export .pcalc.json to file and re-import as copy
        let pcalc_out = tmp.join("exported.pcalc.json");
        let (_, bytes_written) = export_case_calculation_in_dir(
            &cases_root,
            &case_rec.id,
            &calc_rec.id,
            &pcalc_out.to_string_lossy(),
        )
        .unwrap();
        assert!(bytes_written > 100);
        let with_copy =
            import_case_calculation_in_dir(&cases_root, &case_rec.id, &pcalc_out.to_string_lossy())
                .unwrap();
        assert_eq!(with_copy.calculations.len(), 2);

        // Soft delete to Recovery Bin and restore
        let after_del =
            delete_case_calculation_in_dir(&cases_root, &case_rec.id, &calc_rec.id).unwrap();
        assert_eq!(after_del.calculations.len(), 1);
        let trash = list_trash_in_cases_dir(&cases_root);
        let entry = trash
            .iter()
            .find(|t| t.kind == "calculation" && t.item_id == calc_rec.id)
            .expect("expected trashed calculation");
        restore_trash_item_in_cases_dir(&cases_root, &entry.trash_id).unwrap();
        let restored = get_case_in_dir(&cases_root, &case_rec.id).unwrap();
        assert_eq!(restored.calculations.len(), 2);

        let _ = fs::remove_dir_all(&tmp);
    }
}

fn default_audio_buckets() -> usize {
    1200
}
