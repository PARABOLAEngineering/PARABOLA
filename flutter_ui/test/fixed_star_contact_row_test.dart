import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/widgets/chart/fixed_star_contact_row.dart';

void main() {
  testWidgets('star contact shows its reading, speaks it, and opens the article',
      (tester) async {
    final handle = tester.ensureSemantics();
    String? opened;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: FixedStarContactRow(
          star: const {'id': 'alf_vir', 'name': 'Spica'},
          contact: const {
            'targetName': 'Sun',
            'orbDeg': 0.4,
            'interpretation': 'Gifts and brilliance.',
            'interpretationSource': 'Ptolemy',
          },
          onOpen: (s) => opened = s,
        ),
      ),
    ));
    expect(find.text('Gifts and brilliance.'), findsOneWidget);
    expect(find.text('Source: Ptolemy'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Sun conjunct Spica.*Gifts and brilliance')),
      findsOneWidget,
    );
    await tester.tap(find.byType(InkWell));
    expect(opened, 'kb://stars/alf_vir');
    handle.dispose();
  });
}
