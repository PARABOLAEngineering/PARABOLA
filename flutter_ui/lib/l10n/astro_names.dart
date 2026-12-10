import 'generated/app_localizations.dart';

/// Localized name for a planet, point, sign or aspect that the core reports in
/// English ("Mars", "North Node", "Scorpio", "Trine"). Unknown names (asteroids,
/// fixed stars, lots) come back unchanged.
String localizeAstroName(AppLocalizations l, String english) {
  final key = english.trim().toLowerCase().replaceAll('_', ' ');
  return switch (key) {
    'sun' => l.astroBodySun,
    'moon' => l.astroBodyMoon,
    'mercury' => l.astroBodyMercury,
    'venus' => l.astroBodyVenus,
    'mars' => l.astroBodyMars,
    'jupiter' => l.astroBodyJupiter,
    'saturn' => l.astroBodySaturn,
    'uranus' => l.astroBodyUranus,
    'neptune' => l.astroBodyNeptune,
    'pluto' => l.astroBodyPluto,
    'earth' => l.astroBodyEarth,
    'chiron' => l.astroBodyChiron,
    'ceres' => l.astroBodyCeres,
    'pallas' => l.astroBodyPallas,
    'juno' => l.astroBodyJuno,
    'vesta' => l.astroBodyVesta,
    'north node' => l.astroBodyNorthNode,
    'south node' => l.astroBodySouthNode,
    'true node' => l.astroBodyTrueNode,
    'mean node' => l.astroBodyMeanNode,
    'lilith' => l.astroBodyLilith,
    'ascendant' => l.astroBodyAscendant,
    'midheaven' => l.astroBodyMidheaven,
    'descendant' => l.astroBodyDescendant,
    'imum coeli' => l.astroBodyImumCoeli,
    'vertex' => l.astroBodyVertex,
    'part of fortune' => l.astroBodyFortune,
    'aries' => l.astroSignAries,
    'taurus' => l.astroSignTaurus,
    'gemini' => l.astroSignGemini,
    'cancer' => l.astroSignCancer,
    'leo' => l.astroSignLeo,
    'virgo' => l.astroSignVirgo,
    'libra' => l.astroSignLibra,
    'scorpio' => l.astroSignScorpio,
    'sagittarius' => l.astroSignSagittarius,
    'capricorn' => l.astroSignCapricorn,
    'aquarius' => l.astroSignAquarius,
    'pisces' => l.astroSignPisces,
    'conjunction' => l.astroAspectConjunction,
    'opposition' => l.astroAspectOpposition,
    'trine' => l.astroAspectTrine,
    'square' => l.astroAspectSquare,
    'sextile' => l.astroAspectSextile,
    'quincunx' => l.astroAspectQuincunx,
    'semisextile' => l.astroAspectSemisextile,
    'semisquare' => l.astroAspectSemisquare,
    'sesquiquadrate' => l.astroAspectSesquiquadrate,
    'quintile' => l.astroAspectQuintile,
    'biquintile' => l.astroAspectBiquintile,
    'mc' => l.astroBodyMidheaven,
    'asc' => l.astroBodyAscendant,
    'ic' => l.astroBodyImumCoeli,
    'dsc' => l.astroBodyDescendant,
    _ => english,
  };
}

/// Replaces whole-word English astrology names inside a sentence the core built,
/// e.g. "Mars trine Moon" → "Marte trígono Luna" (lower-cased aspect words too).
// shortcut: word-by-word substitution, so core sentences keep English grammar; move
// sentence building into Dart with ARB templates where that reads badly.
String localizeAstroPhrase(AppLocalizations l, String english) {
  if (l.localeName.startsWith('en')) return english;
  final sentence = _localizeSkyEvent(l, english);
  if (sentence != null) return sentence;
  return english.replaceAllMapped(
    RegExp(r"[A-Z][a-z]+(?: (?:Node|Coeli|of Fortune))?|\b(?:conjunction|opposition|trine|square|sextile|quincunx|semisextile|semisquare|sesquiquadrate|quintile|biquintile)\b"),
    (m) {
      final w = m[0]!;
      final out = localizeAstroName(l, w);
      if (out == w) return w;
      return w[0] == w[0].toLowerCase() ? out.toLowerCase() : out;
    },
  );
}

final _station = RegExp(r'^(.+) stations (retrograde|direct) at (\d+)° (\w+)$');
final _ingress = RegExp(r'^(.+) enters (\w+)( \(retrograde\))?$');
final _lunation = RegExp(r'^(New|Full) Moon in (\w+)$');

/// Whole-sentence translations for the labels parabola-astro's sky_events.rs builds.
String? _localizeSkyEvent(AppLocalizations l, String english) {
  String n(String s) => localizeAstroName(l, s);
  if (_station.firstMatch(english) case final m?) {
    return l.astroEventStation(n(m[1]!), l.astroEventStationDirection(m[2]!), m[3]!, n(m[4]!));
  }
  if (_ingress.firstMatch(english) case final m?) {
    return m[3] == null ? l.astroEventIngress(n(m[1]!), n(m[2]!)) : l.astroEventIngressRx(n(m[1]!), n(m[2]!));
  }
  if (_lunation.firstMatch(english) case final m?) {
    return m[1] == 'New' ? l.astroEventNewMoon(n(m[2]!)) : l.astroEventFullMoon(n(m[2]!));
  }
  return null;
}
