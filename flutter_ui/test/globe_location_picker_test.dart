import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/acg_globe_painter.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/globe_location_picker.dart';

String _coords(WidgetTester t) =>
    t.widget<Text>(find.byKey(const Key('globe_picker_coords'))).data!;

Future<void> _bigView(WidgetTester t) async {
  t.view.physicalSize = const Size(1200, 1000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  group('globe projection inverse', () {
    const size = Size(800, 600);
    for (final cam in const [(0.0, 0.0), (-74.0, 40.0), (139.7, -35.0), (179.0, 80.0)]) {
      for (final zoom in const [1.0, 3.0, 8.0]) {
        test('round trip at center ${cam.$1},${cam.$2} zoom $zoom', () {
          final proj = GlobeProjection.forSize(
              size: size, centerLonDeg: cam.$1, centerLatDeg: cam.$2, zoom: zoom);
          var front = 0, back = 0;
          for (var lat = -85.0; lat <= 85.0; lat += 5.0) {
            for (var lon = -180.0; lon < 180.0; lon += 7.5) {
              final gp = proj.projectLonLat(lon, lat);
              if (gp.nz.abs() < 1e-3) continue; // on the limb either side is fine
              final back2 = proj.unprojectToLonLat(gp.screen);
              if (gp.visible) {
                front++;
                expect(back2, isNotNull);
                expect(back2!.lat, closeTo(lat, 1e-6));
                final dLon = ((back2.lon - lon + 540) % 360) - 180;
                expect(dLon.abs(), lessThan(1e-6));
              } else {
                back++;
                // A hidden point can never come back: its pixel belongs to the front side.
                if (back2 != null) {
                  final dLon = ((back2.lon - lon + 540) % 360) - 180;
                  expect((back2.lat - lat).abs() + dLon.abs(), greaterThan(1e-3));
                }
              }
            }
          }
          expect(front, greaterThan(0));
          if (zoom == 1.0) expect(back, greaterThan(0));
          // Off the disc is rejected.
          expect(proj.unprojectToLonLat(proj.centerPx + Offset(proj.radiusPx + 2, 0)),
              isNull);
        });
      }
    }

    test('DMS formatting', () {
      expect(formatDmsCoord(40.7128, 'N', 'S'), '40°43′N');
      expect(formatDmsCoord(-74.006, 'E', 'W'), '74°00′W');
    });
  });

  group('globe location picker', () {
    PickedLocation? result;

    Future<void> openPicker(WidgetTester t, {double? lat, double? lon}) async {
      await _bigView(t);
      result = null;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => result = await showGlobeLocationPicker(ctx,
                initialLat: lat, initialLon: lon),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    testWidgets('tapping the globe drops a pin with coordinates',
        (t) async {
      await openPicker(t);
      expect(_coords(t), 'No pin yet');
      // The view opens centred on 0°E 20°N: tapping the centre pins it.
      await t.tap(find.byKey(const Key('globe_picker_globe')));
      await t.pump();
      expect(_coords(t), '20°00′N 0°00′E');
      expect(find.textContaining('Time zone:'), findsOneWidget);
    });

    testWidgets('arrow keys nudge the pin and announce it', (t) async {
      await openPicker(t, lat: 40.0, lon: -74.0);
      AppThemeController.instance.recentAnnouncements.clear();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pump();
      expect(_coords(t), '41°00′N 74°00′W');
      final said = AppThemeController.instance.recentAnnouncements.last;
      expect(said, startsWith('41.00° north, 74.00° west'));
      if (ParabolaBridge.isAvailable) expect(said, contains('km'));
      // Globe semantics carry the same value.
      expect(
          t.getSemantics(find.byKey(const Key('globe_picker_globe'))).value,
          said);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(GlobeLocationPicker), findsNothing);
      expect(result, isNull);
    });

    testWidgets('typed coordinates + Enter confirm return a place with a zone',
        (t) async {
      await openPicker(t);
      await t.enterText(find.byKey(const Key('globe_picker_lat')), '40.7128');
      await t.enterText(find.byKey(const Key('globe_picker_lon')), '-74.006');
      await t.tap(find.byKey(const Key('globe_picker_apply_coords')));
      await t.pump();
      expect(_coords(t), '40°43′N 74°00′W');
      await t.tap(find.byKey(const Key('globe_picker_confirm')));
      await t.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.lat, closeTo(40.7128, 1e-9));
      expect(result!.lon, closeTo(-74.006, 1e-9));
      if (ParabolaBridge.isAvailable) {
        expect(result!.timezone, 'America/New_York');
        expect(result!.label, contains('New York'));
      }
    });
  });

  group('create case form', () {
    testWidgets('failed lookup offers the globe, and the pick fills the form',
        (t) async {
      if (!ParabolaBridge.isAvailable) return;
      await _bigView(t);
      Map? popped;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => popped = await Navigator.of(ctx).push<Map>(
              MaterialPageRoute(
                settings: const RouteSettings(arguments: {
                  'editAdHoc': true,
                  'label': 'Test',
                  'editDateStr': '1990-05-01 12:00',
                }),
                builder: (_) => const CreateCaseScreen(),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();

      await t.enterText(find.byKey(const ValueKey('field_location')), 'Qzxqvillezz');
      await t.pump(const Duration(milliseconds: 300));
      final action = find.byKey(const Key('create_case_pick_on_globe'));
      expect(action, findsOneWidget);
      await t.ensureVisible(action);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(find.byType(GlobeLocationPicker), findsOneWidget);
      // The unresolved text is carried over as a search.
      expect(find.textContaining('Qzxqvillezz'), findsWidgets);

      await t.enterText(find.byKey(const Key('globe_picker_lat')), '40.7128');
      await t.enterText(find.byKey(const Key('globe_picker_lon')), '-74.006');
      await t.tap(find.byKey(const Key('globe_picker_apply_coords')));
      await t.pump();
      await t.tap(find.byKey(const Key('globe_picker_confirm')));
      await t.pumpAndSettle();
      expect(find.byType(GlobeLocationPicker), findsNothing);
      expect(find.textContaining('New York'), findsWidgets);
      expect(action, findsNothing);

      final save = find.byType(ElevatedButton).last;
      await t.ensureVisible(save);
      t.widget<ElevatedButton>(save).onPressed!();
      await t.pumpAndSettle();
      expect(popped, isNotNull);
      expect(popped!['lat'], closeTo(40.7128, 1e-9));
      expect(popped!['lon'], closeTo(-74.006, 1e-9));
      expect(popped!['timezone'], 'America/New_York');
      // 12:00 EDT on 1990-05-01 is 16:00 UT.
      expect(popped!['jdUt'], closeTo(2448012.5 + 16 / 24, 1e-4));
    });
  });
}
