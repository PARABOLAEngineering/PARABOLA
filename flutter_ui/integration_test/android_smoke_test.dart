// On-device smoke test: boots the real app (real Rust core over JNI/FFI) and
// opens every advanced route, failing on any Flutter error or exception.
// Run across old/mid/new Android emulators with scripts/android_matrix_test.sh.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/theme.dart';
import 'package:integration_test/integration_test.dart';

const routes = [
  '/sidereal_observatory', '/observatory', '/dasha_view', '/zr_view',
  '/lunations_view', '/pattern_search', '/year_ephemeris', '/acg_view',
  '/planetarium', '/timeline', '/chart_view', '/chart_defaults',
  '/knowledgebase', '/developer_console',
];

Future<List<String>> settleCollectingErrors(WidgetTester t, Widget app) async {
  final errors = <String>[];
  final prev = FlutterError.onError;
  FlutterError.onError = (d) => errors.add(d.exceptionAsString().split('\n').first);
  try {
    await t.pumpWidget(app);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  } finally {
    FlutterError.onError = prev;
  }
  final ex = t.takeException();
  if (ex != null) errors.add('$ex');
  return errors;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app boots on this Android', (t) async {
    expect(await settleCollectingErrors(t, const ParabolaApp()), isEmpty);
  });

  for (final r in routes) {
    testWidgets('route $r opens cleanly', (t) async {
      final errors = await settleCollectingErrors(
        t,
        MaterialApp(
          key: ValueKey(r),
          theme: AppTheme.darkTheme,
          onGenerateRoute: buildParabolaRoute,
          initialRoute: r,
        ),
      );
      expect(errors, isEmpty, reason: r);
    });
  }
}
