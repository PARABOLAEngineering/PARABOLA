import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/winding_controller.dart';

void main() {
  test('the eight-karaka setting is off by default and survives the wire', () {
    const defs = DefaultChartSettingsConfig();
    expect(defs.karakaEight, isFalse);
    final back = DefaultChartSettingsConfig.fromWire(defs.copyWith(karakaEight: true).toWire());
    expect(back.karakaEight, isTrue);
  });

  test('karaka roles follow the chosen scheme and fall back to seven', () {
    final w = WindingController(currentJd: 2451545.0, lat: 28.6, lon: 77.2, hsys: 'W');
    w.karakaRoles = const {'Sun': 'AK', 'Moon': 'DK'};
    expect(w.karakaRolesFor(true), w.karakaRoles, reason: 'no eight-karaka ranking yet');
    w.karakaRoles8 = const {'True Node': 'AK', 'Sun': 'AmK', 'Moon': 'DK'};
    expect(w.karakaRolesFor(true)['True Node'], 'AK');
    expect(w.karakaRolesFor(false)['Sun'], 'AK');
  });
}
