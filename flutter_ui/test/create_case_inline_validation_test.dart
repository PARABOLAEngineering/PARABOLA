import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';

void main() {
  testWidgets('date field validates inline instead of via snackbar',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
    await tester.pump();

    final dateField = find.byKey(const ValueKey('field_date'));

    await tester.enterText(dateField, 'not-a-date');
    await tester.pump();
    expect(find.text('Use YYYY-MM-DD HH:MM'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.enterText(dateField, '1990-05-01 12:00');
    await tester.pump();
    expect(find.text('Use YYYY-MM-DD HH:MM'), findsNothing);
  });

  testWidgets('date precision switch revalidates the same text',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
    await tester.pump();

    final dateField = find.byKey(const ValueKey('field_date'));
    await tester.enterText(dateField, '1990');
    await tester.pump();
    expect(find.text('Use YYYY-MM-DD HH:MM'), findsOneWidget);

    await tester.ensureVisible(find.text('Year Only'));
    await tester.pump();
    await tester.tap(find.text('Year Only'));
    await tester.pump();
    expect(find.text('Use YYYY-MM-DD HH:MM'), findsNothing);
  });
}
