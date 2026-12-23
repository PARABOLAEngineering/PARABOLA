import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/almanac_screen.dart';

/// Two days of March 2026: a fruitful Pisces day under the old Moon, then a Moon entering Aries.
class _FakeSource extends AlmanacSource {
  NotificationPreferences prefs = const NotificationPreferences();
  final requests = <String>[];

  Map<String, dynamic> _day(int d, int sign, String name, String part, String fertility, bool waxing,
          {List<Map<String, dynamic>> jobs = const [], List<Map<String, dynamic>> changes = const []}) =>
      {
        'date': '2026-03-${d.toString().padLeft(2, '0')}',
        'sign': sign,
        'signName': name,
        'bodyPart': part,
        'element': sign == 11 ? 'water' : 'fire',
        'fertility': fertility,
        'phaseDeg': waxing ? 30.0 : 300.0,
        'quarter': waxing ? 1 : 4,
        'waxing': waxing,
        'signChanges': changes,
        'phaseEvents': <Map<String, dynamic>>[],
        'jobs': jobs,
      };

  @override
  Future<List<Map<String, dynamic>>> days(String start, int days, String tz, int? ayanamsa) async {
    requests.add('$start/$days/${ayanamsa ?? 'tropical'}');
    return [
      _day(10, 11, 'Pisces', 'feet', 'fruitful', false, jobs: [
        {
          'job': 'plant_root',
          'score': 5,
          'verdict': 'best',
          'reasons': [
            {'rule': 'dark_root', 'stance': 'favour', 'text': ''},
            {'rule': 'potatoes_nubs', 'stance': 'disputed', 'text': ''},
          ],
        },
        {
          'job': 'harvest',
          'score': -1,
          'verdict': 'avoid',
          'reasons': [
            {'rule': 'harvest_water', 'stance': 'avoid', 'text': ''},
          ],
        },
      ]),
      _day(11, 0, 'Aries', 'head', 'barren', false, changes: [
        {'jdUt': 2461110.9, 'localTime': '07:42', 'fromSign': 11, 'toSign': 0},
      ]),
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> bestDays(String job, String start, int days, String tz, int? ayanamsa) async =>
      job == 'plant_root'
          ? [
              {'date': '2026-03-10', 'score': 5, 'verdict': 'best', 'sign': 11, 'signName': 'Pisces', 'bodyPart': 'feet', 'quarter': 4, 'waxing': false, 'jdStart': 0.0, 'reasons': []},
            ]
          : [];

  @override
  NotificationPreferences loadPrefs() => prefs;

  @override
  NotificationPreferences savePrefs(NotificationPreferences p) => prefs = p;
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  testWidgets('almanac page shows signs, rules, best days and sets a reminder', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _FakeSource();
    await tester.pumpWidget(MaterialApp(
      home: AlmanacScreen(initialDate: DateTime(2026, 3, 10), initialJob: 'plant_root', source: source),
    ));
    await tester.pumpAndSettle();
    expect(source.requests, ['2026-03-01/31/tropical']);

    // The heritage note and the Man of Signs come first.
    expect(find.textContaining('folklore, not growing advice'), findsOneWidget);
    expect(find.text('The signs are in the feet'), findsOneWidget);

    // Screen readers hear the whole day, including the chosen job's verdict.
    expect(find.bySemanticsLabel(RegExp(r'Moon in Pisces\. The signs are in the feet\. Fruitful\. Dark of the Moon.*Best for Plant root crops')),
        findsOneWidget);

    // Rules behind a job, with the disagreement kept.
    await tester.tap(find.byKey(const Key('almanac_job_plant_root')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Less vine, more potatoes'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Sources disagree: .*toe-like nubs')), findsOneWidget);
    expect(find.text('Better to wait'), findsOneWidget);

    // Best days list, then the next day's ingress.
    expect(find.byKey(const Key('almanac_best_2026-03-10')), findsOneWidget);
    await tester.tap(find.byKey(const Key('almanac_day_11')));
    await tester.pumpAndSettle();
    expect(find.text('The Moon enters Aries at 07:42'), findsOneWidget);

    // Alert me: turns the category on and stores the job.
    await tester.ensureVisible(find.byKey(const Key('almanac_alert_switch')));
    await tester.tap(find.byKey(const Key('almanac_alert_switch')));
    await tester.pump();
    expect(source.prefs.categories.almanac, isTrue);
    expect(source.prefs.almanacJobs, ['plant_root']);
    expect(source.prefs.toJson()['almanacJobs'], ['plant_root']);

    // Sidereal setting reloads the month with an ayanamsa.
    await tester.tap(find.byKey(const Key('almanac_zodiac_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Sidereal signs'));
    await tester.pumpAndSettle();
    expect(source.prefs.almanacSiderealAyanamsa, isNotNull);
    expect(source.requests.last, endsWith('/${source.prefs.almanacSiderealAyanamsa}'));
  });

  testWidgets('a phone-width month lays out without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: AlmanacScreen(initialDate: DateTime(2026, 3, 10), source: _FakeSource()),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('almanac_day_10')), findsOneWidget);
  });

  test('the real core returns almanac pages and best days', () async {
    if (!ParabolaBridge.isAvailable) return; // Needs libparabola; skipped without it.
    const src = AlmanacSource();
    final days = await src.days('2026-01-01', 31, 'UTC', null);
    expect(days, hasLength(31));
    // Full Moon 2026-01-03 10:03 UT.
    final full = days.firstWhere((d) => d['date'] == '2026-01-03');
    expect((full['phaseEvents'] as List).single['kind'], 'full_moon');
    expect(days.every((d) => (d['jobs'] as List).length == kAlmanacJobs.length), isTrue);
    final best = await src.bestDays('plant_root', '2026-01-01', 60, 'UTC', null);
    expect(best, isNotEmpty);
    expect(best.every((b) => b['waxing'] == false), isTrue);
  });

  test('notification preferences round-trip the almanac fields', () {
    final p = NotificationPreferences.fromJson({
      'categories': {'almanac': true},
      'almanacJobs': ['weed'],
      'almanacSiderealAyanamsa': 1,
    });
    expect(p.categories.almanac, isTrue);
    expect(p.almanacJobs, ['weed']);
    expect(p.copyWith(almanacSiderealAyanamsa: null).almanacSiderealAyanamsa, isNull);
    expect(p.copyWith(horizonDays: 9).almanacSiderealAyanamsa, 1);
    expect(const NotificationPreferences().categories.almanac, isFalse);
    expect(NotificationPreferences.fromJson(p.toJson()).toJson(), p.toJson());
  });
}
