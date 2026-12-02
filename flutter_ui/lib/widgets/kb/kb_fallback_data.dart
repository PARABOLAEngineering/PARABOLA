part of '../knowledgebase_sheet.dart';

const List<Map<String, dynamic>> _kFallbackArticles = [
  {
    'slug': 'kb://bodies/sun',
    'category': 'bodies',
    'title': 'Sun (Sol • G2V Main-Sequence Star)',
    'subtitle': '99.86% of Solar System mass • Solar System barycentric anchor',
    'symbol': '☉',
    'astronomy':
        'A G2V yellow dwarf star fusing hydrogen inside a ~15M K core. Earth’s 23.439° axial obliquity makes apparent solar longitude sweep symmetrically between declinations −23.44° and +23.44°, driving terrestrial seasons (L_s).',
    'astrology': '',
    'preparationNotes':
        'Earth reaches perihelion (~0.983 AU) in early January and aphelion (~1.017 AU) in early July.',
    'keywords': ['Sun', 'Sol', 'SDO', '1 AU', 'Earth Seasons'],
    'relatedSlugs': [
      'kb://bodies/earth',
      'kb://astronomy/equinoxes-solstices-precession',
      'kb://astronomy/syzygy',
    ],
    'imageAsset': 'assets/knowledge/nasa/sun.jpg',
    'nasaId': 'PIA17669',
    'nasaCredit': 'NASA / Solar Dynamics Observatory (SDO) / AIA',
    'nasaUrl': 'https://science.nasa.gov/sun/',
    'scienceFacts': [
      {'label': 'Mean Radius', 'value': '696,340 km (109 × Earth)'},
      {'label': 'Mass Share', 'value': '99.86% of Solar System'},
      {'label': '1 AU Light Time', 'value': '8 min 19.0 s'},
      {'label': 'Photosphere', 'value': '5,772 K'},
    ],
    'sources': ['NASA Sun Science — https://science.nasa.gov/sun/'],
    'deepLinkUri': 'parabola://v1/knowledge/bodies/sun',
  },
  {
    'slug': 'kb://bodies/moon',
    'category': 'bodies',
    'title': 'Moon (Luna • Earth’s Natural Satellite)',
    'subtitle': '29.53-day synodic cycle • Perigee/Apogee & tidal driver',
    'symbol': '☽',
    'astronomy':
        'Orbiting Earth at a mean 384,400 km tilted 5.145° to the ecliptic (e = 0.0549), the Moon cycles between perigee (~356,500–363,300 km) and apogee (~405,500–406,700 km) while regressing its orbital nodes every 18.613 years.',
    'astrology': '',
    'preparationNotes':
        'PARABOLA computes live lunar perigee/apogee distance %, parallax, and illumination via Laminar One.',
    'keywords': ['Moon', 'Luna', 'LRO', 'Perigee', 'Apogee', 'Tides'],
    'relatedSlugs': [
      'kb://astronomy/perigee-apogee-apsides',
      'kb://astronomy/syzygy',
      'kb://astronomy/ecliptic-declination-out-of-bounds',
    ],
    'imageAsset': 'assets/knowledge/nasa/moon.jpg',
    'nasaId': 'GSFC_20171208_Archive_e000868',
    'nasaCredit': 'NASA / Goddard Space Flight Center / LRO',
    'nasaUrl': 'https://science.nasa.gov/moon/',
    'scienceFacts': [
      {'label': 'Mean Distance', 'value': '384,400 km (0.00257 AU)'},
      {'label': 'Synodic Month', 'value': '29.53059 days'},
      {'label': 'Orbital Tilt', 'value': '5.145° to Ecliptic'},
      {'label': 'Apparent Diameter', 'value': '29.4′ – 33.5′'},
    ],
    'sources': ['NASA Moon Science — https://science.nasa.gov/moon/'],
    'deepLinkUri': 'parabola://v1/knowledge/bodies/moon',
  },
  {
    'slug': 'kb://bodies/jupiter',
    'category': 'bodies',
    'title': 'Jupiter (♃ • Solar System Mass Anchor Giant)',
    'subtitle': '11.86-year orbit • 2.5× mass of all other planets combined',
    'symbol': '♃',
    'astronomy':
        'At 5.204 AU with volumetric radius 69,911 km, Jupiter rotates in 9h 55m with only 3.13° axial obliquity (minimal seasonal variation) and is orbited by the four bright Galilean moons discovered telescopically by Galileo in 1610.',
    'astrology': '',
    'preparationNotes':
        'Retrogrades ~121 days annually near solar opposition every ~398.9 days.',
    'keywords': ['Jupiter', 'Juno', 'Galilean Moons', '11.86 Years'],
    'relatedSlugs': [
      'kb://transits/jupiter-return',
      'kb://cycles/great-conjunction',
    ],
    'imageAsset': 'assets/knowledge/nasa/jupiter.jpg',
    'nasaId': 'PIA22946',
    'nasaCredit': 'NASA / JPL-Caltech / SwRI / MSSS / Kevin M. Gill',
    'nasaUrl': 'https://science.nasa.gov/jupiter/',
    'scienceFacts': [
      {'label': 'Mean Radius', 'value': '69,911 km (11.0 × Earth)'},
      {'label': 'Semi-Major Axis', 'value': '5.204 AU (11.862 yrs)'},
      {'label': 'Axial Tilt', 'value': '3.13° (Minimal Seasons)'},
      {'label': 'Rotation Period', 'value': '9 h 55 m 30 s'},
    ],
    'sources': ['NASA Jupiter Science — https://science.nasa.gov/jupiter/'],
    'deepLinkUri': 'parabola://v1/knowledge/bodies/jupiter',
  },
  {
    'slug': 'kb://bodies/saturn',
    'category': 'bodies',
    'title': 'Saturn (♄ • Ringed Chronokrator Giant)',
    'subtitle': '29.46-year orbit • 26.73° seasonal ring-plane tilt cycle',
    'symbol': '♄',
    'astronomy':
        'Orbiting at 9.58 AU every 29.457 years with a bulk density lower than water (0.687 g/cm³), Saturn’s 26.73° axial tilt drives 7.4-year seasons that tip its 282,000-km water-ice rings edge-on twice per orbit (2009, 2025).',
    'astrology': '',
    'preparationNotes':
        'Ring-plane tilt modulation of Saturn’s visual brightness is modeled natively in Laminar One.',
    'keywords': ['Saturn', 'Cassini', 'Rings', 'Ring Equinox', '29.46 Years'],
    'relatedSlugs': [
      'kb://transits/saturn-return',
      'kb://astronomy/planetary-phases-and-seasons',
    ],
    'imageAsset': 'assets/knowledge/nasa/saturn.jpg',
    'nasaId': 'PIA11141',
    'nasaCredit': 'NASA / JPL-Caltech / Space Science Institute',
    'nasaUrl': 'https://science.nasa.gov/saturn/',
    'scienceFacts': [
      {'label': 'Semi-Major Axis', 'value': '9.583 AU (29.457 yrs)'},
      {'label': 'Axial Tilt', 'value': '26.73° (~7.4 yr/season)'},
      {'label': 'Ring Span', 'value': '~282,000 km (<30 m thick)'},
    ],
    'sources': ['NASA Saturn Science — https://science.nasa.gov/saturn/'],
    'deepLinkUri': 'parabola://v1/knowledge/bodies/saturn',
  },
  {
    'slug': 'kb://astronomy/galactic-center',
    'category': 'astronomy',
    'title': 'Galactic Center (Sagittarius A* • IAU Sgr Region)',
    'subtitle': '~26,670 ly distance • ~27°10′ Sagittarius (2026 Tropical)',
    'symbol': '✦G',
    'astronomy':
        'At 8.178 kpc (~26,670 light-years) in constellation Sagittarius sits Sagittarius A*, the Milky Way’s ~4.3-million-solar-mass central black hole. Its J2000 IAU origin projects to ~27°10′ Sagittarius in 2026 Tropical coordinates (~5.6° south of the ecliptic), tilted 60.2° to our galactic disk.',
    'astrology': '',
    'preparationNotes':
        'Supported directly as a sidereal zero-point anchor in PARABOLA Laminar One (SE_SIDM_GALCENT_0SAG / GALEQU).',
    'keywords': ['Galactic Center', 'Sagittarius A*', 'Milky Way', 'Chandra'],
    'relatedSlugs': ['kb://astronomy/equinoxes-solstices-precession'],
    'imageAsset': 'assets/knowledge/nasa/galactic_center.jpg',
    'nasaId': 'PIA12348',
    'nasaCredit': 'NASA / JPL-Caltech / ESA / CXC / STScI',
    'nasaUrl':
        'https://science.nasa.gov/universe/exoplanets/our-milky-way-galaxy-how-do-we-know-what-it-looks-like/',
    'scienceFacts': [
      {'label': 'Distance', 'value': '8.178 kpc (~26,670 ly)'},
      {'label': 'SMBH Mass', 'value': '~4.30 × 10⁶ M☉'},
      {'label': '2026 Tropical Lon', 'value': '~27°10′ Sagittarius'},
      {'label': 'Galactic Orbit', 'value': '~225–250 Myr'},
    ],
    'sources': [
      'NASA / JPL PIA12348 Great Observatories Galactic Core Composite',
    ],
    'deepLinkUri': 'parabola://v1/knowledge/astronomy/galactic-center',
  },
  {
    'slug': 'kb://astronomy/syzygy',
    'category': 'astronomy',
    'title': 'Syzygy (Collinear Gravitational Alignment)',
    'subtitle': 'New Moon, Full Moon, eclipses & Spring Tide reinforcement',
    'symbol': '☌☍',
    'astronomy':
        'Three-body straight-line gravitational alignment (primarily Sun–Earth–Moon at 0° New Moon and 180° Full Moon). Produces constructive Spring Tides and—when aligned with the lunar nodes—solar or lunar eclipses along the 18-year Saros cycle.',
    'astrology': '',
    'preparationNotes':
        'Compare ordinary monthly syzygies against nodal eclipses in Pattern Search.',
    'keywords': ['Syzygy', 'New Moon', 'Full Moon', 'Eclipse', 'Spring Tide'],
    'relatedSlugs': [
      'kb://astronomy/perigee-apogee-apsides',
      'kb://lunations/full-moon',
    ],
    'imageAsset': 'assets/knowledge/nasa/solar_eclipse.jpg',
    'nasaId': 'AFRC2017-0233-009',
    'nasaCredit': 'NASA / Carla Thomas (Armstrong Flight Research Center)',
    'nasaUrl': 'https://science.nasa.gov/eclipses/',
    'scienceFacts': [
      {'label': 'Elongations', 'value': '0° (Conj.) & 180° (Opp.)'},
      {'label': 'Tidal Mode', 'value': 'Constructive Spring Tides'},
      {'label': 'Saros Cycle', 'value': '18 yrs 11.3 d'},
    ],
    'sources': ['NASA Eclipse Portal — https://science.nasa.gov/eclipses/'],
    'deepLinkUri': 'parabola://v1/knowledge/astronomy/syzygy',
  },
  {
    'slug': 'kb://astronomy/perigee-apogee-apsides',
    'category': 'astronomy',
    'title': 'Perigee, Apogee & Orbital Apsides',
    'subtitle': 'Kepler’s Second Law • Speed extremes & Supermoon angular scale',
    'symbol': '◉',
    'astronomy':
        'Every elliptical orbit has a closest point (Perigee/Perihelion, fastest angular speed) and farthest point (Apogee/Aphelion, slowest speed). At lunar perigee, the Moon spans ~14% wider diameter and +30% brightness than at apogee.',
    'astrology': '',
    'preparationNotes':
        'Live perigee/apogee & perihelion/aphelion telemetry is computed via Laminar One.',
    'keywords': ['Perigee', 'Apogee', 'Perihelion', 'Apsides', 'Supermoon'],
    'relatedSlugs': ['kb://bodies/moon', 'kb://astronomy/syzygy'],
    'imageAsset': 'assets/knowledge/nasa/lunar_eclipse.jpg',
    'nasaId': 'MAF_20250314_BloodMoonEclipse01',
    'nasaCredit': 'NASA / Michoud Assembly Facility',
    'nasaUrl': 'https://science.nasa.gov/moon/supermoons/',
    'scienceFacts': [
      {'label': 'Anomalistic Month', 'value': '27.55455 days'},
      {'label': 'Apseline Precession', 'value': '8.85 yrs prograde'},
      {'label': 'Angular Swings', 'value': '+14% diam / +30% light'},
    ],
    'sources': ['NASA Supermoons — https://science.nasa.gov/moon/supermoons/'],
    'deepLinkUri': 'parabola://v1/knowledge/astronomy/perigee-apogee-apsides',
  },
  {
    'slug': 'kb://astronomy/planetary-phases-and-seasons',
    'category': 'astronomy',
    'title': 'Planetary Phases, Disk Size & Seasonal Cycles (L_s)',
    'subtitle': 'Optical phases (swe_pheno_ut) & IAU spin-pole seasons',
    'symbol': '◐',
    'astronomy':
        'Venus and Mercury swing from full to razor crescent; outer planets show smaller gibbous phase angles while rotating through hemisphere seasons driven by axial obliquity (Mars 25.2°, Saturn 26.7°, Uranus 97.8°).',
    'astrology': '',
    'preparationNotes':
        'Visible in PARABOLA Chart View -> Planet Inspector.',
    'keywords': ['Planetary Phase', 'Mars Seasons', 'Saturn Rings', 'Ls'],
    'relatedSlugs': ['kb://bodies/mars', 'kb://bodies/saturn'],
    'imageAsset': 'assets/knowledge/nasa/saturn.jpg',
    'nasaId': 'PIA11141',
    'nasaCredit': 'NASA / JPL-Caltech / Space Science Institute',
    'nasaUrl': 'https://science.nasa.gov/saturn/',
    'scienceFacts': [
      {'label': 'Venus Lit Range', 'value': '0% – 100%'},
      {'label': 'Mars Lit Min', 'value': '~87% (~47° phase angle)'},
      {'label': 'Uranus Season', 'value': '~21 Earth yrs per season'},
    ],
    'sources': ['IAU WGCCRE / Laminar One'],
    'deepLinkUri':
        'parabola://v1/knowledge/astronomy/planetary-phases-and-seasons',
  },
  {
    'slug': 'kb://transits/saturn-return',
    'category': 'transits',
    'title': 'Saturn Return (♄ ☌ Natal ♄)',
    'subtitle': '~29.46-year orbital period return',
    'symbol': '♄',
    'astronomy':
        'Saturn completes one heliocentric orbit in ~29.457 years. Retrograde stations often create three exact passes spanning 8–11 months.',
    'astrology':
        'Marks ~29.5, ~59, and ~88.5 year returns to birth ecliptic longitude.',
    'preparationNotes':
        'Alerts fire cleanly at the 5° applying pre-exact corridor.',
    'keywords': ['Saturn Return', 'Age 29', 'Age 59'],
    'relatedSlugs': ['kb://bodies/saturn', 'kb://cycles/saturn-pluto'],
    'presetQueryKey': 'saturn_return_approaching',
    'imageAsset': 'assets/knowledge/nasa/saturn.jpg',
    'nasaId': 'PIA11141',
    'nasaCredit': 'NASA / JPL-Caltech / Space Science Institute',
    'nasaUrl': 'https://science.nasa.gov/saturn/',
    'deepLinkUri': 'parabola://v1/knowledge/transits/saturn-return',
  },
  {
    'slug': 'kb://lunations/full-moon',
    'category': 'lunations',
    'title': 'Full Moon Phase (157.5° – 202.5°)',
    'subtitle': '180° opposition syzygy • 96%–100% illumination',
    'symbol': '🌕',
    'astronomy':
        'Moon stands 157.5° to 202.5° ahead of the Sun, rising near sunset and driving Spring Tides.',
    'astrology': 'Fifth observational lunar phase octant.',
    'preparationNotes':
        'Compare perigee vs. apogee lunar sizes in Pattern Search.',
    'keywords': ['Full Moon', 'Lunation', 'Syzygy', 'Opposition'],
    'relatedSlugs': ['kb://astronomy/syzygy', 'kb://bodies/moon'],
    'presetQueryKey': 'full_moon_t_square',
    'imageAsset': 'assets/knowledge/nasa/moon.jpg',
    'nasaId': 'GSFC_20171208_Archive_e000868',
    'nasaCredit': 'NASA / GSFC / LRO',
    'nasaUrl': 'https://science.nasa.gov/moon/moon-phases/',
    'deepLinkUri': 'parabola://v1/knowledge/lunations/full-moon',
  },
  {
    'slug': 'kb://traditions/annual-profections',
    'category': 'traditions',
    'title': 'Annual Profections (12-Year Time-Lord Wheel)',
    'subtitle':
        'Year-by-year whole-sign house activation (Age mod 12 + 1) & Lord of the Year',
    'symbol': '🕛',
    'astronomy':
        'Synchronizes the tropical year (~365.2422 days) onto a discrete 12-step harmonic wheel advancing one 30° house per completed birthday.',
    'astrology':
        'Foundational Hellenistic & Persian time-lord method (Dorotheus, Valens, Paulus, Abu Ma\'shar). Ages 0, 12, 24, 36... activate the 1st House; the domicile ruler of the profected sign becomes Lord of the Year.',
    'preparationNotes':
        'Inspect the natal condition of the Lord of the Year, planets seated in the profected whole-sign house, and Solar Return placements.',
    'keywords': ['Profections', 'Lord of the Year', 'Time Lord', 'Whole Sign', 'Muntha'],
    'relatedSlugs': [
      'kb://years/age-0',
      'kb://years/age-12',
      'kb://years/age-29',
      'kb://traditions/firdaria-time-lords',
    ],
    'traditions': ['hellenistic', 'medieval', 'vedic', 'astronomy'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/annual-profections',
  },
  {
    'slug': 'kb://traditions/firdaria-time-lords',
    'category': 'traditions',
    'title': 'Firdaria (75-Year Sect Planetary Chronokrator Cycle)',
    'subtitle':
        'Medieval Persian diurnal/nocturnal planetary chapters & 7-fold Chaldean sub-periods',
    'symbol': '⏳',
    'astronomy':
        'Subdivides a 75-year lifespan across the 7 naked-eye geocentric Chaldean spheres ordered by orbital/synodic period plus North & South Lunar Nodes.',
    'astrology':
        'Diurnal (day) charts follow Sun(10) -> Venus(8) -> Mercury(13) -> Moon(9) -> Saturn(11) -> Jupiter(12) -> Mars(7) -> North Node(3) -> South Node(2). Nocturnal (night) charts open with Moon(9) -> Saturn(11) -> Jupiter(12) -> Mars(7) -> Sun(10) -> Venus(8) -> Mercury(13) -> North Node(3) -> South Node(2).',
    'preparationNotes':
        'Check solar horizon altitude at birth to determine Day vs. Night sect; repeats at Age 75.',
    'keywords': ['Firdaria', 'Alfridaria', 'Time Lords', 'Sect', 'Chaldean Order'],
    'relatedSlugs': [
      'kb://traditions/annual-profections',
      'kb://years/age-29',
      'kb://years/age-75',
    ],
    'traditions': ['medieval', 'hellenistic', 'astronomy'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/firdaria-time-lords',
  },
  {
    'slug': 'kb://traditions/decans-faces',
    'category': 'traditions',
    'title': 'Decans (Faces / 10° Sign Subdivisions)',
    'subtitle':
        'How each 30° sign divides into three 10° decans — Chaldean & Triplicity rulers',
    'symbol': '◰',
    'astronomy':
        'Historically rooted in the 36 Egyptian decanal star groups whose heliacal risings marked 10-day calendar watches across the 360° ecliptic circle, giving thirty-six uniform 10° sectors (0°–10°, 10°–20°, 20°–30° inside each sign).',
    'astrology':
        'In classical Hellenistic and Medieval astrology, Decans (also called Faces or prosōpa) divide each sign into three 10° portions ruled by the seven classical planets in descending Chaldean orbital order starting with Mars in 0°–10° Aries (Ari: ♂ ☉ ♀ • Tau: ☿ ☽ ♄ • Gem: ♃ ♂ ☉ • Can: ♀ ☿ ☽ • Leo: ♄ ♃ ♂ • Vir: ☉ ♀ ☿ • Lib: ☽ ♄ ♃ • Sco: ♂ ☉ ♀ • Sag: ☿ ☽ ♄ • Cap: ♃ ♂ ☉ • Aqu: ♀ ☿ ☽ • Pis: ♄ ♃ ♂). In Modern and Vedic (Drekkana / D-3) usage, each sign\'s 1st, 2nd, and 3rd decans follow Triplicity element order: 1st = same sign, 2nd = 5th sign, 3rd = 9th sign.',
    'preparationNotes':
        'Enable the Decan (10°) ring lines and Chaldean Face glyphs directly on any chart wheel via Chart Defaults -> Wheel Geometry -> Zodiac Ring Style -> Decans (10°).',
    'keywords': [
      'Decans',
      'Decanates',
      'Faces',
      'Chaldean',
      'Drekkana',
      'D3',
      'Essential Dignity',
      '10 degrees',
    ],
    'relatedSlugs': [
      'kb://traditions/essential-dignities-receptions',
      'kb://traditions/sect-hairesis',
      'kb://traditions/nakshatras-lunar-mansions',
    ],
    'traditions': ['hellenistic', 'medieval', 'vedic', 'modern', 'astronomy'],
    'factoids': [
      {
        'tradition': 'hellenistic',
        'term': 'Prosopon (Face)',
        'text': 'Smallest essential dignity (+1); a planet in its own face holds subtle self-awareness, like an ambassador presenting itself well.',
        'tags': ['dignity', 'chaldean', 'face'],
      },
      {
        'tradition': 'vedic',
        'term': 'Drekkana (D-3)',
        'text': '10° divisional chart ruling siblings, courage, and initiative via triplicity (1st/5th/9th signs of the same element).',
        'tags': ['varga', 'triplicity', 'drekkana'],
      },
      {
        'tradition': 'modern',
        'term': 'Elemental Decanates',
        'text': 'Modern psychological synthesis blends the base sign with its element triplicity partners (e.g. Aries -> Aries/Leo/Sagittarius sub-flavors).',
        'tags': ['modern', 'triplicity', 'decanates'],
      },
      {
        'tradition': 'astronomy',
        'term': 'Egyptian 36 Decans',
        'text': 'Derived from 36 decanal constellations along the southern sky whose heliacal risings marked 10-day civil calendar weeks.',
        'tags': ['egyptian', 'calendar', 'stars'],
      },
    ],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/decans-faces',
  },
  {
    'slug': 'kb://traditions/vimshottari-dasha',
    'category': 'traditions',
    'title': 'Vimshottari & Yogini Dashas (Vedic Time-Lord Systems)',
    'subtitle':
        'BPHS Ch. 46 120-year Nakshatra planetary cycle & 36-year Yogini cycle',
    'symbol': '☽⏳',
    'astronomy':
        'Anchored strictly to sidereal Moon longitude (or Lagna in specialized schemes) across the 27 lunar Nakshatras of exact arc 13°20′ (800 arcminutes = 40/3 degrees). Using Lahiri Chitrapaksha Ayanamsa (SE_SIDM_LAHIRI) gives continuous precession-corrected Moon progression, with birth balance proportional to the remaining fraction of the occupied Nakshatra.',
    'astrology':
        'In Brihat Parashara Hora Shastra (BPHS Ch. 46), Vimshottari spans 120 years distributed asymmetrically in fixed sequence: Ketu (7y), Venus (20y), Sun (6y), Moon (10y), Mars (7y), Rahu (18y), Jupiter (16y), Saturn (19y), and Mercury (17y). Sub-periods (Antardasha, Pratyantardasha, Sookshmadasha, Pranadasha) subdivide each parent period\'s unclipped virtual window proportionally (parent_weight × child_weight / 120) starting with the parent lord itself. PARABOLA also supports the 36-year Yogini Dasha cycle ((Nakshatra_0based + 3) mod 8: Mangala 1y -> Pingala 2y -> Dhanya 3y -> Bhramari 4y -> Bhadrika 5y -> Ulka 6y -> Siddha 7y -> Sankata 8y) and all four classical year bases (365.2422d solar, 365.25d Julian, 365.2564d sidereal, 360d Savana).',
    'preparationNotes':
        'Sidereal charts automatically bake Vimshottari Dasha Birth Balance and active Mahadasha/Antardasha stacks into Chart View -> Dashas and exports. Tropical charts can open Dashas anytime using Lahiri auto-conversion.',
    'keywords': [
      'Vimshottari',
      'Yogini',
      'Dasha',
      'Mahadasha',
      'Antardasha',
      'Pratyantardasha',
      'BPHS',
      'Nakshatra',
      'Jyotish',
      'Savana',
    ],
    'relatedSlugs': [
      'kb://traditions/vedic-square-charts',
      'kb://traditions/nakshatras-lunar-mansions',
      'kb://traditions/decans-faces',
    ],
    'traditions': ['vedic', 'astronomy'],
    'factoids': [
      {
        'tradition': 'vedic',
        'term': 'Bhukti Proportionality (Unclipped Window)',
        'text':
            'Birth balance clips only elapsed sub-periods prior to birth; Antardasha durations always subdivide the full unclipped Mahadasha span.',
        'tags': ['vimshottari', 'bphs', 'antardasha'],
      },
      {
        'tradition': 'vedic',
        'term': 'Yogini Dasha (36-Year Cycle)',
        'text':
            'Eight-fold Tantric timing cycle seeded from (Nakshatra index + 3) mod 8, cycling Mangala (Moon, 1y) through Sankata (Rahu, 8y).',
        'tags': ['yogini', 'timing', 'vedic'],
      },
      {
        'tradition': 'astronomy',
        'term': 'Exact Rational Nakshatra Partition',
        'text':
            'Nakshatra boundaries use lon * 3 / 40 (exact 13°20′ = 800′) and four year-length conventions (365.2422d Solar down to 360d Savana).',
        'tags': ['precision', 'ephemeris', 'ayanamsa'],
      },
    ],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/vimshottari-dasha',
  },
  {
    'slug': 'kb://traditions/vedic-square-charts',
    'category': 'traditions',
    'title': 'Vedic Square Charts (North Indian Diamond & South Indian 4×4)',
    'subtitle':
        'Regional Jyotish Rashi (D-1) Kundali geometries — fixed Bhavas vs fixed signs',
    'symbol': '❖',
    'astronomy':
        'Maps sidereal planetary positions (whole-sign / Rashi bins [0°..30°) per sign) into square Kundali diagrams anchored on either the sidereal Ascendant (Lagna) or, when birth time is unknown, Chandra Lagna (the Moon\'s Rashi).',
    'astrology':
        'North Indian (Diamond / Chart Style) fixes all twelve Houses (Bhavas) spatially: House 1 (Tanu / Ascendant) always occupies the top-center diamond, progressing counter-clockwise around the perimeter, with Rashi numbers (1 Aries .. 12 Pisces) shifting dynamically by Lagna. South Indian (4×4 Rectilinear) fixes all twelve Rashis clockwise around the outer border starting with Pisces at top-left (col 0, row 0) and Aries next to its right (1, 0), marking the Ascendant Rashi with a double diagonal hatch while leaving the central 2×2 well for chart title, ayanamsa, Nakshatra, and active Dasha.',
    'preparationNotes':
        'Switch any open chart instantly between Western Circular Wheel, North Indian Square, and South Indian 4×4 using the layout selector above the canvas or via Chart Defaults.',
    'keywords': [
      'Kundali',
      'North Indian Chart',
      'South Indian Chart',
      'Rashi',
      'Bhava',
      'Lagna',
      'Chandra Lagna',
      'Jyotish',
      'Square Chart',
    ],
    'relatedSlugs': [
      'kb://traditions/vimshottari-dasha',
      'kb://traditions/nakshatras-lunar-mansions',
      'kb://traditions/decans-faces',
    ],
    'traditions': ['vedic', 'astronomy'],
    'factoids': [
      {
        'tradition': 'vedic',
        'term': 'North Indian Kendra Diamonds',
        'text':
            'Angular Kendras (Houses 1, 4, 7, 10) form the four central diamonds; Rashi numbers inside them identify the governing sign.',
        'tags': ['kundali', 'north_indian', 'kendra'],
      },
      {
        'tradition': 'vedic',
        'term': 'South Indian Fixed Perimeter',
        'text':
            'Dual signs inhabit the four corners (Pisces, Gemini, Virgo, Sagittarius), with the Lagna marked by double diagonal hatch strokes.',
        'tags': ['kundali', 'south_indian', 'rashi'],
      },
      {
        'tradition': 'astronomy',
        'term': 'Chandra Lagna Houseless Fallback',
        'text':
            'When time or birthplace is unknown, houseless square charts anchor House 1 on the sidereal Moon\'s Rashi instead of a speculative Ascendant.',
        'tags': ['chandra_lagna', 'houseless', 'sidereal'],
      },
    ],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/vedic-square-charts',
  },
  {
    'slug': 'kb://traditions/sabian-symbols',
    'category': 'traditions',
    'title': 'Sabian Symbols (360° Ecliptic Degree Cycle)',
    'subtitle':
        '1925 Marc Edmund Jones & Elsie Wheeler degree taxonomy • 180° polarity axes & 5-fold structure',
    'symbol': '◎',
    'astronomy':
        'Maps continuous ecliptic longitudes [0°, 360°) across all 360 integral zodiac degrees from 1° Aries through 30° Pisces using the 1-indexed ceiling rule: index = floor(lon mod 360) + 1.',
    'astrology':
        'Originating in San Diego in 1925 through Marc Edmund Jones and Elsie Wheeler, the 360 Sabian degrees provide degree-level symbolic nuance paired with 180° opposition polarities and 5-fold cyclic phases (Impulse, Contrast, Synthesis, Form, Release). Illustrated with pre-1929 Public Domain engravings by Cellarius (1660) and Urania\'s Mirror (1824).',
    'preparationNotes':
        'Inspect any planet or angle\'s live Sabian degree directly in Chart View -> Planet Inspector, or browse all 360 degrees under Knowledgebase -> Sabian Symbols (360°).',
    'keywords': [
      'Sabian Symbols',
      '360 Degrees',
      'Elsie Wheeler',
      'Marc Edmund Jones',
      'Polarity',
    ],
    'relatedSlugs': [
      'kb://sabian/aries-1',
      'kb://sabian/leo-15',
      'kb://traditions/decans-faces',
    ],
    'imageAsset': 'assets/knowledge/sabian/cellarius_zodiac_wheel.jpg',
    'nasaId': 'PD-1660 • Harmonia Macrocosmica',
    'nasaCredit':
        'Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain via Wikimedia Commons',
    'nasaUrl':
        'https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg',
    'scienceFacts': [
      {'label': 'Degree Mapping Rule', 'value': '0°00′–0°59′59″ -> 1°, 29°00′–29°59′59″ -> 30°'},
      {'label': 'Ecliptic Resolution', 'value': '360 × 1° Degrees • 72 × 5° Sequences'},
      {'label': 'Visual Plates License', 'value': 'Public Domain (1660 / 1824)'},
    ],
    'traditions': ['modern', 'astronomy'],
    'factoids': [
      {
        'tradition': 'modern',
        'term': '1-Based Degree Ceiling Rule',
        'text': '0°00′–0°59′59″ inside a sign resolves to Sabian Degree 1°; 29°00′–29°59′59″ resolves to Degree 30°.',
        'isUserContributed': false,
      },
      {
        'tradition': 'astronomy',
        'term': 'Verified Public Domain Artwork',
        'text': 'Bundled with pre-1929 Public Domain astronomical plates from Harmonia Macrocosmica (1660) and Urania\'s Mirror (1824).',
        'isUserContributed': false,
      },
    ],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/sabian-symbols',
  },
  {
    'slug': 'kb://traditions/shodashavarga',
    'category': 'traditions',
    'title': 'Shodashavarga (Sixteen Classical & Nadi Divisional Harmonics)',
    'subtitle': 'Parashari D-1 through D-60 plus higher D-81, D-108 & D-150 harmonics',
    'symbol': '⊞',
    'astronomy': 'Maps 30° sidereal Rashis through exact arithmetic & odd/even/modality formulas.',
    'astrology': 'Evaluates domain harmonics D1–D60, D81, D108, D150, Vargottama & Pushkara flags.',
    'preparationNotes': 'Open in Observatory -> Varga Explorer to toggle D-2/D-3/D-24/D-30/D-60/D-150 rules.',
    'keywords': ['Shodashavarga', 'Varga', 'D9', 'Navamsha', 'D150'],
    'presetQueryKey': 'observatory:varga_explorer',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/shodashavarga',
  },
  {
    'slug': 'kb://traditions/d150-nadiamsa',
    'category': 'traditions',
    'title': 'Nadiamsha (D-150 Equal 0°12′ & Unequal Shodashavarga 150)',
    'subtitle': 'Rectification-grade 150-part zodiacal cell mapping from Deva Keralam',
    'symbol': '⋈',
    'astronomy': 'Partitions each 30° sign into 150 equal 0°12′ cells or 151 unequal Shodashavarga cusps.',
    'astrology': 'Sensitive to ~48s Lagna shifts; pairs with ±Δt sensitivity tables.',
    'keywords': ['D150', 'Nadiamsa', 'Nadiamsha', 'Deva Keralam'],
    'presetQueryKey': 'observatory:varga_d150',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/d150-nadiamsa',
  },
  {
    'slug': 'kb://traditions/shadbala-and-avasthas',
    'category': 'traditions',
    'title': 'Shadbala (Six-Fold Strength), Vimsopaka & Classical Avasthas',
    'subtitle': 'Exact virupa quantification across Sthana, Dig, Kala, Cheshta, Naisargika & Drik Bala',
    'symbol': '⚖',
    'astronomy': 'Integrates Sripati Bhava Madhyas, declination, synodic phase, and speed.',
    'astrology': 'Quantifies Ishta/Kashta, Bhava Bala & 5-state Yoga strength thresholds.',
    'keywords': ['Shadbala', 'Virupa', 'Vimsopaka', 'Avastha', 'Yoga'],
    'presetQueryKey': 'observatory:shadbala',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/shadbala-and-avasthas',
  },
  {
    'slug': 'kb://traditions/ashtakavarga',
    'category': 'traditions',
    'title': 'Ashtakavarga, Shodhana Reductions & Kakshya Transit Timing',
    'subtitle': '8-contributor Bindu matrices (SAV 337) & 3°45′ Kakshya sub-lords',
    'symbol': '❖',
    'astronomy': 'Splits each 30° sign into 8 × 3°45′ orbital-speed Kakshyas.',
    'astrology': 'SAV totals 337; Trikona & Ekadhipatya Shodhana yield Shodhya Pinda.',
    'keywords': ['Ashtakavarga', 'BAV', 'SAV', 'Kakshya', 'Shodhya Pinda'],
    'presetQueryKey': 'observatory:ashtakavarga',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/ashtakavarga',
  },
  {
    'slug': 'kb://traditions/dasha-systems',
    'category': 'traditions',
    'title': 'Classical Jyotish Dasha Suite (Vimshottari to Kalachakra)',
    'subtitle': 'Exact u128 hierarchies for Vimshottari, Ashtottari, Yogini, Dwisaptati, Shattrimshat & Kalachakra',
    'symbol': '⏳',
    'astronomy': 'Integer rational tick partitioning eliminates drift down to L5 Pranadasha.',
    'astrology': 'Supports conditional Udu Dashas and Apasavya/Savya Kalachakra Deha & Jeeva.',
    'keywords': ['Dasha', 'Vimshottari', 'Ashtottari', 'Yogini', 'Kalachakra'],
    'presetQueryKey': 'observatory:dasha_explorer',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/dasha-systems',
  },
  {
    'slug': 'kb://traditions/jaimini-sutras',
    'category': 'traditions',
    'title': 'Jaimini Sutras (Chara Karakas, Arudha Padas, Argala & Chara Dasha)',
    'subtitle': 'Sign-based Rashi Drishti, Karakamsa/Svamsa, AL/UL & KN Rao / PVR Dashas',
    'symbol': '◈',
    'astronomy': 'Measures Rahu/Ketu degrees in sign retrogressively (30° − deg).',
    'astrology': 'Isolated Parashara-independent subsystem covering 7/8 Karakas, AL/UL & Argala.',
    'keywords': ['Jaimini', 'Atmakaraka', 'Karakamsa', 'Arudha', 'Chara Dasha'],
    'presetQueryKey': 'observatory:jaimini',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/jaimini-sutras',
  },
  {
    'slug': 'kb://traditions/panchanga-muhurta',
    'category': 'traditions',
    'title': 'Panchanga (Five Daily Limbs) & Electional Muhurta',
    'subtitle': 'Tithi, Vara, Nakshatra, Yoga, Karana, Choghadiya, Hora & Muhurta search',
    'symbol': '☀',
    'astronomy': 'Computes topocentric sunrise/sunset & exact Moon-Sun elongation multiples.',
    'astrology': 'Evaluates Rahu Kalam, Abhijit Muhurta, Vishti Bhadra & 7 electional windows.',
    'keywords': ['Panchanga', 'Tithi', 'Vara', 'Karana', 'Muhurta', 'Choghadiya'],
    'presetQueryKey': 'observatory:panchanga',
    'traditions': ['vedic', 'astronomy'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/panchanga-muhurta',
  },
  {
    'slug': 'kb://traditions/varshaphala-tajika',
    'category': 'traditions',
    'title': 'Tajika Varshaphala (Solar Return, Muntha, Sahams & Mudda)',
    'subtitle': 'Annual sidereal solar revolution, Varshesha, 16 Tajika Yogas & 36 Sahams',
    'symbol': '✺',
    'astronomy': 'Brent root-finding solves annual sidereal Sun return to sub-arcsecond tolerance.',
    'astrology': 'Scores Panchavargiya Bala, Ithasala/Easarapha yogas & Mudda/Patyayini Dashas.',
    'keywords': ['Tajika', 'Varshaphala', 'Muntha', 'Varshesha', 'Saham'],
    'presetQueryKey': 'observatory:varshaphala_kp',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/varshaphala-tajika',
  },
  {
    'slug': 'kb://traditions/krishnamurti-paddhati',
    'category': 'traditions',
    'title': 'Krishnamurti Paddhati (KP) 4-Fold Sub-Lords & 249 Prashna',
    'subtitle': 'Placidus cuspal sub-lords, 249/2193 uneven subdivisions & ABCD significators',
    'symbol': '◈',
    'astronomy': 'Subdivides 27 Nakshatras recursively in 120y Vimshottari ratios under VP-291.',
    'astrology': 'Ranks A-B-C-D significators, Ruling Planets & 1–249 Prashna horary charts.',
    'keywords': ['KP', 'Krishnamurti', 'Sub Lord', '249', 'Horary', 'Prashna'],
    'presetQueryKey': 'observatory:varshaphala_kp',
    'traditions': ['vedic'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/krishnamurti-paddhati',
  },
  {
    'slug': 'kb://traditions/hellenistic-and-medieval-methods',
    'category': 'traditions',
    'title': 'Tropical Dignities, Triplicities, Bounds & Primary Directions',
    'subtitle': 'Egyptian/Lilly bounds, Dorothean triplicity, Hayz & Spherical Directions',
    'symbol': '♃',
    'astronomy': 'Computes OA = RA − AD with polar-circle guards before Naibod/Ptolemy keys.',
    'astrology': 'Evaluates 5 Essential Dignities, Receptions, Dispositors, Distributions & Directions.',
    'keywords': ['Bounds', 'Terms', 'Triplicity', 'Hayz', 'Distributions', 'Primary Directions'],
    'presetQueryKey': 'observatory:tropical_dignities',
    'traditions': ['hellenistic', 'modern'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/hellenistic-and-medieval-methods',
  },
  {
    'slug': 'kb://traditions/master-of-the-nativity',
    'category': 'traditions',
    'title': 'Master of the Nativity (Oikodespotes, Kurios, Dominus Geniturae & Almuten Figuris)',
    'subtitle': 'Classical steward of a natal chart (subtle crown ♛ under Traditional lenses; Sun never Master)',
    'symbol': '♛',
    'astronomy': 'Evaluates sect, angularity, whole-sign witnessing vs. aversion (2/6/8/12), solar beams/combustion, true Midheaven, sunrise-anchored unequal planetary hours, and prenatal Syzygy (above-horizon luminary at Full Moon).',
    'astrology': 'Distinguishes the Hellenistic Predominator -> Oikodespotes (house-master) & Kurios (captain) from the Medieval Ibn Ezra Almuten Figuris. In classical doctrine (Firmicus Mathesis IV.19, Porphyry ch. 30, Valens), the Sun can never be Master of the Nativity: it is the Sovereign Light and Predominator, owns no zodiacal bounds, and cannot witness or rise clear of its own beams. PARABOLA places a subtle golden crown (♛) on the eligible Master planet on personal natal charts when Hellenistic or Medieval lenses are active.',
    'preparationNotes': 'Turn on the Hellenistic or Medieval Tradition Lens to display the subtle golden crown (♛) on a person chart, or compare Oikodespotes, Firmicus Dominus, Kurios & Almuten Figuris in Observatory -> Master of the Nativity.',
    'keywords': ['Almuten', 'Almuten Figuris', 'Crown', 'Oikodespotes', 'Kurios', 'Dominus Geniturae', 'Firmicus', 'Porphyry', 'Ibn Ezra', 'Predominator'],
    'presetQueryKey': 'observatory:master_of_nativity',
    'traditions': ['hellenistic', 'medieval'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/master-of-the-nativity',
  },
  {
    'slug': 'kb://traditions/antiscia-contra-antiscia',
    'category': 'traditions',
    'title': 'Antiscia & Contra-Antiscia (Solstitial & Equinoctial Reflections)',
    'subtitle': '180° − λ & 360° − λ ecliptic mirrors, bodily declination & wheel chord overlays',
    'symbol': '⇄',
    'astronomy': 'Points symmetric across 0° Cancer/Capricorn share equal solar declination |δ|.',
    'astrology': 'Functions as covert conjunctions/oppositions; toggle directly onto Chart Wheels.',
    'keywords': ['Antiscia', 'Contra-Antiscia', 'Solstice', 'Equinox', 'Mirror Aspect'],
    'presetQueryKey': 'observatory:antiscia',
    'traditions': ['hellenistic', 'modern'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/antiscia-contra-antiscia',
  },
  {
    'slug': 'kb://traditions/mc-vs-midheaven',
    'category': 'traditions',
    'title': 'MC vs Midheaven (Degree of Culmination vs the 10th Place)',
    'subtitle': 'Hellenistic astrology keeps the meridian degree and the 10th whole-sign place apart',
    'symbol': 'MC',
    'astronomy': 'The MC is the ecliptic degree on the upper meridian. Because signs rise in unequal times, it often falls in the 9th or 11th sign from the rising sign.',
    'astrology': 'The Midheaven place is the 10th whole sign (action, career, reputation); the MC degree adds emphasis to whichever sign it falls in. Medieval quadrant houses merged the two by making the MC the 10th cusp.',
    'keywords': ['MC', 'Midheaven', 'Mesouranēma', '10th Place', 'Whole Sign Houses', 'Valens'],
    'relatedSlugs': ['kb://houses/10', 'kb://traditions/annual-profections'],
    'traditions': ['hellenistic', 'medieval', 'modern'],
    'deepLinkUri': 'parabola://v1/knowledge/traditions/mc-vs-midheaven',
  },
];

const List<Map<String, dynamic>> _kFallbackBooks = [
  {
    'id': 'ptolemy_tetrabiblos',
    'title': 'Tetrabiblos (Four Books on the Influence of the Stars)',
    'author': 'Claudius Ptolemy (tr. J. M. Ashmand)',
    'era': 'Hellenistic Alexandria / Regency Translation',
    'originalYear': '~150 CE (tr. 1822)',
    'editionNote':
        'J. M. Ashmand 1822 translation (1900 reprint digitization); unedited historical source (EPUB 3).',
    'license': 'Public Domain (Expired Copyright, pre-1929)',
    'sourceUrl': 'https://archive.org/details/ptolemystetrabib00ptol',
    'assetFile': 'ptolemy_tetrabiblos_ashmand_1822.epub',
    'bundledLocally': true,
    'tradition': 'hellenistic',
    'traditions': ['hellenistic', 'astronomy'],
    'summary':
        'Foundational four-book Hellenistic treatise connecting astronomical geometry, seasons, syzygies, eclipses, and natal methods.',
    'approxChars': 513202,
  },
  {
    'id': 'lilly_christian_astrology',
    'title': 'An Introduction to Astrology (Lilly & Zadkiel 1852 Edition)',
    'author': 'William Lilly (ed. Zadkiel, 1852 Bohn Edition)',
    'era': '17th-Century English / 1852 London Edition',
    'originalYear': '1647 / 1852',
    'editionNote':
        'Unrestricted 1852 H. G. Bohn Public Domain digitization from Harvard Library / Internet Archive (`anintroductiont00zadkgoog`).',
    'license': 'Public Domain (Published 1852, pre-1929 PD)',
    'sourceUrl': 'https://archive.org/details/anintroductiont00zadkgoog',
    'assetFile': 'lilly_introduction_astrology_1852.epub',
    'bundledLocally': true,
    'tradition': 'medieval_renaissance',
    'traditions': ['medieval', 'hellenistic'],
    'summary':
        'Classical English horary and natal manual detailing ephemeris usage, planetary tables, aspects, and traditional essential dignities.',
    'approxChars': 871097,
  },
  {
    'id': 'bonatti_anima_astrologiae',
    'title': 'Anima Astrologiae (The Astrologer\'s Guide)',
    'author': 'Guido Bonatti & Jerome Cardan (tr. Henry Coley / ed. W. Lilly)',
    'era': 'Medieval Italian / 17th-c. English',
    'originalYear': '1676 (reprint 1886)',
    'editionNote':
        '1886 London edition compiled by William Clarke Serjeant from Lilly\'s 1676 edition (EPUB 3).',
    'license': 'Public Domain (1676 / 1886)',
    'sourceUrl': 'https://archive.org/details/astrologersguide00lill',
    'assetFile': 'bonatti_lilly_anima_astrologiae_1676.epub',
    'bundledLocally': true,
    'tradition': 'medieval_renaissance',
    'traditions': ['medieval'],
    'summary':
        '146 classical aphorisms from Guido Bonatti alongside Cardan\'s aphorisms.',
    'approxChars': 306629,
  },
  {
    'id': 'galileo_sidereus_nuncius',
    'title': 'Sidereus Nuncius (The Sidereal Messenger)',
    'author': 'Galileo Galilei (tr. E. S. Carlos)',
    'era': 'Early Telescopic Astronomy (Padua)',
    'originalYear': '1610 (tr. 1880)',
    'editionNote': 'Project Gutenberg English translation (Ebook #46036, EPUB 3).',
    'license': 'Public Domain (1610 / 1880)',
    'sourceUrl': 'https://archive.org/details/thesiderealmesse46036gut',
    'assetFile': 'galileo_sidereus_nuncius_1610.epub',
    'bundledLocally': true,
    'tradition': 'astronomy',
    'traditions': ['astronomy'],
    'summary':
        'Landmark astronomical treatise documenting lunar mountains, Milky Way star resolution, and Jupiter\'s moons.',
    'approxChars': 156516,
  },
  {
    'id': 'sepharial_astrology_1920',
    'title': 'Astrology: How to Make and Read Your Own Horoscope',
    'author': 'Sepharial (Walter Gorn Old)',
    'era': 'Early 20th Century',
    'originalYear': '~1913',
    'editionNote': 'Project Gutenberg proofread plain text (Ebook #46963, EPUB 3).',
    'license': 'Public Domain (Pre-1929 US PD)',
    'sourceUrl': 'https://archive.org/details/astrologyhowtoma46963gut',
    'assetFile': 'sepharial_astrology_1920.epub',
    'bundledLocally': true,
    'tradition': 'modern',
    'traditions': ['modern', 'astronomy'],
    'summary':
        'Early 20th-century manual on ephemeris math, sidereal time, houses, and aspect calculation.',
    'approxChars': 203659,
  },
  {
    'id': 'surya_siddhanta_1860',
    'title': 'Surya-Siddhanta: A Text-Book of Hindu Astronomy',
    'author': 'Rev. Ebenezer Burgess (Translator & Annotator)',
    'era': 'Classical Indian Astronomy / 1860 Translation',
    'originalYear': 'c. 400 CE (tr. 1860)',
    'editionNote':
        'Journal of the American Oriental Society Vol. 6 (1858–1860), digitized on Internet Archive (EPUB 3).',
    'license': 'Public Domain (Published 1860, pre-1929 PD)',
    'sourceUrl': 'https://archive.org/details/in.ernet.dli.2015.96668',
    'assetFile': 'surya_siddhanta_burgess_1860.epub',
    'bundledLocally': true,
    'tradition': 'jyotish_sidereal',
    'traditions': ['vedic', 'astronomy'],
    'summary':
        'Foundational Sanskrit astronomical treatise with Rev. Burgess\'s notes on epicycles, eclipses, Nakshatras, and sidereal ayanamsa.',
    'approxChars': 1087883,
  },
  {
    'id': 'varahamihira_brihat_jataka_1885',
    'title': 'The Brihat Jataka of Varaha Mihira',
    'author': 'Varahamihira (tr. N. Chidambaram Iyer)',
    'era': '6th Century CE Classical Jyotish',
    'originalYear': '~550 CE (tr. 1885 / 1905)',
    'editionNote':
        'N. Chidambaram Iyer\'s English translation (Internet Archive `brihatjataka00varaiala`, EPUB 3).',
    'license': 'Public Domain (Published 1885 / 1905, pre-1929 PD)',
    'sourceUrl': 'https://archive.org/details/brihatjataka00varaiala',
    'assetFile': 'varahamihira_brihat_jataka_1885.epub',
    'bundledLocally': true,
    'tradition': 'jyotish_sidereal',
    'traditions': ['vedic'],
    'summary':
        'Classic 28-chapter Jyotish natal treatise covering rashis, graha strengths, yogas, vargas, and ayurdaya.',
    'approxChars': 463415,
  },
  {
    'id': 'varahamihira_brihat_samhita_1884',
    'title': 'The Brihat Samhita of Varaha Mihira',
    'author': 'Varahamihira (tr. N. Chidambaram Iyer)',
    'era': '6th Century CE Classical Jyotish & Astronomy',
    'originalYear': '~550 CE (tr. 1884)',
    'editionNote':
        'N. Chidambaram Iyer 1884 Madura English translation (`bihatsahitvarah00iyergoog`, EPUB 3).',
    'license': 'Public Domain (Published 1884, pre-1929 PD)',
    'sourceUrl': 'https://archive.org/details/bihatsahitvarah00iyergoog',
    'assetFile': 'varahamihira_brihat_samhita_1884.epub',
    'bundledLocally': true,
    'tradition': 'jyotish_sidereal',
    'traditions': ['vedic', 'mundane', 'astronomy'],
    'summary':
        'Encyclopedic treatise on mundane Jyotish, planetary transits through Nakshatras, eclipses, and seasonal cycles.',
    'approxChars': 822058,
  },
  {
    'id': 'brennand_hindu_astronomy_1896',
    'title': 'Hindu Astronomy',
    'author': 'W. Brennand',
    'era': '19th-Century Comparative Siddhanta Study',
    'originalYear': '1896',
    'editionNote':
        'Chas. Straker & Sons (London, 1896) public-domain digitization (`hinduastronomy00brenuoft`, EPUB 3).',
    'license': 'Public Domain (Published 1896, pre-1929 PD)',
    'sourceUrl': 'https://archive.org/details/hinduastronomy00brenuoft',
    'assetFile': 'brennand_hindu_astronomy_1896.epub',
    'bundledLocally': true,
    'tradition': 'jyotish_sidereal',
    'traditions': ['vedic', 'astronomy'],
    'summary':
        'Mathematical exposition of Surya Siddhanta, Vedanga Jyotisha, Nakshatra coordinates, precession, and epochs.',
    'approxChars': 560709,
  },
  {
    'id': 'allen_star_names_1899',
    'title': 'Star-Names and Their Meanings',
    'author': 'Richard Hinckley Allen',
    'era': 'Sidereal Fixed-Star & Nakshatra Catalog',
    'originalYear': '1899',
    'editionNote':
        'G. E. Stechert (New York, 1899) public-domain reference (`starnamesandthe00allegoog`, EPUB 3).',
    'license': 'Public Domain (Published 1899, pre-1929 PD)',
    'sourceUrl': 'https://archive.org/details/starnamesandthe00allegoog',
    'assetFile': 'allen_star_names_1899.epub',
    'bundledLocally': true,
    'tradition': 'jyotish_sidereal',
    'traditions': ['astronomy', 'vedic', 'hellenistic'],
    'summary':
        'Comparative reference indexing fixed stars, zodiac constellations, lunar mansions, and Nakshatra fiducials (Spica/Chitra).',
    'approxChars': 1506518,
  },
  {
    'id': 'newcomb_spherical_astronomy_1906',
    'title': 'A Compendium of Spherical Astronomy',
    'author': 'Simon Newcomb',
    'era': 'Modern Celestial Mechanics & Precession Reference',
    'originalYear': '1906',
    'editionNote':
        'Macmillan Co. (New York, 1906) digitization (`compendiumofsphe00newcrich`, EPUB 3).',
    'license': 'Public Domain (Published 1906, pre-1929 PD)',
    'sourceUrl': 'https://archive.org/details/compendiumofsphe00newcrich',
    'assetFile': 'newcomb_spherical_astronomy_1906.epub',
    'bundledLocally': true,
    'tradition': 'astronomy',
    'traditions': ['astronomy'],
    'summary':
        'Foundational astrometric treatise deriving precession, nutation, obliquity, sidereal time, and fixed-star catalog reduction.',
    'approxChars': 754605,
  },
  {
    'id': 'valens_anthologies_ref',
    'title': 'Anthologies (Anthologiarum Libri IX) — Classical Catalog Reference',
    'author': 'Vettius Valens of Antioch',
    'era': '2nd Century CE Hellenistic',
    'originalYear': '~150–175 CE (Kroll Greek 1908)',
    'editionNote':
        'Wilhelm Kroll 1908 Public Domain Greek edition archived externally; Riley 2022 print edition excluded for copyright compliance.',
    'license': 'External Reference Only (Kroll 1908 Greek PD)',
    'sourceUrl': 'https://archive.org/details/bub_gb_OQ_gAAAAMAAJ',
    'assetFile': '',
    'bundledLocally': false,
    'tradition': 'hellenistic',
    'traditions': ['hellenistic'],
    'summary':
        '2nd-century treatise preserving ancient Hellenistic calculations and historical charts.',
    'approxChars': 0,
  },
  {
    'id': 'bphs_parashara_ref',
    'title': 'Brihat Parashara Hora Shastra — Archival Catalog Reference',
    'author': 'attributed to Sage Parashara',
    'era': 'Classical Jyotish Compilation',
    'originalYear': 'Classical Sanskrit Tradition',
    'editionNote':
        'Links to public-domain Sanskrit/archival scans on Internet Archive; contemporary copyrighted translations are omitted.',
    'license': 'External Reference Only (Modern Copyrighted Translations Omitted)',
    'sourceUrl': 'https://archive.org/details/brihat-parashara-hora-sastra',
    'assetFile': '',
    'bundledLocally': false,
    'tradition': 'jyotish_sidereal',
    'traditions': ['vedic'],
    'summary':
        'Root Parashari Jyotish treatise covering Shodashvarga divisions, Vimshottari Dasha, Ashtakavarga, and planetary yogas.',
    'approxChars': 0,
  },
];

final List<Map<String, dynamic>> _fallbackUserArticles = [];
final Map<String, List<Map<String, dynamic>>> _fallbackAttachedFactoids = {};

void resetFallbackKnowledgeStoreForTest() {
  _fallbackUserArticles.clear();
  _fallbackAttachedFactoids.clear();
}

List<String> _builtinTraditionsForFallback(String slug) {
  final tail = slug.replaceFirst('kb://', '');
  if (tail.startsWith('bodies/saturn')) {
    return ['astronomy', 'hellenistic', 'medieval', 'vedic', 'modern', 'mundane'];
  }
  if (tail.startsWith('bodies/sun') || tail.startsWith('bodies/moon')) {
    return ['astronomy', 'hellenistic', 'medieval', 'vedic', 'modern'];
  }
  if (tail.startsWith('bodies/jupiter')) {
    return ['astronomy', 'hellenistic', 'medieval', 'vedic', 'modern', 'mundane'];
  }
  if (tail.startsWith('transits/') || tail.startsWith('lunations/')) {
    return ['astronomy', 'hellenistic', 'medieval', 'vedic', 'modern'];
  }
  if (tail.startsWith('astronomy/')) {
    return ['astronomy', 'hellenistic', 'vedic', 'mundane'];
  }
  return ['astronomy'];
}

List<Map<String, dynamic>> _builtinFactoidsForFallback(String slug) {
  final tail = slug.replaceFirst('kb://', '');
  if (tail == 'bodies/saturn') {
    return [
      {
        'id': 'builtin_astronomy_saturn',
        'tradition': 'astronomy',
        'term': '29.457-Year Ringed Chronokrator',
        'text': '26.73° ring-plane tilt cycles edge-on ~twice per orbit; ~30-year return to birth longitude.',
        'isUserContributed': false,
      },
      {
        'id': 'builtin_hellenistic_saturn',
        'tradition': 'hellenistic',
        'term': 'Kronos (Diurnal Sect)',
        'text': 'Belongs to the diurnal sect; traditionally associated with bounds and endurance.',
        'isUserContributed': false,
      },
      {
        'id': 'builtin_vedic_saturn',
        'tradition': 'vedic',
        'term': 'Shani',
        'text': 'Casts full 3rd & 10th Graha Drishti; Sade Sati tracks Saturn ±1 sign of natal Chandra.',
        'isUserContributed': false,
      },
    ];
  }
  return [
    {
      'id': 'builtin_astronomy_$tail',
      'tradition': 'astronomy',
      'term': 'NASA / IAU Physical Baseline',
      'text': 'Computed continuously using Laminar One DE441 planetary ephemerides.',
      'isUserContributed': false,
    },
  ];
}

