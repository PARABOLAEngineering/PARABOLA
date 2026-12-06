import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/welcome_flow_screen.dart';
import 'package:flutter_ui/theme.dart';

Future<void> _pumpFrames(WidgetTester tester, {int count = 8}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// Hosts [showWelcomeFlow] on the first frame and exposes the dialog result.
class _WelcomeHost extends StatefulWidget {
  const _WelcomeHost();

  @override
  State<_WelcomeHost> createState() => _WelcomeHostState();
}

class _WelcomeHostState extends State<_WelcomeHost> {
  Future<bool?>? result;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      result = showWelcomeFlow(context, force: true);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
  });

  tearDown(() {
    AppThemeController.instance.resetForTest();
  });

  testWidgets('welcome tour pages advance and finish with Begin', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const _WelcomeHost(),
      ),
    );
    await _pumpFrames(tester, count: 8);

    expect(find.byKey(const Key('welcome_flow')), findsOneWidget);
    expect(find.byKey(const Key('welcome_title_0')), findsOneWidget);
    // The final CTA is only offered on the last page.
    expect(find.text('Begin my journey'), findsNothing);

    for (var page = 1; page < 6; page++) {
      await tester.tap(find.byKey(const Key('welcome_next_btn')));
      await _pumpFrames(tester, count: 8);
      expect(find.byKey(Key('welcome_title_$page')), findsOneWidget);
    }
    expect(find.text('Begin my journey'), findsOneWidget);

    await tester.tap(find.byKey(const Key('welcome_next_btn')));
    await _pumpFrames(tester, count: 10);

    final host = tester.state<_WelcomeHostState>(find.byType(_WelcomeHost));
    expect(await host.result, isTrue);
    expect(find.byKey(const Key('welcome_flow')), findsNothing);
  });

  testWidgets('arrow keys page the tour for keyboard users', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const _WelcomeHost(),
      ),
    );
    await _pumpFrames(tester, count: 8);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _pumpFrames(tester, count: 8);
    expect(find.byKey(const Key('welcome_title_1')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await _pumpFrames(tester, count: 8);
    expect(find.byKey(const Key('welcome_title_0')), findsOneWidget);
  });

  testWidgets('welcome skip closes the tour immediately', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const _WelcomeHost(),
      ),
    );
    await _pumpFrames(tester, count: 8);

    await tester.tap(find.byKey(const Key('welcome_skip_btn')));
    await _pumpFrames(tester, count: 10);

    final host = tester.state<_WelcomeHostState>(find.byType(_WelcomeHost));
    expect(await host.result, isFalse);
    expect(find.byKey(const Key('welcome_flow')), findsNothing);
  });

  testWidgets('first install shows welcome before the investigator sheet',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const DashboardScreen(
          debugEmptyVault: true,
          forceWelcomeFlow: true,
        ),
      ),
    );
    await _pumpFrames(tester, count: 12);

    expect(find.byKey(const Key('welcome_flow')), findsOneWidget);
    expect(find.byKey(const Key('investigator_profile_sheet')), findsNothing);

    await tester.tap(find.byKey(const Key('welcome_skip_btn')));
    await _pumpFrames(tester, count: 12);

    expect(find.byKey(const Key('welcome_flow')), findsNothing);
    expect(
      find.byKey(const Key('investigator_profile_sheet')),
      findsOneWidget,
    );
    expect(
      AppThemeController.instance.investigatorProfile.welcomeCompleted,
      isTrue,
    );
  });

  for (final size in const [Size(320, 568), Size(1280, 800)]) {
    testWidgets('welcome tour renders cleanly at ${size.width}px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const _WelcomeHost(),
        ),
      );
      await _pumpFrames(tester, count: 8);

      expect(find.byKey(const Key('welcome_flow')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('completed welcome is not shown again', (tester) async {
    AppThemeController.instance.markWelcomeCompleted(persistToRust: false);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const DashboardScreen(
          debugEmptyVault: true,
          forceWelcomeFlow: true,
        ),
      ),
    );
    await _pumpFrames(tester, count: 12);

    expect(find.byKey(const Key('welcome_flow')), findsNothing);
    expect(
      find.byKey(const Key('investigator_profile_sheet')),
      findsOneWidget,
    );
  });
}
