import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/display_scale.dart';
import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/globe_location_picker.dart';
import 'chart_wheel_painter.dart';
import 'dashboard_screen.dart';
import '../icons/parabola_icons.dart';

const List<Color> _kCuratedSwatches = [
  Color(0xFF0B0C0F),
  Color(0xFF1C1C1E),
  Color(0xFF2C2C2E),
  Color(0xFFF2F2F7),
  Color(0xFFFFFFFF),
  Color(0xFFE5E5EA),
  Color(0xFF0A84FF),
  Color(0xFF007AFF),
  Color(0xFF64D2FF),
  Color(0xFF56B4E9),
  Color(0xFFF0E442),
  Color(0xFFFFD60A),
  Color(0xFFE69F00),
  Color(0xFFD55E00),
  Color(0xFFFF453A),
  Color(0xFF30D158),
  Color(0xFFCC79A7),
  Color(0xFFBF5AF2),
  Color(0xFFF5F5F7),
  Color(0xFF1D1D1F),
  Color(0xFFA1A1AA),
  Color(0xFF5C5C62),
];

final List<Map<String, dynamic>> _kPreviewPlanets = [
  {
    'name': 'Sun',
    'glyph': '☉',
    'lon': 280.5,
    'signName': 'Capricorn',
    'house': 10,
  },
  {
    'name': 'Moon',
    'glyph': '☽',
    'lon': 40.5,
    'signName': 'Taurus',
    'house': 2,
  },
  {
    'name': 'Saturn',
    'glyph': '♄',
    'lon': 100.5,
    'signName': 'Cancer',
    'house': 4,
  },
  {
    'name': 'Jupiter',
    'glyph': '♃',
    'lon': 160.5,
    'signName': 'Virgo',
    'house': 6,
  },
];

final List<double> _kPreviewCusps =
    List<double>.generate(13, (i) => i == 0 ? 0.0 : ((i - 1) * 30.0 + 15.0));

final List<Map<String, dynamic>> _kPreviewAspects = [
  {'bodyA': 'Sun', 'bodyB': 'Moon', 'aspectName': 'Trine', 'orbDeg': 0.5},
  {'bodyA': 'Sun', 'bodyB': 'Saturn', 'aspectName': 'Opposition', 'orbDeg': 0.8},
  {'bodyA': 'Moon', 'bodyB': 'Saturn', 'aspectName': 'Sextile', 'orbDeg': 1.1},
  {'bodyA': 'Saturn', 'bodyB': 'Jupiter', 'aspectName': 'Sextile', 'orbDeg': 1.4},
  {'bodyA': 'Moon', 'bodyB': 'Jupiter', 'aspectName': 'Trine', 'orbDeg': 0.9},
];

class AppearanceAndAccessibilityScreen extends StatefulWidget {
  final int initialTab;

  const AppearanceAndAccessibilityScreen({
    super.key,
    this.initialTab = 0,
  });

  @override
  State<AppearanceAndAccessibilityScreen> createState() =>
      _AppearanceAndAccessibilityScreenState();
}

class _AppearanceAndAccessibilityScreenState
    extends State<AppearanceAndAccessibilityScreen>
    with SingleTickerProviderStateMixin {
  AppLocalizations get _l => l10nOf(context);
  double? _textScaleDrag;
  double? _displayScaleDrag;
  late TabController _tabCtrl;

  // Custom theme draft editor state
  late ParabolaThemePalette _draft;
  final TextEditingController _draftNameCtrl = TextEditingController();
  final TextEditingController _draftIdCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
    _resetDraftFrom(AppThemeController.instance.activeTheme);
  }

  void _resetDraftFrom(ParabolaThemePalette base) {
    final ts = DateTime.now().millisecondsSinceEpoch % 10000;
    _draft = base.copyWith(
      id: base.isBuiltin ? 'custom_${base.id}_$ts' : base.id,
      name: base.isBuiltin ? '${base.name} Custom' : base.name,
      // Runs from initState, before inherited widgets can be read.
      subtitle: lookupAppLocalizations(AppThemeController.instance.activeLocale).setApCustomDerived(base.name),
      isBuiltin: false,
    );
    _draftNameCtrl.text = _draft.name;
    _draftIdCtrl.text = _draft.id;
  }

  Widget _sectionHeader(String label, {Color? color}) => Semantics(header: true, child: Text(
        label,
        style: TextStyle(
          color: color ?? AppTheme.secondary,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ));

  Widget _styledSwitch({
    Key? key,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) =>
      SwitchListTile.adaptive(
        key: key,
        title: Text(
          title,
          style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
        value: value,
        onChanged: onChanged,
      );

  @override
  void dispose() {
    _tabCtrl.dispose();
    _draftNameCtrl.dispose();
    _draftIdCtrl.dispose();
    super.dispose();
  }

  ThemeContrastSummary _auditDraft() {
    if (ParabolaBridge.isAvailable) {
      try {
        final raw = ParabolaBridge().auditThemeContrast(_draft.toWire());
        if (raw != null) return ThemeContrastSummary.fromWire(raw);
      } catch (_) {}
    }
    return ThemeContrastSummary.computeLocal(_draft);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final ctrl = AppThemeController.instance;
        final active = ctrl.activeTheme;
        final a11y = ctrl.accessibility;
        final themes = ctrl.themes;
        final contrast = ctrl.contrast;

        return Scaffold(
          key: Key('appearance_settings_screen'),
          appBar: AppBar(
            title: Text(_l.setApTitle),
            actions: [
              LanguageQuickToggleButton(),
            ],
            bottom: TabBar(
              controller: _tabCtrl,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: _l.setApTabThemes),
                Tab(text: _l.setApTabCustom),
                Tab(text: _l.setApTabReader),
                Tab(key: Key('settings_tab_advanced'), text: 'Advanced'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabCtrl,
            // Tabs change from the tab bar only. Cupertino sliders take a drag
            // only from the thumb, so a swipe along a size slider's track would
            // otherwise slide the whole page to the next tab.
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildThemesTab(context, ctrl, active, themes, contrast),
              _buildCustomThemeTab(context, ctrl),
              _buildScreenReaderTab(context, ctrl, a11y),
              _buildAdvancedTab(context, ctrl),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWallpaperAndLensesSection(
    BuildContext context,
    AppThemeController ctrl,
  ) {
    final appearance = ctrl.chartAppearance;
    final lenses = ctrl.knowledgeLenses;
    final activePreset = kChartWallpaperPresets.firstWhere(
      (p) => p.id == appearance.wallpaperPresetId,
      orElse: () => kChartWallpaperPresets.first,
    );

    return Column(
      key: const Key('appearance_wallpaper_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IosGroupedCard(
          header: _l.setApWallpaperHeader,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      height: 112,
                      child: ChartWallpaperBackdrop(
                        appearance: appearance,
                        child: Center(
                          child: FrostedWheelFrame(
                            enabled: appearance.wheelFrostedGlass ||
                                AppTheme.isGlassTheme,
                            blurSigma: appearance.wheelBlurSigma,
                            wheelSize: 80,
                            borderColor: AppTheme.border,
                            child: Container(
                              width: 80,
                              height: 80,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.surface.withValues(
                                  alpha: appearance.wheelFrostedGlass
                                      ? appearance.wheelGlassOpacity
                                      : (AppTheme.isLiquidGlass
                                          ? 0.78
                                          : (AppTheme.isHeavyFrosted
                                              ? 0.82
                                              : 0.92)),
                                ),
                                border: Border.all(
                                  color: AppTheme.secondary,
                                  width: 1.4,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                PIcons.auto_awesome_rounded,
                                color: AppTheme.secondary,
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final preset in kChartWallpaperPresets)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(localizedWallpaperTitle(_l, preset),
                                  style: const TextStyle(fontSize: 11.5)),
                              selected: appearance.wallpaperKind == 'preset'
                                  ? appearance.wallpaperPresetId == preset.id
                                  : preset.id == 'none' &&
                                      !appearance.hasWallpaper,
                              onSelected: (_) {
                                ctrl.updateChartAppearance(
                                  appearance.copyWith(
                                    wallpaperKind:
                                        preset.id == 'none' ? 'none' : 'preset',
                                    wallpaperPresetId: preset.id,
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SwitchListTile.adaptive(
              key: const Key('appearance_frosted_wheel_switch'),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              title: Text(
                _l.setApFrosted,
                style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                _l.setApFrostedSub,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              value: appearance.wheelFrostedGlass,
              onChanged: (v) => ctrl.updateChartAppearance(
                appearance.copyWith(wheelFrostedGlass: v),
              ),
            ),
            IosGroupedRow(
              icon: PIcons.wallpaper_rounded,
              iconBgColor: AppTheme.primary,
              title: _l.setApWallpaperControls,
              subtitle: appearance.wallpaperKind == 'custom_file'
                  ? _l.setApCustomImageDim((appearance.wallpaperDim * 100).round())
                  : _l.setApPresetBlur(localizedWallpaperTitle(_l, activePreset), '${appearance.wheelBlurSigma.round()}'),
              onTap: () => showChartWallpaperSheet(context),
            ),
            IosGroupedRow(
              icon: PIcons.palette_rounded,
              iconBgColor: const Color(0xFFBF5AF2),
              title: _l.setApGlyphs,
              subtitle: appearance.glyphs.overrides.isEmpty
                  ? _l.setApGlyphsDefault
                  : appearance.glyphs.dynamicSunMoon
                      ? _l.setApGlyphsCustomOn(appearance.glyphs.overrides.length)
                      : _l.setApGlyphsCustomOff(appearance.glyphs.overrides.length),
              onTap: () => showChartGlyphSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        IosGroupedCard(
          header: _l.setApLensesHeader,
          children: [
            IosGroupedRow(
              icon: PIcons.filter_alt_outlined,
              iconBgColor: const Color(0xFF5E5CE6),
              title: _l.setApLenses,
              subtitle: lenses.showAllLenses
                  ? _l.setApLensesAll
                  : _l.setApLensesActive(lenses.enabledLenses.length, lenses.enabledLenses.join(', ')),
              onTap: () => showTraditionLensesSheet(context),
            ),
          ],
        ),
      ],
    );
  }

  /// Varela Round by default; one tap goes back to the platform's own font.
  Widget _buildTypefaceRow(AppThemeController ctrl) {
    final a11y = ctrl.accessibility;
    return Column(
      key: const Key('typeface_row'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_l.setApTypeface,
            style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          key: const Key('typeface_choice'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
                value: 'default',
                label: Text('Varela Round',
                    style: TextStyle(fontFamily: 'VarelaRound'))),
            ButtonSegment(value: 'system', label: Text(_l.setApSystem)),
          ],
          // The reading typeface (Intel One Mono) shows neither as selected.
          selected: {if (a11y.readingFont != 'intel_one_mono') a11y.readingFont},
          emptySelectionAllowed: true,
          onSelectionChanged: (v) {
            if (v.isEmpty) return;
            ctrl.updateAccessibility(a11y.copyWith(readingFont: v.first));
          },
        ),
      ],
    );
  }

  Widget _buildThemesTab(
    BuildContext context,
    AppThemeController ctrl,
    ParabolaThemePalette active,
    List<ParabolaThemePalette> themes,
    ThemeContrastSummary contrast,
  ) {
    return ListView(
      key: const Key('appearance_themes_list'),
      padding: const EdgeInsets.all(16),
      children: [
        // Live mini wheel & WCAG contrast badge
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  height: 92,
                  child: CustomPaint(
                    painter: ChartWheelPainter(
                      _kPreviewPlanets,
                      _kPreviewCusps,
                      aspects: _kPreviewAspects,
                      paletteId: active.id,
                      dashAspects: AppTheme.useAspectDashPatterns,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizedPaletteName(_l, active),
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        localizedPaletteSubtitle(_l, active),
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _BadgeChip(
                            label: contrast.wcagAaaNormal
                                ? _l.setApWcagAaa('${contrast.textOnSurface}')
                                : contrast.wcagAaNormal
                                    ? _l.setApWcagAa('${contrast.textOnSurface}')
                                    : _l.setApLowContrast('${contrast.textOnSurface}'),
                            color: contrast.wcagAaNormal
                                ? AppTheme.success
                                : AppTheme.warning,
                          ),
                          if (active.isColorblindSafe)
                            _BadgeChip(
                              label: _l.setApColorblindSafe,
                              color: AppTheme.secondary,
                            ),
                          if (AppTheme.useAspectDashPatterns)
                            _BadgeChip(
                              label: _l.setApAspectDash,
                              color: AppTheme.primary,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildTypefaceRow(ctrl),
        const SizedBox(height: 10),
        _styledSwitch(
          key: const Key('appearance_dash_aspects_switch'),
          title: _l.setApDashPatterns,
          subtitle:
              _l.setApDashPatternsSub,
          value: ctrl.accessibility.alwaysShowAspectPatterns ||
              active.useAspectDashPatterns,
          onChanged: (v) {
            ctrl.updateAccessibility(
              ctrl.accessibility.copyWith(alwaysShowAspectPatterns: v),
            );
            announceForAccessibility(
              context,
              v
                  ? _l.setApDashOn
                  : _l.setApDashDefault,
            );
          },
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: _sectionHeader(_l.setApSelectTheme),
        ),
        const SizedBox(height: 8),
        ...themes.map((t) {
          final selected = t.id == active.id;
          return Semantics(
            button: true,
            selected: selected,
            label:
                selected
                    ? _l.setApThemeCardActive(localizedPaletteName(_l, t), localizedPaletteSubtitle(_l, t))
                    : _l.setApThemeCardInactive(localizedPaletteName(_l, t), localizedPaletteSubtitle(_l, t)),
            child: Card(
              key: Key('theme_card_${t.id}'),
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(t.cornerRadius),
                side: BorderSide(
                  color: selected ? AppTheme.primary : AppTheme.border,
                  width: selected ? 2.0 : 0.9,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(t.cornerRadius),
                onTap: () {
                  ctrl.setActiveTheme(t.id);
                  announceForAccessibility(
                    context,
                    _l.setApThemeActivated(localizedPaletteName(_l, t)),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      // Swatch preview pill
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: t.background,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: t.border),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _swatchDot(t.primary, 11),
                                const SizedBox(width: 4),
                                _swatchDot(t.secondary, 11),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _swatchDot(t.fireElement, 8),
                                const SizedBox(width: 3),
                                _swatchDot(t.earthElement, 8),
                                const SizedBox(width: 3),
                                _swatchDot(t.airElement, 8),
                                const SizedBox(width: 3),
                                _swatchDot(t.waterElement, 8),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  localizedPaletteName(_l, t),
                                  style: TextStyle(
                                    color: AppTheme.text,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (t.id == kDefaultThemeId)
                                  _BadgeChip(
                                    label: _l.setApBadgeDefault,
                                    color: AppTheme.primary,
                                  ),
                                if (t.surfaceStyle == 'liquid_glass')
                                  _BadgeChip(
                                    label: _l.setApBadgeLiquid,
                                    color: t.primary,
                                  ),
                                if (t.surfaceStyle == 'heavy_frosted')
                                  _BadgeChip(
                                    label: _l.setApBadgeFrosted,
                                    color: t.secondary,
                                  ),
                                if (t.surfaceStyle == 'hacker_terminal')
                                  _BadgeChip(
                                    label: _l.setApBadgeTerminal,
                                    color: t.primary,
                                  ),
                                if (t.isColorblindSafe)
                                  _BadgeChip(
                                    label: _l.setApBadgeColorblind,
                                    color: AppTheme.secondary,
                                  ),
                                if (!t.isBuiltin)
                                  _BadgeChip(
                                    label: _l.setApBadgeCustom,
                                    color: AppTheme.gold,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              localizedPaletteSubtitle(_l, t),
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!t.isBuiltin)
                        IconButton(
                          tooltip: _l.setApDeleteThemeTooltip(t.name),
                          icon: Icon(PIcons.delete_outline_rounded,
                              color: AppTheme.error),
                          onPressed: () async {
                            final confirmed = await confirmDestructiveAction(
                              context,
                              title: _l.setApDeleteThemeTitle,
                              message:
                                  _l.setApDeleteThemeBody(t.name),
                              confirmLabel: _l.setApDeleteTheme,
                              isPermanent: true,
                            );
                            if (confirmed) {
                              ctrl.deleteCustomTheme(t.id);
                            }
                          },
                        ),
                      Icon(
                        selected
                            ? PIcons.check_circle_rounded
                            : PIcons.radio_button_unchecked_rounded,
                        color: selected ? AppTheme.primary : AppTheme.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: const Key('customize_active_theme_btn'),
          onPressed: () {
            setState(() => _resetDraftFrom(active));
            _tabCtrl.animateTo(1);
          },
          icon: const Icon(PIcons.palette_outlined, size: 18),
          label: Text(_l.setApDuplicate),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('open_backup_sync_btn'),
          onPressed: () => Navigator.pushNamed(context, '/backup'),
          icon: const Icon(PIcons.backup_rounded, size: 18),
          label: Text(_l.setApBackup),
        ),
        const SizedBox(height: 16),
        _buildWallpaperAndLensesSection(context, ctrl),
      ],
    );
  }

  Widget _buildCustomThemeTab(BuildContext context, AppThemeController ctrl) {
    final audit = _auditDraft();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeader(_l.setApContrastAudit),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _BadgeChip(
                      label: _l.setApAuditTextBg('${audit.textOnBackground}'),
                      color: audit.textOnBackground >= 4.5
                          ? AppTheme.success
                          : AppTheme.error,
                    ),
                    _BadgeChip(
                      label: _l.setApAuditTextCard('${audit.textOnSurface}'),
                      color: audit.textOnSurface >= 4.5
                          ? AppTheme.success
                          : AppTheme.error,
                    ),
                    _BadgeChip(
                      label: _l.setApAuditMuted('${audit.mutedOnSurface}'),
                      color: audit.mutedOnSurface >= 4.5
                          ? AppTheme.success
                          : AppTheme.warning,
                    ),
                    _BadgeChip(
                      label: audit.wcagAaaNormal
                          ? _l.setApAaaPass
                          : (audit.wcagAaNormal ? _l.setApAaPass : _l.setApCheckContrast),
                      color: audit.wcagAaNormal
                          ? AppTheme.success
                          : AppTheme.error,
                    ),
                  ],
                ),
                if (audit.warnings.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ...audit.warnings.map(
                    (w) => Text(
                      '• $w',
                      style: TextStyle(color: AppTheme.warning, fontSize: 11),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('custom_theme_name_field'),
          controller: _draftNameCtrl,
          decoration: InputDecoration(labelText: _l.setApThemeName),
          onChanged: (v) => setState(() {
            _draft = _draft.copyWith(name: v.trim().isEmpty ? _l.setApTabCustom : v.trim());
          }),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('custom_theme_id_field'),
          controller: _draftIdCtrl,
          decoration: InputDecoration(
            labelText: _l.setApThemeSlug,
            hintText: _l.setApThemeSlugHint,
          ),
          onChanged: (v) => setState(() {
            _draft = _draft.copyWith(id: v.trim());
          }),
        ),
        const SizedBox(height: 10),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(_l.setApDarkMode,
              style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
          value: _draft.isDark,
          onChanged: (v) => setState(() => _draft = _draft.copyWith(isDark: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(_l.setApColorblindDash,
              style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
          value: _draft.useAspectDashPatterns,
          onChanged: (v) => setState(() => _draft = _draft.copyWith(
              useAspectDashPatterns: v, isColorblindSafe: v)),
        ),
        const SizedBox(height: 8),
        Text(
          _l.setApSurfaceStyle,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: const Key('custom_theme_surface_style_dropdown'),
          value: _draft.surfaceStyle,
          isExpanded: true,
          decoration: InputDecoration(isDense: true),
          items: [
            DropdownMenuItem(
              value: 'apple_frosted',
              child: Text(_l.setApSurfApple, overflow: TextOverflow.ellipsis),
            ),
            DropdownMenuItem(
              value: 'liquid_glass',
              child: Text(_l.setApSurfLiquid,
                  overflow: TextOverflow.ellipsis),
            ),
            DropdownMenuItem(
              value: 'heavy_frosted',
              child: Text(_l.setApSurfHeavy,
                  overflow: TextOverflow.ellipsis),
            ),
            DropdownMenuItem(
              value: 'hacker_terminal',
              child:
                  Text(_l.setApSurfTerminal, overflow: TextOverflow.ellipsis),
            ),
            DropdownMenuItem(
              value: 'classic_observatory',
              child: Text(_l.setApSurfClassic,
                  overflow: TextOverflow.ellipsis),
            ),
            DropdownMenuItem(
              value: 'flat_high_contrast',
              child: Text(_l.setApSurfFlat,
                  overflow: TextOverflow.ellipsis),
            ),
          ],
          onChanged: (v) {
            if (v != null) {
              setState(() => _draft = _draft.copyWith(surfaceStyle: v));
            }
          },
        ),
        const SizedBox(height: 12),
        Text(
          'Card Corner Radius: ${_draft.cornerRadius.round()} px',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
        Slider.adaptive(
          value: _draft.cornerRadius.clamp(4.0, 26.0),
          min: 4.0,
          max: 26.0,
          divisions: 11,
          onChanged: (v) =>
              setState(() => _draft = _draft.copyWith(cornerRadius: v)),
        ),
        const SizedBox(height: 8),
        _colorRow(_l.setApColBackground, _draft.background,
            (c) => setState(() => _draft = _draft.copyWith(background: c))),
        _colorRow(_l.setApColSurface, _draft.surface,
            (c) => setState(() => _draft = _draft.copyWith(surface: c))),
        _colorRow(
            _l.setApColHighlight,
            _draft.surfaceHighlight,
            (c) =>
                setState(() => _draft = _draft.copyWith(surfaceHighlight: c))),
        _colorRow(_l.setApColPrimary, _draft.primary,
            (c) => setState(() => _draft = _draft.copyWith(primary: c))),
        _colorRow(_l.setApColSecondary, _draft.secondary,
            (c) => setState(() => _draft = _draft.copyWith(secondary: c))),
        _colorRow(_l.setApColText, _draft.text,
            (c) => setState(() => _draft = _draft.copyWith(text: c))),
        _colorRow(_l.setApColMuted, _draft.textMuted,
            (c) => setState(() => _draft = _draft.copyWith(textMuted: c))),
        _colorRow(_l.setApColFire, _draft.fireElement,
            (c) => setState(() => _draft = _draft.copyWith(fireElement: c))),
        _colorRow(_l.setApColWater, _draft.waterElement,
            (c) => setState(() => _draft = _draft.copyWith(waterElement: c))),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              key: const Key('save_custom_theme_btn'),
              onPressed: () {
                final slug = (_draftIdCtrl.text.trim().isEmpty
                        ? _draftNameCtrl.text.trim()
                        : _draftIdCtrl.text.trim())
                    .toLowerCase()
                    .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_');
                final toSave = _draft.copyWith(
                  id: slug.isEmpty ? 'custom_theme' : slug,
                  name: _draftNameCtrl.text.trim().isEmpty
                      ? _l.setApTabCustom
                      : _draftNameCtrl.text.trim(),
                  isBuiltin: false,
                );
                ctrl.saveCustomTheme(toSave, activate: true);
                announceForAccessibility(
                  context,
                  _l.setApThemeSavedAnnounce(toSave.name),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(_l.setApThemeSavedSnack(toSave.name))),
                );
              },
              icon: const Icon(PIcons.save_rounded, size: 17),
              label: Text(_l.setApSaveActivate),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final jsonStr =
                    const JsonEncoder.withIndent('  ').convert(_draft.toWire());
                await Clipboard.setData(ClipboardData(text: jsonStr));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(_l.setApCopiedJson)),
                );
              },
              icon: const Icon(PIcons.copy_rounded, size: 16),
              label: Text(_l.setApExportJson),
            ),
          ],
        ),
      ],
    );
  }

  /// Text size, display size, high visibility and the reading typeface.
  /// Changes apply at once and are saved on this device.
  Widget _buildDisplayReadingCard(
      AppThemeController ctrl, AccessibilityConfig a11y) {
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 2),
          child: Text(text,
              style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w600,
                  fontSize: 14)),
        );
    final systemContrast = MediaQuery.highContrastOf(context);
    return Card(
      key: const Key('display_reading_card'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionHeader(_l.setApDisplayReading),
            const SizedBox(height: 4),
            Text(
              _l.setApDisplayReadingSub,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            label(_l.setApHighVis),
            Text(
              _l.setApHighVisSub,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final (v, text) in [
                  ('system', systemContrast
                      ? _l.setApSystemContrastOn
                      : _l.setApSystemContrast),
                  ('on', _l.setApOn),
                  ('off', _l.setApOff),
                ])
                  ChoiceChip(
                    key: Key('high_visibility_$v'),
                    label: Text(text),
                    selected: a11y.highVisibility == v,
                    onSelected: (_) => ctrl
                        .updateAccessibility(a11y.copyWith(highVisibility: v)),
                  ),
              ],
            ),
            SwitchListTile.adaptive(
              key: const Key('reading_font_intel_one_mono_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(_l.setApIntelMono,
                  style: TextStyle(
                      color: AppTheme.text, fontWeight: FontWeight.w600)),
              subtitle: Text(
                _l.setApIntelMonoSub,
                style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 13,
                    fontFamily: 'IntelOneMono'),
              ),
              value: a11y.readingFont == 'intel_one_mono',
              onChanged: (v) => ctrl.updateAccessibility(
                  a11y.copyWith(readingFont: v ? 'intel_one_mono' : 'default')),
            ),
            label(
                _l.setApTextSize(((_textScaleDrag ?? a11y.largeTextScale) * 100).round())),
            Slider.adaptive(
              key: const Key('text_size_slider'),
              value: (_textScaleDrag ?? a11y.largeTextScale).clamp(0.85, 2.0),
              min: 0.85,
              max: 2.0,
              divisions: 23,
              label: '${((_textScaleDrag ?? a11y.largeTextScale) * 100).round()}%',
              semanticFormatterCallback: (v) => _l.setApPercentSpoken((v * 100).round()),
              // Applied on release, like display size: resizing all text
              // mid-drag moves the slider out from under the finger.
              onChanged: (v) => setState(() => _textScaleDrag = v),
              onChangeEnd: (v) {
                setState(() => _textScaleDrag = null);
                ctrl.updateAccessibility(a11y.copyWith(largeTextScale: v));
              },
            ),
            label(
                _l.setApDisplaySize(((_displayScaleDrag ?? a11y.displayScale) * 100).round())),
            Text(
              _l.setApDisplaySizeSub,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            Builder(builder: (context) {
              // The real screen width, not the zoomed one this card sees.
              final view = View.of(context);
              final width = view.physicalSize.width / view.devicePixelRatio;
              final requested = _displayScaleDrag ?? a11y.displayScale;
              final applied = DisplayScale.effectiveScale(requested, width);
              if (applied >= requested - 0.005) return const SizedBox.shrink();
              return Text(
                _l.setApDisplayCapped('${(DisplayScale.effectiveScale(9, width) * 100).floor()}', '${(applied * 100).round()}'),
                key: const Key('display_size_capped_note'),
                style: TextStyle(color: AppTheme.warning, fontSize: 12),
              );
            }),
            Slider.adaptive(
              key: const Key('display_size_slider'),
              value: (_displayScaleDrag ?? a11y.displayScale).clamp(
                  AccessibilityConfig.minDisplayScale,
                  AccessibilityConfig.maxDisplayScale),
              min: AccessibilityConfig.minDisplayScale,
              max: AccessibilityConfig.maxDisplayScale,
              divisions: 12,
              label: '${(a11y.displayScale * 100).round()}%',
              semanticFormatterCallback: (v) => _l.setApPercentSpoken((v * 100).round()),
              // Applied on release: re-laying out the app mid-drag would
              // move the slider out from under the finger.
              onChanged: (v) => setState(() => _displayScaleDrag = v),
              onChangeEnd: (v) {
                setState(() => _displayScaleDrag = null);
                ctrl.updateAccessibility(a11y.copyWith(displayScale: v));
              },
            ),
            label(_l.setApClock),
            Wrap(
              spacing: 8,
              children: [
                for (final (v, text) in [
                  ('system', _l.setApClockPhone),
                  ('h12', _l.setApClock12),
                  ('h24', _l.setApClock24),
                ])
                  ChoiceChip(
                    key: Key('clock_format_$v'),
                    label: Text(text),
                    selected: a11y.clockFormat == v,
                    onSelected: (_) =>
                        ctrl.updateAccessibility(a11y.copyWith(clockFormat: v)),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('display_reading_reset_btn'),
                onPressed: () => ctrl.updateAccessibility(a11y.copyWith(
                  highVisibility: 'system',
                  readingFont: 'default',
                  largeTextScale: 1.0,
                  displayScale: 1.0,
                  clockFormat: 'system',
                )),
                child: Text(_l.setApResetDisplay),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScreenReaderTab(
    BuildContext context,
    AppThemeController ctrl,
    AccessibilityConfig a11y,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildDisplayReadingCard(ctrl, a11y),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeader(_l.setApBlindHeader),
                const SizedBox(height: 6),
                Text(
                  _l.setApBlindIntro,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        _styledSwitch(
          key: const Key('a11y_screen_reader_switch'),
          title: _l.setApReaderMode,
          subtitle:
              _l.setApReaderModeSub,
          value: a11y.screenReaderOptimized,
          onChanged: (v) {
            ctrl.updateAccessibility(a11y.copyWith(screenReaderOptimized: v));
            announceForAccessibility(
              context,
              v
                  ? _l.setApReaderModeOn
                  : _l.setApReaderModeOff,
            );
          },
        ),
        _styledSwitch(
          key: const Key('a11y_clock_face_switch'),
          title: _l.setApClockFace,
          subtitle:
              _l.setApClockFaceSub,
          value: a11y.clockFaceWheelNavigation,
          onChanged: (v) =>
              ctrl.updateAccessibility(a11y.copyWith(clockFaceWheelNavigation: v)),
        ),
        _styledSwitch(
          key: const Key('a11y_announce_winding_switch'),
          title: _l.setApAnnounceWinding,
          value: a11y.announceTimeWinding,
          onChanged: (v) =>
              ctrl.updateAccessibility(a11y.copyWith(announceTimeWinding: v)),
        ),
        _styledSwitch(
          key: const Key('a11y_wheel_tooltips_switch'),
          title: _l.setApHoverTooltips,
          subtitle:
              _l.setApHoverTooltipsSub,
          value: a11y.chartHoverTooltips,
          onChanged: (v) => ctrl.updateAccessibility(
            a11y.copyWith(chartHoverTooltips: v),
          ),
        ),
        _styledSwitch(
          title: _l.setApReduceMotion,
          value: a11y.reduceMotion,
          onChanged: (v) =>
              ctrl.updateAccessibility(a11y.copyWith(reduceMotion: v)),
        ),
        SizedBox(height: 10),
        Text(
          _l.setApVerbosity,
          style: TextStyle(
              color: AppTheme.text, fontWeight: FontWeight.w600, fontSize: 13),
        ),
        SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final v in [
              ('concise', _l.setApConcise),
              ('standard', _l.setApStandard),
              ('detailed', _l.setApDetailed),
            ])
              ChoiceChip(
                label: Text(v.$2),
                selected: a11y.verbosity == v.$1,
                onSelected: (_) => ctrl.updateAccessibility(
                  a11y.copyWith(verbosity: v.$1),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          key: const Key('a11y_test_announcement_btn'),
          onPressed: () {
            announceForAccessibility(
              context,
              _l.setApTestAnnouncementText,
            );
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(_l.setApTestSent)),
            );
          },
          icon: const Icon(PIcons.record_voice_over_rounded, size: 18),
          label: Text(_l.setApTestAnnouncement),
        ),
      ],
    );
  }

  Widget _buildAdvancedTab(BuildContext context, AppThemeController ctrl) {
    final devEnabled = ctrl.developerOptionsEnabled;
    return ListView(
      key: const Key('appearance_advanced_list'),
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _l.setApDevOptions,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _l.setApDevIntro,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: _styledSwitch(
            key: const Key('developer_options_switch'),
            title: _l.setApDevOptions,
            subtitle:
                _l.setApDevOptionsSub,
            value: devEnabled,
            onChanged: (v) => ctrl.setDeveloperOptionsEnabled(v),
          ),
        ),
        if (devEnabled) ...[
          const SizedBox(height: 14),
          _sectionHeader(_l.setApDiagnostics, color: AppTheme.textMuted),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            key: const Key('dev_open_diagnostics_btn'),
            onPressed: () => showSystemDiagnosticsSheet(context),
            icon: const Icon(PIcons.terminal_rounded, size: 18),
            label: Text(_l.setApOpenDiagnostics),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('dev_open_scripting_studio_btn'),
            onPressed: () => Navigator.pushNamed(
              context,
              '/developer_console',
              arguments: const {'initialTab': 1},
            ),
            icon: const Icon(PIcons.code_rounded, size: 18),
            label: Text(_l.setApOpenStudio),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('dev_open_script_guide_btn'),
            onPressed: () => Navigator.pushNamed(context, '/script_guide'),
            icon: const Icon(PIcons.menu_book_rounded, size: 18),
            label: Text(_l.setApOpenGuide),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('dev_open_sidereal_obs_btn'),
            onPressed: () =>
                Navigator.pushNamed(context, '/sidereal_observatory'),
            icon: const Icon(PIcons.analytics_outlined, size: 18),
            label: Text(_l.setApOpenSidereal),
          ),
        ],
        const SizedBox(height: 14),
        _sectionHeader(
          _l.setApTabsHeader,
          color: AppTheme.textMuted,
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              _styledSwitch(
                key: const Key('advanced_multi_tab_switch'),
                title: _l.setApMultiTab,
                subtitle:
                    _l.setApMultiTabSub,
                value: ctrl.multiTabEnabled,
                onChanged: (v) => ctrl.setMultiTabEnabled(v),
              ),
              Divider(height: 1, color: AppTheme.border),
              _styledSwitch(
                key: const Key('advanced_multi_window_switch'),
                title: _l.setApMultiWindow,
                subtitle:
                    _l.setApMultiWindowSub,
                value: ctrl.multiWindowEnabled,
                onChanged: (v) => ctrl.setMultiWindowEnabled(v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildLocationCard(context, ctrl),
      ],
    );
  }

  Widget _buildLocationCard(
    BuildContext context,
    AppThemeController ctrl,
  ) {
    final loc = UserLocationService.instance.currentLocation;
    final svc = UserLocationService.instance;
    final isFallback = loc.isFallback;
    final src = loc.source.isNotEmpty ? loc.source : 'auto';
    final sourceLabel = _l.setApLocSource('${src[0].toUpperCase()}${src.substring(1)}');

    return Card(
      key: const Key('advanced_location_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(_l.setApLocationHeader, color: AppTheme.textMuted),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _l.setApCurrentLocation,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            loc.locationName.isNotEmpty
                                ? loc.locationName
                                : _l.setApLocationUnavailable,
                            style: TextStyle(
                              color: AppTheme.primaryText,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${loc.lat.toStringAsFixed(4)}°, ${loc.lon.toStringAsFixed(4)}°  •  ${loc.timezone}',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11,
                            ),
                          ),
                          Text(
                            '$sourceLabel${isFallback ? _l.setApLocFallback : ''}${svc.hasManualOverride ? _l.setApLocManualActive : ''}',
                            style: TextStyle(
                              color: svc.hasManualOverride
                                  ? AppTheme.success
                                  : AppTheme.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (svc.isDetecting)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('location_use_current_btn'),
                      onPressed: svc.isDetecting
                          ? null
                          : () async {
                              await svc.ensureDetected(
                                forceRefresh: true,
                                promptPermission: true,
                              );
                              if (!context.mounted) return;
                              if (svc.currentLocation.isFallback) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      _l.setApDetectFailed,
                                    ),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(PIcons.my_location_rounded, size: 17),
                      label: Text(
                        svc.isDetecting ? _l.setApDetecting : _l.setApUseCurrent,
                      ),
                    ),
                    if (svc.hasManualOverride)
                      OutlinedButton.icon(
                        key: const Key('location_clear_override_btn'),
                        onPressed: () async {
                          final reset = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              backgroundColor: AppTheme.surface,
                              title: Text(
                                _l.setApResetLocationTitle,
                                style: TextStyle(
                                    color: AppTheme.text, fontSize: 16),
                              ),
                              content: Text(
                                _l.setApResetLocationBody,
                                style: TextStyle(
                                    color: AppTheme.textMuted, fontSize: 13),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: Text(_l.actionCancel,
                                      style: TextStyle(
                                          color: AppTheme.textMuted)),
                                ),
                                ElevatedButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: Text(_l.setCdReset),
                                ),
                              ],
                            ),
                          );
                          if (reset == true && context.mounted) {
                            UserLocationService.instance.clearManualLocation();
                          }
                        },
                        icon: const Icon(PIcons.clear_rounded, size: 17),
                        label: Text(
                          _l.setApResetAuto,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ElevatedButton.icon(
                      key: const Key('location_set_manual_btn'),
                      onPressed: svc.isDetecting
                          ? null
                          : () => _showManualLocationDialog(context, ctrl),
                      icon: const Icon(PIcons.edit_outlined, size: 17),
                      label: Text(
                        svc.hasManualOverride
                            ? _l.setApEditManual
                            : _l.setApSetManual,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _l.setApManualNote,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showManualLocationDialog(
    BuildContext context,
    AppThemeController ctrl,
  ) async {
    final current = UserLocationService.instance.currentLocation;
    final nameCtrl = TextEditingController(text: current.locationName);
    final latCtrl = TextEditingController(text: current.lat.toStringAsFixed(6));
    final lonCtrl = TextEditingController(text: current.lon.toStringAsFixed(6));
    final tzCtrl = TextEditingController(text: current.timezone);
    bool _busy = false;
    String? _dialogError;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(
            _l.setApSetManual,
            style: TextStyle(color: AppTheme.text, fontSize: 16),
          ),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _l.setApManualDialogIntro,
                    style: TextStyle(
                        color: AppTheme.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(color: AppTheme.text),
                    decoration: InputDecoration(
                      labelText: _l.setApLocName,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: latCtrl,
                          keyboardType:
                              TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(color: AppTheme.text),
                          decoration: InputDecoration(
                            labelText: _l.setApLatitude,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: lonCtrl,
                          keyboardType:
                              TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(color: AppTheme.text),
                          decoration: InputDecoration(
                            labelText: _l.setApLongitude,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const Key('location_manual_globe_btn'),
                      icon: Icon(PIcons.public, size: 16),
                      label: Text(l10nOf(ctx).globePickerAction),
                      onPressed: () async {
                        final p = await showGlobeLocationPicker(
                          ctx,
                          initialLat: double.tryParse(latCtrl.text.trim()),
                          initialLon: double.tryParse(lonCtrl.text.trim()),
                        );
                        if (p == null) return;
                        setDialogState(() {
                          nameCtrl.text = p.label;
                          latCtrl.text = p.lat.toStringAsFixed(6);
                          lonCtrl.text = p.lon.toStringAsFixed(6);
                          tzCtrl.text = p.timezone;
                        });
                      },
                    ),
                  ),
                  TextField(
                    controller: tzCtrl,
                    style: TextStyle(color: AppTheme.text),
                    decoration: InputDecoration(
                      labelText: _l.setApTimezone,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _dialogError!,
                      style: TextStyle(color: AppTheme.error, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(ctx, false),
              child: Text(_l.actionCancel, style: TextStyle(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final lat = double.tryParse(latCtrl.text.trim());
                      final lon = double.tryParse(lonCtrl.text.trim());
                      final tz = tzCtrl.text.trim();

                      if (name.isEmpty) {
                        setDialogState(() => _dialogError = _l.setApErrName);
                        return;
                      }
                      if (lat == null || lat < -90 || lat > 90) {
                        setDialogState(() => _dialogError = _l.setApErrLat);
                        return;
                      }
                      if (lon == null || lon < -180 || lon > 180) {
                        setDialogState(() => _dialogError = _l.setApErrLon);
                        return;
                      }
                      if (tz.isEmpty) {
                        setDialogState(() => _dialogError = _l.setApErrTz);
                        return;
                      }

                      setDialogState(() {
                        _busy = true;
                        _dialogError = null;
                      });

                      try {
                        final manual = DetectedUserLocationConfig(
                          lat: lat,
                          lon: lon,
                          locationName: name,
                          timezone: tz,
                          source: 'manual',
                          detectedAtUtc: DateTime.now().toUtc().toIso8601String(),
                          autoDetectEnabled: false,
                        );
                        UserLocationService.instance.setManualLocation(manual);
                        if (context.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (context.mounted) {
                          setDialogState(() {
                            _busy = false;
                            _dialogError = _l.setApSetLocationFailed('$e');
                          });
                        }
                      }
                    },
              child: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_l.actionSave),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    latCtrl.dispose();
    lonCtrl.dispose();
    tzCtrl.dispose();

    if (ok == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_l.setApManualSaved),
        ),
      );
    }
  }

  Widget _swatchDot(Color c, double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
        ),
      );

  Widget _colorRow(
    String label,
    Color current,
    ValueChanged<Color> onPick,
  ) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: TextStyle(color: AppTheme.text, fontSize: 13)),
      subtitle: Text(
        ParabolaThemePalette.formatHex(current),
        style: TextStyle(
            color: AppTheme.textMuted, fontSize: 11, fontFamily: 'monospace'),
      ),
      trailing: Container(
        width: 34,
        height: 24,
        decoration: BoxDecoration(
          color: current,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.border),
        ),
      ),
      onTap: () async {
        final hexCtrl =
            TextEditingController(text: ParabolaThemePalette.formatHex(current));
        final chosen = await showDialog<Color>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(_l.setApPickColor(label)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _kCuratedSwatches
                        .map(
                          (sw) => InkWell(
                            onTap: () => Navigator.pop(ctx, sw),
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: sw,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppTheme.border),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: hexCtrl,
                    decoration: InputDecoration(
                      labelText: _l.setApHex,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(_l.actionCancel),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  ParabolaThemePalette.parseHex(hexCtrl.text, current),
                ),
                child: Text(_l.setCdApply),
              ),
            ],
          ),
        );
        hexCtrl.dispose();
        if (chosen != null) onPick(chosen);
      },
    );
  }
}

class _BadgeChip extends StatelessWidget {
  final String label;
  final Color color;

  const _BadgeChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
