use std::{
    collections::HashMap,
    env, fs,
    fs::File,
    io::{BufRead, BufReader, BufWriter, Write},
    path::{Path, PathBuf},
};

fn main() {
    let out = PathBuf::from(env::var("OUT_DIR").unwrap());
    let dest = out.join("location.soa.bin");

    println!("cargo:rerun-if-changed=../../location.tsv");
    println!("cargo:rerun-if-changed=../../location.soa.bin");
    println!("cargo:rerun-if-env-changed=PARABOLA_REBUILD_LOCATION_SOA");

    let force_rebuild = env::var("PARABOLA_REBUILD_LOCATION_SOA").as_deref() == Ok("1");
    let prebuilt = Path::new("../../location.soa.bin");

    if !force_rebuild && prebuilt.is_file() {
        fs::copy(prebuilt, &dest).expect("failed to copy location.soa.bin");
    } else {
        build_location_soa_from_tsv(Path::new("../../location.tsv"), &dest);
    }
}

fn intern_nul_terminated(value: &str, blob: &mut Vec<u8>, map: &mut HashMap<String, u16>) -> u16 {
    if let Some(&offset) = map.get(value) {
        return offset;
    }
    let offset = u16::try_from(blob.len()).expect("interned string blob exceeds u16::MAX");
    blob.extend_from_slice(value.as_bytes());
    blob.push(0);
    map.insert(value.to_string(), offset);
    offset
}

fn build_location_soa_from_tsv(tsv_path: &Path, out_path: &Path) {
    let file = File::open(tsv_path).expect("failed to open location.tsv to build location.soa.bin");
    let reader = BufReader::new(file);

    let mut lat = Vec::<f32>::with_capacity(33_000);
    let mut lon = Vec::<f32>::with_capacity(33_000);
    let mut pop = Vec::<u32>::with_capacity(33_000);
    let mut cc = Vec::<u8>::with_capacity(66_000);
    let mut name_offset = Vec::<u32>::with_capacity(33_000);
    let mut name_len = Vec::<u16>::with_capacity(33_000);
    let mut tz_offset = Vec::<u16>::with_capacity(33_000);
    let mut admin1_offset = Vec::<u16>::with_capacity(33_000);

    let mut names_blob = Vec::<u8>::with_capacity(320_000);
    let mut tz_blob = Vec::<u8>::with_capacity(8_192);
    let mut admin1_blob = Vec::<u8>::with_capacity(2_048);
    let mut tz_map = HashMap::<String, u16>::new();
    let mut admin1_map = HashMap::<String, u16>::new();

    for (line_idx, line_res) in reader.lines().enumerate() {
        let line = line_res.expect("failed reading location.tsv");
        let trimmed = line.trim_end_matches(['\r', '\n']);
        if trimmed.is_empty() {
            continue;
        }
        if line_idx == 0 && trimmed.starts_with("geonameid\t") {
            continue;
        }
        let cols: Vec<&str> = trimmed.split('\t').collect();
        if cols.len() < 18 {
            continue;
        }

        let name = cols[1];
        let lat_val: f32 = cols[4].parse().unwrap_or(0.0);
        let lon_val: f32 = cols[5].parse().unwrap_or(0.0);
        let country_bytes = cols[8].as_bytes();
        let cc0 = *country_bytes.first().unwrap_or(&b' ');
        let cc1 = *country_bytes.get(1).unwrap_or(&b' ');
        let admin1 = cols[10];
        let pop_val: u32 = cols[14].parse().unwrap_or(0);
        let tz = if cols[17].is_empty() { "UTC" } else { cols[17] };

        let n_off = u32::try_from(names_blob.len()).expect("names_blob exceeds u32::MAX");
        let n_len = u16::try_from(name.len()).expect("city name exceeds u16::MAX");
        names_blob.extend_from_slice(name.as_bytes());

        let t_off = intern_nul_terminated(tz, &mut tz_blob, &mut tz_map);
        let a_off = intern_nul_terminated(admin1, &mut admin1_blob, &mut admin1_map);

        lat.push(lat_val);
        lon.push(lon_val);
        pop.push(pop_val);
        cc.push(cc0);
        cc.push(cc1);
        name_offset.push(n_off);
        name_len.push(n_len);
        tz_offset.push(t_off);
        admin1_offset.push(a_off);
    }

    let count = u32::try_from(lat.len()).expect("location count exceeds u32::MAX");
    let names_len = u32::try_from(names_blob.len()).expect("names_blob exceeds u32::MAX");
    let tz_len = u32::try_from(tz_blob.len()).expect("tz_blob exceeds u32::MAX");
    let admin1_len = u32::try_from(admin1_blob.len()).expect("admin1_blob exceeds u32::MAX");

    let out_file = File::create(out_path).expect("failed creating generated location.soa.bin");
    let mut w = BufWriter::new(out_file);

    w.write_all(&count.to_le_bytes()).unwrap();
    w.write_all(&names_len.to_le_bytes()).unwrap();
    w.write_all(&tz_len.to_le_bytes()).unwrap();
    w.write_all(&admin1_len.to_le_bytes()).unwrap();

    for v in &lat {
        w.write_all(&v.to_le_bytes()).unwrap();
    }
    for v in &lon {
        w.write_all(&v.to_le_bytes()).unwrap();
    }
    for v in &pop {
        w.write_all(&v.to_le_bytes()).unwrap();
    }
    w.write_all(&cc).unwrap();
    for v in &name_offset {
        w.write_all(&v.to_le_bytes()).unwrap();
    }
    for v in &name_len {
        w.write_all(&v.to_le_bytes()).unwrap();
    }
    for v in &tz_offset {
        w.write_all(&v.to_le_bytes()).unwrap();
    }
    for v in &admin1_offset {
        w.write_all(&v.to_le_bytes()).unwrap();
    }

    w.write_all(&names_blob).unwrap();
    w.write_all(&tz_blob).unwrap();
    w.write_all(&admin1_blob).unwrap();
    w.flush().unwrap();
}
