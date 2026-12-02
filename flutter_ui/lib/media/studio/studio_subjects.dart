import '../../ffi_bridge.dart';
import '../../models/case_categories.dart';
import '../../models/chart_query.dart';
import 'studio_templates.dart';

/// A chart someone could make a post about, before its positions are computed.
class StudioCandidate {
  final String caseId;
  final String caseTitle;
  final String category;
  final Map<String, dynamic> chart;

  const StudioCandidate(this.caseId, this.caseTitle, this.category, this.chart);

  String get chartId => (chart['id'] as String?) ?? '';
  String get name {
    final l = ((chart['label'] as String?) ?? '').trim();
    return l.isEmpty ? caseTitle : l;
  }

  bool get isSelf =>
      (chart['subjectDesignation'] as String?)?.toLowerCase() == 'self';
  bool get isCelebrity => category == 'celebrity';
}

const _nonPersonCategories = {'event', 'mundane', 'historical', 'election'};
const _nonPersonRoles = {'event', 'transit', 'derived', 'horary', 'progressed'};

/// People's birth charts across the vault: yourself first, then people,
/// then celebrities. Locked cases list no charts and are skipped.
List<StudioCandidate> listStudioCandidates() {
  if (!ParabolaBridge.isAvailable) return const [];
  final out = <StudioCandidate>[];
  for (final c in ParabolaBridge().listCases()) {
    final category = ((c['category'] as String?) ?? 'person').toLowerCase();
    if (_nonPersonCategories.contains(category)) continue;
    for (final ch in ((c['charts'] as List?) ?? const []).whereType<Map>()) {
      final chart = ch.cast<String, dynamic>();
      final role = ((chart['role'] as String?) ?? 'natal').toLowerCase();
      if (_nonPersonRoles.contains(role) || chart['year'] == null) continue;
      out.add(StudioCandidate(
        (c['id'] as String?) ?? '',
        ((c['title'] as String?) ?? 'Case').trim(),
        isPersonLikeCategory(category) ? category : 'person',
        chart,
      ));
    }
  }
  int rank(StudioCandidate x) => x.isSelf ? 0 : (x.isCelebrity ? 2 : 1);
  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "14 Jul 1998 · 06:12 · Lisbon", leaving out whatever isn't known.
String birthDetailsLine(Map<String, dynamic> ch) {
  final y = ch['year'];
  final m = (ch['month'] as num?)?.toInt();
  final d = (ch['day'] as num?)?.toInt();
  final date = [
    if (d != null) '$d',
    if (m != null && m >= 1 && m <= 12) _months[m - 1],
    '$y',
  ].join(' ');
  final exact = ((ch['timeType'] as String?) ?? 'EXACT').toUpperCase() == 'EXACT';
  final time = exact ? (ch['timeStr'] as String?)?.trim() : null;
  final hm = (time != null && time.length >= 5) ? time.substring(0, 5) : null;
  final place = ch['locationKnown'] == true
      ? (ch['locationName'] as String?)?.split(',').first.trim()
      : null;
  return [date, ?hm, if (place != null && place.isNotEmpty) place].join(' · ');
}

/// Computes positions for [c]. Null when the chart can't be computed.
StudioSubject? loadStudioSubject(StudioCandidate c) {
  if (!ParabolaBridge.isAvailable) return null;
  final query = chartRecordToSparseQuery(c.chart);
  final res = ParabolaBridge().getSparseChart(query);
  if (res == null) return null;
  final planets = <String, double>{
    for (final p in ((res['planets'] as List?) ?? const []).whereType<Map>())
      if (p['name'] is String && p['lon'] is num)
        p['name'] as String: (p['lon'] as num).toDouble(),
  };
  if (planets.isEmpty) return null;
  final hasHouses = res['hasHouses'] == true;
  final exact =
      ((c.chart['timeType'] as String?) ?? 'EXACT').toUpperCase() == 'EXACT';
  final cusps = [
    for (final v in ((res['cusps'] as List?) ?? const []))
      if (v is num) v.toDouble(),
  ];
  return StudioSubject(
    caseId: c.caseId,
    chartId: c.chartId,
    name: c.name,
    category: c.category,
    isSelf: c.isSelf,
    planetLon: planets,
    // Rising needs a real birth time; a guessed time would make it wrong.
    ascendant: hasHouses && exact ? (res['asc'] as num?)?.toDouble() : null,
    cusps: cusps.length >= 13
        ? cusps
        : List<double>.generate(13, (i) => ((i - 1) * 30.0) % 360),
    birthDetails: birthDetailsLine(c.chart),
    query: query,
  );
}
