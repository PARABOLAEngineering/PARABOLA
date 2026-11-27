# Suite 5 — Solar & Lunar Eclipses: parity findings

Status: IN PROGRESS (analysis complete, implementation pending)

## Clean-room statement
No Swiss Ephemeris source, header or binary internals were opened, read, grepped or
disassembled. OLD (`libold_laminar.so`) was used strictly as a black box through its
exported C API (`swe_sol_eclipse_when_glob`, `swe_lun_eclipse_when`, `swe_calc_ut`,
`swe_deltat_ex`, `swe_julday`). Independent truth comes from published literature only:
F. Espenak & J. Meeus, *Five Millennium Canon of Solar Eclipses* (NASA TP-2006-214141) and
*of Lunar Eclipses* (NASA TP-2009-214172) as published on eclipse.gsfc.nasa.gov and
eclipsewise.com; NASA "Enlargement of Earth's Shadows" page (Danjon/Chauvenet formulas);
textbook Besselian-element geometry (Explanatory Supplement; Meeus, *Elements of Solar
Eclipses*). No text or code was copied from any source.

## Baseline (before)
Suite 5: 5/10 passed, 5 failed (all solar: `sol_2024_total_fwd`, `sol_2024_close_0.02d`,
`sol_2023_annular`, `sol_2023_hybrid`, `sol_back_2024`).

## Black-box behaviour of OLD (convention, to be matched)
### Solar `swe_sol_eclipse_when_glob`
* rc: central total `0x5`, central annular `0x9`, hybrid `0x21` (CENTRAL|ANNULAR_TOTAL),
  non-central total `0x6`, non-central annular `0xa`, partial `0x12` (PARTIAL|NONCENTRAL).
* tret: [0] greatest eclipse, [1] geocentric RA conjunction (== Besselian x(t)=0,
  identical to <1 ms), [2]/[3] P1/P4, [4]/[5] U1/U4 (umbral/antumbral external contacts,
  also for non-central T/A), [6]/[7] C1/C2 (central line begin/end; 0 if non-central),
  [8]/[9] 0.
* `ifltype` rule (explains all 131 probed values 0x00..0x7f, 0x80, 0x100, 0x400):
  1. `0` → any eclipse;
  2. exactly one of TOTAL/ANNULAR/PARTIAL/ANNULAR_TOTAL → CENTRAL|NONCENTRAL implied;
  3. accept iff `E & ifl & (CENTRAL|NONCENTRAL) != 0` and
     `E & ifl & (TOTAL|ANNULAR|PARTIAL|ANNULAR_TOTAL) != 0`;
  4. exactly `PARTIAL|CENTRAL` and exactly `ANNULAR_TOTAL|NONCENTRAL` → immediate error.
  Unsatisfiable masks make OLD scan 7–14 s to the end of its ephemeris and fail (rc −1);
  NEW fails immediately with the same rc.
* Start-time margin: forward search returns an eclipse only if `GE > tjd_start + 1e-4 d`;
  backward only if `GE < tjd_start − 1e-4 d` (bisected to 8.6400 s, both directions).
### Lunar `swe_lun_eclipse_when`
* rc: TOTAL `0x4`, PARTIAL `0x10`, PENUMBRAL `0x40`; tret [0] GE, [2]/[3] U1/U4,
  [4]/[5] U2/U3, [6]/[7] P1/P4, others 0. Same 1e-4 d start margin.
* `ifltype`: CENTRAL/NONCENTRAL ignored; ANNULAR/ANNULAR_TOTAL ignored but error if nothing
  else remains; empty mask → any type; otherwise accept iff `E & mask != 0`.

## Root causes in NEW (before)
| # | Finding | Class |
|---|---------|-------|
| 1 | Umbral radius sign inverted (`l2_center`/`l2_limb` are −L2): every total classified annular and vice versa (2024-04-08 → 0x9, 2023-10-14 → 0x5) | BUG |
| 2 | Hybrid test wrong (`l2_center<0 && l2_limb>0` = "annular at centre, total at limb", impossible) — 2023-04-20, 2013-11-03 reported annular | BUG |
| 3 | Non-central total/annular eclipses reported PARTIAL (2014-04-29, 2043-04-09, 2043-10-03) | BUG |
| 4 | tret[4]/[5] held centre-line limits (C1/C2) instead of umbral contacts U1/U4; tret[6]/[7] empty | BUG/CONVENTION |
| 5 | Lunar shadow: (1+1/85)·(πM+πS±sS) instead of Danjon 1.01·πM+πS±sS (NASA canon); penumbral contacts 31–47 s early/late, umbral 12–60 s | BUG |
| 6 | Search horizon 80 lunations: rare types (e.g. TOTAL|NONCENTRAL from 2013 → 2043) not found | BUG |
| 7 | ifltype semantics / start margin differ from OLD | CONVENTION |

## Independent truth (Espenak, TD; libraries converted with their own ΔT)
Solar, seconds (lib − published):

| eclipse | GE OLD/NEW | P1 OLD/NEW | P4 OLD/NEW | C1 OLD/NEW | C2 OLD/NEW |
|---|---|---|---|---|---|
| 2024-04-08 T | +0.05/−0.02 | +2.65/−0.12 | −12.75/+0.06 | +0.31/−0.03 | −5.48/−0.07 |
| 2023-10-14 A | −0.17/−0.00 | +15.03/−0.16 | −2.60/+0.09 | +6.28/−0.0 | −0.17/+0.1 |
| 2014-04-29 A− | +3.73/−0.07 | +20.52/−0.14 | −10.31/+0.06 | — | — |
| 2043-04-09 T+ | −1.59/−0.08 | +2.56/−0.13 | −17.80/+0.02 | — | — |
| 2025-03-29 P | −1.56/−0.12 | +3.06/−0.14 | −17.52/+0.08 | — | — |

OLD's contacts imply an Earth outline up to 0.0023 R⊕ smaller than the WGS-84 ellipsoid at
high latitude (latitude-dependent), so OLD is up to 20 s off for P1/P4 and up to 88 s for
non-central U1/U4 (2014-04-29). NEW's oblate-outline geometry reproduces the published
values to ~0.1 s → keep NEW geometry (class c); harness tolerance (120 s) already covers it.

Lunar GE (min. Moon–shadow-axis distance), lib − published: OLD up to 5.1 s, NEW ≤ 0.1 s
(6 eclipses) → keep NEW GE (class c). OLD's contact radii match Danjon (NASA canon formula)
to ~1″; EclipseWise's newer pages list radii ≈ 1.0137·πM (larger enlargement), so for
contacts the NASA-canon Danjon rule is the reference.
