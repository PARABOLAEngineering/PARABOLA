use std::sync::LazyLock;
use serde::{Deserialize, Serialize};

/// Full Geonames cities15000 record (subset supported by binary format).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Location {
    pub geonameid: u32, // Not stored in binary, default 0
    pub name: String,
    pub asciiname: String,           // Not stored, copy of name
    pub alternatenames: Vec<String>, // Not stored, empty
    pub latitude: f64,
    pub longitude: f64,
    pub feature_class: String, // Not stored
    pub feature_code: String,  // Not stored
    pub country_code: String,
    pub cc2: String,         // Not stored
    pub admin1_code: String, // Not stored
    pub admin2_code: String, // Not stored
    pub admin3_code: String, // Not stored
    pub admin4_code: String, // Not stored
    pub population: u32,
    pub elevation: Option<i32>, // Not stored
    pub dem: Option<i32>,       // Not stored
    pub timezone: String,
    pub modification_date: String, // Not stored
}

pub struct LocationDB {
    pub count: usize,
    pub lat: Vec<f32>,
    pub lon: Vec<f32>,
    pub pop: Vec<u32>,
    pub cc: Vec<u8>,
    pub name_offset: Vec<u32>,
    pub name_len: Vec<u16>,
    pub tz_offset: Vec<u16>,
    pub admin1_offset: Vec<u16>,
    pub names_blob: Vec<u8>,
    pub tz_blob: Vec<u8>,
    pub admin1_blob: Vec<u8>,
}

/// Global in-memory location database, loaded once at startup.
pub static LOCATIONS_DB: LazyLock<LocationDB> = LazyLock::new(load_locations);

pub fn load_locations() -> LocationDB {
    const BLOB: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/location.soa.bin"));

    let mut idx = 0;

    let read_u32 = |b: &[u8], i: &mut usize| {
        let v = u32::from_le_bytes(b[*i..*i + 4].try_into().unwrap());
        *i += 4;
        v
    };

    let count = read_u32(BLOB, &mut idx) as usize;
    let names_len = read_u32(BLOB, &mut idx) as usize;
    let tz_len = read_u32(BLOB, &mut idx) as usize;
    let admin1_len = read_u32(BLOB, &mut idx) as usize;

    // Helper to copy slice to aligned Vec
    fn copy_to_vec<T: Copy>(blob: &[u8], offset: &mut usize, count: usize) -> Vec<T> {
        let size = std::mem::size_of::<T>();
        let total_bytes = count * size;
        let bytes = &blob[*offset..*offset + total_bytes];
        *offset += total_bytes;

        let mut out: Vec<T> = Vec::with_capacity(count);
        // Fill first, then expose: never a moment with uninitialized elements.
        unsafe {
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), out.as_mut_ptr() as *mut u8, total_bytes);
            out.set_len(count);
        }
        out
    }

    let lat = copy_to_vec::<f32>(BLOB, &mut idx, count);
    let lon = copy_to_vec::<f32>(BLOB, &mut idx, count);
    let pop = copy_to_vec::<u32>(BLOB, &mut idx, count);

    // cc is u8, so alignment is 1, but let's just copy it for consistency
    let cc_len = count * 2;
    let cc = BLOB[idx..idx + cc_len].to_vec();
    idx += cc_len;

    let name_offset = copy_to_vec::<u32>(BLOB, &mut idx, count);
    let name_len = copy_to_vec::<u16>(BLOB, &mut idx, count);
    let tz_offset = copy_to_vec::<u16>(BLOB, &mut idx, count);
    let admin1_offset = copy_to_vec::<u16>(BLOB, &mut idx, count);

    let names_blob = BLOB[idx..idx + names_len].to_vec();
    idx += names_len;

    let tz_blob = BLOB[idx..idx + tz_len].to_vec();
    idx += tz_len;

    let admin1_blob = BLOB[idx..idx + admin1_len].to_vec();
    // idx += admin1_len;

    LocationDB {
        count,
        lat,
        lon,
        pop,
        cc,
        name_offset,
        name_len,
        tz_offset,
        admin1_offset,
        names_blob,
        tz_blob,
        admin1_blob,
    }
}

impl LocationDB {
    pub fn name(&self, i: usize) -> &str {
        let ofs = self.name_offset[i] as usize;
        let len = self.name_len[i] as usize;
        std::str::from_utf8(&self.names_blob[ofs..ofs + len]).unwrap_or("")
    }

    pub fn timezone(&self, i: usize) -> &str {
        let ofs = self.tz_offset[i] as usize;
        let blob = &self.tz_blob;
        let mut end = ofs;
        while end < blob.len() && blob[end] != 0 {
            end += 1;
        }
        std::str::from_utf8(&blob[ofs..end]).unwrap_or("UTC")
    }

    pub fn admin1(&self, i: usize) -> &str {
        let ofs = self.admin1_offset[i] as usize;
        let blob = &self.admin1_blob;
        let mut end = ofs;
        while end < blob.len() && blob[end] != 0 {
            end += 1;
        }
        std::str::from_utf8(&blob[ofs..end]).unwrap_or("")
    }

    pub fn country(&self, i: usize) -> &str {
        let start = i * 2;
        std::str::from_utf8(&self.cc[start..start + 2])
            .unwrap_or("  ")
            .trim()
    }

    pub fn get(&self, i: usize) -> Location {
        Location {
            geonameid: 0,
            name: self.name(i).to_string(),
            asciiname: self.name(i).to_string(), // Approximation
            alternatenames: Vec::new(),
            latitude: self.lat[i] as f64,
            longitude: self.lon[i] as f64,
            feature_class: "P".to_string(), // Assume populated place
            feature_code: "PPL".to_string(),
            country_code: self.country(i).to_string(),
            cc2: "".to_string(),
            admin1_code: self.admin1(i).to_string(),
            admin2_code: "".to_string(),
            admin3_code: "".to_string(),
            admin4_code: "".to_string(),
            population: self.pop[i],
            elevation: None,
            dem: None,
            timezone: self.timezone(i).to_string(),
            modification_date: "".to_string(),
        }
    }
}

// ─────────────────────────────────────────────────────────────
// NORMALIZATION + QUERY PARSING
// ─────────────────────────────────────────────────────────────

pub fn find_city(query: &str) -> Option<Location> {
    let pq = crate::location_parser::parse_location(query);
    if pq.raw.trim().is_empty() {
        return None;
    }

    let db = &LOCATIONS_DB;
    let mut best_idx: Option<usize> = None;
    let mut best_score = i32::MIN;

    for i in 0..db.count {
        let mut score: i32 = 0;

        let name_raw = db.name(i);
        let name = crate::location_parser::normalize_key(name_raw);

        // 1) Exact full match
        if name == pq.normalized_key {
            score += 1_000_000;
        }

        // 2) City token match
        let mut matched_city = false;
        if let Some(ref city_guess) = pq.city_guess {
            let city_norm = crate::location_parser::normalize_key(city_guess);
            if name == city_norm {
                score += 500_000;
                matched_city = true;
            } else if name.starts_with(&city_norm) {
                score += 200_000;
                matched_city = true;
            }
        }

        // Only apply admin/country score boosts if city token actually matched
        // Otherwise, a random giant city in the matching country could win against a partial city match
        if matched_city {
            // 3) Country match
            let cc = db.country(i).to_lowercase();
            if let Some(ref ctry_hint) = pq.country_hint {
                if cc == ctry_hint.to_lowercase() {
                    score += 100_000;
                }
            }

            // 4) Admin (State) match
            let admin1 = db.admin1(i).to_lowercase();
            if let Some(ref admin_hint) = pq.admin_hint {
                if admin1 == admin_hint.to_lowercase() {
                    score += 100_000;
                }
            }
        }

        // 5) Population weight
        let pop = db.pop[i];
        if pop > 0 {
            let pop_score = ((pop as f32).max(1.0)).log10() as i32 * 800;
            score += pop_score;
        }

        if score > best_score {
            best_score = score;
            best_idx = Some(i);
        }
    }

    best_idx.map(|i| db.get(i))
}

use crate::acg::CityRecord;

impl CityRecord for Location {
    fn name(&self) -> &str {
        &self.name
    }

    fn country_code(&self) -> &str {
        &self.country_code
    }

    fn admin1_code(&self) -> &str {
        &self.admin1_code
    }

    fn lat_deg(&self) -> f64 {
        self.latitude
    }

    fn lon_deg(&self) -> f64 {
        self.longitude
    }

    fn population(&self) -> u32 {
        self.population
    }
}

pub struct LocationProxy<'a> {
    db: &'a LocationDB,
    idx: usize,
}

impl<'a> LocationProxy<'a> {
    pub fn new(db: &'a LocationDB, idx: usize) -> Self {
        Self { db, idx }
    }
}

impl<'a> CityRecord for LocationProxy<'a> {
    fn name(&self) -> &str {
        self.db.name(self.idx)
    }

    fn country_code(&self) -> &str {
        self.db.country(self.idx)
    }

    fn admin1_code(&self) -> &str {
        self.db.admin1(self.idx)
    }

    fn lat_deg(&self) -> f64 {
        self.db.lat[self.idx] as f64
    }

    fn lon_deg(&self) -> f64 {
        self.db.lon[self.idx] as f64
    }

    fn population(&self) -> u32 {
        self.db.pop[self.idx]
    }
}

pub struct AllCities<'a> {
    db: &'a LocationDB,
    curr: usize,
}

impl<'a> AllCities<'a> {
    pub fn new(db: &'a LocationDB) -> Self {
        Self { db, curr: 0 }
    }
}

impl<'a> Iterator for AllCities<'a> {
    type Item = LocationProxy<'a>;

    fn next(&mut self) -> Option<Self::Item> {
        if self.curr < self.db.count {
            let proxy = LocationProxy::new(self.db, self.curr);
            self.curr += 1;
            Some(proxy)
        } else {
            None
        }
    }
}

pub fn format_location_display(loc: &Location) -> String {
    let mut parts: Vec<&str> = Vec::with_capacity(3);
    if !loc.name.trim().is_empty() {
        parts.push(loc.name.trim());
    }
    if !loc.admin1_code.trim().is_empty() {
        parts.push(loc.admin1_code.trim());
    }
    if !loc.country_code.trim().is_empty() {
        parts.push(loc.country_code.trim());
    }
    parts.join(", ")
}

/// Offline reverse geocoder: finds the nearest populated city in the embedded GeoNames SoA database.
pub fn nearest_city(lat: f64, lon: f64) -> Option<Location> {
    if !lat.is_finite() || !lon.is_finite() {
        return None;
    }
    let db = &LOCATIONS_DB;
    if db.count == 0 {
        return None;
    }
    let cos_lat = lat.to_radians().cos().abs().max(0.05);
    let mut best_idx = 0usize;
    let mut best_dist_sq = f64::INFINITY;
    for i in 0..db.count {
        let dlat = (db.lat[i] as f64) - lat;
        let mut dlon = ((db.lon[i] as f64) - lon).abs();
        if dlon > 180.0 {
            dlon = 360.0 - dlon;
        }
        let dlon_scaled = dlon * cos_lat;
        let dist_sq = dlat * dlat + dlon_scaled * dlon_scaled;
        if dist_sq < best_dist_sq {
            best_dist_sq = dist_sq;
            best_idx = i;
        }
    }
    Some(db.get(best_idx))
}

pub fn windows_tz_to_iana(win_tz: &str) -> Option<&'static str> {
    match win_tz.trim().to_ascii_lowercase().as_str() {
        "eastern standard time" | "us eastern standard time" => Some("America/New_York"),
        "central standard time" => Some("America/Chicago"),
        "mountain standard time" | "us mountain standard time" => Some("America/Denver"),
        "pacific standard time" => Some("America/Los_Angeles"),
        "alaskan standard time" => Some("America/Anchorage"),
        "hawaiian standard time" => Some("Pacific/Honolulu"),
        "atlantic standard time" => Some("America/Halifax"),
        "newfoundland standard time" => Some("America/St_Johns"),
        "gmt standard time" | "greenwich standard time" => Some("Europe/London"),
        "w. europe standard time" => Some("Europe/Berlin"),
        "romance standard time" => Some("Europe/Paris"),
        "central european standard time" | "central europe standard time" => Some("Europe/Warsaw"),
        "gtb standard time" => Some("Europe/Athens"),
        "e. europe standard time" => Some("Europe/Bucharest"),
        "fle standard time" => Some("Europe/Kyiv"),
        "russian standard time" => Some("Europe/Moscow"),
        "turkey standard time" => Some("Europe/Istanbul"),
        "egypt standard time" => Some("Africa/Cairo"),
        "south africa standard time" => Some("Africa/Johannesburg"),
        "arabian standard time" | "arab standard time" => Some("Asia/Dubai"),
        "iran standard time" => Some("Asia/Tehran"),
        "israel standard time" => Some("Asia/Jerusalem"),
        "pakistan standard time" => Some("Asia/Karachi"),
        "india standard time" | "sri lanka standard time" => Some("Asia/Kolkata"),
        "nepal standard time" => Some("Asia/Kathmandu"),
        "bangladesh standard time" => Some("Asia/Dhaka"),
        "se asia standard time" => Some("Asia/Bangkok"),
        "singapore standard time" => Some("Asia/Singapore"),
        "china standard time" | "taipei standard time" => Some("Asia/Shanghai"),
        "tokyo standard time" => Some("Asia/Tokyo"),
        "korea standard time" => Some("Asia/Seoul"),
        "aus eastern standard time" => Some("Australia/Sydney"),
        "cen. australia standard time" => Some("Australia/Adelaide"),
        "w. australia standard time" => Some("Australia/Perth"),
        "new zealand standard time" => Some("Pacific/Auckland"),
        "e. south america standard time" => Some("America/Sao_Paulo"),
        "argentina standard time" => Some("America/Argentina/Buenos_Aires"),
        "sa pacific standard time" => Some("America/Bogota"),
        "central standard time (mexico)" => Some("America/Mexico_City"),
        "pacific sa standard time" => Some("America/Santiago"),
        "utc" | "coordinated universal time" => Some("UTC"),
        _ => None,
    }
}

fn normalize_timezone_id(raw: &str) -> String {
    let trimmed = raw.trim();
    if let Some(win_mapped) = windows_tz_to_iana(trimmed) {
        return win_mapped.to_string();
    }
    match trimmed.to_ascii_lowercase().as_str() {
        "us/eastern" => "America/New_York".to_string(),
        "us/central" => "America/Chicago".to_string(),
        "us/mountain" | "us/arizona" => "America/Denver".to_string(),
        "us/pacific" => "America/Los_Angeles".to_string(),
        "us/alaska" => "America/Anchorage".to_string(),
        "us/hawaii" => "Pacific/Honolulu".to_string(),
        "canada/eastern" => "America/Toronto".to_string(),
        "canada/central" => "America/Winnipeg".to_string(),
        "canada/mountain" => "America/Edmonton".to_string(),
        "canada/pacific" => "America/Vancouver".to_string(),
        "europe/kiev" => "Europe/Kyiv".to_string(),
        "asia/calcutta" => "Asia/Kolkata".to_string(),
        "asia/saigon" => "Asia/Ho_Chi_Minh".to_string(),
        _ => trimmed.to_string(),
    }
}

pub fn city_for_timezone(tz_raw: &str) -> Option<Location> {
    let normalized = normalize_timezone_id(tz_raw);
    if normalized.is_empty() {
        return None;
    }
    let db = &LOCATIONS_DB;
    if normalized.eq_ignore_ascii_case("UTC")
        || normalized.eq_ignore_ascii_case("Etc/UTC")
        || normalized.eq_ignore_ascii_case("GMT")
    {
        return find_city("Greenwich, GB").or_else(|| Some(db.get(0)));
    }
    let target_lower = normalized.to_ascii_lowercase();
    let mut best_idx: Option<usize> = None;
    let mut best_pop = 0u32;
    for i in 0..db.count {
        if db.timezone(i).to_ascii_lowercase() == target_lower {
            let pop = db.pop[i];
            if best_idx.is_none() || pop > best_pop {
                best_pop = pop;
                best_idx = Some(i);
            }
        }
    }
    best_idx.map(|i| db.get(i))
}

pub fn detect_system_timezone() -> Option<String> {
    if let Ok(tz) = std::env::var("TZ") {
        let trimmed = tz.trim().trim_start_matches(':').trim();
        if trimmed.contains('/') {
            return Some(trimmed.to_string());
        }
    }
    if let Ok(link) = std::fs::read_link("/etc/localtime") {
        let s = link.to_string_lossy();
        if let Some(pos) = s.find("zoneinfo/") {
            let candidate = s[pos + "zoneinfo/".len()..].trim();
            if !candidate.is_empty() {
                return Some(candidate.to_string());
            }
        }
    }
    if let Ok(raw) = std::fs::read_to_string("/etc/timezone") {
        let trimmed = raw.trim();
        if !trimmed.is_empty() {
            return Some(trimmed.to_string());
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nearest_city_and_timezone_lookup_work_offline() {
        let nyc = nearest_city(40.7128, -74.0060).expect("NYC nearest");
        assert!((nyc.latitude - 40.71).abs() < 0.25);
        assert!((nyc.longitude - (-74.01)).abs() < 0.25);
        assert!(format_location_display(&nyc).contains("US"));

        let tokyo = nearest_city(35.6762, 139.6503).expect("Tokyo nearest");
        assert_eq!(tokyo.country_code, "JP");

        let london = nearest_city(51.4779, -0.0015).expect("London nearest");
        assert_eq!(london.country_code, "GB");

        let tz_city = city_for_timezone("America/New_York").expect("IANA tz lookup");
        assert_eq!(tz_city.country_code, "US");

        let win_city = city_for_timezone("Eastern Standard Time").expect("Windows tz lookup");
        assert_eq!(win_city.country_code, "US");
    }
}
