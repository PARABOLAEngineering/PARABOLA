//! Zero-copy memory-mapped `PARABOLA-EPHE-00` archive & binary ephemeris decoders (Apache-2.0).
//!
//! Reads NASA/JPL derived Chebyshev containers (`PARABOLA-DE-01`, `PARABOLA-AST-01`,
//! `PARABOLA-CTR-01`), native NAIF SPK Type 2 (`de440.bsp`), USNO/IERS time tables
//! (`tai-utc.dat`, `eop_ut1_utc.tsv`, `deltat_usno.tsv`), and `fk6_stars.tsv` strictly
//! from clean-room sources via wait-free `AtomicPtr` access after mounting.

#![allow(clippy::too_many_arguments)]

use std::collections::HashMap;
use std::ffi::CStr;
#[cfg(unix)]
use std::fs::File;
use std::os::raw::{c_char, c_int};
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::Mutex;
use std::sync::atomic::{AtomicPtr, Ordering};

use crate::cz_codec::{BLOB_GEN, ParCz01Archive, crc32_ieee, parse_cz01, pow2_i8, span_fits};
use crate::simd_cheb::eval_cheb3_pos_vel;

#[derive(Debug, Clone, Copy)]
struct Span {
    off: usize,
    len: usize,
}

impl Span {
    #[inline]
    fn slice<'a>(self, root: &'a [u8]) -> &'a [u8] {
        &root[self.off..self.off + self.len]
    }
}

pub(crate) struct MappedRegion {
    ptr: *const u8,
    len: usize,
    #[cfg(unix)]
    map_ptr: *mut std::ffi::c_void,
    #[cfg(unix)]
    map_len: usize,
    #[cfg(unix)]
    is_mmap: bool,
}

unsafe impl Send for MappedRegion {}
unsafe impl Sync for MappedRegion {}

impl MappedRegion {
    fn open(path: &Path) -> Result<Self, String> {
        Self::open_with_env(path, "PARABOLA_EPHE_BLOB")
    }

    /// Maps `path`; when `<env>_PATH` or `<env>` names this file, `<env>_OFFSET` /
    /// `<env>_LEN` select a slice of it (an uncompressed asset inside an APK).
    pub(crate) fn open_with_env(path: &Path, env: &str) -> Result<Self, String> {
        #[cfg(unix)]
        {
            use std::io::{Read, Seek, SeekFrom};
            use std::os::unix::io::AsRawFd;
            let mut file = File::open(path).map_err(|e| format!("open {}: {e}", path.display()))?;
            let meta = file
                .metadata()
                .map_err(|e| format!("stat {}: {e}", path.display()))?;
            let file_len = meta.len();
            let mut slice_off: u64 = 0;
            let mut slice_len_override: Option<usize> = None;
            for env_key in [format!("{env}_PATH"), env.to_string()] {
                if let Some(env_val) = std::env::var_os(&env_key) {
                    if env_val.is_empty() {
                        continue;
                    }
                    let env_path = Path::new(&env_val);
                    let same = env_path == path
                        || std::fs::canonicalize(env_path)
                            .ok()
                            .zip(std::fs::canonicalize(path).ok())
                            .map(|(a, b)| a == b)
                            .unwrap_or(false);
                    if same {
                        if let Ok(off_str) = std::env::var(format!("{env}_OFFSET")) {
                            if let Ok(v) = off_str.trim().parse::<u64>() {
                                slice_off = v;
                            }
                        }
                        if let Ok(len_str) = std::env::var(format!("{env}_LEN")) {
                            if let Ok(v) = len_str.trim().parse::<usize>() {
                                if v > 0 {
                                    slice_len_override = Some(v);
                                }
                            }
                        }
                        break;
                    }
                }
            }
            let avail_u64 = file_len
                .checked_sub(slice_off)
                .ok_or_else(|| "PARABOLA_EPHE_BLOB_OFFSET exceeds file size".to_string())?;
            let avail_usize =
                usize::try_from(avail_u64).map_err(|_| "blob exceeds usize".to_string())?;
            let len = match slice_len_override {
                Some(v) => {
                    if v > avail_usize {
                        return Err(
                            "PARABOLA_EPHE_BLOB_LEN exceeds remaining file size".to_string()
                        );
                    }
                    v
                }
                None => avail_usize,
            };
            if len < 56 {
                return Err("blob file smaller than 56-byte header".to_string());
            }
            const PROT_READ: c_int = 1;
            const MAP_SHARED: c_int = 1;
            const MAP_FAILED: *mut std::ffi::c_void = !0usize as *mut std::ffi::c_void;
            const MAX_HEAP_FALLBACK_BYTES: usize = 32 * 1024 * 1024;
            unsafe extern "C" {
                fn getpagesize() -> c_int;
                fn madvise(addr: *mut std::ffi::c_void, len: usize, advice: c_int) -> c_int;
            }
            let page_size = unsafe { getpagesize() }.max(4096) as u64;
            let page_off = (slice_off / page_size) * page_size;
            let delta = (slice_off - page_off) as usize;
            let map_len = delta
                .checked_add(len)
                .ok_or_else(|| "mmap length overflow".to_string())?;
            // libc::off_t is 64-bit on musl/LFS and 32-bit on bionic armv7; a hand-written
            // signature got that wrong on 32-bit, so mmap failed and the blob never loaded.
            let mmap_off =
                libc::off_t::try_from(page_off).map_err(|_| "mmap offset overflow".to_string())?;
            let addr = unsafe {
                libc::mmap(
                    ptr::null_mut(),
                    map_len,
                    PROT_READ,
                    MAP_SHARED,
                    file.as_raw_fd(),
                    mmap_off,
                )
            };
            if addr != MAP_FAILED && !addr.is_null() {
                const MADV_RANDOM: c_int = 1;
                unsafe {
                    let _ = madvise(addr, map_len, MADV_RANDOM);
                }
                let data_ptr = unsafe { (addr as *const u8).add(delta) };
                return Ok(Self {
                    ptr: data_ptr,
                    len,
                    map_ptr: addr,
                    map_len,
                    is_mmap: true,
                });
            }
            if len > MAX_HEAP_FALLBACK_BYTES {
                return Err(format!(
                    "mmap {} failed and {} bytes exceeds 32 MiB heap fallback limit",
                    path.display(),
                    len
                ));
            }
            // Fallback to bounded heap read if mmap is disallowed on virtual fs
            file.seek(SeekFrom::Start(slice_off))
                .map_err(|e| format!("seek {}: {e}", path.display()))?;
            let mut bytes = vec![0u8; len];
            file.read_exact(&mut bytes)
                .map_err(|e| format!("read {}: {e}", path.display()))?;
            let boxed = bytes.into_boxed_slice();
            let b_len = boxed.len();
            let b_ptr = Box::into_raw(boxed) as *const u8;
            Ok(Self {
                ptr: b_ptr,
                len: b_len,
                map_ptr: ptr::null_mut(),
                map_len: 0,
                is_mmap: false,
            })
        }
        #[cfg(not(unix))]
        {
            let bytes = std::fs::read(path).map_err(|e| format!("read {}: {e}", path.display()))?;
            if bytes.len() < 56 {
                return Err("blob file smaller than 56-byte header".to_string());
            }
            let boxed = bytes.into_boxed_slice();
            let len = boxed.len();
            let ptr = Box::into_raw(boxed) as *const u8;
            Ok(Self { ptr, len })
        }
    }

    /// Takes ownership of `bytes` as the backing store — the path for hosts with no
    /// usable filesystem (WASM), where the embedder hands over a fetched pack. Lives
    /// for the process lifetime, like the mounted-file regions.
    fn from_bytes(bytes: Vec<u8>) -> Result<Self, String> {
        if bytes.len() < 56 {
            return Err("blob smaller than 56-byte header".to_string());
        }
        let boxed = bytes.into_boxed_slice();
        let len = boxed.len();
        let ptr = Box::into_raw(boxed) as *const u8;
        #[cfg(unix)]
        return Ok(Self {
            ptr,
            len,
            map_ptr: ptr::null_mut(),
            map_len: 0,
            is_mmap: false,
        });
        #[cfg(not(unix))]
        Ok(Self { ptr, len })
    }

    #[inline]
    pub(crate) fn as_slice(&self) -> &[u8] {
        unsafe { std::slice::from_raw_parts(self.ptr, self.len) }
    }
}

impl Drop for MappedRegion {
    fn drop(&mut self) {
        #[cfg(unix)]
        if self.is_mmap {
            unsafe extern "C" {
                fn munmap(addr: *mut std::ffi::c_void, len: usize) -> c_int;
            }
            unsafe {
                let _ = munmap(self.map_ptr, self.map_len);
            }
            return;
        }
        unsafe {
            let slice_ptr = ptr::slice_from_raw_parts_mut(self.ptr as *mut u8, self.len);
            drop(Box::from_raw(slice_ptr));
        }
    }
}

#[derive(Debug, Clone)]
pub(crate) struct ParDe01Body {
    pub naif_id: i32,
    pub act_ncf: usize,
    pub rec_bytes: usize,
    pub nrec: usize,
    pub t0_jd: f64,
    pub t1_jd: f64,
    pub seg_days: f64,
    pub inv_half_seg: f64,
    pub data_off: usize,
    pub widths: [u8; 16],
    pub scales: [f64; 16],
}

#[derive(Debug, Clone)]
pub(crate) struct ParDe01Archive {
    span: Span,
    pub emrat: f64,
    pub t0_jd: f64,
    pub t1_jd: f64,
    pub bodies: Vec<ParDe01Body>,
    by_naif: HashMap<i32, usize>,
}

#[derive(Debug, Clone)]
pub(crate) struct Ast300Entry {
    pub mpc_id: u32,
    pub naif_id: u32,
    pub data_rel_off: usize,
    pub t0_jd: f64,
    pub t1_jd: f64,
    pub step_days: u16,
    pub nseg: u16,
    pub ncf: usize,
    pub orbit_class: u8,
    pub scales: [f64; 12],
    pub name: String,
}

#[derive(Debug, Clone)]
pub(crate) struct ParAst300Archive {
    span: Span,
    pub t0_jd: f64,
    pub t1_jd: f64,
    pub data_off: usize,
    pub entries: Vec<Ast300Entry>,
    pub by_mpc: HashMap<u32, usize>,
}

#[derive(Debug, Clone)]
pub(crate) struct CentaurEntry {
    pub body_id: u32,
    pub naif_id: u32,
    pub t0_jd: f64,
    pub t1_jd: f64,
    pub seg_days: f64,
    pub nrec: usize,
    pub ncf: usize,
    pub data_off: usize,
}

#[derive(Debug, Clone)]
pub(crate) struct ParCentaursArchive {
    span: Span,
    pub entries: Vec<CentaurEntry>,
    by_body: HashMap<u32, usize>,
}

#[derive(Debug, Clone)]
pub(crate) struct SpkSegType2 {
    pub target: i32,
    pub center: i32,
    pub t0_sec: f64,
    pub t1_sec: f64,
    pub array_start_byte: usize,
    pub init_sec: f64,
    pub intlen_sec: f64,
    pub rsize: usize,
    pub nrec: usize,
    pub ncf: usize,
}

#[derive(Debug, Clone)]
pub(crate) struct SpkType2Archive {
    span: Span,
    pub segs: Vec<SpkSegType2>,
}

#[derive(Debug, Clone, Copy)]
pub(crate) struct TaiUtcStep {
    pub jd: f64,
    pub base_sec: f64,
    pub mjd0: f64,
    pub drift: f64,
}

#[derive(Debug, Clone, Copy)]
pub(crate) struct EopRow {
    pub mjd: f64,
    pub x_arcsec: f64,
    pub y_arcsec: f64,
    pub ut1_utc_sec: f64,
}

#[derive(Debug, Clone)]
pub(crate) struct StarRow {
    pub key: String,
    pub name: String,
    pub ra_deg: f64,
    pub dec_deg: f64,
    pub pm_ra_mas_yr: f64,
    pub pm_dec_mas_yr: f64,
    pub plx_mas: f64,
    pub rv_kms: f64,
    pub vmag: f64,
}

pub(crate) struct EpheBlob {
    backing: MappedRegion,
    pub canonical_path: String,
    pub is_external: bool,
    pub start_year: i32,
    pub end_year: i32,
    pub entry_count: u32,
    pub size_bytes: u64,
    pub de441: Option<ParDe01Archive>,
    pub sb441: Option<ParDe01Archive>,
    pub de440_spk: Option<SpkType2Archive>,
    pub ast300: Option<ParAst300Archive>,
    pub de441_cz: Option<ParCz01Archive>,
    pub sb441_cz: Option<ParCz01Archive>,
    pub ast300_cz: Option<ParCz01Archive>,
    pub centaurs: Option<ParCentaursArchive>,
    pub tai_utc: Vec<TaiUtcStep>,
    pub eop: Vec<EopRow>,
    pub deltat_usno: Vec<(f64, f64)>,
    pub stars_list: Vec<StarRow>,
    pub stars_index: HashMap<String, usize>,
}

#[inline]
fn le_u32(b: &[u8], o: usize) -> u32 {
    u32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

#[inline]
fn le_i32(b: &[u8], o: usize) -> i32 {
    i32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

#[inline]
fn le_u16(b: &[u8], o: usize) -> u16 {
    u16::from_le_bytes(b[o..o + 2].try_into().unwrap())
}

#[inline]
fn le_u64(b: &[u8], o: usize) -> u64 {
    u64::from_le_bytes(b[o..o + 8].try_into().unwrap())
}

#[inline]
fn le_f64(b: &[u8], o: usize) -> f64 {
    f64::from_le_bytes(b[o..o + 8].try_into().unwrap())
}

fn parse_de01(root: &[u8], span: Span) -> Result<ParDe01Archive, String> {
    let b = span.slice(root);
    if b.len() < 64 || &b[0..14] != b"PARABOLA-DE-01" {
        return Err("Invalid PARABOLA-DE-01 header".to_string());
    }
    let count = le_u32(b, 20) as usize;
    let emrat = le_f64(b, 24);
    let t0_jd = le_f64(b, 32);
    let t1_jd = le_f64(b, 40);
    let dir_off = le_u64(b, 48) as usize;
    if !span_fits(dir_off, count, 96, b.len()) {
        return Err("PARABOLA-DE-01 directory out of bounds".to_string());
    }
    let mut bodies = Vec::with_capacity(count);
    for i in 0..count {
        let o = dir_off + i * 96;
        let naif_id = le_i32(b, o);
        let act_ncf = le_u32(b, o + 4) as usize;
        let rec_bytes = le_u32(b, o + 8) as usize;
        let nrec = le_u32(b, o + 12) as usize;
        let bt0 = le_f64(b, o + 16);
        let bt1 = le_f64(b, o + 24);
        let seg_days = le_f64(b, o + 32);
        let data_off = le_u64(b, o + 40) as usize;
        if act_ncf == 0 || act_ncf > 16 || !span_fits(data_off, nrec, rec_bytes, b.len()) {
            return Err(format!(
                "PARABOLA-DE-01 body {naif_id} record out of bounds"
            ));
        }
        let mut widths = [0u8; 16];
        widths.copy_from_slice(&b[o + 48..o + 64]);
        // Each record must hold all 3 * act_ncf coefficients, so eval never reads outside it.
        let coef_bytes: usize = widths[..act_ncf].iter().map(|&w| w as usize).sum::<usize>() * 3;
        if widths.iter().any(|&w| w > 8) || coef_bytes > rec_bytes {
            return Err(format!(
                "PARABOLA-DE-01 body {naif_id} coefficient widths invalid"
            ));
        }
        let mut scales = [1.0f64; 16];
        for k in 0..16 {
            let exp = b[o + 64 + k] as i8;
            scales[k] = if widths[k] == 8 || widths[k] == 0 {
                1.0
            } else {
                pow2_i8(exp)
            };
        }
        bodies.push(ParDe01Body {
            naif_id,
            act_ncf,
            rec_bytes,
            nrec,
            t0_jd: bt0,
            t1_jd: bt1,
            seg_days,
            inv_half_seg: 2.0 / seg_days,
            data_off,
            widths,
            scales,
        });
    }
    let mut by_naif = HashMap::with_capacity(bodies.len());
    for (i, bd) in bodies.iter().enumerate() {
        by_naif.entry(bd.naif_id).or_insert(i); // first match wins, like the old linear find
    }
    Ok(ParDe01Archive {
        span,
        emrat,
        t0_jd,
        t1_jd,
        bodies,
        by_naif,
    })
}

impl ParDe01Archive {
    #[inline]
    pub fn has_body_at(&self, naif_id: i32, jd_tdb: f64) -> Option<(f64, f64)> {
        self.bodies
            .get(*self.by_naif.get(&naif_id)?)
            .filter(|b| jd_tdb >= b.t0_jd && jd_tdb <= b.t1_jd)
            .map(|b| (b.t0_jd, b.t1_jd))
    }

    #[inline]
    pub fn span_for(&self, naif_id: i32) -> Option<(f64, f64)> {
        self.bodies
            .get(*self.by_naif.get(&naif_id)?)
            .map(|b| (b.t0_jd, b.t1_jd))
    }

    pub fn eval_raw(&self, root: &[u8], naif_id: i32, jd_tdb: f64) -> Option<([f64; 3], [f64; 3])> {
        self.eval_raw_offset(root, naif_id, jd_tdb, 0.0)
    }

    pub fn eval_raw_offset(
        &self,
        root: &[u8],
        naif_id: i32,
        jd_tdb: f64,
        dt_offset: f64,
    ) -> Option<([f64; 3], [f64; 3])> {
        let meta = self.bodies.get(*self.by_naif.get(&naif_id)?)?;
        let t_eff = jd_tdb + dt_offset;
        if !t_eff.is_finite() || t_eff < meta.t0_jd || t_eff > meta.t1_jd || meta.nrec == 0 {
            return None;
        }
        let raw_idx = ((t_eff - meta.t0_jd) / meta.seg_days).floor();
        let idx = (raw_idx.max(0.0) as usize).min(meta.nrec - 1);
        let s0 = meta.t0_jd + (idx as f64) * meta.seg_days;
        let x = (((jd_tdb - s0) + dt_offset) * meta.inv_half_seg - 1.0).clamp(-1.0, 1.0);

        let bytes = self.span.slice(root);
        let rec_off = meta
            .data_off
            .checked_add(idx.checked_mul(meta.rec_bytes)?)?;
        let rec_end = rec_off.checked_add(meta.rec_bytes)?;
        if rec_end > bytes.len() {
            return None;
        }
        let ncf = meta.act_ncf;
        let mut cx = [0.0f64; 16];
        let mut cy = [0.0f64; 16];
        let mut cz = [0.0f64; 16];
        let mut pos = rec_off;

        let has_slop = bytes.len() - rec_end >= 8;
        for k in 0..ncf {
            let w = meta.widths[k] as usize;
            let scale = meta.scales[k];
            for ax in 0..3 {
                let val = if w == 8 {
                    let bits = if has_slop || pos + 8 <= bytes.len() {
                        u64::from_le_bytes(bytes[pos..pos + 8].try_into().unwrap())
                    } else {
                        let mut tmp = [0u8; 8];
                        let rem = bytes.len() - pos;
                        tmp[..rem].copy_from_slice(&bytes[pos..pos + rem]);
                        u64::from_le_bytes(tmp)
                    };
                    f64::from_bits(bits)
                } else if w == 0 {
                    0.0
                } else {
                    let raw_u64 = if has_slop || pos + 8 <= bytes.len() {
                        u64::from_le_bytes(bytes[pos..pos + 8].try_into().unwrap())
                    } else {
                        let mut tmp = [0u8; 8];
                        let rem = (bytes.len() - pos).min(w);
                        tmp[..rem].copy_from_slice(&bytes[pos..pos + rem]);
                        u64::from_le_bytes(tmp)
                    };
                    let shift = 64 - (w as u32) * 8;
                    let signed = ((raw_u64 << shift) as i64) >> shift;
                    (signed as f64) * scale
                };
                match ax {
                    0 => cx[k] = val,
                    1 => cy[k] = val,
                    _ => cz[k] = val,
                }
                pos += w;
            }
        }
        Some(eval_cheb3_pos_vel(
            x,
            &cx[..ncf],
            &cy[..ncf],
            &cz[..ncf],
            meta.inv_half_seg,
            false,
        ))
    }
}

fn parse_ast300(root: &[u8], span: Span) -> Result<ParAst300Archive, String> {
    let b = span.slice(root);
    if b.len() < 64 || &b[0..15] != b"PARABOLA-AST-01" {
        return Err("Invalid PARABOLA-AST-01 header".to_string());
    }
    let count = le_u32(b, 20) as usize;
    let t0_jd = le_f64(b, 24);
    let t1_jd = le_f64(b, 32);
    let index_off = le_u32(b, 40) as usize;
    let banner_off = le_u32(b, 44) as usize;
    let data_off = le_u32(b, 48) as usize;
    let stored_crc = le_u32(b, 56);
    if stored_crc == 0 || crc32_ieee(&b[64..]) != stored_crc {
        return Err("PARABOLA-AST-01 CRC32 mismatch".to_string());
    }
    if !span_fits(index_off, count, 64, banner_off) || data_off > b.len() || banner_off > data_off {
        return Err("PARABOLA-AST-01 table bounds invalid".to_string());
    }
    let mut entries = Vec::with_capacity(count);
    let mut by_mpc = HashMap::with_capacity(count);
    for i in 0..count {
        let o = index_off + i * 64;
        let mpc_id = le_u32(b, o);
        let naif_id = le_u32(b, o + 4);
        let data_rel_off = le_u64(b, o + 8) as usize;
        let bt0 = le_f64(b, o + 16);
        let bt1 = le_f64(b, o + 24);
        let step_days = le_u16(b, o + 32);
        let nseg = le_u16(b, o + 34);
        let name_rel = le_u16(b, o + 36) as usize;
        let ncf = (b[o + 39] as usize).min(12);
        let orbit_class = b[o + 52];
        let mut scales = [1.0f64; 12];
        for k in 0..12 {
            scales[k] = pow2_i8(b[o + 40 + k] as i8);
        }
        let name_start = banner_off + name_rel;
        let name = if name_start < data_off && data_off <= b.len() {
            let tail = &b[name_start..data_off];
            let end = tail.iter().position(|&c| c == 0).unwrap_or(tail.len());
            String::from_utf8_lossy(&tail[..end]).into_owned()
        } else {
            format!("MPC_{mpc_id}")
        };
        by_mpc.insert(mpc_id, i);
        entries.push(Ast300Entry {
            mpc_id,
            naif_id,
            data_rel_off,
            t0_jd: bt0,
            t1_jd: bt1,
            step_days,
            nseg,
            ncf,
            orbit_class,
            scales,
            name,
        });
    }
    Ok(ParAst300Archive {
        span,
        t0_jd,
        t1_jd,
        data_off,
        entries,
        by_mpc,
    })
}

impl ParAst300Archive {
    pub fn eval_ssb_icrs(
        &self,
        root: &[u8],
        mpc_id: u32,
        jd_tdb: f64,
    ) -> Option<([f64; 3], [f64; 3])> {
        let &idx_e = self.by_mpc.get(&mpc_id)?;
        let e = &self.entries[idx_e];
        if !jd_tdb.is_finite() || jd_tdb < e.t0_jd || jd_tdb > e.t1_jd || e.nseg == 0 {
            return None;
        }
        let step = e.step_days as f64;
        let seg_idx =
            (((jd_tdb - e.t0_jd) / step).floor().max(0.0) as usize).min(e.nseg as usize - 1);
        let s0 = e.t0_jd + (seg_idx as f64) * step;
        let x = (2.0 * (jd_tdb - s0) / step - 1.0).clamp(-1.0, 1.0);
        let b = self.span.slice(root);
        let seg_off = self
            .data_off
            .checked_add(e.data_rel_off)?
            .checked_add(seg_idx.checked_mul(96)?)?;
        if !span_fits(seg_off, 96, 1, b.len()) {
            return None;
        }
        let mut axes = [[0.0f64; 12]; 3];
        for ax in 0..3 {
            let base = seg_off + ax * 32;
            for k in 0..5 {
                let v = i32::from_le_bytes(b[base + k * 4..base + k * 4 + 4].try_into().unwrap());
                axes[ax][k] = (v as f64) * e.scales[k];
            }
            for k in 0..5 {
                let v =
                    i16::from_le_bytes(b[base + 20 + k * 2..base + 22 + k * 2].try_into().unwrap());
                axes[ax][5 + k] = (v as f64) * e.scales[5 + k];
            }
            axes[ax][10] = ((b[base + 30] as i8) as f64) * e.scales[10];
            axes[ax][11] = ((b[base + 31] as i8) as f64) * e.scales[11];
        }
        let n = e.ncf.max(1);
        Some(eval_cheb3_pos_vel(
            x,
            &axes[0][..n],
            &axes[1][..n],
            &axes[2][..n],
            2.0 / step,
            true,
        ))
    }
}

fn parse_centaurs(root: &[u8], span: Span) -> Result<ParCentaursArchive, String> {
    let b = span.slice(root);
    if b.len() < 32 || &b[0..15] != b"PARABOLA-CTR-01" {
        return Err("Invalid PARABOLA-CTR-01 header".to_string());
    }
    let count = le_u32(b, 20) as usize;
    if !span_fits(32, count, 48, b.len()) {
        return Err("PARABOLA-CTR-01 directory out of bounds".to_string());
    }
    let mut entries = Vec::with_capacity(count);
    for i in 0..count {
        let o = 32 + i * 48;
        let body_id = le_u32(b, o);
        let naif_id = le_u32(b, o + 4);
        let t0_jd = le_f64(b, o + 8);
        let t1_jd = le_f64(b, o + 16);
        let seg_days = le_f64(b, o + 24);
        let nrec = le_u32(b, o + 32) as usize;
        let ncf = le_u32(b, o + 36) as usize;
        let data_off = le_u64(b, o + 40) as usize;
        let rec_len = ncf.checked_mul(24).and_then(|r| r.checked_mul(nrec));
        if ncf == 0 || ncf > 24 || !rec_len.is_some_and(|r| span_fits(data_off, r, 1, b.len())) {
            return Err(format!("PARABOLA-CTR-01 body {body_id} bounds invalid"));
        }
        entries.push(CentaurEntry {
            body_id,
            naif_id,
            t0_jd,
            t1_jd,
            seg_days,
            nrec,
            ncf,
            data_off,
        });
    }
    let mut by_body = HashMap::with_capacity(entries.len());
    for (i, e) in entries.iter().enumerate() {
        by_body.entry(e.body_id).or_insert(i);
    }
    Ok(ParCentaursArchive {
        span,
        entries,
        by_body,
    })
}

impl ParCentaursArchive {
    pub fn eval_ssb_icrs(
        &self,
        root: &[u8],
        body_id: u32,
        jd_tdb: f64,
    ) -> Option<([f64; 3], [f64; 3])> {
        let e = &self.entries[*self.by_body.get(&body_id)?];
        if !jd_tdb.is_finite() || jd_tdb < e.t0_jd || jd_tdb > e.t1_jd || e.nrec == 0 {
            return None;
        }
        let idx = (((jd_tdb - e.t0_jd) / e.seg_days).floor().max(0.0) as usize).min(e.nrec - 1);
        let s0 = e.t0_jd + (idx as f64) * e.seg_days;
        let x = (2.0 * (jd_tdb - s0) / e.seg_days - 1.0).clamp(-1.0, 1.0);
        let b = self.span.slice(root);
        let rec_off = e.data_off + idx * e.ncf * 24;
        let mut axes = [[0.0f64; 24]; 3];
        for ax in 0..3 {
            let ax_off = rec_off + ax * e.ncf * 8;
            for k in 0..e.ncf {
                axes[ax][k] = le_f64(b, ax_off + k * 8);
            }
        }
        let n = e.ncf;
        Some(eval_cheb3_pos_vel(
            x,
            &axes[0][..n],
            &axes[1][..n],
            &axes[2][..n],
            2.0 / e.seg_days,
            false,
        ))
    }
}

fn parse_spk_type2(root: &[u8], span: Span) -> Result<SpkType2Archive, String> {
    let b = span.slice(root);
    if b.len() < 1024 || &b[0..7] != b"DAF/SPK" {
        return Err("Invalid DAF/SPK header".to_string());
    }
    let fward = le_i32(b, 76).max(0) as usize;
    let mut segs = Vec::new();
    let mut rec_num = fward;
    let mut guard = 0usize;
    while rec_num > 0 && guard < 4096 {
        guard += 1;
        let Some(off) = (rec_num - 1).checked_mul(1024) else {
            break;
        };
        if !span_fits(off, 1024, 1, b.len()) {
            break;
        }
        // Summary-record link and count are doubles; a NaN, negative or huge value saturates safely.
        let next = le_f64(b, off) as usize;
        let nsum = le_f64(b, off + 16) as usize;
        for s in 0..nsum.min(25) {
            let so = off + 24 + s * 40;
            if so + 40 > off + 1024 {
                break;
            }
            let t0_sec = le_f64(b, so);
            let t1_sec = le_f64(b, so + 8);
            let target = le_i32(b, so + 16);
            let center = le_i32(b, so + 20);
            let _frame = le_i32(b, so + 24);
            let spk_type = le_i32(b, so + 28);
            let start_word = le_i32(b, so + 32) as i64;
            let end_word = le_i32(b, so + 36) as i64;
            // Words are 1-based; the 4-double footer must sit after the first data word.
            if spk_type != 2 || start_word < 1 || end_word < start_word + 4 {
                continue;
            }
            let (start_word, end_word) = (start_word as usize, end_word as usize);
            if end_word.checked_mul(8).is_some_and(|e| e <= b.len()) {
                let meta_off = (end_word - 4) * 8;
                let init_sec = le_f64(b, meta_off);
                let intlen_sec = le_f64(b, meta_off + 8);
                let rsize = le_f64(b, meta_off + 16) as usize;
                let nrec = le_f64(b, meta_off + 24) as usize;
                let ncf = if rsize >= 2 { (rsize - 2) / 3 } else { 0 };
                if ncf >= 2 && ncf <= 32 && intlen_sec > 0.0 && nrec > 0 {
                    segs.push(SpkSegType2 {
                        target,
                        center,
                        t0_sec,
                        t1_sec,
                        array_start_byte: (start_word - 1) * 8,
                        init_sec,
                        intlen_sec,
                        rsize,
                        nrec,
                        ncf,
                    });
                }
            }
        }
        rec_num = next;
    }
    Ok(SpkType2Archive { span, segs })
}

impl SpkType2Archive {
    const AU_KM: f64 = 149_597_870.7;
    const SEC_PER_DAY: f64 = 86_400.0;

    pub fn eval_direct(
        &self,
        root: &[u8],
        target: i32,
        jd_tdb: f64,
    ) -> Option<(i32, [f64; 3], [f64; 3])> {
        let et = (jd_tdb - 2_451_545.0) * Self::SEC_PER_DAY;
        let seg = self
            .segs
            .iter()
            .find(|s| s.target == target && et >= s.t0_sec && et <= s.t1_sec)?;
        let idx =
            (((et - seg.init_sec) / seg.intlen_sec).floor().max(0.0) as usize).min(seg.nrec - 1);
        let b = self.span.slice(root);
        let rec_off = seg
            .array_start_byte
            .checked_add(idx.checked_mul(seg.rsize)?.checked_mul(8)?)?;
        if !span_fits(rec_off, seg.rsize, 8, b.len()) {
            return None;
        }
        let mid = le_f64(b, rec_off);
        let radius = le_f64(b, rec_off + 8);
        let x = ((et - mid) / radius).clamp(-1.0, 1.0);
        let mut axes = [[0.0f64; 32]; 3];
        for ax in 0..3 {
            let ao = rec_off + 16 + ax * seg.ncf * 8;
            for k in 0..seg.ncf {
                axes[ax][k] = le_f64(b, ao + k * 8);
            }
        }
        let n = seg.ncf;
        let (p_km, v_kms) = eval_cheb3_pos_vel(
            x,
            &axes[0][..n],
            &axes[1][..n],
            &axes[2][..n],
            1.0 / radius,
            false,
        );
        let pos_au = [
            p_km[0] / Self::AU_KM,
            p_km[1] / Self::AU_KM,
            p_km[2] / Self::AU_KM,
        ];
        let vel_aud = [
            v_kms[0] * Self::SEC_PER_DAY / Self::AU_KM,
            v_kms[1] * Self::SEC_PER_DAY / Self::AU_KM,
            v_kms[2] * Self::SEC_PER_DAY / Self::AU_KM,
        ];
        Some((seg.center, pos_au, vel_aud))
    }

    pub fn eval_ssb(
        &self,
        root: &[u8],
        target: i32,
        jd_tdb: f64,
        emrat: f64,
    ) -> Option<([f64; 3], [f64; 3])> {
        // Resolve Earth (399) or Moon (301) relative to EMB (3) transparently.
        if target == 399 {
            let (_, emb_p, emb_v) = self.eval_direct(root, 3, jd_tdb)?;
            let (ctr, mp, mv) = self.eval_direct(root, 301, jd_tdb)?;
            let denom = if ctr == 399 { 1.0 + emrat } else { emrat };
            return Some((
                [
                    emb_p[0] - mp[0] / denom,
                    emb_p[1] - mp[1] / denom,
                    emb_p[2] - mp[2] / denom,
                ],
                [
                    emb_v[0] - mv[0] / denom,
                    emb_v[1] - mv[1] / denom,
                    emb_v[2] - mv[2] / denom,
                ],
            ));
        }
        if target == 301 {
            let (_, emb_p, emb_v) = self.eval_direct(root, 3, jd_tdb)?;
            let (ctr, mp, mv) = self.eval_direct(root, 301, jd_tdb)?;
            if ctr == 399 {
                let earth_scale = -1.0 / (1.0 + emrat);
                return Some((
                    [
                        emb_p[0] + mp[0] * (1.0 + earth_scale),
                        emb_p[1] + mp[1] * (1.0 + earth_scale),
                        emb_p[2] + mp[2] * (1.0 + earth_scale),
                    ],
                    [
                        emb_v[0] + mv[0] * (1.0 + earth_scale),
                        emb_v[1] + mv[1] * (1.0 + earth_scale),
                        emb_v[2] + mv[2] * (1.0 + earth_scale),
                    ],
                ));
            }
            return Some((
                [emb_p[0] + mp[0], emb_p[1] + mp[1], emb_p[2] + mp[2]],
                [emb_v[0] + mv[0], emb_v[1] + mv[1], emb_v[2] + mv[2]],
            ));
        }
        let (mut ctr, mut p, mut v) = self.eval_direct(root, target, jd_tdb)?;
        let mut hops = 0;
        while ctr != 0 && hops < 6 {
            let (nc, cp, cv) = self.eval_direct(root, ctr, jd_tdb)?;
            for a in 0..3 {
                p[a] += cp[a];
                v[a] += cv[a];
            }
            ctr = nc;
            hops += 1;
        }
        if ctr == 0 { Some((p, v)) } else { None }
    }
}

fn parse_tai_utc(txt: &str) -> Vec<TaiUtcStep> {
    fn clean_num(tok: &str) -> Option<f64> {
        // Tokens carry trailing punctuation/S markers, e.g. "37300.)" or
        // "0.0011232S"; keep the numeric core only.
        let t = tok.trim_matches(|c: char| {
            !(c.is_ascii_digit() || c == '.' || c == '-' || c == '+' || c == 'e' || c == 'E')
        });
        t.parse::<f64>().ok()
    }
    let mut rows = Vec::new();
    for line in txt.lines() {
        let clean = line.trim_end_matches('\r');
        let parts: Vec<&str> = clean.split_whitespace().collect();
        if parts.is_empty() {
            continue;
        }
        // Layout:
        // year month day =JD <jd> TAI-UTC= <base> S + (MJD - <mjd0>.) X <drift> S
        // Some rows omit the space before the trailing S on the drift.
        let Some(jd_pos) = parts.iter().position(|p| p.starts_with("=JD")) else {
            continue;
        };
        let Some(jd_tok) = parts.get(jd_pos + 1).copied() else {
            continue;
        };
        let Some(tai_pos) = parts.iter().position(|p| p.starts_with("TAI-UTC")) else {
            continue;
        };
        let Some(base_tok) = parts.get(tai_pos + 1).copied() else {
            continue;
        };
        let (Ok(jd), Some(base_sec)) = (jd_tok.parse::<f64>(), clean_num(base_tok)) else {
            continue;
        };
        // Prefer the token after "MJD" and "-" (or the first token that
        // parses after MJD); fall back to the historical fixed column.
        let mut mjd0 = parts.get(11).and_then(|s| clean_num(s)).unwrap_or(0.0);
        if let Some(mjd_pos) = parts.iter().position(|p| p.contains("MJD")) {
            if let Some(v) = parts[mjd_pos + 1..].iter().find_map(|p| clean_num(p)) {
                mjd0 = v;
            }
        }
        let drift = parts
            .iter()
            .position(|p| *p == "X")
            .and_then(|x| parts.get(x + 1))
            .and_then(|s| clean_num(s))
            .or_else(|| parts.iter().rev().find_map(|s| clean_num(s)))
            .unwrap_or(0.0);
        rows.push(TaiUtcStep {
            jd,
            base_sec,
            mjd0,
            drift,
        });
    }
    rows.sort_by(|a, b| a.jd.total_cmp(&b.jd));
    rows
}

fn parse_eop(txt: &str) -> Vec<EopRow> {
    let mut rows = Vec::with_capacity(21000);
    for line in txt.lines() {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut cols = line.split('\t');
        let (Some(m), Some(x), Some(y), Some(u)) =
            (cols.next(), cols.next(), cols.next(), cols.next())
        else {
            continue;
        };
        if let (Ok(mjd), Ok(xa), Ok(ya), Ok(ut1)) = (
            m.parse::<f64>(),
            x.parse::<f64>(),
            y.parse::<f64>(),
            u.parse::<f64>(),
        ) {
            rows.push(EopRow {
                mjd,
                x_arcsec: xa,
                y_arcsec: ya,
                ut1_utc_sec: ut1,
            });
        }
    }
    rows.sort_by(|a, b| a.mjd.total_cmp(&b.mjd));
    rows
}

fn parse_deltat_usno(txt: &str) -> Vec<(f64, f64)> {
    let mut rows = Vec::with_capacity(1400);
    for line in txt.lines() {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut cols = line.split('\t');
        let (Some(y), Some(dt)) = (cols.next(), cols.next()) else {
            continue;
        };
        if let (Ok(yr), Ok(val)) = (y.parse::<f64>(), dt.parse::<f64>()) {
            rows.push((yr, val));
        }
    }
    rows.sort_by(|a, b| a.0.total_cmp(&b.0));
    rows
}

fn parse_fk6_stars(txt: &str) -> (Vec<StarRow>, HashMap<String, usize>) {
    let mut list = Vec::with_capacity(400);
    let mut index = HashMap::with_capacity(900);
    for line in txt.lines() {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let cols: Vec<&str> = line.split('\t').collect();
        if cols.len() < 9 {
            continue;
        }
        let Ok(ra_deg) = cols[2].parse::<f64>() else {
            continue;
        };
        let Ok(dec_deg) = cols[3].parse::<f64>() else {
            continue;
        };
        let pm_ra_mas_yr = cols[4].parse::<f64>().unwrap_or(0.0);
        let pm_dec_mas_yr = cols[5].parse::<f64>().unwrap_or(0.0);
        let plx_mas = cols[6].parse::<f64>().unwrap_or(0.0);
        let rv_kms = cols[7].parse::<f64>().unwrap_or(0.0);
        let vmag = cols[8].parse::<f64>().unwrap_or(9.9);
        let key = cols[0].trim().to_string();
        let name = cols[1].trim().to_string();
        let idx = list.len();
        let k_low = star_search_key(&key);
        let n_low = star_search_key(&name);
        if k_low == "sgra*" {
            // The reference resolves SgrA* only via the leading-comma form or
            // the catalog alias "Gal. Center", not as a bare name.
            index.entry(",sgra*".to_string()).or_insert(idx);
            index.entry("gal.center".to_string()).or_insert(idx);
        } else {
            index.entry(k_low.clone()).or_insert(idx);
            index.entry(format!(",{k_low}")).or_insert(idx);
        }
        if !n_low.is_empty() {
            index.entry(n_low.clone()).or_insert(idx);
        }
        list.push(StarRow {
            key,
            name,
            ra_deg,
            dec_deg,
            pm_ra_mas_yr,
            pm_dec_mas_yr,
            plx_mas,
            rv_kms,
            vmag,
        });
    }
    add_bright_stars(&mut list, &mut index);
    (list, index)
}

/// Star names are compared in lower case without white space.
fn star_search_key(s: &str) -> String {
    s.chars()
        .filter(|c| !c.is_whitespace())
        .collect::<String>()
        .to_ascii_lowercase()
}

/// Adds the stars the FK6 table lacks (`bright_stars.tsv`, see `make_bright_stars.py`) and gives
/// those it has only by HIP number their proper name and designation.
fn add_bright_stars(list: &mut Vec<StarRow>, index: &mut HashMap<String, usize>) {
    for line in include_str!("bright_stars.tsv").lines().skip(1) {
        let c: Vec<&str> = line.split('\t').collect();
        let num = |i: usize| c[i].parse::<f64>().unwrap_or(0.0);
        let (hip, key, name) = (format!("HIP{}", c[0]), c[1], c[2]);
        let hip_key = star_search_key(&hip);
        let known = [hip_key.clone(), format!(",{}", star_search_key(key))]
            .iter()
            .find_map(|k| index.get(k).copied());
        let idx = known.unwrap_or(list.len());
        if known.is_none() {
            list.push(StarRow {
                key: if key.is_empty() {
                    hip.clone()
                } else {
                    key.to_string()
                },
                name: name.to_string(),
                ra_deg: num(3),
                dec_deg: num(4),
                pm_ra_mas_yr: num(5),
                pm_dec_mas_yr: num(6),
                plx_mas: num(7),
                rv_kms: num(8),
                vmag: num(9),
            });
        } else if list[idx].key == hip {
            if !key.is_empty() {
                list[idx].key = key.to_string();
            }
            if !name.is_empty() {
                list[idx].name = name.to_string();
            }
        }
        for k in [&hip_key, &star_search_key(key), &star_search_key(name)] {
            if !k.is_empty() {
                index.entry(k.clone()).or_insert(idx);
                index.entry(format!(",{k}")).or_insert(idx);
            }
        }
    }
}

impl EpheBlob {
    #[inline]
    pub fn raw(&self) -> &[u8] {
        self.backing.as_slice()
    }

    /// The first star whose proper name starts with `prefix` (`swe_fixstar`, or `%` in `swe_fixstar2`).
    pub fn lookup_star_prefix(&self, prefix: &str) -> Option<&StarRow> {
        let p = star_search_key(prefix);
        if p.is_empty() {
            return None;
        }
        self.stars_list
            .iter()
            .find(|s| star_search_key(&s.name).starts_with(&p))
    }

    pub fn lookup_star(&self, query: &str) -> Option<&StarRow> {
        let trimmed = query.trim();
        if trimmed.is_empty() {
            return None;
        }
        if let Ok(idx_1based) = trimmed.parse::<usize>() {
            if idx_1based >= 1 && idx_1based <= self.stars_list.len() {
                return Some(&self.stars_list[idx_1based - 1]);
            }
        }
        if let Some(prefix) = trimmed.strip_suffix('%') {
            return self.lookup_star_prefix(prefix);
        }
        let low = star_search_key(trimmed);
        if let Some(&i) = self.stars_index.get(&low) {
            return Some(&self.stars_list[i]);
        }
        if let Some(after_comma) = low.strip_prefix(',') {
            if let Some(&i) = self.stars_index.get(after_comma.trim()) {
                return Some(&self.stars_list[i]);
            }
        }
        // Handle legacy-style comma search "Name,Bayer" or ",alVir"
        for part in low.split(',') {
            let p = part.trim();
            if !p.is_empty() {
                if let Some(&i) = self.stars_index.get(p) {
                    return Some(&self.stars_list[i]);
                }
            }
        }
        None
    }

    fn load_from_path(path: &Path, is_external: bool) -> Result<Self, String> {
        let canon = std::fs::canonicalize(path)
            .map_err(|e| format!("canonicalize {}: {e}", path.display()))?;
        let backing = MappedRegion::open(&canon)?;
        Self::load_from_region(backing, canon.to_string_lossy().into_owned(), is_external)
    }

    /// Parses an in-memory blob — the WASM mount path: same validation as a file
    /// mount, the bytes simply arrive from the embedder instead of the filesystem.
    fn load_from_bytes(bytes: Vec<u8>) -> Result<Self, String> {
        let backing = MappedRegion::from_bytes(bytes)?;
        Self::load_from_region(backing, "<in-memory>".to_string(), true)
    }

    fn load_from_region(
        backing: MappedRegion,
        canonical: String,
        is_external: bool,
    ) -> Result<Self, String> {
        let raw = backing.as_slice();
        if raw.len() < 56 || &raw[0..16] != b"PARABOLA-EPHE-00" {
            return Err(format!("{} is not a PARABOLA-EPHE-00 blob", canonical));
        }
        let ver = le_u32(raw, 16);
        if ver != 1 {
            return Err(format!("Unsupported PARABOLA-EPHE-00 version {ver}"));
        }
        let start_year = le_i32(raw, 24);
        let end_year = le_i32(raw, 28);
        let entry_count = le_u32(raw, 32);
        let toc_off = le_u64(raw, 40) as usize;
        let size_bytes = raw.len() as u64;

        if !span_fits(toc_off, entry_count as usize, 48, raw.len()) {
            return Err("PARABOLA-EPHE-00 TOC out of bounds".to_string());
        }
        let mut dir = HashMap::<String, Span>::with_capacity(entry_count as usize);
        for i in 0..entry_count as usize {
            let o = toc_off + i * 48;
            let nb = &raw[o..o + 32];
            let end = nb.iter().position(|&c| c == 0).unwrap_or(nb.len());
            let name = String::from_utf8_lossy(&nb[..end]).into_owned();
            let off = le_u64(raw, o + 32) as usize;
            let sz = le_u64(raw, o + 40) as usize;
            if off.saturating_add(sz) > raw.len() {
                return Err(format!("Entry '{name}' offset/size out of bounds"));
            }
            dir.insert(name, Span { off, len: sz });
        }

        let de441_cz = dir
            .get("de441_cz.bin")
            .copied()
            .map(|sp| parse_cz01(raw, sp.off as usize, sp.len as usize, 0))
            .transpose()?;
        let sb441_cz = dir
            .get("sb441_cz.bin")
            .copied()
            .map(|sp| parse_cz01(raw, sp.off as usize, sp.len as usize, 1))
            .transpose()?;
        let ast300_cz = dir
            .get("ast300_cz.bin")
            .copied()
            .map(|sp| parse_cz01(raw, sp.off as usize, sp.len as usize, 2))
            .transpose()?;
        let de441 = dir
            .get("de441_cheb.bin")
            .copied()
            .map(|sp| parse_de01(raw, sp))
            .transpose()?;
        let sb441 = dir
            .get("sb441_c4_cheb.bin")
            .copied()
            .map(|sp| parse_de01(raw, sp))
            .transpose()?;
        let de440_spk = dir
            .get("de440.bsp")
            .copied()
            .map(|sp| parse_spk_type2(raw, sp))
            .transpose()?;
        let ast300 = dir
            .get("ast300_cheb.bin")
            .copied()
            .map(|sp| parse_ast300(raw, sp))
            .transpose()?;
        let centaurs = dir
            .get("centaurs_cheb.bin")
            .copied()
            .map(|sp| parse_centaurs(raw, sp))
            .transpose()?;

        let tai_utc = dir
            .get("tai-utc.dat")
            .map(|sp| parse_tai_utc(&String::from_utf8_lossy(sp.slice(raw))))
            .unwrap_or_default();
        let eop = dir
            .get("eop_ut1_utc.tsv")
            .map(|sp| parse_eop(&String::from_utf8_lossy(sp.slice(raw))))
            .unwrap_or_default();
        let deltat_usno = dir
            .get("deltat_usno.tsv")
            .map(|sp| parse_deltat_usno(&String::from_utf8_lossy(sp.slice(raw))))
            .unwrap_or_default();
        let (stars_list, stars_index) = dir
            .get("fk6_stars.tsv")
            .map(|sp| parse_fk6_stars(&String::from_utf8_lossy(sp.slice(raw))))
            .unwrap_or_default();

        Ok(Self {
            backing,
            canonical_path: canonical,
            is_external,
            start_year,
            end_year,
            entry_count,
            size_bytes,
            de441,
            sb441,
            de440_spk,
            ast300,
            de441_cz,
            sb441_cz,
            ast300_cz,
            centaurs,
            tai_utc,
            eop,
            deltat_usno,
            stars_list,
            stars_index,
        })
    }
}

static ACTIVE_BLOB: AtomicPtr<EpheBlob> = AtomicPtr::new(ptr::null_mut());
static MOUNT_LOCK: Mutex<Vec<(String, usize)>> = Mutex::new(Vec::new());

#[inline]
pub(crate) fn mounted_blob() -> Option<&'static EpheBlob> {
    let p = ACTIVE_BLOB.load(Ordering::Acquire);
    unsafe { p.as_ref() }
}

/// File the active blob was mounted from.
pub(crate) fn mounted_blob_path() -> Option<String> {
    let active = ACTIVE_BLOB.load(Ordering::Acquire) as usize;
    MOUNT_LOCK
        .lock()
        .unwrap()
        .iter()
        .find(|(_, p)| *p == active)
        .map(|(s, _)| s.clone())
}

pub(crate) fn mount_blob_at(path: &Path, is_external: bool) -> Result<(), String> {
    if !path.is_file() {
        return Err(format!("Ephemeris blob does not exist: {}", path.display()));
    }
    let canon = std::fs::canonicalize(path)
        .map_err(|e| format!("canonicalize {}: {e}", path.display()))?
        .to_string_lossy()
        .into_owned();

    let mut mounted = MOUNT_LOCK.lock().unwrap();
    if let Some(&(_, raw_ptr)) = mounted.iter().find(|(p, _)| p == &canon) {
        let blob_ptr = raw_ptr as *mut EpheBlob;
        ACTIVE_BLOB.store(blob_ptr, Ordering::Release);
        BLOB_GEN.fetch_add(1, Ordering::Release);
        return Ok(());
    }
    let blob = Box::new(EpheBlob::load_from_path(path, is_external)?);
    let raw_ptr = Box::into_raw(blob);
    mounted.push((canon, raw_ptr as usize));
    ACTIVE_BLOB.store(raw_ptr, Ordering::Release);
    BLOB_GEN.fetch_add(1, Ordering::Release);
    Ok(())
}

/// Mounts an in-memory PARABOLA-EPHE-00 blob — the WASM path, where there is no
/// filesystem to mmap and the embedder (a web page) hands over the fetched pack.
/// The bytes live for the process lifetime, exactly like a mounted file; mounting
/// again with different bytes loads and activates a fresh blob (the old one stays
/// alive, as with file mounts — nothing is ever unmounted).
pub fn mount_blob_bytes(bytes: Vec<u8>) -> Result<(), String> {
    let mut mounted = MOUNT_LOCK.lock().unwrap();
    let blob = Box::new(EpheBlob::load_from_bytes(bytes)?);
    let raw_ptr = Box::into_raw(blob);
    mounted.push(("<in-memory>".to_string(), raw_ptr as usize));
    ACTIVE_BLOB.store(raw_ptr, Ordering::Release);
    BLOB_GEN.fetch_add(1, Ordering::Release);
    Ok(())
}

pub(crate) fn ensure_auto_mounted(ephe_dir_hint: Option<&str>) {
    if mounted_blob().is_some() {
        return;
    }
    let mut candidates = Vec::<PathBuf>::new();
    for env_key in ["PARABOLA_EPHE_BLOB_PATH", "PARABOLA_EPHE_BLOB"] {
        if let Some(env_p) = std::env::var_os(env_key) {
            if !env_p.is_empty() {
                let p = PathBuf::from(env_p);
                if p.is_file() {
                    candidates.push(p);
                } else {
                    candidates.push(p.join("ephe_blob.bin"));
                }
            }
        }
    }
    if let Some(hint) = ephe_dir_hint {
        for part in crate::time::split_ephe_path(hint) {
            let trimmed = part.trim();
            if !trimmed.is_empty() {
                let p = PathBuf::from(trimmed);
                if p.is_file() {
                    candidates.push(p);
                } else {
                    candidates.push(p.join("ephe_blob.bin"));
                }
            }
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            candidates.push(dir.join("ephe_blob.bin"));
            candidates.push(dir.join("data/ephe_blob.bin"));
            candidates.push(dir.join("../data/ephe_blob.bin"));
            candidates.push(dir.join("../Resources/ephe_blob.bin"));
            candidates.push(dir.join("../lib/parabola/data/ephe_blob.bin"));
            candidates.push(dir.join("../share/parabola/ephe_blob.bin"));
            candidates.push(dir.join("../../core/LaminarOne/ephe/ephe_blob.bin"));
            candidates.push(dir.join("../../../core/LaminarOne/ephe/ephe_blob.bin"));
        }
    }
    if let Some(snap_dir) = std::env::var_os("SNAP") {
        if !snap_dir.is_empty() {
            candidates.push(
                PathBuf::from(snap_dir)
                    .join("lib")
                    .join("parabola")
                    .join("data")
                    .join("ephe_blob.bin"),
            );
        }
    }
    candidates.push(PathBuf::from("/app/lib/parabola/data/ephe_blob.bin"));
    candidates.push(PathBuf::from("/usr/share/parabola/ephe_blob.bin"));
    candidates.push(PathBuf::from("data/ephe_blob.bin"));
    candidates.push(PathBuf::from(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/ephe/ephe_blob.bin"
    )));
    if let Ok(cwd) = std::env::current_dir() {
        candidates.push(cwd.join("ephe_blob.bin"));
        candidates.push(cwd.join("ephe/ephe_blob.bin"));
        candidates.push(cwd.join("data/ephe_blob.bin"));
        candidates.push(cwd.join("core/LaminarOne/ephe/ephe_blob.bin"));
    }
    for cand in candidates {
        if cand.is_file() && mount_blob_at(&cand, false).is_ok() {
            return;
        }
    }
}

/// Writes at most 255 bytes plus NUL: callers must pass a buffer of at least 256 bytes
/// (the `char serr[256]` convention of the Swiss-Ephemeris-compatible C API).
fn write_c_err(serr: *mut c_char, msg: &str) {
    if serr.is_null() {
        return;
    }
    let bytes = msg.as_bytes();
    let max_copy = bytes.len().min(254);
    unsafe {
        ptr::copy_nonoverlapping(bytes.as_ptr() as *const c_char, serr, max_copy);
        *serr.add(max_copy) = 0;
    }
}

fn write_c_buf(buf: *mut c_char, buf_len: usize, text: &str) {
    if buf.is_null() || buf_len == 0 {
        return;
    }
    let bytes = text.as_bytes();
    let copy_len = bytes.len().min(buf_len - 1);
    unsafe {
        ptr::copy_nonoverlapping(bytes.as_ptr() as *const c_char, buf, copy_len);
        *buf.add(copy_len) = 0;
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_get_ephe_blob_info(
    out_loaded: *mut c_int,
    out_is_external: *mut c_int,
    out_start_year: *mut c_int,
    out_end_year: *mut c_int,
    out_entry_count: *mut u32,
    out_size_bytes: *mut u64,
) {
    if let Some(blob) = mounted_blob() {
        unsafe {
            if !out_loaded.is_null() {
                *out_loaded = 1;
            }
            if !out_is_external.is_null() {
                *out_is_external = if blob.is_external { 1 } else { 0 };
            }
            if !out_start_year.is_null() {
                *out_start_year = blob.start_year;
            }
            if !out_end_year.is_null() {
                *out_end_year = blob.end_year;
            }
            if !out_entry_count.is_null() {
                *out_entry_count = blob.entry_count;
            }
            if !out_size_bytes.is_null() {
                *out_size_bytes = blob.size_bytes;
            }
        }
    } else {
        unsafe {
            if !out_loaded.is_null() {
                *out_loaded = 0;
            }
            if !out_is_external.is_null() {
                *out_is_external = 0;
            }
            if !out_start_year.is_null() {
                *out_start_year = 0;
            }
            if !out_end_year.is_null() {
                *out_end_year = 0;
            }
            if !out_entry_count.is_null() {
                *out_entry_count = 0;
            }
            if !out_size_bytes.is_null() {
                *out_size_bytes = 0;
            }
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_mount_external_ephe_blob(blob_path: *const c_char) -> c_int {
    if blob_path.is_null() {
        return 0;
    }
    // SAFETY: the caller guarantees `blob_path` is a NUL-terminated C string.
    let path_str = unsafe { CStr::from_ptr(blob_path) }.to_string_lossy();
    let p = Path::new(path_str.trim());
    if mount_blob_at(p, true).is_ok() {
        BLOB_GEN.fetch_add(1, Ordering::Release);
        crate::cache::bump_state_generation();
        unsafe {
            crate::cache::swe_cache_clear();
        }
        1
    } else {
        0
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_ast300_count() -> u32 {
    ensure_auto_mounted(None);
    let Some(b) = mounted_blob() else { return 0 };
    if let Some(a) = b.ast300_cz.as_ref() {
        return a.bodies.len() as u32;
    }
    b.ast300
        .as_ref()
        .map(|a| a.entries.len() as u32)
        .unwrap_or(0)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_ast300_has_body(
    mpc_number: c_int,
    out_tstart_jd: *mut f64,
    out_tend_jd: *mut f64,
) -> c_int {
    ensure_auto_mounted(None);
    if mpc_number <= 0 {
        return 0;
    }
    let Some(blob) = mounted_blob() else { return 0 };
    if let Some(ast_cz) = blob.ast300_cz.as_ref() {
        if let Some(idx) = ast_cz.find_mpc_index(mpc_number as u32) {
            let b = &ast_cz.bodies[idx];
            unsafe {
                if !out_tstart_jd.is_null() {
                    *out_tstart_jd = b.t0_jd;
                }
                if !out_tend_jd.is_null() {
                    *out_tend_jd = b.t1_jd;
                }
            }
            return 1;
        }
    }
    let Some(ast) = blob.ast300.as_ref() else {
        return 0;
    };
    let Some(&idx) = ast.by_mpc.get(&(mpc_number as u32)) else {
        return 0;
    };
    let e = &ast.entries[idx];
    unsafe {
        if !out_tstart_jd.is_null() {
            *out_tstart_jd = e.t0_jd;
        }
        if !out_tend_jd.is_null() {
            *out_tend_jd = e.t1_jd;
        }
    }
    1
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_ast300_get_name(
    mpc_number: c_int,
    out_buf: *mut c_char,
    buf_len: usize,
) -> c_int {
    ensure_auto_mounted(None);
    if mpc_number <= 0 {
        return 0;
    }
    let Some(blob) = mounted_blob() else { return 0 };
    if let Some(ast_cz) = blob.ast300_cz.as_ref() {
        if let Some(idx) = ast_cz.find_mpc_index(mpc_number as u32) {
            write_c_buf(out_buf, buf_len, &ast_cz.bodies[idx].name);
            return 1;
        }
    }
    let Some(ast) = blob.ast300.as_ref() else {
        return 0;
    };
    let Some(&idx) = ast.by_mpc.get(&(mpc_number as u32)) else {
        return 0;
    };
    write_c_buf(out_buf, buf_len, &ast.entries[idx].name);
    1
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_ast300_entry_meta(
    index: u32,
    out_mpc: *mut u32,
    out_naif_id: *mut u32,
    out_tstart_jd: *mut f64,
    out_tend_jd: *mut f64,
    out_dseg_days: *mut u16,
    out_orbit_class: *mut u8,
    out_name: *mut c_char,
    name_buf_len: usize,
) -> c_int {
    ensure_auto_mounted(None);
    let Some(blob) = mounted_blob() else { return 0 };
    if let Some(ast_cz) = blob.ast300_cz.as_ref() {
        let Some(b) = ast_cz.bodies.get(index as usize) else {
            return 0;
        };
        unsafe {
            if !out_mpc.is_null() {
                *out_mpc = b.aux_id;
            }
            if !out_naif_id.is_null() {
                *out_naif_id = b.naif_id as u32;
            }
            if !out_tstart_jd.is_null() {
                *out_tstart_jd = b.t0_jd;
            }
            if !out_tend_jd.is_null() {
                *out_tend_jd = b.t1_jd;
            }
            if !out_dseg_days.is_null() {
                *out_dseg_days = b.seg_days.round().clamp(1.0, u16::MAX as f64) as u16;
            }
            if !out_orbit_class.is_null() {
                *out_orbit_class = b.orbit_class;
            }
        }
        write_c_buf(out_name, name_buf_len, &b.name);
        return 1;
    }
    let Some(ast) = blob.ast300.as_ref() else {
        return 0;
    };
    let Some(e) = ast.entries.get(index as usize) else {
        return 0;
    };
    unsafe {
        if !out_mpc.is_null() {
            *out_mpc = e.mpc_id;
        }
        if !out_naif_id.is_null() {
            *out_naif_id = e.naif_id;
        }
        if !out_tstart_jd.is_null() {
            *out_tstart_jd = e.t0_jd;
        }
        if !out_tend_jd.is_null() {
            *out_tend_jd = e.t1_jd;
        }
        if !out_dseg_days.is_null() {
            *out_dseg_days = e.step_days;
        }
        if !out_orbit_class.is_null() {
            *out_orbit_class = e.orbit_class;
        }
    }
    write_c_buf(out_name, name_buf_len, &e.name);
    1
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_ast300_eval_helio(
    tjd_tt: f64,
    mpc_number: c_int,
    need_speed: c_int,
    xp: *mut f64,
    serr: *mut c_char,
) -> c_int {
    ensure_auto_mounted(None);
    if xp.is_null() || mpc_number <= 0 {
        write_c_err(serr, "Invalid arguments to swi_ast300_eval_helio");
        return -1;
    }
    let tdb = crate::time::tt_to_tdb(tjd_tt);
    match crate::spk::eval_ast300_helio_icrs(mpc_number as u32, tdb) {
        Ok((pos, vel)) => {
            let out = unsafe { std::slice::from_raw_parts_mut(xp, 6) };
            out[0..3].copy_from_slice(&pos);
            if need_speed != 0 {
                out[3..6].copy_from_slice(&vel);
            } else {
                out[3..6].fill(0.0);
            }
            0
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

#[cfg(test)]
mod malformed_tests {
    use super::*;

    fn put(b: &mut [u8], o: usize, v: &[u8]) {
        b[o..o + v.len()].copy_from_slice(v);
    }

    fn lcg_blob(seed: u64, len: usize, magic: &[u8]) -> Vec<u8> {
        let mut x = seed
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        let mut v: Vec<u8> = (0..len)
            .map(|_| {
                x = x
                    .wrapping_mul(6364136223846793005)
                    .wrapping_add(1442695040888963407);
                (x >> 56) as u8
            })
            .collect();
        let n = magic.len().min(len);
        v[..n].copy_from_slice(&magic[..n]);
        v
    }

    #[test]
    fn garbage_and_truncated_blobs_never_panic() {
        for seed in 0..64u64 {
            for len in [0usize, 7, 31, 63, 64, 100, 1023, 1024, 1100, 4096] {
                for (magic, kind) in [
                    (&b"PARABOLA-DE-01\0\0"[..], 0),
                    (&b"PARABOLA-AST-01"[..], 1),
                    (&b"PARABOLA-CTR-01"[..], 2),
                    (&b"DAF/SPK"[..], 3),
                    (&b"PARABOLA-CZ-01\0\0"[..], 4),
                ] {
                    let b = lcg_blob(seed, len, magic);
                    let sp = Span { off: 0, len };
                    match kind {
                        0 => drop(parse_de01(&b, sp)),
                        1 => drop(parse_ast300(&b, sp)),
                        2 => drop(parse_centaurs(&b, sp)),
                        3 => drop(parse_spk_type2(&b, sp)),
                        _ => drop(parse_cz01(&b, 0, len, 0)),
                    }
                }
            }
        }
    }

    #[test]
    fn hostile_counts_and_offsets_are_rejected() {
        let mut de = vec![0u8; 256];
        put(&mut de, 0, b"PARABOLA-DE-01");
        put(&mut de, 20, &0x1000_0000u32.to_le_bytes());
        put(&mut de, 48, &(u64::MAX - 10).to_le_bytes());
        assert!(parse_de01(&de, Span { off: 0, len: 256 }).is_err());

        let mut ctr = vec![0u8; 256];
        put(&mut ctr, 0, b"PARABOLA-CTR-01");
        put(&mut ctr, 20, &u32::MAX.to_le_bytes());
        assert!(parse_centaurs(&ctr, Span { off: 0, len: 256 }).is_err());

        // SPK: one Type 2 summary with start_word 0 / negative end_word must be skipped, not wrapped.
        let mut spk = vec![0u8; 4096];
        put(&mut spk, 0, b"DAF/SPK");
        put(&mut spk, 76, &2i32.to_le_bytes());
        put(&mut spk, 1024 + 16, &1.0f64.to_le_bytes());
        put(&mut spk, 1024 + 24 + 28, &2i32.to_le_bytes());
        put(&mut spk, 1024 + 24 + 32, &0i32.to_le_bytes());
        put(&mut spk, 1024 + 24 + 36, &(-1i32).to_le_bytes());
        assert!(
            parse_spk_type2(&spk, Span { off: 0, len: 4096 })
                .unwrap()
                .segs
                .is_empty()
        );
        put(&mut spk, 76, &(-5i32).to_le_bytes());
        assert!(
            parse_spk_type2(&spk, Span { off: 0, len: 4096 })
                .unwrap()
                .segs
                .is_empty()
        );
    }
}
