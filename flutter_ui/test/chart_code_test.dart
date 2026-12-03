import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/chart_code_view.dart';
import 'package:flutter_ui/widgets/qr_share_sheet.dart';

void main() {
  // 1990-03-03 15:30 UT, Madurai.
  const ctx = {'jdUt': 2447954.145833, 'hasLocation': true, 'lat': 9.92, 'lon': 78.12, 'hsys': 'W', 'title': 'Meena'};

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => showQrShareSheet(c, fallbackTitle: 'Meena', stickerContext: ctx, chartInput: const {'label': 'Meena'}),
            child: const Text('Share'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
  }

  testWidgets('a single chart opens on its Chart Code, QR one tap away', (tester) async {
    if (!ParabolaBridge.isAvailable) return;
    await open(tester);
    expect(find.byKey(const Key('chart_code_paint')), findsOneWidget);
    final painter = tester.widget<CustomPaint>(find.byKey(const Key('chart_code_paint'))).painter as ChartCodePainter;
    expect(painter.levels.length, 36);
    expect(painter.levels.where((l) => l == null).length, 1, reason: 'one notch at the Ascendant');
    expect(find.bySemanticsLabel(RegExp('Chart Code for Meena')), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    expect((tester.widget<CustomPaint>(find.byKey(const Key('chart_code_paint'))).painter as ChartCodePainter).style,
        ChartCodeStyle.day);

    await tester.tap(find.text('QR (with notes)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chart_code_paint')), findsNothing);
    expect(find.byKey(const Key('share_mode_switch')), findsOneWidget);
  });
}
