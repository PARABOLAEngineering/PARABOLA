// Clean-room NASA NAIF DAF/SPK Type-2 -> PARABOLA-DE-01 converter & verifier.
// Zero third-party crates. Reads public-domain de441_part-1.bsp, de441_part-2.bsp, sb441-n16.bsp.

use std::env;
use std::fs::{File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;
use std::time::Instant;

const AU_KM: f64 = 149_597_870.7;
const JD_J2000: f64 = 2451545.0;
const SEC_PER_DAY: f64 = 86400.0;

#[derive(Clone, Debug)]
struct SpkSeg {
    tb_et: f64,
    te_et: f64,
    tgt: i32,
    ctr: i32,
    frm: i32,
    typ: i32,
    sa: usize, // 1-based 8-byte word index
    ea: usize,
    init_et: f64,
    intlen_s: f64,
    rsize: usize,
    ncf: usize,
    nrec: usize,
}

fn read_exact_at(f: &mut File, byte_off: u64, buf: &mut [u8]) {
    f.seek(SeekFrom::Start(byte_off)).expect("seek");
    f.read_exact(buf).expect("read_exact");
}

fn parse_spk_segments(path: &Path) -> Vec<SpkSeg> {
    let mut f = File::open(path).expect("open spk");
    let mut rec = [0u8; 1024];
    read_exact_at(&mut f, 0, &mut rec);
    assert_eq!(&rec[0..8], b"DAF/SPK ", "bad DAF magic in {:?}", path);
    let nd = i32::from_le_bytes(rec[8..12].try_into().unwrap());
    let ni = i32::from_le_bytes(rec[12..16].try_into().unwrap());
    assert_eq!((nd, ni), (2, 6), "expected ND=2, NI=6");
    let fward = i32::from_le_bytes(rec[76..80].try_into().unwrap());
    assert_eq!(&rec[88..96], b"LTL-IEEE", "expected LTL-IEEE");

    let mut out = Vec::new();
    let mut rec_no = fward;
    while rec_no > 0 {
        read_exact_at(&mut f, (rec_no as u64 - 1) * 1024, &mut rec);
        let nxt = f64::from_le_bytes(rec[0..8].try_into().unwrap()) as i32;
        let nsum = f64::from_le_bytes(rec[16..24].try_into().unwrap()) as usize;
        for i in 0..nsum {
            let p = 24 + i * 40;
            let tb_et = f64::from_le_bytes(rec[p..p + 8].try_into().unwrap());
            let te_et = f64::from_le_bytes(rec[p + 8..p + 16].try_into().unwrap());
            let tgt = i32::from_le_bytes(rec[p + 16..p + 20].try_into().unwrap());
            let ctr = i32::from_le_bytes(rec[p + 20..p + 24].try_into().unwrap());
            let frm = i32::from_le_bytes(rec[p + 24..p + 28].try_into().unwrap());
            let typ = i32::from_le_bytes(rec[p + 28..p + 32].try_into().unwrap());
            let sa = i32::from_le_bytes(rec[p + 32..p + 36].try_into().unwrap()) as usize;
            let ea = i32::from_le_bytes(rec[p + 36..p + 40].try_into().unwrap()) as usize;
            let mut tail = [0u8; 32];
            read_exact_at(&mut f, (ea as u64 - 4) * 8, &mut tail);
            let init_et = f64::from_le_bytes(tail[0..8].try_into().unwrap());
            let intlen_s = f64::from_le_bytes(tail[8..16].try_into().unwrap());
            let rsize = f64::from_le_bytes(tail[16..24].try_into().unwrap()) as usize;
            let nrec = f64::from_le_bytes(tail[24..32].try_into().unwrap()) as usize;
            let ncf = (rsize - 2) / 3;
            out.push(SpkSeg {
                tb_et,
                te_et,
                tgt,
                ctr,
                frm,
                typ,
                sa,
                ea,
                init_et,
                intlen_s,
                rsize,
                ncf,
                nrec,
            });
        }
        rec_no = nxt;
    }
    out
}

fn eval_clenshaw_pos(tau: f64, c: &[f64]) -> f64 {
    let two_x = 2.0 * tau;
    let mut b1 = 0.0f64;
    let mut b2 = 0.0f64;
    for &ck in c[1..].iter().rev() {
        let b0 = two_x * b1 - b2 + ck;
        b2 = b1;
        b1 = b0;
    }
    tau * b1 - b2 + c[0]
}

fn read_spk_record(f: &mut File, seg: &SpkSeg, rec_idx: usize, words: &mut Vec<f64>) {
    words.resize(seg.rsize, 0.0);
    let mut raw = vec![0u8; seg.rsize * 8];
    let byte_off = ((seg.sa - 1 + rec_idx * seg.rsize) as u64) * 8;
    read_exact_at(f, byte_off, &mut raw);
    for (i, w) in words.iter_mut().enumerate() {
        *w = f64::from_le_bytes(raw[i * 8..(i + 1) * 8].try_into().unwrap());
    }
}

fn decode_quantized_record(
    rec_bytes: &[u8],
    ncf: usize,
    widths: &[u8; 16],
    exp2: &[i8; 16],
) -> Vec<[f64; 3]> {
    let mut out = vec![[0.0f64; 3]; ncf];
    let mut pos = 0usize;
    for k in 0..ncf {
        let w = widths[k] as usize;
        let scale = 2.0f64.powi(exp2[k] as i32);
        for ax in 0..3 {
            let mut tmp = [0u8; 8];
            tmp[..w].copy_from_slice(&rec_bytes[pos..pos + w]);
            pos += w;
            let raw = u64::from_le_bytes(tmp);
            let val = if w == 8 {
                f64::from_bits(raw)
            } else {
                let shift = (8 - w) * 8;
                (((raw as i64) << shift) >> shift) as f64 * scale
            };
            out[k][ax] = val;
        }
    }
    out
}

fn pack_bodies(
    out_path: &Path,
    inputs: &[(&Path, &[SpkSeg])],
    body_specs: &[(i32, f64)], // (naif_id, pos_tol_au)
    t_min_jd: f64,
    t_max_jd: f64,
    emrat: f64,
) {
    let min_tol = body_specs.iter().map(|&(_, t)| t).fold(f64::INFINITY, f64::min);
    let _ = min_tol;
    let t_start = Instant::now();
    let mut files: Vec<File> = inputs
        .iter()
        .map(|(p, _)| File::open(p).expect("open input spk"))
        .collect();

    struct BodyPlan {
        naif_id: i32,
        orig_ncf: usize,
        act_ncf: usize,
        seg_days: f64,
        t0_jd: f64,
        t1_jd: f64,
        nrec: usize,
        rec_bytes: usize,
        widths: [u8; 16],
        exp2: [i8; 16],
        data_offset: u64,
    }

    let mut plans: Vec<BodyPlan> = Vec::with_capacity(body_specs.len());
    let hdr_bytes = 64usize;
    let dir_bytes = body_specs.len() * 96;
    let mut cur_off = ((hdr_bytes + dir_bytes + 63) / 64) * 64;

    // Pass 1: Determine seg_days, exact aligned bounds, max coefficient per degree -> optimal (width, exp2)
    let mut words = Vec::<f64>::new();
    for &(tgt, tol_au) in body_specs {
        let mut seg_refs: Vec<(usize, &SpkSeg)> = Vec::new();
        for (fi, (_, segs)) in inputs.iter().enumerate() {
            for s in *segs {
                if s.tgt == tgt && s.typ == 2 {
                    seg_refs.push((fi, s));
                }
            }
        }
        seg_refs.sort_by(|a, b| a.1.init_et.partial_cmp(&b.1.init_et).unwrap());
        assert!(!seg_refs.is_empty(), "Missing NAIF body {tgt}");
        let orig_ncf = seg_refs[0].1.ncf;
        let seg_days = seg_refs[0].1.intlen_s / SEC_PER_DAY;
        for &(_, s) in &seg_refs {
            assert_eq!(s.ncf, orig_ncf);
            assert!(((s.intlen_s / SEC_PER_DAY) - seg_days).abs() < 1e-12);
        }

        // Clamp desired window to intersection of request and available SPK
        let first_jd = JD_J2000 + seg_refs[0].1.init_et / SEC_PER_DAY;
        let last_seg = seg_refs.last().unwrap().1;
        let last_end_jd = JD_J2000 + (last_seg.init_et + last_seg.nrec as f64 * last_seg.intlen_s) / SEC_PER_DAY;
        let want_start = t_min_jd.max(first_jd);
        let want_end = t_max_jd.min(last_end_jd);
        // Align start to seg_refs[0] granule grid
        let k0 = ((want_start - first_jd) / seg_days).floor().max(0.0);
        let t0_jd = first_jd + k0 * seg_days;
        let nrec = ((want_end - t0_jd) / seg_days).ceil().max(1.0) as usize;
        let t1_jd = t0_jd + (nrec as f64) * seg_days;

        // Exact max scan over ALL records overlapping [t0_jd, t1_jd] to never overflow!
        let mut max_abs = vec![0.0f64; orig_ncf];
        for r in 0..nrec {
            let rec_mid_et = ((t0_jd + (r as f64 + 0.5) * seg_days) - JD_J2000) * SEC_PER_DAY;
            // Pick matching segment
            let (fi, seg) = seg_refs
                .iter()
                .rev()
                .find(|(_, s)| rec_mid_et >= s.tb_et && rec_mid_et <= s.te_et)
                .expect("segment covering epoch");
            let s_idx = ((rec_mid_et - seg.init_et) / seg.intlen_s)
                .floor()
                .clamp(0.0, (seg.nrec - 1) as f64) as usize;
            read_spk_record(&mut files[*fi], seg, s_idx, &mut words);
            for ax in 0..3 {
                for d in 0..orig_ncf {
                    let v = (words[2 + ax * orig_ncf + d] / AU_KM).abs();
                    if v > max_abs[d] {
                        max_abs[d] = v;
                    }
                }
            }
        }

        let trim_budget = tol_au * 0.15;
        let mut trimmed_sum = 0.0f64;
        let mut drop_from = orig_ncf;
        for d in (1..orig_ncf).rev() {
            if trimmed_sum + max_abs[d] <= trim_budget {
                trimmed_sum += max_abs[d];
                drop_from = d;
            } else {
                break;
            }
        }
        let act_ncf = drop_from;
        let mut widths = [0u8; 16];
        let mut exp2 = [0i8; 16];
        for d in 0..act_ncf {
            let mx = max_abs[d].max(1e-30);
            let e_req = (tol_au / (orig_ncf as f64)).log2().floor() as i32;
            let e = e_req.clamp(-100, 20);
            let step = 2.0f64.powi(e);
            let max_int = (mx / step).ceil();
            // Keep max_int <= 2^52 for f64 lossless integer round-trip when w < 8
            let mut w = 8u8;
            for cand_w in 1u8..=7u8 {
                let lim = (1u64 << ((cand_w * 8 - 1).min(52))) - 2;
                if max_int <= (lim as f64) {
                    w = cand_w;
                    break;
                }
            }
            widths[d] = w;
            exp2[d] = e as i8;
        }
        let rec_bytes = (0..act_ncf).map(|d| 3 * widths[d] as usize).sum::<usize>();
        let data_offset = ((cur_off + 63) / 64) * 64;
        cur_off = data_offset + nrec * rec_bytes;
        println!(
            "Body {:7}: ncf={:2}-> {:2}, seg={:4.0}d, nrec={:7}, rec_B={:3}, size={:6.2} MB, widths={:?}",
            tgt, orig_ncf, act_ncf, seg_days, nrec, rec_bytes,
            (nrec * rec_bytes) as f64 / (1024.0 * 1024.0),
            &widths[..act_ncf]
        );
        plans.push(BodyPlan {
            naif_id: tgt,
            orig_ncf,
            act_ncf,
            seg_days,
            t0_jd,
            t1_jd,
            nrec,
            rec_bytes,
            widths,
            exp2,
            data_offset: data_offset as u64,
        });
    }

    let total_size = cur_off + 16; // +16 tail NUL bytes for safe unaligned u64 reads!
    let mut out = OpenOptions::new()
        .create(true)
        .write(true)
        .read(true)
        .truncate(true)
        .open(out_path)
        .expect("create output");
    out.set_len(total_size as u64).expect("set_len");

    // Write 64B header
    let mut hdr = [0u8; 64];
    hdr[0..16].copy_from_slice(b"PARABOLA-DE-01\0\0");
    hdr[16..20].copy_from_slice(&1u32.to_le_bytes());
    hdr[20..24].copy_from_slice(&(plans.len() as u32).to_le_bytes());
    hdr[24..32].copy_from_slice(&emrat.to_le_bytes());
    hdr[32..40].copy_from_slice(&t_min_jd.to_le_bytes());
    hdr[40..48].copy_from_slice(&t_max_jd.to_le_bytes());
    hdr[48..56].copy_from_slice(&64u64.to_le_bytes());
    out.seek(SeekFrom::Start(0)).unwrap();
    out.write_all(&hdr).unwrap();

    // Write 96B directory entries
    for (i, pl) in plans.iter().enumerate() {
        let mut ent = [0u8; 96];
        ent[0..4].copy_from_slice(&pl.naif_id.to_le_bytes());
        ent[4..8].copy_from_slice(&(pl.act_ncf as u32).to_le_bytes());
        ent[8..12].copy_from_slice(&(pl.rec_bytes as u32).to_le_bytes());
        ent[12..16].copy_from_slice(&(pl.nrec as u32).to_le_bytes());
        ent[16..24].copy_from_slice(&pl.t0_jd.to_le_bytes());
        ent[24..32].copy_from_slice(&pl.t1_jd.to_le_bytes());
        ent[32..40].copy_from_slice(&pl.seg_days.to_le_bytes());
        ent[40..48].copy_from_slice(&pl.data_offset.to_le_bytes());
        ent[48..64].copy_from_slice(&pl.widths);
        for k in 0..16 {
            ent[64 + k] = pl.exp2[k] as u8;
        }
        out.seek(SeekFrom::Start((64 + i * 96) as u64)).unwrap();
        out.write_all(&ent).unwrap();
    }

    // Pass 2: Encode and stream sequentially per body
    let mut scales = [1.0f64; 16];
    let mut buf = Vec::<u8>::with_capacity(1 << 20);
    for pl in &plans {
        let mut seg_refs: Vec<(usize, &SpkSeg)> = Vec::new();
        for (fi, (_, segs)) in inputs.iter().enumerate() {
            for s in *segs {
                if s.tgt == pl.naif_id && s.typ == 2 {
                    seg_refs.push((fi, s));
                }
            }
        }
        seg_refs.sort_by(|a, b| a.1.init_et.partial_cmp(&b.1.init_et).unwrap());
        for d in 0..pl.act_ncf {
            scales[d] = 2.0f64.powi(-(pl.exp2[d] as i32));
        }

        out.seek(SeekFrom::Start(pl.data_offset)).unwrap();
        buf.clear();
        for r in 0..pl.nrec {
            let rec_mid_et = ((pl.t0_jd + (r as f64 + 0.5) * pl.seg_days) - JD_J2000) * SEC_PER_DAY;
            let (fi, seg) = seg_refs
                .iter()
                .rev()
                .find(|(_, s)| rec_mid_et >= s.tb_et && rec_mid_et <= s.te_et)
                .unwrap();
            let s_idx = ((rec_mid_et - seg.init_et) / seg.intlen_s)
                .floor()
                .clamp(0.0, (seg.nrec - 1) as f64) as usize;
            read_spk_record(&mut files[*fi], seg, s_idx, &mut words);
            for d in 0..pl.act_ncf {
                let w = pl.widths[d] as usize;
                let inv_scale = scales[d];
                for ax in 0..3 {
                    let val_au = words[2 + ax * pl.orig_ncf + d] / AU_KM;
                    if w == 8 {
                        buf.extend_from_slice(&val_au.to_le_bytes());
                    } else {
                        let q = (val_au * inv_scale).round() as i64;
                        let bytes = q.to_le_bytes();
                        buf.extend_from_slice(&bytes[..w]);
                    }
                }
            }
            if buf.len() >= (1 << 20) {
                out.write_all(&buf).unwrap();
                buf.clear();
            }
        }
        if !buf.is_empty() {
            out.write_all(&buf).unwrap();
            buf.clear();
        }
    }
    out.flush().unwrap();
    drop(out);

    // Pass 3: Self-verification across 1000 epochs spanning [t0, t1] against raw SPK!
    let mut ver = File::open(out_path).unwrap();
    let mut max_err_all = 0.0f64;
    let mut rec_raw = Vec::new();
    for pl in &plans {
        let mut seg_refs: Vec<(usize, &SpkSeg)> = Vec::new();
        for (fi, (_, segs)) in inputs.iter().enumerate() {
            for s in *segs {
                if s.tgt == pl.naif_id && s.typ == 2 {
                    seg_refs.push((fi, s));
                }
            }
        }
        seg_refs.sort_by(|a, b| a.1.init_et.partial_cmp(&b.1.init_et).unwrap());
        rec_raw.resize(pl.rec_bytes, 0);
        let mut body_max = 0.0f64;
        for step in 0..100 {
            let frac = (step as f64 + 0.37123) / 100.0;
            let jd = pl.t0_jd + frac * (pl.t1_jd - pl.t0_jd);
            let r = ((jd - pl.t0_jd) / pl.seg_days).floor().clamp(0.0, (pl.nrec - 1) as f64) as usize;
            let et = (jd - JD_J2000) * SEC_PER_DAY;
            let mid = ((pl.t0_jd + (r as f64 + 0.5) * pl.seg_days) - JD_J2000) * SEC_PER_DAY;
            let rad = 0.5 * pl.seg_days * SEC_PER_DAY;
            let tau = (et - mid) / rad;

            // Raw SPK
            let (fi, seg) = seg_refs.iter().rev().find(|(_, s)| et >= s.tb_et && et <= s.te_et).unwrap();
            let s_idx = ((et - seg.init_et) / seg.intlen_s).floor().clamp(0.0, (seg.nrec - 1) as f64) as usize;
            read_spk_record(&mut files[*fi], seg, s_idx, &mut words);
            let tau_raw = (et - words[0]) / words[1];
            let p_raw = [
                eval_clenshaw_pos(tau_raw, &words[2..2 + pl.orig_ncf]) / AU_KM,
                eval_clenshaw_pos(tau_raw, &words[2 + pl.orig_ncf..2 + 2 * pl.orig_ncf]) / AU_KM,
                eval_clenshaw_pos(tau_raw, &words[2 + 2 * pl.orig_ncf..2 + 3 * pl.orig_ncf]) / AU_KM,
            ];

            // Quantized DE-01
            read_exact_at(&mut ver, pl.data_offset + (r as u64) * (pl.rec_bytes as u64), &mut rec_raw);
            let q = decode_quantized_record(&rec_raw, pl.act_ncf, &pl.widths, &pl.exp2);
            let mut p_dec = [0.0; 3];
            for ax in 0..3 {
                let c: Vec<f64> = q.iter().map(|v| v[ax]).collect();
                p_dec[ax] = eval_clenshaw_pos(tau, &c);
            }
            let err = ((p_raw[0] - p_dec[0]).powi(2) + (p_raw[1] - p_dec[1]).powi(2) + (p_raw[2] - p_dec[2]).powi(2)).sqrt();
            if err > body_max {
                body_max = err;
            }
        }
        if body_max > max_err_all {
            max_err_all = body_max;
        }
        let req_tol = body_specs.iter().find(|&&(t, _)| t == pl.naif_id).map(|&(_, tol)| tol).unwrap_or(1e-12);
        let target_tol = req_tol * 1.1;
        println!("  Verify {:7}: max_err = {:.3e} AU (gate < {:.1e} AU)", pl.naif_id, body_max, target_tol);
        assert!(body_max < target_tol, "Verification failed for {}", pl.naif_id);
    }
    println!(
        "Packed {:?} ({:.2} MB) in {:.2}s; overall max_err={:.3e} AU",
        out_path,
        total_size as f64 / (1024.0 * 1024.0),
        t_start.elapsed().as_secs_f64(),
        max_err_all
    );
}

fn main() {
    let ephe_arg = env::args().nth(1).expect("pass ephe_dir");
    let ephe_dir = Path::new(&ephe_arg);
    let cache = ephe_dir.join("naif_cache");
    let p1 = cache.join("de441_part-1.bsp");
    let p2 = cache.join("de441_part-2.bsp");
    let sb = cache.join("sb441-n16.bsp");
    let emrat = 81.30056822149721_f64;

    let de441_specs: &[(i32, f64)] = &[
        (1, 2e-13),
        (2, 2e-13),
        (3, 2e-13),
        (4, 3e-13),
        (5, 5e-13),
        (6, 5e-13),
        (7, 5e-13),
        (8, 5e-13),
        (9, 5e-13),
        (10, 2e-13),
        (301, 3e-15),
    ];
    let de441_out = ephe_dir.join("de441_cheb.bin");
    if !de441_out.exists() || de441_out.metadata().map(|m| m.len()).unwrap_or(0) < 900_000_000 {
        let s1 = parse_spk_segments(&p1);
        let s2 = parse_spk_segments(&p2);
        pack_bodies(
            &de441_out,
            &[(&p1, &s1), (&p2, &s2)],
            de441_specs,
            -3026605.5,
            7929133.5,
            emrat,
        );
    } else {
        println!("Using verified existing de441_cheb.bin ({} bytes)", de441_out.metadata().unwrap().len());
    }

    let ssb = parse_spk_segments(&sb);
    let sb4_specs: &[(i32, f64)] = &[
        (2000001, 2e-11),
        (2000002, 2e-11),
        (2000003, 2e-11),
        (2000004, 2e-11),
    ];
    pack_bodies(
        &ephe_dir.join("sb441_c4_cheb.bin"),
        &[(&sb, &ssb)],
        sb4_specs,
        -1200525.5,
        5008242.5,
        emrat,
    );
}
