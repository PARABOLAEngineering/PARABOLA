import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/widgets/chart/sky_visibility_line.dart';

Widget _host(Map<String, dynamic> pheno) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SkyVisibilityLine(pheno: pheno)),
    );

void main() {
  testWidgets('shows real visibility and the phasis with one Semantics label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host({
      'actuallyVisible': true,
      'visibilityMarginMag': 2.34,
      'phasis': {'kind': 'heliacal_rising', 'jdUt': 2459598.5, 'daysFromChart': 3.0},
    }));
    expect(find.byKey(const Key('sky_visibility_line')), findsOneWidget);
    expect(find.textContaining('2.3 mag above'), findsOneWidget);
    expect(find.textContaining('heliacal rising'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Phasis: heliacal rising')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('says when the body cannot be seen, and is silent without a place', (tester) async {
    await tester.pumpWidget(_host({'actuallyVisible': false}));
    expect(find.textContaining('Not visible from here'), findsOneWidget);
    await tester.pumpWidget(_host({'phaseLabel': 'Full'}));
    expect(find.byKey(const Key('sky_visibility_line')), findsNothing);
  });
}
