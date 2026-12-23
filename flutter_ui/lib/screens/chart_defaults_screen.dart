import '../widgets/asteroid_catalog_card.dart';
import 'package:flutter/material.dart';

import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../data/zodiac_kb_catalog.dart';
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
import '../widgets/app_feedback.dart';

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
  AppLocalizations get _l => l10nOf(context);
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
      hintText: _l.setCdFilterHouses,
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
      hintText: _l.setCdFilterAyanamsas,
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
            _l.setCdCustomBodySet,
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
              child: Text(_l.setCdApply),
            ),
          ],
        ),
      ),
    );
    if (confirmed != null && confirmed.isNotEmpty) {
      _update(defs.copyWith(bodyPreset: 'custom', defaultBodyIds: confirmed));
    }
  }

  void _resetAll() {
    final ctrl = AppThemeController.instance;
    final before = ctrl.defaultChartSettings;
    ctrl.resetDefaultChartSettings();
    showUndoToast(context, _l.shellResetDone,
        () => ctrl.updateDefaultChartSettings(before));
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
            title: Text(_l.setCdTitle),
            actions: [
              const LanguageQuickToggleButton(),
              TextButton.icon(
                onPressed: _resetAll,
                icon: Icon(PIcons.restart_alt_rounded,
                    size: 16, color: AppTheme.secondary),
                label: Text(_l.setCdReset,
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
                                  mansionStarts: mansionStarts(
                                      defs.lunarMansions, jdUt: 2451545.0),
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
                                _MiniTag(_l.setCdTagBodies(effCount), AppTheme.gold),
                                if (defs.wheelDirection == 'clockwise')
                                  _MiniTag(_l.setCdTagClockwise, AppTheme.warning),
                                if (defs.includeDeclinationAspects)
                                  _MiniTag(_l.setCdTagDeclinations, AppTheme.success),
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
                      _l.setCdFilterOptions,
                  prefixIcon: const Icon(PIcons.search_rounded, size: 18),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: _l.setCdClearSearch,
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
                  header: _l.setCdSecHouses,
                  children: [
                    IosGroupedRow(
                      key: const Key('chart_defaults_hsys_row'),
                      icon: PIcons.pie_chart_outline_rounded,
                      iconBgColor: AppTheme.primary,
                      title: _l.setCdHouseSystem,
                      subtitle:
                          '${defs.houseSystem} — ${DefaultChartSettingsConfig.houseSystemLabel(defs.houseSystem)}',
                      onTap: () => _pickHouseSystem(context, defs),
                    ),
                    _chipGroup<String>(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      title: _l.setCdZodiacMode,
                      titleSize: 13.5,
                      spacing: 8,
                      labelFontSize: 12,
                      selectedValue: defs.zodiacMode,
                      keyOf: (v) => Key('chart_defaults_zodiac_$v'),
                      options: [
                        ('tropical', _l.setCdTropical),
                        ('sidereal', _l.setCdSidereal),
                        ('actual_sky', _l.setCdActualSky),
                        ('draconic', _l.setCdDraconic),
                        ('custom_offset', _l.setCdCustomOffset),
                      ],
                      onSelected: (v) => _update(defs.copyWith(zodiacMode: v)),
                    ),
                    if (defs.zodiacMode == 'sidereal') ...[
                      IosGroupedRow(
                        key: const Key('chart_defaults_ayanamsa_row'),
                        icon: PIcons.stars_rounded,
                        iconBgColor: AppTheme.secondary,
                        title: _l.setCdAyanamsa,
                        subtitle: kBuiltinAyanamsas
                            .where((a) => a.id == (defs.siderealAyanamsa ?? 1))
                            .firstOrNull
                            ?.label ??
                            'Lahiri',
                        onTap: () => _pickAyanamsa(context, defs),
                      ),
                      _chipGroup<String>(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                        title: _l.setCdPrecessionPreset,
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
                            _l.setCdCustomShift(formatDecimal(defs.customZodiacOffsetDeg, 2)),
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
                  header: _l.setCdSecFrame,
                  children: [
                    _chipGroup<String>(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      title: _l.setCdObserverCenter,
                      titleSize: 13.5,
                      labelFontSize: 11.5,
                      selectedValue: defs.coordinateCenter,
                      keyOf: (v) => Key('chart_defaults_center_$v'),
                      options: [
                        ('geocentric', _l.setCdGeocentric),
                        ('topocentric', _l.setCdTopocentric),
                        ('heliocentric', _l.setCdHeliocentric),
                        ('barycentric', _l.setCdBarycentric),
                      ],
                      onSelected: (v) =>
                          _update(defs.copyWith(coordinateCenter: v)),
                    ),
                    if (defs.coordinateCenter == 'topocentric' ||
                        defs.parallaxMoonCorrection)
                      _labeledSlider(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                        title:
                            _l.setCdElevation('${defs.observerElevationM.round()}'),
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
                            title: _l.setCdPositionCalc,
                            selectedValue: defs.positionMode,
                            options: [
                              ('apparent', _l.setCdApparent),
                              ('true_geometric', _l.setCdTrueGeometric),
                              ('astrometric', _l.setCdAstrometric),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(positionMode: v)),
                          ),
                          const SizedBox(height: 6),
                          _chipGroup<String>(
                            selectedValue: defs.planeMode,
                            options: [
                              ('ecliptic', _l.setCdEclipticLon),
                              ('equatorial_ra', _l.setCdEquatorialRa),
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
                                  _l.setCdHarmonic('${defs.harmonicNumber}'),
                                  style: TextStyle(
                                    color: AppTheme.text,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: _l.setCdDecreaseHarmonic,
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
                                tooltip: _l.setCdIncreaseHarmonic,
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
                            options: [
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
                      title: _l.setCdNutation,
                      subtitle: _l.setCdNutationSub,
                      value: defs.nutationEnabled,
                      onChanged: (v) =>
                          _update(defs.copyWith(nutationEnabled: v)),
                    ),
                    _switchRow(
                      title: _l.setCdLunarParallax,
                      subtitle:
                          _l.setCdLunarParallaxSub,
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
                  header: _l.setCdSecBodies(effCount),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: _l.setCdBodyCollection,
                            titleSize: 13.5,
                            selectedValue: defs.bodyPreset,
                            keyOf: (v) => Key('chart_defaults_body_preset_$v'),
                            options: [
                              ('standard', _l.setCdBodiesStandard),
                              ('classical_7', _l.setCdBodiesClassical),
                              ('modern_full', _l.setCdBodiesModern),
                              ('uranian_tnp', _l.setCdBodiesUranian),
                              ('maximalist', _l.setCdBodiesMax),
                              ('custom', _l.setCdBodiesCustom),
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
                            _l.setCdNodesLilith,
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
                              for (final nt in [
                                ('true', _l.setCdTrueNode),
                                ('mean', _l.setCdMeanNode),
                              ])
                                ChoiceChip(
                                  label: Text(nt.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.nodeType == nt.$1,
                                  onSelected: (_) =>
                                      _update(defs.copyWith(nodeType: nt.$1)),
                                ),
                              for (final lt in [
                                ('none', _l.setCdNoLilith),
                                ('mean', _l.setCdMeanLilith),
                                ('true_osculating', _l.setCdTrueLilith),
                                ('interpolated', _l.setCdInterpLilith),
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
                            _l.setCdMidpoints,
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
                            label: Text(_l.setCdAdd),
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
                      title: _l.setCdSouthNode,
                      value: defs.includeSouthNode,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeSouthNode: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_asteroids_switch'),
                      title:
                          _l.setCdMajorAsteroids,
                      value: defs.includeMajorAsteroids,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeMajorAsteroids: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_pholus_switch'),
                      title: _l.setCdPholus,
                      value: defs.includePholus,
                      onChanged: (v) =>
                          _update(defs.copyWith(includePholus: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_selena_switch'),
                      title: _l.setCdSelena,
                      value: defs.includeWhiteMoonSelena,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeWhiteMoonSelena: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_uranian_switch'),
                      title:
                          _l.setCdTnps,
                      value: defs.includeUranianTnps,
                      onChanged: (v) =>
                          _update(defs.copyWith(includeUranianTnps: v)),
                    ),
                    const Divider(height: 1),
                    _switchRow(
                      key: const Key('chart_defaults_ast300_overlay_switch'),
                      title: _l.setCdAsteroidRim,
                      subtitle:
                          _l.setCdAsteroidRimSub,
                      value: defs.showAsteroidsOverlayDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showAsteroidsOverlayDefault: v)),
                    ),
                    const Divider(height: 1),
                    const AsteroidCatalogCard(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: _l.setCdAsteroidTier,
                            titleSize: 12.5,
                            selectedValue: defs.asteroidCatalogTier,
                            keyOf: (v) => Key('chart_defaults_ast_tier_$v'),
                            options: [
                              ('goddess_4', _l.setCdTierGoddess),
                              ('classic_16', _l.setCdTierClassic),
                              ('extended_50', _l.setCdTierExtended),
                              ('all_300', _l.setCdTierAll),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(asteroidCatalogTier: v)),
                          ),
                          const SizedBox(height: 8),
                          _chipGroup<double>(
                            title: _l.setCdAsteroidOrb,
                            titleSize: 12.5,
                            selectedValue: defs.asteroidOrbDeg,
                            keyOf: (v) =>
                                Key('chart_defaults_ast_orb_${v.toStringAsFixed(1)}'),
                            options: [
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
                            title: Text(
                              _l.setCdAsteroidConjOnly,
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
                  header: _l.setCdSecAspects,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: _l.setCdAspectSet,
                            titleSize: 13.5,
                            selectedValue: defs.aspectSet,
                            keyOf: (v) => Key('chart_defaults_aspect_set_$v'),
                            options: [
                              ('ptolemaic', _l.setCdAspPtolemaic),
                              ('standard', _l.setCdAspStandard),
                              ('modern_minor', _l.setCdAspModern),
                              ('kepler_harmonic', _l.setCdAspKepler),
                              ('whole_sign', _l.setCdAspWholeSign),
                              ('uranian_hard', _l.setCdAspUranian),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(aspectSet: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: _l.setCdOrbProfile,
                            selectedValue: defs.orbProfile,
                            keyOf: (v) => Key('chart_defaults_orb_profile_$v'),
                            options: [
                              ('standard', _l.setCdOrbStandard),
                              ('tight', _l.setCdOrbTight),
                              ('wide', _l.setCdOrbWide),
                              ('luminary_boost', _l.setCdOrbLuminary),
                              ('moiety_classical', _l.setCdOrbMoiety),
                              ('hellenistic_3deg', _l.setCdOrbHellenistic),
                              ('uranian_1_5deg', _l.setCdOrbUranian),
                              ('custom', _l.setCdOrbCustom),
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
                            _l.setCdOrbMultiplier(formatDecimal(defs.orbScale, 2)),
                        value: defs.orbScale,
                        min: 0.25,
                        max: 2.5,
                        divisions: 45,
                        onChanged: (v) => _update(defs.copyWith(orbScale: v)),
                      ),
                    _switchRow(
                      key: const Key('chart_defaults_applying_only_switch'),
                      title: _l.setCdApplyingOnly,
                      subtitle: _l.setCdApplyingOnlySub,
                      value: defs.applyingOnlyAspects,
                      onChanged: (v) =>
                          _update(defs.copyWith(applyingOnlyAspects: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_declinations_switch'),
                      title:
                          _l.setCdParallels,
                      subtitle:
                          _l.setCdParallelsSub(formatDecimal(defs.declinationOrbDeg, 1)),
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
                  header: _l.setCdSecDoctrines,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: _l.setCdLotsSect,
                            selectedValue: defs.lotPolarityMode,
                            options: [
                              ('day_night', _l.setCdLotsDayNight),
                              ('always_day', _l.setCdLotsAlwaysDay),
                              ('always_night', _l.setCdLotsAlwaysNight),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(lotPolarityMode: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: _l.setCdSectBoundary,
                            selectedValue: defs.sectDayBoundary,
                            options: [
                              ('horizon', _l.setCdSectHorizon),
                              ('twilight_civil', _l.setCdSectCivil),
                              ('whole_sign_above', _l.setCdSectWholeSign),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(sectDayBoundary: v)),
                          ),
                          const SizedBox(height: 10),
                          Text(_l.setCdDignitiesFirdaria,
                              style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final dt in [
                                ('traditional', _l.setCdRulersTraditional),
                                ('modern', _l.setCdRulersModern),
                                ('both', _l.setCdRulersBoth),
                              ])
                                ChoiceChip(
                                  label: Text(dt.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.dignityTradition == dt.$1,
                                  onSelected: (_) => _update(
                                      defs.copyWith(dignityTradition: dt.$1)),
                                ),
                              for (final fr in [
                                ('abu_mashar', _l.setCdFirdariaAbuMashar),
                                ('bonatti', _l.setCdFirdariaBonatti),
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
                          Text(_l.setCdDashaYear,
                              style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final ds in [
                                ('vimshottari', _l.setCdVimshottari),
                                ('yogini', _l.setCdYogini),
                              ])
                                ChoiceChip(
                                  key: Key('chart_defaults_dasha_${ds.$1}'),
                                  label: Text(ds.$2,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: defs.dashaSystem == ds.$1,
                                  onSelected: (_) => _update(
                                      defs.copyWith(dashaSystem: ds.$1)),
                                ),
                              for (final yb in [
                                ('tropical_365_2422', _l.setCdYearSolar),
                                ('julian_365_25', _l.setCdYearJulian),
                                ('sidereal_365_2564', _l.setCdYearSidereal),
                                ('savana_360', _l.setCdYearSavana),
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
                              _l.setCdModernMaster,
                              style:
                                  TextStyle(color: AppTheme.text, fontSize: 13),
                            ),
                            subtitle: Text(
                              _l.setCdModernMasterSub,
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
                                _l.setCdReadDashas,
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
                  header: _l.setCdSecWheel,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: _l.setCdLayoutStyle,
                            titleSize: 13.5,
                            selectedValue: defs.chartStyle,
                            keyOf: (v) => Key('chart_defaults_style_$v'),
                            options: [
                              ('western_wheel', _l.setCdLayoutWheel),
                              ('vedic_north', _l.setCdLayoutNorth),
                              ('vedic_south', _l.setCdLayoutSouth),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(chartStyle: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: _l.setCdVedicSymbols,
                            titleSize: 12.5,
                            selectedValue: defs.vedicPlanetLabelStyle,
                            keyOf: (v) => Key('chart_defaults_vedic_label_$v'),
                            options: [
                              ('vedic_abbr', _l.setCdVedicAbbr),
                              ('western_glyphs', _l.setCdWesternGlyphs),
                              ('both', _l.setCdBothGlyphs),
                            ],
                            onSelected: (v) => _update(
                                defs.copyWith(vedicPlanetLabelStyle: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: _l.setCdVargaDefault,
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
                                _l.setCdReadSquare,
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
                      title: _l.setCdAnchor,
                      titleSize: 13.5,
                      selectedValue: defs.wheelOrientation,
                      keyOf: (v) => Key('chart_defaults_orientation_$v'),
                      options: [
                        ('asc_left', _l.setCdAscLeft),
                        ('aries_left', _l.setCdAriesLeft),
                        ('mc_top', _l.setCdMcTop),
                        ('asc_top', _l.setCdAscTop),
                        ('south_up', _l.setCdSouthUp),
                        ('custom', _l.setCdCustomRotation),
                      ],
                      onSelected: (v) =>
                          _update(defs.copyWith(wheelOrientation: v)),
                    ),
                    if (defs.wheelOrientation == 'custom')
                      _labeledSlider(
                        title:
                            _l.setCdWheelOffset('${defs.wheelRotationOffsetDeg.round()}'),
                        value: defs.wheelRotationOffsetDeg,
                        min: 0.0,
                        max: 359.0,
                        onChanged: (v) => _update(
                            defs.copyWith(wheelRotationOffsetDeg: v)),
                      ),
                    _switchRow(
                      key: const Key('chart_defaults_clockwise_switch'),
                      title: _l.setCdClockwise,
                      subtitle:
                          _l.setCdClockwiseSub,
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
                            title: _l.setCdRingStyle,
                            selectedValue: defs.zodiacRingStyle,
                            keyOf: (v) => Key('chart_defaults_ring_$v'),
                            options: [
                              ('standard', _l.setCdRingStandard),
                              ('element_tint', _l.setCdRingElement),
                              ('decans', _l.setCdRingDecans),
                              ('bounds_egyptian', _l.setCdRingBounds),
                              ('nakshatras', _l.setCdRingNakshatras),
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
                                label: Text(_l.setCdWhatDecans),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: _l.setCdDegreeFormat,
                            selectedValue: defs.degreeLabelPrecision,
                            keyOf: (v) => Key('chart_defaults_degfmt_$v'),
                            options: [
                              ('deg_min', '15°30\''),
                              ('deg_only', _l.setCdDegWhole),
                              ('deg_sign_min', '15°♉30\''),
                              ('decimal', _l.setCdDegDecimal),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(degreeLabelPrecision: v)),
                          ),
                        ],
                      ),
                    ),
                    _labeledSlider(
                      title:
                          _l.setCdSpread(formatDecimal(defs.planetGlyphSpreadDeg, 1)),
                      value: defs.planetGlyphSpreadDeg,
                      min: 5.0,
                      max: 16.0,
                      divisions: 22,
                      onChanged: (v) =>
                          _update(defs.copyWith(planetGlyphSpreadDeg: v)),
                    ),
                    _switchRow(
                      title: _l.setCdShowAspectLines,
                      value: defs.showAspectsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showAspectsDefault: v)),
                    ),
                    _switchRow(
                      title: _l.setCdShowLots,
                      value: defs.showLotsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showLotsDefault: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_show_transits_switch'),
                      title: _l.setCdShowTransits,
                      subtitle:
                          _l.setCdShowTransitsSub,
                      subtitleSize: 11,
                      value: defs.showTransitsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showTransitsDefault: v)),
                    ),
                    _switchRow(
                      title: _l.setCdShowDegreeRuler,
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
                      title: _l.setCdShowNakshatras,
                      subtitle:
                          _l.setCdShowNakshatrasSub,
                      subtitleSize: 11,
                      value: defs.showNakshatrasDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showNakshatrasDefault: v)),
                    ),
                    _chipGroup<String>(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                      title: _l.setCdMansions,
                      selectedValue: defs.lunarMansions,
                      keyOf: (v) => Key('chart_defaults_mansions_$v'),
                      options: [
                        ('off', _l.setCdMansionsOff),
                        ('equal', _l.setCdMansionsEqual),
                        ('stars', _l.setCdMansionsStars),
                      ],
                      onSelected: (v) =>
                          _update(defs.copyWith(lunarMansions: v)),
                      footer: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => showKnowledgebaseArticleSheet(
                            context,
                            slug: 'kb://mansions/overview',
                          ),
                          icon: const Icon(PIcons.menu_book_outlined, size: 15),
                          label: Text(_l.setCdWhatMansions),
                        ),
                      ),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_rx_badge_switch'),
                      title: _l.setCdShowRetro,
                      value: defs.showRetrogradeBadge,
                      onChanged: (v) =>
                          _update(defs.copyWith(showRetrogradeBadge: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_oob_badge_switch'),
                      title: _l.setCdShowOob,
                      value: defs.showOobBadge,
                      onChanged: (v) => _update(defs.copyWith(showOobBadge: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_karaka_badge_switch'),
                      title: _l.setCdShowKarakas,
                      subtitle:
                          _l.setCdShowKarakasSub,
                      subtitleSize: 11,
                      value: defs.showKarakaBadges,
                      onChanged: (v) => _update(defs.copyWith(showKarakaBadges: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_karaka_eight_switch'),
                      title: _l.setCdKarakaEight,
                      subtitle: _l.setCdKarakaEightSub,
                      subtitleSize: 11,
                      value: defs.karakaEight,
                      onChanged: (v) => _update(defs.copyWith(karakaEight: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_arabic_parts_switch'),
                      title: _l.setCdShowArabicParts,
                      subtitle:
                          _l.setCdShowArabicPartsSub,
                      subtitleSize: 11,
                      value: defs.showArabicPartsDefault,
                      onChanged: (v) =>
                          _update(defs.copyWith(showArabicPartsDefault: v)),
                    ),
                    _switchRow(
                      key: const Key('chart_defaults_fixed_stars_switch'),
                      title: _l.setCdShowStars,
                      subtitle:
                          _l.setCdShowStarsSub,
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
                            title: _l.setCdStarCatalog,
                            selectedValue: defs.fixedStarCatalog,
                            keyOf: (v) => Key('chart_defaults_star_catalog_$v'),
                            options: [
                              ('royal_4', _l.setCdStarsRoyal),
                              ('royal_behenian', _l.setCdStarsRoyalBehenian),
                              ('behenian_15', _l.setCdStarsBehenian),
                              ('major_30', _l.setCdStarsMajor),
                              ('all', _l.setCdStarsAll),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(fixedStarCatalog: v)),
                          ),
                          const SizedBox(height: 8),
                          _labeledSlider(
                            padding: EdgeInsets.zero,
                            title:
                                _l.setCdStarOrb(formatDecimal(defs.fixedStarOrbDeg, 2)),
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
                      title: _l.setCdStarsConjOnly,
                      subtitle:
                          _l.setCdStarsConjOnlySub,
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
                  header: _l.setCdSecWorkflow,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _chipGroup<String>(
                            title: _l.setCdTimePrecision,
                            selectedValue: defs.defaultTimePrecision,
                            options: [
                              ('EXACT', _l.setCdPrecExact),
                              ('NOON', _l.setCdPrecNoon),
                              ('SUNRISE', _l.setCdPrecSunrise),
                              ('UNKNOWN', _l.setCdPrecUnknown),
                            ],
                            onSelected: (v) =>
                                _update(defs.copyWith(defaultTimePrecision: v)),
                          ),
                          const SizedBox(height: 10),
                          _chipGroup<String>(
                            title: _l.setCdTimelineSpan,
                            selectedValue: defs.defaultTimelineSpan,
                            options: [
                              ('rolling_1y', '±1Y'),
                              ('rolling_5y', _l.setCdSpan5y),
                              ('rolling_10y', '±10Y'),
                              ('life_120y', _l.setCdSpan120y),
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
                          ? _l.setCdInvestigator(prof.displayName)
                          : _l.setCdSetupProfile,
                      subtitle: prof.hasProfile
                          ? _l.setCdTradition(prof.focusTradition)
                          : _l.setCdLinkNatal,
                      onTap: () => showInvestigatorProfileSheet(
                        context,
                        isFirstRun: !prof.promptCompleted,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      child: OutlinedButton.icon(
                        key: const Key('chart_defaults_reset_btn'),
                        onPressed: _resetAll,
                        icon: const Icon(PIcons.restore_rounded, size: 18),
                        label: Text(_l.setCdResetAll),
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
