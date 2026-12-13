import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';

void main() {
  // Regression: async intents (every Vedic page) failed in debug builds with
  // "Illegal argument in isolate message: (object is a DynamicLibrary)" because
  // the closure sent to the isolate captured the bridge. Under `flutter test`
  // dispatchIntentAsync skips the isolate, so this calls the isolate path itself.
  test('intents run on a background isolate', () async {
    if (!ParabolaBridge.isAvailable) return;
    ParabolaBridge(); // the bridge (and its DynamicLibrary) exists, as in the app
    final res = await dispatchIntentInIsolate(
        '{"Research":{"op":"panchanga","jd_ut":2451545.0,"lat":28.61,"lon":77.21}}');
    expect(res, isA<Map>());
    expect((res as Map).containsKey('Research'), isTrue, reason: '$res');
  });
}
