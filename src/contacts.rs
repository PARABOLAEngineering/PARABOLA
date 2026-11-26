//! Address & Contact metadata for human charts plus pure-Rust RFC 6350
//! (vCard 3.0 / 4.0) import & export.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartContactInfo {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub full_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub email: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub phone: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub street_address: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub city: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub region: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub postal_code: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub country: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub organization: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub website_or_handle: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub notes: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub external_contact_id: Option<String>,
}

fn clean_opt(s: Option<String>) -> Option<String> {
    s.map(|v| v.trim().to_string()).filter(|v| !v.is_empty())
}

impl ChartContactInfo {
    pub fn sanitized(self) -> Self {
        Self {
            full_name: clean_opt(self.full_name),
            email: clean_opt(self.email),
            phone: clean_opt(self.phone),
            street_address: clean_opt(self.street_address),
            city: clean_opt(self.city),
            region: clean_opt(self.region),
            postal_code: clean_opt(self.postal_code),
            country: clean_opt(self.country),
            organization: clean_opt(self.organization),
            website_or_handle: clean_opt(self.website_or_handle),
            notes: clean_opt(self.notes),
            external_contact_id: clean_opt(self.external_contact_id),
        }
    }

    pub fn is_empty(&self) -> bool {
        self.full_name.is_none()
            && self.email.is_none()
            && self.phone.is_none()
            && self.street_address.is_none()
            && self.city.is_none()
            && self.region.is_none()
            && self.postal_code.is_none()
            && self.country.is_none()
            && self.organization.is_none()
            && self.website_or_handle.is_none()
            && self.notes.is_none()
            && self.external_contact_id.is_none()
    }

    pub fn into_opt(self) -> Option<Self> {
        let clean = self.sanitized();
        if clean.is_empty() { None } else { Some(clean) }
    }

    pub fn formatted_address(&self) -> Option<String> {
        let mut city_line = String::new();
        if let Some(c) = self.city.as_deref().filter(|s| !s.is_empty()) {
            city_line.push_str(c);
        }
        if let Some(r) = self.region.as_deref().filter(|s| !s.is_empty()) {
            if !city_line.is_empty() {
                city_line.push_str(", ");
            }
            city_line.push_str(r);
        }
        if let Some(z) = self.postal_code.as_deref().filter(|s| !s.is_empty()) {
            if !city_line.is_empty() {
                city_line.push(' ');
            }
            city_line.push_str(z);
        }

        let mut parts = Vec::new();
        if let Some(st) = self.street_address.as_deref().filter(|s| !s.is_empty()) {
            parts.push(st.to_string());
        }
        if !city_line.is_empty() {
            parts.push(city_line);
        }
        if let Some(co) = self.country.as_deref().filter(|s| !s.is_empty()) {
            parts.push(co.to_string());
        }
        if parts.is_empty() {
            None
        } else {
            Some(parts.join(", "))
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportedContactRecord {
    pub display_name: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pronouns: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub birth_year: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub birth_month: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub birth_day: Option<u32>,
    pub contact_info: ChartContactInfo,
}

fn escape_vcard_value(raw: &str) -> String {
    raw.replace('\\', "\\\\")
        .replace('\r', "")
        .replace('\n', "\\n")
        .replace(';', "\\;")
        .replace(',', "\\,")
}

fn unescape_vcard_value(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut chars = raw.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.peek().copied() {
                Some('n' | 'N') => {
                    chars.next();
                    out.push('\n');
                }
                Some('\\') => {
                    chars.next();
                    out.push('\\');
                }
                Some(';') => {
                    chars.next();
                    out.push(';');
                }
                Some(',') => {
                    chars.next();
                    out.push(',');
                }
                _ => out.push('\\'),
            }
        } else {
            out.push(c);
        }
    }
    out
}

fn split_unescaped_semicolons(raw: &str) -> Vec<String> {
    let mut parts = Vec::new();
    let mut cur = String::new();
    let mut escape = false;
    for ch in raw.chars() {
        if escape {
            cur.push('\\');
            cur.push(ch);
            escape = false;
            continue;
        }
        if ch == '\\' {
            escape = true;
            continue;
        }
        if ch == ';' {
            parts.push(unescape_vcard_value(cur.trim()));
            cur.clear();
        } else {
            cur.push(ch);
        }
    }
    if escape {
        cur.push('\\');
    }
    parts.push(unescape_vcard_value(cur.trim()));
    parts
}

/// Generates an RFC 6350 vCard 3.0 string from a PARABOLA chart's display label,
/// optional birth date (`year`/`month`/`day`), designation, and [`ChartContactInfo`].
pub fn export_vcard(
    display_name: &str,
    contact: &ChartContactInfo,
    birth_year: Option<i32>,
    birth_month: Option<u32>,
    birth_day: Option<u32>,
    designation: Option<&str>,
    pronouns: Option<&str>,
) -> String {
    let clean = contact.clone().sanitized();
    let fn_name = clean
        .full_name
        .clone()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| display_name.trim().to_string());
    let fn_final = if fn_name.is_empty() {
        "PARABOLA Contact".to_string()
    } else {
        fn_name
    };

    let name_parts: Vec<&str> = fn_final.split_whitespace().collect();
    let (given, family) = if name_parts.len() >= 2 {
        (
            name_parts[..name_parts.len() - 1].join(" "),
            name_parts[name_parts.len() - 1].to_string(),
        )
    } else {
        (fn_final.clone(), String::new())
    };

    let mut lines = Vec::new();
    lines.push("BEGIN:VCARD".to_string());
    lines.push("VERSION:3.0".to_string());
    lines.push(format!("FN:{}", escape_vcard_value(&fn_final)));
    lines.push(format!(
        "N:{};{};;;",
        escape_vcard_value(&family),
        escape_vcard_value(&given)
    ));

    if let Some(tel) = &clean.phone {
        lines.push(format!("TEL;TYPE=CELL:{}", tel.replace(['\r', '\n'], "")));
    }
    if let Some(email) = &clean.email {
        lines.push(format!("EMAIL;TYPE=INTERNET:{}", email.replace(['\r', '\n'], "")));
    }
    if clean.street_address.is_some()
        || clean.city.is_some()
        || clean.region.is_some()
        || clean.postal_code.is_some()
        || clean.country.is_some()
    {
        lines.push(format!(
            "ADR;TYPE=HOME:;;{};{};{};{};{}",
            escape_vcard_value(clean.street_address.as_deref().unwrap_or("")),
            escape_vcard_value(clean.city.as_deref().unwrap_or("")),
            escape_vcard_value(clean.region.as_deref().unwrap_or("")),
            escape_vcard_value(clean.postal_code.as_deref().unwrap_or("")),
            escape_vcard_value(clean.country.as_deref().unwrap_or("")),
        ));
    }
    if let Some(org) = &clean.organization {
        lines.push(format!("ORG:{}", escape_vcard_value(org)));
    }
    if let Some(url) = &clean.website_or_handle {
        lines.push(format!("URL:{}", url.replace(['\r', '\n'], "")));
    }
    if let (Some(y), Some(m), Some(d)) = (birth_year, birth_month, birth_day)
        && (1..=9999).contains(&y)
        && (1..=12).contains(&m)
        && (1..=31).contains(&d)
    {
        lines.push(format!("BDAY:{y:04}-{m:02}-{d:02}"));
    }

    let mut categories = vec!["PARABOLA".to_string()];
    if let Some(des) = designation.map(str::trim).filter(|s| !s.is_empty()) {
        categories.push(des.to_string());
    }
    lines.push(format!("CATEGORIES:{}", categories.join(",")));

    let mut note_parts = Vec::new();
    if let Some(n) = &clean.notes {
        note_parts.push(n.clone());
    }
    if let Some(p) = pronouns.map(str::trim).filter(|s| !s.is_empty()) {
        note_parts.push(format!("Pronouns: {p}"));
    }
    if !note_parts.is_empty() {
        lines.push(format!("NOTE:{}", escape_vcard_value(&note_parts.join(" | "))));
    }
    if let Some(uid) = &clean.external_contact_id {
        lines.push(format!("UID:{}", uid.replace(['\r', '\n'], "")));
    }
    lines.push("END:VCARD".to_string());

    lines.join("\r\n") + "\r\n"
}

fn unfold_vcard_lines(raw: &str) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    for raw_line in raw.replace("\r\n", "\n").replace('\r', "\n").split('\n') {
        if let Some(rest) = raw_line.strip_prefix(' ').or_else(|| raw_line.strip_prefix('\t')) {
            if let Some(last) = lines.last_mut() {
                last.push_str(rest);
                continue;
            }
        }
        let trimmed = raw_line.trim_end();
        if !trimmed.is_empty() {
            lines.push(trimmed.to_string());
        }
    }
    lines
}

fn parse_bday_value(raw: &str) -> (Option<i32>, Option<u32>, Option<u32>) {
    let digits_only: String = raw
        .trim()
        .split('T')
        .next()
        .unwrap_or("")
        .chars()
        .filter(|c| c.is_ascii_digit() || *c == '-')
        .collect();
    let dash_parts: Vec<&str> = digits_only.split('-').filter(|s| !s.is_empty()).collect();
    if dash_parts.len() >= 3
        && let (Ok(y), Ok(m), Ok(d)) = (
            dash_parts[0].parse::<i32>(),
            dash_parts[1].parse::<u32>(),
            dash_parts[2].parse::<u32>(),
        )
    {
        return (Some(y), Some(m), Some(d));
    }
    let compact: String = digits_only.chars().filter(|c| c.is_ascii_digit()).collect();
    if compact.len() >= 8
        && let (Ok(y), Ok(m), Ok(d)) = (
            compact[0..4].parse::<i32>(),
            compact[4..6].parse::<u32>(),
            compact[6..8].parse::<u32>(),
        )
    {
        return (Some(y), Some(m), Some(d));
    }
    (None, None, None)
}

/// Parses one or more contacts from an RFC 6350 / 3.0 / 4.0 `.vcf` payload.
pub fn parse_vcard_contacts(raw: &str) -> Result<Vec<ImportedContactRecord>, String> {
    let unfolded = unfold_vcard_lines(raw);
    let mut out = Vec::new();
    let mut current: Option<ImportedContactRecord> = None;

    for line in unfolded {
        let upper = line.to_ascii_uppercase();
        if upper == "BEGIN:VCARD" {
            current = Some(ImportedContactRecord::default());
            continue;
        }
        if upper == "END:VCARD" {
            if let Some(mut rec) = current.take() {
                if rec.display_name.trim().is_empty() {
                    rec.display_name = rec
                        .contact_info
                        .full_name
                        .clone()
                        .or_else(|| rec.contact_info.email.clone())
                        .or_else(|| rec.contact_info.phone.clone())
                        .unwrap_or_else(|| "Imported Contact".to_string());
                }
                if rec.contact_info.full_name.is_none() && !rec.display_name.is_empty() {
                    rec.contact_info.full_name = Some(rec.display_name.clone());
                }
                rec.contact_info = rec.contact_info.sanitized();
                out.push(rec);
            }
            continue;
        }

        let Some(rec) = current.as_mut() else {
            continue;
        };
        let Some((key_part, val_raw)) = line.split_once(':') else {
            continue;
        };
        let prop_name = key_part
            .split(';')
            .next()
            .unwrap_or("")
            .trim()
            .to_ascii_uppercase();
        let val = val_raw.trim();

        match prop_name.as_str() {
            "FN" => {
                let clean = unescape_vcard_value(val);
                if !clean.is_empty() {
                    rec.display_name = clean.clone();
                    rec.contact_info.full_name = Some(clean);
                }
            }
            "N" if rec.display_name.is_empty() => {
                let parts = split_unescaped_semicolons(val);
                let family = parts.first().map(String::as_str).unwrap_or("").trim();
                let given = parts.get(1).map(String::as_str).unwrap_or("").trim();
                let middle = parts.get(2).map(String::as_str).unwrap_or("").trim();
                let composed = [given, middle, family]
                    .into_iter()
                    .filter(|s| !s.is_empty())
                    .collect::<Vec<_>>()
                    .join(" ");
                if !composed.is_empty() {
                    rec.display_name = composed.clone();
                    rec.contact_info.full_name = Some(composed);
                }
            }
            "TEL" if rec.contact_info.phone.is_none() => {
                let clean = unescape_vcard_value(val);
                if !clean.is_empty() {
                    rec.contact_info.phone = Some(clean);
                }
            }
            "EMAIL" if rec.contact_info.email.is_none() => {
                let clean = unescape_vcard_value(val);
                if !clean.is_empty() {
                    rec.contact_info.email = Some(clean);
                }
            }
            "ADR" if rec.contact_info.street_address.is_none() && rec.contact_info.city.is_none() => {
                // RFC 6350: PO Box ; Extended ; Street ; Locality(City) ; Region ; PostalCode ; Country
                let parts = split_unescaped_semicolons(val);
                let street = parts
                    .get(2)
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                    .map(str::to_string);
                let city = parts
                    .get(3)
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                    .map(str::to_string);
                let region = parts
                    .get(4)
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                    .map(str::to_string);
                let postal = parts
                    .get(5)
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                    .map(str::to_string);
                let country = parts
                    .get(6)
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                    .map(str::to_string);
                rec.contact_info.street_address = street;
                rec.contact_info.city = city;
                rec.contact_info.region = region;
                rec.contact_info.postal_code = postal;
                rec.contact_info.country = country;
            }
            "ORG" => {
                let parts = split_unescaped_semicolons(val);
                let org = parts.into_iter().filter(|s| !s.is_empty()).collect::<Vec<_>>().join(" — ");
                if !org.is_empty() {
                    rec.contact_info.organization = Some(org);
                }
            }
            "URL" if rec.contact_info.website_or_handle.is_none() => {
                let clean = unescape_vcard_value(val);
                if !clean.is_empty() {
                    rec.contact_info.website_or_handle = Some(clean);
                }
            }
            "NOTE" => {
                let clean = unescape_vcard_value(val);
                if !clean.is_empty() {
                    rec.contact_info.notes = Some(clean);
                }
            }
            "UID" => {
                let clean = unescape_vcard_value(val);
                if !clean.is_empty() {
                    rec.contact_info.external_contact_id = Some(clean);
                }
            }
            "BDAY" => {
                let (y, m, d) = parse_bday_value(val);
                if y.is_some() {
                    rec.birth_year = y;
                    rec.birth_month = m;
                    rec.birth_day = d;
                }
            }
            "X-PRONOUNS" => {
                let clean = unescape_vcard_value(val);
                if !clean.is_empty() {
                    rec.pronouns = Some(clean);
                }
            }
            _ => {}
        }
    }

    if out.is_empty() {
        return Err("No valid VCARD entries found".to_string());
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vcard_roundtrip_and_multiline_unfolding_work() {
        let info = ChartContactInfo {
            full_name: Some("Ada Lovelace".to_string()),
            email: Some("ada@analyticalengine.org".to_string()),
            phone: Some("+44 20 7946 0958".to_string()),
            street_address: Some("12 St James's Square, Suite 4".to_string()),
            city: Some("London".to_string()),
            region: Some("Greater London".to_string()),
            postal_code: Some("SW1Y 4LB".to_string()),
            country: Some("UK".to_string()),
            organization: Some("Babbage Analytical Lab".to_string()),
            website_or_handle: Some("https://parabola.app/@ada".to_string()),
            notes: Some("Line 1\nPreferred afternoon check-ins".to_string()),
            external_contact_id: Some("contact-ada-001".to_string()),
        };

        let vcf = export_vcard(
            "Ada Lovelace",
            &info,
            Some(1815),
            Some(12),
            Some(10),
            Some("client"),
            Some("she/her"),
        );
        assert!(vcf.contains("BEGIN:VCARD"));
        assert!(vcf.contains("BDAY:1815-12-10"));
        assert!(vcf.contains("CATEGORIES:PARABOLA,client"));

        let parsed = parse_vcard_contacts(&vcf).expect("vCard parses");
        assert_eq!(parsed.len(), 1);
        let p = &parsed[0];
        assert_eq!(p.display_name, "Ada Lovelace");
        assert_eq!(p.birth_year, Some(1815));
        assert_eq!(p.birth_month, Some(12));
        assert_eq!(p.birth_day, Some(10));
        assert_eq!(p.contact_info.email.as_deref(), Some("ada@analyticalengine.org"));
        assert_eq!(p.contact_info.phone.as_deref(), Some("+44 20 7946 0958"));
        assert_eq!(p.contact_info.city.as_deref(), Some("London"));
        assert_eq!(p.contact_info.postal_code.as_deref(), Some("SW1Y 4LB"));
        assert_eq!(
            p.contact_info.street_address.as_deref(),
            Some("12 St James's Square, Suite 4")
        );

        let folded = "BEGIN:VCARD\r\nVERSION:4.0\r\nFN:Grace\r\n  Hopper\r\nBDAY:19061209\r\nADR;TYPE=HOME:;;100 Navy Yard;Arlington;VA;22202;US\r\nEND:VCARD\r\n";
        let folded_parsed = parse_vcard_contacts(folded).expect("folded vCard 4.0 parses");
        assert_eq!(folded_parsed[0].display_name, "Grace Hopper");
        assert_eq!(folded_parsed[0].birth_year, Some(1906));
        assert_eq!(folded_parsed[0].contact_info.region.as_deref(), Some("VA"));
    }
}
