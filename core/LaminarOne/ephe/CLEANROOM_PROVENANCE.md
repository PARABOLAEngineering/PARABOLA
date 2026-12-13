# Clean-Room Ephemeris Provenance (`experimental_cleanroom_core/`)

- Container: `ephe_blob.bin` (`PARABOLA-EPHE-00` v1, 129613824 bytes = 123.61 MiB)
- Codec: `PARABOLA-CZ-01` v1 (Clean-room Apache-2.0, patent-free Golomb-Rice + C^2/AR2 + KeplerSF/HarmCorot)
- Profile: `full` (`-13000..17000`)
- Container SHA-256: `fe19e4e1c691a42354b899d30e1a2115a67c185ad31624f1b2e7bcb14e9aedc0`
- Coverage: DE441 `-13000..17000 CE` (PARABOLA-CZ-01 <= 0.4 mas geocentric within 3000 yr of 2026, <= 1 mas beyond) + SB441 Ceres/Pallas/Juno/Vesta + AST300 (NAIF / Jim Baer) + analytical fallback outside spans
- Forbidden third-party/vendor `.se1` / `.txt` files present: **0**
- Forbidden ESA `CC BY-NC` datasets present: **0**

| Entry | Size (bytes) | SHA-256 | Provenance / License |
| :--- | ---: | :--- | :--- |
| `ast300_cz.bin` | 11661610 | `7cca85d7ea88a403944f36d6bf96c1f1515da75d659ca4223086ab09b0154321` | NASA/JPL NAIF CODES 300 asteroids & Jim Baer (CODES / BC405.2) compressed PARABOLA-CZ-01 |
| `centaurs_cheb.bin` | 1480448 | `15dc80dd3e11efae23f178b6a77a6dab929d902df6d81482414fbeb4c6c9762e` | NASA/JPL Horizons Chiron & Pholus (1600-2500, full Horizons small-body span) Chebyshev fit, <= 20 m vs Horizons |
| `codes_300ast_20100725.cmt` | 13229 | `6fffa31a3d91276aa9bcb2ef9737806df57c6d95702193a785f6cc53534de1f8` | NASA/JPL NAIF CODES 300 comment kernel (Boris V. Semenov / Jim Baer) |
| `codes_300ast_20100725.tf` | 25584 | `15ee3b1731817774672725ccc226b249eb9ca5aa5d0a6a7805c91e5f57497f40` | NASA/JPL NAIF CODES 300 frame kernel |
| `de441_cz.bin` | 102329284 | `20d807105f09b0808a4a0bb32573848f69fa0af6e7f918ef011e61c7175d10e7` | NASA/JPL DE441 compressed PARABOLA-CZ-01 (-13000..17000 CE, <= 0.4 mas geocentric within 3000 yr of 2026, <= 1 mas beyond) |
| `deltat_usno.tsv` | 26022 | `c8ffb7b6e219efcc69a38d639d14fdd3a262cda7e3765c0a411587766c6f6d8b` | USNO historical + observed + predicted DeltaT table (1657-2033, 17 U.S.C. 105 Public Domain) |
| `eop_ut1_utc.tsv` | 738282 | `d12d7cae3d93504479fc4279a5783eb0d738905b40e08ea77ebe784079cef403` | USNO finals2000A.all IERS UT1-UTC / polar motion table (1973-2027) |
| `fk6_stars.tsv` | 33342 | `27795951c46408705667109cd1bfd85998cb7f1d918d670b2497f29490fae90e` | GAVO FK6 (CC0-1.0) + USNO/IAU/Hipparcos fundamental anchor star catalog |
| `sb441_cz.bin` | 13272843 | `f81af0957a46c674506fe55eaa6412542ca436d1cd78f8c405014cfd829a972a` | NASA/JPL SB441-N16 Ceres/Pallas/Juno/Vesta compressed PARABOLA-CZ-01 |
| `tai-utc.dat` | 3321 | `3524e1ae34d67e858873a89e59983bbc5bd100221da898e796c1b36036a310c3` | USNO Leap Second Table (17 U.S.C. 105 Public Domain) |
