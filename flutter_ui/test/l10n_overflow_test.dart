import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/main.dart' show buildParabolaRoute;
import 'package:flutter_ui/theme.dart';

/// Localized-text overflow audit. Pumps every screen in [_screens] at a phone
/// and a desktop size in each of [_modes], and fails on any overflow
/// ("RenderFlex overflowed", the yellow-black stripes).
///
/// The text scale is the pseudo-locale: 1.6x makes every string 1.6 times
/// wider (and taller) whether or not its translation has landed. Tamil runs
/// long, Arabic is right-to-left, and English at 2x is a low-vision user on
/// the largest text.
///
/// To audit a new screen, add its route (and arguments) to [_screens]. Run with
/// `--dart-define=OVERFLOW_VERBOSE=true` to print every full error report.
const _screens = <(String, Object?)>[
  ('/', null),
  ('/new_tab', null),
  ('/create_case', null),
  ('/case_workspace', null),
  ('/year_ephemeris', null),
  ('/planetarium', _chartArgs),
  ('/chart_view', _chartArgs),
  ('/zr_view', _chartArgs),
  ('/dasha_view', _chartArgs),
  ('/progressions', _chartArgs),
  ('/acg_view', _chartArgs),
  ('/lunations_view', _chartArgs),
  ('/multi_wheel', null),
  ('/circles', null),
  ('/sky_calendar', null),
  ('/almanac', null),
  ('/stargazing', null),
  ('/chart_colors', null),
  ('/pattern_search', null),
  ('/sidereal_observatory', null),
  ('/appearance', null),
  ('/backup_sync', null),
  ('/lan_sync', null),
  ('/developer_console', null),
  ('/script_guide', null),
  ('/keyboard_shortcuts', null),
  ('/link', null),
  ('/timeline', null),
  ('/knowledgebase', null),
  ('/library', null),
  ('/chart_defaults', null),
  ('/tabbed_charts', null),
  ('/mass_import', null),
  ('/notifications', null),
  ('/media_studio', null),
  ('/audio_studio', null),
  ('/desktop_widgets', null),
  ('/wheel_widget', null),
  ('/widget_studio', null),
  ('/content_studio', null),
  ('/sticker_studio', null),
  ('/motion_studio', null),
  ('/observatory', null),
];

const _chartArgs = <String, Object?>{
  'id': 'l10n_overflow_case',
  'name': 'Overflow Audit',
  'chartType': 'natal',
  'location': 'London, UK',
  'hasLocation': true,
  'hasHouses': true,
  'hsys': 'P',
  'chartData': {'jdUt': 2449884.0, 'lat': 51.5074, 'lon': -0.1278, 'hsys': 'P'},
};

const _sizes = <String, Size>{
  'phone': Size(360, 800),
  'desktop': Size(1280, 800),
};

const _modes = <(String, double)>[('ta', 1.6), ('ar', 1.6), ('en', 2.0)];

bool _isOverflow(FlutterErrorDetails d) {
  final s = d.exceptionAsString();
  return s.contains('overflowed') || s.contains('OVERFLOWING');
}

/// The first "relevant error-causing widget" line, so a failure points at code.
String _where(FlutterErrorDetails d) {
  final text = d.toString();
  final m = RegExp(r'file://\S*/lib/\S+').firstMatch(text);
  return m?.group(0) ?? d.exceptionAsString().split('\n').first;
}

void main() {
  tearDown(() {
    AppThemeController.instance.setActiveLanguage('en', persistToRust: false);
    AppThemeController.instance.resetForTest();
  });

  for (final (route, args) in _screens) {
    for (final MapEntry(key: sizeName, value: size) in _sizes.entries) {
      for (final (lang, scale) in _modes) {
        testWidgets('$route fits in $lang at ${scale}x on $sizeName', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(() {
            tester.view.reset();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          });
          AppThemeController.instance.setActiveLanguage(lang, persistToRust: false);

          final overflows = <String>{};
          final others = <String>[];
          final previous = FlutterError.onError;
          FlutterError.onError = (d) {
            if (const bool.fromEnvironment('OVERFLOW_VERBOSE')) debugPrint(d.toString());
            if (_isOverflow(d)) {
              overflows.add(_where(d));
            } else {
              others.add(d.exceptionAsString().split('\n').first);
            }
          };
          try {
            await tester.pumpWidget(MaterialApp(
              theme: AppTheme.themeData,
              locale: languageOptionFor(lang).locale,
              supportedLocales: kParabolaSupportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              onGenerateRoute: buildParabolaRoute,
              onGenerateInitialRoutes: (_) =>
                  [buildParabolaRoute(RouteSettings(name: route, arguments: args))!],
            ));
            for (var i = 0; i < 6; i++) {
              await tester.pump(const Duration(milliseconds: 200));
            }
            // Unmount inside the guard so dispose-time errors are counted too.
            await tester.pumpWidget(const SizedBox.shrink());
          } finally {
            FlutterError.onError = previous;
          }
          expect(overflows, isEmpty, reason: 'Overflowing widgets:\n${overflows.join('\n')}');
          expect(others, isEmpty, reason: 'Other errors:\n${others.join('\n')}');
        });
      }
    }
  }
}
