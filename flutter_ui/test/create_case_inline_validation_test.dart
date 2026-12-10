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
    expect(find.textContaining('Try a date and time'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.enterText(dateField, '1990-05-01 12:00');
    await tester.pump();
    expect(find.textContaining('Try a date and time'), findsNothing);
  });

  testWidgets('date precision switch revalidates the same text',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
    await tester.pump();

    final dateField = find.byKey(const ValueKey('field_date'));
    await tester.enterText(dateField, '1990');
    await tester.pump();
    expect(find.textContaining('Try a date and time'), findsOneWidget);

    await tester.ensureVisible(find.text('Year Only'));
    await tester.pump();
    await tester.tap(find.text('Year Only'));
    await tester.pump();
    expect(find.textContaining('Try a date and time'), findsNothing);
  });

  testWidgets('everyday date text is accepted and read back for checking',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
    await tester.pump();
    final dateField = find.byKey(const ValueKey('field_date'));
    await tester.enterText(dateField, 'Jul 14 1995 6:12 pm');
    await tester.pump();
    expect(find.textContaining('Try a date'), findsNothing);
    expect(find.textContaining('Read as Fri, Jul 14, 1995'), findsOneWidget);
    expect(find.textContaining('6:12 PM'), findsOneWidget);
    // Ambiguous numbers say which way they were read.
    await tester.enterText(dateField, '7/8/1995 18:12');
    await tester.pump();
    expect(find.textContaining('Read as'), findsOneWidget);
    expect(find.textContaining('day/month').evaluate().isNotEmpty ||
        find.textContaining('month/day').evaluate().isNotEmpty, isTrue);
  });

  testWidgets('Election is a chart type and relabels the title field',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
    await tester.pump();
    final chip = find.text('ELECTION');
    expect(chip, findsOneWidget);
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('ELECTION TITLE'), findsOneWidget);
    expect(find.text('NATIVE NAME'), findsNothing);
  });
}
