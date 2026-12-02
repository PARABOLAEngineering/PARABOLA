//! Geocentric lunar theory of Stephen L. Moshier (a truncated ELP2000-85
//! adjusted to JPL DE404 over -3000..+3000), evaluated by an original Rust
//! implementation for Laminar One.
//!
//! Provenance: the periodic coefficient tables (`LON_TERMS`, `LAT_TERMS`,
//! `LON_T_TERMS`, `LAT_T_TERMS`, `LON_T2_TERMS`, `LAT_T2_TERMS`) are S. L.
//! Moshier's analytics (`cmoon.c`, 1991-1995, moshier.net/cmoon.zip) and
//! are byte-identical to that original.  Moshier's material is used with
//! the author's permission for reuse (recorded 2026; see
//! `docs/PROVENANCE.md` and `THIRD_PARTY_NOTICES.md`).  The 25-element
//! `SECULAR` array is the numeric output of a least-squares fit to JPL
//! DE404 (public-domain ephemeris data) and carries no borrowed expression.
//! The evaluation code below is an original Rust design and is not derived
//! from legacy vendor/Swiss-Ephemeris source.
//!
//! Output frame: geocentric longitude, latitude and distance in the mean
//! ecliptic and equinox of date.  Consumed by `SEFLG_MOSEPH` and by the
//! interpolated apsis routines.
#![allow(clippy::approx_constant)] // published series coefficients / sample angles, not truncated π

/// Secular coefficients of the DE404 simultaneous least-squares fit, as
/// adopted by the reference ephemeris (`swemmoon.c`, the `!MOSH_MOON_200`
/// branch).  Indices 0-11 replace the `t²`/`t³`/`t⁴` terms of `F`, `l`, `D`
/// and `L`; indices 12-24 are the `t²` planetary longitude terms.  These are
/// slightly different from Moshier's 1992 `cmoon.c` constants; the refit was
/// verified to be marginally closer to DE441 at deep epochs (see
/// `docs/PROVENANCE.md`), so the refit is kept for both parity and accuracy.
const SECULAR: [f64; 25] = [
    -1.312045233711e+01, -1.138215912580e-03, -9.646018347184e-06, 3.146734198839e+01,
    4.768357585780e-02, -3.421689790404e-04, -6.847070905410e+00, -5.834100476561e-03,
    -2.905334122698e-04, -5.663161722088e+00, 5.722859298199e-03, -8.466472828815e-05,
    -8.429817796435e+01, -2.072552484689e+02, 7.876842214863e+00, 1.836463749022e+00,
    -1.557471855361e+01, -2.006969124724e+01, 2.152670284757e+01, -6.179946916139e+00,
    -9.070028191196e-01, -1.270848233038e+01, -2.145589319058e+00, 1.381936399935e+01,
    -1.999840061168e+00,
];

const LON_TERMS: [i16; 944] = [
    0, 0, 1, 0, 22639, 5858, -20905, -3550,
    2, 0, -1, 0, 4586, 4383, -3699, -1109,
    2, 0, 0, 0, 2369, 9139, -2955, -9676,
    0, 0, 2, 0, 769, 257, -569, -9251,
    0, 1, 0, 0, -666, -4171, 48, 8883,
    0, 0, 0, 2, -411, -5957, -3, -1483,
    2, 0, -2, 0, 211, 6556, 246, 1585,
    2, -1, -1, 0, 205, 4358, -152, -1377,
    2, 0, 1, 0, 191, 9562, -170, -7331,
    2, -1, 0, 0, 164, 7285, -204, -5860,
    0, 1, -1, 0, -147, -3213, -129, -6201,
    1, 0, 0, 0, -124, -9881, 108, 7427,
    0, 1, 1, 0, -109, -3803, 104, 7552,
    2, 0, 0, -2, 55, 1771, 10, 3211,
    0, 0, 1, 2, -45, -996, 0, 0,
    0, 0, 1, -2, 39, 5333, 79, 6606,
    4, 0, -1, 0, 38, 4298, -34, -7825,
    0, 0, 3, 0, 36, 1238, -23, -2104,
    4, 0, -2, 0, 30, 7726, -21, -6363,
    2, 1, -1, 0, -28, -3971, 24, 2085,
    2, 1, 0, 0, -24, -3582, 30, 8238,
    1, 0, -1, 0, -18, -5847, -8, -3791,
    1, 1, 0, 0, 17, 9545, -16, -6747,
    2, -1, 1, 0, 14, 5303, -12, -8314,
    2, 0, 2, 0, 14, 3797, -10, -4448,
    4, 0, 0, 0, 13, 8991, -11, -6500,
    2, 0, -3, 0, 13, 1941, 14, 4027,
    0, 1, -2, 0, -9, -6791, -7, -27,
    2, 0, -1, 2, -9, -3659, 0, 7740,
    2, -1, -2, 0, 8, 6055, 10, 562,
    1, 0, 1, 0, -8, -4531, 6, 3220,
    2, -2, 0, 0, 8, 502, -9, -8845,
    0, 1, 2, 0, -7, -6302, 5, 7509,
    0, 2, 0, 0, -7, -4475, 1, 657,
    2, -2, -1, 0, 7, 3712, -4, -9501,
    2, 0, 1, -2, -6, -3832, 4, 1311,
    2, 0, 0, 2, -5, -7416, 0, 0,
    4, -1, -1, 0, 4, 3740, -3, -9580,
    0, 0, 2, 2, -3, -9976, 0, 0,
    3, 0, -1, 0, -3, -2097, 3, 2582,
    2, 1, 1, 0, -2, -9145, 2, 6164,
    4, -1, -2, 0, 2, 7319, -1, -8970,
    0, 2, -1, 0, -2, -5679, -2, -1171,
    2, 2, -1, 0, -2, -5212, 2, 3536,
    2, 1, -2, 0, 2, 4889, 0, 1437,
    2, -1, 0, -2, 2, 1461, 0, 6571,
    4, 0, 1, 0, 1, 9777, -1, -4226,
    0, 0, 4, 0, 1, 9337, -1, -1169,
    4, -1, 0, 0, 1, 8708, -1, -5714,
    1, 0, -2, 0, -1, -7530, -1, -7385,
    2, 1, 0, -2, -1, -4372, 0, -1357,
    0, 0, 2, -2, -1, -3726, -4, -4212,
    1, 1, 1, 0, 1, 2618, 0, -9333,
    3, 0, -2, 0, -1, -2241, 0, 8624,
    4, 0, -3, 0, 1, 1868, 0, -5142,
    2, -1, 2, 0, 1, 1770, 0, -8488,
    0, 2, 1, 0, -1, -1617, 1, 1655,
    1, 1, -1, 0, 1, 777, 0, 8512,
    2, 0, 3, 0, 1, 595, 0, -6697,
    2, 0, 1, 2, 0, -9902, 0, 0,
    2, 0, -4, 0, 0, 9483, 0, 7785,
    2, -2, 1, 0, 0, 7517, 0, -6575,
    0, 1, -3, 0, 0, -6694, 0, -4224,
    4, 1, -1, 0, 0, -6352, 0, 5788,
    1, 0, 2, 0, 0, -5840, 0, 3785,
    1, 0, 0, -2, 0, -5833, 0, -7956,
    6, 0, -2, 0, 0, 5716, 0, -4225,
    2, 0, -2, -2, 0, -5606, 0, 4726,
    1, -1, 0, 0, 0, -5569, 0, 4976,
    0, 1, 3, 0, 0, -5459, 0, 3551,
    2, 0, -2, 2, 0, -5357, 0, 7740,
    2, 0, -1, -2, 0, 1790, 8, 7516,
    3, 0, 0, 0, 0, 4042, -1, -4189,
    2, -1, -3, 0, 0, 4784, 0, 4950,
    2, -1, 3, 0, 0, 932, 0, -585,
    2, 0, 2, -2, 0, -4538, 0, 2840,
    2, -1, -1, 2, 0, -4262, 0, 373,
    0, 0, 0, 4, 0, 4203, 0, 0,
    0, 1, 0, 2, 0, 4134, 0, -1580,
    6, 0, -1, 0, 0, 3945, 0, -2866,
    2, -1, 0, 2, 0, -3821, 0, 0,
    2, -1, 1, -2, 0, -3745, 0, 2094,
    4, 1, -2, 0, 0, -3576, 0, 2370,
    1, 1, -2, 0, 0, 3497, 0, 3323,
    2, -3, 0, 0, 0, 3398, 0, -4107,
    0, 0, 3, 2, 0, -3286, 0, 0,
    4, -2, -1, 0, 0, -3087, 0, -2790,
    0, 1, -1, -2, 0, 3015, 0, 0,
    4, 0, -1, -2, 0, 3009, 0, -3218,
    2, -2, -2, 0, 0, 2942, 0, 3430,
    6, 0, -3, 0, 0, 2925, 0, -1832,
    2, 1, 2, 0, 0, -2902, 0, 2125,
    4, 1, 0, 0, 0, -2891, 0, 2445,
    4, -1, 1, 0, 0, 2825, 0, -2029,
    3, 1, -1, 0, 0, 2737, 0, -2126,
    0, 1, 1, 2, 0, 2634, 0, 0,
    1, 0, 0, 2, 0, 2543, 0, 0,
    3, 0, 0, -2, 0, -2530, 0, 2010,
    2, 2, -2, 0, 0, -2499, 0, -1089,
    2, -3, -1, 0, 0, 2469, 0, -1481,
    3, -1, -1, 0, 0, -2314, 0, 2556,
    4, 0, 2, 0, 0, 2185, 0, -1392,
    4, 0, -1, 2, 0, -2013, 0, 0,
    0, 2, -2, 0, 0, -1931, 0, 0,
    2, 2, 0, 0, 0, -1858, 0, 0,
    2, 1, -3, 0, 0, 1762, 0, 0,
    4, 0, -2, 2, 0, -1698, 0, 0,
    4, -2, -2, 0, 0, 1578, 0, -1083,
    4, -2, 0, 0, 0, 1522, 0, -1281,
    3, 1, 0, 0, 0, 1499, 0, -1077,
    1, -1, -1, 0, 0, -1364, 0, 1141,
    1, -3, 0, 0, 0, -1281, 0, 0,
    6, 0, 0, 0, 0, 1261, 0, -859,
    2, 0, 2, 2, 0, -1239, 0, 0,
    1, -1, 1, 0, 0, -1207, 0, 1100,
    0, 0, 5, 0, 0, 1110, 0, -589,
    0, 3, 0, 0, 0, -1013, 0, 213,
    4, -1, -3, 0, 0, 998, 0, 0,
];

const LAT_TERMS: [i16; 462] = [
    0, 0, 0, 1, 18461, 2387,
    0, 0, 1, 1, 1010, 1671,
    0, 0, 1, -1, 999, 6936,
    2, 0, 0, -1, 623, 6524,
    2, 0, -1, 1, 199, 4837,
    2, 0, -1, -1, 166, 5741,
    2, 0, 0, 1, 117, 2607,
    0, 0, 2, 1, 61, 9120,
    2, 0, 1, -1, 33, 3572,
    0, 0, 2, -1, 31, 7597,
    2, -1, 0, -1, 29, 5766,
    2, 0, -2, -1, 15, 5663,
    2, 0, 1, 1, 15, 1216,
    2, 1, 0, -1, -12, -941,
    2, -1, -1, 1, 8, 8681,
    2, -1, 0, 1, 7, 9586,
    2, -1, -1, -1, 7, 4346,
    0, 1, -1, -1, -6, -7314,
    4, 0, -1, -1, 6, 5796,
    0, 1, 0, 1, -6, -4601,
    0, 0, 0, 3, -6, -2965,
    0, 1, -1, 1, -5, -6324,
    1, 0, 0, 1, -5, -3684,
    0, 1, 1, 1, -5, -3113,
    0, 1, 1, -1, -5, -759,
    0, 1, 0, -1, -4, -8396,
    1, 0, 0, -1, -4, -8057,
    0, 0, 3, 1, 3, 9841,
    4, 0, 0, -1, 3, 6745,
    4, 0, -1, 1, 2, 9985,
    0, 0, 1, -3, 2, 7986,
    4, 0, -2, 1, 2, 4139,
    2, 0, 0, -3, 2, 1863,
    2, 0, 2, -1, 2, 1462,
    2, -1, 1, -1, 1, 7660,
    2, 0, -2, 1, -1, -6244,
    0, 0, 3, -1, 1, 5813,
    2, 0, 2, 1, 1, 5198,
    2, 0, -3, -1, 1, 5156,
    2, 1, -1, 1, -1, -3178,
    2, 1, 0, 1, -1, -2643,
    4, 0, 0, 1, 1, 1919,
    2, -1, 1, 1, 1, 1346,
    2, -2, 0, -1, 1, 859,
    0, 0, 1, 3, -1, -194,
    2, 1, 1, -1, 0, -8227,
    1, 1, 0, -1, 0, 8042,
    1, 1, 0, 1, 0, 8026,
    0, 1, -2, -1, 0, -7932,
    2, 1, -1, -1, 0, -7910,
    1, 0, 1, 1, 0, -6674,
    2, -1, -2, -1, 0, 6502,
    0, 1, 2, 1, 0, -6388,
    4, 0, -2, -1, 0, 6337,
    4, -1, -1, -1, 0, 5958,
    1, 0, 1, -1, 0, -5889,
    4, 0, 1, -1, 0, 4734,
    1, 0, -1, -1, 0, -4299,
    4, -1, 0, -1, 0, 4149,
    2, -2, 0, 1, 0, 3835,
    3, 0, 0, -1, 0, -3518,
    4, -1, -1, 1, 0, 3388,
    2, 0, -1, -3, 0, 3291,
    2, -2, -1, 1, 0, 3147,
    0, 1, 2, -1, 0, -3129,
    3, 0, -1, -1, 0, -3052,
    0, 1, -2, 1, 0, -3013,
    2, 0, 1, -3, 0, -2912,
    2, -2, -1, -1, 0, 2686,
    0, 0, 4, 1, 0, 2633,
    2, 0, -3, 1, 0, 2541,
    2, 0, -1, 3, 0, -2448,
    2, 1, 1, 1, 0, -2370,
    4, -1, -2, 1, 0, 2138,
    4, 0, 1, 1, 0, 2126,
    3, 0, -1, 1, 0, -2059,
    4, 1, -1, -1, 0, -1719,
];

const LON_T_TERMS: [i16; 304] = [
    0, 1, 0, 0, 16, 7680, -1, -2302,
    2, -1, -1, 0, -5, -1642, 3, 8245,
    2, -1, 0, 0, -4, -1383, 5, 1395,
    0, 1, -1, 0, 3, 7115, 3, 2654,
    0, 1, 1, 0, 2, 7560, -2, -6396,
    2, 1, -1, 0, 0, 7118, 0, -6068,
    2, 1, 0, 0, 0, 6128, 0, -7754,
    1, 1, 0, 0, 0, -4516, 0, 4194,
    2, -2, 0, 0, 0, -4048, 0, 4970,
    0, 2, 0, 0, 0, 3747, 0, -540,
    2, -2, -1, 0, 0, -3707, 0, 2490,
    2, -1, 1, 0, 0, -3649, 0, 3222,
    0, 1, -2, 0, 0, 2438, 0, 1760,
    2, -1, -2, 0, 0, -2165, 0, -2530,
    0, 1, 2, 0, 0, 1923, 0, -1450,
    0, 2, -1, 0, 0, 1292, 0, 1070,
    2, 2, -1, 0, 0, 1271, 0, -6070,
    4, -1, -1, 0, 0, -1098, 0, 990,
    2, 0, 0, 0, 0, 1073, 0, -1360,
    2, 0, -1, 0, 0, 839, 0, -630,
    2, 1, 1, 0, 0, 734, 0, -660,
    4, -1, -2, 0, 0, -688, 0, 480,
    2, 1, -2, 0, 0, -630, 0, 0,
    0, 2, 1, 0, 0, 587, 0, -590,
    2, -1, 0, -2, 0, -540, 0, -170,
    4, -1, 0, 0, 0, -468, 0, 390,
    2, -2, 1, 0, 0, -378, 0, 330,
    2, 1, 0, -2, 0, 364, 0, 0,
    1, 1, 1, 0, 0, -317, 0, 240,
    2, -1, 2, 0, 0, -295, 0, 210,
    1, 1, -1, 0, 0, -270, 0, -210,
    2, -3, 0, 0, 0, -256, 0, 310,
    2, -3, -1, 0, 0, -187, 0, 110,
    0, 1, -3, 0, 0, 169, 0, 110,
    4, 1, -1, 0, 0, 158, 0, -150,
    4, -2, -1, 0, 0, -155, 0, 140,
    0, 0, 1, 0, 0, 155, 0, -250,
    2, -2, -2, 0, 0, -148, 0, -170,
];

const LAT_T_TERMS: [i16; 80] = [
    2, -1, 0, -1, -7430,
    2, 1, 0, -1, 3043,
    2, -1, -1, 1, -2229,
    2, -1, 0, 1, -1999,
    2, -1, -1, -1, -1869,
    0, 1, -1, -1, 1696,
    0, 1, 0, 1, 1623,
    0, 1, -1, 1, 1418,
    0, 1, 1, 1, 1339,
    0, 1, 1, -1, 1278,
    0, 1, 0, -1, 1217,
    2, -2, 0, -1, -547,
    2, -1, 1, -1, -443,
    2, 1, -1, 1, 331,
    2, 1, 0, 1, 317,
    2, 0, 0, -1, 295,
];

const LON_T2_TERMS: [i16; 150] = [
    0, 1, 0, 0, 487, -36,
    2, -1, -1, 0, -150, 111,
    2, -1, 0, 0, -120, 149,
    0, 1, -1, 0, 108, 95,
    0, 1, 1, 0, 80, -77,
    2, 1, -1, 0, 21, -18,
    2, 1, 0, 0, 20, -23,
    1, 1, 0, 0, -13, 12,
    2, -2, 0, 0, -12, 14,
    2, -1, 1, 0, -11, 9,
    2, -2, -1, 0, -11, 7,
    0, 2, 0, 0, 11, 0,
    2, -1, -2, 0, -6, -7,
    0, 1, -2, 0, 7, 5,
    0, 1, 2, 0, 6, -4,
    2, 2, -1, 0, 5, -3,
    0, 2, -1, 0, 5, 3,
    4, -1, -1, 0, -3, 3,
    2, 0, 0, 0, 3, -4,
    4, -1, -2, 0, -2, 0,
    2, 1, -2, 0, -2, 0,
    2, -1, 0, -2, -2, 0,
    2, 1, 1, 0, 2, -2,
    2, 0, -1, 0, 2, 0,
    0, 2, 1, 0, 2, 0,
];

const LAT_T2_TERMS: [i16; 60] = [
    2, -1, 0, -1, -22,
    2, 1, 0, -1, 9,
    2, -1, 0, 1, -6,
    2, -1, -1, 1, -6,
    2, -1, -1, -1, -5,
    0, 1, 0, 1, 5,
    0, 1, -1, -1, 5,
    0, 1, 1, 1, 4,
    0, 1, 1, -1, 4,
    0, 1, 0, -1, 4,
    0, 1, -1, 1, 4,
    2, -2, 0, -1, -2,
];

pub(crate) const MEAN_NODE_CORR: [f64; 304] = [
    -2.56, -2.473, -2.392347, -2.316425, -2.239639, -2.167764, -2.095100, -2.024810, -1.957622, -1.890097,
    -1.826389, -1.763335, -1.701047, -1.643016, -1.584186, -1.527309, -1.473352, -1.418917, -1.367736, -1.317202,
    -1.267269, -1.221121, -1.174218, -1.128862, -1.086214, -1.042998, -1.002491, -0.962635, -0.923176, -0.887191,
    -0.850403, -0.814929, -0.782117, -0.748462, -0.717241, -0.686598, -0.656013, -0.628726, -0.600460, -0.573219,
    -0.548634, -0.522931, -0.499285, -0.476273, -0.452978, -0.432663, -0.411386, -0.390788, -0.372825, -0.353681,
    -0.336230, -0.319520, -0.302343, -0.287794, -0.272262, -0.257166, -0.244534, -0.230635, -0.218126, -0.206365,
    -0.194000, -0.183876, -0.172782, -0.161877, -0.153254, -0.143371, -0.134501, -0.126552, -0.117932, -0.111199,
    -0.103716, -0.096160, -0.090718, -0.084046, -0.078007, -0.072959, -0.067235, -0.062990, -0.058102, -0.053070,
    -0.049786, -0.045381, -0.041317, -0.038165, -0.034501, -0.031871, -0.028844, -0.025701, -0.024018, -0.021427,
    -0.018881, -0.017291, -0.015186, -0.013755, -0.012098, -0.010261, -0.009688, -0.008218, -0.006670, -0.005979,
    -0.004756, -0.003991, -0.002996, -0.001974, -0.001975, -0.001213, -0.000377, -0.000356, 5.779e-05, 0.000378,
    0.000710, 0.001092, 0.000767, 0.000985, 0.001443, 0.001069, 0.001141, 0.001321, 0.001462, 0.001695,
    0.001319, 0.001567, 0.001873, 0.001376, 0.001336, 0.001347, 0.001330, 0.001256, 0.000813, 0.000946,
    0.001079, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.0, -0.000364, -0.000452, -0.001091, -0.001159, -0.001136, -0.001798, -0.002249, -0.002622, -0.002990,
    -0.003555, -0.004425, -0.004758, -0.005134, -0.006065, -0.006839, -0.007474, -0.008283, -0.009411, -0.010786,
    -0.011810, -0.012989, -0.014825, -0.016426, -0.017922, -0.019774, -0.021881, -0.024194, -0.026190, -0.028440,
    -0.031285, -0.033817, -0.036318, -0.039212, -0.042456, -0.045799, -0.048994, -0.052710, -0.056948, -0.061017,
    -0.065181, -0.069843, -0.074922, -0.079976, -0.085052, -0.090755, -0.096840, -0.102797, -0.108939, -0.115568,
    -0.122636, -0.129593, -0.136683, -0.144641, -0.152825, -0.161044, -0.169758, -0.178916, -0.188712, -0.198401,
    -0.208312, -0.219395, -0.230407, -0.241577, -0.253508, -0.265640, -0.278556, -0.291330, -0.304353, -0.318815,
    -0.332882, -0.347316, -0.362895, -0.378421, -0.395061, -0.411748, -0.428666, -0.447477, -0.465636, -0.484277,
    -0.504600, -0.524405, -0.545533, -0.567020, -0.588404, -0.612099, -0.634965, -0.658262, -0.683866, -0.708526,
    -0.734719, -0.761800, -0.788562, -0.818092, -0.846885, -0.876177, -0.908385, -0.939371, -0.972027, -1.006149,
    -1.039634, -1.076135, -1.112156, -1.148490, -1.188312, -1.226761, -1.266821, -1.309156, -1.350583, -1.395223,
    -1.440028, -1.485047, -1.534104, -1.582023, -1.631506, -1.684031, -1.735687, -1.790421, -1.846039, -1.901951,
    -1.961872, -2.021179, -2.081987, -2.146259, -2.210031, -2.276609, -2.344904, -2.413795, -2.486559, -2.559564,
    -2.634215, -2.712692, -2.791289, -2.872533, -2.956217, -3.040965, -3.129234, -3.218545, -3.309805, -3.404827,
    -3.5008, -3.601, -3.7, -3.8,
];

pub(crate) const MEAN_APSIS_CORR: [f64; 304] = [
    7.525, 7.290, 7.057295, 6.830813, 6.611723, 6.396775, 6.189569, 5.985968, 5.788342, 5.597304,
    5.410167, 5.229946, 5.053389, 4.882187, 4.716494, 4.553532, 4.396734, 4.243718, 4.094282, 3.950865,
    3.810366, 3.674978, 3.543284, 3.414270, 3.290526, 3.168775, 3.050904, 2.937541, 2.826189, 2.719822,
    2.616193, 2.515431, 2.419193, 2.323782, 2.232545, 2.143635, 2.056803, 1.974913, 1.893874, 1.816201,
    1.741957, 1.668083, 1.598335, 1.529645, 1.463016, 1.399693, 1.336905, 1.278097, 1.220965, 1.165092,
    1.113071, 1.060858, 1.011007, 0.963701, 0.916523, 0.872887, 0.829596, 0.788486, 0.750017, 0.711177,
    0.675589, 0.640303, 0.605303, 0.573490, 0.541113, 0.511482, 0.483159, 0.455210, 0.430305, 0.404643,
    0.380782, 0.358524, 0.335405, 0.315244, 0.295131, 0.275766, 0.259223, 0.241586, 0.225890, 0.210404,
    0.194775, 0.181573, 0.167246, 0.154514, 0.143435, 0.131131, 0.121648, 0.111835, 0.102474, 0.094284,
    0.085204, 0.078240, 0.070697, 0.063696, 0.058894, 0.052390, 0.047632, 0.043129, 0.037823, 0.034143,
    0.029188, 0.025648, 0.021972, 0.018348, 0.017127, 0.013989, 0.011967, 0.011003, 0.007865, 0.007033,
    0.005574, 0.004060, 0.003699, 0.002465, 0.002889, 0.002144, 0.001018, 0.001757, -9.67e-05, -0.000734,
    -0.000392, -0.001546, -0.000863, -0.001266, -0.000933, -0.000503, -0.001304, 0.000238, -0.000507, -0.000897,
    0.000647, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.0, 0.000514, 0.000683, 0.002228, 0.001974, 0.003485, 0.004280, 0.005409, 0.007468, 0.007938,
    0.011012, 0.012525, 0.013757, 0.016757, 0.017932, 0.020780, 0.023416, 0.026386, 0.030428, 0.033512,
    0.038789, 0.043126, 0.047778, 0.054175, 0.058891, 0.065878, 0.072345, 0.079668, 0.088238, 0.095307,
    0.104873, 0.113533, 0.122336, 0.133205, 0.142922, 0.154871, 0.166488, 0.179234, 0.193928, 0.207262,
    0.223089, 0.238736, 0.254907, 0.273232, 0.291085, 0.311046, 0.331025, 0.351955, 0.374422, 0.396341,
    0.420772, 0.444867, 0.469984, 0.497448, 0.524717, 0.554752, 0.584581, 0.616272, 0.649744, 0.682947,
    0.719405, 0.755834, 0.793780, 0.833875, 0.873893, 0.917340, 0.960429, 1.005471, 1.052384, 1.099317,
    1.149508, 1.200130, 1.253038, 1.307672, 1.363480, 1.422592, 1.481900, 1.544111, 1.607982, 1.672954,
    1.741025, 1.809727, 1.882038, 1.955243, 2.029956, 2.108428, 2.186805, 2.268697, 2.352071, 2.437370,
    2.525903, 2.615415, 2.709082, 2.804198, 2.901704, 3.002606, 3.104412, 3.210406, 3.317733, 3.428386,
    3.541634, 3.656634, 3.775988, 3.896306, 4.020480, 4.146814, 4.275356, 4.408257, 4.542282, 4.681174,
    4.822524, 4.966424, 5.114948, 5.264973, 5.419906, 5.577056, 5.737688, 5.902347, 6.069138, 6.241065,
    6.415155, 6.593317, 6.774853, 6.959322, 7.148845, 7.340334, 7.537156, 7.737358, 7.940882, 8.149932,
    8.361576, 8.579150, 8.799591, 9.024378, 9.254584, 9.487362, 9.726535, 9.968784, 10.216089, 10.467716,
    10.725293, 10.986, 11.25, 11.52,
];

const J2000: f64 = 2_451_545.0;
const ARCSEC: f64 = std::f64::consts::PI / 648_000.0;
const KM_PER_AU: f64 = 149_597_870.7;

/// 27.55454988 days, the anomalistic month used to phase the apsis search.
const ANOMALISTIC_MONTH: f64 = 27.554_549_88;

#[inline]
fn wrap_arcsec(x: f64) -> f64 {
    x - 1_296_000.0 * (x / 1_296_000.0).floor()
}

#[derive(Clone, Copy, Default, Debug)]
struct Polar {
    lon: f64,
    lat: f64,
    dist: f64,
}

/// Highest harmonic of each base argument that the periodic tables use:
/// `D` (elongation) to 6, `l'` (solar anomaly) to 4, `l` (lunar anomaly) to 4,
/// `F` (node argument) to 4.  Multiples above the limit are evaluated as zero,
/// which is exactly what the reference ephemeris does (its scratch arrays are
/// sized and filled to these orders).
const HARMONIC_ORDER: [usize; 4] = [6, 4, 4, 4];

/// Sine/cosine of integer multiples of one base angle, built by the angle
/// addition recurrence.  Signed multiples are supported (`sin(-k a) = -sin(k a)`).
#[derive(Clone, Copy)]
struct Harmonic {
    sin: [f64; 6],
    cos: [f64; 6],
}

impl Harmonic {
    #[inline]
    fn new(angle: f64, order: usize) -> Self {
        let (s1, c1) = angle.sin_cos();
        let mut sin = [0.0f64; 6];
        let mut cos = [0.0f64; 6];
        sin[0] = s1;
        cos[0] = c1;
        for k in 1..order {
            sin[k] = sin[k - 1] * c1 + cos[k - 1] * s1;
            cos[k] = cos[k - 1] * c1 - sin[k - 1] * s1;
        }
        Self { sin, cos }
    }

    /// `sin(k*angle), cos(k*angle)` for the signed multiplier `k != 0`.
    #[inline]
    fn pair(&self, k: i32) -> (f64, f64) {
        let idx = k.unsigned_abs() as usize - 1;
        if k > 0 {
            (self.sin[idx], self.cos[idx])
        } else {
            (-self.sin[idx], self.cos[idx])
        }
    }
}

/// Mean elements, in arcseconds, for the lunar theory's time argument
/// `t = (JD_TT - J2000) / 36525` (Julian centuries).
#[derive(Clone, Copy)]
struct Elements {
    t: f64,
    solar_anomaly: f64,   // l' (Sun)
    node_arg: f64,        // F
    lunar_anomaly: f64,   // l
    elongation: f64,      // D
    lunar_longitude: f64, // L
    venus: f64,
    earth: f64,
    mars: f64,
    jupiter: f64,
    saturn: f64,
}

impl Elements {
    fn new(t: f64) -> Self {
        let t2 = t * t;
        // Split the whole-revolution part of the argument off before the
        // multiplication so that the fast mean motions keep their low-order
        // bits (the unwrapped product reaches ~10^11 arcsec, where one ULP is
        // already a few microarcseconds).
        let frac = t % 1.0;

        // Solar mean anomaly, with the long-term polynomial of the DE404 fit.
        let solar_anomaly = wrap_arcsec(
            129_600_000.0 * frac - 3_418.961_646 * t + 1_287_104.761_54,
        ) + ((((((((1.62e-20 * t - 1.0390e-17) * t - 3.83508e-15) * t
            + 4.237343e-13)
            * t
            + 8.8555011e-11)
            * t
            - 4.77258489e-8)
            * t
            - 1.1297037031e-5)
            * t
            + 1.4732069041e-4)
            * t
            - 0.552_891_801_772)
            * t2;

        let node_arg = wrap_arcsec(
            1_739_232_000.0 * frac + 295_263.098_3 * t - 0.207_941_990_176_0 * t
                + 335_779.557_55,
        ) + ((SECULAR[2] * t + SECULAR[1]) * t + SECULAR[0]) * t2;

        let lunar_anomaly = wrap_arcsec(
            1_717_200_000.0 * frac + 715_923.472_8 * t - 0.203_594_636_853_2 * t
                + 485_868.280_96,
        ) + ((SECULAR[5] * t + SECULAR[4]) * t + SECULAR[3]) * t2;

        let elongation = wrap_arcsec(
            1_601_856_000.0 * frac + 1_105_601.460_3 * t + 0.396_289_329_450_3 * t
                + 1_072_260.735_12,
        ) + ((SECULAR[8] * t + SECULAR[7]) * t + SECULAR[6]) * t2;

        let lunar_longitude = wrap_arcsec(
            1_731_456_000.0 * frac + 1_108_372.832_64 * t - 0.678_491_426_095_3 * t
                + 785_939.955_71,
        ) + ((SECULAR[11] * t + SECULAR[10]) * t + SECULAR[9]) * t2;

        // Mean longitudes of the perturbing planets (Laskar/Bretagnon series).
        let venus = wrap_arcsec(210_664_136.433_548_2 * t + 655_127.283_046)
            + ((((((((-9.36e-23 * t - 1.95e-20) * t + 6.097e-18) * t + 4.43201e-15) * t
                + 2.509418e-13)
                * t
                - 3.0622898e-10)
                * t
                - 2.26602516e-9)
                * t
                - 1.4244812531e-5)
                * t
                + 0.005_871_373_088)
                * t2;

        let earth = wrap_arcsec(129_597_742.266_692_31 * t + 361_679.214_649)
            + ((((((((-1.16e-22 * t + 2.976e-19) * t + 2.8460e-17) * t - 1.08402e-14) * t
                - 1.226182e-12)
                * t
                + 1.7228268e-10)
                * t
                + 1.515912254e-7)
                * t
                + 8.863982531e-6)
                * t
                - 2.0199859001e-2)
                * t2;

        let mars = wrap_arcsec(68_905_077.592_84 * t + 1_279_559.788_66)
            + (-1.043e-5 * t + 9.38012e-3) * t2;

        let jupiter = wrap_arcsec(10_925_660.428_608 * t + 123_665.342_12)
            + (1.543273e-5 * t - 3.060_378_363_51e-1) * t2;

        let saturn = wrap_arcsec(4_399_609.659_32 * t + 180_278.896_94)
            + ((4.475946e-8 * t - 6.874806e-5) * t + 7.561_614_374_43e-1) * t2;

        Self {
            t,
            solar_anomaly,
            node_arg,
            lunar_anomaly,
            elongation,
            lunar_longitude,
            venus,
            earth,
            mars,
            jupiter,
            saturn,
        }
    }

    #[inline]
    fn basis(&self) -> [f64; 10] {
        [
            self.venus,
            self.earth,
            self.mars,
            self.jupiter,
            self.saturn,
            self.elongation,
            self.solar_anomaly,
            self.lunar_anomaly,
            self.node_arg,
            self.lunar_longitude,
        ]
    }
}

/// Combine the four signed multipliers of one table row into `(sin, cos)` of
/// their weighted sum.  `at` is advanced past the multipliers.
#[inline(always)]
fn row_angle(table: &[i16], at: &mut usize, args: &[Harmonic; 4]) -> (f64, f64) {
    let mut sin_acc = 0.0f64;
    let mut cos_acc = 0.0f64;
    let mut have_angle = false;
    for m in 0..4 {
        let j = table[*at] as i32;
        *at += 1;
        if j == 0 {
            continue;
        }
        let (sin_j, cos_j) = args[m].pair(j);
        if have_angle {
            let next_sin = sin_j * cos_acc + cos_j * sin_acc;
            cos_acc = cos_j * cos_acc - sin_j * sin_acc;
            sin_acc = next_sin;
        } else {
            sin_acc = sin_j;
            cos_acc = cos_j;
            have_angle = true;
        }
    }
    (sin_acc, cos_acc)
}

/// Main longitude/radius block (`t⁰` and `t` terms): four multipliers, a
/// `[hi, lo]` pair of 1/10000-arcsec units for longitude, then a `[hi, lo]`
/// pair for the radius (skipped entirely when its low word is zero).
fn add_lon_radius(table: &[i16], rows: usize, args: &[Harmonic; 4], out: &mut Polar) {
    let mut at = 0usize;
    for _ in 0..rows {
        let (sin_a, cos_a) = row_angle(table, &mut at, args);
        out.lon += (10_000.0 * table[at] as f64 + table[at + 1] as f64) * sin_a;
        let radius_lo = table[at + 3];
        at += 2;
        if radius_lo != 0 {
            out.dist += (10_000.0 * table[at] as f64 + table[at + 1] as f64) * cos_a;
        }
        at += 2;
    }
}

/// Secular `t²` block: plain coefficients for longitude and radius.
fn add_t2(table: &[i16], rows: usize, args: &[Harmonic; 4], out: &mut Polar) {
    let mut at = 0usize;
    for _ in 0..rows {
        let (sin_a, cos_a) = row_angle(table, &mut at, args);
        out.lon += table[at] as f64 * sin_a;
        out.dist += table[at + 1] as f64 * cos_a;
        at += 2;
    }
}

/// Latitude block with `[hi, lo]` pairs of 1/10000-arcsec units.
fn add_lat_quotient(table: &[i16], rows: usize, args: &[Harmonic; 4], out: &mut Polar) {
    let mut at = 0usize;
    for _ in 0..rows {
        let (sin_a, _) = row_angle(table, &mut at, args);
        out.lat += (10_000.0 * table[at] as f64 + table[at + 1] as f64) * sin_a;
        at += 2;
    }
}

/// Latitude block with a single plain coefficient per row.
fn add_lat(table: &[i16], rows: usize, args: &[Harmonic; 4], out: &mut Polar) {
    let mut at = 0usize;
    for _ in 0..rows {
        let (sin_a, _) = row_angle(table, &mut at, args);
        out.lat += table[at] as f64 * sin_a;
        at += 1;
    }
}

/// Radius-only variant of [`add_lon_radius`] for the apsis search.
fn add_lon_radius_dist(table: &[i16], rows: usize, args: &[Harmonic; 4], dist: &mut f64) {
    let mut at = 0usize;
    for _ in 0..rows {
        let (_, cos_a) = row_angle(table, &mut at, args);
        let radius_lo = table[at + 3];
        at += 2;
        if radius_lo != 0 {
            *dist += (10_000.0 * table[at] as f64 + table[at + 1] as f64) * cos_a;
        }
        at += 2;
    }
}

/// Radius-only variant of [`add_t2`] for the apsis search.
fn add_t2_dist(table: &[i16], rows: usize, args: &[Harmonic; 4], dist: &mut f64) {
    let mut at = 0usize;
    for _ in 0..rows {
        let (_, cos_a) = row_angle(table, &mut at, args);
        *dist += table[at + 1] as f64 * cos_a;
        at += 2;
    }
}

/// One perturbing term whose argument is a linear combination of the ten mean
/// elements in [`Elements::basis`], plus a constant offset in arcseconds.
#[derive(Clone, Copy)]
struct PlanetaryTerm {
    k: [i8; 10],
    offset: f64,
    lon_cos: f64,
    lon_sin: f64,
    lon1_cos: f64,
    lon1_sin: f64,
    /// Indices into [`SECULAR`] for the `t²` longitude contribution, or -1.
    secular_cos: i8,
    secular_sin: i8,
    radius_cos: f64,
    radius_sin: f64,
}

#[inline]
fn term_angle(k: &[i8; 10], offset: f64, basis: &[f64; 10]) -> f64 {
    let mut arcsec = offset;
    for i in 0..10 {
        arcsec += k[i] as f64 * basis[i];
    }
    ARCSEC * arcsec
}

fn apply_terms(
    terms: &[PlanetaryTerm],
    basis: &[f64; 10],
    out: &mut Polar,
    lon: &mut f64,
    lon1: &mut f64,
    lon2: &mut f64,
) {
    for term in terms {
        let angle = term_angle(&term.k, term.offset, basis);
        let (sin_a, cos_a) = angle.sin_cos();
        *lon += term.lon_cos * cos_a + term.lon_sin * sin_a;
        *lon1 += term.lon1_cos * cos_a + term.lon1_sin * sin_a;
        if term.secular_cos >= 0 {
            *lon2 += SECULAR[term.secular_cos as usize] * cos_a
                + SECULAR[term.secular_sin as usize] * sin_a;
        }
        out.dist += term.radius_cos * cos_a + term.radius_sin * sin_a;
    }
}

/// Solar and constant perturbations of the Moon's longitude (sin series).
#[derive(Clone, Copy)]
struct SolarTerm {
    k: [i8; 10],
    offset: f64,
    amplitude: f64,
}

const PLANETARY_TERMS: [PlanetaryTerm; 9] = [
    PlanetaryTerm {
        k: [18, -16, 0, 0, 0, 0, 0, -1, 0, 0], offset: 0.0,
        lon_cos: 6.367278, lon_sin: 12.747036,
        lon1_cos: 23_123.70, lon1_sin: -10_570.02,
        secular_cos: 12, secular_sin: 13,
        radius_cos: 5.01, radius_sin: 2.72,
    },
    PlanetaryTerm {
        k: [10, -3, 0, 0, 0, 0, 0, -1, 0, 0], offset: 0.0,
        lon_cos: -0.253102, lon_sin: 0.503359,
        lon1_cos: 1_258.46, lon1_sin: 707.29,
        secular_cos: 14, secular_sin: 15,
        radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [8, -13, 0, 0, 0, 0, 0, 0, 0, 0], offset: 0.0,
        lon_cos: -0.187231, lon_sin: -0.127481,
        lon1_cos: -319.87, lon1_sin: -18.34,
        secular_cos: 16, secular_sin: 17,
        radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 4, -8, 3, 0, 0, 0, 0, 0, 0], offset: 0.0,
        lon_cos: -0.866287, lon_sin: 0.248192,
        lon1_cos: 41.87, lon1_sin: 1_053.97,
        secular_cos: 18, secular_sin: 19,
        radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 4, -8, 3, 0, 0, 0, -1, 0, 0], offset: 0.0,
        lon_cos: -0.165009, lon_sin: 0.044176,
        lon1_cos: 4.67, lon1_sin: 201.55,
        secular_cos: -1, secular_sin: -1,
        radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [18, -16, 0, 0, 0, 0, 0, 0, 0, 0], offset: 0.0,
        lon_cos: 0.330401, lon_sin: 0.661362,
        lon1_cos: 1_202.67, lon1_sin: -555.59,
        secular_cos: 20, secular_sin: 21,
        radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [18, -16, 0, 0, 0, 0, 0, -2, 0, 0], offset: 0.0,
        lon_cos: 0.352185, lon_sin: 0.705041,
        lon1_cos: 1_283.59, lon1_sin: -586.43,
        secular_cos: -1, secular_sin: -1,
        radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 0, 0, 2, -5, 0, 0, 0, 0, 0], offset: 0.0,
        lon_cos: -0.034700, lon_sin: 0.160041,
        lon1_cos: 0.0, lon1_sin: 0.0,
        secular_cos: 22, secular_sin: 23,
        radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 0, 0, 0, 0, 0, 0, 0, -1, 1], offset: 0.0,
        lon_cos: 0.000116, lon_sin: 7.063040,
        lon1_cos: 0.0, lon1_sin: 298.8,
        secular_cos: -1, secular_sin: -1,
        radius_cos: 0.0, radius_sin: 0.0,
    },
];

const LONGITUDE_TERMS_B: [PlanetaryTerm; 12] = [
    PlanetaryTerm {
        k: [2, -3, 0, 0, 0, 0, 0, 0, 0, 0], offset: 0.0,
        lon_cos: -0.343550, lon_sin: -0.000276,
        lon1_cos: 105.90, lon1_sin: 336.53,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [18, -16, 0, 0, 0, -2, 0, 0, 0, 0], offset: 0.0,
        lon_cos: 0.074668, lon_sin: 0.149501,
        lon1_cos: 271.77, lon1_sin: -124.20,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [18, -16, 0, 0, 0, -2, 0, -1, 0, 0], offset: 0.0,
        lon_cos: 0.073444, lon_sin: 0.147094,
        lon1_cos: 265.24, lon1_sin: -121.16,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [18, -16, 0, 0, 0, 2, 0, -1, 0, 0], offset: 0.0,
        lon_cos: 0.072844, lon_sin: 0.145829,
        lon1_cos: 265.18, lon1_sin: -121.29,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [18, -16, 0, 0, 0, 2, 0, -2, 0, 0], offset: 0.0,
        lon_cos: 0.070201, lon_sin: 0.140542,
        lon1_cos: 255.36, lon1_sin: -116.79,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 1, 0, 0, 0, 1, 0, 0, -1, 0], offset: 0.0,
        lon_cos: 0.288209, lon_sin: -0.025901,
        lon1_cos: -63.51, lon1_sin: -240.14,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 2, 0, -3, 0, 2, 0, -1, 0, 0], offset: 0.0,
        lon_cos: 0.077865, lon_sin: 0.438460,
        lon1_cos: 210.57, lon1_sin: 124.84,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 1, -2, 0, 0, 0, 0, 0, 0, 0], offset: 0.0,
        lon_cos: -0.216579, lon_sin: 0.241702,
        lon1_cos: 197.67, lon1_sin: 125.23,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 4, -8, 3, 0, 0, 0, 1, 0, 0], offset: 0.0,
        lon_cos: -0.165009, lon_sin: 0.044176,
        lon1_cos: 4.67, lon1_sin: 201.55,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 4, -8, 3, 0, 2, 0, -1, 0, 0], offset: 0.0,
        lon_cos: -0.133533, lon_sin: 0.041116,
        lon1_cos: 6.95, lon1_sin: 187.07,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [0, 4, -8, 3, 0, -2, 0, 1, 0, 0], offset: 0.0,
        lon_cos: -0.133430, lon_sin: 0.041079,
        lon1_cos: 6.28, lon1_sin: 169.08,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
    PlanetaryTerm {
        k: [3, -4, 0, 0, 0, 0, 0, 0, 0, 0], offset: 0.0,
        lon_cos: -0.175074, lon_sin: 0.003035,
        lon1_cos: 49.17, lon1_sin: 150.57,
        secular_cos: -1, secular_sin: -1, radius_cos: 0.0, radius_sin: 0.0,
    },
];

const SOLAR_LONGITUDE_TERMS: [SolarTerm; 28] = [
    SolarTerm { k: [0, 2, 0, -2, 0, 2, 0, -1, 0, 0], offset: 648_431.172, amplitude: 1.14307 },
    SolarTerm { k: [1, -1, 0, 0, 0, 0, 0, 0, 0, 0], offset: 648_035.568, amplitude: 0.82155 },
    SolarTerm { k: [3, -3, 0, 0, 0, 2, 0, -1, 0, 0], offset: 647_933.184, amplitude: 0.64371 },
    SolarTerm { k: [0, 1, 0, -1, 0, 0, 0, 0, 0, 0], offset: 4_424.04, amplitude: 0.63880 },
    SolarTerm { k: [0, 0, 0, 0, 0, 0, 0, 1, -1, 1], offset: 4.68, amplitude: 0.49331 },
    SolarTerm { k: [0, 0, 0, 0, 0, 0, 0, -1, -1, 1], offset: 4.68, amplitude: 0.49140 },
    SolarTerm { k: [0, 0, 0, 0, 0, 0, 0, 0, 1, 1], offset: 2.52, amplitude: 0.36061 },
    SolarTerm { k: [2, -2, 0, 0, 0, 0, 0, 0, 0, 0], offset: 736.2, amplitude: 0.30154 },
    SolarTerm { k: [0, 2, 0, -3, 0, 2, 0, -2, 0, 0], offset: 36_138.2, amplitude: 0.28282 },
    SolarTerm { k: [0, 2, 0, -2, 0, 2, 0, -2, 0, 0], offset: 311.0, amplitude: 0.24516 },
    SolarTerm { k: [0, 1, 0, -1, 0, -2, 0, 1, 0, 0], offset: 6_275.88, amplitude: 0.21117 },
    SolarTerm { k: [0, 2, -2, 0, 0, 0, 0, 0, 0, 0], offset: -846.36, amplitude: 0.19444 },
    SolarTerm { k: [0, 2, 0, -2, 0, 0, 0, 0, 0, 0], offset: 1_569.96, amplitude: -0.18457 },
    SolarTerm { k: [0, 2, 0, -2, 0, 0, 0, -1, 0, 0], offset: -55.8, amplitude: 0.18256 },
    SolarTerm { k: [0, 1, 0, -1, 0, -2, 0, 0, 0, 0], offset: 6_490.08, amplitude: 0.16499 },
    SolarTerm { k: [0, 1, 0, -2, 0, 0, 0, 0, 0, 0], offset: -212_378.4, amplitude: 0.16427 },
    SolarTerm { k: [2, -2, 0, 0, 0, -2, 0, 1, 0, 0], offset: 1_122.48, amplitude: 0.16088 },
    SolarTerm { k: [1, -1, 0, 0, 0, 0, 0, -1, 0, 0], offset: 32.04, amplitude: -0.15350 },
    SolarTerm { k: [0, 1, 0, -1, 0, 0, 0, -1, 0, 0], offset: 4_488.88, amplitude: 0.14346 },
    SolarTerm { k: [2, -2, 0, 0, 0, 2, 0, -1, 0, 0], offset: -8.64, amplitude: 0.13594 },
    SolarTerm { k: [2, -2, 0, 0, 0, -2, 0, 0, 0, 0], offset: 1_319.76, amplitude: 0.13432 },
    SolarTerm { k: [1, -1, 0, 0, 0, -2, 0, 1, 0, 0], offset: -56.16, amplitude: -0.13122 },
    SolarTerm { k: [1, -1, 0, 0, 0, 0, 0, 1, 0, 0], offset: 54.36, amplitude: -0.12722 },
    SolarTerm { k: [3, -3, 0, 0, 0, 0, 0, -1, 0, 0], offset: 433.8, amplitude: 0.12539 },
    SolarTerm { k: [0, 1, 0, -1, 0, 0, 0, 1, 0, 0], offset: 4_002.12, amplitude: 0.10994 },
    SolarTerm { k: [20, -21, 0, 0, 0, -2, 0, 1, 0, 0], offset: -317_511.72, amplitude: 0.10652 },
    SolarTerm { k: [26, -29, 0, 0, 0, 0, 0, -1, 0, 0], offset: 270_002.52, amplitude: 0.10490 },
    SolarTerm { k: [3, -4, 0, 0, 0, 1, 0, -1, 0, 0], offset: -322_765.56, amplitude: 0.10386 },
];

const SOLAR_LATITUDE_TERMS: [SolarTerm; 8] = [
    SolarTerm { k: [0, 0, 0, 0, 0, 0, 0, 0, 0, 1], offset: 648_002.556, amplitude: 8.04508 },
    SolarTerm { k: [0, 1, 0, 0, 0, 1, 0, 0, 0, 0], offset: 996_048.252, amplitude: 1.51021 },
    SolarTerm { k: [18, -16, 0, 0, 0, 0, 0, -1, 1, 0], offset: 95_554.332, amplitude: 0.63037 },
    SolarTerm { k: [18, -16, 0, 0, 0, 0, 0, -1, -1, 0], offset: 95_553.792, amplitude: 0.63014 },
    SolarTerm { k: [0, 0, 0, 0, 0, 0, 0, -1, 0, 1], offset: 2.9, amplitude: 0.45587 },
    SolarTerm { k: [0, 0, 0, 0, 0, 0, 0, 1, 0, 1], offset: 2.5, amplitude: -0.41573 },
    SolarTerm { k: [0, 0, 0, 0, 0, 0, 0, 0, -2, 1], offset: 3.2, amplitude: 0.32623 },
    SolarTerm { k: [0, 0, 0, 0, 0, -2, 0, 0, 0, 1], offset: 2.5, amplitude: 0.29855 },
];

/// The four base-argument harmonic sets used by every periodic table.
#[inline]
fn harmonics(em: &Elements) -> [Harmonic; 4] {
    [
        Harmonic::new(ARCSEC * em.elongation, HARMONIC_ORDER[0]),
        Harmonic::new(ARCSEC * em.solar_anomaly, HARMONIC_ORDER[1]),
        Harmonic::new(ARCSEC * em.lunar_anomaly, HARMONIC_ORDER[2]),
        Harmonic::new(ARCSEC * em.node_arg, HARMONIC_ORDER[3]),
    ]
}

/// Geocentric distance in AU, evaluated without the longitude and latitude
/// series.  Used by the apsis search, which only needs the radial distance of
/// each trial sample.
fn lunar_radius(em: &Elements) -> f64 {
    let args = harmonics(em);
    let t = em.t;
    let mut dist = 0.0f64;
    add_t2_dist(&LON_T2_TERMS, 25, &args, &mut dist);

    // Radius contribution of the planetary terms: only the first term has one.
    let term = &PLANETARY_TERMS[0];
    let basis = em.basis();
    let (sin_a, cos_a) = term_angle(&term.k, term.offset, &basis).sin_cos();
    dist += term.radius_cos * cos_a + term.radius_sin * sin_a;

    // Higher-order radius perturbations, scaled by `t`.
    dist += -0.2655 * (ARCSEC * (2.0 * em.elongation - em.solar_anomaly)).cos() * t;
    dist += -0.1568 * (ARCSEC * (em.solar_anomaly - em.lunar_anomaly)).cos() * t;
    dist += 0.1309 * (ARCSEC * (em.solar_anomaly + em.lunar_anomaly)).cos() * t;
    dist += 0.5568
        * (ARCSEC * (2.0 * (em.elongation + em.solar_anomaly) - em.lunar_anomaly)).cos()
        * t;
    dist += -0.1910
        * (ARCSEC * (2.0 * em.elongation - em.solar_anomaly - em.lunar_anomaly)).cos()
        * t;
    dist *= t;

    add_lon_radius_dist(&LON_T_TERMS, 38, &args, &mut dist);
    dist *= 0.1 * t;
    add_lon_radius_dist(&LON_TERMS, 118, &args, &mut dist);

    (1.0e-4 * dist + 385_000.528_99) / KM_PER_AU
}

/// First stage: secular `t²` series, planetary terms of the longitude, the
/// `t`-scaled terms, the main `t¹` series and the latitude constants.
fn apply_planetary(
    em: &Elements,
    args: &[Harmonic; 4],
    basis: &[f64; 10],
    out: &mut Polar,
) -> [f64; 4] {
    add_t2(&LON_T2_TERMS, 25, args, out);
    add_lat(&LAT_T2_TERMS, 12, args, out);

    let mut lon = 0.0f64;
    let mut lon1 = 0.0f64;
    let mut lon2 = 0.0f64;
    apply_terms(&PLANETARY_TERMS, basis, out, &mut lon, &mut lon1, &mut lon2);

    // The `t²` longitude series already accumulated above is the additive
    // continuation of the secular `l²` terms.
    lon2 += out.lon;

    // Higher-order radius perturbations, scaled by `t`.
    let t = em.t;
    out.dist += -0.2655 * (ARCSEC * (2.0 * em.elongation - em.solar_anomaly)).cos() * t;
    out.dist += -0.1568 * (ARCSEC * (em.solar_anomaly - em.lunar_anomaly)).cos() * t;
    out.dist += 0.1309 * (ARCSEC * (em.solar_anomaly + em.lunar_anomaly)).cos() * t;
    out.dist += 0.5568
        * (ARCSEC * (2.0 * (em.elongation + em.solar_anomaly) - em.lunar_anomaly)).cos()
        * t;
    out.dist += -0.1910
        * (ARCSEC * (2.0 * em.elongation - em.solar_anomaly - em.lunar_anomaly)).cos()
        * t;

    out.lat *= t;
    out.dist *= t;

    // Main longitude/radius series (t¹).
    out.lon = 0.0;
    add_lat(&LAT_T_TERMS, 16, args, out);
    add_lon_radius(&LON_T_TERMS, 38, args, out);

    let f = 18.0 * em.venus - 16.0 * em.earth;
    out.lat += -1127.0 * (ARCSEC * (f - em.lunar_anomaly - em.node_arg - 2_355_767.6)).sin();
    out.lat += -1123.0 * (ARCSEC * (f - em.lunar_anomaly + em.node_arg - 235_353.6)).sin();
    out.lat += 1303.0 * (ARCSEC * (em.earth + em.elongation + 51_987.6)).sin();
    out.lat += 342.0 * (ARCSEC * em.lunar_longitude).sin();

    // Second group of planetary longitude terms.
    apply_terms(&LONGITUDE_TERMS_B, basis, out, &mut lon, &mut lon1, &mut lon2);
    lon1 += 158.4
        * (ARCSEC * (2.0 * (em.earth + em.elongation - em.lunar_anomaly)
            - 3.0 * em.jupiter
            + 213_534.0))
        .sin();
    lon1 += out.lon;

    out.lat *= 0.1 * t;
    out.dist *= 0.1 * t;

    let lon3 = SECULAR[24] * (ARCSEC * em.solar_anomaly).sin();
    [lon, lon1, lon2, lon3]
}

/// Second stage: short-period solar and planetary terms of longitude and
/// latitude (the sin series historically evaluated after the main series).
fn apply_solar(basis: &[f64; 10], lon: &mut f64) -> f64 {
    for term in SOLAR_LONGITUDE_TERMS {
        let angle = term_angle(&term.k, term.offset, basis);
        *lon += term.amplitude * angle.sin();
    }
    let mut lat = 0.0f64;
    for term in SOLAR_LATITUDE_TERMS {
        let angle = term_angle(&term.k, term.offset, basis);
        lat += term.amplitude * angle.sin();
    }
    lat
}

/// Final stage: principal `t⁰` longitude/latitude/radius series and the
/// assembly of the mean-ecliptic-of-date polar coordinates.
fn assemble(
    em: &Elements,
    args: &[Harmonic; 4],
    out: &mut Polar,
    lon: f64,
    lat: f64,
    lt: &[f64; 4],
) -> [f64; 3] {
    // The longitude accumulator still holds the `T`-proportional series, which
    // has already been folded into `lt[1]`; only the main series is wanted here.
    out.lon = 0.0;
    add_lon_radius(&LON_TERMS, 118, args, out);
    add_lat_quotient(&LAT_TERMS, 77, args, out);

    let t = em.t;
    let lon_poly = (((lt[3]) * t + lt[2]) * t + lt[1]) * t * 1.0e-5;
    let lon_total = em.lunar_longitude + lon + lon_poly + 1.0e-4 * out.lon;
    let lat_total = 1.0e-4 * out.lat + lat;
    let distance_km = 1.0e-4 * out.dist + 385_000.528_99;
    [
        ARCSEC * wrap_arcsec(lon_total),
        ARCSEC * lat_total,
        distance_km / KM_PER_AU,
    ]
}

fn lunar_position(em: &Elements) -> [f64; 3] {
    let args = harmonics(em);
    let basis = em.basis();
    let mut out = Polar::default();
    let lt = apply_planetary(em, &args, &basis, &mut out);
    let mut lon = lt[0];
    let lat = apply_solar(&basis, &mut lon);
    assemble(em, &args, &mut out, lon, lat, &lt)
}

/// Geocentric geometric Moon in the **mean ecliptic and equinox of date**:
/// `[longitude_rad, latitude_rad, distance_au]`, the DE404-fit analytical
/// theory used for `SEFLG_MOSEPH`.
pub fn moon_geocentric(jd_tt: f64) -> [f64; 3] {
    lunar_position(&Elements::new((jd_tt - J2000) / 36_525.0))
}

/// Interpolated true apogee (`is_apog`) or perigee of the lunar orbit.  The
/// extremum of the geocentric distance is located by iterated parabolic
/// interpolation on three samples per step, starting from the mean apsis and
/// stepping 5° of lunar anomaly, then shrinking by 10× each refinement.
/// Returns mean-ecliptic-of-date polar `[lon_rad, lat_rad, dist_au]`.
pub fn intp_apsides(jd_tt: f64, is_apog: bool) -> [f64; 3] {
    let em = Elements::new((jd_tt - J2000) / 36_525.0);

    // Rate of each element relative to the anomalistic month.
    let f_nf = 27.212_220_817 / ANOMALISTIC_MONTH;
    let f_d = 29.530_588_835 / ANOMALISTIC_MONTH;
    let f_lp = 27.321_582 / ANOMALISTIC_MONTH;
    let f_m = 365.259_635_9 / ANOMALISTIC_MONTH;
    let f_ve = 224.700_800_1 / ANOMALISTIC_MONTH;
    let f_ea = 365.256_362_9 / ANOMALISTIC_MONTH;
    let f_ma = 686.979_851_9 / ANOMALISTIC_MONTH;
    let f_ju = 4_332.589_348 / ANOMALISTIC_MONTH;
    let f_sa = 10_759.227_22 / ANOMALISTIC_MONTH;

    let s_nf = wrap_arcsec(em.node_arg);
    let s_d = wrap_arcsec(em.elongation);
    let s_lp = wrap_arcsec(em.lunar_longitude);
    let s_mp = wrap_arcsec(em.lunar_anomaly);

    let iterations = if is_apog { 4 } else { 5 };
    let mut anomaly = if is_apog { 648_000.0 } else { 0.0 };
    let mut step = 18_000.0f64;
    let mut center = em;

    for _ in 0..=iterations {
        let shift = s_mp - anomaly;
        let base_nf = s_nf - shift;
        let base_lp = s_lp - shift;
        let base_d = s_d - shift;
        let base_mp = s_mp - shift;

        let mut radii = [0.0f64; 3];
        for ii in 0..3 {
            let off = (ii as f64 - 1.0) * step;
            let mut sample = em;
            sample.lunar_anomaly = base_mp + off;
            sample.node_arg = base_nf + off / f_nf;
            sample.elongation = base_d + off / f_d;
            sample.lunar_longitude = base_lp + off / f_lp;
            sample.solar_anomaly = em.solar_anomaly + off / f_m;
            sample.venus = em.venus + off / f_ve;
            sample.earth = em.earth + off / f_ea;
            sample.mars = em.mars + off / f_ma;
            sample.jupiter = em.jupiter + off / f_ju;
            sample.saturn = em.saturn + off / f_sa;

            if ii == 1 {
                center = sample;
            }
            // The parabola only needs the radius, so skip the longitude
            // and latitude series for the trial samples.
            radii[ii] = lunar_radius(&sample);
        }

        // Vertex of the parabola through the three equidistant samples.
        let vertex = (1.5 * radii[0] - 2.0 * radii[1] + 0.5 * radii[2])
            / (radii[0] + radii[2] - 2.0 * radii[1]);
        anomaly = base_mp + vertex * step - step;
        step /= 10.0;
    }

    // Full position at the final centre sample.
    lunar_position(&center)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The apsis search uses the radius-only evaluator; it must reproduce the
    /// distance of the full evaluation bit for bit.
    #[test]
    fn radius_only_matches_full_distance() {
        for k in 0..500 {
            let jd = 1_350_000.5 + k as f64 * 4_411.3;
            let em = Elements::new((jd - J2000) / 36_525.0);
            assert_eq!(lunar_radius(&em), lunar_position(&em)[2], "jd = {jd}");
        }
    }
}
