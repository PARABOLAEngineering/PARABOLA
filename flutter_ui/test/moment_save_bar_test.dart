import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/moment_save_bar.dart';

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
    // A moment is saved where you are; without a location the core refuses.
    ParabolaBridge().dispatchIntent({
      'SetUserLocation': {'lat': 13.08, 'lon': 80.27, 'location_name': 'Chennai', 'timezone': 'Asia/Kolkata'}
    });
  });

  Future<(BuildContext, List<Map<String, dynamic>>)> host(WidgetTester t, {bool screenReader = false}) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(accessibleNavigation: screenReader), child: child!),
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })),
    ));
    return (ctx, <Map<String, dynamic>>[]);
  }

  String nameOf(Map<String, dynamic> c) => '${c['title'] ?? c['name'] ?? c}';

  testWidgets('saves by itself after the countdown, under the default name', (t) async {
    final (ctx, saved) = await host(t);
    showMomentSaveBar(ctx, onSaved: saved.add);
    await t.pump();
    expect(find.byKey(const Key('moment_save_bar')), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    await t.pump();
    expect(saved, hasLength(1));
    expect(nameOf(saved.single), startsWith('Moment '));
    expect(find.byKey(const Key('moment_save_bar')), findsNothing);
  });

  testWidgets('an offer (opening Here & Now) goes away unsaved', (t) async {
    final (ctx, saved) = await host(t);
    showMomentSaveBar(ctx, autoSave: false, onSaved: saved.add);
    await t.pump();
    expect(find.byKey(const Key('moment_save_bar')), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    await t.pump();
    expect(saved, isEmpty);
    expect(find.byKey(const Key('moment_save_bar')), findsNothing);
  });

  testWidgets('Cancel saves nothing', (t) async {
    final (ctx, saved) = await host(t);
    showMomentSaveBar(ctx, onSaved: saved.add);
    await t.pump();
    await t.tap(find.byKey(const Key('moment_save_cancel')));
    await t.pump(const Duration(seconds: 7));
    expect(saved, isEmpty);
    expect(find.byKey(const Key('moment_save_bar')), findsNothing);
  });

  testWidgets('renaming pauses the countdown and saves under the new name', (t) async {
    final (ctx, saved) = await host(t);
    showMomentSaveBar(ctx, onSaved: saved.add);
    await t.pump();
    await t.tap(find.byKey(const Key('moment_save_name')));
    await t.enterText(find.byKey(const Key('moment_save_name')), 'First rain');
    await t.pump(const Duration(seconds: 10));
    expect(saved, isEmpty, reason: 'typing must stop the timer');
    await t.tap(find.byKey(const Key('moment_save_confirm')));
    await t.pump();
    expect(saved, hasLength(1));
    expect(nameOf(saved.single), contains('First rain'));
  });

  testWidgets('with a screen reader on there is no countdown', (t) async {
    final (ctx, saved) = await host(t, screenReader: true);
    showMomentSaveBar(ctx, onSaved: saved.add);
    await t.pump();
    await t.pump(const Duration(seconds: 30));
    expect(saved, isEmpty);
    expect(find.byKey(const Key('moment_save_bar')), findsOneWidget);
    hideMomentSaveBar();
    await t.pump();
  });
}
