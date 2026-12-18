import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/ios_chrome.dart';

Widget _sheetHarness() => MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              key: const Key('open_wallpaper_sheet_btn'),
              onPressed: () => showChartWallpaperSheet(ctx),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

void main() {
  test('legacy customWallpaperPath parses with an empty library', () {
    final cfg = ChartAppearanceConfig.fromWire({
      'wallpaperKind': 'custom_file',
      'customWallpaperPath': '/vault/wallpapers/legacy.jpg',
    });
    expect(cfg.customWallpapers, isEmpty);
    expect(cfg.hasWallpaper, isTrue);
    expect(cfg.customWallpaperPath, '/vault/wallpapers/legacy.jpg');
  });

  test('fromWire/toWire round-trip two library items and the active path', () {
    final raw = <String, dynamic>{
      'wallpaperKind': 'custom_file',
      'wallpaperPresetId': 'none',
      'customWallpaperPath': '/vault/wallpapers/first.jpg',
      'customWallpapers': [
        {'id': 'wp_1', 'path': '/vault/wallpapers/first.jpg', 'label': 'First'},
        {'id': 'wp_2', 'path': '/vault/wallpapers/second.jpg'},
        {'id': '', 'path': '/vault/wallpapers/bad.jpg'}, // malformed: ignored
        {'path': '/vault/wallpapers/noid.jpg'}, // malformed: ignored
      ],
    };
    final cfg = ChartAppearanceConfig.fromWire(raw);
    expect(cfg.customWallpapers.length, 2);
    expect(cfg.customWallpapers.first.id, 'wp_1');
    expect(cfg.customWallpapers.first.label, 'First');
    expect(cfg.customWallpapers.last.label, isNull);

    final wire = cfg.toWire();
    expect(wire['customWallpapers'], hasLength(2));
    final again = ChartAppearanceConfig.fromWire(wire);
    expect(again.customWallpapers, cfg.customWallpapers);
    expect(again.wallpaperKind, 'custom_file');
    expect(again.customWallpaperPath, '/vault/wallpapers/first.jpg');
    expect(again.hasWallpaper, isTrue);
  });

  test('copyWith carries the wallpaper library', () {
    final cfg = const ChartAppearanceConfig().copyWith(
      customWallpapers: const [
        ChartWallpaperItem(
            id: 'wp_x', path: '/vault/wallpapers/x.jpg', label: 'X'),
      ],
    );
    expect(cfg.customWallpapers.single.id, 'wp_x');
    final kept = cfg.copyWith(wallpaperKind: 'preset');
    expect(kept.customWallpapers, cfg.customWallpapers);
  });

  testWidgets('wallpaper sheet lists every custom wallpaper',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final ctrl = AppThemeController.instance;
    ctrl.updateChartAppearance(
      const ChartAppearanceConfig().copyWith(
        wallpaperKind: 'custom_file',
        customWallpaperPath: '/vault/wallpapers/first.jpg',
        customWallpapers: const [
          ChartWallpaperItem(
              id: 'wp_a', path: '/vault/wallpapers/first.jpg', label: 'First'),
          ChartWallpaperItem(
              id: 'wp_b', path: '/vault/wallpapers/second.jpg', label: 'Second'),
        ],
      ),
      persistToRust: false,
    );
    addTearDown(() => ctrl.updateChartAppearance(
          const ChartAppearanceConfig(),
          persistToRust: false,
        ));

    await tester.pumpWidget(_sheetHarness());
    await tester.tap(find.byKey(const Key('open_wallpaper_sheet_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chart_wallpaper_sheet')), findsOneWidget);
    expect(find.byKey(const Key('custom_wallpaper_wp_a')), findsOneWidget);
    expect(find.byKey(const Key('custom_wallpaper_wp_b')), findsOneWidget);
  });

  test('the wheel glass can be fully clear', () {
    final ctrl = AppThemeController.instance;
    ctrl.updateChartAppearance(
      const ChartAppearanceConfig(wheelGlassOpacity: 0.0),
      persistToRust: false,
    );
    addTearDown(() => ctrl.updateChartAppearance(
          const ChartAppearanceConfig(),
          persistToRust: false,
        ));
    expect(ctrl.chartAppearance.wheelGlassOpacity, 0.0);
  });
}
