part of '../../screens/chart_view_screen.dart';

// ─── Chart Settings Modal Sheet ───────────────────────────────────────────────

class _ChartSettingsSheet extends StatefulWidget {
  final Map<String, dynamic>? catalog;
  final Map<String, dynamic>? siderealCatalog;
  final double currentJdUt;
  final String currentHsys;
  final int? currentAyanamsa;
  final Map<String, dynamic>? currentSiderealConfig;
  final List<int> currentBodyIds;
  final String currentVargaDivision;
  final ValueChanged<String>? onVargaChanged;
  final VoidCallback? onOpenVargaAccordion;
  final bool showAsteroidsOnWheel;
  final String asteroidTier;
  final double asteroidOrbDeg;
  final void Function(bool showOnWheel, String tier, double orbDeg)?
      onAsteroidSettingsChanged;
  final void Function(
    String hsys,
    int? ayanamsa,
    Map<String, dynamic>? siderealConfig,
    List<int> bodyIds,
  ) onApply;

  const _ChartSettingsSheet({
    required this.catalog,
    this.siderealCatalog,
    required this.currentJdUt,
    required this.currentHsys,
    required this.currentAyanamsa,
    this.currentSiderealConfig,
    required this.currentBodyIds,
    this.currentVargaDivision = 'D1',
    this.onVargaChanged,
    this.onOpenVargaAccordion,
    this.showAsteroidsOnWheel = false,
    this.asteroidTier = 'goddess_4',
    this.asteroidOrbDeg = 1.5,
    this.onAsteroidSettingsChanged,
    required this.onApply,
  });

  @override
  State<_ChartSettingsSheet> createState() => _ChartSettingsSheetState();
}

class _ChartSettingsSheetState extends State<_ChartSettingsSheet> {
  late String _hsys;
  late bool _sidereal;
  late int _ayanamsaId;
  Map<String, dynamic>? _siderealConfig;
  late Set<int> _selectedBodies;
  bool _showAdvancedPoints = false;
  List<BodyCategory> _categories = const [];
  final Set<int> _seenBodies = {};

  void _reloadCategories() {
    _seenBodies.addAll(_selectedBodies);
    final cats = loadBodyCategories(_seenBodies);
    if (mounted) setState(() => _categories = cats);
  }

  /// Everyday bodies stay in view; angles, lots, asteroids, Uranian points
  /// and other specialist points sit behind a toggle.
  static bool _isAdvancedPoint(int id) =>
      !const {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 15, -101}.contains(id) &&
      !isMidpointId(id);
  late String _vargaDivision;
  late bool _showAsteroids;
  late String _asteroidTier;
  late double _asteroidOrbDeg;
  String _ayanamsaFilter = '';

  @override
  void initState() {
    super.initState();
    _hsys = widget.currentHsys;
    _sidereal =
        widget.currentAyanamsa != null || widget.currentSiderealConfig != null;
    _ayanamsaId = widget.currentAyanamsa ?? 1; // Lahiri default when sidereal
    _siderealConfig = widget.currentSiderealConfig;
    _selectedBodies = widget.currentBodyIds.toSet();
    _showAdvancedPoints = _selectedBodies.any(_isAdvancedPoint);
    _seenBodies.addAll(_selectedBodies);
    _categories = loadBodyCategories(_seenBodies);
    _vargaDivision = normalizeVargaCode(widget.currentVargaDivision);
    _showAsteroids = widget.showAsteroidsOnWheel;
    _asteroidTier = widget.asteroidTier;
    _asteroidOrbDeg = widget.asteroidOrbDeg.clamp(0.25, 5.0);
  }

  Widget _bodyChip(int id, List bodies) {
    final name = (bodies.firstWhere((b) => (b[0] as num).toInt() == id,
            orElse: () => null)?[1] as String?) ??
        ParabolaBridge().bodyName(id);
    final selected = _selectedBodies.contains(id);
    return GestureDetector(
      // Long-press sorts the body into or out of custom categories.
      onLongPress: () =>
          showBodyCategoryMembership(context, id, name, _reloadCategories),
      child: FilterChip(
        key: Key('chart_body_$id'),
        label: Text('${bodyGlyph(name)} $name',
            style: TextStyle(
                color: selected ? Colors.white : AppTheme.textMuted,
                fontFamily: 'AstroSymbols',
                fontSize: 11)),
        selected: selected,
        selectedColor: AppTheme.primary,
        backgroundColor: AppTheme.background,
        onSelected: (on) {
          setState(() {
            if (on) {
              _selectedBodies.add(id);
            } else if (_selectedBodies.length > 1) {
              _selectedBodies.remove(id);
            }
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final houseSystems = (widget.catalog?['houseSystems'] as List?) ??
        const [
          {'code': 'W', 'label': 'Whole Sign'},
          {'code': 'P', 'label': 'Placidus'},
          {'code': 'K', 'label': 'Koch'},
          {'code': 'E', 'label': 'Equal'},
        ];
    final ayanamsas = (widget.catalog?['ayanamsas'] as List?) ??
        const [
          {'id': 0, 'label': 'Fagan/Bradley'},
          {'id': 1, 'label': 'Lahiri'},
          {'id': 3, 'label': 'Raman'},
        ];
    final bodies = (widget.catalog?['bodies'] as List?) ??
        kPlanetIds.map((id) => [id, 'Body $id']).toList();

    final filteredAyanamsas = ayanamsas.where((a) {
      if (_ayanamsaFilter.trim().isEmpty) return true;
      return (a['label'] as String)
          .toLowerCase()
          .contains(_ayanamsaFilter.trim().toLowerCase());
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.94,
      builder: (context, scrollController) => Padding(
        padding: const EdgeInsets.all(20),
        child: ListView(
          controller: scrollController,
          children: [
            Row(
              children: [
                Text(
                  'CHART SETTINGS',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                  ),
                ),
                const Spacer(),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary),
                  onPressed: () {
                    final ordered = [
                      ...bodies
                          .map((b) => (b[0] as num).toInt())
                          .where(_selectedBodies.contains),
                      ..._selectedBodies.where(isMidpointId),
                    ];
                    widget.onApply(
                      _hsys,
                      _sidereal ? _ayanamsaId : null,
                      _sidereal ? _siderealConfig : null,
                      ordered.isNotEmpty ? ordered : List<int>.from(kPlanetIds),
                    );
                    if (_vargaDivision !=
                        normalizeVargaCode(widget.currentVargaDivision)) {
                      widget.onVargaChanged?.call(_vargaDivision);
                    }
                    if (_showAsteroids != widget.showAsteroidsOnWheel ||
                        _asteroidTier != widget.asteroidTier ||
                        (_asteroidOrbDeg - widget.asteroidOrbDeg).abs() >
                            0.01) {
                      widget.onAsteroidSettingsChanged?.call(
                        _showAsteroids,
                        _asteroidTier,
                        _asteroidOrbDeg,
                      );
                    }
                    Navigator.pop(context);
                  },
                  child: Text('APPLY',
                      style: TextStyle(
                          color: AppTheme.onPrimary, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 16),

            Text('HOUSE SYSTEM',
                style: TextStyle(
                    color: AppTheme.primaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: houseSystems.map((hs) {
                final code = hs['code'] as String;
                final label = hs['label'] as String;
                final selected = _hsys == code;
                return ChoiceChip(
                  label: Text(label,
                      style: TextStyle(
                          color: selected ? Colors.white : AppTheme.textMuted,
                          fontSize: 11)),
                  selected: selected,
                  selectedColor: AppTheme.primary,
                  backgroundColor: AppTheme.background,
                  onSelected: (_) => setState(() => _hsys = code),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            Text('ZODIAC SYSTEM',
                style: TextStyle(
                    color: AppTheme.primaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1)),
            const SizedBox(height: 8),
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Tropical'),
                  selected: !_sidereal,
                  selectedColor: AppTheme.primary,
                  backgroundColor: AppTheme.background,
                  onSelected: (_) => setState(() => _sidereal = false),
                ),
                const SizedBox(width: 10),
                ChoiceChip(
                  label: const Text('Sidereal'),
                  selected: _sidereal,
                  selectedColor: AppTheme.primary,
                  backgroundColor: AppTheme.background,
                  onSelected: (_) => setState(() => _sidereal = true),
                ),
              ],
            ),
            if (_sidereal) ...[
              const SizedBox(height: 10),
              TextField(
                onChanged: (v) => setState(() => _ayanamsaFilter = v),
                style: TextStyle(color: AppTheme.text, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Filter ${ayanamsas.length} ayanamsas...',
                  hintStyle: TextStyle(
                      color: AppTheme.textMuted, fontSize: 12),
                  prefixIcon: Icon(PIcons.search,
                      size: 16, color: AppTheme.textMuted),
                  filled: true,
                  fillColor: AppTheme.background,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: AppTheme.border)),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 160),
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.border),
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: filteredAyanamsas.length,
                  itemBuilder: (context, idx) {
                    final a = filteredAyanamsas[idx];
                    final id = (a['id'] as num).toInt();
                    final label = a['label'] as String;
                    final selected = id == _ayanamsaId;
                    return ListTile(
                      dense: true,
                      title: Text(label,
                          style: TextStyle(
                              color: selected
                                  ? AppTheme.secondary
                                  : AppTheme.text,
                              fontSize: 12,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.normal)),
                      trailing: selected
                          ? Icon(PIcons.check,
                              size: 16, color: AppTheme.secondary)
                          : null,
                      onTap: () => setState(() => _ayanamsaId = id),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              AdvancedSiderealOptionsDropdown(
                initialConfig: _siderealConfig,
                ayanamshaId: _ayanamsaId,
                siderealCatalog: widget.siderealCatalog,
                currentJdUt: widget.currentJdUt,
                bodyIds: widget.currentBodyIds,
                onAyanamshaIdChanged: (id) => setState(() => _ayanamsaId = id),
                onChanged: (cfg) => setState(() => _siderealConfig = cfg),
                onOpenObservatory: () {
                  Navigator.pop(context);
                  Navigator.pushNamed(
                    context,
                    '/sidereal_observatory',
                    arguments: {
                      'jdUt': widget.currentJdUt,
                      'bodyIds': widget.currentBodyIds,
                      'initialConfig': _siderealConfig,
                      'ayanamshaId': _ayanamsaId,
                    },
                  );
                },
              ),
            ],
            const SizedBox(height: 18),

            Text('TRACKED BODIES',
                style: TextStyle(
                    color: AppTheme.primaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1)),
            const SizedBox(height: 8),
            Text(
              'Tap a category to show or hide it. Long-press it to show only '
              'that category, or long-press a body to sort it into your own.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 8),
            BodyCategoryBar(
              categories: _categories
                  .where((c) =>
                      _showAdvancedPoints ||
                      c.custom ||
                      const {'planet', 'node'}.contains(c.id))
                  .toList(),
              selection: _selectedBodies,
              onSelection: (next) => setState(() {
                _selectedBodies = next;
                _seenBodies.addAll(next);
              }),
              onCategoriesChanged: _reloadCategories,
            ),
            const SizedBox(height: 10),
            for (final cat in _categories.where((c) =>
                !c.custom &&
                c.id != 'midpoint' &&
                (_showAdvancedPoints ||
                    const {'planet', 'node'}.contains(c.id)))) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(cat.name.toUpperCase(),
                    style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8)),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in cat.bodyIds) _bodyChip(id, bodies),
                ],
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('chart_settings_advanced_points'),
                onPressed: () =>
                    setState(() => _showAdvancedPoints = !_showAdvancedPoints),
                icon: Icon(
                    _showAdvancedPoints
                        ? PIcons.expand_less_rounded
                        : PIcons.expand_more_rounded,
                    size: 18),
                label: Text(_showAdvancedPoints
                    ? 'Fewer points'
                    : 'Advanced points: angles, lots, asteroids…'),
              ),
            ),
            const SizedBox(height: 14),
            Text('MIDPOINTS',
                style: TextStyle(
                    color: AppTheme.primaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1)),
            const SizedBox(height: 4),
            Text(
              'Add only the midpoints you work with; each one then shows on '
              'the wheel, in aspects, ACG and everywhere this chart is used.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in _seenBodies.where(isMidpointId))
                  GestureDetector(
                    onLongPress: () => showBodyCategoryMembership(
                        context, id, midpointLabel(id), _reloadCategories),
                    child: InputChip(
                      key: Key('chart_midpoint_$id'),
                      label: Text(
                        '${bodyGlyph(midpointLabel(id))} ${midpointLabel(id)}',
                        style: const TextStyle(
                            fontFamily: 'AstroSymbols', fontSize: 11),
                      ),
                      selected: _selectedBodies.contains(id),
                      onSelected: (on) => setState(() => on
                          ? _selectedBodies.add(id)
                          : _selectedBodies.remove(id)),
                      // Removing forgets the midpoint for this chart.
                      onDeleted: () => setState(() {
                        _selectedBodies.remove(id);
                        _seenBodies.remove(id);
                      }),
                    ),
                  ),
                ActionChip(
                  key: const Key('chart_add_midpoint'),
                  avatar: const Icon(PIcons.add, size: 16),
                  label: const Text('Add midpoint'),
                  onPressed: () async {
                    final id = await showMidpointPicker(context,
                        exclude: _selectedBodies.toSet());
                    if (id != null) {
                      setState(() {
                        _selectedBodies.add(id);
                        _seenBodies.add(id);
                      });
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              l10nOf(context).vargaDivisionHeading,
              style: TextStyle(
                color: AppTheme.gold,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final code in <String>[
                  'D1',
                  'D2',
                  'D3',
                  'D7',
                  'D9',
                  'D10',
                  'D12',
                  'D30',
                  'D60',
                  'D150',
                  if (!const [
                    'D1',
                    'D2',
                    'D3',
                    'D7',
                    'D9',
                    'D10',
                    'D12',
                    'D30',
                    'D60',
                    'D150',
                  ].contains(_vargaDivision))
                    _vargaDivision,
                ])
                  ChoiceChip(
                    key: Key('settings_varga_chip_$code'),
                    label: Text(
                      '$code ${vargaMetaForCode(code).sanskrit}',
                      style: TextStyle(
                        color: _vargaDivision == code
                            ? Colors.white
                            : AppTheme.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: _vargaDivision == code,
                    selectedColor: AppTheme.gold,
                    backgroundColor: AppTheme.background,
                    onSelected: (_) => setState(() => _vargaDivision = code),
                  ),
                if (widget.onOpenVargaAccordion != null)
                  ActionChip(
                    key: const Key('settings_varga_all22_btn'),
                    avatar: Icon(PIcons.expand_circle_down_outlined,
                        size: 16, color: AppTheme.secondary),
                    label: Text(
                      l10nOf(context).vargaAll22AccordionBtn,
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    backgroundColor: AppTheme.background,
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpenVargaAccordion?.call();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              l10nOf(context).asteroidsOverlayHeading,
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            SwitchListTile.adaptive(
              key: const Key('settings_asteroids_wheel_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                l10nOf(context).asteroidsShowOnChart,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                l10nOf(context).asteroidsEphemSubtitle,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
              value: _showAsteroids,
              activeThumbColor: AppTheme.secondary,
              onChanged: (v) => setState(() => _showAsteroids = v),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final pair in const [
                  ('goddess_4', '4 Goddess'),
                  ('classic_16', '16 Classic'),
                  ('extended_50', '50 Extended'),
                  ('all_300', 'All 300'),
                ])
                  ChoiceChip(
                    key: Key('settings_asteroid_tier_${pair.$1}'),
                    label: Text(
                      pair.$2,
                      style: TextStyle(
                        color: _asteroidTier == pair.$1
                            ? Colors.white
                            : AppTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                    selected: _asteroidTier == pair.$1,
                    selectedColor: AppTheme.secondary,
                    backgroundColor: AppTheme.background,
                    onSelected: (_) => setState(() => _asteroidTier = pair.$1),
                  ),
              ],
            ),
            Row(
              children: [
                Text(
                  'Conjunction Orb: ${_asteroidOrbDeg.toStringAsFixed(2)}°',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                Expanded(
                  child: Slider.adaptive(
                    key: const Key('settings_asteroid_orb_slider'),
                    min: 0.25,
                    max: 5.0,
                    divisions: 19,
                    value: _asteroidOrbDeg,
                    activeColor: AppTheme.secondary,
                    onChanged: (v) => setState(() => _asteroidOrbDeg = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(l10nOf(context).chartOverlaysHeading.toUpperCase(),
                style: TextStyle(
                    color: AppTheme.primaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1)),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: AppThemeController.instance,
              builder: (context, _) {
                final l10n = l10nOf(context);
                final ctrl = AppThemeController.instance;
                final ov = ctrl.defaultChartSettings.chartOverlays;
                final tradOn = ctrl.isTraditionalLensActive;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (tradOn) ...[
                          FilterChip(
                            key: const Key('settings_overlay_antiscia'),
                            label: const Text('Antiscia (180° − λ)',
                                style: TextStyle(fontSize: 11)),
                            selected: ov.antisciaMirrors,
                            onSelected: (v) => ctrl.updateChartOverlays(
                                ov.copyWith(antisciaMirrors: v)),
                          ),
                          FilterChip(
                            key: const Key('settings_overlay_contra_antiscia'),
                            label: const Text('Contra-Antiscia',
                                style: TextStyle(fontSize: 11)),
                            selected: ov.contraAntisciaMirrors,
                            onSelected: (v) => ctrl.updateChartOverlays(
                                ov.copyWith(contraAntisciaMirrors: v)),
                          ),
                          FilterChip(
                            key: const Key('settings_overlay_bounds'),
                            label: const Text('Bounds Ring',
                                style: TextStyle(fontSize: 11)),
                            selected: ov.boundsTermsRing,
                            onSelected: (v) => ctrl.updateChartOverlays(
                                ov.copyWith(boundsTermsRing: v)),
                          ),
                        ],
                        FilterChip(
                          key: const Key('settings_overlay_special_lagnas'),
                          label: const Text('Special Lagnas',
                              style: TextStyle(fontSize: 11)),
                          selected: ov.specialLagnas,
                          onSelected: (v) => ctrl.updateChartOverlays(
                              ov.copyWith(specialLagnas: v)),
                        ),
                        FilterChip(
                          key: const Key('settings_overlay_arudha'),
                          label: const Text('Arudha Padas',
                              style: TextStyle(fontSize: 11)),
                          selected: ov.arudhaPadas,
                          onSelected: (v) => ctrl.updateChartOverlays(
                              ov.copyWith(arudhaPadas: v)),
                        ),
                        if (tradOn)
                          FilterChip(
                            key: const Key('settings_overlay_almuten'),
                            label: const Text('Almuten Ring',
                                style: TextStyle(fontSize: 11)),
                            selected: ov.almutenHighlight,
                            onSelected: (v) => ctrl.updateChartOverlays(
                                ov.copyWith(almutenHighlight: v)),
                          ),
                      ],
                    ),
                    if (!tradOn) ...[
                      const SizedBox(height: 6),
                      Text(
                        l10n.chartOverlaysTraditionalHint,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Nav button ───────────────────────────────────────────────────────────────

class _TimelineDockChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TimelineDockChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? AppTheme.secondary.withValues(alpha: 0.18)
              : AppTheme.surfaceHighlight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? AppTheme.secondary : AppTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? AppTheme.secondary : AppTheme.text,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _PlanetPanRecognizer extends PanGestureRecognizer {
  Offset? _downGlobal;
  bool _claimed = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _downGlobal = event.position;
    _claimed = false;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    super.handleEvent(event);
    if (event is PointerMoveEvent &&
        !_claimed &&
        _downGlobal != null &&
        (event.position - _downGlobal!).distance >= 6.0) {
      _claimed = true;
      resolve(GestureDisposition.accepted);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _downGlobal = null;
      _claimed = false;
    }
  }
}

class _PinnedOuterTransitRing {
  final String id;
  final String label;
  final double jdUt;
  final String utcDatetime;
  final Map<String, dynamic> chartArgs;
  final List<Map<String, dynamic>> planets;
  final List<Map<String, dynamic>> crossAspects;
  final List<Map<String, dynamic>> transitInBaseHouses;
  final Color color;
  String? savedChartId;
  String? savedCaseId;

  _PinnedOuterTransitRing({
    required this.id,
    required this.label,
    required this.jdUt,
    required this.utcDatetime,
    required this.chartArgs,
    required this.planets,
    required this.crossAspects,
    required this.transitInBaseHouses,
    required this.color,
    this.savedChartId,
    this.savedCaseId,
  });

  bool get isSaved => savedChartId != null && savedChartId!.isNotEmpty;
}
