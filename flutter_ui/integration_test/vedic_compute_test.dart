// On-device check that every Vedic computation the Observatory hub runs works
// against the real Rust core, through the same background-isolate dispatch the
// screens use (dispatchIntentAsync). Regression for the "Computation Notice"
// dynamic-library error seen on Android.
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const jd = 2451545.0, lat = 28.61, lon = 77.21;
  final calls = <String, Future<Object?> Function(ParabolaBridge b)>{
    'panchanga': (b) => b.getPanchanga(jdUt: jd, lat: lat, lon: lon),
    'varga_suite': (b) => b.getVargaSuite(jdUt: jd, lat: lat, lon: lon),
    'varga_sensitivity': (b) => b.getVargaSensitivity(jdUt: jd, lat: lat, lon: lon),
    'varga_square_text': (b) => b.getVargaSquareText(jdUt: jd, lat: lat, lon: lon),
    'shadbala': (b) => b.getShadbala(jdUt: jd, lat: lat, lon: lon),
    'ashtakavarga': (b) => b.getAshtakavarga(jdUt: jd, lat: lat, lon: lon),
    'yogas': (b) => b.getYogas(jdUt: jd, lat: lat, lon: lon),
    'special_points': (b) => b.getJyotishSpecialPoints(jdUt: jd, lat: lat, lon: lon),
    'kalachakra': (b) => b.getKalachakraDasha(birthJdUt: jd, lat: lat, lon: lon),
    'jaimini': (b) => b.getJaimini(jdUt: jd, lat: lat, lon: lon),
  };

  testWidgets('every Vedic computation succeeds off the UI isolate', (t) async {
    final b = ParabolaBridge();
    final failures = <String>[];
    await t.runAsync(() async {
      for (final e in calls.entries) {
        try {
          await e.value(b);
        } catch (err) {
          failures.add('${e.key}: $err');
        }
      }
    });
    // Printed so the matrix log shows the exact native error text.
    for (final f in failures) {
      // ignore: avoid_print
      print('VEDIC_FAIL $f');
    }
    expect(failures, isEmpty);
  });
}
