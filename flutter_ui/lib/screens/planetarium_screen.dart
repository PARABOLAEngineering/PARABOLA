import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../accessibility/astro_semantics.dart';
import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../planetarium/ar/ar_sky_view.dart';
import '../planetarium/planetarium_renderer.dart';
import '../planetarium/planetarium_scene.dart';
import '../services/cast_session_service.dart';
import '../theme.dart';
import '../widgets/cast_remote_sheet.dart';

class PlanetariumScreen extends StatefulWidget {
  final PlanetariumScene? initialScene;

  const PlanetariumScreen({Key? key, this.initialScene}) : super(key: key);

  @override
  State<PlanetariumScreen> createState() => _PlanetariumScreenState();
}

class _PlanetariumScreenState extends State<PlanetariumScreen> {
  double _natalJd = 2451545.0;
  double _jdUt = 2451545.0;
  double? _lat;
  double? _lon;
  String? _locationName;
  String _chartLabel = 'PARABOLA SKY';

  PlanetariumMode _mode = PlanetariumMode.nightSky;
  String _rendererId = 'vector_canvas';
  PlanetariumCameraState _camera = const PlanetariumCameraState();
  PlanetariumDisplayOptions _options = const PlanetariumDisplayOptions();

  PlanetariumScene? _scene;
  bool _loading = false;
  bool _playing = false;
  Timer? _playTimer;
  bool _initializedArgs = false;

  // Pointer & selection state
  Size _viewportSize = Size.zero;
  double _gestureStartScale = 1.0;
  Offset? _lastFocalPoint;
  PlanetariumHit? _hoveredHit;
  Offset? _hoverPos;
  PlanetariumHit? _selectedHit;

  @override
  void dispose() {
    _playTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initializedArgs) return;
    _initializedArgs = true;

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic>) {
      final jd = (args['jdUt'] ?? args['jd']) as num?;
      _natalJd = jd?.toDouble() ?? nowUtcJd();
      _jdUt = _natalJd;
      _lat = (args['lat'] as num?)?.toDouble();
      _lon = (args['lon'] as num?)?.toDouble();
      _locationName = args['locationName'] as String?;
      _chartLabel = (args['label'] as String?) ?? _chartLabel;
      if (args['initialMode'] == 'solarSystem') {
        _mode = PlanetariumMode.solarSystem;
      }
    } else {
      _natalJd = nowUtcJd();
      _jdUt = _natalJd;
    }

    if (widget.initialScene != null) {
      _scene = widget.initialScene;
      _jdUt = _scene!.jdUt;
      _natalJd = _scene!.jdUt;
    } else {
      _loadFrame();
    }
  }

  Future<void> _loadFrame() async {
    if (widget.initialScene != null) {
      return;
    }
    if (!ParabolaBridge.isAvailable) {
      setState(() {
        _scene = PlanetariumScene.demoFallback(
          jdUt: _jdUt,
          hasObserver: _lat != null && _lon != null,
          lat: _lat ?? 0.0,
          lon: _lon ?? 0.0,
        );
        _loading = false;
      });
      return;
    }

    setState(() => _loading = true);
    final raw = ParabolaBridge().getPlanetariumFrame(
      jdUt: _jdUt,
      lat: _lat,
      lon: _lon,
    );
    if (!mounted) return;
    if (raw != null) {
      setState(() {
        _scene = PlanetariumScene.fromJson(raw);
        _loading = false;
      });
    } else {
      setState(() {
        _scene ??= PlanetariumScene.demoFallback(
          jdUt: _jdUt,
          hasObserver: _lat != null && _lon != null,
          lat: _lat ?? 0.0,
          lon: _lon ?? 0.0,
        );
        _loading = false;
      });
    }
  }

  void _stepTime(double deltaDays) {
    setState(() {
      _jdUt += deltaDays;
      if (widget.initialScene != null) {
        _scene = PlanetariumScene.demoFallback(
          jdUt: _jdUt,
          hasObserver: _scene!.hasObserver,
          lat: _scene!.lat,
          lon: _scene!.lon,
        );
      }
    });
    _loadFrame();
  }

  void _togglePlayback() {
    setState(() => _playing = !_playing);
    _playTimer?.cancel();
    if (_playing) {
      _playTimer = Timer.periodic(const Duration(milliseconds: 140), (_) {
        if (!mounted || !_playing) return;
        final step = _mode == PlanetariumMode.nightSky
            ? (15.0 / 1440.0) // +15 min per tick in sky dome
            : 1.0; // +1 day per tick in 3D orrery
        _stepTime(step);
      });
    }
  }

  PlanetariumRenderStrategy get _activeStrategy =>
      PlanetariumRendererRegistry.instance.getById(_rendererId);

  void _handleHover(Offset localPos) {
    final scene = _scene;
    if (scene == null || _viewportSize.isEmpty) return;
    final hit = _activeStrategy.hitTest(
      size: _viewportSize,
      localPosition: localPos,
      scene: scene,
      mode: _mode,
      camera: _camera,
      options: _options,
    );
    setState(() {
      _hoveredHit = hit;
      _hoverPos = localPos;
    });
  }

  void _handleTap(Offset localPos) {
    final scene = _scene;
    if (scene == null || _viewportSize.isEmpty) return;
    final hit = _activeStrategy.hitTest(
      size: _viewportSize,
      localPosition: localPos,
      scene: scene,
      mode: _mode,
      camera: _camera,
      options: _options,
    );
    setState(() {
      _selectedHit = hit;
    });
    if (hit != null) {
      announceForAccessibility(
        context,
        'Selected ${hit.name}. ${hit.subtitle}. ${hit.detailLines.join(". ")}',
      );
    }
  }

  Future<void> _pickObserverCity() async {
    final ctrl = TextEditingController();
    List<Map<String, dynamic>> results = ParabolaBridge.isAvailable
        ? ParabolaBridge().searchCities('New York', limit: 8)
        : const [];
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Observer Horizon Location'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                    labelText: 'Search city (changes elevation & skyline)',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (q) {
                    if (ParabolaBridge.isAvailable && q.trim().isNotEmpty) {
                      setDialogState(() {
                        results = ParabolaBridge().searchCities(q, limit: 8);
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 220,
                  child: results.isEmpty
                      ? Center(
                          child: Text(
                            'Type a city name (e.g. Denver, Tokyo, Zermatt)',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.builder(
                          itemCount: results.length,
                          itemBuilder: (_, i) {
                            final c = results[i];
                            final name =
                                '${c['name']}, ${c['admin1'] ?? ''} ${c['country'] ?? ''}'
                                    .trim();
                            return ListTile(
                              dense: true,
                              title: Text(name,
                                  style: TextStyle(
                                      color: AppTheme.text, fontSize: 13)),
                              subtitle: Text(
                                '${(c['lat'] as num).toStringAsFixed(2)}°, ${(c['lon'] as num).toStringAsFixed(2)}° • Pop ${c['population']}',
                                style: TextStyle(
                                    color: AppTheme.textMuted, fontSize: 11),
                              ),
                              onTap: () => Navigator.pop(ctx, c),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (picked != null && mounted) {
      setState(() {
        _lat = (picked['lat'] as num).toDouble();
        _lon = (picked['lon'] as num).toDouble();
        _locationName =
            '${picked['name']}, ${picked['country'] ?? ''}'.trim();
      });
      await _loadFrame();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strategies = PlanetariumRendererRegistry.instance.available;
    final currentStrategy = _activeStrategy;
    if (!strategies.any((s) => s.id == _rendererId)) {
      _rendererId = currentStrategy.id;
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PLANETARIUM • $_chartLabel',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            InkWell(
              key: const Key('planetarium_location_btn'),
              onTap: _pickObserverCity,
              child: Text(
                _locationName != null
                    ? '$_locationName${_scene != null ? ' • ${_scene!.horizonScenery.archetypeLabel}' : ''}'
                    : (_lat != null && _lon != null
                        ? '${_scene?.horizonScenery.nearestCityName ?? 'Observer'} (${_lat!.toStringAsFixed(2)}°, ${_lon!.toStringAsFixed(2)}°)'
                        : 'Tap to set Observer Horizon Location'),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
            ),
          ],
        ),
        actions: [
          const LanguageQuickToggleButton(),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: currentStrategy.id,
                isExpanded: true,
                dropdownColor: AppTheme.surfaceHighlight,
                iconEnabledColor: AppTheme.secondary,
                style: TextStyle(color: AppTheme.text, fontSize: 12),
                items: strategies
                    .map(
                      (s) => DropdownMenuItem<String>(
                        value: s.id,
                        child: Text(
                          s.displayName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _rendererId = v);
                },
              ),
            ),
          ),
          if (ParabolaFeatureGates.castingEnabled)
            IconButton(
              tooltip: 'Cast Planetarium to Wide Display',
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: Size.square(40),
                padding: EdgeInsets.zero,
              ),
              icon: Icon(Icons.cast_rounded,
                  color: AppTheme.secondary, size: 19),
              onPressed: () {
                CastSessionService.instance.syncContext(
                  viewMode: _mode == PlanetariumMode.solarSystem
                      ? 'planetarium_solar'
                      : 'planetarium_sky',
                  title: 'PLANETARIUM • $_chartLabel',
                  subtitle: _locationName ?? 'Geocentric Ephemeris',
                  jdUt: _jdUt,
                  natalJdUt: _natalJd,
                  lat: _lat,
                  lon: _lon,
                  hasLocation: _lat != null && _lon != null,
                  skyAzimuthDeg: _camera.azimuthDeg,
                  skyAltitudeDeg: _camera.altitudeDeg,
                  skyFovScale: _camera.fovScale,
                  planetariumScene: _scene,
                );
                showCastConnectSheet(context);
              },
            ),
          IconButton(
            tooltip: 'Reset Camera View',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.center_focus_strong_rounded,
                color: AppTheme.text),
            onPressed: () {
              setState(() {
                _camera = const PlanetariumCameraState();
              });
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          _buildModeBar(),
          Expanded(
            child: _scene == null
                ? Center(
                    child: CircularProgressIndicator(color: AppTheme.primary),
                  )
                : _buildViewportStack(currentStrategy, _scene!),
          ),
          _buildControlDock(),
        ],
      ),
    );
  }

  Widget _buildModeBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          _modeChip(
            label: 'NIGHT SKY',
            icon: Icons.nights_stay_rounded,
            selected: _mode == PlanetariumMode.nightSky,
            onTap: () => setState(() => _mode = PlanetariumMode.nightSky),
          ),
          _modeChip(
            label: 'SOLAR SYSTEM',
            icon: Icons.public_rounded,
            selected: _mode == PlanetariumMode.solarSystem,
            onTap: () => setState(() => _mode = PlanetariumMode.solarSystem),
          ),
          if (ParabolaFeatureGates.arSkyCameraEnabled)
            _modeChip(
              chipKey: const Key('planetarium_ar_mode_btn'),
              label: 'AR CAMERA',
              icon: Icons.view_in_ar_rounded,
              selected: _mode == PlanetariumMode.arSky,
              onTap: () => setState(() => _mode = PlanetariumMode.arSky),
            ),
          Text(
            formatJdUtc(_jdUt),
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 12,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip({
    Key? chipKey,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      key: chipKey,
      color: selected
          ? AppTheme.primary.withValues(alpha: 0.24)
          : AppTheme.surfaceHighlight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected ? AppTheme.primary : AppTheme.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 14,
                  color: selected ? AppTheme.secondary : AppTheme.textMuted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? AppTheme.text : AppTheme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildViewportStack(
      PlanetariumRenderStrategy strategy, PlanetariumScene scene) {
    if (_mode == PlanetariumMode.arSky &&
        ParabolaFeatureGates.arSkyCameraEnabled) {
      return PlanetariumArSkyView(
        scene: scene,
        options: _options,
        initialAzimuthDeg: _camera.azimuthDeg,
        initialAltitudeDeg: _camera.altitudeDeg,
        onExitAr: () => setState(() => _mode = PlanetariumMode.nightSky),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = constraints.biggest;
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: (signal) {
                  if (signal is PointerScrollEvent) {
                    final dy = signal.scrollDelta.dy;
                    setState(() {
                      if (_mode == PlanetariumMode.nightSky) {
                        _camera = _camera.copyWith(
                          fovScale: (_camera.fovScale * (dy < 0 ? 1.12 : 0.89))
                              .clamp(0.45, 4.5),
                        );
                      } else {
                        _camera = _camera.copyWith(
                          orreryZoom:
                              (_camera.orreryZoom * (dy < 0 ? 1.12 : 0.89))
                                  .clamp(0.4, 5.0),
                        );
                      }
                    });
                  }
                },
                child: MouseRegion(
                  onHover: (ev) => _handleHover(ev.localPosition),
                  onExit: (_) => setState(() {
                    _hoveredHit = null;
                    _hoverPos = null;
                  }),
                  child: GestureDetector(
                    onScaleStart: (details) {
                      _lastFocalPoint = details.localFocalPoint;
                      _gestureStartScale = _mode == PlanetariumMode.nightSky
                          ? _camera.fovScale
                          : _camera.orreryZoom;
                    },
                    onScaleUpdate: (details) {
                      final prev = _lastFocalPoint ?? details.localFocalPoint;
                      final delta = details.localFocalPoint - prev;
                      _lastFocalPoint = details.localFocalPoint;

                      setState(() {
                        if (_mode == PlanetariumMode.nightSky) {
                          final nextFov = details.scale != 1.0
                              ? (_gestureStartScale * details.scale)
                                  .clamp(0.45, 4.5)
                              : _camera.fovScale;
                          final sens = 0.24 / nextFov;
                          _camera = _camera.copyWith(
                            azimuthDeg: (_camera.azimuthDeg - delta.dx * sens) %
                                360.0,
                            altitudeDeg: (_camera.altitudeDeg + delta.dy * sens)
                                .clamp(-89.0, 89.0),
                            fovScale: nextFov,
                          );
                        } else {
                          final nextZoom = details.scale != 1.0
                              ? (_gestureStartScale * details.scale)
                                  .clamp(0.4, 5.0)
                              : _camera.orreryZoom;
                          _camera = _camera.copyWith(
                            orreryYawDeg:
                                (_camera.orreryYawDeg + delta.dx * 0.4) % 360.0,
                            orreryPitchDeg:
                                (_camera.orreryPitchDeg + delta.dy * 0.4)
                                    .clamp(-89.0, 89.0),
                            orreryZoom: nextZoom,
                          );
                        }
                      });
                    },
                    onTapUp: (details) => _handleTap(details.localPosition),
                    child: strategy.buildViewport(
                      scene: scene,
                      mode: _mode,
                      camera: _camera,
                      options: _options,
                      selectedTargetId: _selectedHit?.id,
                      hoveredTargetId: _hoveredHit?.id,
                      onHover: (hit, pos) => setState(() {
                        _hoveredHit = hit;
                        _hoverPos = pos;
                      }),
                      onTap: (hit) => setState(() => _selectedHit = hit),
                    ),
                  ),
                ),
              ),
            ),

            // Top-left sky coordinates telemetry
            Positioned(
              top: 10,
              left: 10,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (_viewportSize.width - 20.0).clamp(160.0, 9999.0),
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.surface.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    _mode == PlanetariumMode.nightSky
                        ? (scene.hasObserver
                            ? 'Az ${_camera.azimuthDeg.toStringAsFixed(0)}° • Alt ${_camera.altitudeDeg.toStringAsFixed(0)}° • LST ${scene.lstDeg.toStringAsFixed(1)}° • ${scene.horizonScenery.archetypeLabel}${_options.translucentGround ? ' • Translucent Ground' : ''}'
                            : 'RA/Dec Dome • Equator Horizontal')
                        : 'Orrery Pitch ${_camera.orreryPitchDeg.toStringAsFixed(0)}° • ${_camera.logDistanceScale ? "Log AU" : "Linear AU"}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ),

            if (_loading)
              Positioned(
                top: 10,
                right: 12,
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: AppTheme.secondary),
                ),
              ),

            // Bottom-left quick camera presets
            Positioned(
              bottom: 10,
              left: 10,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: _mode == PlanetariumMode.nightSky
                    ? [
                        _camBtn('N', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 0, altitudeDeg: 18))),
                        _camBtn('E', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 90, altitudeDeg: 18))),
                        _camBtn('S', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 180, altitudeDeg: 18))),
                        _camBtn('W', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 270, altitudeDeg: 18))),
                        _camBtn('Zenith', () => setState(() => _camera = _camera.copyWith(altitudeDeg: 88))),
                      ]
                    : [
                        _camBtn('Top', () => setState(() => _camera = _camera.copyWith(orreryPitchDeg: 89))),
                        _camBtn('Oblique', () => setState(() => _camera = _camera.copyWith(orreryPitchDeg: 28, orreryYawDeg: -35))),
                        _camBtn('Edge', () => setState(() => _camera = _camera.copyWith(orreryPitchDeg: 4))),
                        _camBtn(
                          _camera.logDistanceScale ? 'Log AU' : 'Linear AU',
                          () => setState(() => _camera = _camera.copyWith(
                              logDistanceScale: !_camera.logDistanceScale)),
                        ),
                      ],
              ),
            ),

            // Hover Tooltip
            if (_hoveredHit != null && _hoverPos != null)
              Positioned(
                left: (_hoverPos!.dx + 14)
                    .clamp(8.0, (_viewportSize.width - 230).clamp(8.0, 9999.0)),
                top: (_hoverPos!.dy - 54)
                    .clamp(8.0, (_viewportSize.height - 95).clamp(8.0, 9999.0)),
                child: IgnorePointer(
                  child: Container(
                    width: 220,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.surface.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.6)),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 8),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _hoveredHit!.name,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _hoveredHit!.subtitle,
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          'Click to inspect',
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Pinned Inspector Card
            if (_selectedHit != null)
              Positioned(
                top: 10,
                right: 10,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth:
                        (_viewportSize.width - 20.0).clamp(180.0, 270.0),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                    color: AppTheme.surface.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.primary.withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _selectedHit!.name,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Clear selection',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: Icon(Icons.close_rounded,
                                size: 17, color: AppTheme.textMuted),
                            onPressed: () =>
                                setState(() => _selectedHit = null),
                          ),
                        ],
                      ),
                      Text(
                        _selectedHit!.subtitle,
                        style: TextStyle(
                            color: AppTheme.secondary, fontSize: 11),
                      ),
                      const SizedBox(height: 6),
                      ..._selectedHit!.detailLines.map(
                        (l) => Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            l,
                            style: TextStyle(
                                color: AppTheme.text, fontSize: 11),
                          ),
                        ),
                      ),
                      if (_selectedHit!.kbSlug.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          _selectedHit!.kbSlug,
                          style: TextStyle(
                            color: AppTheme.primaryText,
                            fontSize: 10,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ],
                  ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _camBtn(String label, VoidCallback onTap) {
    return Material(
      color: AppTheme.surface.withValues(alpha: 0.86),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: AppTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControlDock() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _timeBtn('-1d', () => _stepTime(-1.0)),
                _timeBtn('-1h', () => _stepTime(-1.0 / 24.0)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ElevatedButton.icon(
                    onPressed: _togglePlayback,
                    icon: Icon(
                      _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 16,
                    ),
                    label: Text(_playing ? 'Pause' : 'Animate'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
                _timeBtn('+1h', () => _stepTime(1.0 / 24.0)),
                _timeBtn('+1d', () => _stepTime(1.0)),
                _timeBtn('+30d', () => _stepTime(30.0)),
                _timeBtn('Now', () {
                  setState(() => _jdUt = nowUtcJd());
                  _loadFrame();
                }),
                _timeBtn('Chart Time', () {
                  setState(() => _jdUt = _natalJd);
                  _loadFrame();
                }),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _mode == PlanetariumMode.nightSky ||
                      _mode == PlanetariumMode.arSky
                  ? [
                      _layerChip(
                        'Translucent Ground',
                        _options.translucentGround,
                        (v) => _options = _options.copyWith(translucentGround: v),
                        chipKey: const Key('planetarium_translucent_ground_chip'),
                        onChangedAnnounce: (v) => announceForAccessibility(
                          context,
                          v
                              ? 'Translucent ground enabled. Below-horizon planets are visible underfoot.'
                              : 'Opaque dark-sky horizon restored.',
                        ),
                      ),
                      _layerChip('Constellations', _options.showConstellations,
                          (v) => _options = _options.copyWith(showConstellations: v)),
                      _layerChip('Star Labels', _options.showStarLabels,
                          (v) => _options = _options.copyWith(showStarLabels: v)),
                      _layerChip('Ecliptic', _options.showEcliptic,
                          (v) => _options = _options.copyWith(showEcliptic: v)),
                      _layerChip('Equator', _options.showEquator,
                          (v) => _options = _options.copyWith(showEquator: v)),
                      _layerChip('Horizon', _options.showHorizon,
                          (v) => _options = _options.copyWith(showHorizon: v)),
                      _layerChip('Houses', _options.showHouses,
                          (v) => _options = _options.copyWith(showHouses: v)),
                      _layerChip('Dark Sky', _options.darkSky,
                          (v) => _options = _options.copyWith(darkSky: v)),
                    ]
                  : [
                      _layerChip('Orbits', _options.showOrbits,
                          (v) => _options = _options.copyWith(showOrbits: v)),
                      _layerChip('Zodiac Sightline', _options.showSightline,
                          (v) => _options = _options.copyWith(showSightline: v)),
                    ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _timeBtn(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTheme.text,
          side: BorderSide(color: AppTheme.border),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      ),
    );
  }

  Widget _layerChip(
    String label,
    bool active,
    PlanetariumDisplayOptions Function(bool) updater, {
    Key? chipKey,
    ValueChanged<bool>? onChangedAnnounce,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        key: chipKey,
        label: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : AppTheme.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        selected: active,
        selectedColor: AppTheme.primary.withValues(alpha: 0.8),
        backgroundColor: AppTheme.surfaceHighlight,
        side: BorderSide(color: active ? AppTheme.primary : AppTheme.border),
        onSelected: (v) {
          setState(() => _options = updater(v));
          onChangedAnnounce?.call(v);
        },
      ),
    );
  }
}
