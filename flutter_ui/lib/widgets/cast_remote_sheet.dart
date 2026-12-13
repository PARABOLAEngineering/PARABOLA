import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/civil_time.dart';
import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../screens/wide_stage_screen.dart';
import '../services/cast_session_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import 'qr_themes.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

/// Wraps the application navigator inside `MaterialApp.builder`. When casting to
/// a wide TV / External Display on a compact phone screen (`width < 900`), the
/// phone transitions into `ParabolaRemoteControlView` while keeping the underlying
/// navigation stack intact underneath for instant `Peek Phone UI`.
class ParabolaCastShell extends StatefulWidget {
  final Widget child;
  final GlobalKey<NavigatorState>? navigatorKey;

  const ParabolaCastShell({
    super.key,
    required this.child,
    this.navigatorKey,
  });

  @override
  State<ParabolaCastShell> createState() => _ParabolaCastShellState();
}

class _ParabolaCastShellState extends State<ParabolaCastShell> {
  @override
  void initState() {
    super.initState();
    if (ParabolaFeatureGates.castingEnabled) {
      CastSessionService.instance.refreshExternalDisplayStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ParabolaFeatureGates.castingEnabled) {
      return widget.child;
    }
    return ListenableBuilder(
      listenable: CastSessionService.instance,
      builder: (context, _) {
        final service = CastSessionService.instance;
        if (!service.isCasting) {
          return widget.child;
        }

        final width = MediaQuery.sizeOf(context).width;
        final showFullRemote = width < 900 && !service.peekPhoneUi;

        if (!showFullRemote) {
          return Column(
            children: [
              _CastActiveBanner(service: service),
              Expanded(child: widget.child),
            ],
          );
        }

        return Stack(
          children: [
            Offstage(offstage: true, child: widget.child),
            const Positioned.fill(
              child: ParabolaRemoteControlView(
                key: Key('parabola_remote_control_view'),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CastActiveBanner extends StatelessWidget {
  final CastSessionService service;

  const _CastActiveBanner({required this.service});

  @override
  Widget build(BuildContext context) {
    final st = service.state;
    final l10n = l10nOf(context);
    return Material(
      key: const Key('cast_active_banner'),
      color: AppTheme.surfaceHighlight,
      child: SafeArea(
        bottom: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          child: Row(
            children: [
              Icon(PIcons.cast_connected_rounded,
                  color: AppTheme.secondary, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.shellCastingTo(st.deviceName.isNotEmpty ? st.deviceName : l10n.shellWideDisplay),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => service.setPeekPhoneUi(false),
                style: TextButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(l10n.shellRemote, style: const TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: () => service.toggleFreeze(),
                style: TextButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  st.frozen ? l10n.shellUnfreeze : l10n.shellFreeze,
                  style: TextStyle(
                    color: st.frozen ? AppTheme.warning : AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.shellDisconnectCast,
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.padded,
                  minimumSize: Size.square(40),
                  padding: EdgeInsets.zero,
                ),
                padding: EdgeInsets.zero,
                icon: Icon(PIcons.close_rounded,
                    color: AppTheme.error, size: 18),
                onPressed: () => service.disconnect(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tactile handheld remote control shown on phone displays while a Wide TV /
/// Chromecast / AirPlay / LAN Receiver stage is connected.
class ParabolaRemoteControlView extends StatefulWidget {
  const ParabolaRemoteControlView({super.key});

  @override
  State<ParabolaRemoteControlView> createState() =>
      _ParabolaRemoteControlViewState();
}

class _ParabolaRemoteControlViewState
    extends State<ParabolaRemoteControlView> {
  List<Map<String, dynamic>> _vaultCases = const [];
  bool _showVaultDeck = false;
  Offset _pendingPanDelta = Offset.zero;

  @override
  void initState() {
    super.initState();
    _refreshCases();
  }

  AppLocalizations get _l10n => l10nOf(context);

  void _refreshCases() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      setState(() {
        _vaultCases = ParabolaBridge().listCases();
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final service = CastSessionService.instance;
    final st = service.state;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeaderCard(st, service),
              const SizedBox(height: 12),
              _buildActionRow(st, service),
              const SizedBox(height: 12),
              if (_showVaultDeck) ...[
                _buildVaultSwitcher(service),
                const SizedBox(height: 12),
              ],
              _buildModeSelector(st, service),
              const SizedBox(height: 12),
              _buildTrackpadDeck(st, service),
              const SizedBox(height: 12),
              _buildTimeWindingDeck(st, service),
              const SizedBox(height: 12),
              _buildPlanetSpotlightDeck(st, service),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard(CastStageSnapshot st, CastSessionService service) {
    return _deckCard(
      radius: 16,
      padding: const EdgeInsets.all(14),
      borderColor: AppTheme.secondary.withValues(alpha: 0.45),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.secondary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(PIcons.tv_rounded,
                color: AppTheme.secondary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  st.deviceName.isNotEmpty
                      ? st.deviceName
                      : _l10n.shellParabolaWideDisplay,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                Text(
                  st.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  formatChartMoment(st.jdUt,
                      lat: st.lat, lon: st.lon, hasLocation: st.hasLocation),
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

  Widget _buildActionRow(CastStageSnapshot st, CastSessionService service) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          key: const Key('cast_peek_phone_btn'),
          onPressed: () => service.setPeekPhoneUi(true),
          icon: const Icon(PIcons.smartphone_rounded, size: 16),
          label: Text(_l10n.shellPeekPhoneUi),
        ),
        OutlinedButton.icon(
          key: const Key('cast_freeze_btn'),
          onPressed: () => service.toggleFreeze(),
          icon: Icon(
            st.frozen ? PIcons.play_arrow_rounded : PIcons.pause_rounded,
            size: 16,
            color: st.frozen ? AppTheme.warning : AppTheme.text,
          ),
          label: Text(st.frozen ? _l10n.shellUnfreezeTv : _l10n.shellFreezeTv),
        ),
        if (_vaultCases.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => setState(() => _showVaultDeck = !_showVaultDeck),
            icon: const Icon(PIcons.folder_open_rounded, size: 16),
            label: Text(_showVaultDeck ? _l10n.shellHideCases : _l10n.shellLoadCase),
          ),
        OutlinedButton.icon(
          key: const Key('cast_disconnect_btn'),
          onPressed: () => service.disconnect(),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.error,
            side: BorderSide(color: AppTheme.error.withValues(alpha: 0.45)),
          ),
          icon: const Icon(PIcons.cast_rounded, size: 16),
          label: Text(_l10n.shellDisconnect),
        ),
      ],
    );
  }

  Widget _buildVaultSwitcher(CastSessionService service) {
    return _deckCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _l10n.shellVaultCasesOnStage,
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _vaultCases.map((summary) {
              final cid = summary['id'] as String?;
              final title = (summary['title'] as String?) ?? 'Case';
              return ActionChip(
                label: Text(title),
                onPressed: cid == null
                    ? null
                    : () {
                        final full = ParabolaBridge().getCase(cid);
                        final charts = ((full?['charts'] as List?) ?? const [])
                            .whereType<Map>()
                            .map((e) => e.cast<String, dynamic>())
                            .toList();
                        if (charts.isNotEmpty) {
                          service.loadCaseChartOnStage(
                            caseId: cid,
                            caseTitle: title,
                            chart: charts.first,
                          );
                          setState(() => _showVaultDeck = false);
                        }
                      },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildModeSelector(CastStageSnapshot st, CastSessionService service) {
    final modes = <(String id, String label, IconData icon, Key key)>[
      ('chart', _l10n.shellTabChart, PIcons.donut_large_rounded, const Key('cast_mode_chart')),
      ('acg_globe', _l10n.shellCast3dGlobe, PIcons.public_rounded, const Key('cast_mode_globe')),
      ('planetarium_sky', _l10n.shellCastNightSky, PIcons.nights_stay_rounded, const Key('cast_mode_sky')),
      ('planetarium_solar', _l10n.shellCastOrrery, PIcons.wb_sunny_outlined, const Key('cast_mode_solar')),
      ('zr', 'ZR', PIcons.timeline_rounded, const Key('cast_mode_zr')),
    ];
    return _deckCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _l10n.shellTvStageView,
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 8),
          // Big previous/next: step the TV through its views without looking.
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const Key('cast_view_prev'),
                  onPressed: () => service.setMode(_cycleView(st.viewMode, -1)),
                  icon: const Icon(PIcons.chevron_left_rounded, size: 28),
                  label: Text(_l10n.shellPrevious),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const Key('cast_view_next'),
                  onPressed: () => service.setMode(_cycleView(st.viewMode, 1)),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(PIcons.chevron_right_rounded, size: 28),
                  label: Text(_l10n.shellNext),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: modes.map((m) {
              final selected = st.viewMode == m.$1;
              return ChoiceChip(
                key: m.$4,
                avatar: Icon(
                  m.$3,
                  size: 16,
                  color: selected ? AppTheme.background : AppTheme.secondary,
                ),
                label: Text(m.$2),
                selected: selected,
                selectedColor: AppTheme.secondary,
                labelStyle: TextStyle(
                  color: selected ? AppTheme.background : AppTheme.text,
                  fontWeight: FontWeight.w700,
                ),
                onSelected: (_) => service.setMode(m.$1),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackpadDeck(CastStageSnapshot st, CastSessionService service) {
    final coordLabel = st.viewMode == 'planetarium_sky'
        ? 'Az ${st.skyAzimuthDeg.toStringAsFixed(1)}° • Alt ${st.skyAltitudeDeg.toStringAsFixed(1)}°'
        : st.viewMode == 'planetarium_solar'
            ? 'Yaw ${st.orreryYawDeg.toStringAsFixed(1)}° • Pitch ${st.orreryPitchDeg.toStringAsFixed(1)}°'
            : '${st.globeLat.toStringAsFixed(1)}°N, ${st.globeLon.toStringAsFixed(1)}°E • ${st.globeZoom.toStringAsFixed(2)}×';

    return _deckCard(
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _l10n.shellStageTrackpad,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              Text(
                coordLabel,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GestureDetector(
            key: const Key('cast_remote_trackpad'),
            onPanUpdate: (d) {
              _pendingPanDelta += d.delta;
              if (_pendingPanDelta.distance >= 4.0) {
                service.panViewport(
                  -_pendingPanDelta.dx * 0.45,
                  _pendingPanDelta.dy * 0.40,
                );
                _pendingPanDelta = Offset.zero;
              }
            },
            onPanEnd: (_) {
              if (_pendingPanDelta != Offset.zero) {
                service.panViewport(
                  -_pendingPanDelta.dx * 0.45,
                  _pendingPanDelta.dy * 0.40,
                );
                _pendingPanDelta = Offset.zero;
              }
            },
            child: Container(
              height: 150,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [
                    AppTheme.surfaceHighlight,
                    AppTheme.background,
                  ],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.primary.withValues(alpha: 0.45),
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(PIcons.touch_app_rounded,
                        color: AppTheme.secondary, size: 28),
                    SizedBox(height: 6),
                    Text(
                      _l10n.shellTrackpadHint,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => service.zoomViewport(0.85),
                  icon: const Icon(PIcons.zoom_out_rounded, size: 18),
                  label: Text(_l10n.shellZoomOut),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => service.zoomViewport(1.18),
                  icon: const Icon(PIcons.zoom_in_rounded, size: 18),
                  label: Text(_l10n.shellZoomIn),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTimeWindingDeck(
      CastStageSnapshot st, CastSessionService service) {
    final steps = <(String label, double days)>[
      ('-1Y', -365.2422),
      ('-1M', -30.4368),
      ('-1D', -1.0),
      ('-1H', -1.0 / 24.0),
      ('+1H', 1.0 / 24.0),
      ('+1D', 1.0),
      ('+1M', 30.4368),
      ('+1Y', 365.2422),
    ];

    return _deckCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _l10n.shellTimeWinding,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => service.jumpNatal(),
                style: TextButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(_l10n.chartStatusNatal),
              ),
              TextButton(
                onPressed: () => service.jumpNow(),
                style: TextButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(_l10n.chartNowButton),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: steps
                .map(
                  (s) => OutlinedButton(
                    onPressed: () => service.stepTimeDays(s.$2),
                    style: OutlinedButton.styleFrom(
                      visualDensity: AppDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      minimumSize: const Size(0, 34),
                    ),
                    child: Text(s.$1),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanetSpotlightDeck(
      CastStageSnapshot st, CastSessionService service) {
    final bodies = st.planets;
    return _deckCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _l10n.shellPlanetSpotlight,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              FilterChip(
                label: Text(_l10n.inspectorAspectsHeading),
                selected: st.showAspects,
                onSelected: (_) => service.toggleAspects(),
              ),
              const SizedBox(width: 6),
              FilterChip(
                label: Text(_l10n.shellLots),
                selected: st.showLots,
                onSelected: (_) => service.toggleLots(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (bodies.isEmpty)
            Text(
              _l10n.shellSpotlightEmpty,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text(_l10n.obsFilterAll),
                  selected: st.selectedPlanetIndex == null,
                  onSelected: (_) => service.selectPlanet(null),
                ),
                for (var i = 0; i < bodies.length; i++)
                  ChoiceChip(
                    label: Text(
                      '${bodyGlyph((bodies[i]['name'] as String?) ?? '')} ${localizeAstroName(_l10n, (bodies[i]['name'] as String?) ?? '')}',
                    ),
                    selected: st.selectedPlanetIndex == i,
                    onSelected: (_) => service.selectPlanet(
                      st.selectedPlanetIndex == i ? null : i,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Modal bottom sheet to connect PARABOLA to Chromecast, AirPlay, External
/// HDMI/DisplayPort displays, or the built-in pure-Dart LAN Smart-TV browser receiver.
Future<void> showCastConnectSheet(BuildContext context) {
  if (!ParabolaFeatureGates.castingEnabled) {
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => const _CastConnectSheetContent(),
  );
}

class _CastConnectSheetContent extends StatefulWidget {
  const _CastConnectSheetContent();

  @override
  State<_CastConnectSheetContent> createState() =>
      _CastConnectSheetContentState();
}

class _CastConnectSheetContentState extends State<_CastConnectSheetContent> {
  final TextEditingController _wsCtrl = TextEditingController();
  bool _busy = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    final castSvc = CastSessionService.instance;
    castSvc.refreshExternalDisplayStatus();
    castSvc.scanForCastDevices();
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] != 'true') {
      castSvc.startLanStageServer();
    }
  }

  @override
  void dispose() {
    _wsCtrl.dispose();
    super.dispose();
  }

  Future<void> _openNativeCastPicker() async {
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final ok = await ParabolaPlatformService.instance.openCastPicker();
      if (!mounted) return;
      setState(() {
        _statusMsg = ok
            ? l10nOf(context).shellCastPickerOpened
            : l10nOf(context).shellCastPickerMissing;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleLanReceiver() async {
    final service = CastSessionService.instance;
    setState(() => _busy = true);
    try {
      if (service.lanServerRunning) {
        await service.stopLanStageServer();
      } else {
        await service.startLanStageServer();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CastSessionService.instance,
      builder: (context, _) {
        final service = CastSessionService.instance;
        final lanUrl = service.lanServerUrl;
        final l10n = l10nOf(context);

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            24 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(PIcons.cast_connected_rounded,
                      color: AppTheme.secondary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.shellCastStageTitle,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          l10n.shellCastStageSubtitle,
                          style:
                              TextStyle(color: AppTheme.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.actionClose,
                    icon: Icon(PIcons.close_rounded,
                        color: AppTheme.textMuted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _busy ? null : _openNativeCastPicker,
                icon: const Icon(PIcons.airplay_rounded, size: 18),
                label: Text(l10n.shellCastSystemDisplay),
              ),
              const SizedBox(height: 10),
              _deckCard(
                key: const Key('cast_discovered_devices_card'),
                color: AppTheme.background.withValues(alpha: 0.72),
                radius: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.shellCastReceiversHeading,
                            style: TextStyle(
                              color: AppTheme.secondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                        if (service.isScanningDevices)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                          )
                        else
                          IconButton(
                            key: const Key('cast_rescan_devices_btn'),
                            tooltip: l10n.shellCastScanTooltip,
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.padded,
                              minimumSize: Size.square(40),
                              padding: EdgeInsets.zero,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(PIcons.refresh_rounded,
                                size: 16, color: AppTheme.secondary),
                            onPressed: () => service.scanForCastDevices(),
                          ),
                      ],
                    ),
                    if (service.discoveredDevices.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          service.isScanningDevices
                              ? l10n.shellCastScanning
                              : l10n.shellCastNoDevices,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      )
                    else
                      for (final dev in service.discoveredDevices)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              Icon(
                                dev.protocol == 'airplay'
                                    ? PIcons.airplay_rounded
                                    : PIcons.cast_rounded,
                                size: 17,
                                color: AppTheme.secondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      dev.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppTheme.text,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${dev.model.isNotEmpty ? '${dev.model} • ' : ''}${dev.host}:${dev.port}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 10.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton(
                                key: Key('cast_connect_device_${dev.id}'),
                                style: OutlinedButton.styleFrom(
                                  visualDensity: AppDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        setState(() {
                                          _busy = true;
                                          _statusMsg =
                                              l10n.shellCastConnecting(dev.name);
                                        });
                                        final res = await service
                                            .connectToCastDevice(dev);
                                        if (res.lanUrl != null) {
                                          await Clipboard.setData(
                                            ClipboardData(text: res.lanUrl!),
                                          );
                                        }
                                        if (!res.connectedDirect &&
                                            dev.isAirPlay) {
                                          await _openNativeCastPicker();
                                        }
                                        if (!mounted) return;
                                        setState(() {
                                          _busy = false;
                                          _statusMsg = res.message;
                                        });
                                      },
                                child: Text(l10n.shellCast,
                                    style: const TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _toggleLanReceiver,
                icon: Icon(
                  service.lanServerRunning
                      ? PIcons.stop_circle_outlined
                      : PIcons.wifi_tethering_rounded,
                  size: 18,
                ),
                label: Text(
                  service.lanServerRunning
                      ? l10n.shellStopLanReceiver
                      : l10n.shellStartLanReceiver,
                ),
              ),
              if (lanUrl != null) ...[
                const SizedBox(height: 12),
                () {
                  final qrFrame = ParabolaBridge.isAvailable
                      ? ParabolaBridge().encodeTextQr(lanUrl)
                      : null;
                  return _deckCard(
                    color: AppTheme.surfaceHighlight,
                    borderColor: AppTheme.secondary.withValues(alpha: 0.45),
                    radius: 12,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.shellLanUrlHint,
                          style: TextStyle(
                              color: AppTheme.textMuted, fontSize: 11),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (qrFrame != null) ...[
                              _InlineQrCodeBox(frame: qrFrame),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(
                                    lanUrl,
                                    style: TextStyle(
                                      color: AppTheme.secondary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    l10n.shellConnectedWebTvs(service.connectedWebClients),
                                    style: TextStyle(
                                        color: AppTheme.gold, fontSize: 11),
                                  ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: AppDensity.compact,
                                      padding: EdgeInsets.zero,
                                    ),
                                    icon: const Icon(PIcons.copy_rounded,
                                        size: 15),
                                    label: Text(l10n.shellCopyUrl,
                                        style: const TextStyle(fontSize: 11.5)),
                                    onPressed: () async {
                                      await Clipboard.setData(
                                          ClipboardData(text: lanUrl));
                                      if (!context.mounted) return;
                                      setState(
                                          () => _statusMsg = l10n.shellCopiedUrl(lanUrl));
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }(),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('cast_start_simulated_btn'),
                      onPressed: () {
                        Navigator.pop(context);
                        service.startSimulatedCast();
                      },
                      icon: const Icon(PIcons.developer_board_rounded, size: 17),
                      label: Text(
                        service.isCasting
                            ? l10n.shellRemoteMode
                            : l10n.shellSimulateTv,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                const WideStageScreen(showExitButton: true),
                          ),
                        );
                      },
                      icon: const Icon(PIcons.tv_rounded, size: 17),
                      label: Text(l10n.shellPreviewTvStage),
                    ),
                  ),
                ],
              ),
              if (service.isCasting) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    await service.disconnect();
                    if (mounted && nav.canPop()) nav.pop();
                  },
                  icon: Icon(PIcons.close_rounded,
                      color: AppTheme.error, size: 17),
                  label: Text(
                    l10n.shellDisconnectStage,
                    style: TextStyle(color: AppTheme.error),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _wsCtrl,
                      decoration: InputDecoration(
                        labelText: l10n.shellPairWsUrlLabel,
                        hintText: 'ws://192.168.1.25:43123/ws',
                        isDense: true,
                      ),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final url = _wsCtrl.text.trim();
                      if (url.isEmpty) return;
                      final ok = await service.connectToRemoteStageWs(url);
                      if (!mounted) return;
                      setState(() {
                        _statusMsg = ok
                            ? l10n.shellConnectedAsRemote(url)
                            : l10n.shellCouldNotReach(url);
                      });
                    },
                    child: Text(l10n.shellPair),
                  ),
                ],
              ),
              if (_statusMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMsg!,
                  style: TextStyle(color: AppTheme.secondary, fontSize: 12),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

Widget _deckCard({
  Key? key,
  Color? color,
  Color? borderColor,
  double radius = 14,
  EdgeInsetsGeometry padding = const EdgeInsets.all(12),
  required Widget child,
}) =>
    Container(
      key: key,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? AppTheme.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? AppTheme.border),
      ),
      child: child,
    );

class _InlineQrCodeBox extends StatelessWidget {
  final Map<String, dynamic> frame;

  const _InlineQrCodeBox({required this.frame});

  @override
  Widget build(BuildContext context) {
    final rows = ((frame['rows'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: CustomPaint(
        size: const Size(88, 88),
        painter: ParabolaQrPainter(
          rows: rows,
          theme: QrVisualTheme.byId('classic'),
          quietZoneModules: 0,
        ),
      ),
    );
  }
}

/// The view [step] places away from [current] in the TV's view bar order.
String _cycleView(String current, int step) {
  final i = kTvViews.indexWhere((v) => v.$1 == current);
  final n = kTvViews.length;
  return kTvViews[((i < 0 ? 0 : i) + step + n) % n].$1;
}
