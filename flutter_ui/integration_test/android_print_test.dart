// The system print dialog opens on a real PDF made by the app.
//   PARABOLA_ANDROID_TEST=integration_test/android_print_test.dart scripts/android_matrix_test.sh
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/print/print_document.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a printed page reaches the Android print dialog', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('print'))));
    final layout = PrintLayout(
      job: const PrintJob(title: 'Print check', sections: [
        PrintSection('A', [PrintHeading('Print check'), PrintTable(['Body', 'Position'], [['Sun', '03°31\' Cancer']])]),
      ]),
      paper: PrintPaper.a4,
      landscape: false,
      footer: (p, n) => '$p/$n',
    );
    final file = File('${Directory.systemTemp.path}/print_check.pdf')..writeAsBytesSync((await layout.toPdf())!);
    expect(await ParabolaPlatformService.instance.printPdf(file.path, title: 'Print check'), PrintOutcome.dialog);
    expect(await ParabolaPlatformService.instance.printPdf('/nowhere.pdf', title: 'x'), isNot(PrintOutcome.dialog));
    // Long enough for the dialog to ask for the document (and for a screenshot).
    await Future<void>.delayed(const Duration(seconds: int.fromEnvironment('HOLD', defaultValue: 10)));
  });
}
