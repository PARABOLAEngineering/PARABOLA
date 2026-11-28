# Parity against upstream Swiss Ephemeris v2.10.04 (2026-11-28)

The parity suite's reference is now the upstream Swiss Ephemeris, pinned to tag
`v2.10.04` (commit `bbdf98be1df7996c9147ebba6c3e13c5743a881b`), fetched and built
unmodified by `scripts/fetch_reference_swisseph.sh` into the gitignored
`parity_bench/reference/`. It is used strictly as a black box through its
`swe_*` C ABI; its source is not read and never enters this repository. The
previous reference, the archived `libold_laminar.so`, is still selectable with
`PARABOLA_OLD_SO` / `PARABOLA_OLD_EPHE`.

Harness changes: Laminar-only exports (`swe_cache_clear`, `swi_ast300_*`) are
optional; a reference that cannot compute a case because its distribution ships
no data file for it (asteroid `se00433s.se1`) is reported as **skipped**, not as
a pass or a failure; suite 8 now checks every ΔT model 1–6 explicitly.

## Results (`edge_case_parity`, all 10 suites)

| Suite | Result |
|---|---|
| 1 Houses | 4410/4410 |
| 2 Flags & sidereal | 511 pass, 50 accepted, 45 skipped (433 Eros: no upstream data file) |
| 3 Lunar points | 641 pass, 7 accepted |
| 4 Refraction / rise-set | 403/403 |
| 5 Eclipses | 10/10 |
| 6 Phenomena | 36/36 |
| 7 Fixed stars | 105 pass, 7 accepted (Vega radial velocity) |
| 8 Calendar / ΔT / sidereal time | **37/57, 20 failed** |
| 9 FFI boundaries | 11/11 |
| 10 Cache consistency | 1/1 |

## ΔT findings (black-box, `swe_deltat_ex`)

1. **Upstream added ΔT model 6 and made it the default.** The older reference
   had no model 6 and defaulted to model 5 (Stephenson, Morrison & Hohenkerk
   2016). Laminar One has no model 6: selecting 6 silently falls back to 5, and
   the default stays 5. Differences: 2043 s at −3000, 160 s at −500, 185 s at
   1000, 20 s at 1600; identical after ~1955. Sidereal time inherits it
   (4.8 s at −3000).
2. **Model 5 matches upstream to < 0.5 s at every year tested.**
3. **Laminar One's models 1–4 are wrong.** Models 1–4 differ from upstream by up
   to 1358 s (model 1 at −500), and 1/3 and 2/4 return identical values, i.e.
   the selector is not wired to four distinct models.

Open decisions: implement model 6 (and decide whether it becomes PARABOLA's
default), and repair models 1–4, each from its published source.
