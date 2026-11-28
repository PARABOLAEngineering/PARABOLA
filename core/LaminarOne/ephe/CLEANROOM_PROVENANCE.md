# Clean-Room Ephemeris Provenance (`experimental_cleanroom_core/`)

- Container: `ephe_blob.bin` (`PARABOLA-EPHE-00` v1, 191018752 bytes = 182.17 MiB)
- Codec: `PARABOLA-CZ-01` v1 (Clean-room Apache-2.0, patent-free Golomb-Rice + C^2/AR2 + KeplerSF/HarmCorot)
- Profile: `full` (`-13000..17000`)
- Container SHA-256: `66cca27caa83ccbbcf8cca116c8ac8cf7cb92e78b77faac8216814970e50932d`
- Coverage: DE441 `-13000..17000 CE` (PARABOLA-CZ-01 <= 0.05 mas) + SB441 Ceres/Pallas/Juno/Vesta + Horizons Chiron/Pholus (1600-2500) + AST300 (NAIF / Jim Baer) + analytical fallback outside spans
- Forbidden vendor `.se1` / `.txt` files present: **0**
- Forbidden ESA `CC BY-NC` datasets present: **0**

| Entry | Size (bytes) | SHA-256 | Provenance / License |
| :--- | ---: | :--- | :--- |
| `ast300_cz.bin` | 12048952 | `a5b6ba6c5fa5ba79a275ab73f12c81bcc41c1dfdc7c63100b65ed80bac2e8cf9` | NASA/JPL NAIF CODES 300 asteroids & Jim Baer (CODES / BC405.2) compressed PARABOLA-CZ-01 |
| `centaurs_cheb.bin` | 1480448 | `15dc80dd3e11efae23f178b6a77a6dab929d902df6d81482414fbeb4c6c9762e` | NASA/JPL Horizons Chiron & Pholus (1600-2500, full Horizons small-body span) Chebyshev fit, <= 20 m vs Horizons |
| `codes_300ast_20100725.cmt` | 13229 | `6fffa31a3d91276aa9bcb2ef9737806df57c6d95702193a785f6cc53534de1f8` | NASA/JPL NAIF CODES 300 comment kernel (Boris V. Semenov / Jim Baer) |
| `codes_300ast_20100725.tf` | 25584 | `15ee3b1731817774672725ccc226b249eb9ca5aa5d0a6a7805c91e5f57497f40` | NASA/JPL NAIF CODES 300 frame kernel |
| `de441_cz.bin` | 159724949 | `47f34bf8ef9e466036eb57b07365ba92f825c33c06b56bd4a751ac13398f4053` | NASA/JPL DE441 compressed PARABOLA-CZ-01 (-13000..17000 CE, <= 0.05 mas) |
| `deltat_usno.tsv` | 26022 | `c8ffb7b6e219efcc69a38d639d14fdd3a262cda7e3765c0a411587766c6f6d8b` | USNO historical + observed + predicted DeltaT table (1657-2033, 17 U.S.C. 105 Public Domain) |
| `eop_ut1_utc.tsv` | 738282 | `d12d7cae3d93504479fc4279a5783eb0d738905b40e08ea77ebe784079cef403` | USNO finals2000A.all IERS UT1-UTC / polar motion table (1973-2027) |
| `fk6_stars.tsv` | 33342 | `27795951c46408705667109cd1bfd85998cb7f1d918d670b2497f29490fae90e` | GAVO FK6 (CC0-1.0) + USNO/IAU/Hipparcos fundamental anchor star catalog |
| `sb441_cz.bin` | 16074503 | `b873c2a418853542ee8c5f23a84980ba5484a07269a5cfb4c7187e2171db6cad` | NASA/JPL SB441-N16 Ceres/Pallas/Juno/Vesta compressed PARABOLA-CZ-01 |
| `tai-utc.dat` | 3321 | `3524e1ae34d67e858873a89e59983bbc5bd100221da898e796c1b36036a310c3` | USNO Leap Second Table (17 U.S.C. 105 Public Domain) |
