import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/zodiac_kb_catalog.dart';
import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/feature_route_dispatcher.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import 'ios_chrome.dart';
import 'nakshatra_pictograms.dart';
import '../icons/parabola_icons.dart';


part 'kb/kb_fallback_data.dart';
part 'kb/kb_library_and_editors.dart';

Map<String, dynamic> _hydrateFallbackArticle(Map<String, dynamic> raw) {
  final copy = Map<String, dynamic>.from(raw);
  final slug = (copy['slug'] as String?) ?? '';
  final traditions = <String>[
    ...((copy['traditions'] as List?) ?? _builtinTraditionsForFallback(slug))
        .map((e) => e.toString().toLowerCase()),
  ];
  final factoids = <Map<String, dynamic>>[
    ...(copy['factoids'] is List
        ? asMapList(copy['factoids'])
        : _builtinFactoidsForFallback(slug)),
    ...(_fallbackAttachedFactoids[slug] ?? const []),
  ];
  for (final f in factoids) {
    final t = ((f['tradition'] as String?) ?? '').trim().toLowerCase();
    if (t.isNotEmpty && !traditions.contains(t)) {
      traditions.add(t);
    }
  }
  copy['traditions'] = traditions;
  copy['factoids'] = factoids;
  copy['userTags'] =
      ((copy['userTags'] as List?) ?? const []).map((e) => e.toString()).toList();
  copy['isUserContributed'] = copy['isUserContributed'] == true;
  return copy;
}

const int kMaxYearOfLifeAge = 120;

const List<({String slug, String name, String glyph, String asset, String url})>
    _kSabianSigns = [
  (
    slug: 'aries',
    name: 'Aries',
    glyph: '♈',
    asset: 'assets/knowledge/sabian/aries.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Aries_and_Musca_Borealis.jpg',
  ),
  (
    slug: 'taurus',
    name: 'Taurus',
    glyph: '♉',
    asset: 'assets/knowledge/sabian/taurus.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Taurus.jpg',
  ),
  (
    slug: 'gemini',
    name: 'Gemini',
    glyph: '♊',
    asset: 'assets/knowledge/sabian/gemini.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Gemini.jpg',
  ),
  (
    slug: 'cancer',
    name: 'Cancer',
    glyph: '♋',
    asset: 'assets/knowledge/sabian/cancer.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Cancer.jpg',
  ),
  (
    slug: 'leo',
    name: 'Leo',
    glyph: '♌',
    asset: 'assets/knowledge/sabian/leo.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Leo_Major_and_Leo_Minor.jpg',
  ),
  (
    slug: 'virgo',
    name: 'Virgo',
    glyph: '♍',
    asset: 'assets/knowledge/sabian/virgo.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Virgo.jpg',
  ),
  (
    slug: 'libra',
    name: 'Libra',
    glyph: '♎',
    asset: 'assets/knowledge/sabian/libra.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Libra.jpg',
  ),
  (
    slug: 'scorpio',
    name: 'Scorpio',
    glyph: '♏',
    asset: 'assets/knowledge/sabian/scorpio.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Scorpio.jpg',
  ),
  (
    slug: 'sagittarius',
    name: 'Sagittarius',
    glyph: '♐',
    asset: 'assets/knowledge/sabian/sagittarius.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Sagittarius_and_Corona_Australis,_Microscopium,_and_Telescopium.png',
  ),
  (
    slug: 'capricorn',
    name: 'Capricorn',
    glyph: '♑',
    asset: 'assets/knowledge/sabian/capricorn.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Capricornus.jpg',
  ),
  (
    slug: 'aquarius',
    name: 'Aquarius',
    glyph: '♒',
    asset: 'assets/knowledge/sabian/aquarius.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Aquarius,_Piscis_Australis_%26_Ballon_Aerostatique.jpg',
  ),
  (
    slug: 'pisces',
    name: 'Pisces',
    glyph: '♓',
    asset: 'assets/knowledge/sabian/pisces.jpg',
    url: 'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Pisces.jpg',
  ),
];

({String slug, String name, String glyph, String asset, String url})
    sabianSignMeta(int signIdx) => _kSabianSigns[signIdx % 12];

int? parseSabianSlugIndex(String raw) {
  var s = raw
      .trim()
      .split('?')
      .first
      .trim()
      .toLowerCase()
      .replaceFirst('parabola://v1/knowledge/', '')
      .replaceFirst('parabola://knowledge/', '')
      .replaceFirst('kb://', '');
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  String? rest;
  if (s.startsWith('sabian/')) {
    rest = s.substring('sabian/'.length);
  } else if (s.startsWith('sabian-')) {
    rest = s.substring('sabian-'.length);
  }
  if (rest == null || rest.isEmpty) return null;
  if (RegExp(r'^\d+$').hasMatch(rest)) {
    final idx = int.tryParse(rest);
    return (idx != null && idx >= 1 && idx <= 360) ? idx : null;
  }
  final m = RegExp(r'^([a-z]+)[-_ ](\d+)$').firstMatch(rest);
  if (m == null) return null;
  final signTok = m.group(1)!;
  final deg = int.tryParse(m.group(2)!);
  if (deg == null || deg < 1 || deg > 30) return null;
  final si = _kSabianSigns.indexWhere((k) => k.slug == signTok);
  if (si < 0) return null;
  return si * 30 + deg;
}

String sabianSlugForIndex(int index) {
  final idx0 = ((index - 1) % 360 + 360) % 360;
  final si = (idx0 ~/ 30) % 12;
  final deg = (idx0 % 30) + 1;
  return 'kb://sabian/${_kSabianSigns[si].slug}-$deg';
}

String sabianShortButtonLabel(int index) {
  final idx0 = ((index - 1) % 360 + 360) % 360;
  final si = (idx0 ~/ 30) % 12;
  final deg = (idx0 % 30) + 1;
  return '$deg°${_kSabianSigns[si].glyph}';
}

String sabianSlugForLongitude(double lonDeg) {
  final norm = ((lonDeg % 360.0) + 360.0) % 360.0;
  final idx = (norm.floor() % 360) + 1;
  return sabianSlugForIndex(idx);
}

final Map<int, Map<String, dynamic>> _sabianSummaryCache = {};

Map<String, dynamic> _fallbackSabianSummary(int absIdx0) {
  final index = absIdx0 + 1;
  final si = (absIdx0 ~/ 30) % 12;
  final deg = (absIdx0 % 30) + 1;
  final meta = _kSabianSigns[si];
  final oppIdx0 = (absIdx0 + 180) % 360;
  final oppMeta = _kSabianSigns[(oppIdx0 ~/ 30) % 12];
  final oppDeg = (oppIdx0 % 30) + 1;
  const chaldean = ['Mars', 'Sun', 'Venus', 'Mercury', 'Moon', 'Saturn', 'Jupiter'];
  const phases = ['Impulse', 'Contrast', 'Synthesis', 'Form', 'Release'];
  final decan = ((deg - 1) ~/ 10) + 1;
  final faceRuler = chaldean[(absIdx0 ~/ 10) % 7];
  final fiveStep = (absIdx0 % 5) + 1;
  final imageTitle = switch (index) {
    1 => 'Woman Emerging From Ocean Waves Guided By A Seal',
    135 => 'Festive Pageant Rolling Proudly Through Crowded Avenue',
    181 => 'Pinned Swallowtail Butterfly Gleaming Inside Museum Glass',
    360 => 'Natural Stone Profile Carved Calmly By Wind Against Wide Sky',
    _ => '$deg° ${meta.name} Celestial Emblem (#$index/360)',
  };
  final keyword = switch (index) {
    1 => 'Emergence',
    135 => 'Collective Joy',
    181 => 'Perfected Form',
    360 => 'Timeless Archetype',
    _ => '${meta.name} ${phases[fiveStep - 1]}',
  };
  return {
    'index': index,
    'signIndex': si,
    'sign': meta.name,
    'signSlug': meta.slug,
    'signGlyph': meta.glyph,
    'degree': deg,
    'label': '$deg° ${meta.name}',
    'slug': 'kb://sabian/${meta.slug}-$deg',
    'lonStartDeg': absIdx0.toDouble(),
    'lonEndDeg': index.toDouble(),
    'imageTitle': imageTitle,
    'keyword': keyword,
    'constructive': 'Honors clear $deg° ${meta.name} degree focus',
    'shadow': 'Overextends ${meta.name} expression without balance',
    'interpretation':
        'Sabian degree $deg° ${meta.name} ($index/360) pairs across 180° with $oppDeg° ${oppMeta.name} inside Decan $decan ($faceRuler face).',
    'polarityIndex': oppIdx0 + 1,
    'polarityLabel': '$oppDeg° ${oppMeta.name}',
    'polaritySlug': 'kb://sabian/${oppMeta.slug}-$oppDeg',
    'polarityImageTitle': '$oppDeg° ${oppMeta.name}',
    'hemicycle': index <= 180
        ? 'Individualization (Aries–Virgo)'
        : 'Collectivization & Integration (Libra–Pisces)',
    'quarter': switch (absIdx0 ~/ 90) {
      0 => 'Spring • Emergence',
      1 => 'Summer • Stabilization',
      2 => 'Autumn • Relationship',
      _ => 'Winter • Synthesis',
    },
    'sceneNumber': (absIdx0 ~/ 15) + 1,
    'sequenceNumber': (absIdx0 ~/ 5) + 1,
    'fiveFoldStep': fiveStep,
    'fiveFoldPhase': phases[fiveStep - 1],
    'decan': decan,
    'chaldeanFaceRuler': faceRuler,
    'imageAsset': meta.asset,
    'imageCredit':
        'Sidney Hall — Urania\'s Mirror (${meta.name}, London, 1824) • Public Domain',
    'imageSourceUrl': meta.url,
    'imageLicense': 'Public Domain (Urania\'s Mirror, 1824)',
  };
}

Map<String, dynamic> resolveSabianSummaryForLon(double lonDeg) {
  final norm = lonDeg.isFinite ? ((lonDeg % 360.0) + 360.0) % 360.0 : 0.0;
  final absIdx0 = norm.floor() % 360;
  final index = absIdx0 + 1;
  final cached = _sabianSummaryCache[index];
  if (cached != null) return cached;
  if (ParabolaBridge.isAvailable) {
    try {
      final sym = ParabolaBridge().getSabianSymbol(index: index);
      if (sym != null && sym['slug'] is String) {
        _sabianSummaryCache[index] = sym;
        return sym;
      }
    } catch (_) {}
  }
  final fb = _fallbackSabianSummary(absIdx0);
  _sabianSummaryCache[index] = fb;
  return fb;
}

int? parseYearOfLifeAge(String raw) {
  var s = raw
      .trim()
      .split('?')
      .first
      .trim()
      .toLowerCase()
      .replaceFirst('parabola://v1/knowledge/', '')
      .replaceFirst('parabola://knowledge/', '')
      .replaceFirst('kb://', '');
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  String? numStr;
  for (final prefix in const [
    'years/age-',
    'years/',
    'age/',
    'profection/',
    'age-',
  ]) {
    if (s.startsWith(prefix)) {
      numStr = s.substring(prefix.length);
      break;
    }
  }
  if (numStr == null || !RegExp(r'^\d+$').hasMatch(numStr)) return null;
  final age = int.tryParse(numStr);
  if (age == null || age < 0 || age > kMaxYearOfLifeAge) return null;
  return age;
}

String _ordinalEn(int n) {
  final mod100 = n % 100;
  if (mod100 >= 11 && mod100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

const List<({String ordinal, String greek, String angularity, String? joy, String topics})>
    _kProfectionHouses = [
  (
    ordinal: '1st',
    greek: 'Horoskopos (Helm / Life)',
    angularity: 'Angular (Pivot)',
    joy: 'Mercury',
    topics: 'Self, vitality, physical constitution, temperament, and primary personal agency',
  ),
  (
    ordinal: '2nd',
    greek: 'Gate of Hades (Resources)',
    angularity: 'Succedent',
    joy: null,
    topics: 'Livelihood, income, material resources, movable assets, and close supporters',
  ),
  (
    ordinal: '3rd',
    greek: 'Goddess / Dea (Daily Sphere)',
    angularity: 'Cadent',
    joy: 'Moon',
    topics: 'Siblings, local travel, communications, foundational skill-building, and daily practice',
  ),
  (
    ordinal: '4th',
    greek: 'Hypogeion (Subterraneous Pivot)',
    angularity: 'Angular (Pivot)',
    joy: null,
    topics: 'Home, family lineage, parents, private foundations, property, and domestic roots',
  ),
  (
    ordinal: '5th',
    greek: 'Good Fortune (Agathe Tyche)',
    angularity: 'Succedent',
    joy: 'Venus',
    topics: 'Creativity, romance, pleasure, children, speculative endeavors, and artistic output',
  ),
  (
    ordinal: '6th',
    greek: 'Bad Fortune (Labor & Regimen)',
    angularity: 'Cadent',
    joy: 'Mars',
    topics: 'Daily discipline, service, health maintenance, strenuous labor, and troubleshooting',
  ),
  (
    ordinal: '7th',
    greek: 'Dysis (Setting Pivot)',
    angularity: 'Angular (Pivot)',
    joy: null,
    topics: 'Committed partnerships, marriage, explicit contracts, collaborators, and open foils',
  ),
  (
    ordinal: '8th',
    greek: 'Idle Place (Shared Debt & Inheritance)',
    angularity: 'Succedent',
    joy: null,
    topics: 'Shared finances, legacies, partner resources, mortality awareness, and transformation',
  ),
  (
    ordinal: '9th',
    greek: 'God / Theos (Long Journeys)',
    angularity: 'Cadent',
    joy: 'Sun',
    topics: 'Higher education, philosophy, law, publishing, long-distance travel, and worldview',
  ),
  (
    ordinal: '10th',
    greek: 'Midheaven / Mesouranema (Praxis)',
    angularity: 'Angular (Pivot)',
    joy: null,
    topics: 'Vocation, public reputation, leadership, social standing, and visible accomplishments',
  ),
  (
    ordinal: '11th',
    greek: 'Good Spirit (Agathos Daimon)',
    angularity: 'Succedent',
    joy: 'Jupiter',
    topics: 'Community, friendships, patrons, guilds, alliances, and long-horizon aspirations',
  ),
  (
    ordinal: '12th',
    greek: 'Bad Spirit (Kakos Daimon / Solitude)',
    angularity: 'Cadent',
    joy: 'Saturn',
    topics: 'Retreat, behind-the-scenes reflection, subconscious patterns, quiet strain, and release',
  ),
];

const List<String> _kChaldeanOrder = [
  'Saturn',
  'Jupiter',
  'Mars',
  'Sun',
  'Venus',
  'Mercury',
  'Moon',
];

const List<(String, int)> _kDiurnalFirdaria = [
  ('Sun', 10),
  ('Venus', 8),
  ('Mercury', 13),
  ('Moon', 9),
  ('Saturn', 11),
  ('Jupiter', 12),
  ('Mars', 7),
  ('North Node', 3),
  ('South Node', 2),
];

const List<(String, int)> _kNocturnalFirdaria = [
  ('Moon', 9),
  ('Saturn', 11),
  ('Jupiter', 12),
  ('Mars', 7),
  ('Sun', 10),
  ('Venus', 8),
  ('Mercury', 13),
  ('North Node', 3),
  ('South Node', 2),
];

const List<(String, int)> _kBonattiNocturnalFirdaria = [
  ('Moon', 9),
  ('Saturn', 11),
  ('Jupiter', 12),
  ('Mars', 7),
  ('North Node', 3),
  ('South Node', 2),
  ('Sun', 10),
  ('Venus', 8),
  ('Mercury', 13),
];

({String major, int cycle, String shortLabel, String detailLabel}) _computeFirdariaForYear(
  int age,
  List<(String, int)> schedule,
) {
  final cycle = (age ~/ 75) + 1;
  final pos = age % 75;
  var cursor = 0;
  var major = schedule.first.$1;
  var majorLen = schedule.first.$2;
  var rel = 0;
  for (final (lord, len) in schedule) {
    if (pos < cursor + len) {
      major = lord;
      majorLen = len;
      rel = pos - cursor;
      break;
    }
    cursor += len;
  }
  if (major == 'North Node' || major == 'South Node') {
    return (
      major: major,
      cycle: cycle,
      shortLabel: major,
      detailLabel: '$major (Nodal yr ${rel + 1}/$majorLen — no sub-lords)',
    );
  }
  final majorIdx = _kChaldeanOrder.indexOf(major);
  final yearStart7 = rel * 7;
  final yearEnd7 = (rel + 1) * 7;
  final activeSubs = <(String, int)>[];
  for (var k = 0; k < 7; k++) {
    final subStart7 = k * majorLen;
    final subEnd7 = (k + 1) * majorLen;
    if (subEnd7 > yearStart7 && subStart7 < yearEnd7) {
      activeSubs.add((_kChaldeanOrder[(majorIdx + k) % 7], subStart7));
    }
  }
  if (activeSubs.length == 1) {
    final sub1 = activeSubs.first.$1;
    return (
      major: major,
      cycle: cycle,
      shortLabel: '$major–$sub1',
      detailLabel: '$major–$sub1 (yr ${rel + 1}/$majorLen of $major, full year)',
    );
  }
  if (activeSubs.length >= 2) {
    final sub1 = activeSubs[0].$1;
    final sub2 = activeSubs[1].$1;
    final boundary7 = activeSubs[1].$2;
    final handoffMonth =
        (((boundary7 - yearStart7) / 7.0) * 12.0).round().clamp(1, 11);
    return (
      major: major,
      cycle: cycle,
      shortLabel: '$major–$sub1 -> $major–$sub2',
      detailLabel:
          '$major–$sub1 -> $major–$sub2 (handoff ~mo $handoffMonth, yr ${rel + 1}/$majorLen)',
    );
  }
  return (major: major, cycle: cycle, shortLabel: major, detailLabel: major);
}

const List<({
  double periodYears,
  double fraction,
  double windowRadius,
  String prefix,
  String badgeLabel,
  String? relatedSlug,
  bool majorMilestone,
})> _kOrbitalRules = [
  (periodYears: 11.8622, fraction: 0.0, windowRadius: 0.95, prefix: 'Jupiter Return', badgeLabel: 'Jupiter Return', relatedSlug: 'kb://transits/jupiter-return', majorMilestone: true),
  (periodYears: 11.8622, fraction: 0.5, windowRadius: 0.55, prefix: 'Jupiter Opposition', badgeLabel: 'Jupiter Opp.', relatedSlug: 'kb://transits/jupiter-return', majorMilestone: false),
  (periodYears: 11.8622, fraction: 0.25, windowRadius: 0.50, prefix: 'Jupiter Opening Square', badgeLabel: 'Jupiter Square', relatedSlug: 'kb://bodies/jupiter', majorMilestone: false),
  (periodYears: 11.8622, fraction: 0.75, windowRadius: 0.50, prefix: 'Jupiter Closing Square', badgeLabel: 'Jupiter Square', relatedSlug: 'kb://bodies/jupiter', majorMilestone: false),
  (periodYears: 18.613, fraction: 0.0, windowRadius: 0.95, prefix: 'Lunar Nodal Return', badgeLabel: 'Nodal Return', relatedSlug: 'kb://transits/nodal-return', majorMilestone: true),
  (periodYears: 18.613, fraction: 0.5, windowRadius: 0.60, prefix: 'Inverse Nodal Return', badgeLabel: 'Inverse Nodes', relatedSlug: 'kb://transits/nodal-reversal', majorMilestone: true),
  (periodYears: 18.613, fraction: 0.25, windowRadius: 0.50, prefix: 'Nodal Bending / Square (1st Quarter)', badgeLabel: 'Nodal Square', relatedSlug: 'kb://bodies/lunar-nodes', majorMilestone: false),
  (periodYears: 18.613, fraction: 0.75, windowRadius: 0.50, prefix: 'Nodal Bending / Square (3rd Quarter)', badgeLabel: 'Nodal Square', relatedSlug: 'kb://bodies/lunar-nodes', majorMilestone: false),
  (periodYears: 27.32166, fraction: 0.0, windowRadius: 0.60, prefix: 'Progressed Moon Return', badgeLabel: 'Prog. Moon Return', relatedSlug: 'kb://bodies/moon', majorMilestone: true),
  (periodYears: 27.32166, fraction: 0.5, windowRadius: 0.55, prefix: 'Progressed Moon Opposition', badgeLabel: 'Prog. Moon Opp.', relatedSlug: 'kb://bodies/moon', majorMilestone: false),
  (periodYears: 27.32166, fraction: 0.25, windowRadius: 0.50, prefix: 'Progressed Moon Waxing Square', badgeLabel: 'Prog. Moon Sq.', relatedSlug: 'kb://bodies/moon', majorMilestone: false),
  (periodYears: 27.32166, fraction: 0.75, windowRadius: 0.50, prefix: 'Progressed Moon Waning Square', badgeLabel: 'Prog. Moon Sq.', relatedSlug: 'kb://bodies/moon', majorMilestone: false),
  (periodYears: 29.53059, fraction: 0.0, windowRadius: 0.55, prefix: 'Progressed Synodic Lunation Reset', badgeLabel: 'Prog. Lunation', relatedSlug: 'kb://lunations/new-moon', majorMilestone: true),
  (periodYears: 29.457, fraction: 0.0, windowRadius: 1.25, prefix: 'Saturn Return', badgeLabel: 'Saturn Return', relatedSlug: 'kb://transits/saturn-return', majorMilestone: true),
  (periodYears: 29.457, fraction: 0.5, windowRadius: 0.90, prefix: 'Saturn Opposition', badgeLabel: 'Saturn Opp.', relatedSlug: 'kb://transits/saturn-opposition', majorMilestone: true),
  (periodYears: 29.457, fraction: 0.25, windowRadius: 0.75, prefix: 'Saturn Opening Square', badgeLabel: 'Saturn Square', relatedSlug: 'kb://transits/saturn-square', majorMilestone: true),
  (periodYears: 29.457, fraction: 0.75, windowRadius: 0.75, prefix: 'Saturn Closing Square', badgeLabel: 'Saturn Square', relatedSlug: 'kb://transits/saturn-square', majorMilestone: true),
  (periodYears: 84.02, fraction: 0.25, windowRadius: 1.10, prefix: 'Uranus Opening Square', badgeLabel: 'Uranus Square', relatedSlug: 'kb://bodies/uranus', majorMilestone: true),
  (periodYears: 84.02, fraction: 1.0 / 3.0, windowRadius: 1.0, prefix: 'Uranus Opening Trine', badgeLabel: 'Uranus Trine', relatedSlug: 'kb://bodies/uranus', majorMilestone: false),
  (periodYears: 84.02, fraction: 0.5, windowRadius: 1.60, prefix: 'Uranus Opposition', badgeLabel: 'Uranus Opp.', relatedSlug: 'kb://transits/uranus-opposition', majorMilestone: true),
  (periodYears: 84.02, fraction: 2.0 / 3.0, windowRadius: 1.0, prefix: 'Uranus Closing Trine', badgeLabel: 'Uranus Trine', relatedSlug: 'kb://bodies/uranus', majorMilestone: false),
  (periodYears: 84.02, fraction: 0.75, windowRadius: 1.10, prefix: 'Uranus Closing Square', badgeLabel: 'Uranus Square', relatedSlug: 'kb://bodies/uranus', majorMilestone: true),
  (periodYears: 84.02, fraction: 0.0, windowRadius: 1.50, prefix: 'Uranus Return', badgeLabel: 'Uranus Return', relatedSlug: 'kb://bodies/uranus', majorMilestone: true),
  (periodYears: 164.79, fraction: 1.0 / 6.0, windowRadius: 1.0, prefix: 'Neptune Opening Sextile', badgeLabel: 'Neptune Sextile', relatedSlug: 'kb://bodies/neptune', majorMilestone: false),
  (periodYears: 164.79, fraction: 0.25, windowRadius: 1.50, prefix: 'Neptune Opening Square', badgeLabel: 'Neptune Square', relatedSlug: 'kb://bodies/neptune', majorMilestone: true),
  (periodYears: 164.79, fraction: 1.0 / 3.0, windowRadius: 1.50, prefix: 'Neptune Opening Trine', badgeLabel: 'Neptune Trine', relatedSlug: 'kb://bodies/neptune', majorMilestone: false),
  (periodYears: 164.79, fraction: 0.5, windowRadius: 1.80, prefix: 'Neptune Opposition', badgeLabel: 'Neptune Opp.', relatedSlug: 'kb://bodies/neptune', majorMilestone: true),
  (periodYears: 164.79, fraction: 2.0 / 3.0, windowRadius: 1.50, prefix: 'Neptune Closing Trine', badgeLabel: 'Neptune Trine', relatedSlug: 'kb://bodies/neptune', majorMilestone: false),
];

List<({String headline, String badge, String? relatedSlug, bool majorMilestone})>
    _collectAgeTransitHits(int age) {
  final hits = <({String headline, String badge, String? relatedSlug, bool majorMilestone})>[];
  final yrStart = age.toDouble();
  final yrEnd = (age + 1).toDouble();
  final yrMid = yrStart + 0.5;
  if (age == 0) {
    return const [
      (
        headline: 'Birth Epoch (Radix Solar Alignment — Year 1 begins)',
        badge: 'Birth Epoch',
        relatedSlug: 'kb://transits/solar-return',
        majorMilestone: true,
      ),
    ];
  }

  hits.add((
    headline: '${_ordinalEn(age)} Solar Return (birthday annual revolution)',
    badge: '${_ordinalEn(age)} Solar Return',
    relatedSlug: 'kb://transits/solar-return',
    majorMilestone: false,
  ));

  if (age % 8 == 0) {
    final p = age ~/ 8;
    hits.add((
      headline: '${_ordinalEn(p)} Venus Star-Point Return (${p}x 5-petal synodic pentagram)',
      badge: 'Venus Star Point',
      relatedSlug: 'kb://bodies/venus',
      majorMilestone: true,
    ));
  } else if (age % 4 == 0) {
    hits.add((
      headline: 'Venus 4-Year Synodic Half-Cycle (inverted inferior/superior phase)',
      badge: 'Venus Half-Cycle',
      relatedSlug: 'kb://bodies/venus',
      majorMilestone: false,
    ));
  }

  if (age % 19 == 0) {
    hits.add((
      headline: '${_ordinalEn(age ~/ 19)} Metonic Cycle (Moon phase & sign align closely with birthday)',
      badge: 'Metonic 19y',
      relatedSlug: 'kb://astronomy/syzygy',
      majorMilestone: true,
    ));
  }

  final marsKMin = (yrStart / 1.880815).floor().clamp(1, 200);
  for (var k = marsKMin; k <= marsKMin + 1; k++) {
    final target = k * 1.880815;
    if (target >= yrStart && target < yrEnd) {
      final birthdaySync = const {15, 17, 32, 47, 64, 79, 96, 111}.contains(age);
      hits.add((
        headline: birthdaySync
            ? '${_ordinalEn(k)} Mars Orbital Return + ~$age-Year Synodic-Solar Alignment (~${target.toStringAsFixed(1)}y)'
            : '${_ordinalEn(k)} Mars Orbital Return (~${target.toStringAsFixed(1)}y)',
        badge: birthdaySync ? 'Mars Synodic Return' : 'Mars Return',
        relatedSlug: 'kb://transits/mars-return',
        majorMilestone: birthdaySync,
      ));
      break;
    }
  }

  for (final rule in _kOrbitalRules) {
    final approxK = ((yrMid / rule.periodYears) - rule.fraction).round().clamp(0, 500);
    for (var k = (approxK > 0 ? approxK - 1 : 0); k <= approxK + 1; k++) {
      if (k == 0 && rule.fraction == 0.0) continue;
      final target = (k + rule.fraction) * rule.periodYears;
      if ((target - yrMid).abs() <= rule.windowRadius) {
        final passTag = (target >= yrStart && target < yrEnd)
            ? 'peak ~${target.toStringAsFixed(1)}y'
            : (target > yrMid
                ? 'approaching shadow; exact ~${target.toStringAsFixed(1)}y'
                : 'retrograde/integration pass; exact ~${target.toStringAsFixed(1)}y');
        final prefix = rule.fraction == 0.0
            ? '${_ordinalEn(k)} ${rule.prefix}'
            : (k > 0 && rule.periodYears < 50.0
                ? '${rule.prefix} (Cycle #${k + 1})'
                : rule.prefix);
        hits.add((
          headline: '$prefix ($passTag)',
          badge: rule.badgeLabel,
          relatedSlug: rule.relatedSlug,
          majorMilestone: rule.majorMilestone,
        ));
        break;
      }
    }
  }

  if ((age >= 49 && age <= 51) || (age >= 100 && age <= 102)) {
    final num = age < 75 ? '1st' : '2nd';
    hits.add((
      headline: '$num Chiron Return (eccentric ~50.4y Centaur corridor)',
      badge: 'Chiron Return',
      relatedSlug: 'kb://transits/chiron-return',
      majorMilestone: true,
    ));
  } else if (age >= 20 && age <= 25) {
    hits.add((
      headline: 'Chiron Opposition Corridor (~19–26y depending on elliptical perihelion cohort)',
      badge: 'Chiron Opp. Window',
      relatedSlug: 'kb://bodies/chiron',
      majorMilestone: false,
    ));
  }

  if (age >= 37 && age <= 43) {
    hits.add((
      headline: 'Pluto Square Nativity Corridor (~36–43y for late-20th-c. fast-perihelion cohorts; ~44–50y otherwise)',
      badge: 'Pluto Square Window',
      relatedSlug: 'kb://bodies/pluto',
      majorMilestone: true,
    ));
  }

  const solarArcs = <int, (String, bool)>{
    30: ('Semisextile (+1 Sign Arc)', true),
    45: ('Semisquare Arc', false),
    60: ('Sextile (+2 Signs Arc)', true),
    72: ('Quintile Arc', false),
    90: ('Square (+3 Signs Arc)', true),
    120: ('Trine (+4 Signs Arc)', false),
  };
  final sa = solarArcs[age];
  if (sa != null) {
    hits.add((
      headline: 'Solar Arc ~$age° ${sa.$1} (every natal planet & angle shifts +$age°)',
      badge: 'Solar Arc $age°',
      relatedSlug: null,
      majorMilestone: sa.$2,
    ));
  }
  return hits;
}

String _orbitalPhaseSummary(double age, double period) {
  final cycles = age / period;
  final deg = ((cycles - cycles.floorToDouble()) * 360.0) % 360.0;
  return '${cycles.toStringAsFixed(2)} orbits (${deg.toStringAsFixed(0)}° phase)';
}

List<Map<String, dynamic>>? _cachedFallbackYears;

List<Map<String, dynamic>> _fallbackYearOfLifeArticles() {
  if (_cachedFallbackYears != null) return _cachedFallbackYears!;
  final out = <Map<String, dynamic>>[];
  for (var age = 0; age <= kMaxYearOfLifeAge; age++) {
    final prof = _kProfectionHouses[age % 12];
    final profCycle = (age ~/ 12) + 1;
    final dayF = _computeFirdariaForYear(age, _kDiurnalFirdaria);
    final nightF = _computeFirdariaForYear(age, _kNocturnalFirdaria);
    final bonattiN = _computeFirdariaForYear(age, _kBonattiNocturnalFirdaria);
    final hits = _collectAgeTransitHits(age);
    final milestones = hits.where((h) => h.majorMilestone).map((h) => h.badge).toList();
    final subParts = <String>[
      '${prof.ordinal} House Profection',
      'Day: ${dayF.shortLabel}',
      'Night: ${nightF.shortLabel}',
      if (milestones.isNotEmpty) milestones.join(' • '),
    ];
    final ageF = age.toDouble();
    final saturnPhase = _orbitalPhaseSummary(ageF, 29.457);
    final jupiterPhase = _orbitalPhaseSummary(ageF, 11.8622);
    final nodePhase = _orbitalPhaseSummary(ageF, 18.613);
    final progMoonPhase = _orbitalPhaseSummary(ageF, 27.32166);
    final uranusArc = _orbitalPhaseSummary(ageF, 84.02);
    final neptuneArc = _orbitalPhaseSummary(ageF, 164.79);
    final joyNote = prof.joy != null
        ? ' Traditionally holds the Planetary Joy of ${prof.joy}.'
        : '';
    final bonattiNote = ((age % 75) >= 39 && dayF.cycle == nightF.cycle)
        ? ' (Bonatti nocturnal order places ${bonattiN.shortLabel} in ${_ordinalEn(age + 1)}).'
        : '';
    final activeLines = hits.map((h) => '• ${h.headline}').join('\n');
    final related = <String>[
      if (age > 0) 'kb://years/age-${age - 1}',
      if (age < kMaxYearOfLifeAge) 'kb://years/age-${age + 1}',
      'kb://traditions/annual-profections',
      'kb://traditions/firdaria-time-lords',
      'kb://traditions/sect-hairesis',
    ];
    for (final h in hits) {
      if (h.relatedSlug != null && !related.contains(h.relatedSlug)) {
        related.add(h.relatedSlug!);
      }
    }
    final keywords = <String>[
      'Age $age',
      '$age years old',
      'Year ${age + 1}',
      '${prof.ordinal} House Profection',
      'Profection',
      'Firdaria',
      dayF.major,
      nightF.major,
      for (final h in hits) h.badge,
    ];
    final slug = 'kb://years/age-$age';
    out.add({
      'slug': slug,
      'category': 'years_of_life',
      'title': 'Age $age — ${prof.ordinal} House Profection (${_ordinalEn(age + 1)} Year of Life)',
      'subtitle': subParts.join(' • '),
      'symbol': '$age',
      'astronomy':
          'At completed age $age (${_ordinalEn(age + 1)} Solar Year of Life), Earth has completed $age tropical revolutions (~${(ageF * 365.2422).toStringAsFixed(1)} days elapsed). Major cycles stand at: Saturn $saturnPhase, Jupiter $jupiterPhase, Lunar Nodes $nodePhase, Progressed Moon $progMoonPhase, Uranus $uranusArc, and Neptune $neptuneArc.\n\nActive Recurring Transits (Age $age–${age + 1}):\n$activeLines',
      'astrology':
          'Annual Profection: Completes age $age into the ${prof.ordinal} House — ${prof.greek} (${prof.angularity}).$joyNote Focus areas: ${prof.topics}. Identify the domicile ruler of your natal ${prof.ordinal} Whole-Sign House as Lord of the Year.\n\nFirdaria Chronokrator (Cycle #${dayF.cycle}):\n• Diurnal (Day Birth): ${dayF.detailLabel}\n• Nocturnal (Night Birth): ${nightF.detailLabel}$bonattiNote',
      'preparationNotes':
          '1. Locate the natal ${prof.ordinal} Whole-Sign House and its domicile ruler (Lord of the Year).\n2. Confirm Day vs. Night sect and inspect active Firdaria Lord(s) — Day: ${dayF.shortLabel}, Night: ${nightF.shortLabel}.\n3. Pull Solar Return #$age alongside active recurring transits.',
      'keywords': keywords,
      'relatedSlugs': related,
      'scienceFacts': [
        {'label': 'Annual Profection', 'value': '${prof.ordinal} House (Cycle #$profCycle, ${prof.angularity})'},
        {'label': 'Day Chart Firdaria', 'value': '${dayF.detailLabel} (Cycle #${dayF.cycle})'},
        {'label': 'Night Chart Firdaria', 'value': '${nightF.detailLabel} (Cycle #${nightF.cycle})'},
        {'label': 'Active Major Transits', 'value': hits.map((h) => h.badge).take(5).join(', ')},
        {'label': 'Saturn Orbital Phase', 'value': saturnPhase},
        {'label': 'Jupiter Orbital Phase', 'value': jupiterPhase},
        {'label': 'Lunar Nodal Phase', 'value': nodePhase},
        {'label': 'Progressed Moon Phase', 'value': progMoonPhase},
        {'label': 'Uranus / Neptune Arc', 'value': '♅ $uranusArc • ♆ $neptuneArc'},
      ],
      'sources': const [
        'Vettius Valens — Anthologies (Annual Profections, House = Age mod 12 + 1)',
        'Abu Ma\'shar / Al-Biruni — Kitab al-Tafhim (75-Year Firdaria)',
        'JPL Planetary Mean Orbital Periods (DE441 Reference Constants)',
      ],
      'deepLinkUri': 'parabola://v1/knowledge/years/age-$age',
      'traditions': const ['hellenistic', 'medieval', 'modern', 'vedic', 'astronomy'],
      'factoids': [
        {
          'id': 'builtin_hellenistic_age_${age}_prof',
          'tradition': 'hellenistic',
          'term': '${prof.ordinal} House Annual Profection',
          'text': '${prof.greek} — ${prof.angularity} (Cycle #$profCycle).$joyNote Topics: ${prof.topics}.',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_medieval_age_${age}_fird',
          'tradition': 'medieval',
          'term': 'Firdaria (Day: ${dayF.shortLabel} | Night: ${nightF.shortLabel})',
          'text':
              'Diurnal: ${dayF.detailLabel}. Nocturnal (Abu Ma\'shar / Al-Biruni): ${nightF.detailLabel}.${(age % 75) >= 39 ? ' Bonatti nocturnal variant: ${bonattiN.detailLabel}.' : ''}',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_modern_age_${age}_transits',
          'tradition': 'modern',
          'term': 'Recurring Age $age Transits & Progressions',
          'text': hits.map((h) => h.headline).join('; '),
          'isUserContributed': false,
        },
        {
          'id': 'builtin_vedic_age_${age}_jyotish',
          'tradition': 'vedic',
          'term': 'Tajika Varshaphala Muntha (${prof.ordinal} Bhava) & Shani/Guru Cycles',
          'text':
              'In Tajika Varshaphala annual horoscopy, the natal Muntha advances to the ${prof.ordinal} House from natal Lagna (${_ordinalEn(age + 1)} of 120-yr Paramayus Vimshottari span).',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_astronomy_age_${age}_astro',
          'tradition': 'astronomy',
          'term': 'Orbital Mechanics at $age Tropical Years',
          'text':
              'Saturn: $saturnPhase | Jupiter: $jupiterPhase | Lunar Nodes: $nodePhase | Uranus: $uranusArc.',
          'isUserContributed': false,
        },
      ],
      'isUserContributed': false,
    });
  }
  _cachedFallbackYears = out;
  return out;
}

List<Map<String, dynamic>>? _cachedFallbackSabians;

List<Map<String, dynamic>> _fallbackSabianArticles() {
  if (_cachedFallbackSabians != null) return _cachedFallbackSabians!;
  final out = <Map<String, dynamic>>[];
  for (var idx0 = 0; idx0 < 360; idx0++) {
    final s = _fallbackSabianSummary(idx0);
    final index = s['index'] as int;
    final prevIdx = index == 1 ? 360 : index - 1;
    final nextIdx = index == 360 ? 1 : index + 1;
    final deg = s['degree'] as int;
    final sign = s['sign'] as String;
    final spanText =
        '${deg - 1}°00′–${deg - 1}°59′59″ $sign (Absolute ecliptic longitude $idx0°–$index°, Degree $index/360 in ${s['quarter']})';
    out.add({
      'slug': s['slug'],
      'category': 'sabian_symbols',
      'title': '${s['label']} — ${s['imageTitle']}',
      'subtitle':
          '${s['keyword']} • Polarity: ${s['polarityLabel']} • Decan ${s['decan']} (${s['chaldeanFaceRuler']})',
      'symbol': '$deg°${s['signGlyph']}',
      'astronomy':
          'Symbolic Vignette: “${s['imageTitle']}” (Keynote: ${s['keyword']}).\n\nEcliptic Span: $spanText.',
      'astrology':
          '${s['interpretation']}\n\nBalanced Expression: ${s['constructive']}.\n\nShadow / Overextension: ${s['shadow']}.',
      'preparationNotes':
          'Compare ${s['label']} alongside its 180° opposite polarity ${s['polarityLabel']}.',
      'keywords': [
        'Sabian Symbol',
        sign,
        s['label'],
        s['keyword'],
        s['polarityLabel'],
      ],
      'relatedSlugs': [
        sabianSlugForIndex(prevIdx),
        sabianSlugForIndex(nextIdx),
        s['polaritySlug'],
        'kb://traditions/sabian-symbols',
        'kb://traditions/decans-faces',
      ],
      'imageAsset': s['imageAsset'],
      'nasaId': 'PD-1824 • Urania\'s Mirror ($sign)',
      'nasaCredit': s['imageCredit'],
      'nasaUrl': s['imageSourceUrl'],
      'scienceFacts': [
        {
          'label': 'Ecliptic Span',
          'value': '${deg - 1}°00′–${deg - 1}°59′59″ $sign ($idx0°–$index° abs)',
        },
        {'label': 'Degree Index', 'value': '$index / 360'},
        {'label': 'Opposite Polarity', 'value': s['polarityLabel']},
        {'label': 'Hemicycle', 'value': s['hemicycle']},
        {'label': 'Quarter', 'value': s['quarter']},
        {
          'label': 'Decan & Face Ruler',
          'value': 'Decan ${s['decan']} (${s['chaldeanFaceRuler']})',
        },
      ],
      'sources': [
        '1925 San Diego Sabian Taxonomy (Jones & Wheeler) — Original PARABOLA Synthesis',
        s['imageCredit'],
      ],
      'deepLinkUri':
          'parabola://v1/knowledge/${(s['slug'] as String).replaceFirst('kb://', '')}',
      'traditions': const ['modern', 'astronomy'],
      'factoids': [
        {
          'id': 'builtin_modern_sab_${index}_key',
          'tradition': 'modern',
          'term': '${s['keyword']} • ${s['polarityLabel']}',
          'text': s['interpretation'],
          'isUserContributed': false,
        },
      ],
      'isUserContributed': false,
    });
  }
  _cachedFallbackSabians = out;
  return out;
}

String _canonicalSlug(String slugOrUri) {
  final ageMatch = parseYearOfLifeAge(slugOrUri);
  if (ageMatch != null) return 'kb://years/age-$ageMatch';
  final sabMatch = parseSabianSlugIndex(slugOrUri);
  if (sabMatch != null) return sabianSlugForIndex(sabMatch);
  final signMatch = parseSignSlugIndex(slugOrUri);
  if (signMatch != null) return signSlugForIndex(signMatch);
  final decMatch = parseDecanSlugIndex(slugOrUri);
  if (decMatch != null) {
    return decanSlugFor(decMatch ~/ 3, (decMatch % 3) + 1);
  }
  final nakMatch = parseNakshatraSlugIndex(slugOrUri);
  if (nakMatch != null) return nakshatraSlugForIndex(nakMatch);
  final houseMatch = parseHouseSlugIndex(slugOrUri);
  if (houseMatch != null) return houseSlugForIndex(houseMatch);
  var cleaned = slugOrUri
      .trim()
      .split('?')
      .first
      .replaceFirst('parabola://v1/knowledge/', 'kb://')
      .replaceFirst('parabola://knowledge/', 'kb://');
  if (!cleaned.startsWith('kb://')) cleaned = 'kb://$cleaned';
  if (cleaned.startsWith('kb://planetarium/bodies/')) {
    return 'kb://bodies/${cleaned.substring('kb://planetarium/bodies/'.length)}';
  }
  if (cleaned.startsWith('kb://planetarium/stars/')) {
    return 'kb://astronomy/fixed-stars-and-proper-motion';
  }
  return cleaned;
}

Map<String, dynamic>? resolveKnowledgeArticle(String slugOrUri) {
  final canonical = _canonicalSlug(slugOrUri);
  final lang = AppThemeController.instance.activeLanguageCode;
  final parsedAge = parseYearOfLifeAge(canonical);
  final parsedSab = parseSabianSlugIndex(canonical);
  final parsedSign = parseSignSlugIndex(canonical);
  final parsedDecan = parseDecanSlugIndex(canonical);
  final parsedNak = parseNakshatraSlugIndex(canonical);
  final parsedHouse = parseHouseSlugIndex(canonical);
  if (ParabolaBridge.isAvailable) {
    final art = parsedAge != null
        ? ParabolaBridge().getYearOfLife(parsedAge)
        : ParabolaBridge().getKnowledgeArticle(canonical, lang: lang);
    if (art != null) return KbLocalizer.localizeArticle(art, lang);
  }
  for (final item in _fallbackUserArticles) {
    if (item['slug'] == canonical || item['slug'] == slugOrUri) {
      return KbLocalizer.localizeArticle(_hydrateFallbackArticle(item), lang);
    }
  }
  for (final item in _kFallbackArticles) {
    if (item['slug'] == canonical || item['slug'] == slugOrUri) {
      return KbLocalizer.localizeArticle(_hydrateFallbackArticle(item), lang);
    }
  }
  if (parsedAge != null) {
    return KbLocalizer.localizeArticle(
      _hydrateFallbackArticle(_fallbackYearOfLifeArticles()[parsedAge]),
      lang,
    );
  }
  if (parsedSab != null) {
    return KbLocalizer.localizeArticle(
      _hydrateFallbackArticle(_fallbackSabianArticles()[parsedSab - 1]),
      lang,
    );
  }
  if (parsedSign != null) {
    return KbLocalizer.localizeArticle(
      _hydrateFallbackArticle(fallbackSignArticles()[parsedSign]),
      lang,
    );
  }
  if (parsedDecan != null) {
    return KbLocalizer.localizeArticle(
      _hydrateFallbackArticle(fallbackDecanArticles()[parsedDecan]),
      lang,
    );
  }
  if (parsedNak != null) {
    return KbLocalizer.localizeArticle(
      _hydrateFallbackArticle(fallbackNakshatraArticles()[parsedNak]),
      lang,
    );
  }
  if (parsedHouse != null) {
    return KbLocalizer.localizeArticle(
      _hydrateFallbackArticle(fallbackHouseArticles()[parsedHouse]),
      lang,
    );
  }
  return KbLocalizer.localizeArticle(
    _hydrateFallbackArticle(_kFallbackArticles.first),
    lang,
  );
}

List<Map<String, dynamic>> resolveKnowledgeCatalog({
  String? category,
  String? search,
  String? tag,
  List<String>? explicitLenses,
}) {
  final ctrl = AppThemeController.instance;
  final lang = ctrl.activeLanguageCode;
  final lensCfg = ctrl.knowledgeLenses;
  final lensesFilter =
      explicitLenses ?? (lensCfg.showAllLenses ? null : lensCfg.enabledLenses);

  if (ParabolaBridge.isAvailable) {
    final items = ParabolaBridge().listKnowledgeArticles(
      category: category,
      search: search,
      lenses: lensesFilter,
      tag: tag,
      lang: lang,
    );
    if (items.isNotEmpty ||
        lensesFilter != null ||
        (tag != null && tag.trim().isNotEmpty) ||
        (search != null && search.trim().isNotEmpty)) {
      return items.map((e) => KbLocalizer.localizeArticle(e, lang)).toList();
    }
  }

  final combined = <Map<String, dynamic>>[
    ..._fallbackUserArticles.reversed.map(_hydrateFallbackArticle),
    ..._kFallbackArticles.map(_hydrateFallbackArticle),
    ...fallbackSignArticles().map(_hydrateFallbackArticle),
    ...fallbackDecanArticles().map(_hydrateFallbackArticle),
    ...fallbackNakshatraArticles().map(_hydrateFallbackArticle),
    ...fallbackHouseArticles().map(_hydrateFallbackArticle),
    ..._fallbackYearOfLifeArticles().map(_hydrateFallbackArticle),
    ..._fallbackSabianArticles().map(_hydrateFallbackArticle),
  ];
  final lensSet = lensesFilter?.map((e) => e.trim().toLowerCase()).toSet();

  final filtered = <Map<String, dynamic>>[];
  for (final rawItem in combined) {
    if (category != null &&
        category != 'all' &&
        rawItem['category'] != category) {
      continue;
    }
    if (lensSet != null) {
      if (lensSet.isEmpty) continue;
      final trads = ((rawItem['traditions'] as List?) ?? const [])
          .map((e) => e.toString().toLowerCase());
      final facs = asMapList(rawItem['factoids'])
          .map((f) => ((f['tradition'] as String?) ?? '').toLowerCase());
      if (!trads.any(lensSet.contains) && !facs.any(lensSet.contains)) {
        continue;
      }
    }
    if (tag != null && tag.trim().isNotEmpty) {
      final tg = tag.trim().toLowerCase();
      final kws = ((rawItem['keywords'] as List?) ?? const [])
          .map((e) => e.toString().toLowerCase());
      final utags = ((rawItem['userTags'] as List?) ?? const [])
          .map((e) => e.toString().toLowerCase());
      if (!kws.contains(tg) && !utags.contains(tg)) {
        continue;
      }
    }
    final locItem = KbLocalizer.localizeArticle(rawItem, lang);
    if (search != null && search.trim().isNotEmpty) {
      final q = search.trim().toLowerCase();
      final hit = locItem.values.join(' ').toLowerCase().contains(q) ||
          rawItem.values.join(' ').toLowerCase().contains(q);
      if (!hit) continue;
    }
    filtered.add(locItem);
  }
  return filtered;
}

Map<String, dynamic>? saveUserKnowledgeArticle(Map<String, dynamic> input) {
  if (ParabolaBridge.isAvailable) {
    try {
      final saved = ParabolaBridge().upsertUserKnowledgeArticle(input);
      if (saved != null) {
        AppThemeController.instance.bumpKnowledgeRevision();
        return saved;
      }
    } catch (_) {
      rethrow;
    }
  }
  final title = ((input['title'] as String?) ?? '').trim();
  final body = ((input['body'] as String?) ?? '').trim();
  if (title.isEmpty || body.isEmpty) {
    throw StateError('Title and notes body are required.');
  }
  var slug = ((input['slug'] as String?) ?? '').trim();
  if (slug.isEmpty) {
    final tail = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    slug = 'kb://user/${tail.isEmpty ? 'note' : tail}';
  }
  final traditions = ((input['traditions'] as List?) ?? const [])
      .map((e) => e.toString().trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();
  if (traditions.isEmpty) traditions.add('personal');
  final tags = ((input['tags'] as List?) ?? const [])
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final created = <String, dynamic>{
    'slug': slug,
    'category': ((input['category'] as String?) ?? 'user_notes').trim(),
    'title': title,
    'subtitle': ((input['subtitle'] as String?) ?? '').trim(),
    'symbol': ((input['symbol'] as String?) ?? '✎').trim().isEmpty
        ? '✎'
        : ((input['symbol'] as String?) ?? '✎').trim(),
    'astronomy': body,
    'astrology': '',
    'preparationNotes': ((input['notes'] as String?) ?? '').trim(),
    'keywords': tags,
    'userTags': tags,
    'traditions': traditions,
    'relatedSlugs': ((input['relatedSlugs'] as List?) ?? const []),
    'factoids': const <Map<String, dynamic>>[],
    'sources': const ['User-Contributed PARABOLA Vault Entry'],
    'deepLinkUri': 'parabola://v1/knowledge/${slug.replaceFirst('kb://', '')}',
    'isUserContributed': true,
  };
  final idx = _fallbackUserArticles.indexWhere((a) => a['slug'] == slug);
  if (idx >= 0) {
    created['factoids'] = _fallbackUserArticles[idx]['factoids'] ?? const [];
    _fallbackUserArticles[idx] = created;
  } else {
    _fallbackUserArticles.add(created);
  }
  AppThemeController.instance.bumpKnowledgeRevision();
  return _hydrateFallbackArticle(created);
}

bool removeUserKnowledgeArticle(String slug) {
  if (ParabolaBridge.isAvailable) {
    final ok = ParabolaBridge().deleteUserKnowledgeArticle(slug);
    AppThemeController.instance.bumpKnowledgeRevision();
    return ok;
  }
  final before = _fallbackUserArticles.length;
  _fallbackUserArticles.removeWhere((a) => a['slug'] == slug);
  _fallbackAttachedFactoids.remove(slug);
  AppThemeController.instance.bumpKnowledgeRevision();
  return _fallbackUserArticles.length < before;
}

Map<String, dynamic>? saveAttachedKnowledgeFactoid({
  required String slug,
  required Map<String, dynamic> factoid,
}) {
  if (ParabolaBridge.isAvailable) {
    final updated =
        ParabolaBridge().addKnowledgeFactoid(slug: slug, factoid: factoid);
    if (updated != null) {
      AppThemeController.instance.bumpKnowledgeRevision();
      return updated;
    }
  }
  final canonical = _canonicalSlug(slug);
  final trad = ((factoid['tradition'] as String?) ?? 'personal')
      .trim()
      .toLowerCase();
  final fid = (factoid['id'] as String?) ??
      'uf_fb_${DateTime.now().microsecondsSinceEpoch}';
  final entry = <String, dynamic>{
    'id': fid,
    'tradition': trad.isEmpty ? 'personal' : trad,
    'term': ((factoid['term'] as String?) ?? '').trim(),
    'text': ((factoid['text'] as String?) ?? '').trim(),
    'tags': ((factoid['tags'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
    'isUserContributed': true,
  };
  final userIdx = _fallbackUserArticles.indexWhere((a) => a['slug'] == canonical);
  if (userIdx >= 0) {
    final existing = List<Map<String, dynamic>>.from(
        (_fallbackUserArticles[userIdx]['factoids'] as List?) ?? const []);
    existing.add(entry);
    _fallbackUserArticles[userIdx]['factoids'] = existing;
  } else {
    final list = _fallbackAttachedFactoids.putIfAbsent(canonical, () => []);
    list.add(entry);
  }
  AppThemeController.instance.bumpKnowledgeRevision();
  return resolveKnowledgeArticle(canonical);
}

Map<String, dynamic>? removeAttachedKnowledgeFactoid({
  required String slug,
  required String factoidId,
}) {
  if (ParabolaBridge.isAvailable) {
    final updated = ParabolaBridge()
        .deleteKnowledgeFactoid(slug: slug, factoidId: factoidId);
    if (updated != null) {
      AppThemeController.instance.bumpKnowledgeRevision();
      return updated;
    }
  }
  final canonical = _canonicalSlug(slug);
  _fallbackAttachedFactoids[canonical]
      ?.removeWhere((f) => f['id'] == factoidId);
  for (final u in _fallbackUserArticles) {
    if (u['slug'] == canonical && u['factoids'] is List) {
      (u['factoids'] as List).removeWhere((f) => f is Map && f['id'] == factoidId);
    }
  }
  AppThemeController.instance.bumpKnowledgeRevision();
  return resolveKnowledgeArticle(canonical);
}

List<Map<String, dynamic>> resolveLibraryBooks() {
  if (ParabolaBridge.isAvailable) {
    try {
      final items = ParabolaBridge().listLibraryBooks();
      if (items.isNotEmpty) return items;
    } catch (_) {}
  }
  return _kFallbackBooks;
}

Future<void> showKnowledgebaseArticleSheet(
  BuildContext context, {
  required String slug,
  void Function(String presetKey)? onLoadPreset,
}) async {
  final article = resolveKnowledgeArticle(slug);
  if (article == null) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _KnowledgeArticleModal(
      initialArticle: article,
      onLoadPreset: onLoadPreset,
    ),
  );
}

class TraditionLensBadge extends StatelessWidget {
  final String tradition;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double fontSize;
  final bool outlined;

  const TraditionLensBadge({
    super.key,
    required this.tradition,
    this.padding = const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    this.borderRadius = 7,
    this.fontSize = 10,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = colorForTraditionLens(tradition);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: outlined ? 0.14 : 0.18),
        borderRadius: BorderRadius.circular(borderRadius),
        border: outlined
            ? Border.all(color: accent.withValues(alpha: 0.42))
            : null,
      ),
      child: Text(
        labelForTraditionLens(tradition),
        style: TextStyle(
          color: accent,
          fontSize: fontSize,
          fontWeight: outlined ? FontWeight.w700 : FontWeight.w800,
        ),
      ),
    );
  }
}

class KnowledgeFactoidCard extends StatelessWidget {
  final Map<String, dynamic> factoid;
  final bool compact;
  final VoidCallback? onDelete;

  const KnowledgeFactoidCard({
    super.key,
    required this.factoid,
    this.compact = false,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final trad = (factoid['tradition'] as String?) ?? 'astronomy';
    final fid = (factoid['id'] as String?) ?? '';
    final term = ((factoid['term'] as String?) ?? '').trim();
    final text = (factoid['text'] as String?) ?? '';
    final fTags = ((factoid['tags'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final accent = colorForTraditionLens(trad);

    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: compact ? 6 : 7),
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 9, vertical: 7)
          : const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: compact ? 0.09 : 0.08),
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
        border: Border.all(
          color: accent.withValues(alpha: compact ? 0.32 : 0.36),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: compact ? 6 : 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TraditionLensBadge(
                      tradition: trad,
                      padding: compact
                          ? const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5)
                          : const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                      borderRadius: compact ? 6 : 7,
                      fontSize: compact ? 9.5 : 10,
                    ),
                    if (term.isNotEmpty)
                      Text(
                        term,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: compact ? 11.5 : 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              if (onDelete != null && fid.isNotEmpty)
                IconButton(
                  key: Key('kb_delete_factoid_$fid'),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.padded,
                    minimumSize: const Size.square(36),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(PIcons.delete_outline_rounded,
                      size: 16, color: AppTheme.error),
                  tooltip: 'Remove Contributed Factoid',
                  onPressed: onDelete,
                ),
            ],
          ),
          SizedBox(height: compact ? 3 : 4),
          Text(
            text,
            style: TextStyle(
              color: compact ? AppTheme.textMuted : AppTheme.text,
              fontSize: compact ? 11.5 : 12.5,
              height: compact ? 1.35 : 1.4,
            ),
          ),
          if (!compact && fTags.isNotEmpty) ...[
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: fTags
                  .map(
                    (tg) => Text(
                      '#$tg',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _KnowledgeArticleModal extends StatefulWidget {
  final Map<String, dynamic> initialArticle;
  final void Function(String presetKey)? onLoadPreset;

  const _KnowledgeArticleModal({
    required this.initialArticle,
    this.onLoadPreset,
  });

  @override
  State<_KnowledgeArticleModal> createState() => _KnowledgeArticleModalState();
}

class _KnowledgeArticleModalState extends State<_KnowledgeArticleModal> {
  late Map<String, dynamic> _article;
  ScrollController? _sheetScrollCtrl;

  @override
  void initState() {
    super.initState();
    _article = widget.initialArticle;
  }

  void _openRelated(String slug) {
    final next = resolveKnowledgeArticle(slug);
    if (next != null) {
      setState(() => _article = next);
      final ctrl = _sheetScrollCtrl;
      if (ctrl != null && ctrl.hasClients && ctrl.offset > 0) {
        ctrl.jumpTo(0);
      }
    }
  }

  Widget _buildArticleStepBar(
    List<({Key key, String label, String? slug})> items,
  ) {
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton(
                key: items[i].key,
                style: style,
                onPressed: items[i].slug == null
                    ? null
                    : () => _openRelated(items[i].slug!),
                child: Text(
                  items[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openFullscreenImage(
    String assetPath,
    String title,
    String? credit, {
    bool isNasaImage = true,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 5.0,
                child: Image.asset(
                  assetPath,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(PIcons.public_rounded,
                        size: 72, color: AppTheme.secondary),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            if (credit != null && credit.isNotEmpty)
                              Text(
                                isNasaImage
                                    ? 'Full-HD 1920×1080 • $credit'
                                    : 'Public Domain Plate • $credit',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleAvatar(
                      backgroundColor: Colors.black.withValues(alpha: 0.72),
                      child: IconButton(
                        tooltip: 'Close Fullscreen',
                        icon: const Icon(PIcons.close, color: Colors.white),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final slug = (_article['slug'] as String?) ?? '';
        final art =
            (slug.isNotEmpty ? resolveKnowledgeArticle(slug) : null) ?? _article;
        final keywords = ((art['keywords'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final traditions = ((art['traditions'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final userTags = ((art['userTags'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final allFactoids = asMapList(art['factoids']);
        final lensCfg = AppThemeController.instance.knowledgeLenses;
        final visibleFactoids = allFactoids.where((f) {
          final tr = (f['tradition'] as String?) ?? 'astronomy';
          return lensCfg.isLensActive(tr);
        }).toList();
        final related = ((art['relatedSlugs'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final sources = ((art['sources'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final scienceFacts = asMapList(art['scienceFacts']);
        final presetKey = art['presetQueryKey'] as String?;
        final imageAsset = art['imageAsset'] as String?;
        final nasaId = art['nasaId'] as String?;
        final nasaCredit = art['nasaCredit'] as String?;
        final nasaUrl = art['nasaUrl'] as String?;
        final astrologyText = ((art['astrology'] as String?) ?? '').trim();
        final prepNotes = ((art['preparationNotes'] as String?) ?? '').trim();
        final isUser = art['isUserContributed'] == true;
        final yearAge = parseYearOfLifeAge(slug);
        final isYearArticle = art['category'] == 'years_of_life';
        final sabianIdx = parseSabianSlugIndex(slug);
        final isSabianArticle = art['category'] == 'sabian_symbols';
        final signIdx = parseSignSlugIndex(slug);
        final isSignArticle = art['category'] == 'signs';
        final decIdx = parseDecanSlugIndex(slug);
        final isDecanArticle = art['category'] == 'decans';
        final nakIdx = parseNakshatraSlugIndex(slug);
        final isNakArticle = art['category'] == 'nakshatras';
        final houseIdx = parseHouseSlugIndex(slug);
        final isHouseArticle = art['category'] == 'houses';
        final isNasaImage = (imageAsset?.contains('/nasa/') ?? false) ||
            (nasaCredit?.contains('NASA') ?? false);

        return DraggableScrollableSheet(
          key: const Key('knowledge_article_modal'),
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.48,
          maxChildSize: 0.95,
          builder: (_, controller) {
            _sheetScrollCtrl = controller;
            return ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (imageAsset != null && imageAsset.isNotEmpty) ...[
            GestureDetector(
              key: const Key('kb_hero_image_tap'),
              onTap: () => _openFullscreenImage(
                imageAsset,
                (art['title'] as String?) ??
                    (isNasaImage ? 'NASA Imagery' : 'Public Domain Plate'),
                nasaCredit,
                isNasaImage: isNasaImage,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(color: const Color(0xFF06080F)),
                      Image.asset(
                        imageAsset,
                        fit: BoxFit.cover,
                        semanticLabel: isNasaImage
                            ? 'NASA Public Domain photography: ${art['title']} (${nasaId ?? 'NASA'})'
                            : 'Public Domain illustration: ${art['title']} (${nasaId ?? 'Archive'})',
                        errorBuilder: (_, _, _) => Center(
                          child: Icon(
                            PIcons.public_rounded,
                            size: 56,
                            color: AppTheme.secondary.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.82),
                              ],
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${nasaId != null ? '$nasaId • ' : ''}${nasaCredit ?? 'NASA Public Domain'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const Icon(
                                PIcons.zoom_in_rounded,
                                color: Colors.white70,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: AppTheme.primary.withValues(alpha: 0.4)),
                ),
                child: nakIdx != null
                    ? NakshatraPictogramIcon(
                        index: nakIdx,
                        size: 24,
                        color: AppTheme.secondary,
                      )
                    : Text(
                        (art['symbol'] as String?) ?? '◈',
                        style: TextStyle(
                          fontFamily: (isYearArticle ||
                                  isSabianArticle ||
                                  isHouseArticle)
                              ? null
                              : 'AstroSymbols',
                          fontWeight: (isYearArticle ||
                                  isSabianArticle ||
                                  isHouseArticle)
                              ? FontWeight.w800
                              : null,
                          fontSize: isYearArticle
                              ? 17
                              : ((isSabianArticle || isHouseArticle) ? 15 : 18),
                          color: AppTheme.secondary,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (art['title'] as String?) ?? 'Knowledgebase',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (((art['subtitle'] as String?) ?? '').isNotEmpty)
                      Text(
                        (art['subtitle'] as String?) ?? '',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              const LanguageQuickToggleButton(),
              if (isUser) ...[
                IconButton(
                  key: const Key('kb_edit_user_article_btn'),
                  tooltip: 'Edit Entry',
                  icon: Icon(PIcons.edit_outlined,
                      size: 19, color: AppTheme.primary),
                  onPressed: () async {
                    final edited = await showKnowledgeEntryEditorSheet(
                      context,
                      existingArticle: art,
                    );
                    if (edited != null && mounted) {
                      setState(() => _article = edited);
                    }
                  },
                ),
                IconButton(
                  key: const Key('kb_delete_user_article_btn'),
                  tooltip: 'Delete Entry',
                  icon: Icon(PIcons.delete_outline_rounded,
                      size: 19, color: AppTheme.error),
                  onPressed: () async {
                    final confirmed = await confirmDestructiveAction(
                      context,
                      title: 'Delete Knowledgebase Entry?',
                      message:
                          'Delete "${art['title']}" from your personal Knowledgebase?',
                      confirmLabel: 'Delete Entry',
                      isPermanent: true,
                    );
                    if (!confirmed || !context.mounted) return;
                    removeUserKnowledgeArticle(slug);
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Deleted "${art['title']}"')),
                    );
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SelectableText(
                '${art['slug']}  •  ${art['deepLinkUri']}',
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                ),
              ),
              if (nasaUrl != null && nasaUrl.isNotEmpty)
                ActionChip(
                  key: const Key('kb_nasa_external_link_btn'),
                  avatar: Icon(PIcons.open_in_new_rounded,
                      size: 13, color: AppTheme.primary),
                  label: Text(
                    isNasaImage ? 'NASA Portal' : 'Source Plate',
                    style: const TextStyle(fontSize: 11),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      ParabolaPlatformService.instance.openExternalUrl(nasaUrl),
                ),
            ],
          ),
          if (traditions.isNotEmpty || isUser || userTags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (isUser)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.gold.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: AppTheme.gold.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      'MY CONTRIBUTION',
                      style: TextStyle(
                        color: AppTheme.gold,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                for (final t in traditions)
                  TraditionLensBadge(
                    tradition: t,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    borderRadius: 8,
                    fontSize: 10.5,
                    outlined: true,
                  ),
                for (final tag in userTags)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceHighlight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Text(
                      '#$tag',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (yearAge != null)
            _buildArticleStepBar([
              (
                key: const Key('kb_year_prev_btn'),
                label: yearAge > 0 ? '‹ Age ${yearAge - 1}' : '‹ Birth (0)',
                slug: yearAge > 0 ? 'kb://years/age-${yearAge - 1}' : null,
              ),
              (
                key: const Key('kb_year_next_btn'),
                label: yearAge < kMaxYearOfLifeAge
                    ? 'Age ${yearAge + 1} ›'
                    : 'Age $kMaxYearOfLifeAge ›',
                slug: yearAge < kMaxYearOfLifeAge
                    ? 'kb://years/age-${yearAge + 1}'
                    : null,
              ),
            ]),
          if (sabianIdx != null)
            _buildArticleStepBar([
              (
                key: const Key('kb_sabian_prev_btn'),
                label:
                    '‹ ${sabianShortButtonLabel(sabianIdx == 1 ? 360 : sabianIdx - 1)}',
                slug:
                    sabianSlugForIndex(sabianIdx == 1 ? 360 : sabianIdx - 1),
              ),
              (
                key: const Key('kb_sabian_polarity_btn'),
                label:
                    '☍ ${sabianShortButtonLabel(((sabianIdx - 1 + 180) % 360) + 1)}',
                slug:
                    sabianSlugForIndex(((sabianIdx - 1 + 180) % 360) + 1),
              ),
              (
                key: const Key('kb_sabian_next_btn'),
                label:
                    '${sabianShortButtonLabel(sabianIdx == 360 ? 1 : sabianIdx + 1)} ›',
                slug:
                    sabianSlugForIndex(sabianIdx == 360 ? 1 : sabianIdx + 1),
              ),
            ]),
          if (signIdx != null) ...[
            () {
              final p = kZodiacSignKbCatalog[(signIdx + 11) % 12];
              final o = kZodiacSignKbCatalog[(signIdx + 6) % 12];
              final n = kZodiacSignKbCatalog[(signIdx + 1) % 12];
              return _buildArticleStepBar([
                (
                  key: const Key('kb_sign_prev_btn'),
                  label: '‹ ${p.glyph} ${p.name}',
                  slug: signSlugForIndex((signIdx + 11) % 12),
                ),
                (
                  key: const Key('kb_sign_opposite_btn'),
                  label: '☍ ${o.glyph} ${o.name}',
                  slug: signSlugForIndex((signIdx + 6) % 12),
                ),
                (
                  key: const Key('kb_sign_next_btn'),
                  label: '${n.glyph} ${n.name} ›',
                  slug: signSlugForIndex((signIdx + 1) % 12),
                ),
              ]);
            }(),
          ],
          if (decIdx != null) ...[
            () {
              final prevIdx = decIdx == 0 ? 35 : decIdx - 1;
              final nextIdx = decIdx == 35 ? 0 : decIdx + 1;
              final pSignIdx = decIdx ~/ 3;
              final pSign = kZodiacSignKbCatalog[pSignIdx];
              final prevSign = kZodiacSignKbCatalog[prevIdx ~/ 3];
              final nextSign = kZodiacSignKbCatalog[nextIdx ~/ 3];
              return _buildArticleStepBar([
                (
                  key: const Key('kb_decan_prev_btn'),
                  label: '‹ ${prevSign.glyph} D${(prevIdx % 3) + 1}',
                  slug: decanSlugFor(prevIdx ~/ 3, (prevIdx % 3) + 1),
                ),
                (
                  key: const Key('kb_decan_sign_btn'),
                  label: '${pSign.glyph} ${pSign.name}',
                  slug: signSlugForIndex(pSignIdx),
                ),
                (
                  key: const Key('kb_decan_next_btn'),
                  label: '${nextSign.glyph} D${(nextIdx % 3) + 1} ›',
                  slug: decanSlugFor(nextIdx ~/ 3, (nextIdx % 3) + 1),
                ),
              ]);
            }(),
          ],
          if (nakIdx != null) ...[
            () {
              final prevIdx = (nakIdx + 26) % 27;
              final nextIdx = (nakIdx + 1) % 27;
              return _buildArticleStepBar([
                (
                  key: const Key('kb_nak_prev_btn'),
                  label: '‹ ${kNakshatraKbCatalog[prevIdx].name}',
                  slug: nakshatraSlugForIndex(prevIdx),
                ),
                (
                  key: const Key('kb_nak_next_btn'),
                  label: '${kNakshatraKbCatalog[nextIdx].name} ›',
                  slug: nakshatraSlugForIndex(nextIdx),
                ),
              ]);
            }(),
          ],
          if (houseIdx != null) ...[
            () {
              final p = kHouseKbCatalog[(houseIdx + 11) % 12];
              final o = kHouseKbCatalog[(houseIdx + 6) % 12];
              final n = kHouseKbCatalog[(houseIdx + 1) % 12];
              return _buildArticleStepBar([
                (
                  key: const Key('kb_house_prev_btn'),
                  label: '‹ ${p.roman}',
                  slug: houseSlugForIndex((houseIdx + 11) % 12),
                ),
                (
                  key: const Key('kb_house_opposite_btn'),
                  label: '☍ ${o.roman}',
                  slug: houseSlugForIndex((houseIdx + 6) % 12),
                ),
                (
                  key: const Key('kb_house_next_btn'),
                  label: '${n.roman} ›',
                  slug: houseSlugForIndex((houseIdx + 1) % 12),
                ),
              ]);
            }(),
          ],
          if (scienceFacts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final l10n = l10nOf(context);
                return Text(
                  isYearArticle
                      ? l10n.kbFactsYearHeading
                      : (isSabianArticle
                          ? l10n.kbFactsSabianHeading
                          : (isSignArticle
                              ? l10n.kbFactsSignHeading
                              : (isDecanArticle
                                  ? l10n.kbFactsDecanHeading
                                  : (isNakArticle
                                      ? l10n.kbFactsNakshatraHeading
                                      : (isHouseArticle
                                          ? l10n.kbFactsHouseHeading
                                          : l10n.kbFactsTelemetryHeading))))),
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: scienceFacts
                  .map(
                    (f) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppTheme.background.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: AppTheme.secondary.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ((f['label'] as String?) ?? '').toUpperCase(),
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (f['value'] as String?) ?? '',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 14),
          Builder(
            builder: (context) {
              final l10n = l10nOf(context);
              return _SectionCard(
                title: isUser
                    ? 'ENTRY NOTES & CONTENT'
                    : (isSabianArticle
                        ? l10n.kbSectionSymbolicImage
                        : l10n.kbSectionAstronomy),
                icon: isUser
                    ? PIcons.edit_note_rounded
                    : (isSabianArticle
                        ? PIcons.auto_stories_rounded
                        : PIcons.public_rounded),
                body: (art['astronomy'] as String?) ?? '',
              );
            },
          ),
          if (astrologyText.isNotEmpty) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final l10n = l10nOf(context);
                return _SectionCard(
                  title: isSabianArticle
                      ? l10n.kbSectionSabianSynthesis
                      : l10n.kbSectionAstrologyContext,
                  icon: PIcons.auto_awesome_rounded,
                  body: astrologyText,
                );
              },
            ),
          ],
          if (prepNotes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final l10n = l10nOf(context);
                return _SectionCard(
                  title: isUser
                      ? 'PRACTICAL / STUDY NOTES'
                      : (isSabianArticle
                          ? 'CHART APPLICATION & STUDY NOTES'
                          : l10n.kbSectionObsNotes),
                  icon: PIcons.visibility_outlined,
                  body: prepNotes,
                );
              },
            ),
          ],
          const SizedBox(height: 14),
          Builder(
            builder: (context) {
              final l10n = l10nOf(context);
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.kbSectionFactoids(
                        visibleFactoids.length,
                        allFactoids.length,
                      ),
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                    ),
                    onPressed: () => showTraditionLensesSheet(context),
                    icon: const Icon(PIcons.filter_alt_outlined, size: 14),
                    label: Text(
                      lensCfg.showAllLenses &&
                              AppThemeController.instance.activeLanguageCode ==
                                  'en'
                          ? 'All Lenses'
                          : l10n.kbLensesButton,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                key: const Key('kb_add_factoid_btn'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: () async {
                  final updated =
                      await showAddFactoidDialog(context, slug: slug);
                  if (updated != null && mounted) {
                    setState(() => _article = updated);
                  }
                },
                icon: const Icon(PIcons.add_rounded, size: 15),
                label:
                    Text(l10n.kbAddFactoidButton, style: const TextStyle(fontSize: 11)),
              ),
            ],
          );
            },
          ),
          const SizedBox(height: 6),
          if (visibleFactoids.isEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.background.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      allFactoids.isEmpty
                          ? 'No tradition factoids yet. Tap "Add Factoid" to contribute one under any tradition lens.'
                          : '${allFactoids.length} factoid(s) hidden by active tradition lenses.',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                    ),
                  ),
                  if (allFactoids.isNotEmpty)
                    TextButton(
                      onPressed: () => AppThemeController.instance
                          .enableAllKnowledgeLenses(),
                      child: const Text('Show All',
                          style: TextStyle(fontSize: 11)),
                    ),
                ],
              ),
            )
          else
            for (final f in visibleFactoids)
              Builder(
                builder: (_) {
                  final fid = (f['id'] as String?) ?? '';
                  final isMine = f['isUserContributed'] == true;
                  return KnowledgeFactoidCard(
                    key: Key('kb_factoid_card_$fid'),
                    factoid: f,
                    onDelete: isMine && fid.isNotEmpty
                        ? () {
                            final upd = removeAttachedKnowledgeFactoid(
                              slug: slug,
                              factoidId: fid,
                            );
                            if (upd != null && mounted) {
                              setState(() => _article = upd);
                            }
                          }
                        : null,
                  );
                },
              ),
          if (keywords.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: keywords
                  .map(
                    (k) => Chip(
                      label: Text(k, style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                    ),
                  )
                  .toList(),
            ),
          ],
          if (presetKey != null && presetKey.isNotEmpty) ...[
            const SizedBox(height: 14),
            if (presetKey.startsWith('observatory:')) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('kb_open_observatory_btn'),
                    onPressed: () {
                      final navContext = Navigator.of(context).context;
                      Navigator.pop(context);
                      FeatureRouteDispatcher.dispatch(
                        navContext,
                        presetKey,
                        title: art['title'] as String?,
                      );
                    },
                    icon: const Icon(PIcons.auto_awesome_mosaic_rounded, size: 17),
                    label: const Text('OPEN IN OBSERVATORY'),
                  ),
                  Builder(
                    builder: (_) {
                      final fid = presetKey.substring(12);
                      final pinned =
                          AppThemeController.instance.isFeaturePinned(fid);
                      return OutlinedButton.icon(
                        key: const Key('kb_pin_observatory_btn'),
                        onPressed: () =>
                            AppThemeController.instance.togglePinnedFeature(
                          PinnedFeatureRefConfig(
                            id: fid,
                            kind: 'observatory_page',
                            label: art['title'] as String?,
                          ),
                        ),
                        icon: Icon(
                          pinned
                              ? PIcons.push_pin_rounded
                              : PIcons.push_pin_outlined,
                          size: 16,
                        ),
                        label: Text(
                            pinned ? 'Pinned to Dashboard' : 'Pin to Dashboard'),
                      );
                    },
                  ),
                ],
              ),
            ] else
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  if (widget.onLoadPreset != null) {
                    widget.onLoadPreset!(presetKey);
                  } else {
                    Navigator.pushNamed(
                      context,
                      '/pattern_search',
                      arguments: {'presetKey': presetKey},
                    );
                  }
                },
                icon: const Icon(PIcons.saved_search_rounded, size: 18),
                label: const Text('RUN THIS PATTERN ACROSS ALL OF TIME'),
              ),
          ],
          if (related.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'RELATED KNOWLEDGEBASE ENTRIES',
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: related
                  .map(
                    (s) => ActionChip(
                      avatar: Icon(PIcons.menu_book_rounded,
                          size: 14, color: AppTheme.secondary),
                      label: Text(s, style: const TextStyle(fontSize: 11)),
                      onPressed: () => _openRelated(s),
                    ),
                  )
                  .toList(),
            ),
          ],
          if (sources.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'SOURCES & ATTRIBUTION',
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 4),
            for (final src in sources)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• $src',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
              ),
          ],
              ],
            );
          },
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final String body;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.background.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: AppTheme.secondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}


class KnowledgebaseBrowserView extends StatefulWidget {
  final void Function(String presetKey)? onLoadPreset;

  const KnowledgebaseBrowserView({super.key, this.onLoadPreset});

  @override
  State<KnowledgebaseBrowserView> createState() =>
      _KnowledgebaseBrowserViewState();
}

class _KnowledgebaseBrowserViewState extends State<KnowledgebaseBrowserView> {
  String _category = 'all';
  String _search = '';
  String? _activeTagFilter;
  String _sabianSignFilter = 'all';
  final TextEditingController _ageJumpCtrl = TextEditingController();
  final TextEditingController _sabianDegCtrl = TextEditingController();
  String? _ageJumpError;
  String? _sabianDegError;

  String? _cachedCatalogKey;
  List<Map<String, dynamic>> _cachedCatalog = const [];

  static const List<(int, String)> _yearMilestones = [
    (12, 'Age 12 ♃'),
    (18, 'Age 18 ☊'),
    (29, 'Age 29 ♄'),
    (36, 'Age 36 1H'),
    (42, 'Age 42 ♅☍'),
    (50, 'Age 50 ⚷'),
    (59, 'Age 59 ♄₂'),
    (75, 'Age 75 F2'),
    (84, 'Age 84 ♅'),
  ];

  @override
  void dispose() {
    _ageJumpCtrl.dispose();
    _sabianDegCtrl.dispose();
    super.dispose();
  }

  void _openYearByInput() {
    final raw = _ageJumpCtrl.text.trim();
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 0 || parsed > kMaxYearOfLifeAge) {
      setState(() => _ageJumpError = 'Enter 0–$kMaxYearOfLifeAge');
      return;
    }
    setState(() => _ageJumpError = null);
    showKnowledgebaseArticleSheet(
      context,
      slug: 'kb://years/age-$parsed',
      onLoadPreset: widget.onLoadPreset,
    );
  }

  void _openSabianByInput() {
    final raw = _sabianDegCtrl.text.trim();
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1 || parsed > 30) {
      setState(() => _sabianDegError = 'Enter 1–30');
      return;
    }
    setState(() => _sabianDegError = null);
    final signSlug = _sabianSignFilter == 'all' ? 'aries' : _sabianSignFilter;
    showKnowledgebaseArticleSheet(
      context,
      slug: 'kb://sabian/$signSlug-$parsed',
      onLoadPreset: widget.onLoadPreset,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final l10n = l10nOf(context);
        final ctrl = AppThemeController.instance;
        final activeLang = ctrl.activeLanguageCode;
        final lensSig = ctrl.knowledgeLenses.showAllLenses
            ? '*'
            : ctrl.knowledgeLenses.enabledLenses.join(',');
        final cacheKey =
            '$_category|$_search|${_activeTagFilter ?? ''}|${_category == 'sabian_symbols' ? _sabianSignFilter : ''}|${ctrl.knowledgeRevision}|$lensSig|$activeLang|${ParabolaBridge.isAvailable}';
        if (_cachedCatalogKey != cacheKey) {
          var fetched = resolveKnowledgeCatalog(
            category: _category,
            search: _search,
            tag: _activeTagFilter,
          );
          if (_category == 'sabian_symbols' && _sabianSignFilter != 'all') {
            final prefix = 'kb://sabian/$_sabianSignFilter-';
            fetched = fetched
                .where((a) => ((a['slug'] as String?) ?? '').startsWith(prefix))
                .toList();
          }
          _cachedCatalog = fetched;
          _cachedCatalogKey = cacheKey;
        }
        final articles = _cachedCatalog;
        final extraCustomTrads = _fallbackUserArticles
            .expand((a) => ((a['traditions'] as List?) ?? const []))
            .map((e) => e.toString())
            .toList();
        final lenses = resolveTraditionLensCatalog(
          extraCustomIds: extraCustomTrads,
        ).map((l) => KbLocalizer.localizeLens(l, activeLang)).toList();
        final categories = <(String, String)>[
          for (final raw in const [
            ('all', 'All'),
            ('signs', 'Zodiac Signs (12)'),
            ('decans', 'Decans / Faces (36)'),
            ('nakshatras', 'Nakshatras (27)'),
            ('houses', 'Houses / Bhavas (12)'),
            ('bodies', 'Celestial Bodies (NASA)'),
            ('astronomy', 'Astronomy & Concepts'),
            ('traditions', 'Traditions & Terms'),
            ('sabian_symbols', 'Sabian Symbols (360°)'),
            ('user_notes', 'My Notes'),
            ('years_of_life', 'Years of Life (0–120)'),
            ('transits', 'Returns & Transits'),
            ('aspects', 'Aspects'),
            ('lunations', 'Moon Phases'),
            ('cycles', 'Mundane Cycles'),
          ])
            (raw.$1, KbLocalizer.localizeCategory(raw.$1, raw.$2, activeLang)),
        ];

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('kb_search_field'),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(PIcons.search, size: 18),
                      hintText: l10n.kbSearchHint,
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ctrl.knowledgeLenses.showAllLenses
                              ? l10n.kbAllLensesActive
                              : l10n.kbSomeLensesActive(
                                  ctrl.knowledgeLenses.enabledLenses.length,
                                ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        key: const Key('kb_lenses_manage_btn'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                        ),
                        onPressed: () => showTraditionLensesSheet(context),
                        icon: const Icon(PIcons.filter_alt_outlined, size: 15),
                        label: Text(l10n.kbLensesButton,
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.tonalIcon(
                        key: const Key('kb_contribute_btn'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                        ),
                        onPressed: () async {
                          final added =
                              await showKnowledgeEntryEditorSheet(context);
                          if (added != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                    'Added "${added['title']}" to Knowledgebase (backed up with Vault).'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(PIcons.add_rounded, size: 15),
                        label: Text(l10n.kbContributeButton,
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TraditionLensChipBar(
                    lenses: lenses,
                    onOpenSheet: () => showTraditionLensesSheet(context),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        if (_activeTagFilter != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InputChip(
                              label: Text('#$_activeTagFilter',
                                  style: const TextStyle(fontSize: 11)),
                              onDeleted: () =>
                                  setState(() => _activeTagFilter = null),
                            ),
                          ),
                        ...categories.map(
                          (c) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              key: Key('kb_cat_${c.$1}'),
                              label: Text(c.$2,
                                  style: const TextStyle(fontSize: 11)),
                              selected: _category == c.$1,
                              onSelected: (_) =>
                                  setState(() => _category = c.$1),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_category == 'years_of_life') ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const Key('kb_year_jump_bar'),
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('kb_year_jump_field'),
                                  controller: _ageJumpCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    hintText: 'Jump to Age (0–$kMaxYearOfLifeAge)',
                                    errorText: _ageJumpError,
                                  ),
                                  onSubmitted: (_) => _openYearByInput(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                key: const Key('kb_year_jump_open_btn'),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 9),
                                ),
                                onPressed: _openYearByInput,
                                child: const Text('Open',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: _yearMilestones
                                  .map(
                                    (m) => Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ActionChip(
                                        key: Key('kb_year_quick_${m.$1}'),
                                        visualDensity: VisualDensity.compact,
                                        label: Text(m.$2,
                                            style:
                                                const TextStyle(fontSize: 10.5)),
                                        onPressed: () =>
                                            showKnowledgebaseArticleSheet(
                                          context,
                                          slug: 'kb://years/age-${m.$1}',
                                          onLoadPreset: widget.onLoadPreset,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_category == 'sabian_symbols') ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const Key('kb_sabian_jump_bar'),
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    key: const Key('kb_sabian_sign_all'),
                                    visualDensity: VisualDensity.compact,
                                    label: const Text('All Signs (360)',
                                        style: TextStyle(fontSize: 10.5)),
                                    selected: _sabianSignFilter == 'all',
                                    onSelected: (_) => setState(
                                        () => _sabianSignFilter = 'all'),
                                  ),
                                ),
                                ..._kSabianSigns.map(
                                  (s) => Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      key: Key('kb_sabian_sign_${s.slug}'),
                                      visualDensity: VisualDensity.compact,
                                      label: Text('${s.glyph} ${s.name}',
                                          style:
                                              const TextStyle(fontSize: 10.5)),
                                      selected: _sabianSignFilter == s.slug,
                                      onSelected: (_) => setState(
                                          () => _sabianSignFilter = s.slug),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('kb_sabian_deg_field'),
                                  controller: _sabianDegCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    hintText:
                                        'Degree 1–30 in ${_sabianSignFilter == 'all' ? 'Aries' : _kSabianSigns.firstWhere((e) => e.slug == _sabianSignFilter).name}',
                                    errorText: _sabianDegError,
                                  ),
                                  onSubmitted: (_) => _openSabianByInput(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                key: const Key('kb_sabian_jump_open_btn'),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 9),
                                ),
                                onPressed: _openSabianByInput,
                                child: const Text('Open',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              ActionChip(
                                key: const Key('kb_sabian_overview_btn'),
                                visualDensity: VisualDensity.compact,
                                label: const Text('About Sabian Symbols',
                                    style: TextStyle(fontSize: 10.5)),
                                onPressed: () => showKnowledgebaseArticleSheet(
                                  context,
                                  slug: 'kb://traditions/sabian-symbols',
                                  onLoadPreset: widget.onLoadPreset,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: articles.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(PIcons.menu_book_outlined,
                                size: 40, color: AppTheme.textMuted),
                            const SizedBox(height: 10),
                            Text(
                              'No entries match the current tradition lenses or filters.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  key: const Key('kb_empty_show_all_lenses_btn'),
                                  onPressed: () {
                                    setState(() {
                                      _category = 'all';
                                      _search = '';
                                      _activeTagFilter = null;
                                    });
                                    AppThemeController.instance
                                        .enableAllKnowledgeLenses();
                                  },
                                  icon: const Icon(PIcons.auto_awesome_rounded,
                                      size: 16),
                                  label: const Text('Activate All Lenses'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      showKnowledgeEntryEditorSheet(context),
                                  icon: const Icon(PIcons.add_rounded, size: 16),
                                  label: const Text('Add Custom Entry'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: articles.length,
                      itemBuilder: (ctx, idx) {
                        final a = articles[idx];
                        final imgAsset = a['imageAsset'] as String?;
                        final trads = ((a['traditions'] as List?) ?? const [])
                            .map((e) => e.toString())
                            .toList();
                        final uTags = ((a['userTags'] as List?) ?? const [])
                            .map((e) => e.toString())
                            .toList();
                        final isMine = a['isUserContributed'] == true;
                        final tileNakIdx = parseNakshatraSlugIndex(
                          (a['slug'] as String?) ?? '',
                        );
                        final tileHouseIdx = parseHouseSlugIndex(
                          (a['slug'] as String?) ?? '',
                        );

                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            key: Key('kb_article_tile_${a['slug']}'),
                            leading: tileNakIdx != null
                                ? Container(
                                    width: 44,
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppTheme.gold
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppTheme.gold
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: NakshatraPictogramIcon(
                                      index: tileNakIdx,
                                      size: 22,
                                      color: AppTheme.secondary,
                                    ),
                                  )
                                : tileHouseIdx != null
                                    ? Container(
                                        width: 44,
                                        height: 44,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: AppTheme.primary
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: AppTheme.primary
                                                .withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: Text(
                                          kHouseKbCatalog[tileHouseIdx].roman,
                                          style: TextStyle(
                                            color: AppTheme.primaryText,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      )
                                    : (imgAsset != null && imgAsset.isNotEmpty)
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: Image.asset(
                                        imgAsset,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => Center(
                                          child: Text(
                                            (a['symbol'] as String?) ?? '◈',
                                            style: TextStyle(
                                              fontFamily: 'AstroSymbols',
                                              fontSize: 20,
                                              color: AppTheme.secondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                : (a['category'] == 'years_of_life')
                                    ? Container(
                                        width: 42,
                                        height: 42,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: AppTheme.primary
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: AppTheme.primary
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Text(
                                          (a['symbol'] as String?) ?? '0',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.secondary,
                                          ),
                                        ),
                                      )
                                    : Text(
                                        (a['symbol'] as String?) ?? '◈',
                                        style: TextStyle(
                                          fontFamily: 'AstroSymbols',
                                          fontSize: 20,
                                          color: AppTheme.secondary,
                                        ),
                                      ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    (a['title'] as String?) ?? '',
                                    style: TextStyle(
                                      color: AppTheme.text,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                                if (isMine) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color:
                                          AppTheme.gold.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'MY NOTE',
                                      style: TextStyle(
                                        color: AppTheme.gold,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${a['subtitle']} • ${a['slug']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                                if (trads.isNotEmpty || uTags.isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    children: [
                                      for (final t in trads.take(3))
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: colorForTraditionLens(t)
                                                .withValues(alpha: 0.13),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            labelForTraditionLens(t),
                                            style: TextStyle(
                                              color: colorForTraditionLens(t),
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      for (final tg in uTags.take(2))
                                        InkWell(
                                          onTap: () => setState(
                                              () => _activeTagFilter = tg),
                                          child: Text(
                                            '#$tg',
                                            style: TextStyle(
                                              color: AppTheme.secondary,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                            trailing: Icon(PIcons.chevron_right_rounded,
                                color: AppTheme.textMuted),
                            onTap: () => showKnowledgebaseArticleSheet(
                              context,
                              slug: (a['slug'] as String?) ?? '',
                              onLoadPreset: widget.onLoadPreset,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

