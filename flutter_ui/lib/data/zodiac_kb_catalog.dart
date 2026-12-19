import '../ffi_bridge.dart';

/// The core's zodiac tables (`GetZodiacCatalog`), fetched once. Host tests set
/// this from `test/fixtures/zodiac_catalog.json` before first use.
Map<String, dynamic> zodiacCatalogJson =
    (ParabolaBridge().dispatchIntent('GetZodiacCatalog') as Map)['ZodiacCatalog']['catalog']
        as Map<String, dynamic>;

List<Map<String, dynamic>> _table(String key) =>
    (zodiacCatalogJson[key] as List).cast<Map<String, dynamic>>();

class ZodiacSignKbMeta {
  const ZodiacSignKbMeta._(this._j);
  final Map<String, dynamic> _j;

  int get index => _j['index'] as int;
  String get name => _j['name'] as String;
  String get slug => _j['slug'] as String;
  String get glyph => _j['glyph'] as String;
  String get sanskritName => _j['sanskritName'] as String;
  String get element => _j['element'] as String;
  String get modality => _j['modality'] as String;
  String get polarity => _j['polarity'] as String;
  String get traditionalRuler => _j['traditionalRuler'] as String;
  String? get modernRuler => _j['modernRuler'] as String?;
  String get exaltation => _j['exaltation'] as String;
  String get detriment => _j['detriment'] as String;
  String get fall => _j['fall'] as String;
  String get dayTriplicity => _j['dayTriplicity'] as String;
  String get nightTriplicity => _j['nightTriplicity'] as String;
  String get partTriplicity => _j['partTriplicity'] as String;
  String get overview => _j['overview'] as String;
  String get astronomyNote => _j['astronomyNote'] as String;
  String get imageAsset => _j['imageAsset'] as String;
  String get imageUrl => _j['imageUrl'] as String;
  String get plateTitle => _j['plateTitle'] as String;

  String get slugUri => 'kb://signs/$slug';
  String get oppositeSlugUri => 'kb://signs/${kZodiacSignKbCatalog[(index + 6) % 12].slug}';
}

class DecanKbInfo {
  final int globalIndex; // 0..35
  final int signIndex; // 0..11
  final int decan1to3; // 1..3
  final String chaldeanRuler;
  final ZodiacSignKbMeta d3Sign;

  const DecanKbInfo({
    required this.globalIndex,
    required this.signIndex,
    required this.decan1to3,
    required this.chaldeanRuler,
    required this.d3Sign,
  });

  ZodiacSignKbMeta get sign => kZodiacSignKbCatalog[signIndex];
  String get roman => const ['I', 'II', 'III'][decan1to3 - 1];
  /// Decans begin at 0°, so the first covers 0°–9°, the second 10°–19°,
  /// and the third 20°–29°. The next 10° cusp belongs to the following decan.
  int get startDeg => (decan1to3 - 1) * 10;
  int get endDeg => startDeg + 9;
  int get absStartDeg => globalIndex * 10;
  int get absEndDeg => absStartDeg + 9;
  String get slugUri => 'kb://decans/${sign.slug}-$decan1to3';
}

/// One of the 28 lunar mansions (manazil al-qamar).
class MansionKbMeta {
  const MansionKbMeta._(this._j);
  final Map<String, dynamic> _j;

  /// 1–28.
  int get number => _j['number'] as int;
  String get name => _j['name'] as String;
  String get arabic => _j['arabic'] as String;
  String get meaning => _j['meaning'] as String;
  String get star => _j['star'] as String;
  String get summary => _j['summary'] as String;
  /// What it means to be born with the Moon here.
  String get natal => _j['natal'] as String;

  String get slugUri => 'kb://mansions/$number';
}

class NakshatraKbMeta {
  const NakshatraKbMeta._(this._j);
  final Map<String, dynamic> _j;

  int get index => _j['index'] as int;
  String get name => _j['name'] as String;
  String get slug => _j['slug'] as String;
  String get shortCode => _j['shortCode'] as String;
  String get lord => _j['lord'] as String;
  int get vimshottariYears => _j['vimshottariYears'] as int;
  String get symbolName => _j['symbolName'] as String;
  String get deity => _j['deity'] as String;
  String get gana => _j['gana'] as String;
  String get yogatra => _j['yogatra'] as String;
  String get shakti => _j['shakti'] as String;
  String get interpretation => _j['interpretation'] as String;

  String get slugUri => 'kb://nakshatras/$slug';
  String get spanLabel => nakshatraSpanLabel(index);
}

const List<String> kChaldeanFaceOrder = [
  'Mars',
  'Sun',
  'Venus',
  'Mercury',
  'Moon',
  'Saturn',
  'Jupiter',
];

const List<String> kChaldeanFaceGlyphs = [
  '♂',
  '☉',
  '♀',
  '☿',
  '☽',
  '♄',
  '♃',
];

final List<ZodiacSignKbMeta> kZodiacSignKbCatalog = [
  for (final j in _table('signs')) ZodiacSignKbMeta._(j),
];

final List<NakshatraKbMeta> kNakshatraKbCatalog = [
  for (final j in _table('nakshatras')) NakshatraKbMeta._(j),
];

final List<MansionKbMeta> kMansionKbCatalog = [
  for (final j in _table('mansions')) MansionKbMeta._(j),
];

final Map<int, List<double>> _starMansionStarts = {};

/// The 28 longitudes where the mansions begin, in the chart's own zodiac
/// ([ayanamsaDeg] is its offset from the tropical one). [mode] is `equal` or
/// `stars`; anything else, or no answer from the core, gives null.
List<double>? mansionStarts(String mode, {required double jdUt, double ayanamsaDeg = 0.0}) {
  List<double>? tropical;
  if (mode == 'equal') {
    tropical = [for (var i = 0; i < 28; i++) i * 360.0 / 28.0];
  } else if (mode == 'stars') {
    // Precession moves these under a minute of arc a year, so one answer a year will do.
    final year = jdUt ~/ 365.25;
    tropical = _starMansionStarts[year];
    if (tropical == null && ParabolaBridge.isAvailable) {
      final r = ParabolaBridge().dispatchIntent({
        'GetLunarMansionStars': {'jd_ut': jdUt},
      });
      final body = r is Map ? r['LunarMansionStars'] : null;
      final starts = body is Map ? body['starts'] : null;
      if (starts is List) {
        if (_starMansionStarts.length >= 200) _starMansionStarts.clear();
        tropical = _starMansionStarts[year] = [for (final v in starts) (v as num).toDouble()];
      }
    }
  }
  if (tropical == null) return null;
  return [for (final v in tropical) ((v - ayanamsaDeg) % 360.0 + 360.0) % 360.0];
}

/// Index (0–27) of the mansion that holds [lon].
int mansionIndexFor(double lon, List<double> starts) {
  for (var i = 0; i < 28; i++) {
    final width = (starts[(i + 1) % 28] - starts[i] + 360.0) % 360.0;
    if ((lon - starts[i] + 360.0) % 360.0 < width) return i;
  }
  return 27;
}

int? parseMansionSlugIndex(String raw) {
  final n = int.tryParse(_stripKbPrefix(raw, const ['mansions/']) ?? '');
  return n != null && n >= 1 && n <= 28 ? n - 1 : null;
}

String _formatNakDegree(int totalArcMin) {
  final signIdx = (totalArcMin ~/ 1800) % 12;
  final inSign = totalArcMin % 1800;
  final deg = inSign ~/ 60;
  final min = inSign % 60;
  final s = kZodiacSignKbCatalog[signIdx];
  return '$deg°${min.toString().padLeft(2, '0')}′ ${s.sanskritName} (${s.name})';
}

String nakshatraSpanLabel(int nakIndex0to26) {
  final idx = ((nakIndex0to26 % 27) + 27) % 27;
  return '${_formatNakDegree(idx * 800)} – ${_formatNakDegree((idx + 1) * 800)}';
}

String nakshatraPadaSignName(int nakIndex0to26, int pada1to4) {
  final idx = ((nakIndex0to26 % 27) + 27) % 27;
  final p = pada1to4.clamp(1, 4) - 1;
  final sign = kZodiacSignKbCatalog[(idx * 4 + p) % 12];
  return '${sign.glyph} ${sign.name} (${sign.sanskritName})';
}

DecanKbInfo decanInfoFor(int sign0to11, int decan1to3) {
  final s = ((sign0to11 % 12) + 12) % 12;
  final d = decan1to3.clamp(1, 3);
  final dec0 = d - 1;
  final globalIdx = s * 3 + dec0;
  return DecanKbInfo(
    globalIndex: globalIdx,
    signIndex: s,
    decan1to3: d,
    chaldeanRuler: kChaldeanFaceOrder[globalIdx % 7],
    d3Sign: kZodiacSignKbCatalog[(s + dec0 * 4) % 12],
  );
}

String signSlugForIndex(int sign0to11) {
  final i = ((sign0to11 % 12) + 12) % 12;
  return kZodiacSignKbCatalog[i].slugUri;
}

String decanSlugFor(int sign0to11, int decan1to3) =>
    decanInfoFor(sign0to11, decan1to3).slugUri;

String nakshatraSlugForIndex(int idx0to26) {
  final i = ((idx0to26 % 27) + 27) % 27;
  return kNakshatraKbCatalog[i].slugUri;
}

String? _stripKbPrefix(String raw, List<String> prefixes) {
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
  for (final p in prefixes) {
    if (s.startsWith(p)) return s.substring(p.length);
  }
  return null;
}

int? parseSignSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['signs/', 'sign/', 'rashi/']);
  if (rest == null) return null;
  final clean = rest.trim().replaceAll('_', '-');
  final numVal = int.tryParse(clean);
  if (numVal != null && numVal >= 1 && numVal <= 12) return numVal - 1;
  for (var i = 0; i < kZodiacSignKbCatalog.length; i++) {
    final m = kZodiacSignKbCatalog[i];
    if (m.slug == clean || m.sanskritName.toLowerCase() == clean) return i;
  }
  return null;
}

int? parseDecanSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['decans/', 'decan/']);
  if (rest == null) return null;
  final clean = rest.trim().replaceAll('_', '-');
  final numVal = int.tryParse(clean);
  if (numVal != null && numVal >= 1 && numVal <= 36) return numVal - 1;
  final dash = clean.lastIndexOf('-');
  if (dash <= 0) return null;
  final signPart = clean.substring(0, dash);
  final decVal = int.tryParse(clean.substring(dash + 1));
  if (decVal == null || decVal < 1 || decVal > 3) return null;
  for (var i = 0; i < kZodiacSignKbCatalog.length; i++) {
    if (kZodiacSignKbCatalog[i].slug == signPart) {
      return i * 3 + (decVal - 1);
    }
  }
  return null;
}

int? parseNakshatraSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['nakshatras/', 'nakshatra/', 'naks/']);
  if (rest == null) return null;
  final clean = rest.trim().replaceAll('_', '-').replaceAll(' ', '-');
  final numVal = int.tryParse(clean);
  if (numVal != null && numVal >= 1 && numVal <= 27) return numVal - 1;
  if (clean == 'dhanishtha' || clean == 'shravishtha') return 22;
  for (var i = 0; i < kNakshatraKbCatalog.length; i++) {
    final m = kNakshatraKbCatalog[i];
    if (m.slug == clean || m.shortCode.toLowerCase() == clean) return i;
  }
  return null;
}

/// Canonical metadata for each of the 12 astrological Houses (Hellenistic Topoi,
/// Medieval Domus, Modern Houses, and Jyotisha Bhāvas).
class HouseKbMeta {
  const HouseKbMeta._(this._j);
  final Map<String, dynamic> _j;

  int get number => _j['number'] as int;
  String get slug => _j['slug'] as String;
  String get roman => _j['roman'] as String;
  String get ordinal => _j['ordinal'] as String;
  String get ordinalWord => _j['ordinalWord'] as String;
  String get sanskritSlug => _j['sanskritSlug'] as String;
  String get sanskritIast => _j['sanskritIast'] as String;
  String get devanagari => _j['devanagari'] as String;
  String get sanskritAlternates => _j['sanskritAlternates'] as String;
  String get greekSlug => _j['greekSlug'] as String;
  String get greekShort => _j['greekShort'] as String;
  String get greekName => _j['greekName'] as String;
  String get latinName => _j['latinName'] as String;
  String get angularity => _j['angularity'] as String;
  String get wshAspect => _j['wshAspect'] as String;
  String? get joy => _j['joy'] as String?;
  String get ibnEzraScore => _j['ibnEzraScore'] as String;
  int get kalapurushaSign => _j['kalapurushaSign'] as int;
  String get vedicClasses => _j['vedicClasses'] as String;
  String get purushartha => _j['purushartha'] as String;
  String get primaryKaraka => _j['primaryKaraka'] as String;
  String get karaka => _j['karaka'] as String;
  String get bhavatBhavam => _j['bhavatBhavam'] as String;
  String get diurnalZone => _j['diurnalZone'] as String;
  String get overview => _j['overview'] as String;
  String get modernWarning => _j['modernWarning'] as String;
  List<String> get aliases => (_j['aliases'] as List).cast<String>();

  String get sanskritShort => sanskritIast.split(' ').first;
  String get slugUri => 'kb://houses/$slug';
  String get oppositeSlugUri => 'kb://houses/${((number + 5) % 12) + 1}';
}

final List<HouseKbMeta> kHouseKbCatalog = [
  for (final j in _table('houses')) HouseKbMeta._(j),
];

String houseSlugForIndex(int house0to11) {
  final i = ((house0to11 % 12) + 12) % 12;
  return kHouseKbCatalog[i].slugUri;
}

/// Resolves any canonical or alias House/Bhāva slug (`kb://houses/1`, `kb://bhavas/tanu`,
/// `kb://house/karma`, `kb://houses/horoskopos`, `parabola://v1/knowledge/houses/12th`)
/// into a 0-based index (`0..11`).
int? parseHouseSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['houses/', 'house/', 'bhavas/', 'bhava/']);
  if (rest == null) return null;
  var clean = rest.trim().replaceAll('_', '-').replaceAll(' ', '-');
  if (clean.startsWith('house-')) {
    clean = clean.substring('house-'.length);
  } else if (clean.startsWith('bhava-')) {
    clean = clean.substring('bhava-'.length);
  }
  if (clean.endsWith('-bhava')) {
    clean = clean.substring(0, clean.length - '-bhava'.length);
  } else if (clean.endsWith('-house')) {
    clean = clean.substring(0, clean.length - '-house'.length);
  }
  var numStr = clean;
  for (final suffix in const ['st', 'nd', 'rd', 'th']) {
    if (numStr.endsWith(suffix)) {
      numStr = numStr.substring(0, numStr.length - suffix.length);
      break;
    }
  }
  final numVal = int.tryParse(numStr);
  if (numVal != null && numVal >= 1 && numVal <= 12) return numVal - 1;
  for (var i = 0; i < kHouseKbCatalog.length; i++) {
    final m = kHouseKbCatalog[i];
    if (m.roman.toLowerCase() == clean ||
        m.ordinalWord == clean ||
        m.sanskritSlug == clean ||
        m.greekSlug == clean ||
        m.aliases.contains(clean)) {
      return i;
    }
  }
  return null;
}
