import '../../ffi_bridge.dart';

class PlanetariumBodyFactsData {
  final String name;
  final String symbol;
  final String category;
  final String headline;
  final List<String> astronomyFacts;
  final List<String> astrologyFacts;
  final String observationTip;
  final String kbSlug;

  const PlanetariumBodyFactsData({
    required this.name,
    required this.symbol,
    required this.category,
    required this.headline,
    required this.astronomyFacts,
    required this.astrologyFacts,
    required this.observationTip,
    required this.kbSlug,
  });

  factory PlanetariumBodyFactsData.fromJson(Map<String, dynamic> j) =>
      PlanetariumBodyFactsData(
        name: (j['name'] as String?) ?? 'Body',
        symbol: (j['symbol'] as String?) ?? '✦',
        category: (j['category'] as String?) ?? 'Celestial Body',
        headline: (j['headline'] as String?) ?? '',
        astronomyFacts: ((j['astronomyFacts'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        astrologyFacts: ((j['astrologyFacts'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        observationTip: (j['observationTip'] as String?) ?? '',
        kbSlug: (j['kbSlug'] as String?) ?? '',
      );
}

PlanetariumBodyFactsData resolvePlanetariumBodyFacts({
  required String name,
  String? fallbackSubtitle,
}) {
  if (ParabolaBridge.isAvailable) {
    try {
      final raw = ParabolaBridge().getPlanetariumBodyFacts(name);
      if (raw != null) {
        return PlanetariumBodyFactsData.fromJson(raw);
      }
    } catch (_) {}
  }

  final glyph = bodyGlyph(name);
  return PlanetariumBodyFactsData(
    name: name,
    symbol: glyph.isNotEmpty ? glyph : '✦',
    category: 'Celestial Object',
    headline: fallbackSubtitle ?? 'Observed Celestial Target',
    astronomyFacts: const [
      'Tracked via PARABOLA DE441 ephemeris & J2000 stellar precession.',
    ],
    astrologyFacts: const [
      'Tap Knowledgebase or return to Night Sky to inspect chart aspects.',
    ],
    observationTip: 'Center the target inside the AR reticle to maintain live lock.',
    kbSlug: '',
  );
}
