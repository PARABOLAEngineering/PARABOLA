// src/location_parser.rs
use std::collections::HashMap;
use std::sync::LazyLock;

#[derive(Debug, Clone)]
pub struct ParsedQuery {
    pub raw: String,
    pub normalized_key: String,
    pub city_guess: Option<String>,
    pub admin_hint: Option<String>,   // e.g. "NE"
    pub country_hint: Option<String>, // e.g. "US", "GB"
}

/// Normalize a key for overrides & internal matching
pub fn normalize_key(s: &str) -> String {
    s.to_lowercase()
        .replace(",", " ")
        .replace(".", " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

/// Tokenize (simple utility, if you need it elsewhere)
pub fn tokens_from(s: &str) -> Vec<String> {
    normalize_key(s)
        .split_whitespace()
        .map(|t| t.to_string())
        .collect()
}

// ------------------------------------------------------------
// Country + state maps
// ------------------------------------------------------------
static COUNTRY_MAP: LazyLock<HashMap<&'static str, &'static str>> = LazyLock::new(|| {
    use std::iter::FromIterator;
    HashMap::from_iter([
        ("us", "US"),
        ("usa", "US"),
        ("united states", "US"),
        ("united states of america", "US"),
        ("america", "US"),
        ("uk", "GB"),
        ("u.k.", "GB"),
        ("united kingdom", "GB"),
        ("england", "GB"),
        ("scotland", "GB"),
        ("wales", "GB"),
        ("northern ireland", "GB"),
        ("romania", "RO"),
        ("germany", "DE"),
        ("deutschland", "DE"),
        ("france", "FR"),
        ("italy", "IT"),
        ("spain", "ES"),
        // You can expand this as needed
    ])
});

static STATE_MAP_US: LazyLock<HashMap<&'static str, &'static str>> = LazyLock::new(|| {
    use std::iter::FromIterator;
    HashMap::from_iter([
        ("alabama", "AL"),
        ("al", "AL"),
        ("alaska", "AK"),
        ("ak", "AK"),
        ("arizona", "AZ"),
        ("az", "AZ"),
        ("arkansas", "AR"),
        ("ar", "AR"),
        ("california", "CA"),
        ("ca", "CA"),
        ("colorado", "CO"),
        ("co", "CO"),
        ("connecticut", "CT"),
        ("ct", "CT"),
        ("delaware", "DE"),
        ("de", "DE"),
        ("florida", "FL"),
        ("fl", "FL"),
        ("georgia", "GA"),
        ("ga", "GA"),
        ("hawaii", "HI"),
        ("hi", "HI"),
        ("idaho", "ID"),
        ("id", "ID"),
        ("illinois", "IL"),
        ("il", "IL"),
        ("indiana", "IN"),
        ("in", "IN"),
        ("iowa", "IA"),
        ("ia", "IA"),
        ("kansas", "KS"),
        ("ks", "KS"),
        ("kentucky", "KY"),
        ("ky", "KY"),
        ("louisiana", "LA"),
        ("la", "LA"),
        ("maine", "ME"),
        ("me", "ME"),
        ("maryland", "MD"),
        ("md", "MD"),
        ("massachusetts", "MA"),
        ("ma", "MA"),
        ("michigan", "MI"),
        ("mi", "MI"),
        ("minnesota", "MN"),
        ("mn", "MN"),
        ("mississippi", "MS"),
        ("ms", "MS"),
        ("missouri", "MO"),
        ("mo", "MO"),
        ("montana", "MT"),
        ("mt", "MT"),
        ("nebraska", "NE"),
        ("ne", "NE"),
        ("nevada", "NV"),
        ("nv", "NV"),
        ("new hampshire", "NH"),
        ("nh", "NH"),
        ("new jersey", "NJ"),
        ("nj", "NJ"),
        ("new mexico", "NM"),
        ("nm", "NM"),
        ("new york", "NY"),
        ("ny", "NY"),
        ("north carolina", "NC"),
        ("nc", "NC"),
        ("north dakota", "ND"),
        ("nd", "ND"),
        ("ohio", "OH"),
        ("oh", "OH"),
        ("oklahoma", "OK"),
        ("ok", "OK"),
        ("oregon", "OR"),
        ("or", "OR"),
        ("pennsylvania", "PA"),
        ("pa", "PA"),
        ("rhode island", "RI"),
        ("ri", "RI"),
        ("south carolina", "SC"),
        ("sc", "SC"),
        ("south dakota", "SD"),
        ("sd", "SD"),
        ("tennessee", "TN"),
        ("tn", "TN"),
        ("texas", "TX"),
        ("tx", "TX"),
        ("utah", "UT"),
        ("ut", "UT"),
        ("vermont", "VT"),
        ("vt", "VT"),
        ("virginia", "VA"),
        ("va", "VA"),
        ("washington", "WA"),
        ("wa", "WA"),
        ("west virginia", "WV"),
        ("wv", "WV"),
        ("wisconsin", "WI"),
        ("wi", "WI"),
        ("wyoming", "WY"),
        ("wy", "WY"),
    ])
});

fn country_from_token(tok: &str) -> Option<String> {
    let key = tok.trim().to_lowercase();
    COUNTRY_MAP.get(key.as_str()).map(|&c| c.to_string())
}

fn state_from_token_us(tok: &str) -> Option<String> {
    let key = tok.trim().to_lowercase();
    STATE_MAP_US.get(key.as_str()).map(|&s| s.to_string())
}

/// Main parser: takes a messy input string and produces a ParsedQuery
pub fn parse_location(input: &str) -> ParsedQuery {
    let raw = input.trim().to_string();
    let normalized_key = normalize_key(&raw);

    if raw.is_empty() {
        return ParsedQuery {
            raw,
            normalized_key,
            city_guess: None,
            admin_hint: None,
            country_hint: None,
        };
    }

    // If there's a comma, split at the last one: "City, Region"
    let (city_part, region_part) = if let Some(idx) = raw.rfind(',') {
        let (left, right) = raw.split_at(idx);
        (
            left.trim().to_string(),
            right
                .trim_matches(|c: char| c == ',' || c.is_whitespace())
                .to_string(),
        )
    } else {
        // No comma: assume last token is region, rest is city
        let toks = tokens_from(&raw);
        if toks.len() >= 2 {
            let (city_tokens, region_tokens) = toks.split_at(toks.len() - 1);
            let city_part = city_tokens.join(" ");
            let region_part = region_tokens.join(" ");
            (city_part, region_part)
        } else {
            (raw.clone(), String::new())
        }
    };

    let region_norm = normalize_key(&region_part);

    // Guess country + state
    let mut country_hint = None;
    let mut admin_hint = None;

    if !region_norm.is_empty() {
        // try full region as country first
        if let Some(c) = country_from_token(&region_norm) {
            country_hint = Some(c);
        }

        // then try as US state
        if let Some(s) = state_from_token_us(&region_norm) {
            admin_hint = Some(s);
            if country_hint.is_none() {
                country_hint = Some("US".to_string());
            }
        }
    }

    ParsedQuery {
        raw,
        normalized_key,
        city_guess: Some(city_part.trim().to_string()).filter(|s| !s.is_empty()),
        admin_hint,
        country_hint,
    }
}
