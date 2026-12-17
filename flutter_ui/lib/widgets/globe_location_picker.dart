import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../screens/acg_globe_painter.dart';
import '../theme.dart';

/// A place chosen on the globe picker.
class PickedLocation {
  final double lat;
  final double lon;

  /// Nearest known city (when close) or "40.71, -74.01".
  final String label;
  final String timezone;

  const PickedLocation({
    required this.lat,
    required this.lon,
    required this.label,
    required this.timezone,
  });

  /// The city-map shape the location forms already use for a resolved place.
  Map<String, dynamic> toCityMap() => {
        'name': label,
        'lat': lat,
        'lon': lon,
        'timezone': timezone,
        'source': 'globe',
      };
}

/// Opens the astrocartography globe full-screen as an offline place picker.
/// Returns null when cancelled.
Future<PickedLocation?> showGlobeLocationPicker(
  BuildContext context, {
  double? initialLat,
  double? initialLon,
  String? query,
}) =>
    Navigator.of(context).push<PickedLocation>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => GlobeLocationPicker(
        initialLat: initialLat,
        initialLon: initialLon,
        query: query,
      ),
    ));

/// 40°42′N style, matching how degrees and minutes read elsewhere in the app.
String formatDmsCoord(double v, String pos, String neg) {
  final totalMin = (v.abs() * 60).round();
  return '${totalMin ~/ 60}°${(totalMin % 60).toString().padLeft(2, '0')}′${v >= 0 ? pos : neg}';
}

double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180.0;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(a.clamp(0.0, 1.0)));
}

String _cityDisplay(Map<String, dynamic> c) => [
      c['name'] ?? '',
      if ('${c['admin1'] ?? ''}'.isNotEmpty) c['admin1'],
      if ('${c['country'] ?? ''}'.isNotEmpty) c['country'],
    ].join(', ');

/// Nearest city in the bundled GeoNames atlas (the same data the globe's
/// city markers come from) plus the place's time zone, offline.
({Map<String, dynamic>? city, double km, String timezone})? _nearestCity(
    double lat, double lon) {
  if (!ParabolaBridge.isAvailable) return null;
  try {
    final loc = ParabolaBridge()
        .detectUserLocation(lat: lat, lon: lon, persist: false)?['location'];
    if (loc is! Map) return null;
    final tz = '${loc['timezone'] ?? 'UTC'}';
    final name = '${loc['locationName'] ?? ''}';
    Map<String, dynamic>? best;
    var bestKm = double.infinity;
    for (final c in ParabolaBridge().searchCities(name, limit: 5)) {
      final cLat = (c['lat'] as num?)?.toDouble();
      final cLon = (c['lon'] as num?)?.toDouble();
      if (cLat == null || cLon == null) continue;
      final km = haversineKm(lat, lon, cLat, cLon);
      if (km < bestKm) {
        bestKm = km;
        best = c;
      }
    }
    return (city: best, km: bestKm, timezone: tz);
  } catch (_) {
    return null;
  }
}

class GlobeLocationPicker extends StatefulWidget {
  final double? initialLat;
  final double? initialLon;
  final String? query;

  const GlobeLocationPicker(
      {super.key, this.initialLat, this.initialLon, this.query});

  @override
  State<GlobeLocationPicker> createState() => _GlobeLocationPickerState();
}

class _GlobeLocationPickerState extends State<GlobeLocationPicker> {
  static const _labelCityWithinKm = 50.0;

  double _centerLon = 0;
  double _centerLat = 20;
  double _zoom = 1;
  double _scaleStartZoom = 1;
  Offset? _lastFocal;

  double? _lat;
  double? _lon;
  Map<String, dynamic>? _city;
  double _cityKm = 0;
  String _tz = 'UTC';
  List<Map<String, dynamic>> _cityMarkers = const [];

  final _searchCtrl = TextEditingController();
  final _latCtrl = TextEditingController();
  final _lonCtrl = TextEditingController();
  bool _north = true;
  bool _east = true;
  List<Map<String, dynamic>> _hits = const [];
  bool _noMatch = false;
  String? _coordError;
  final _globeFocus = FocusNode(debugLabel: 'globe');

  @override
  void initState() {
    super.initState();
    final q = widget.query?.trim() ?? '';
    if (q.isNotEmpty) {
      _searchCtrl.text = q;
      _search(q);
    }
    if (widget.initialLat != null && widget.initialLon != null) {
      _setPin(widget.initialLat!, widget.initialLon!,
          recenter: true, announce: false);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _latCtrl.dispose();
    _lonCtrl.dispose();
    _globeFocus.dispose();
    super.dispose();
  }

  GlobeProjection _proj(Size size) => GlobeProjection.forSize(
      size: size, centerLonDeg: _centerLon, centerLatDeg: _centerLat, zoom: _zoom);

  static double _wrapLon(double lon) => ((lon + 180) % 360 + 360) % 360 - 180;

  /// Deliberate pin moves only (tap, nudge, typed, search): drags of the
  /// globe never land here, so screen readers hear one update per action.
  void _setPin(double lat, double lon,
      {Map<String, dynamic>? city, bool recenter = false, bool announce = true}) {
    lat = lat.clamp(-90.0, 90.0);
    lon = _wrapLon(lon);
    final near = city == null ? _nearestCity(lat, lon) : null;
    final c = city ?? near?.city;
    final cLat = (c?['lat'] as num?)?.toDouble();
    final cLon = (c?['lon'] as num?)?.toDouble();
    void apply() {
      _lat = lat;
      _lon = lon;
      _city = c;
      _cityKm = (cLat != null && cLon != null) ? haversineKm(lat, lon, cLat, cLon) : 0;
      _tz = (city?['timezone'] as String?) ?? near?.timezone ?? 'UTC';
      _cityMarkers = (c != null && cLat != null && cLon != null)
          ? [
              {'city': c['name'] ?? '', 'lat': cLat, 'lon': cLon}
            ]
          : const [];
      _latCtrl.text = lat.abs().toStringAsFixed(4);
      _lonCtrl.text = lon.abs().toStringAsFixed(4);
      _north = lat >= 0;
      _east = lon >= 0;
      _coordError = null;
      if (recenter) {
        _centerLat = lat.clamp(-88.5, 88.5);
        _centerLon = lon;
      }
    }

    if (mounted) {
      setState(apply);
      if (announce) announceForAccessibility(context, _spoken(l10nOf(context)));
    } else {
      apply();
    }
  }

  String _kmText() =>
      _cityKm < 10 ? _cityKm.toStringAsFixed(1) : _cityKm.round().toString();

  String _spokenAt(AppLocalizations l, double lat, double lon) =>
      l.globePickerSpoken(
        lat.abs().toStringAsFixed(2),
        lat >= 0 ? l.globePickerNorth : l.globePickerSouth,
        lon.abs().toStringAsFixed(2),
        lon >= 0 ? l.globePickerEast : l.globePickerWest,
      );

  String _spoken(AppLocalizations l) {
    if (_lat == null || _lon == null) return l.globePickerNoPin;
    final base = _spokenAt(l, _lat!, _lon!);
    return _city == null
        ? base
        : '$base, ${l.globePickerNear('${_city!['name']}', _kmText())}';
  }

  void _nudge(double dLat, double dLon) {
    final lat = _lat ?? _centerLat;
    final lon = _lon ?? _centerLon;
    _setPin(lat + dLat, lon + dLon, recenter: true);
  }

  void _zoomBy(double f) => setState(() => _zoom = (_zoom * f).clamp(1.0, 10.0));

  void _search(String q) {
    final hits = (q.trim().length < 2 || !ParabolaBridge.isAvailable)
        ? const <Map<String, dynamic>>[]
        : ParabolaBridge().searchCities(q.trim(), limit: 6);
    setState(() {
      _hits = hits;
      _noMatch = q.trim().length >= 2 && hits.isEmpty;
    });
  }

  void _pickHit(Map<String, dynamic> c) {
    final lat = (c['lat'] as num?)?.toDouble();
    final lon = (c['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) return;
    setState(() => _hits = const []);
    _setPin(lat, lon, city: c, recenter: true);
  }

  void _applyCoords() {
    final la = double.tryParse(_latCtrl.text.trim().replaceAll(',', '.'));
    final lo = double.tryParse(_lonCtrl.text.trim().replaceAll(',', '.'));
    if (la == null || lo == null || la.abs() > 90 || lo.abs() > 180) {
      setState(() => _coordError = l10nOf(context).globePickerBadCoords);
      announceForAccessibility(context, l10nOf(context).globePickerBadCoords);
      return;
    }
    // A typed minus sign wins over the hemisphere menu.
    _setPin(la < 0 ? la : (_north ? la : -la), lo < 0 ? lo : (_east ? lo : -lo),
        recenter: true);
  }

  void _confirm() {
    if (_lat == null || _lon == null) return;
    final label = (_city != null && _cityKm <= _labelCityWithinKm)
        ? _cityDisplay(_city!)
        : '${_lat!.toStringAsFixed(2)}, ${_lon!.toStringAsFixed(2)}';
    Navigator.of(context).pop(
        PickedLocation(lat: _lat!, lon: _lon!, label: label, timezone: _tz));
  }

  KeyEventResult _onGlobeKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final step = HardwareKeyboard.instance.isShiftPressed ? 0.1 : 1.0;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp) {
      _nudge(step, 0);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _nudge(-step, 0);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _nudge(0, -step);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _nudge(0, step);
    } else if (k == LogicalKeyboardKey.equal ||
        k == LogicalKeyboardKey.add ||
        k == LogicalKeyboardKey.numpadAdd) {
      _zoomBy(1.25);
    } else if (k == LogicalKeyboardKey.minus ||
        k == LogicalKeyboardKey.numpadSubtract) {
      _zoomBy(0.8);
    } else if (k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter) {
      _confirm();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _globe(AppLocalizations l) => LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        return Focus(
          focusNode: _globeFocus,
          autofocus: true,
          onKeyEvent: _onGlobeKey,
          child: Semantics(
            key: const Key('globe_picker_globe'),
            container: true,
            label: l.globePickerGlobeLabel,
            value: _spoken(l),
            increasedValue: _spokenAt(l,
                ((_lat ?? _centerLat) + 0.1).clamp(-90.0, 90.0), _lon ?? _centerLon),
            decreasedValue: _spokenAt(l,
                ((_lat ?? _centerLat) - 0.1).clamp(-90.0, 90.0), _lon ?? _centerLon),
            onIncrease: () => _nudge(0.1, 0),
            onDecrease: () => _nudge(-0.1, 0),
            child: Listener(
              onPointerSignal: (sig) {
                if (sig is PointerScrollEvent) {
                  _zoomBy(sig.scrollDelta.dy > 0 ? 0.88 : 1.13);
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  _globeFocus.requestFocus();
                  // Only the visible hemisphere unprojects; taps off the disc are ignored.
                  final p = _proj(size).unprojectToLonLat(d.localPosition);
                  if (p != null) _setPin(p.lat, p.lon);
                },
                onScaleStart: (d) {
                  _scaleStartZoom = _zoom;
                  _lastFocal = d.localFocalPoint;
                },
                onScaleUpdate: (d) {
                  final delta = _lastFocal == null
                      ? Offset.zero
                      : d.localFocalPoint - _lastFocal!;
                  _lastFocal = d.localFocalPoint;
                  final degPerPx = 180.0 / (math.pi * _proj(size).radiusPx);
                  final cosLat =
                      math.max(0.28, math.cos(_centerLat * math.pi / 180.0));
                  setState(() {
                    _centerLon = _wrapLon(_centerLon - delta.dx * degPerPx / cosLat);
                    _centerLat =
                        (_centerLat + delta.dy * degPerPx).clamp(-88.5, 88.5);
                    if ((d.scale - 1.0).abs() > 0.01) {
                      _zoom = (_scaleStartZoom * d.scale).clamp(1.0, 10.0);
                    }
                  });
                },
                onScaleEnd: (_) => _lastFocal = null,
                child: ExcludeSemantics(
                  child: CustomPaint(
                    size: size,
                    painter: AcgGlobePainter(
                      curves: const [],
                      cities: _cityMarkers,
                      centerLonDeg: _centerLon,
                      centerLatDeg: _centerLat,
                      zoom: _zoom,
                      birthLat: _lat,
                      birthLon: _lon,
                      themeToken: AcgGlobePainter.currentThemeToken(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      });

  Widget _hemi(bool value, String pos, String neg, ValueChanged<bool> on) =>
      DropdownButton<bool>(
        value: value,
        dropdownColor: AppTheme.surface,
        items: [
          DropdownMenuItem(value: true, child: Text(pos)),
          DropdownMenuItem(value: false, child: Text(neg)),
        ],
        onChanged: (v) => setState(() => on(v ?? true)),
      );

  Widget _panel(AppLocalizations l) {
    final muted = TextStyle(color: AppTheme.textMuted, fontSize: 12);
    final hasPin = _lat != null && _lon != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(l.globePickerIntro, style: muted),
        const SizedBox(height: 12),
        TextField(
          key: const Key('globe_picker_search'),
          controller: _searchCtrl,
          style: TextStyle(color: AppTheme.text),
          decoration: InputDecoration(
            labelText: l.globePickerSearchLabel,
            prefixIcon: const Icon(PIcons.search, size: 18),
            isDense: true,
          ),
          onChanged: _search,
          onSubmitted: (_) {
            if (_hits.isNotEmpty) _pickHit(_hits.first);
          },
        ),
        if (_noMatch)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(l.globePickerNoMatch(_searchCtrl.text.trim()),
                  style: TextStyle(color: AppTheme.warning, fontSize: 12)),
            ),
          ),
        for (final c in _hits)
          ListTile(
            dense: true,
            title: Text(_cityDisplay(c),
                style: TextStyle(color: AppTheme.text, fontSize: 13)),
            subtitle: Text('${c['timezone'] ?? ''}', style: muted),
            onTap: () => _pickHit(c),
          ),
        const SizedBox(height: 14),
        // Readout: the screen reader hears it through announcements and the globe's value.
        ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceHighlight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasPin
                      ? '${formatDmsCoord(_lat!, l.globePickerHemiN, l.globePickerHemiS)} '
                          '${formatDmsCoord(_lon!, l.globePickerHemiE, l.globePickerHemiW)}'
                      : l.globePickerNoPin,
                  key: const Key('globe_picker_coords'),
                  style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                if (!hasPin)
                  Text(l.globePickerNoPinHint, style: muted)
                else ...[
                  if (_city != null)
                    Text(l.globePickerNear('${_city!['name']}', _kmText()),
                        style: TextStyle(color: AppTheme.text, fontSize: 13)),
                  Text(l.globePickerTimezone(_tz), style: muted),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          alignment: WrapAlignment.center,
          children: [
            IconButton(
                tooltip: l.globePickerNudgeNorth,
                onPressed: () => _nudge(0.1, 0),
                icon: const Icon(PIcons.keyboard_arrow_up_rounded)),
            IconButton(
                tooltip: l.globePickerNudgeSouth,
                onPressed: () => _nudge(-0.1, 0),
                icon: const Icon(PIcons.keyboard_arrow_down_rounded)),
            IconButton(
                tooltip: l.globePickerNudgeWest,
                onPressed: () => _nudge(0, -0.1),
                icon: const Icon(PIcons.chevron_left_rounded)),
            IconButton(
                tooltip: l.globePickerNudgeEast,
                onPressed: () => _nudge(0, 0.1),
                icon: const Icon(PIcons.chevron_right)),
            IconButton(
                tooltip: l.globePickerZoomOut,
                onPressed: () => _zoomBy(0.8),
                icon: const Icon(PIcons.zoom_out_rounded)),
            IconButton(
                tooltip: l.globePickerZoomIn,
                onPressed: () => _zoomBy(1.25),
                icon: const Icon(PIcons.zoom_in_rounded)),
          ],
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('globe_picker_lat'),
              controller: _latCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              style: TextStyle(color: AppTheme.text),
              decoration: InputDecoration(
                  labelText: l.globePickerLatLabel, isDense: true),
              onSubmitted: (_) => _applyCoords(),
            ),
          ),
          const SizedBox(width: 8),
          _hemi(_north, l.globePickerHemiN, l.globePickerHemiS, (v) => _north = v),
        ]),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('globe_picker_lon'),
              controller: _lonCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              style: TextStyle(color: AppTheme.text),
              decoration: InputDecoration(
                  labelText: l.globePickerLonLabel,
                  isDense: true,
                  errorText: _coordError),
              onSubmitted: (_) => _applyCoords(),
            ),
          ),
          const SizedBox(width: 8),
          _hemi(_east, l.globePickerHemiE, l.globePickerHemiW, (v) => _east = v),
        ]),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('globe_picker_apply_coords'),
          onPressed: _applyCoords,
          child: Text(l.globePickerApplyCoords),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final hasPin = _lat != null && _lon != null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          backgroundColor: AppTheme.surface,
          foregroundColor: AppTheme.text,
          title: Text(l.globePickerTitle),
        ),
        body: SafeArea(
          child: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 720;
            final globe = _globe(l);
            final panel = _panel(l);
            return wide
                ? Row(children: [
                    Expanded(child: globe),
                    SizedBox(width: 380, child: panel),
                  ])
                : Column(children: [
                    SizedBox(height: box.maxHeight * 0.45, child: globe),
                    Expanded(child: panel),
                  ]);
          }),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l.globePickerCancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('globe_picker_confirm'),
                  onPressed: hasPin ? _confirm : null,
                  child: Text(l.globePickerUse),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
