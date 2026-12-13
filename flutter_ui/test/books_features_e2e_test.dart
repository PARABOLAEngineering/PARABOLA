import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';

/// Karakas, extra ayanamsas, progressions and time lords, through the real core.
void main() {
  final skip = !ParabolaBridge.isAvailable;
  const jd = 2451545.0, lat = 40.71, lon = -74.01;

  test('jaimini report carries every karaka system', () async {
    final rep = await ParabolaBridge().getJaimini(jdUt: jd, lat: lat, lon: lon);
    final r = ((rep['report'] as Map?) ?? rep).cast<String, dynamic>();
    expect(asMapList(r['sthiraKarakas']), hasLength(7));
    expect(asMapList(r['naisargikaKarakas']), hasLength(9));
    expect(asMapList(r['bhavaKarakas']), hasLength(12));
  }, skip: skip);

  test('catalog offers Rohini-paksha and Dulakara', () {
    final ids = ((ParabolaBridge().getSystemCatalog()!['ayanamsas'] as List))
        .map((a) => (a['id'] as num).toInt())
        .toSet();
    expect(ids, containsAll([100, 101]));
  }, skip: skip);

  test('tertiary/minor progressions and extra time lords', () async {
    final b = ParabolaBridge();
    final target = jd + 30 * 365.25;
    final sec = await b.getSecondaryProgression(birthJdUt: jd, targetJdUt: target, lat: lat, lon: lon);
    final ter = await b.getSecondaryProgression(
        birthJdUt: jd, targetJdUt: target, lat: lat, lon: lon, rate: 'tertiary');
    double jdOf(Map m) => ((m['chart'] as Map)['jdUt'] as num).toDouble();
    expect(jdOf(sec) - jd, closeTo(30, 0.1));
    expect(jdOf(ter) - jd, closeTo(30 * 365.25 / 27.3217, 1));

    final extra = await b.getExtraTechniques(birthJdUt: jd, targetJdUt: target, lat: lat, lon: lon);
    expect(asMapList(extra['decennials']).where((d) => d['isCurrent'] == true), hasLength(1));
    expect(asMapList(extra['lordOfOrb']), isNotEmpty);
    expect(asMapList(extra['gauquelin']), isNotEmpty);
  }, skip: skip);
}
