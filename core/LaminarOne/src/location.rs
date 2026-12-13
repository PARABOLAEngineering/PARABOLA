use std::collections::HashMap;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;

#[derive(Debug, Clone)]
pub struct City {
    pub name: String,
    pub admin1_code: String,
    pub country_code: String,
    pub latitude: f64,
    pub longitude: f64,
    pub population: u64,
}

pub struct LocationDB {
    cities_by_name: HashMap<String, Vec<City>>,
}

#[inline]
fn clean_tsv_cell(cell: &str) -> &str {
    let s = cell.trim_matches(|c| c == '\r' || c == ' ');
    if s.len() >= 2 && s.starts_with('"') && s.ends_with('"') {
        &s[1..s.len() - 1]
    } else {
        s
    }
}

impl LocationDB {
    /// Zero-dependency header-indexed TSV loader for `cities500.tsv`.
    pub fn new<P: AsRef<Path>>(path: P) -> Result<Self, Box<dyn std::error::Error>> {
        let file = File::open(path)?;
        let mut reader = BufReader::with_capacity(64 * 1024, file);
        let mut cities_by_name: HashMap<String, Vec<City>> = HashMap::new();

        let mut line = String::new();
        if reader.read_line(&mut line)? == 0 {
            return Ok(LocationDB { cities_by_name });
        }

        let header = line.trim_end_matches(&['\r', '\n'][..]);
        let mut idx_name = Some(0usize);
        let mut idx_admin1 = Some(1usize);
        let mut idx_country = Some(2usize);
        let mut idx_lat = Some(3usize);
        let mut idx_lon = Some(4usize);
        let mut idx_pop = Some(5usize);

        let mut recognized_header = false;
        for (idx, col) in header.split('\t').enumerate() {
            match clean_tsv_cell(col) {
                "name" => {
                    idx_name = Some(idx);
                    recognized_header = true;
                }
                "admin1_code" => idx_admin1 = Some(idx),
                "country_code" => idx_country = Some(idx),
                "latitude" => idx_lat = Some(idx),
                "longitude" => idx_lon = Some(idx),
                "population" => idx_pop = Some(idx),
                _ => {}
            }
        }
        if !recognized_header {
            // Treat first line as data if header wasn't present
            Self::ingest_tsv_row(
                header,
                idx_name,
                idx_admin1,
                idx_country,
                idx_lat,
                idx_lon,
                idx_pop,
                &mut cities_by_name,
            );
        }

        loop {
            line.clear();
            let n = reader.read_line(&mut line)?;
            if n == 0 {
                break;
            }
            let raw = line.trim_end_matches(&['\r', '\n'][..]);
            if raw.is_empty() {
                continue;
            }
            Self::ingest_tsv_row(
                raw,
                idx_name,
                idx_admin1,
                idx_country,
                idx_lat,
                idx_lon,
                idx_pop,
                &mut cities_by_name,
            );
        }

        Ok(LocationDB { cities_by_name })
    }

    #[allow(clippy::too_many_arguments)]
    fn ingest_tsv_row(
        raw: &str,
        idx_name: Option<usize>,
        idx_admin1: Option<usize>,
        idx_country: Option<usize>,
        idx_lat: Option<usize>,
        idx_lon: Option<usize>,
        idx_pop: Option<usize>,
        cities_by_name: &mut HashMap<String, Vec<City>>,
    ) {
        let mut cols: [&str; 16] = [""; 16];
        let mut count = 0usize;
        for cell in raw.split('\t') {
            if count < cols.len() {
                cols[count] = clean_tsv_cell(cell);
                count += 1;
            } else {
                break;
            }
        }

        let get_col = |opt: Option<usize>| -> Option<&str> {
            opt.and_then(|i| if i < count { Some(cols[i]) } else { None })
        };

        let Some(name_s) = get_col(idx_name).filter(|s| !s.is_empty()) else {
            return;
        };
        let Some(lat_s) = get_col(idx_lat) else { return };
        let Some(lon_s) = get_col(idx_lon) else { return };
        let Ok(latitude) = lat_s.parse::<f64>() else {
            return;
        };
        let Ok(longitude) = lon_s.parse::<f64>() else {
            return;
        };
        let population = get_col(idx_pop)
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(0);

        let key = name_s.to_lowercase();
        let city = City {
            name: name_s.to_string(),
            admin1_code: get_col(idx_admin1).unwrap_or("").to_string(),
            country_code: get_col(idx_country).unwrap_or("").to_string(),
            latitude,
            longitude,
            population,
        };
        cities_by_name.entry(key).or_default().push(city);
    }

    pub fn lookup(&self, name: &str) -> Option<&City> {
        self.cities_by_name.get(&name.to_lowercase()).and_then(|list| {
            list.iter().max_by_key(|c| c.population)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn parses_tsv_headers_crlf_and_skips_malformed_rows() {
        let dir = std::env::temp_dir().join("laminar_loc_tsv_test");
        let _ = std::fs::create_dir_all(&dir);
        let p = dir.join("cities_sample.tsv");
        {
            let mut f = File::create(&p).unwrap();
            write!(
                f,
                "name\tadmin1_code\tcountry_code\tlatitude\tlongitude\tpopulation\r\n\
                 Springfield\tIL\tUS\t39.7817\t-89.6501\t114394\r\n\
                 BadRowMissingCols\tXX\r\n\
                 Springfield\tMO\tUS\t37.2090\t-93.2923\t169176\r\n\
                 London\tENG\tGB\t51.50853\t-0.12574\t8961989\r\n"
            )
            .unwrap();
        }
        let db = LocationDB::new(&p).unwrap();
        let sp = db.lookup("springfield").unwrap();
        assert_eq!(sp.admin1_code, "MO");
        assert_eq!(sp.population, 169176);
        let lon = db.lookup("LONDON").unwrap();
        assert!((lon.latitude - 51.50853).abs() < 1e-5);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
