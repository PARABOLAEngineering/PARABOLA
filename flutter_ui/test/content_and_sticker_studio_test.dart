import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(AppThemeController.instance.resetForTest);
  tearDown(() => ParabolaPlatformService.instance.stageNativeStickerPackOverride = null);

  Future<void> open(WidgetTester t, String route, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      onGenerateRoute: buildParabolaRoute,
      initialRoute: route,
    ));
    await t.pumpAndSettle();
  }

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('Create & Share hub saves share defaults at ${size.width}', (t) async {
      await open(t, '/content_studio', size);
      expect(find.byKey(const Key('studio_stickers_row')), findsOneWidget);
      expect(find.byKey(const Key('studio_motion_row')), findsOneWidget);
      final notes = find.byKey(const Key('share_default_notes'));
      // The hub is a lazy list; scroll the switch into being before tapping it.
      await t.scrollUntilVisible(notes, 200, scrollable: find.byType(Scrollable).first);
      await t.tap(notes);
      await t.pump();
      final d = AppThemeController.instance.workspacePreferences.shareDefaults;
      expect(d.includeNotes, isFalse);
      expect(d.stickerDieCut, isTrue);
    });

    testWidgets('Sticker Studio customises and adds to the pack at ${size.width}', (t) async {
      if (!ParabolaBridge.isAvailable) return;
      var staged = 0;
      ParabolaPlatformService.instance.stageNativeStickerPackOverride = ({
        required double jdUt,
        bool hasLocation = true,
        double lat = 0,
        double lon = 0,
        String hsys = 'W',
        String? title,
      }) async {
        staged++;
        return {'items': const []};
      };
      await open(t, '/sticker_studio', size);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('studio_preview')), findsOneWidget);

      // The phone layout's list is lazy: scroll a control in before using it.
      Future<void> reveal(Finder f) =>
          t.dragUntilVisible(f, find.byType(ListView).last, const Offset(0, -150));

      // Unsupported characters are dropped and text is uppercased.
      await reveal(find.byKey(const Key('studio_banner')));
      await t.enterText(find.byKey(const Key('studio_banner')), 'send help 🙏');
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('SEND HELP '), findsOneWidget);

      final icon = find.byKey(const Key('studio_icon_glyph_mercury'));
      await reveal(icon);
      await t.tap(icon);
      await t.pump();
      final add = find.byKey(const Key('studio_add_to_pack_btn'));
      await reveal(add);
      await t.tap(add);
      await t.pumpAndSettle();

      final mine = AppThemeController.instance.workspacePreferences.customStickers;
      expect(mine, hasLength(1));
      expect(mine.single['banner'], 'SEND HELP');
      expect(mine.single['icon'], 'glyph_mercury');
      expect(mine.single['template'], 'mercury_retrograde');
      expect(staged, 1);
      await reveal(find.byKey(const Key('studio_mine_0')));
      expect(find.byKey(const Key('studio_mine_0')), findsOneWidget);
    });
  }

  test('Studio sticker renders with the chosen icon in its alt text', () {
    if (!ParabolaBridge.isAvailable) return;
    final out = ParabolaBridge().renderAstroSticker({
      'template': 'custom',
      'banner': 'NEW MOON ENERGY',
      'icon': 'glyph_moon',
      'accentArgb': 0xFF66E09A,
      'jdUt': 2451545.0,
    })!;
    expect(out['title'], 'NEW MOON ENERGY');
    expect(out['altText'], contains('the Moon glyph'));
  });
}
