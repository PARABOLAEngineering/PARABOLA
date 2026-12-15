# Clean-Room Ephemeris Provenance (`experimental_cleanroom_core/`)

- Container: `ephe_blob.bin` (`PARABOLA-EPHE-00` v1, 129585152 bytes = 123.58 MiB)
- Codec: `PARABOLA-CZ-01` v1 (Clean-room Apache-2.0, patent-free Golomb-Rice + C^2/AR2 + KeplerSF/HarmCorot)
- Profile: `full` (`-13000..17000`)
- Container SHA-256: `a2876e1dc6473285e43f1e4ca5bbd714f8110ffef0ad7f4cae5efc995ad28306`
- Coverage: DE441 `-13000..17000 CE` (PARABOLA-CZ-01 <= 0.4 mas geocentric within 3000 yr of 2026, <= 1 mas beyond) + SB441 Ceres/Pallas/Juno/Vesta + AST300 (NAIF / Jim Baer) + analytical fallback outside spans
- Forbidden third-party/vendor `.se1` / `.txt` files present: **0**
- Forbidden ESA `CC BY-NC` datasets present: **0**

| Entry | Size (bytes) | SHA-256 | Provenance / License |
| :--- | ---: | :--- | :--- |
| `ast300_cz.bin` | 11661610 | `ae17c51fdb23525ea7c8f242eb0407e232fd3c0f0198a3dd3d1323b9dc55ec72` | NASA/JPL NAIF CODES 300 asteroids & Jim Baer (CODES / BC405.2) compressed PARABOLA-CZ-01 |
| `centaurs_cheb.bin` | 1480448 | `15dc80dd3e11efae23f178b6a77a6dab929d902df6d81482414fbeb4c6c9762e` | NASA/JPL Horizons Chiron & Pholus (1600-2500, full Horizons small-body span) Chebyshev fit, <= 20 m vs Horizons |
| `codes_300ast_20100725.cmt` | 13229 | `6fffa31a3d91276aa9bcb2ef9737806df57c6d95702193a785f6cc53534de1f8` | NASA/JPL NAIF CODES 300 comment kernel (Boris V. Semenov / Jim Baer) |
| `codes_300ast_20100725.tf` | 25584 | `15ee3b1731817774672725ccc226b249eb9ca5aa5d0a6a7805c91e5f57497f40` | NASA/JPL NAIF CODES 300 frame kernel |
| `de441_cz.bin` | 102329345 | `7193b483bdf4a2e9cfe39bf60a6f183c5130a4bbeef555a99c65b0156eb73502` | NASA/JPL DE441 compressed PARABOLA-CZ-01 (-13000..17000 CE, <= 0.4 mas geocentric within 3000 yr of 2026, <= 1 mas beyond) |
| `deltat_usno.tsv` | 14 | `dd845feedce5f7bc75367a32825e0d9df2062448b954a4fd22262bc289fce310` | USNO historical + observed + predicted DeltaT table (1657-2033, 17 U.S.C. 105 Public Domain) |
| `eop_ut1_utc.tsv` | 738541 | `a2d3353ef52688f8e09b9d852f479bdfb2f397856ec6b75d907f8d724b7a6bf8` | USNO finals2000A.all IERS UT1-UTC / polar motion table (1973-2027) |
| `fk6_stars.tsv` | 29655 | `f38f6bdede2729077cdeb7cc1bd23af3b1f9bf6735fe26c1a77674ed086e6487` | GAVO FK6 (CC0-1.0) + USNO/IAU/Hipparcos fundamental anchor star catalog |
| `sb441_cz.bin` | 13272842 | `459800b016cb735f67ad452f1d6ee4d0da719c20508d73c080406b3da51d9e3f` | NASA/JPL SB441-N16 Ceres/Pallas/Juno/Vesta compressed PARABOLA-CZ-01 |
| `tai-utc.dat` | 3321 | `3524e1ae34d67e858873a89e59983bbc5bd100221da898e796c1b36036a310c3` | USNO Leap Second Table (17 U.S.C. 105 Public Domain) |
