import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/theme.dart';

Widget _home() => MaterialApp(
      theme: AppTheme.themeData,
      home: const DashboardScreen(debugEmptyVault: true, forceFirstRunPrompt: false),
    );

void main() {
  final hasCore = ParabolaBridge.isAvailable;
  tearDown(() => AppThemeController.instance.resetForTest());

  testWidgets('Home "How cases work" opens the cases guide', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_home());
    await tester.pump(const Duration(milliseconds: 250));
    final btn = find.byKey(const Key('dashboard_how_cases_work_btn'));
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.textContaining('keeping a life'), findsWidgets);
  }, skip: !hasCore);

  testWidgets('Home offers "My chart" setup when no profile is set', (tester) async {
    await tester.pumpWidget(_home());
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('dashboard_my_chart_setup_btn')), findsOneWidget);
  });

  testWidgets('Home "My chart" opens the investigator case', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    AppThemeController.instance.updateInvestigatorProfile(
      const InvestigatorProfileConfig(
          displayName: 'Tester', caseId: 'case-x', promptCompleted: true),
      persistToRust: false,
    );
    Object? args;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: const DashboardScreen(debugEmptyVault: true, forceFirstRunPrompt: false),
      onGenerateRoute: (s) {
        if (s.name == '/case_workspace') {
          args = s.arguments;
          return MaterialPageRoute(builder: (_) => const Text('workspace'), settings: s);
        }
        return null;
      },
    ));
    await tester.pump(const Duration(milliseconds: 250));
    final btn = find.byKey(const Key('dashboard_my_chart_btn'));
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect((args as Map)['caseId'], 'case-x');
  });

  testWidgets('"Open without saving" reaches chart view and creates no case',
      (tester) async {
    final before = ParabolaBridge().listCases().length;
    Map? args;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: const CreateCaseScreen(),
      onGenerateRoute: (s) {
        if (s.name == '/chart_view') {
          args = s.arguments as Map?;
          return MaterialPageRoute(builder: (_) => const Text('chart'), settings: s);
        }
        return null;
      },
    ));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('field_date')), '1990-05-01 12:00');
    await tester.enterText(find.byKey(const ValueKey('field_location')), 'London');
    await tester.pump();
    final btn = find.byKey(const Key('create_case_open_without_saving_btn'));
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(args, isNotNull);
    expect(args!['saveAsCaseInput'], isA<Map>());
    expect(ParabolaBridge().listCases().length, before);
  }, skip: !hasCore);
}
