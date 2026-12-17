import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/desktop_widget/desktop_chart_widget_app.dart';
import 'package:flutter_ui/desktop_widget/desktop_widget_host.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/theme.dart';

/// Desktop chart widget mode (`--parabola-widget`): wheel, bi-wheel toggle,
/// refresh timer, Semantics summary, and no screen-reader spam per tick.
void main() {
  final fixed = DateTime.utc(2026, 12, 10, 14, 5, 10);

  Map<String, dynamic> frame(Map<String, dynamic> req) => {
        'summary': req['transits'] == true
            ? 'Natal chart of Ada with transits for 14:05: Moon in Libra conjunct natal Venus.'
            : 'Natal chart of Ada: Sun in Aries.',
        'generated_jd': req['jd_ut'],
        'next_change_jd': (req['jd_ut'] as double) + 1.0, // far away: ticks stay quiet
        'planets': [
          {'name': 'Sun', 'lon': 14.0},
          {'name': 'Venus', 'lon': 190.0},
        ],
        'cusps': const <double>[],
        'aspects': const [],
        'transit_planets': req['transits'] == true
            ? [
                {'name': 'Moon', 'lon': 191.0}
              ]
            : const [],
        'cross_aspects': const [],
      };

  late List<Map<String, dynamic>> calls;
  Map<String, dynamic> render(Map<String, dynamic> req) {
    calls.add(req);
    return frame(req);
  }

  setUp(() => calls = []);

  Future<void> pump(WidgetTester tester, Map<String, dynamic> cfg,
      {ValueChanged<Map<String, dynamic>>? onChanged}) async {
    await tester.pumpWidget(DesktopChartWidgetApp(
      config: cfg,
      render: render,
      clock: () => fixed,
      onConfigChanged: onChanged,
    ));
    await tester.pump();
  }

  ChartWheelPainter painter(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((c) => c.painter)
      .whereType<ChartWheelPainter>()
      .single;

  testWidgets('renders the bi-wheel with a Semantics summary', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, {'id': 'w1', 'caseId': 'c1', 'transits': true});
    expect(calls.single['transits'], isTrue);
    expect(calls.single['skip_png'], isTrue);
    expect(painter(tester).outerPlanets, hasLength(1));
    expect(
      tester.getSemantics(find.byKey(const Key('desktop_chart_widget_wheel'))),
      matchesSemantics(
        label: 'Natal chart of Ada with transits for 14:05: Moon in Libra conjunct natal Venus.',
        hint: 'Press Enter for the widget menu, R to refresh, T to show or hide transits.',
        isImage: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('menu toggles transits off and persists it', (tester) async {
    Map<String, dynamic>? saved;
    await pump(tester, {'id': 'w1', 'caseId': 'c1', 'transits': true},
        onChanged: (c) => saved = c);
    await tester.tap(find.byKey(const Key('desktop_chart_widget_wheel')),
        buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide transits'));
    await tester.pumpAndSettle();
    expect(calls.last['transits'], isFalse);
    expect(saved?['transits'], isFalse);
    expect(painter(tester).outerPlanets, isEmpty);
  });

  testWidgets('refresh setting drives the timer', (tester) async {
    await pump(tester,
        {'id': 'w1', 'refresh': 'interval', 'refreshSeconds': 30});
    final state = tester.state<DesktopChartWidgetViewState>(
        find.byType(DesktopChartWidgetView));
    expect(state.timerPeriod, const Duration(seconds: 30));
    expect(calls, hasLength(1));
    await tester.pump(const Duration(seconds: 30));
    expect(calls, hasLength(2));
    expect(calls.last['now_sky'], isTrue);

    await pump(tester, {'id': 'w1', 'refresh': 'live'});
    expect(state.timerPeriod, const Duration(seconds: 1));
  });

  testWidgets('live ticks never announce; explicit refresh does once',
      (tester) async {
    final announced = AppThemeController.instance.recentAnnouncements;
    announced.clear();
    await pump(tester, {'id': 'w1', 'refresh': 'live'});
    await tester.pump(const Duration(seconds: 5));
    // Same minute and next_change_jd far ahead: no repaint, no speech.
    expect(calls, hasLength(1));
    expect(announced, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    expect(calls, hasLength(2));
    expect(announced, ['Natal chart of Ada: Sun in Aries.']);
  });

  test('widget flag parsing and autostart entry', () {
    expect(DesktopWidgetHost.widgetIdFromArgs(['--parabola-widget=abc']), 'abc');
    expect(DesktopWidgetHost.widgetIdFromArgs(['--parabola-widget']), '');
    expect(DesktopWidgetHost.widgetIdFromArgs(['--new-window']), isNull);
    final entry = DesktopWidgetHost.autostartEntry('abc', 'Ada', '/opt/my app/flutter_ui');
    expect(entry, contains('Exec="/opt/my app/flutter_ui" --parabola-widget=abc\n'));
    expect(entry, startsWith('[Desktop Entry]\nType=Application\n'));
  });

  test('the real core renders a sky-now frame with positions', () {
    final f = ParabolaBridge().renderChartWheel({
      'now_sky': true,
      'jd_ut': 2461385.0,
      'size': 200,
      'skip_png': true,
    });
    expect(f['summary'], startsWith('Sky now at 12:00'));
    expect((f['planets'] as List), isNotEmpty);
    expect(f['next_change_jd'], greaterThan(2461385.0));
  }, skip: !ParabolaBridge.isAvailable);
}
