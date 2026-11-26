import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/aphelion_console_screen.dart';
import 'package:flutter_ui/screens/script_guide_screen.dart';
import 'package:flutter_ui/theme.dart';

void _cleanupCaseCompletely(String? cid) {
  if (cid == null || !ParabolaBridge.isAvailable) return;
  try {
    ParabolaBridge().deleteCase(cid);
    for (final t in ParabolaBridge().listTrash()) {
      if (t['caseId'] == cid && t['trashId'] is String) {
        ParabolaBridge().purgeTrashItem(t['trashId'] as String);
      }
    }
  } catch (_) {}
}

void main() {
  group('Developer Console, PARABOLA Scripting Studio & .pcalc.json Cases', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
    });

    testWidgets(
      'Developer Options strictly gates AphelionConsoleScreen and ScriptGuideScreen',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        AppThemeController.instance.setDeveloperOptionsEnabled(false);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: const AphelionConsoleScreen(initialTab: 1),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Developer Options Required'), findsOneWidget);
        expect(find.byKey(const Key('script_studio_editor')), findsNothing);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: const ScriptGuideScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Enable Developer Options to access the Scripting Guide.'),
          findsOneWidget,
        );

        // Unlock via Developer Options -> both tabs & Scripting Studio appear
        AppThemeController.instance.setDeveloperOptionsEnabled(true);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: const AphelionConsoleScreen(initialTab: 1),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('console_tab_debug')), findsOneWidget);
        expect(find.byKey(const Key('console_tab_scripting')), findsOneWidget);
        expect(find.byKey(const Key('script_studio_editor')), findsOneWidget);
        expect(find.byKey(const Key('script_run_and_open_case_btn')), findsOneWidget);
      },
    );

    testWidgets(
      'Scripting Studio autocomplete, live validation, Run & Open in Case -> Calculations tab & ScriptGuide search',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        AppThemeController.instance.setDeveloperOptionsEnabled(true);

        if (!ParabolaBridge.isAvailable) return;

        final uniqueTitle =
            '__flutter_script_test_${DateTime.now().microsecondsSinceEpoch}';
        String? createdCaseId;
        addTearDown(() => _cleanupCaseCompletely(createdCaseId));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: const AphelionConsoleScreen(initialTab: 1),
          ),
        );
        await tester.pumpAndSettle();

        // Check live validation banner
        expect(find.byKey(const Key('script_validation_banner')), findsOneWidget);
        expect(find.textContaining('Syntax valid'), findsOneWidget);

        // Enter a valid fast scan query + custom title
        final editor = find.byKey(const Key('script_studio_editor'));
        await tester.enterText(
          editor,
          'TITLE "$uniqueTitle"\n'
          'SCAN FROM 2020-01-01 TO 2020-02-01 STEP 2d WHERE aspect(Saturn, Pluto, 0, 2.0)',
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.textContaining('Syntax valid'), findsOneWidget);

        // Verify Dry Run Preview works cleanly without persisting
        await tester.tap(find.byKey(const Key('script_dry_run_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('script_dry_run_card')), findsOneWidget);

        // Run & Open in Case -> saves `.pcalc.json` & opens CaseWorkspaceScreen on Calculations tab
        final casesBefore =
            ParabolaBridge().listCases().map((c) => c['id'] as String).toSet();

        await tester.tap(find.byKey(const Key('script_run_and_open_case_btn')));
        await tester.pumpAndSettle();

        final casesAfter = ParabolaBridge().listCases();
        for (final c in casesAfter) {
          final cid = c['id'] as String;
          if (!casesBefore.contains(cid)) {
            createdCaseId = cid;
          }
        }

        expect(find.byKey(const Key('case_tab_calculations')), findsOneWidget);
        expect(find.textContaining(uniqueTitle), findsWidgets);

        // Verify Script Guide search & recipe catalog cleanly in a fresh keyed MaterialApp
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('script_guide_app'),
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: const ScriptGuideScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final searchField = find.byKey(const Key('script_guide_search_field'));
        expect(searchField, findsOneWidget);
        await tester.enterText(searchField, 'COMPARE ACROSS');
        await tester.pumpAndSettle();
        expect(find.textContaining('COMPARE ACROSS'), findsWidgets);
      },
    );
  });
}
