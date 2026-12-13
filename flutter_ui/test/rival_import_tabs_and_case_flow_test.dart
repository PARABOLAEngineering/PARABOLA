import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/case_workspace_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/mass_import_screen.dart';
import 'package:flutter_ui/screens/tabbed_chart_workspace_screen.dart';
import 'package:flutter_ui/services/assistant_extract_service.dart';
import 'package:flutter_ui/services/case_tab_session.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';

Future<void> _pumpFrames(WidgetTester tester, {int count = 6}) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  group('Rival Mass Import, AI Extract, Multi-Tab Workspace & Case Sorting', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
      ParabolaPlatformService.instance.resetTestOverrides();
      AssistantExtractService.instance.resetForTest();
      CaseTabSessionManager.instance.resetForTest();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
      ParabolaPlatformService.instance.resetTestOverrides();
      AssistantExtractService.instance.resetForTest();
      CaseTabSessionManager.instance.resetForTest();
    });

    testWidgets(
      '1. MassImportScreen 3 tabs, AI prompt copy, and smart single-chart open as unsaved tab (360x800)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            routes: {
              '/': (_) => const MassImportScreen(),
              '/tabbed_charts': (_) => const TabbedChartWorkspaceScreen(),
              '/chart_view': (_) => const ChartViewScreen(),
              '/mass_import': (_) => const MassImportScreen(),
            },
          ),
        );
        await _pumpFrames(tester);

        expect(find.byKey(const Key('mass_import_screen')), findsOneWidget);
        expect(find.byKey(const Key('mass_import_tab_files')), findsOneWidget);
        expect(find.byKey(const Key('mass_import_tab_paste')), findsOneWidget);
        expect(
            find.byKey(const Key('mass_import_tab_assistant')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // AI / Webpage tab
        await tester.tap(find.byKey(const Key('mass_import_tab_assistant')));
        await _pumpFrames(tester, count: 8);
        await tester.ensureVisible(
            find.byKey(const Key('assistant_copy_prompt_btn')));
        await _pumpFrames(tester, count: 4);
        expect(find.byKey(const Key('assistant_copy_prompt_btn')),
            findsOneWidget);
        await tester.tap(find.byKey(const Key('assistant_copy_prompt_btn')));
        await _pumpFrames(tester);
        expect(tester.takeException(), isNull);

        // Paste tab -> single chart JSON -> Smart open directly unsaved
        await tester.tap(find.byKey(const Key('mass_import_tab_paste')));
        await _pumpFrames(tester);
        await tester.enterText(
          find.byKey(const Key('mass_import_paste_field')),
          '''{
  "schema": "parabola-extract-v1",
  "charts": [
    {
      "name": "Ada Lovelace",
      "role": "natal",
      "category": "person",
      "year": 1815,
      "month": 12,
      "day": 10,
      "timeType": "EXACT",
      "timeStr": "13:00:00",
      "locationName": "London, UK",
      "lat": 51.5074,
      "lon": -0.1278
    }
  ]
}''',
        );
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('mass_import_parse_paste_btn')));
        await _pumpFrames(tester);

        expect(find.byKey(const Key('mass_import_commit_btn')), findsOneWidget);
        await tester.tap(find.byKey(const Key('mass_import_commit_btn')));
        await _pumpFrames(tester, count: 8);

        expect(find.byKey(const Key('tabbed_chart_workspace_screen')),
            findsOneWidget);
        expect(find.byKey(const Key('chart_save_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_case_chip')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Unsaved Chart -> Save / Attach to New Case -> Case Chip -> Unattach returns to Unsaved',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const ChartViewScreen(
              initialArgs: {
                'label': 'Unsaved Quick Cast',
                'location': 'Paris, France',
                'hasLocation': true,
                'chartData': {
                  'jdUt': 2451545.0,
                  'lat': 48.8566,
                  'lon': 2.3522,
                  'hsys': 'W',
                },
              },
            ),
          ),
        );
        await _pumpFrames(tester, count: 8);

        expect(find.byKey(const Key('chart_save_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_case_chip')), findsNothing);

        await tester.tap(find.byKey(const Key('chart_save_btn')));
        await _pumpFrames(tester);

        await tester.enterText(
          find.byKey(const Key('attach_new_case_title_field')),
          'Curie Dossier',
        );
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('confirm_attach_new_case_btn')));
        await _pumpFrames(tester, count: 6);

        expect(find.byKey(const Key('chart_case_chip')), findsOneWidget);
        expect(find.textContaining('Curie Dossier'), findsWidgets);
        expect(find.byKey(const Key('chart_case_manage_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_save_btn')), findsNothing);

        // Now unattach back into an unsaved tab
        await tester.tap(find.byKey(const Key('chart_case_manage_btn')));
        await _pumpFrames(tester);
        await tester.ensureVisible(find.byKey(const Key('unattach_chart_btn')));
        await _pumpFrames(tester, count: 2);
        await tester.tap(find.byKey(const Key('unattach_chart_btn')));
        await _pumpFrames(tester, count: 6);

        expect(find.byKey(const Key('chart_save_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_case_chip')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. TabbedChartWorkspaceScreen hosts 3+ open tabs smoothly on 360x800 phone and 1280x800 desktop',
      (WidgetTester tester) async {
        final session = CaseTabSessionManager.instance;
        final t1 = session.openOrFocusTab(
          caseId: 'case_multi',
          caseTitle: 'Multi Tab Case',
          chartId: 'c1',
          label: 'Natal Base',
          isSaved: true,
          chartArgs: const {
            'caseId': 'case_multi',
            'caseTitle': 'Multi Tab Case',
            'chartId': 'c1',
            'label': 'Natal Base',
            'hasLocation': true,
            'chartData': {'jdUt': 2451545.0, 'lat': 51.5, 'lon': -0.1},
          },
        );
        final t2 = session.openOrFocusTab(
          caseId: 'case_multi',
          caseTitle: 'Multi Tab Case',
          chartId: 'c2',
          label: 'Solar Return 2025',
          isSaved: true,
          chartArgs: const {
            'caseId': 'case_multi',
            'caseTitle': 'Multi Tab Case',
            'chartId': 'c2',
            'label': 'Solar Return 2025',
            'hasLocation': true,
            'chartData': {'jdUt': 2460676.5, 'lat': 51.5, 'lon': -0.1},
          },
        );
        final t3 = session.openOrFocusTab(
          caseId: 'case_multi',
          caseTitle: 'Multi Tab Case',
          chartId: 'c3',
          label: 'Mars Kazimi Transit',
          isSaved: false,
          chartArgs: const {
            'caseId': 'case_multi',
            'caseTitle': 'Multi Tab Case',
            'chartId': 'c3',
            'label': 'Mars Kazimi Transit',
            'hasLocation': false,
            'chartData': {'jdUt': 2460700.0},
          },
        );

        // Phone 360x800
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: TabbedChartWorkspaceScreen(
              initialRouteArgs: {
                'caseId': 'case_multi',
                'caseTitle': 'Multi Tab Case',
                'focusTabId': t2.tabId,
              },
            ),
          ),
        );
        await _pumpFrames(tester, count: 8);

        expect(find.byKey(const Key('case_chart_tab_strip')), findsOneWidget);
        expect(find.byKey(const Key('case_chart_tab_switcher_btn')),
            findsOneWidget);
        expect(find.byKey(const Key('case_chart_add_tab_btn')), findsOneWidget);
        expect(session.activeIndexFor('case_multi'), equals(1));

        await tester.tap(find.byKey(Key('case_chart_tab_${t1.tabId}')));
        await _pumpFrames(tester);
        expect(session.activeIndexFor('case_multi'), equals(0));

        // Open switcher sheet and jump to tab 3
        await tester.tap(find.byKey(const Key('case_chart_tab_switcher_btn')));
        await _pumpFrames(tester);
        expect(find.text('Open Chart Tabs (3)'), findsOneWidget);
        await tester.tap(find.text('Mars Kazimi Transit').last);
        await _pumpFrames(tester);
        expect(session.activeIndexFor('case_multi'), equals(2));

        // Close tab 3 via close button on strip
        await tester.ensureVisible(find.byKey(Key('close_tab_${t3.tabId}')));
        await _pumpFrames(tester, count: 2);
        await tester.tap(find.byKey(Key('close_tab_${t3.tabId}')));
        await _pumpFrames(tester);
        expect(session.tabsFor('case_multi').length, equals(2));
        expect(tester.takeException(), isNull);

        // Switch viewport to 1280x800 desktop
        tester.view.physicalSize = const Size(1280, 800);
        await _pumpFrames(tester, count: 6);
        expect(find.byKey(const Key('chart_desktop_wide_layout')), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Deriving charts inside a Case auto-saves to Case; outside a Case stays unsaved',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String targetCaseId = 'case_derive_owner';
        String sourceChartId = 'natal_1';
        final hasIsolatedVault = ParabolaBridge.isAvailable &&
            Platform.environment.containsKey('PARABOLA_VAULT_DIR');
        if (hasIsolatedVault) {
          final created = ParabolaBridge().createCase(
            title: 'Owner Dossier ${DateTime.now().microsecondsSinceEpoch}',
            category: 'person',
            initialChart: const {
              'label': 'Owner Natal',
              'role': 'natal',
              'year': 1990,
              'month': 1,
              'day': 1,
              'timeType': 'EXACT',
              'timeStr': '12:00:00',
              'locationName': 'London, UK',
              'lat': 51.5,
              'lon': -0.1,
              'hsys': 'W',
            },
          );
          if (created != null) {
            targetCaseId = created['id'] as String;
            final charts = (created['charts'] as List?) ?? const [];
            if (charts.isNotEmpty) {
              sourceChartId = (charts.first as Map)['id'] as String;
            }
          }
        }

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            routes: {
              '/tabbed_charts': (_) => const TabbedChartWorkspaceScreen(),
              '/chart_view': (_) => const ChartViewScreen(),
            },
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ElevatedButton(
                        key: const Key('derive_in_case_btn'),
                        onPressed: () {
                          CaseTabSessionManager.instance.deriveChartAndOpenTab(
                            context: ctx,
                            caseId: targetCaseId,
                            caseTitle: 'Owner Dossier',
                            sourceChartId: sourceChartId,
                            label: 'Saturn Return Derived',
                            jdUt: 2451545.5,
                            hasLocation: true,
                          );
                        },
                        child: const Text('Derive In Case'),
                      ),
                      ElevatedButton(
                        key: const Key('derive_outside_case_btn'),
                        onPressed: () {
                          CaseTabSessionManager.instance.deriveChartAndOpenTab(
                            context: ctx,
                            caseId: null,
                            sourceChartId: null,
                            label: 'Scratch Transit Derived',
                            jdUt: 2451546.5,
                            hasLocation: true,
                          );
                        },
                        child: const Text('Derive Outside Case'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        await tester.tap(find.byKey(const Key('derive_in_case_btn')));
        await _pumpFrames(tester, count: 8);
        final savedTabs =
            CaseTabSessionManager.instance.tabsFor(targetCaseId);
        expect(savedTabs.length, equals(1));
        expect(savedTabs.first.isSaved, isTrue);
        expect(savedTabs.first.caseId, equals(targetCaseId));
        if (hasIsolatedVault) {
          final reloaded = ParabolaBridge().getCase(targetCaseId);
          final charts = (reloaded?['charts'] as List?) ?? const [];
          expect(charts.length, equals(2));
        }
        expect(find.byKey(const Key('chart_case_chip')), findsOneWidget);
        expect(tester.takeException(), isNull);

        Navigator.of(tester.element(
                find.byKey(const Key('tabbed_chart_workspace_screen'))))
            .pop();
        await _pumpFrames(tester, count: 12);

        await tester.tap(find.byKey(const Key('derive_outside_case_btn')));
        await _pumpFrames(tester, count: 8);
        final scratchTabs = CaseTabSessionManager.instance.tabsFor(null);
        expect(scratchTabs.length, equals(1));
        expect(scratchTabs.first.isSaved, isFalse);
        expect(find.byKey(const Key('chart_save_btn')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. CaseWorkspaceScreen displays open tabs strip, Move/New Case button & Bulk Sort mode at 360x800',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        CaseTabSessionManager.instance.openOrFocusTab(
          caseId: 'inbox_case_1',
          caseTitle: 'Import Inbox — Janus',
          chartId: 'c_a',
          label: 'Chart Alpha',
          isSaved: true,
          chartArgs: const {
            'caseId': 'inbox_case_1',
            'caseTitle': 'Import Inbox — Janus',
            'chartId': 'c_a',
            'label': 'Chart Alpha',
            'chartData': {'jdUt': 2451545.0, 'lat': 51.5, 'lon': -0.1},
          },
        );

        final fakeCase = <String, dynamic>{
          'id': 'inbox_case_1',
          'title': 'Import Inbox — Janus',
          'category': 'person',
          'summary': 'Imported rival batch ready for sorting.',
          'tags': ['imported', 'janus'],
          'charts': [
            {
              'id': 'c_a',
              'label': 'Chart Alpha',
              'role': 'natal',
              'datePrecision': 'exact_date',
              'dateDisplay': '2000-01-01',
              'timeType': 'EXACT',
              'timeStr': '12:00:00',
              'locationKnown': true,
              'locationName': 'London, UK',
              'hasHouses': true,
              'lat': 51.5,
              'lon': -0.1,
              'jdUt': 2451545.0,
              'hsys': 'W',
            },
            {
              'id': 'c_b',
              'label': 'Chart Beta',
              'role': 'natal',
              'datePrecision': 'exact_date',
              'dateDisplay': '1995-06-15',
              'timeType': 'EXACT',
              'timeStr': '08:30:00',
              'locationKnown': true,
              'locationName': 'Paris, France',
              'hasHouses': true,
              'lat': 48.85,
              'lon': 2.35,
              'jdUt': 2449883.85,
              'hsys': 'W',
            },
          ],
          'notes': const [],
          'zrPages': const [],
          'media': const [],
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: CaseWorkspaceScreen(initialCase: fakeCase),
          ),
        );
        await _pumpFrames(tester, count: 6);

        expect(find.byKey(const Key('case_open_tabs_strip')), findsOneWidget);
        expect(
            find.byKey(const Key('case_charts_sort_mode_btn')), findsOneWidget);
        expect(find.byKey(const Key('case_chart_move_c_a')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('case_charts_sort_mode_btn')));
        await _pumpFrames(tester);
        expect(find.byKey(const Key('bulk_select_chart_c_a')), findsOneWidget);

        await tester.tap(find.byKey(const Key('bulk_select_chart_c_a')));
        await _pumpFrames(tester);
        expect(
            find.byKey(const Key('case_bulk_sort_apply_btn')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
