import '../ffi_bridge.dart';

/// A saved case chart record as a sparse-chart query (what CompareCharts and
/// GetSparseChart take). Honours the chart's received settings unless the
/// user chose their own defaults.
Map<String, dynamic> chartRecordToSparseQuery(Map<String, dynamic> ch) {
  final hasLoc = ch['locationKnown'] == true &&
      ch['lat'] != null &&
      ch['lon'] != null;
  final recCfg = ch['receivedSettings'] is Map && ch['preferUserDefaults'] != true
      ? (ch['receivedSettings'] as Map).cast<String, dynamic>()
      : null;
  final effHsys = (recCfg?['houseSystem'] as String?) ??
      (ch['hsys'] as String?) ??
      'W';
  final effAy = recCfg != null
      ? (recCfg['zodiacMode'] == 'sidereal'
          ? (recCfg['siderealAyanamsa'] as num?)?.toInt()
          : null)
      : (ch['siderealAyanamsa'] as num?)?.toInt();
  return {
    'year': (ch['year'] as num?)?.toInt() ?? 2000,
    if (ch['month'] != null) 'month': (ch['month'] as num).toInt(),
    if (ch['day'] != null) 'day': (ch['day'] as num).toInt(),
    'timeType': (ch['timeType'] as String?) ?? 'EXACT',
    if (ch['timeStr'] != null) 'timeStr': ch['timeStr'],
    if (hasLoc && ch['locationName'] != null)
      'locationName': ch['locationName'],
    if (hasLoc) 'lat': (ch['lat'] as num).toDouble(),
    if (hasLoc) 'lon': (ch['lon'] as num).toDouble(),
    if (ch['timezone'] != null) 'timezone': ch['timezone'],
    'hsys': effHsys,
    'siderealAyanamsa': ?effAy,
    'bodyIds': List<int>.from(kPlanetIds),
  };
}
