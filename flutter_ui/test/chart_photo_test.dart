import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/chart_avatar.dart';

/// Chart profile photos through the real core: set/clear, avatar, fallback, lock.
void main() {
  final skip = !ParabolaBridge.isAvailable;
  late Directory tmp;
  late File png;
  String? caseId;

  Map<String, dynamic> chartOf(Map<String, dynamic>? c) => asMapList(c?['charts']).single;

  Widget app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: child)),
      );

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('chart_photo_test_');
    png = File('${tmp.path}/face.png')
      ..writeAsBytesSync(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=='));
    if (skip) return;
    caseId = ParabolaBridge().createCase(
      title: '__chart_photo_test__',
      category: 'person',
      initialChart: {'id': 'ada', 'label': 'Ada', 'role': 'natal', 'year': 1990, 'month': 1, 'day': 2, 'timeType': 'NOON'},
    )!['id'] as String;
  });

  tearDownAll(() {
    if (caseId != null) ParabolaBridge().deleteCase(caseId!);
    tmp.deleteSync(recursive: true);
    ParabolaPlatformService.instance.pickFilesOverride = null;
  });

  test('set / clear round trip and validation', () {
    final b = ParabolaBridge();
    var c = b.importChartPhoto(caseId: caseId!, chartId: 'ada', sourcePath: png.path, altText: 'Ada smiling');
    final mediaId = ChartPhotoRef.of(chartOf(c))!.mediaId;
    expect(ChartPhotoRef.of(chartOf(c))!.altText, 'Ada smiling');
    expect(() => b.setChartPhoto(caseId: caseId!, chartId: 'ada', mediaId: 'media_404'), throwsStateError);
    expect(() => b.setChartPhoto(caseId: caseId!, chartId: 'ada', mediaId: mediaId, altText: 'x' * 301),
        throwsStateError);
    c = b.setChartPhoto(caseId: caseId!, chartId: 'ada');
    expect(ChartPhotoRef.of(chartOf(c)), isNull);
    c = b.setChartPhoto(caseId: caseId!, chartId: 'ada', mediaId: mediaId, altText: 'Ada at the beach');
    expect(ChartPhotoRef.of(chartOf(c))!.altText, 'Ada at the beach');
    c = b.deleteCaseMedia(caseId: caseId!, mediaId: mediaId);
    expect(ChartPhotoRef.of(chartOf(c)), isNull, reason: 'deleting the image clears the photo');
  }, skip: skip);

  testWidgets('avatar shows the photo with its description, falls back without', (tester) async {
    final c = ParabolaBridge()
        .importChartPhoto(caseId: caseId!, chartId: 'ada', sourcePath: png.path, altText: 'Ada smiling');
    final chart = chartOf(c);
    const fallback = Text('AD');
    await tester.pumpWidget(app(ChartAvatar(caseId: caseId, chart: chart, fallback: fallback)));
    expect(find.bySemanticsLabel('Ada smiling'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('AD'), findsNothing);

    await tester.pumpWidget(app(ChartAvatar(caseId: caseId, chart: {...chart}..remove('photo'), fallback: fallback)));
    expect(find.text('AD'), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    // A locked media item shows a lock, never the image.
    final mediaId = ChartPhotoRef.of(chart)!.mediaId;
    await tester.pumpWidget(app(ChartAvatar(
      key: const Key('locked'),
      caseId: caseId,
      chart: chart,
      media: [
        {'id': mediaId, 'isLocked': true},
      ],
      fallback: fallback,
    )));
    expect(find.bySemanticsLabel('Photo locked'), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    // A locked chart (redacted by the core) shows the usual look.
    await tester.pumpWidget(app(ChartAvatar(caseId: caseId, chart: {...chart, 'isLocked': true}, fallback: fallback)));
    expect(find.text('AD'), findsOneWidget);
  }, skip: skip);

  testWidgets('Spanish default label and the add-photo flow', (tester) async {
    AppThemeController.instance.setActiveLanguage('es', persistToRust: false);
    addTearDown(() => AppThemeController.instance.setActiveLanguage('en', persistToRust: false));
    var c = ParabolaBridge().setChartPhoto(caseId: caseId!, chartId: 'ada');
    ParabolaPlatformService.instance.pickFilesOverride = ({allowMultiple = true, mimeTypes}) async => [
          PickedMediaFile(path: png.path, name: 'face.png', sizeBytes: png.lengthSync(), mimeType: 'image/png'),
        ];
    Map<String, dynamic>? updated;
    await tester.pumpWidget(app(Builder(
      builder: (ctx) => TextButton(
        onPressed: () => showChartPhotoActions(ctx,
            caseId: caseId!, chart: chartOf(c), onChanged: (up) => updated = up),
        child: const Text('go'),
      ),
    ), locale: const Locale('es')));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Describe esta foto'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chart_photo_alt_save')));
    await tester.pumpAndSettle();
    c = updated!;
    final chart = chartOf(c);
    expect(ChartPhotoRef.of(chart)!.altText, isEmpty);

    // Removing it offers an undo that brings the same photo back.
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chart_photo_action_remove')));
    await tester.pumpAndSettle();
    expect(ChartPhotoRef.of(chartOf(updated!)), isNull);
    await tester.tap(find.text('DESHACER'));
    await tester.pumpAndSettle();
    expect(ChartPhotoRef.of(chartOf(updated!))!.mediaId, ChartPhotoRef.of(chart)!.mediaId);

    await tester.pumpWidget(app(ChartAvatar(caseId: caseId, chart: chart, fallback: const Text('AD')),
        locale: const Locale('es')));
    expect(find.bySemanticsLabel('Foto de Ada'), findsOneWidget);
  }, skip: skip);
}
