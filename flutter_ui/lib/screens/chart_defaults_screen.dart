import 'package:flutter/material.dart';

import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../widgets/investigator_profile_sheet.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../ffi_bridge.dart';
import '../widgets/body_categories.dart';
import '../widgets/midpoint_picker.dart';
import '../widgets/nakshatra_pictograms.dart';
import '../widgets/vedic_square_chart.dart';
import 'chart_wheel_painter.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

final List<Map<String, dynamic>> _kDefaultsPreviewPlanets = [
  {
    'name': 'Sun',
    'glyph': '☉',
    'lon': 285.5,
    'signName': 'Capricorn',
    'house': 10,
    'isRetrograde': false,
    'isOutOfBounds': false,
  },
  {
    'name': 'Moon',
    'glyph': '☽',
    'lon': 48.25,
    'signName': 'Taurus',
    'house': 2,
    'isRetrograde': false,
    'isOutOfBounds': true,
  },
  {
    'name': 'Mercury',
    'glyph': '☿',
    'lon': 289.0,
    'signName': 'Capricorn',
    'house': 10,
    'isRetrograde': true,
    'isOutOfBounds': false,
  },
  {
    'name': 'Jupiter',
    'glyph': '♃',
    'lon': 162.4,
    'signName': 'Virgo',
    'house': 6,
    'isRetrograde': true,
    'isOutOfBounds': false,
  },
  {
    'name': 'Saturn',
    'glyph': '♄',
    'lon': 104.2,
    'signName': 'Cancer',
    'house': 4,
    'isRetrograde': false,
    'isOutOfBounds': false,
  },
];

final List<double> _kDefaultsPreviewCusps =
    List<double>.generate(13, (i) => i == 0 ? 0.0 : ((i - 1) * 30.0 + 18.0) % 360.0);

final List<Map<String, dynamic>> _kDefaultsPreviewLots = [
  {'name': 'Fortune', 'lon': 140.0},
  {'name': 'Spirit', 'lon': 256.0},
];

final List<Map<String, dynamic>> _kDefaultsPreviewAspects = [
  {'bodyA': 'Sun', 'bodyB': 'Moon', 'aspectName': 'Trine', 'orbDeg': 0.8},
  {'bodyA': 'Sun', 'bodyB': 'Saturn', 'aspectName': 'Opposition', 'orbDeg': 1.2},
  {'bodyA': 'Moon', 'bodyB': 'Jupiter', 'aspectName': 'Trine', 'orbDeg': 1.1},
];

class ChartDefaultsScreen extends StatefulWidget {
  const ChartDefaultsScreen({super.key});

  @override
  State<ChartDefaultsScreen> createState() => _ChartDefaultsScreenState();
}

class _ChartDefaultsScreenState extends State<ChartDefaultsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matches(String haystack) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return haystack.toLowerCase().contains(q);
  }

  void _update(DefaultChartSettingsConfig next) {
    AppThemeController.instance.updateDefaultChartSettings(next);
  }

  Future<V?> _pickSearchableSheet<T, V>({
    required BuildContext context,
    required String hintText,
    required List<T> source,
    required bool Function(T item, String query) matchesQuery,
    required V Function(T item) valueOf,
    required V selectedValue,
    required Key Function(T item) keyFor,
    required String Function(T item) titleFor,
    required Widget Function(T item) badgeFor,
  }) {
    var filter = '';
    return showModalBottomSheet<V>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = filter.trim().toLowerCase();
          final items =
              q.isEmpty ? source : source.where((e) => matchesQuery(e, q)).toList();
          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              maxChildSize: 0.92,
              minChildSize: 0.45,
              builder: (_, scrollCtrl) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: hintText,
                        prefixIcon: const Icon(PIcons.search_rounded, size: 18),
                        filled: true,
                        fillColor: AppTheme.surfaceHighlight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => filter = v),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollCtrl,
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final item = items[i];
                        final val = valueOf(item);
                        final selected = val == selectedValue;
                        return ListTile(
                          key: keyFor(item),
                          dense: true,
                          title: Text(
                            titleFor(item),
                            style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              badgeFor(item),
                              if (selected) ...[
                                const SizedBox(width: 8),
                                Icon(PIcons.check_rounded,
                                    color: AppTheme.primary, size: 18),
                              ],
                            ],
                          ),
                          onTap: () => Navigator.pop(ctx, val),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _chipGroup<V>({
    String? title,
    double titleSize = 13,
    double spacing = 6,
    double labelFontSize = 11,
    EdgeInsetsGeometry? padding,
    required V selectedValue,
    required List<(V, String)> options,
    required ValueChanged<V> onSelected,
    Key Function(V value)? keyOf,
    Widget? footer,
  }) {
    final col = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Text(
            title,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: titleSize,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: titleSize >= 13.5 ? 8 : 6),
        ],
        Wrap(
          spacing: spacing,
          runSpacing: 6,
          children: [
            for (final opt in options)
              ChoiceChip(
                key: keyOf?.call(opt.$1),
                label: Text(opt.$2, style: TextStyle(fontSize: labelFontSize)),
                selected: selectedValue == opt.$1,
                onSelected: (_) => onSelected(opt.$1),
              ),
          ],
        ),
        ?footer,
      ],
    );
    return padding == null ? col : Padding(padding: padding, child: col);
  }

  Widget _labeledSlider({
    String? title,
    double titleSize = 12.5,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(14, 0, 14, 8),
    required double value,
    required double min,
    required double max,
    int? divisions,
    String? label,
    required ValueChanged<double> onChanged,
  }) =>
      Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Text(
                title,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: titleSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            Slider.adaptive(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              label: label,
              onChanged: onChanged,
            ),
          ],
        ),
      );

  Widget _switchRow({
    Key? key,
    Widget? secondary,
    required String title,
    String? subtitle,
    double subtitleSize = 11.5,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) =>
      SwitchListTile.adaptive(
        key: key,
        dense: true,
        secondary: secondary,
        title: Text(title, style: TextStyle(color: AppTheme.text, fontSize: 13)),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: subtitleSize,
                ),
              ),
        value: value,
        onChanged: onChanged,
      );

  Future<void> _pickHouseSystem(
    BuildContext context,
    DefaultChartSettingsConfig defs,
  ) async {
    final chosen = await _pickSearchableSheet<({String code, String label}), String>(
      context: context,
      hintText: 'Filter 22 house systems...',
      source: kBuiltinHouseSystems,
      matchesQuery: (h, q) =>
          h.label.toLowerCase().contains(q) || h.code.toLowerCase().contains(q),
      valueOf: (h) => h.code,
      selectedValue: defs.houseSystem,
      keyFor: (h) => Key('chart_defaults_hsys_opt_${h.code}'),
      titleFor: (h) => h.label,
      badgeFor: (h) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: AppTheme.surfaceHighlight,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          h.code,
          style: TextStyle(
            color: AppTheme.secondary,
            fontWeight: FontWeight.w700,
            fontSize: 11,
          ),
        ),
      ),
    );
    if (chosen != null) {
      _update(defs.copyWith(houseSystem: chosen));
    }
  }

  Future<void> _pickAyanamsa(
    BuildContext context,
    DefaultChartSettingsConfig defs,
  ) async {
    final chosen = await _pickSearchableSheet<({int id, String label}), int>(
      context: context,
      hintText: 'Filter 47 ayanamsas (Lahiri, Fagan, Valens...)',
      source: kBuiltinAyanamsas,
      matchesQuery: (a, q) =>
          a.label.toLowerCase().contains(q) || a.id.toString().contains(q),
      valueOf: (a) => a.id,
      selectedValue: defs.siderealAyanamsa ?? 1,
      keyFor: (a) => Key('chart_defaults_ayanamsa_opt_${a.id}'),
      titleFor: (a) => a.label,
      badgeFor: (a) => Text(
        '#${a.id}',
        style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
      ),
    );
    if (chosen != null) {
      _update(defs.copyWith(siderealAyanamsa: chosen));
    }
  }

  Future<void> _pickCustomBodies(
    BuildContext context,
    DefaultChartSettingsConfig defs,
  ) async {
    var working = Set<int>.from(defs.defaultBodyIds);
    var cats = loadBodyCategories(working);
    final bridge = ParabolaBridge();
    final confirmed = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(
            'Custom Celestial Body Set',
            style: TextStyle(color: AppTheme.text, fontSize: 16),
          ),
          content: SizedBox(
            width: 360,
            height: 360,
            child: ListView(
              children: [
                BodyCategoryBar(
                  categories: cats,
                  selection: working,
                  onSelection: (next) => setDlgState(() => working = next),
                  onCategoriesChanged: () =>
                      setDlgState(() => cats = loadBodyCategories(working)),
                ),
                for (final cat in cats.where((c) => !c.custom && c.id != 'midpoint'))
                  for (final (i, id) in cat.bodyIds.indexed) ...[
                    if (i == 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 10, left: 4),
                        child: Text(cat.name.toUpperCase(),
                            style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8)),
                      ),
                  CheckboxListTile.adaptive(
                    dense: true,
                    value: working.contains(id),
                    title: Text(
                      bridge.bodyName(id),
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                    ),
                    onChanged: (v) {
                      setDlgState(() {
                        if (v == true) {
                          working.add(id);
                        } else if (working.length > 1) {
                          working.remove(id);
                        }
                      });
                    },
                  ),
                  ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, working.toList()),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != null && confirmed.isNotEmpty) {
      _update(defs.copyWith(bodyPreset: 'custom', defaultBodyIds: confirmed));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final ctrl = AppThemeController.instance;
        final defs = ctrl.defaultChartSettings;
        final prof = ctrl.investigatorProfile;
        final effCount = defs.effectiveBodyIds().length;

        return Scaffold(
          key: const Key('chart_defaults_screen'),
          appBar: AppBar(
            title: const Text('DEFAULT CHART SETTINGS'),
            actions: [
              const LanguageQuickToggleButton(),
              TextButton.icon(
                onPressed: () => ctrl.resetDefaultChartSettings(),
                icon: Icon(PIcons.restart_alt_rounded,
                    size: 16, color: AppTheme.secondary),
                label: Text('Reset',
                    style: TextStyle(color: AppTheme.secondary, fontSize: 12)),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
            children: [
              // Live preview card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 110,
                        height: 110,
                        child: (defs.chartStyle == 'vedic_north' ||
                                defs.chartStyle == 'vedic_south')
                            ? VedicSquareChart(
                                style: defs.chartStyle,
                                planetLabelStyle: defs.vedicPlanetLabelStyle,
                                showNakshatras: defs.showNakshatrasDefault ||
                                    defs.zodiacRingStyle == 'nakshatras',
                                planets: _kDefaultsPreviewPlanets,
                                ascLon: _kDefaultsPreviewCusps[1],
                                interactive: false,
                              )
                            : CustomPaint(
                                painter: ChartWheelPainter(
                                  _kDefaultsPreviewPlanets,
                                  _kDefaultsPreviewCusps,
                                  lots: _kDefaultsPreviewLots,
                                  aspects: _kDefaultsPreviewAspects,
                                  showAspects: defs.showAspectsDefault,
                                  showLots: defs.showLotsDefault,
                                  showDegreeIndicators:
                                      defs.showDegreeIndicatorsDefault,
                                  drawInnerPlanetGlyphs: true,
                                  wheelOrientation: defs.wheelOrientation,
                                  wheelRotationOffsetDeg:
                                      defs.wheelRotationOffsetDeg,
                                  clockwise:
                                      defs.wheelDirection == 'clockwise',
                                  zodiacRingStyle: defs.zodiacRingStyle,
                                  showNakshatras: defs.showNakshatrasDefault ||
                                      defs.zodiacRingStyle == 'nakshatras',
                                  degreeLabelPrecision:
                                      defs.degreeLabelPrecision,
                                  planetGlyphSpreadDeg:
                                      defs.planetGlyphSpreadDeg,
                                  showRetrogradeBadge:
                                      defs.showRetrogradeBadge,
                                  showOobBadge: defs.showOobBadge,
                                ),
                              ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DefaultChartSettingsConfig.houseSystemLabel(
                                  defs.houseSystem),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              defs.zodiacLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.secondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _MiniTag('H${defs.harmonicNumber}', AppTheme.primary),
                                _MiniTag(
                                    defs.coordinateCenter, AppTheme.secondary),
                                _MiniTag('$effCount bodies', AppTheme.gold),
                                if (defs.wheelDirection == 'clockwise')
                                  _MiniTag('Clockwise', AppTheme.warning),
                                if (defs.includeDeclinationAspects)
                                  _MiniTag('Declinations', AppTheme.success),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Tradition & Odd Archetype Presets
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in kChartSettingsPresets)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          key: Key('chart_defaults_preset_${preset.id}'),
                          avatar: Icon(
                            PIcons.auto_awesome_rounded,
                            size: 14,
                            color: defs.houseSystem == preset.settings.houseSystem &&
                                    defs.zodiacMode ==
                                        preset.settings.zodiacMode &&
                                    defs.bodyPreset ==
                                        preset.settings.bodyPreset &&
                                    defs.harmonicNumber ==
                                        preset.settings.harmonicNumber
                                ? AppTheme.primary
                                : AppTheme.textMuted,
                          ),
                          label: Text(
                            preset.name,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: () =>
                              ctrl.applyChartSettingsPreset(preset.id),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Filter options bar
              TextField(
                key: const Key('chart_defaults_search_field'),
                controller: _searchCtrl,
                style: TextStyle(color: AppTheme.text, fontSize: 14),
                decoration: InputDecoration(
                  hintText:
                      'Filter 35+ chart options (e.g. harmonic, uranian, bounds, clockwise)...',
                  prefixIcon: const Icon(PIcons.search_rounded, size: 18),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(PIcons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppTheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: AppTheme.border),
                  ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 16),

              if (_matches(
                  'house system placid whole sign morinus sripati krusinski zodiac tropical sidereal ayanamsa draconic offset')) ...[
                IosGroupedCard(
                  header: '1. HOUSES & ZODIAC SYSTEM',
                  children: [
                    IosGroupedRow(
                      key: const Key('chart_defaults_hsys_row'),
                      icon: PIcons.pie_chart_outline_rounded,
                      iconBgColor: AppTheme.primary,
                      title: 'House System (22 Systems)',
                      subtitle:
                          '${defs.houseSystem} — ${DefaultChartSettingsConfig.houseSystemLabel(defs.houseSystem)}',
                      onTap: () => _pickHouseSystem(context, defs),
                    ),
                    _chipGroup<String>(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      title: 'Zodiac Mode',
                      titleSize: 13.5,
                      spacing: 8,
                      labelFontSize: 12,
                      selectedValue: defs.zodiacMode,
                      keyOf: (v) => Key('chart_defaults_zodiac_$v'),
                      options: [
                        ('tropical', 'Tropical'),
                        ('sidereal', 'Sidereal'),
                        ('draconic', 'Draconic (0°♈ = Node)'),
                        ('custom_offset', 'Custom Offset °'),
                        if (ctrl.isExperimentUnlocked('actual_sky'))
                          ('actual_sky', 'Actual sky (experimental)'),
                      ],
                      onSelected: (v) => _update(defs.copyWith(zodiacMode: v)),
                    ),
                    if (defs.zodiacMode == 'sidereal') ...[
                      IosGroupedRow(
                        key: const Key('chart_defaults_ayanamsa_row'),
                        icon: PIcons.stars_rounded,
                        iconBgColor: AppTheme.secondary,
                        title: 'Ayanamsa (47 Built-in Choices)',
                        subtitle: kBuiltinAyanamsas
                            .where((a) => a.id == (defs.siderealAyanamsa ?? 1))
                            .firstOrNull
                            ?.label ??
                            'Lahiri',
                        onTap: () => _pickAyanamsa(context, defs),
                      ),
                      _chipGroup<String>(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                        title: 'Precession & Reference Frame Preset',
                        selectedValue: defs.siderealPreset,
                        options: [
                          for (final sp in kBuiltinSiderealPresets)
                            (sp.id, sp.label),
                        ],
                        onSelected: (v) =>
                            _update(defs.copyWith(siderealPreset: v)),
                      ),
                    ],
                    if (defs.zodiacMode == 'custom_offset')
                      _labeledSlider(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                        title:
                            'Custom Zodiac Shift: ${defs.customZodiacOffsetDeg.toStringAsFixed(2)}°',
                        titleSize: 13,
                        value: defs.customZodiacOffsetDeg,
                        min: -180.0,
                        max: 180.0,
                        divisions: 360,
                        onChanged: (v) =>
                            _update(defs.copyWith(customZodiacOffsetDeg: v)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              if (_matches(
                  'astronomical frame odd geocentric topocentric heliocentric barycentric elevation true geometric astrometric equatorial nutation harmonic parallax moon')) ...[
                IosGroupedCard(
                  header: '2. ASTRONOMICAL FRAME & ODD MECHANICS',
                  children: [
                    _chipGroup<String>(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      title: 'Observer Coordinate Center',
                      titleSize: 13.5,
                      labelFontSize: 11.5,
                      selectedValue: defs.coordinateCenter,
                      keyOf: (v) => Key('chart_defaults_center_$v'),
                      options: const [
                        ('geocentric', 'Geocentric'),
                        ('topocentric', 'Topocentric (Surface)'),
                        ('heliocentric', 'Heliocentric (Sun Center)'),
                        ('barycentric', 'Solar Barycentric'),
                      ],
                      onSelected: (v) =>
                          _update(defs.copyWith(coordinateCenter: v)),
                    ),
                    if (defs.coordinateCenter == 'topocentric' ||
                        defs.parallaxMoonCorrection)
                      _labeledSlider(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                        title:
                            'Observer Elevation Above Sea Level: ${defs.observerElevationM.round()} m',
                        value: defs.observerElevationM,
                        min: -500.0,
                        max: 10000.0,
                        onChanged: (v) =>
                            _update(defs.copyWith(observerElevationM: v)),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Position Calculation & Plane',
                            selectedValue: defs.positionMode,
                            options: const [
                              ('apparent', 'Apparent (Light-Time + Aberr)'),
                              ('true_geometric', 'True Geometric (SEFLG_TRUEPOS)'),
                              ('astrometric', 'Astrometric J2000-style'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(positionMode: v)),
                          ),
                          const SizedBox(height: 6),
                          _chipGroup<String>(
                            selectedValue: defs.planeMode,
                            options: const [
                              ('ecliptic', 'Ecliptic Longitude'),
                              ('equatorial_ra', 'Equatorial Right Ascension'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(planeMode: v)),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Harmonic Chart Multiplier: H${defs.harmonicNumber}',
                                  style: TextStyle(
                                    color: AppTheme.text,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Decrease harmonic number',
                                visualDensity: AppDensity.compact,
                                icon: const Icon(PIcons.remove_circle_outline,
                                    size: 18),
                                onPressed: defs.harmonicNumber > 1
                                    ? () => _update(defs.copyWith(
                                        harmonicNumber:
                                            defs.harmonicNumber - 1))
                                    : null,
                              ),
                              IconButton(
                                tooltip: 'Increase harmonic number',
                                visualDensity: AppDensity.compact,
                                icon: const Icon(PIcons.add_circle_outline,
                                    size: 18),
                                onPressed: defs.harmonicNumber < 360
                                    ? () => _update(defs.copyWith(
                                        harmonicNumber:
                                            defs.harmonicNumber + 1))
                                    : null,
                              ),
                            ],
                          ),
                          _chipGroup<int>(
                            selectedValue: defs.harmonicNumber,
                            keyOf: (h) => Key('chart_defaults_harmonic_$h'),
                            options: const [
                              (1, 'H1'),
                              (4, 'H4'),
                              (5, 'H5'),
                              (7, 'H7'),
                              (9, 'H9'),
                              (12, 'H12'),
                              (64, 'H64'),
                              (90, 'H90'),
                            ],
                            onSelected: (h) =>
                                _update(defs.copyWith(harmonicNumber: h)),
                          ),
                        ],
                      ),
                    ),
                    _switchRow(
                      title: 'Include Nutation (True Equinox)',
                      subtitle: 'Disable for Mean Equinox (SEFLG_NONUT)',
                      value: defs.nutationEnabled,
                      onChanged: (v) =>
                          _update(defs.copyWith(nutationEnabled: v)),
                    ),
                    _switchRow(
                      title: 'Topocentric Lunar Parallax',
                      subtitle:
                          'Adjust Moon longitude for surface parallax (Jyotish/Observatory)',
                      value: defs.parallaxMoonCorrection,
                      onChanged: (v) =>
                          _update(defs.copyWith(parallaxMoonCorrection: v)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              if (_matches(
                  'celestial bodies nodes south node ketu lilith asteroids pholus selena white moon uranian tnp cupido hades kronos')) ...[
                IosGroupedCard(
                  header: '3. CELESTIAL BODIES & ODD POINTS ($effCount ACTIVE)',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Default Body Collection',
                            titleSize: 13.5,
                            selectedValue: defs.bodyPreset,
                            keyOf: (v) => Key('chart_defaults_body_preset_$v'),
                            options: const [
                              ('standard', 'Standard (Sun–Pluto + Chiron)'),
                              ('classical_7', 'Classical 7 Only'),
                              ('modern_full', 'Modern + 4 Asteroids'),
                              ('uranian_tnp', 'Uranian (8 Hamburg TNPs)'),
                              ('maximalist', 'Maximalist (28 Points)'),
                              ('custom', 'Custom Checklist...'),
                            ],
                            onSelected: (v) {
                              if (v == 'custom') {
                                _pickCustomBodies(context, defs);
                              } else {
                                _update(defs.copyWith(bodyPreset: v));
                              }
                            },
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Lunar Nodes & Black Moon Lilith Flavor',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final nt in const [
                                ('true', 'True Node'),
                                ('mean', 'Mean Node'),
                              ])
                                ChoiceChip(
                                  label: Text(nt.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.nodeType == nt.$1,
                                  onSelected: (_) =>
                                      _update(defs.copyWith(nodeType: nt.$1)),
                                ),
                              for (final lt in const [
                                ('none', 'No Lilith'),
                                ('mean', 'Mean Lilith'),
                                ('true_osculating', 'True/Osc. Lilith'),
                                ('interpolated', 'Interp. Lilith'),
                              ])
                                ChoiceChip(
                                  label: Text(lt.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.lilithType == lt.$1,
                                  onSelected: (_) =>
                                      _update(defs.copyWith(lilithType: lt.$1)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Midpoints',
                            style: TextStyle(
                                color: AppTheme.text, fontSize: 13.5),
                          ),
                          for (final id in defs.midpointBodyIds)
                            InputChip(
                              key: Key('chart_defaults_midpoint_$id'),
                              label: Text(midpointLabel(id)),
                              onDeleted: () => _update(defs.copyWith(
                                midpointBodyIds: [
                                  ...defs.midpointBodyIds.where((x) => x != id),
                                ],
                              )),
                            ),
                          ActionChip(
                            key: const Key('chart_defaults_add_midpoint'),
                            avatar: const Icon(PIcons.add, size: 16),
                            label: const Text('Add'),
                            onPressed: () async {
                              final id = await showMidpointPicker(context,
                                  exclude: defs.midpointBodyIds.toSet());
                              if (id == null) return;
                              _update(defs.copyWith(midpointBodyIds: [
                                ...defs.midpointBodyIds,
                                id,
                              ]));
                            },
                          ),
                        ],
                      ),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_south_node_switch'),
                      title: 'Include South Node (Ketu ☋)',
                      value: defs.includeSouthNode,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeSouthNode: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_asteroids_switch'),
                      title:
                          'Include Major Asteroids (Ceres, Pallas, Juno, Vesta)',
                      value: defs.includeMajorAsteroids,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeMajorAsteroids: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_pholus_switch'),
                      title: 'Include Centaur Pholus (Φ)',
                      value: defs.includePholus,
                      onChanged: (v) =>
                          _update(defs.copyWith(includePholus: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_selena_switch'),
                      title: 'Include White Moon Selena (☾)',
                      value: defs.includeWhiteMoonSelena,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeWhiteMoonSelena: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_uranian_switch'),
                      title:
                          'Include All 8 Hamburg School TNPs (Cupido..Poseidon)',
                      value: defs.includeUranianTnps,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeUranianTnps: v)),
                    ),
                    const Divider(height: 1),
                    _switchRow(
                      key: const Key('chart_defaults_ast300_overlay_switch'),
                      title: 'Show NASA 300-Asteroid Rim Overlay by Default',
                      subtitle:
                          'Computes minor planet positions from NAIF codes_300ast_20100725.',
                      value: defs.showAsteroidsOverlayDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showAsteroidsOverlayDefault: v)),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'NASA 300-Asteroid Tier',
                            titleSize: 12.5,
                            selectedValue: defs.asteroidCatalogTier,
                            keyOf: (v) => Key('chart_defaults_ast_tier_$v'),
                            options: const [
                              ('goddess_4', 'Goddess 4'),
                              ('classic_16', 'Classic 16'),
                              ('extended_50', 'Extended 50'),
                              ('all_300', 'All 300'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(asteroidCatalogTier: v)),
                          ),
                          const SizedBox(height: 8),
                          _chipGroup<double>(
                            title: 'Asteroid Orb',
                            titleSize: 12.5,
                            selectedValue: defs.asteroidOrbDeg,
                            keyOf: (v) =>
                                Key('chart_defaults_ast_orb_${v.toStringAsFixed(1)}'),
                            options: const [
                              (0.5, '0.5°'),
                              (1.0, '1.0°'),
                              (1.5, '1.5°'),
                              (2.5, '2.5°'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(asteroidOrbDeg: v)),
                          ),
                          const SizedBox(height: 6),
                          SwitchListTile.adaptive(
                            key: const Key('chart_defaults_ast_conj_switch'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Conjunctions Only for Rim Asteroids',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            value: defs.asteroidConjunctionsOnly,
                            onChanged: (v) => _update(
                              defs.copyWith(asteroidConjunctionsOnly: v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              if (_matches(
                  'aspects orb ptolemaic whole sign kepler harmonic uranian applying declination parallel')) ...[
                IosGroupedCard(
                  header: '4. ASPECTS, ORBS & DECLINATIONS',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Aspect Tradition Set',
                            titleSize: 13.5,
                            selectedValue: defs.aspectSet,
                            keyOf: (v) => Key('chart_defaults_aspect_set_$v'),
                            options: const [
                              ('ptolemaic', 'Ptolemaic (5 Major)'),
                              ('standard', 'Standard (+ Quincunx)'),
                              ('modern_minor', 'Modern (+ 30°/45°/135°)'),
                              ('kepler_harmonic', 'Kepler Harmonics (Q/S/N/D)'),
                              ('whole_sign', 'Whole-Sign Hellenistic'),
                              ('uranian_hard', 'Uranian Hard (8th Harmonic)'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(aspectSet: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: 'Orb Tolerance Profile',
                            selectedValue: defs.orbProfile,
                            keyOf: (v) => Key('chart_defaults_orb_profile_$v'),
                            options: const [
                              ('standard', 'Standard'),
                              ('tight', 'Tight (0.6×)'),
                              ('wide', 'Wide (1.35×)'),
                              ('luminary_boost', 'Luminary Boost (+2°)'),
                              ('moiety_classical', 'Classical Moiety (Planetary Orbs)'),
                              ('hellenistic_3deg', 'Hellenistic Flat 3°'),
                              ('uranian_1_5deg', 'Uranian Flat 1.5°'),
                              ('custom', 'Custom Scale'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(orbProfile: v)),
                          ),
                        ],
                      ),
                    ),
                    if (defs.orbProfile == 'custom')
                      _labeledSlider(
                        title:
                            'Custom Orb Multiplier: ${defs.orbScale.toStringAsFixed(2)}×',
                        value: defs.orbScale,
                        min: 0.25,
                        max: 2.5,
                        divisions: 45,
                        onChanged: (v) => _update(defs.copyWith(orbScale: v)),
                      ),
                    _switchRow(
                      key: const Key('chart_defaults_applying_only_switch'),
                      title: 'Applying Aspects Only',
                      subtitle: 'Hide separating aspects in list & analysis',
                      value: defs.applyingOnlyAspects,
                      onChanged: (v) =>
                          _update(defs.copyWith(applyingOnlyAspects: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_declinations_switch'),
                      title:
                          'Include Parallel & Contra-Parallel (Declination)',
                      subtitle:
                          'Detects declination matches within ±${defs.declinationOrbDeg.toStringAsFixed(1)}°',
                      value: defs.includeDeclinationAspects,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeDeclinationAspects: v)),
                    ),
                    if (defs.includeDeclinationAspects)
                      _labeledSlider(
                        value: defs.declinationOrbDeg,
                        min: 0.2,
                        max: 3.0,
                        divisions: 28,
                        label: '±${defs.declinationOrbDeg.toStringAsFixed(1)}°',
                        onChanged: (v) =>
                            _update(defs.copyWith(declinationOrbDeg: v)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              if (_matches(
                  'doctrine lots hermetic ptolemy sect twilight dignity traditional modern firdaria bonatti dasha vimshottari yogini savana master nativity uranus neptune pluto outer')) ...[
                IosGroupedCard(
                  header: '5. TRADITIONAL DOCTRINES & TIME-LORDS',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Hermetic Lots Sect Rule',
                            selectedValue: defs.lotPolarityMode,
                            options: const [
                              ('day_night', 'Day / Night Reverse (Valens)'),
                              ('always_day', 'Always Day Formula (Ptolemy)'),
                              ('always_night', 'Always Night Formula'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(lotPolarityMode: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: 'Sect Day / Night Boundary',
                            selectedValue: defs.sectDayBoundary,
                            options: const [
                              ('horizon', 'True Horizon (ASC/DSC)'),
                              ('twilight_civil', 'Civil Twilight (-6°)'),
                              ('whole_sign_above', 'Whole-Sign 7H–12H Above'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(sectDayBoundary: v)),
                          ),
                          const SizedBox(height: 10),
                          Text('Planetary Dignities & Night Firdaria Rule',
                              style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final dt in const [
                                ('traditional', 'Traditional Rulers (7)'),
                                ('modern', 'Modern Outers First'),
                                ('both', 'Co-Rulership (Both)'),
                              ])
                                ChoiceChip(
                                  label: Text(dt.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.dignityTradition == dt.$1,
                                  onSelected: (_) => _update(
                                      defs.copyWith(dignityTradition: dt.$1)),
                                ),
                              for (final fr in const [
                                ('abu_mashar', 'Firdaria: Abu Ma\'shar Nodes'),
                                ('bonatti', 'Firdaria: Bonatti Variant'),
                              ])
                                ChoiceChip(
                                  label: Text(fr.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.firdariaNightRule == fr.$1,
                                  onSelected: (_) => _update(
                                      defs.copyWith(firdariaNightRule: fr.$1)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text('Vedic Dasha System & Year Length Basis',
                              style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final ds in const [
                                ('vimshottari', 'Vimshottari (120y)'),
                                ('yogini', 'Yogini (36y)'),
                              ])
                                ChoiceChip(
                                  key: Key('chart_defaults_dasha_${ds.$1}'),
                                  label: Text(ds.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.dashaSystem == ds.$1,
                                  onSelected: (_) => _update(
                                      defs.copyWith(dashaSystem: ds.$1)),
                                ),
                              for (final yb in const [
                                ('tropical_365_2422', '365.2422d Solar'),
                                ('julian_365_25', '365.25d Julian'),
                                ('sidereal_365_2564', '365.2564d Sidereal'),
                                ('savana_360', '360d Savana'),
                              ])
                                ChoiceChip(
                                  key:
                                      Key('chart_defaults_dasha_basis_${yb.$1}'),
                                  label: Text(yb.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.dashaYearBasis == yb.$1,
                                  onSelected: (_) => _update(
                                      defs.copyWith(dashaYearBasis: yb.$1)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Divider(
                              height: 16,
                              color: AppTheme.border.withValues(alpha: 0.45)),
                          SwitchListTile.adaptive(
                            key: const Key(
                                'chart_defaults_allow_modern_master_switch'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Allow modern outer planets as Master of the Nativity',
                              style:
                                  TextStyle(color: AppTheme.text, fontSize: 13),
                            ),
                            subtitle: Text(
                              'Off by default (traditional). Allows Uranus, Neptune, and Pluto as co-rulers in Almuten, Oikodespotes, and Kurios. The Sun can never be Master.',
                              style: TextStyle(
                                  color: AppTheme.textMuted, fontSize: 11.5),
                            ),
                            value: defs.allowModernMasterOfNativity,
                            onChanged: (v) => _update(defs.copyWith(
                                allowModernMasterOfNativity: v)),
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => showKnowledgebaseArticleSheet(
                                context,
                                slug: 'kb://traditions/vimshottari-dasha',
                              ),
                              icon: Icon(PIcons.menu_book_rounded,
                                  size: 14, color: AppTheme.secondary),
                              label: Text(
                                'Read Knowledgebase: Vimshottari & Yogini Dashas',
                                style: TextStyle(
                                    color: AppTheme.secondary, fontSize: 11.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              if (_matches(
                  'wheel geometry orientation aries left mc top south up clockwise rotation degrees decimal egyptian bounds decans faces spread retrograde oob transits arabic parts fixed stars royal behenian orb vedic square north south style')) ...[
                IosGroupedCard(
                  header: '6. WHEEL GEOMETRY & VISUAL QUIRKS',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Chart Layout Style',
                            titleSize: 13.5,
                            selectedValue: defs.chartStyle,
                            keyOf: (v) => Key('chart_defaults_style_$v'),
                            options: const [
                              ('western_wheel', 'Circular Wheel'),
                              ('vedic_north', 'North Indian Square'),
                              ('vedic_south', 'South Indian 4×4'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(chartStyle: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: 'Vedic Planet Symbols',
                            titleSize: 12.5,
                            selectedValue: defs.vedicPlanetLabelStyle,
                            keyOf: (v) => Key('chart_defaults_vedic_label_$v'),
                            options: const [
                              ('vedic_abbr', 'Jyotish Codes (Su, Mo)'),
                              ('western_glyphs', 'Western Symbols (☉, ☽)'),
                              ('both', 'Both (☉Su, ☽Mo)'),
                            ],
                            onSelected: (v) => _update(
                                defs.copyWith(vedicPlanetLabelStyle: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: 'Default Vedic Varga Division (D1–D150)',
                            titleSize: 12.5,
                            selectedValue: defs.vargaDivision,
                            keyOf: (v) => Key('chart_defaults_varga_$v'),
                            options: [
                              for (final v in kVargaDivisions22)
                                (v.code, v.displayLabel),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(vargaDivision: v)),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => showKnowledgebaseArticleSheet(
                                context,
                                slug: 'kb://traditions/vedic-square-charts',
                              ),
                              icon: Icon(PIcons.menu_book_rounded,
                                  size: 14, color: AppTheme.secondary),
                              label: Text(
                                'Read Knowledgebase: North & South Indian Square Charts',
                                style: TextStyle(
                                    color: AppTheme.secondary, fontSize: 11.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _chipGroup<String>(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      title: 'Wheel Anchor Orientation',
                      titleSize: 13.5,
                      selectedValue: defs.wheelOrientation,
                      keyOf: (v) => Key('chart_defaults_orientation_$v'),
                      options: const [
                        ('asc_left', 'ASC at Left (Standard)'),
                        ('aries_left', '0° Aries at Left'),
                        ('mc_top', 'MC at 12 O\'Clock'),
                        ('asc_top', 'ASC at Top'),
                        ('south_up', 'Astronomical South-Up'),
                        ('custom', 'Custom Rotation °'),
                      ],
                      onSelected: (v) =>
                          _update(defs.copyWith(wheelOrientation: v)),
                    ),
                    if (defs.wheelOrientation == 'custom')
                      _labeledSlider(
                        title:
                            'Custom Wheel Offset: ${defs.wheelRotationOffsetDeg.round()}°',
                        value: defs.wheelRotationOffsetDeg,
                        min: 0.0,
                        max: 359.0,
                        onChanged: (v) => _update(
                            defs.copyWith(wheelRotationOffsetDeg: v)),
                      ),
                    _switchRow(
                      key: const Key('chart_defaults_clockwise_switch'),
                      title: 'Clockwise Zodiac Direction',
                      subtitle:
                          'Invert wheel progression so signs advance clockwise',
                      value: defs.wheelDirection == 'clockwise',
                      onChanged: (v) => _update(defs.copyWith(
                          wheelDirection:
                              v ? 'clockwise' : 'counterclockwise')),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Zodiac Ring Subdivisions & Style',
                            selectedValue: defs.zodiacRingStyle,
                            keyOf: (v) => Key('chart_defaults_ring_$v'),
                            options: const [
                              ('standard', 'Standard 5° Ticks'),
                              ('element_tint', 'Element Tints'),
                              ('decans', '36 Decans (10°)'),
                              ('bounds_egyptian', 'Egyptian Terms / Bounds'),
                              ('nakshatras', '27 Nakshatras (13°20\')'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(zodiacRingStyle: v)),
                            footer: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                key: const Key('chart_defaults_decan_kb_btn'),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  visualDensity: AppDensity.compact,
                                ),
                                onPressed: () => showKnowledgebaseArticleSheet(
                                  context,
                                  slug: 'kb://traditions/decans-faces',
                                ),
                                icon: const Icon(PIcons.menu_book_outlined,
                                    size: 15),
                                label: const Text('What are Decans?'),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: 'On-Chart Degree Format',
                            selectedValue: defs.degreeLabelPrecision,
                            keyOf: (v) => Key('chart_defaults_degfmt_$v'),
                            options: const [
                              ('deg_min', '15°30\''),
                              ('deg_only', '15° Whole'),
                              ('deg_sign_min', '15°♉30\''),
                              ('decimal', '15.50° Decimal'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(degreeLabelPrecision: v)),
                          ),
                        ],
                      ),
                    ),
                    _labeledSlider(
                      title:
                          'Planet Anti-Collision Spread: ${defs.planetGlyphSpreadDeg.toStringAsFixed(1)}°',
                      value: defs.planetGlyphSpreadDeg,
                      min: 5.0,
                      max: 16.0,
                      divisions: 22,
                      onChanged: (v) =>
                          _update(defs.copyWith(planetGlyphSpreadDeg: v)),
                    ),
                    _switchRow(
                      title: 'Show Aspect Lines on New Charts',
                      value: defs.showAspectsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showAspectsDefault: v)),
                    ),
                    _switchRow(
                      title: 'Show Hermetic Lots on New Charts',
                      value: defs.showLotsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showLotsDefault: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_show_transits_switch'),
                      title: 'Show Transits by Default on Natal Charts',
                      subtitle:
                          'Off by default so natal charts open clean; toggle Transits anytime on the chart.',
                      subtitleSize: 11,
                      value: defs.showTransitsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showTransitsDefault: v)),
                    ),
                    _switchRow(
                      title: 'Show On-Chart Degree Indicators & Ruler',
                      value: defs.showDegreeIndicatorsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showDegreeIndicatorsDefault: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_nakshatras_switch'),
                      secondary: NakshatraPictogramIcon(
                        index: 7,
                        size: 18,
                        color: defs.showNakshatrasDefault
                            ? AppTheme.gold
                            : AppTheme.textMuted,
                      ),
                      title: 'Show 27 Nakshatra Boundaries & Pictograms',
                      subtitle:
                          'Draws exact 13°20\' Nakshatra sectors and pictograms on Circular, North, and South charts.',
                      subtitleSize: 11,
                      value: defs.showNakshatrasDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showNakshatrasDefault: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_rx_badge_switch'),
                      title: 'Show Retrograde (℞) Badge on Wheel',
                      value: defs.showRetrogradeBadge,
                      onChanged: (v) =>
                          _update(defs.copyWith(showRetrogradeBadge: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_oob_badge_switch'),
                      title: 'Show Out-of-Bounds (⁺) Badge on Wheel',
                      value: defs.showOobBadge,
                      onChanged: (v) => _update(defs.copyWith(showOobBadge: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_arabic_parts_switch'),
                      title: 'Show Arabic Parts Catalog by Default',
                      subtitle:
                          'Off by default so charts stay clean; toggle per chart anytime in Lots.',
                      subtitleSize: 11,
                      value: defs.showArabicPartsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showArabicPartsDefault: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_fixed_stars_switch'),
                      title: 'Show Fixed Stars on New Charts',
                      subtitle:
                          'Off by default; enable Fixed Stars anytime from the Stars tab or menu.',
                      subtitleSize: 11,
                      value: defs.showFixedStarsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showFixedStarsDefault: v)),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Default Fixed Star Catalog',
                            selectedValue: defs.fixedStarCatalog,
                            keyOf: (v) => Key('chart_defaults_star_catalog_$v'),
                            options: const [
                              ('royal_4', 'Royal 4'),
                              ('behenian_15', 'Behenian 15'),
                              ('major_30', 'Major 30'),
                              ('all', 'All Stars'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(fixedStarCatalog: v)),
                          ),
                          const SizedBox(height: 8),
                          _labeledSlider(
                            padding: EdgeInsets.zero,
                            title:
                                'Fixed Star Orb: ${defs.fixedStarOrbDeg.toStringAsFixed(2)}°',
                            value: defs.fixedStarOrbDeg.clamp(0.5, 3.0),
                            min: 0.5,
                            max: 3.0,
                            divisions: 10,
                            onChanged: (v) =>
                                _update(defs.copyWith(fixedStarOrbDeg: v)),
                          ),
                        ],
                      ),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_star_conj_switch'),
                      title: 'Fixed Stars: Conjunctions Only by Default',
                      subtitle:
                          'Show only stars tightly conjunct a natal planet or angle within orb.',
                      subtitleSize: 11,
                      value: defs.fixedStarConjunctionsOnly,
                      onChanged: (v) =>
                          _update(defs.copyWith(fixedStarConjunctionsOnly: v)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              if (_matches(
                  'workflow time precision timeline span investigator profile reset')) ...[
                IosGroupedCard(
                  header: '7. WORKFLOW & INVESTIGATOR PROFILE',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: 'Default Birth Time Precision',
                            selectedValue: defs.defaultTimePrecision,
                            options: const [
                              ('EXACT', 'EXACT'),
                              ('NOON', 'NOON'),
                              ('SUNRISE', 'SUNRISE'),
                              ('UNKNOWN', 'UNKNOWN'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(defaultTimePrecision: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: 'Default Embedded Timeline Span',
                            selectedValue: defs.defaultTimelineSpan,
                            options: const [
                              ('rolling_1y', '±1Y'),
                              ('rolling_5y', '±5Y Horizon'),
                              ('rolling_10y', '±10Y'),
                              ('life_120y', '120Y Cycle Map'),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(defaultTimelineSpan: v)),
                          ),
                        ],
                      ),
                    ),
                    IosGroupedRow(
                      icon: PIcons.badge_outlined,
                      iconBgColor: const Color(0xFF5E5CE6),
                      title: prof.hasProfile
                          ? 'Investigator: ${prof.displayName}'
                          : 'Set Up Investigator Profile',
                      subtitle: prof.hasProfile
                          ? 'Tradition: ${prof.focusTradition}'
                          : 'Link or create your personal natal chart case',
                      onTap: () => showInvestigatorProfileSheet(
                        context,
                        isFirstRun: !prof.promptCompleted,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      child: OutlinedButton.icon(
                        key: const Key('chart_defaults_reset_btn'),
                        onPressed: () => ctrl.resetDefaultChartSettings(),
                        icon: const Icon(PIcons.restore_rounded, size: 18),
                        label: const Text('Reset All Chart Defaults to Standard'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _MiniTag extends StatelessWidget {
  final String text;
  final Color color;
  const _MiniTag(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
