import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/acg_knowledge.dart';
import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../services/cast_session_service.dart';
import '../theme.dart';
import '../utils/civil_time.dart';
import '../widgets/body_categories.dart';
import '../widgets/cast_remote_sheet.dart';
import '../widgets/chart_context_selector_bar.dart';
import '../widgets/export_and_send_sheet.dart';
import 'acg_globe_painter.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

export '../data/acg_knowledge.dart'
    show kAcgPlanetColors, kAcgPlanetSymbols, acgColorForPlanet, acgSymbolForPlanet;

/// Pure timestamp-derived ACG camera trajectory evaluator (zero wall-clock or
/// frame-accumulation state) for deterministic headless production rendering.
({double centerLonDeg, double centerLatDeg, double zoom})
    evaluateDeterministicAcgCamera({
  required double mediaTimeSec,
  double baseLonDeg = -35.0,
  double baseLatDeg = 22.0,
  double baseZoom = 1.05,
  double spinDegPerSec = 18.0,
}) {
  final rawLon = (baseLonDeg + mediaTimeSec * spinDegPerSec + 180.0) % 360.0;
  final wrappedLon = (rawLon < 0 ? rawLon + 360.0 : rawLon) - 180.0;
  final latOsc =
      (baseLatDeg + 10.0 * math.sin(mediaTimeSec * 0.7)).clamp(-80.0, 80.0);
  final zoomPulse =
      (baseZoom + 0.18 * (0.5 - 0.5 * math.cos(mediaTimeSec * 0.9)))
          .clamp(0.75, 4.0);
  return (centerLonDeg: wrappedLon, centerLatDeg: latOsc, zoom: zoomPulse);
}

class ACGViewScreen extends StatefulWidget {
  const ACGViewScreen({super.key});

  @override
  State<ACGViewScreen> createState() => _ACGViewScreenState();
}

class _ACGViewScreenState extends State<ACGViewScreen>
    with TickerProviderStateMixin {
  ResolvedChartContext? _ctx;
  double? _jdUt;
  double? _birthLat;
  double? _birthLon;
  List<int>? _bodyIds;

  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _mapData;
  double _maxOrbDeg = 5.0;
  String? _selectedPlanetFilter;
  String? _selectedAngleFilter;
  Map<String, dynamic>? _selectedCity;

  // View & 3D Globe camera state (3D vector globe is primary view)
  bool _isGlobeMode = true;
  double _centerLonDeg = -35.0;
  double _centerLatDeg = 22.0;
  double _zoom = 1.05;
  bool _autoSpin = false;

  // Drag / pinch tracking
  double _scaleStartZoom = 1.05;
  Offset? _lastFocalPoint;

  // Animations
  late final AnimationController _spinController;
  DateTime _lastSpinTick = DateTime.now();
  late final AnimationController _inertiaController;
  double _velLonDegPerSec = 0.0;
  double _velLatDegPerSec = 0.0;
  late final AnimationController _flyController;
  double _flyStartLon = 0.0;
  double _flyStartLat = 0.0;
  double _flyStartZoom = 1.0;
  double _flyEndLon = 0.0;
  double _flyEndLat = 0.0;
  double _flyEndZoom = 1.0;

  // Interactive hover & pinned inspector
  AcgHitTarget? _hoveredTarget;
  Offset? _hoverCursorPos;
  ({double lon, double lat})? _hoverGeoCoords;
  AcgKnowledgeEntry? _hoveredKnowledge;
  AcgKnowledgeEntry? _pinnedKnowledge;
  Map<String, dynamic>? _highlightedParan;
  String? _highlightedZenithPlanet;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    )..addListener(_onSpinTick);

    _inertiaController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..addListener(_onInertiaTick);

    _flyController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    )..addListener(_onFlyTick);
  }

  @override
  void dispose() {
    _spinController.dispose();
    _inertiaController.dispose();
    _flyController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_jdUt != null) return;
    final resolved = resolveSmartChartFallback(
      routeArgs: ModalRoute.of(context)?.settings.arguments,
    );
    _applyContext(resolved, fromInit: true);
  }

  void _applyContext(ResolvedChartContext next, {bool fromInit = false}) {
    void updateFields() {
      _ctx = next;
      _jdUt = next.jdUt;
      _birthLat = next.lat;
      _birthLon = next.lon;
      _bodyIds = next.bodyIds;
      _centerLonDeg = next.lon;
      _centerLatDeg = next.lat.clamp(-70.0, 70.0);
    }

    if (fromInit) {
      updateFields();
    } else {
      setState(updateFields);
    }
    _fetchAcgData();
  }

  Future<void> _fetchAcgData() async {
    if (_jdUt == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = ParabolaBridge().getAcgMapData(
        jdUt: _jdUt!,
        maxOrbDeg: _maxOrbDeg,
        bodyIds: _bodyIds,
      );
      if (!mounted) return;
      if (res == null) {
        setState(() {
          _loading = false;
          _error = l10nOf(context).toolAcgFailedToComputeAstrocartographyLines;
        });
      } else {
        setState(() {
          _loading = false;
          _mapData = res;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _onSpinTick() {
    if (!_autoSpin || !_isGlobeMode || !mounted) return;
    final now = DateTime.now();
    final dt =
        (now.difference(_lastSpinTick).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastSpinTick = now;
    setState(() {
      _centerLonDeg = _wrapLonDeg(_centerLonDeg + 7.5 * dt);
    });
  }

  void _setAutoSpin(bool enable) {
    setState(() => _autoSpin = enable);
    if (enable && _isGlobeMode) {
      _inertiaController.stop();
      _flyController.stop();
      _lastSpinTick = DateTime.now();
      _spinController.repeat();
    } else {
      _spinController.stop();
    }
  }

  void _onInertiaTick() {
    if (!mounted) return;
    final decay = 1.0 - Curves.easeOutCubic.transform(_inertiaController.value);
    const dt = 1.0 / 60.0;
    setState(() {
      _centerLonDeg = _wrapLonDeg(_centerLonDeg + _velLonDegPerSec * decay * dt);
      _centerLatDeg =
          (_centerLatDeg + _velLatDegPerSec * decay * dt).clamp(-88.5, 88.5);
    });
  }

  void _onFlyTick() {
    if (!mounted) return;
    final t = Curves.easeOutCubic.transform(_flyController.value);
    final dLon = _wrapLonDeg(_flyEndLon - _flyStartLon);
    setState(() {
      _centerLonDeg = _wrapLonDeg(_flyStartLon + dLon * t);
      _centerLatDeg =
          (_flyStartLat + (_flyEndLat - _flyStartLat) * t).clamp(-88.5, 88.5);
      _zoom = _flyStartZoom + (_flyEndZoom - _flyStartZoom) * t;
    });
  }

  void _flyTo(double lonDeg, double latDeg, {double? targetZoom}) {
    if (_autoSpin) _setAutoSpin(false);
    _inertiaController.stop();
    _flyStartLon = _centerLonDeg;
    _flyStartLat = _centerLatDeg;
    _flyStartZoom = _zoom;
    _flyEndLon = _wrapLonDeg(lonDeg);
    _flyEndLat = latDeg.clamp(-88.5, 88.5);
    _flyEndZoom = (targetZoom ?? math.max(_zoom, 1.55)).clamp(1.0, 8.0);
    _flyController.forward(from: 0.0);
  }

  static double _wrapLonDeg(double lon) {
    var v = (lon + 180.0) % 360.0;
    if (v < 0) v += 360.0;
    return v - 180.0;
  }

  List<Map<String, dynamic>> get _curves => asMapList(_mapData?['curves']);

  List<Map<String, dynamic>> get _cities => asMapList(_mapData?['cities']);

  List<Map<String, dynamic>> get _parans => asMapList(_mapData?['parans']);

  AcgHitTarget? _hitTestAt(
    Offset localPos,
    Size canvasSize, {
    required List<Map<String, dynamic>> curves,
    required List<Map<String, dynamic>> cities,
    required List<Map<String, dynamic>> parans,
  }) =>
      _isGlobeMode
          ? hitTestGlobe(
              localPos: localPos,
              size: canvasSize,
              centerLonDeg: _centerLonDeg,
              centerLatDeg: _centerLatDeg,
              zoom: _zoom,
              curves: curves,
              cities: cities,
              parans: parans,
              planetFilter: _selectedPlanetFilter,
              angleFilter: _selectedAngleFilter,
              birthLat: _birthLat,
              birthLon: _birthLon,
            )
          : hitTestFlatMap(
              localPos: localPos,
              size: canvasSize,
              curves: curves,
              cities: cities,
              parans: parans,
              planetFilter: _selectedPlanetFilter,
              angleFilter: _selectedAngleFilter,
              birthLat: _birthLat,
              birthLon: _birthLon,
            );

  ({double dLon, double dLat}) _pixelsToGlobeDeg(Offset px, Size size) {
    final proj = GlobeProjection.forSize(
      size: size,
      centerLonDeg: _centerLonDeg,
      centerLatDeg: _centerLatDeg,
      zoom: _zoom,
    );
    final degPerPx = 180.0 / (math.pi * proj.radiusPx);
    final cosLat = math.max(0.28, math.cos(_centerLatDeg * math.pi / 180.0));
    return (dLon: -(px.dx * degPerPx) / cosLat, dLat: px.dy * degPerPx);
  }

  AcgKnowledgeEntry _knowledgeForHit(AcgHitTarget hit) {
    switch (hit) {
      case AcgHitCity(:final city):
        return AcgKnowledge.explainCityHit(city);
      case AcgHitParan(:final paran):
        return AcgKnowledge.explainParan(
          paran['planetA']?.toString() ?? 'Sun',
          paran['angleA']?.toString() ?? 'MC',
          paran['planetB']?.toString() ?? 'Jupiter',
          paran['angleB']?.toString() ?? 'ASC',
          (paran['lat'] as num?)?.toDouble() ?? 0.0,
          lon: (paran['lon'] as num?)?.toDouble(),
          nearestCity: paran['nearestCity']?.toString(),
          country: paran['nearestCountry']?.toString(),
          distanceKm: (paran['distanceKm'] as num?)?.toDouble(),
          majorCities: (paran['majorCities'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const [],
        );
      case AcgHitZenith(:final planet, :final isNadir, :final lat, :final lon):
        return AcgKnowledge.explainZenith(planet, lat, lon, isNadir: isNadir);
      case AcgHitNatal(:final lat, :final lon):
        return AcgKnowledge.explainNatal(lat, lon);
      case AcgHitLine(:final planet, :final angle, :final lat, :final lon):
        return AcgKnowledge.explainLine(planet, angle, lat: lat, lon: lon);
    }
  }

  void _updateHover(Offset localPos, Size canvasSize) {
    final hit = _hitTestAt(
      localPos,
      canvasSize,
      curves: _curves,
      cities: _cities,
      parans: _parans,
    );

    ({double lon, double lat})? geo;
    if (_isGlobeMode) {
      geo = GlobeProjection.forSize(
        size: canvasSize,
        centerLonDeg: _centerLonDeg,
        centerLatDeg: _centerLatDeg,
        zoom: _zoom,
      ).unprojectToLonLat(localPos);
    } else if (canvasSize.width > 0 && canvasSize.height > 0) {
      geo = (
        lon: (localPos.dx / canvasSize.width) * 360.0 - 180.0,
        lat: 90.0 - (localPos.dy / canvasSize.height) * 180.0,
      );
    }

    setState(() {
      _hoveredTarget = hit;
      _hoverCursorPos = localPos;
      _hoverGeoCoords = geo;
      _hoveredKnowledge = hit != null ? _knowledgeForHit(hit) : null;
      if (hit is AcgHitParan) {
        _highlightedParan = hit.paran;
      } else if (_pinnedKnowledge?.topic != 'paran') {
        _highlightedParan = null;
      }
      if (hit is AcgHitZenith) {
        _highlightedZenithPlanet = hit.planet;
      } else {
        _highlightedZenithPlanet = null;
      }
    });
  }

  void _pinHitTarget(AcgHitTarget hit) {
    final entry = _knowledgeForHit(hit);
    setState(() {
      _pinnedKnowledge = entry;
      if (hit is AcgHitCity) {
        _selectedCity = hit.city;
        _highlightedParan = null;
      } else if (hit is AcgHitParan) {
        _highlightedParan = hit.paran;
      } else {
        _highlightedParan = null;
      }
    });

    // Cross-enrich from Rust Intent Bus asynchronously without blocking UI responsiveness.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        Map<String, dynamic>? rustExplain;
        if (hit is AcgHitLine) {
          rustExplain = ParabolaBridge().explainAcgFeature(
            topic: 'line',
            planetA: hit.planet,
            angleA: hit.angle,
          );
        } else if (hit is AcgHitParan) {
          rustExplain = ParabolaBridge().explainAcgFeature(
            topic: 'paran',
            planetA: hit.paran['planetA']?.toString(),
            angleA: hit.paran['angleA']?.toString(),
            planetB: hit.paran['planetB']?.toString(),
            angleB: hit.paran['angleB']?.toString(),
            latDeg: (hit.paran['lat'] as num?)?.toDouble(),
          );
        } else if (hit is AcgHitZenith) {
          rustExplain = ParabolaBridge().explainAcgFeature(
            topic: hit.isNadir ? 'nadir' : 'zenith',
            planetA: hit.planet,
            latDeg: hit.lat,
          );
        }
        if (rustExplain != null && mounted && _pinnedKnowledge == entry) {
          setState(() {
            _pinnedKnowledge = AcgKnowledgeEntry(
              topic: entry.topic,
              title: entry.title,
              subtitle: entry.subtitle,
              astronomy:
                  rustExplain?['astronomy']?.toString() ?? entry.astronomy,
              astrology:
                  rustExplain?['astrology']?.toString() ?? entry.astrology,
              keywords: (rustExplain?['keywords'] as List?)
                      ?.map((e) => e.toString())
                      .toList() ??
                  entry.keywords,
              kbSlug: rustExplain?['kbSlug']?.toString() ?? entry.kbSlug,
              accentColor: entry.accentColor,
              lat: entry.lat,
              lon: entry.lon,
            );
          });
        }
      } catch (_) {
        // Keep synchronous explainer cleanly if offline / headless test.
      }
    });
  }

  void _showKbArticleDialog(AcgKnowledgeEntry entry) {
    final topicDesc = kAcgKnowledgeCatalog[entry.kbSlug] ?? entry.title;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: entry.accentColor.withValues(alpha: 0.5)),
        ),
        title: Row(
          children: [
            Icon(PIcons.menu_book_rounded, color: entry.accentColor, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                entry.title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: entry.accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: entry.accentColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  l10nOf(context).toolAcgKbLink('${entry.kbSlug}'),
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: entry.accentColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                topicDesc,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.text,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l10nOf(context).toolAcgAstronomicalMechanics,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.secondary,
                ),
              ),
              const SizedBox(height: 3),
              Text(entry.astronomy,
                  style: const TextStyle(fontSize: 12.5, height: 1.4)),
              const SizedBox(height: 10),
              Text(
                l10nOf(context).toolAcgAstrologicalInterpretation,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primaryText,
                ),
              ),
              const SizedBox(height: 3),
              Text(entry.astrology,
                  style: const TextStyle(fontSize: 12.5, height: 1.4)),
              const SizedBox(height: 12),
              Text(
                l10nOf(context).toolAcgFullLongFormEssaysAndRelocatedChartCaseStudi,
                style: TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: AppTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10nOf(context).actionClose),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final curves = _curves;
    final cities = _cities;
    final parans = _parans;

    final filteredCities = cities.where((c) {
      final p = c['planet']?.toString() ?? '';
      final a = c['angle']?.toString() ?? '';
      if (_selectedPlanetFilter != null && p != _selectedPlanetFilter) {
        return false;
      }
      if (_selectedAngleFilter != null && a != _selectedAngleFilter) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final cityStr =
            '${c['city']} ${c['admin1']} ${c['country']} $p $a'.toLowerCase();
        if (!cityStr.contains(q)) return false;
      }
      return true;
    }).toList();

    final filteredParans = parans.where((p) {
      final pa = p['planetA']?.toString() ?? '';
      final pb = p['planetB']?.toString() ?? '';
      final aa = p['angleA']?.toString() ?? '';
      final ab = p['angleB']?.toString() ?? '';
      if (_selectedPlanetFilter != null &&
          pa != _selectedPlanetFilter &&
          pb != _selectedPlanetFilter) {
        return false;
      }
      if (_selectedAngleFilter != null &&
          aa != _selectedAngleFilter &&
          ab != _selectedAngleFilter) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final s =
            '$pa $aa $pb $ab ${p['nearestCity']} ${(p['majorCities'] as List?)?.join(' ') ?? ''}'
                .toLowerCase();
        if (!s.contains(q)) return false;
      }
      return true;
    }).toList();

    final rawArgs = ModalRoute.of(context)?.settings.arguments;
    final chartTitle = resolveChartTitle(
      rawArgs is Map ? rawArgs.cast<String, dynamic>() : null,
      fallback: '',
    );

    final narrowBar = MediaQuery.sizeOf(context).width < 600;
    PrintJob printMap(AppLocalizations l) => acgJob(
          l,
          title: [chartTitle, l.toolAcgAstrocartography].where((x) => x.isNotEmpty).join(' — '),
          subtitle: _jdUt == null
              ? ''
              : formatChartMoment(_jdUt!,
                  lat: _birthLat, lon: _birthLon, hasLocation: _birthLat != null, weekday: false),
          curves: curves,
          cities: cities,
          parans: parans,
          planet: _selectedPlanetFilter,
          angle: _selectedAngleFilter,
          birthLat: _birthLat,
          birthLon: _birthLon,
        );
    final barActions = <(Key?, IconData, String, VoidCallback)>[
      if (_jdUt != null)
        (const Key('acg_bodies_btn'), PIcons.adjust_rounded, l10nOf(context).toolAcgChooseBodies, () async {
          final picked = await showBodySelectionSheet(
            context,
            title: l10nOf(context).toolAcgBodiesOnTheMap,
            initial: _bodyIds ??
                AppThemeController.instance.defaultChartSettings.effectiveBodyIds(),
          );
          if (picked == null || !mounted) return;
          setState(() => _bodyIds = picked.toList());
          _fetchAcgData();
        }),
      if (ParabolaFeatureGates.castingEnabled)
        (const Key('acg_cast_btn'), PIcons.cast_rounded, l10nOf(context).toolAcgCast3dGlobeToWideDisplay, () {
          CastSessionService.instance.syncContext(
            viewMode: 'acg_globe',
            title: chartTitle.isNotEmpty ? 'ACG • $chartTitle' : 'Astrocartography Globe',
            jdUt: _jdUt,
            globeLat: _centerLatDeg,
            globeLon: _centerLonDeg,
            globeZoom: _zoom,
            acg2dMode: !_isGlobeMode,
            acgCurves: curves,
            acgCities: cities,
            acgParans: parans,
          );
          showCastConnectSheet(context);
        }),
      if (curves.isNotEmpty)
        (const Key('acg_print_btn'), PIcons.print_rounded, l10nOf(context).printAction,
            () => showPrintSheet(context, printMap)),
      if (_jdUt != null)
        (const Key('acg_export_send_btn'), PIcons.ios_share_rounded, l10nOf(context).toolAcgExportAcgReport, () {
          showExportAndSendSheet(
            context,
            printJob: printMap,
            artifactKind: 'acg',
            title: chartTitle.isNotEmpty ? 'ACG • $chartTitle' : 'ACG Report',
            jdUt: _jdUt,
          );
        }),
      if (_jdUt != null)
        (null, PIcons.refresh, l10nOf(context).toolAcgRecomputeLinesParans, _fetchAcgData),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              chartTitle.isNotEmpty
                  ? '${l10nOf(context).toolAcgAstrocartography} • $chartTitle'
                  : 'PARABOLA — ${l10nOf(context).toolAcgAstrocartography}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              _isGlobeMode
                  ? l10nOf(context).toolAcgInteractive3dSphericalGlobeHoverClickLinesOr
                  : l10nOf(context).toolAcg2dEquirectangularMapGlobalLatitudeBands,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          ],
        ),
        actions: [
          const LanguageQuickToggleButton(),
          // The bar cannot grow: long labels or large text shrink the toggle
          // to fit (the full labels stay in the semantics tree and tooltips).
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              child: FittedBox(fit: BoxFit.scaleDown, child: _buildModeToggle()),
            ),
          ),
          // Phones can't fit three more icons beside the mode toggle.
          if (narrowBar)
            PopupMenuButton<VoidCallback>(
              key: const Key('acg_more_menu_btn'),
              tooltip: l10nOf(context).toolAcgMore,
              icon: Icon(PIcons.more_horiz_rounded, color: AppTheme.secondary),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                for (final a in barActions)
                  PopupMenuItem<VoidCallback>(
                    key: a.$1,
                    value: a.$4,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(a.$2, color: AppTheme.secondary),
                      title: Text(a.$3),
                    ),
                  ),
              ],
            )
          else
            for (final a in barActions)
              IconButton(
                key: a.$1,
                tooltip: a.$3,
                icon: Icon(a.$2, color: AppTheme.secondary, size: 19),
                onPressed: a.$4,
              ),
          const SizedBox(width: 4),
        ],
      ),
      body: _jdUt == null
          ? _buildEmptyState()
          : Column(
              children: [
                if (_ctx != null)
                  ChartContextSelectorBar(
                    current: _ctx!,
                    onContextChanged: _applyContext,
                  ),
                _buildFilterToolbar(),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 960;
                      final mapStage =
                          _buildMapStage(curves, cities, parans);
                      final explorer = _buildExplorerPanel(
                        filteredCities,
                        filteredParans,
                        curves,
                      );
                      if (isWide) {
                        return Row(
                          children: [
                            Expanded(flex: 7, child: mapStage),
                            _wrapExplorerPanel(explorer, isWide: true),
                          ],
                        );
                      }
                      final mapHeight =
                          math.max(220.0, constraints.maxHeight * 0.54);
                      return Column(
                        children: [
                          SizedBox(height: mapHeight, child: mapStage),
                          Expanded(
                            child: _wrapExplorerPanel(explorer, isWide: false),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _wrapExplorerPanel(Widget explorer, {required bool isWide}) {
    return Container(
      width: isWide ? 360 : null,
      decoration: BoxDecoration(
        border: Border(
          left: isWide ? BorderSide(color: AppTheme.border) : BorderSide.none,
          top: isWide ? BorderSide.none : BorderSide(color: AppTheme.border),
        ),
      ),
      child: Material(color: AppTheme.surface, child: explorer),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PIcons.public, size: 52, color: AppTheme.secondary.withValues(alpha: 0.8)),
            const SizedBox(height: 12),
            Text(
              l10nOf(context).toolZrNoChartSelected,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              l10nOf(context).toolAcgOpenOrComputeANatalChartFirstToProjectPlanet,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeToggle() {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _modePill(l10nOf(context).toolAcg3dGlobe, PIcons.public, true, 'GLOBE3D'),
          _modePill(l10nOf(context).toolAcg2dMap, PIcons.map_outlined, false, 'FLAT2D'),
        ],
      ),
    );
  }

  Widget _modePill(
      String label, IconData icon, bool globeTarget, String conceptKey) {
    final active = _isGlobeMode == globeTarget;
    final info = AcgKnowledge.explainConcept(conceptKey);
    return Tooltip(
      message: '${info.title}\n${info.astrology}',
      waitDuration: const Duration(milliseconds: 200),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () {
          setState(() => _isGlobeMode = globeTarget);
          if (!globeTarget && _autoSpin) _setAutoSpin(false);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? AppTheme.secondary.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: active
                ? Border.all(color: AppTheme.secondary.withValues(alpha: 0.55))
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 14,
                  color: active ? AppTheme.secondary : AppTheme.textMuted),
              // Very narrow screens keep the icons; labels stay in tooltips.
              if (MediaQuery.sizeOf(context).width >= 340) ...[
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: active ? AppTheme.secondary : AppTheme.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterToolbar() {
    final bodyNames = _curves
        .map((c) => c['planet']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .toList();
    final orbInfo = AcgKnowledge.explainConcept('ORB');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _filterChip(l10nOf(context).toolAcgAllPlanets, _selectedPlanetFilter == null, () {
              setState(() => _selectedPlanetFilter = null);
            }, AppTheme.primary),
            const SizedBox(width: 4),
            for (final name in bodyNames) ...[
              _filterChip(
                '${acgSymbolForPlanet(name)} ${localizeAstroName(l10nOf(context), name)}',
                _selectedPlanetFilter == name,
                () => setState(() {
                  _selectedPlanetFilter =
                      _selectedPlanetFilter == name ? null : name;
                }),
                acgColorForPlanet(name),
              ),
              const SizedBox(width: 4),
            ],
            const SizedBox(width: 10),
            Container(width: 1, height: 22, color: AppTheme.border),
            const SizedBox(width: 10),
            for (final angle in const ['MC', 'IC', 'ASC', 'DSC']) ...[
              Tooltip(
                message:
                    '${AcgKnowledge.explainConcept(angle).title}\n${AcgKnowledge.explainConcept(angle).astrology}',
                waitDuration: const Duration(milliseconds: 150),
                child: _filterChip(
                  angle,
                  _selectedAngleFilter == angle,
                  () => setState(() {
                    _selectedAngleFilter =
                        _selectedAngleFilter == angle ? null : angle;
                  }),
                  AppTheme.secondary,
                ),
              ),
              const SizedBox(width: 4),
            ],
            const SizedBox(width: 12),
            Tooltip(
              message: '${orbInfo.title}\n${orbInfo.astronomy}\n${orbInfo.astrology}',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10nOf(context).toolAcgOrb(formatDecimal(_maxOrbDeg, 1)),
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(
                    width: 105,
                    child: Slider.adaptive(
                      value: _maxOrbDeg,
                      min: 1.0,
                      max: 10.0,
                      divisions: 18,
                      onChanged: (v) => setState(() => _maxOrbDeg = v),
                      onChangeEnd: (_) => _fetchAcgData(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(
      String label, bool selected, VoidCallback onTap, Color color) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.22) : AppTheme.surfaceHighlight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color.withValues(alpha: 0.85) : AppTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontFamily: 'AstroSymbols',
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? color : AppTheme.text,
          ),
        ),
      ),
    );
  }

  Widget _buildMapStage(
    List<Map<String, dynamic>> curves,
    List<Map<String, dynamic>> cities,
    List<Map<String, dynamic>> parans,
  ) {
    if (_loading && _mapData == null) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_error != null && _mapData == null) {
      return Center(
        child: Text(_error!, style: TextStyle(color: AppTheme.error)),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final hoveredPlanet = _hoveredTarget is AcgHitLine
            ? (_hoveredTarget as AcgHitLine).planet
            : (_hoveredTarget is AcgHitCity
                ? (_hoveredTarget as AcgHitCity).city['planet']?.toString()
                : (_hoveredTarget is AcgHitZenith
                    ? (_hoveredTarget as AcgHitZenith).planet
                    : _selectedPlanetFilter));
        final hoveredAngle = _hoveredTarget is AcgHitLine
            ? (_hoveredTarget as AcgHitLine).angle
            : (_hoveredTarget is AcgHitCity
                ? (_hoveredTarget as AcgHitCity).city['angle']?.toString()
                : _selectedAngleFilter);

        return Container(
          color: const Color(0xFF070B17),
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // Interactive pointer + gesture surface
              Positioned.fill(
                child: Listener(
                  onPointerSignal: (sig) {
                    if (!_isGlobeMode) return;
                    if (sig is PointerScrollEvent) {
                      final factor = sig.scrollDelta.dy > 0 ? 0.88 : 1.13;
                      setState(() {
                        _zoom = (_zoom * factor).clamp(1.0, 8.0);
                      });
                    }
                  },
                  child: MouseRegion(
                    cursor: _hoveredTarget != null
                        ? SystemMouseCursors.click
                        : (_isGlobeMode
                            ? SystemMouseCursors.grab
                            : SystemMouseCursors.basic),
                    onHover: (ev) => _updateHover(ev.localPosition, size),
                    onExit: (_) => setState(() {
                      _hoveredTarget = null;
                      _hoverCursorPos = null;
                      _hoverGeoCoords = null;
                      _hoveredKnowledge = null;
                      if (_pinnedKnowledge?.topic != 'paran') {
                        _highlightedParan = null;
                      }
                      _highlightedZenithPlanet = null;
                    }),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) {
                        final hit = _hitTestAt(
                          details.localPosition,
                          size,
                          curves: curves,
                          cities: cities,
                          parans: parans,
                        );
                        if (hit != null) {
                          if (_autoSpin) _setAutoSpin(false);
                          _pinHitTarget(hit);
                        } else {
                          setState(() {
                            _pinnedKnowledge = null;
                            _highlightedParan = null;
                          });
                        }
                      },
                      onScaleStart: (details) {
                        if (!_isGlobeMode) return;
                        if (_autoSpin) _setAutoSpin(false);
                        _inertiaController.stop();
                        _flyController.stop();
                        _scaleStartZoom = _zoom;
                        _lastFocalPoint = details.localFocalPoint;
                      },
                      onScaleUpdate: (details) {
                        if (!_isGlobeMode) return;
                        final delta = _lastFocalPoint == null
                            ? Offset.zero
                            : details.localFocalPoint - _lastFocalPoint!;
                        _lastFocalPoint = details.localFocalPoint;
                        final deg = _pixelsToGlobeDeg(delta, size);

                        setState(() {
                          _centerLonDeg = _wrapLonDeg(_centerLonDeg + deg.dLon);
                          _centerLatDeg =
                              (_centerLatDeg + deg.dLat).clamp(-88.5, 88.5);
                          if ((details.scale - 1.0).abs() > 0.01) {
                            _zoom =
                                (_scaleStartZoom * details.scale).clamp(1.0, 8.0);
                          }
                        });
                      },
                      onScaleEnd: (details) {
                        if (!_isGlobeMode) return;
                        _lastFocalPoint = null;
                        final vel = details.velocity.pixelsPerSecond;
                        if (vel.dx.abs() > 45 || vel.dy.abs() > 45) {
                          final deg = _pixelsToGlobeDeg(vel, size);
                          _velLonDegPerSec = deg.dLon;
                          _velLatDegPerSec = deg.dLat;
                          _inertiaController.forward(from: 0.0);
                        }
                      },
                      child: CustomPaint(
                        painter: _isGlobeMode
                            ? AcgGlobePainter(
                                curves: curves,
                                cities: cities,
                                parans: parans,
                                centerLonDeg: _centerLonDeg,
                                centerLatDeg: _centerLatDeg,
                                zoom: _zoom,
                                planetFilter: _selectedPlanetFilter,
                                angleFilter: _selectedAngleFilter,
                                selectedCity: _selectedCity,
                                birthLat: _birthLat,
                                birthLon: _birthLon,
                                hoveredPlanet: hoveredPlanet,
                                hoveredAngle: hoveredAngle,
                                highlightedParan: _highlightedParan,
                                highlightedZenithPlanet:
                                    _highlightedZenithPlanet,
                                themeToken: AcgGlobePainter.currentThemeToken(),
                              )
                            : AcgWorldMapPainter(
                                curves: curves,
                                cities: cities,
                                parans: parans,
                                planetFilter: _selectedPlanetFilter,
                                angleFilter: _selectedAngleFilter,
                                selectedCity: _selectedCity,
                                birthLat: _birthLat,
                                birthLon: _birthLon,
                                hoveredPlanet: hoveredPlanet,
                                hoveredAngle: hoveredAngle,
                                highlightedParan: _highlightedParan,
                                highlightedZenithPlanet:
                                    _highlightedZenithPlanet,
                                themeToken: AcgGlobePainter.currentThemeToken(),
                              ),
                      ),
                    ),
                  ),
                ),
              ),

              // Coordinates telemetry chip (top-left)
              Positioned(
                top: 10,
                left: 10,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppTheme.surface.withValues(alpha: 0.84),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Text(
                      _hoverGeoCoords != null
                          ? '${AcgKnowledge.formatLat(_hoverGeoCoords!.lat)}  ${AcgKnowledge.formatLon(_hoverGeoCoords!.lon)}'
                          : '${AcgKnowledge.formatLat(_centerLatDeg)}  ${AcgKnowledge.formatLon(_centerLonDeg)} • ${_zoom.toStringAsFixed(1)}×',
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: AppTheme.text,
                      ),
                    ),
                  ),
                ),
              ),

              // Floating Globe Controls (bottom-right)
              if (_isGlobeMode)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: _buildGlobeControls(),
                ),

              // Floating Hover Explainer Tooltip
              if (_hoveredKnowledge != null && _hoverCursorPos != null)
                _buildFloatingHoverTooltip(_hoveredKnowledge!, _hoverCursorPos!, size),

              // Pinned Inspector Card (bottom-left)
              if (_pinnedKnowledge != null)
                Positioned(
                  left: 12,
                  bottom: 12,
                  width: math.min(340.0, size.width - 24),
                  child: _buildPinnedInspectorCard(_pinnedKnowledge!),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGlobeControls() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ctrlButton(
            icon: PIcons.add,
            tooltip: l10nOf(context).toolAcgZoomInOrMouseWheelPinch,
            onTap: () => setState(() => _zoom = (_zoom * 1.25).clamp(1.0, 8.0)),
          ),
          _ctrlButton(
            icon: PIcons.remove,
            tooltip: l10nOf(context).toolAcgZoomOut,
            onTap: () => setState(() => _zoom = (_zoom * 0.8).clamp(1.0, 8.0)),
          ),
          if (_birthLat != null && _birthLon != null)
            _ctrlButton(
              icon: PIcons.my_location,
              tooltip: l10nOf(context).toolAcgCenterGlobeOnBirthLocation,
              onTap: () => _flyTo(_birthLon!, _birthLat!, targetZoom: 1.5),
            ),
          _ctrlButton(
            icon: _autoSpin ? PIcons.pause_circle_outline : PIcons.rotate_right,
            tooltip: _autoSpin ? l10nOf(context).toolAcgPauseAutoSpin : l10nOf(context).toolAcgAutoSpinEarthGlobe,
            active: _autoSpin,
            onTap: () => _setAutoSpin(!_autoSpin),
          ),
        ],
      ),
    );
  }

  Widget _ctrlButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            icon,
            size: 18,
            color: active ? AppTheme.secondary : AppTheme.text,
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingHoverTooltip(
      AcgKnowledgeEntry entry, Offset cursor, Size canvasSize) {
    final tipW = math.min(295.0, canvasSize.width - 16);
    const tipH = 148.0;
    double left = cursor.dx + 16;
    if (left + tipW > canvasSize.width - 8) {
      left = cursor.dx - tipW - 14;
    }
    left = left.clamp(8.0, math.max(8.0, canvasSize.width - tipW - 8));

    double top = cursor.dy - 14;
    if (top + tipH > canvasSize.height - 8) {
      top = cursor.dy - tipH - 12;
    }
    top = top.clamp(8.0, math.max(8.0, canvasSize.height - tipH - 8));

    return Positioned(
      left: left,
      top: top,
      width: tipW,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: entry.accentColor.withValues(alpha: 0.75)),
            boxShadow: const [
              BoxShadow(
                color: Color(0xAA000000),
                blurRadius: 14,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: entry.accentColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'AstroSymbols',
                        fontWeight: FontWeight.w700,
                        color: entry.accentColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                entry.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                entry.astrology,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  color: AppTheme.textMuted,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: entry.accentColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        entry.kbSlug,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontFamily: 'monospace',
                          color: entry.accentColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10nOf(context).toolAcgClickToPin,
                    style: TextStyle(fontSize: 9.5, color: AppTheme.secondary),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinnedInspectorCard(AcgKnowledgeEntry entry) {
    return Material(
      color: AppTheme.surface.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: entry.accentColor.withValues(alpha: 0.65)),
          boxShadow: const [
            BoxShadow(color: Color(0x99000000), blurRadius: 16),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontFamily: 'AstroSymbols',
                      fontWeight: FontWeight.w700,
                      color: entry.accentColor,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => setState(() {
                    _pinnedKnowledge = null;
                    _highlightedParan = null;
                  }),
                  child: Icon(PIcons.close,
                      size: 16, color: AppTheme.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              entry.subtitle,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.text),
            ),
            const SizedBox(height: 6),
            Text(
              entry.astronomy,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 11, color: AppTheme.textMuted, height: 1.3),
            ),
            const SizedBox(height: 4),
            Text(
              entry.astrology,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 11.5, color: AppTheme.text, height: 1.35),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (entry.lat != null && entry.lon != null && _isGlobeMode)
                  ActionChip(
                    visualDensity: AppDensity.compact,
                    avatar: Icon(PIcons.flight_takeoff,
                        size: 13, color: AppTheme.secondary),
                    label: Text(l10nOf(context).toolAcgCenterGlobe,
                        style: TextStyle(fontSize: 10.5)),
                    onPressed: () =>
                        _flyTo(entry.lon!, entry.lat!, targetZoom: 2.0),
                  ),
                ActionChip(
                  visualDensity: AppDensity.compact,
                  avatar: Icon(PIcons.menu_book_rounded,
                      size: 13, color: entry.accentColor),
                  label: Text(
                    entry.kbSlug,
                    style: const TextStyle(fontSize: 10.5),
                  ),
                  onPressed: () => _showKbArticleDialog(entry),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExplorerPanel(
    List<Map<String, dynamic>> filteredCities,
    List<Map<String, dynamic>> filteredParans,
    List<Map<String, dynamic>> curves,
  ) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: TextField(
              style: const TextStyle(fontSize: 12.5),
              decoration: InputDecoration(
                isDense: true,
                hintText: l10nOf(context).toolAcgFilterCitiesLinesOrLatitudeBands,
                hintStyle:
                    TextStyle(fontSize: 12, color: AppTheme.textMuted),
                prefixIcon: const Icon(PIcons.search, size: 17),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                filled: true,
                fillColor: AppTheme.surfaceHighlight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: AppTheme.border),
                ),
              ),
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
            ),
          ),
          TabBar(
            labelColor: AppTheme.secondary,
            unselectedLabelColor: AppTheme.textMuted,
            indicatorColor: AppTheme.secondary,
            labelStyle:
                const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
            tabs: [
              Tab(text: l10nOf(context).toolAcgCitiesTab(filteredCities.length)),
              Tab(text: l10nOf(context).toolAcgParansTab(filteredParans.length)),
              Tab(text: l10nOf(context).toolAcgLinesTab(curves.length)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildCitiesTab(filteredCities),
                _buildParansTab(filteredParans),
                _buildLinesTab(curves),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCitiesTab(List<Map<String, dynamic>> cities) {
    if (cities.isEmpty) {
      return Center(
        child: Text(
          l10nOf(context).toolAcgNoCityMarkersWithinOrbFilter,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
        ),
      );
    }
    return ListView.builder(
      itemCount: cities.length,
      itemBuilder: (context, idx) {
        final c = cities[idx];
        final planet = c['planet']?.toString() ?? '';
        final angle = c['angle']?.toString() ?? '';
        final color = acgColorForPlanet(planet);
        final lat = (c['lat'] as num?)?.toDouble();
        final lon = (c['lon'] as num?)?.toDouble();
        final orb = (c['orbDeg'] as num?)?.toDouble() ?? 0.0;
        final distKm = (c['distanceKm'] as num?)?.toDouble() ?? 0.0;
        final isSel = identical(c, _selectedCity);

        return ListTile(
          dense: true,
          selected: isSel,
          selectedTileColor: color.withValues(alpha: 0.12),
          leading: CircleAvatar(
            radius: 13,
            backgroundColor: color.withValues(alpha: 0.22),
            child: Text(
              acgSymbolForPlanet(planet),
              style: TextStyle(
                color: color,
                fontFamily: 'AstroSymbols',
                fontSize: 13,
              ),
            ),
          ),
          title: Text(
            '${c['city']}, ${c['country']}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '$planet $angle • Orb ${orb.toStringAsFixed(2)}° (${distKm.toStringAsFixed(0)} km)',
            style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
          ),
          onTap: () {
            if (lat != null && lon != null) {
              if (_isGlobeMode) _flyTo(lon, lat, targetZoom: 2.0);
              _pinHitTarget(AcgHitCity(c, Offset.zero));
            }
          },
        );
      },
    );
  }

  Widget _buildParansTab(List<Map<String, dynamic>> parans) {
    if (parans.isEmpty) {
      return Center(
        child: Text(
          l10nOf(context).toolAcgNoSphericalParansMatchFilter,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
        ),
      );
    }
    return ListView.builder(
      itemCount: parans.length,
      itemBuilder: (context, idx) {
        final p = parans[idx];
        final pa = p['planetA']?.toString() ?? '';
        final aa = p['angleA']?.toString() ?? '';
        final pb = p['planetB']?.toString() ?? '';
        final ab = p['angleB']?.toString() ?? '';
        final lat = (p['lat'] as num?)?.toDouble() ?? 0.0;
        final lon = (p['lon'] as num?)?.toDouble() ?? 0.0;
        final city = p['nearestCity']?.toString() ?? '';
        final cc = p['nearestCountry']?.toString() ?? '';
        final distKm = (p['distanceKm'] as num?)?.toDouble() ?? 0.0;
        final band = (p['majorCities'] as List?)?.join(', ') ?? '';
        final col = acgColorForPlanet(pa);

        return MouseRegion(
          onEnter: (_) => setState(() => _highlightedParan = p),
          onExit: (_) {
            if (_pinnedKnowledge?.topic != 'paran') {
              setState(() => _highlightedParan = null);
            }
          },
          child: ListTile(
            dense: true,
            leading: Icon(PIcons.diamond_outlined, color: col, size: 17),
            title: Text(
              '${acgSymbolForPlanet(pa)} $pa $aa × ${acgSymbolForPlanet(pb)} $pb $ab',
              style: const TextStyle(
                fontSize: 12.2,
                fontFamily: 'AstroSymbols',
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              '${AcgKnowledge.formatLat(lat)} (${l10nOf(context).toolAcgNear('$city, $cc')} • ${distKm.toStringAsFixed(0)} km)'
              '${band.isNotEmpty ? "\n${l10nOf(context).toolAcgBand(band)}" : ""}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
            ),
            onTap: () {
              if (_isGlobeMode) _flyTo(lon, lat, targetZoom: 1.8);
              _pinHitTarget(AcgHitParan(p, idx, Offset.zero));
            },
          ),
        );
      },
    );
  }

  Widget _buildLinesTab(List<Map<String, dynamic>> curves) {
    return ListView.builder(
      itemCount: curves.length,
      itemBuilder: (context, idx) {
        final b = curves[idx];
        final planet = b['planet']?.toString() ?? '';
        final col = acgColorForPlanet(planet);
        final zLat = (b['zenithLat'] as num?)?.toDouble() ?? 0.0;
        final zLon = (b['zenithLon'] as num?)?.toDouble() ?? 0.0;

        return ExpansionTile(
          dense: true,
          leading: Text(
            acgSymbolForPlanet(planet),
            style: TextStyle(
                color: col, fontSize: 17, fontFamily: 'AstroSymbols'),
          ),
          title: Text(
            planet,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: col),
          ),
          subtitle: Text(
            '${l10nOf(context).toolAcgZenith}: ${AcgKnowledge.formatLat(zLat)}, ${AcgKnowledge.formatLon(zLon)}',
            style: TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    visualDensity: AppDensity.compact,
                    label: Text('★ ${l10nOf(context).toolAcgZenith}',
                        style: TextStyle(fontSize: 11)),
                    onPressed: () {
                      if (_isGlobeMode) _flyTo(zLon, zLat, targetZoom: 1.7);
                      _pinHitTarget(
                          AcgHitZenith(planet, false, zLat, zLon, Offset.zero));
                    },
                  ),
                  for (final angle in const ['MC', 'IC', 'ASC', 'DSC'])
                    ActionChip(
                      visualDensity: AppDensity.compact,
                      label: Text(l10nOf(context).toolAcgAngleExplainer(angle),
                          style: const TextStyle(fontSize: 11)),
                      onPressed: () {
                        final targetLon = angle == 'IC'
                            ? _wrapLonDeg(zLon + 180.0)
                            : (angle == 'ASC'
                                ? _wrapLonDeg(zLon - 90.0)
                                : (angle == 'DSC'
                                    ? _wrapLonDeg(zLon + 90.0)
                                    : zLon));
                        if (_isGlobeMode) {
                          _flyTo(targetLon, angle == 'IC' ? -zLat : zLat * 0.5,
                              targetZoom: 1.35);
                        }
                        _pinHitTarget(AcgHitLine(
                            planet, angle, zLat, targetLon, Offset.zero));
                      },
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 2D Equirectangular vector world map painter using Natural Earth 110m rings.
/// Constructor parameters remain backward-compatible with earlier callers/tests.
class AcgWorldMapPainter extends CustomPainter {
  final List<Map<String, dynamic>> curves;
  final List<Map<String, dynamic>> cities;
  final String? planetFilter;
  final String? angleFilter;
  final Map<String, dynamic>? selectedCity;
  final double? birthLat;
  final double? birthLon;
  final List<Map<String, dynamic>> parans;
  final String? hoveredPlanet;
  final String? hoveredAngle;
  final Map<String, dynamic>? highlightedParan;
  final String? highlightedZenithPlanet;
  final int? themeToken;

  /// White seas, dark lines, a label on every line and dashes for IC and
  /// Descendant, so a printed map reads without hovering or colour.
  final bool forPaper;

  const AcgWorldMapPainter({
    required this.curves,
    required this.cities,
    this.planetFilter,
    this.angleFilter,
    this.selectedCity,
    this.birthLat,
    this.birthLon,
    this.parans = const [],
    this.hoveredPlanet,
    this.hoveredAngle,
    this.highlightedParan,
    this.highlightedZenithPlanet,
    this.themeToken,
    this.forPaper = false,
  });

  Color _planetColor(String planet) {
    final c = acgColorForPlanet(planet);
    if (!forPaper) return c;
    final hsl = HSLColor.fromColor(c);
    return hsl.withLightness(math.min(hsl.lightness, 0.36)).toColor();
  }

  static Offset project(double lonDeg, double latDeg, Size size) {
    final x = ((lonDeg + 180.0) / 360.0) * size.width;
    final y = ((90.0 - latDeg) / 180.0) * size.height;
    return Offset(x, y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Ocean gradient background
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: forPaper
              ? const [Colors.white, Colors.white]
              : const [Color(0xFF0A1022), Color(0xFF0E1730), Color(0xFF090E1E)],
        ).createShader(Offset.zero & size),
    );

    // 2. Graticule & Tropics
    final gridPaint = Paint()
      ..color = forPaper
          ? const Color(0xFFD9DCE3)
          : Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 0.65;
    for (int lon = -150; lon <= 150; lon += 30) {
      final p0 = project(lon.toDouble(), 90.0, size);
      final p1 = project(lon.toDouble(), -90.0, size);
      canvas.drawLine(p0, p1, gridPaint);
    }
    for (int lat = -60; lat <= 60; lat += 30) {
      final p0 = project(-180.0, lat.toDouble(), size);
      final p1 = project(180.0, lat.toDouble(), size);
      canvas.drawLine(
        p0,
        p1,
        lat == 0
            ? (Paint()
              ..color = AppTheme.secondary.withValues(alpha: 0.22)
              ..strokeWidth = 0.9)
            : gridPaint,
      );
    }

    // 3. Natural Earth 110m coastlines + Caspian Sea
    final mesh = WorldVectorMesh.instance;
    final landFill = Paint()
      ..color = forPaper ? const Color(0xFFECEDF0) : const Color(0xFF1D2745)
      ..style = PaintingStyle.fill;
    final landStroke = Paint()
      ..color = forPaper ? const Color(0xFF9A9FAB) : const Color(0xFF4C5E91)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    for (final ring in mesh.flatLandNorm) {
      if (ring.length < 3) continue;
      final path = Path()
        ..moveTo(ring[0].dx * size.width, ring[0].dy * size.height);
      for (int i = 1; i < ring.length; i++) {
        path.lineTo(ring[i].dx * size.width, ring[i].dy * size.height);
      }
      path.close();
      canvas.drawPath(path, landFill);
      canvas.drawPath(path, landStroke);
    }

    final lakeFill = Paint()
      ..color = forPaper ? Colors.white : const Color(0xFF0B1226)
      ..style = PaintingStyle.fill;
    for (final lake in mesh.flatLakeNorm) {
      if (lake.length < 3) continue;
      final path = Path()
        ..moveTo(lake[0].dx * size.width, lake[0].dy * size.height);
      for (int i = 1; i < lake.length; i++) {
        path.lineTo(lake[i].dx * size.width, lake[i].dy * size.height);
      }
      path.close();
      canvas.drawPath(path, lakeFill);
      canvas.drawPath(path, landStroke);
    }

    // 4. Highlighted Paran latitude belt line
    if (highlightedParan != null) {
      final pLat = (highlightedParan!['lat'] as num?)?.toDouble();
      if (pLat != null) {
        final col = _planetColor(
            highlightedParan!['planetA']?.toString() ?? 'Sun');
        final y = project(0, pLat, size).dy;
        final beltPaint = Paint()
          ..color = col.withValues(alpha: 0.75)
          ..strokeWidth = 1.5;
        for (double x = 0; x < size.width; x += 12) {
          canvas.drawLine(
              Offset(x, y), Offset(math.min(size.width, x + 7), y), beltPaint);
        }
      }
    }

    // 5. Planetary curves
    final hasFocus = hoveredPlanet != null;
    final labels = <(String, Color, List<Offset>)>[];
    for (final body in curves) {
      final planet = body['planet']?.toString() ?? '';
      if (planetFilter != null && planet != planetFilter) continue;
      final baseColor = _planetColor(planet);

      for (final angle in const ['MC', 'IC', 'ASC', 'DSC']) {
        if (angleFilter != null && angleFilter != angle) continue;
        final isFocus = hoveredPlanet == planet &&
            (hoveredAngle == null || hoveredAngle == angle);
        final segs = body[angle.toLowerCase()];
        if (segs is! List) continue;
        final paint = Paint()
          ..color = baseColor.withOpacity(isFocus ? 1.0 : (hasFocus ? 0.28 : 0.88))
          ..style = PaintingStyle.stroke
          ..strokeWidth = isFocus ? 2.8 : 1.35;

        var longest = const <Offset>[];
        for (final seg in segs) {
          if (seg is! List || seg.length < 2) continue;
          final path = Path();
          final along = <Offset>[];
          for (int i = 0; i < seg.length; i++) {
            final pt = seg[i];
            if (pt is! Map) continue;
            final lat = (pt['lat'] as num?)?.toDouble();
            final lon = (pt['lon'] as num?)?.toDouble();
            if (lat == null || lon == null) continue;
            final o = project(lon, lat, size);
            along.add(o);
            if (i == 0) {
              path.moveTo(o.dx, o.dy);
            } else {
              path.lineTo(o.dx, o.dy);
            }
          }
          canvas.drawPath(
            forPaper && (angle == 'IC' || angle == 'DSC')
                ? dashPath(path, 6, 3.5)
                : path,
            paint,
          );
          longest = along.length > longest.length ? along : longest;
        }
        if (forPaper && longest.length > 1) {
          labels.add((
            '${acgSymbolForPlanet(planet)} $angle',
            baseColor,
            longest,
          ));
        }
      }

      // Zenith markers
      final zLat = (body['zenithLat'] as num?)?.toDouble();
      final zLon = (body['zenithLon'] as num?)?.toDouble();
      if (zLat != null &&
          zLon != null &&
          (angleFilter == null || angleFilter == 'MC')) {
        final o = project(zLon, zLat, size);
        final zFocus = highlightedZenithPlanet == planet;
        canvas.drawCircle(
          o,
          zFocus ? 5.5 : 3.8,
          Paint()
            ..color = baseColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
        canvas.drawCircle(o, 1.8, Paint()..color = forPaper ? baseColor : Colors.white);
      }
    }

    // 6. Paran crossing diamonds
    for (final p in filterVisibleParans(
      parans,
      planetFilter: planetFilter,
      angleFilter: angleFilter,
      zoom: 2.0,
    )) {
      final lat = (p['lat'] as num?)?.toDouble();
      final lon = (p['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final o = project(lon, lat, size);
      final col = _planetColor(p['planetA']?.toString() ?? 'Sun');
      final r = identical(p, highlightedParan) ? 5.2 : 3.2;
      final d = Path()
        ..moveTo(o.dx, o.dy - r)
        ..lineTo(o.dx + r, o.dy)
        ..lineTo(o.dx, o.dy + r)
        ..lineTo(o.dx - r, o.dy)
        ..close();
      canvas.drawPath(d, Paint()..color = col);
    }

    // 7. Cities
    for (final c in cities) {
      final lat = (c['lat'] as num?)?.toDouble();
      final lon = (c['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final planet = c['planet']?.toString() ?? '';
      final angle = c['angle']?.toString() ?? '';
      if (planetFilter != null && planet != planetFilter) continue;
      if (angleFilter != null && angle != angleFilter) continue;
      final o = project(lon, lat, size);
      final color = _planetColor(planet);
      final isSel = selectedCity != null &&
          selectedCity!['city'] == c['city'] &&
          selectedCity!['planet'] == planet &&
          selectedCity!['angle'] == angle;
      canvas.drawCircle(
        o,
        isSel ? 5.0 : 3.4,
        Paint()..color = isSel ? Colors.white : color,
      );
      if (isSel) {
        _paintLabel(canvas, c['city']?.toString() ?? '', o + const Offset(5, -6),
            Colors.white, size);
      }
    }

    // 8. Natal birth pin
    if (birthLat != null && birthLon != null) {
      final b = project(birthLon!, birthLat!, size);
      final paint = Paint()
        ..color = AppTheme.secondary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawCircle(b, 6.5, paint);
      canvas.drawCircle(b, 2.3, Paint()..color = forPaper ? Colors.black : Colors.white);
    }
    _paintLineLabels(canvas, labels, size);
  }

  /// Puts each line's name on the line, at the first spot clear of the others.
  void _paintLineLabels(
      Canvas canvas, List<(String, Color, List<Offset>)> labels, Size size) {
    final taken = <Rect>[];
    for (final (i, (text, color, pts)) in labels.indexed) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontFamily: 'Inter',
            fontFamilyFallback: const ['AstroSymbols'],
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      Rect at(double f) {
        // Points are unevenly spaced on straight meridians, so walk between them.
        final x = f * (pts.length - 1), k = math.min(x.floor(), pts.length - 2);
        final o = Offset.lerp(pts[k], pts[k + 1], x - k)!;
        final r = Rect.fromCenter(center: o, width: tp.width + 5, height: tp.height + 1);
        return r.shift(Offset(
          r.left < 2 ? 2 - r.left : (r.right > size.width - 2 ? size.width - 2 - r.right : 0),
          r.top < 2 ? 2 - r.top : (r.bottom > size.height - 2 ? size.height - 2 - r.bottom : 0),
        ));
      }

      // Try 40 places along the line, starting somewhere different for each.
      var box = at(0.5);
      for (var t = 0; t < 40; t++) {
        final r = at(0.04 + 0.92 * (((i * 7 + t * 3) % 40) / 39));
        if (!taken.any(r.overlaps)) {
          box = r;
          break;
        }
      }
      taken.add(box);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(3)),
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
      tp.paint(canvas, box.topLeft + const Offset(2.5, 0.5));
    }
  }

  void _paintLabel(
      Canvas canvas, String text, Offset pos, Color color, Size size) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color.withValues(alpha: 0.95),
          fontSize: 9.0,
          fontFamily: 'AstroSymbols',
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final maxX = math.max(2.0, size.width - tp.width - 2.0);
    final maxY = math.max(2.0, size.height - tp.height - 2.0);
    tp.paint(canvas, Offset(pos.dx.clamp(2.0, maxX), pos.dy.clamp(2.0, maxY)));
  }

  @override
  bool shouldRepaint(covariant AcgWorldMapPainter old) =>
      old.themeToken != themeToken ||
      old.forPaper != forPaper ||
      old.curves != curves ||
      old.cities != cities ||
      old.parans != parans ||
      old.planetFilter != planetFilter ||
      old.angleFilter != angleFilter ||
      old.selectedCity != selectedCity ||
      old.birthLat != birthLat ||
      old.birthLon != birthLon ||
      old.hoveredPlanet != hoveredPlanet ||
      old.hoveredAngle != hoveredAngle ||
      old.highlightedParan != highlightedParan ||
      old.highlightedZenithPlanet != highlightedZenithPlanet;
}
