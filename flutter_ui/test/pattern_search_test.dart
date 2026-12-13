import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/pattern_search_screen.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';

void _ensureBridgeInitialized() {
  if (ParabolaBridge.isAvailable) {
    ParabolaBridge();
  }
}

void main() {
  setUpAll(() {
    _ensureBridgeInitialized();
  });

  group('All-Time Celestial Pattern Search, Moon-Phase Separation & Push Alerts', () {
    testWidgets(
      'PatternSearchScreen renders at 360x800 mobile and 1280x800 desktop, splits by Moon phases, and opens Knowledgebase',
      (WidgetTester tester) async {
        for (final size in const [Size(360, 800), Size(1280, 800)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: const PatternSearchScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('PATTERN & RETURN SEARCH'), findsOneWidget);
          final listScrollable = find
              .descendant(
                of: find.byKey(const Key('pattern_search_list')),
                matching: find.byType(Scrollable),
              )
              .first;
          final switchFinder =
              find.byKey(const Key('separate_by_moon_phase_switch'));
          await tester.scrollUntilVisible(
            switchFinder,
            180.0,
            scrollable: listScrollable,
          );
          expect(switchFinder, findsOneWidget);

          final runBtnFinder = find.byKey(const Key('run_pattern_search_btn'));
          await tester.scrollUntilVisible(
            runBtnFinder,
            180.0,
            scrollable: listScrollable,
          );
          expect(runBtnFinder, findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        // Now exercise live FFI all-time search + Separate by Moon Phases + KB modal
        if (!ParabolaBridge.isAvailable) return;

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const PatternSearchScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final listScrollableDesktop = find
            .descendant(
              of: find.byKey(const Key('pattern_search_list')),
              matching: find.byType(Scrollable),
            )
            .first;

        // Enable Separate by Moon Phases
        final desktopSwitch =
            find.byKey(const Key('separate_by_moon_phase_switch'));
        await tester.scrollUntilVisible(
          desktopSwitch,
          150.0,
          scrollable: listScrollableDesktop,
        );
        await tester.tap(desktopSwitch);
        await tester.pump();

        // Scroll back to preset strip and tap Saturn-Pluto preset (auto-triggers search)
        final saturnPreset = find.text('Saturn–Pluto (♄☌♇)');
        await tester.scrollUntilVisible(
          saturnPreset,
          -150.0,
          scrollable: listScrollableDesktop,
        );
        await tester.tap(saturnPreset);
        await tester.pumpAndSettle();

        // Scroll down to inspect results banner and Moon-Phase grouped ExpansionTiles
        // (note '🌑 New Moon' / '🌕 Full Moon' also exist above in FilterChips, so scope
        // phase assertions to ExpansionTile headers in the grouped results section).
        final matchesBanner = find.textContaining('MATCHES');
        await tester.scrollUntilVisible(
          matchesBanner,
          300.0,
          maxScrolls: 100,
          scrollable: listScrollableDesktop,
        );
        expect(matchesBanner, findsOneWidget);

        final newMoonGroup = find.descendant(
          of: find.byType(ExpansionTile),
          matching: find.text('🌑 New Moon'),
        );
        await tester.scrollUntilVisible(
          newMoonGroup,
          300.0,
          maxScrolls: 100,
          scrollable: listScrollableDesktop,
        );
        expect(newMoonGroup, findsOneWidget);

        final fullMoonGroup = find.descendant(
          of: find.byType(ExpansionTile),
          matching: find.text('🌕 Full Moon'),
        );
        await tester.scrollUntilVisible(
          fullMoonGroup,
          300.0,
          maxScrolls: 100,
          scrollable: listScrollableDesktop,
        );
        expect(fullMoonGroup, findsOneWidget);

        // Scroll back up to results header banner and open Saturn–Pluto Knowledgebase guide
        await tester.scrollUntilVisible(
          matchesBanner,
          -300.0,
          maxScrolls: 100,
          scrollable: listScrollableDesktop,
        );
        final kbChip = find.textContaining('Saturn–Pluto Synodic Cycle').first;
        await tester.ensureVisible(kbChip);
        await tester.tap(kbChip);
        await tester.pumpAndSettle();

        expect(find.text('ASTRONOMICAL MECHANICS'), findsOneWidget);
        expect(find.textContaining('kb://cycles/saturn-pluto'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Saturn Return approaching alert triggers push notification with Knowledgebase deep link',
      (WidgetTester tester) async {
        if (!ParabolaBridge.isAvailable) return;

        // Natal-return scanning samples Chiron, which is resolved from the
        // mounted ephemeris pack. Probe it directly: an unmounted pack yields
        // NaN and the scan correctly skips every case.
        final chironProbe = ParabolaBridge()
            .getChartPlanetsBatch(const [2461213.0], bodyIds: const [15]);
        final chironLon = (chironProbe['Chiron']?.first['lon'] as num?)?.toDouble();
        if (chironLon == null || !chironLon.isFinite) {
          // ignore: avoid_print
          print('ACCEPTED: Saturn Return alert test skipped — '
              'no centaur ephemeris mounted');
          return;
        }

        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Pick a birth date ~29.02 years prior to now so Saturn Return is about to begin inside next 365d
        final targetBirth =
            DateTime.now().toUtc().subtract(const Duration(days: 10600));
        final created = ParabolaBridge().createCase(
          title: 'Test Saturn Return Subject',
          category: 'person',
          initialChart: {
            'label': 'Natal Chart',
            'role': 'natal',
            'year': targetBirth.year,
            'month': targetBirth.month,
            'day': targetBirth.day,
            'timeType': 'NOON',
          },
        );
        expect(created, isNotNull);
        final caseId = created!['id'] as String;
        addTearDown(() {
          try {
            ParabolaBridge().deleteCase(caseId);
            for (final entry in ParabolaBridge().listTrash()) {
              if (entry['caseId'] == caseId) {
                final tid = entry['trashId'] as String?;
                if (tid != null) ParabolaBridge().purgeTrashItem(tid);
              }
            }
          } catch (_) {}
        });

        String? sentTitle;
        String? sentBody;
        String? sentDeepLink;
        ParabolaPlatformService.instance.dispatchNotificationOverride = ({
          required String title,
          required String body,
          String? deepLinkUri,
        }) async {
          sentTitle = title;
          sentBody = body;
          sentDeepLink = deepLinkUri;
          return true;
        };
        addTearDown(() {
          ParabolaPlatformService.instance.dispatchNotificationOverride = null;
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: PatternSearchScreen(
              initialTab: 1,
              caseId: caseId,
              caseTitle: 'Test Saturn Return Subject',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Saturn Return'), findsWidgets);
        final saturnCard = find
            .ancestor(
              of: find.textContaining('Saturn Return • Test Saturn Return Subject'),
              matching: find.byType(Card),
            )
            .first;
        final pushBtn = find.descendant(
          of: saturnCard,
          matching: find.text('Send Push Notification'),
        );
        expect(pushBtn, findsOneWidget);
        await tester.ensureVisible(pushBtn);
        await tester.tap(pushBtn);
        await tester.pumpAndSettle();

        expect(sentTitle, isNotNull);
        expect(sentTitle, contains('Saturn Return'));
        expect(sentBody, isNotNull);
        expect(sentDeepLink, isNotNull);
        expect(sentDeepLink, startsWith('parabola://v1/knowledge/'));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DashboardScreen ASPECT SEARCH pill navigates cleanly to PatternSearchScreen at 360x800',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(const ParabolaApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final pill = find.byKey(const Key('dashboard_aspect_search_btn'));
        expect(pill, findsOneWidget);
        await tester.tap(pill);
        await tester.pumpAndSettle();

        expect(find.text('PATTERN & RETURN SEARCH'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
