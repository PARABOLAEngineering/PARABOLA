# Suites 2 / 7 / 8 — frames, sidereal, fixed stars, time scales (work in progress)

Scope: `edge_case_parity.rs` suites 2 (Flags & Sidereal), 7 (Fixed stars), 8 (Calendar / ΔT / sidereal time).

Clean-room statement: all findings below were obtained by black-box calls into the OLD library
(`libold_laminar.so`) through its public C ABI, by comparison with JPL Horizons truth already stored in
`parity_bench/horizons_*truth.*`, and from published literature. No Swiss Ephemeris source, header or
binary internals were opened, read, grepped or disassembled.

## Baseline (before this work)

| Suite | Failures |
| --- | ---: |
| 1 Houses | 79 |
| 2 Flags & Sidereal | 262 |
| 3 Lunar points / nod_aps | 362 |
| 4 Horizon | 120 |
| 5 Eclipses | 5 |
| 6 Pheno | 0 |
| 7 Fixed stars | 7 |
| 8 Calendar / ΔT / sidtime | 1 |
| 9, 10 | 0 |
| **Total** | **836** |

## Classification (in progress — see final report section once complete)

* (a) BUG in NEW → fixed
* (b) CONVENTION → match OLD black-box behaviour
* (c) OLD less accurate than truth → keep NEW, evidence + narrow harness tolerance
