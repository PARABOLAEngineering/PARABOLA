import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show Assertiveness;

import '../accessibility/astro_semantics.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/collab_session.dart';
import '../services/screen_recorder.dart';
import '../theme.dart';

/// Wraps the whole app: what the screen recorder captures, the facecam drawn
/// into it, the recording indicator everyone sees, and (for a guest) following
/// the chart the host opens.
class SessionShell extends StatefulWidget {
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  const SessionShell({super.key, required this.child, required this.navigatorKey});

  @override
  State<SessionShell> createState() => _SessionShellState();
}

class _SessionShellState extends State<SessionShell> {
  final _session = CollabSession.instance;
  final _rec = ScreenRecorder.instance;
  late final StreamSubscription<bool> _recSub;
  int _followedVersion = 0;
  bool _followedRoutePushed = false;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    _recSub = _session.recordingChanges.stream.listen((on) {
      if (!mounted) return;
      final l = l10nOf(context);
      announceForAccessibility(context, on ? l.sessRecordingStarted : l.sessRecordingStopped,
          assertiveness: Assertiveness.assertive);
    });
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _recSub.cancel();
    super.dispose();
  }

  /// A guest follows the host to each chart they open.
  void _onSession() {
    if (!_session.isGuest) {
      _followedRoutePushed = false;
      return;
    }
    final chart = _session.sharedChart;
    if (chart == null || _session.sharedChartVersion == _followedVersion) return;
    _followedVersion = _session.sharedChartVersion;
    final nav = widget.navigatorKey.currentState;
    if (nav == null) return;
    final settings = RouteSettings(name: '/chart_view', arguments: Map<String, dynamic>.from(chart));
    if (_followedRoutePushed) {
      nav.pushReplacementNamed(settings.name!, arguments: settings.arguments);
    } else {
      nav.pushNamed(settings.name!, arguments: settings.arguments);
      _followedRoutePushed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: _rec.boundaryKey,
      child: Stack(
        children: [
          Positioned.fill(child: widget.child),
          ListenableBuilder(
            listenable: Listenable.merge([_rec, _session]),
            builder: (context, _) => Stack(children: [
              if (_rec.facecamOn) _Facecam(rec: _rec),
              if (_session.recording || _rec.recording)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 6,
                  left: 0,
                  right: 0,
                  child: const Center(child: RecordingBadge()),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}

/// "● Recording": visible on every screen, to everyone in the session.
class RecordingBadge extends StatelessWidget {
  const RecordingBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    return IgnorePointer(
      child: Semantics(
        liveRegion: true,
        label: l.sessRecordingBadge,
        child: Container(
          key: const Key('session_recording_badge'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xE6B3261E),
            borderRadius: BorderRadius.circular(999),
          ),
          child: ExcludeSemantics(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(l.sessRecordingBadge,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Facecam extends StatelessWidget {
  final ScreenRecorder rec;
  const _Facecam({required this.rec});

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final size = MediaQuery.sizeOf(context);
    final d = rec.facecamSize;
    final w = rec.facecamRound ? d : d * 4 / 3;
    final left = (rec.facecamCenter.dx * size.width - w / 2).clamp(0.0, size.width - w);
    final top = (rec.facecamCenter.dy * size.height - d / 2).clamp(0.0, size.height - d);
    final frame = rec.facecamFrame;
    return Positioned(
      left: left,
      top: top,
      width: w,
      height: d,
      child: Semantics(
        label: l.sessFacecamLabel,
        hint: l.sessFacecamHint,
        child: GestureDetector(
          key: const Key('session_facecam'),
          onPanUpdate: (e) => rec.moveFacecam(Offset(
            (left + w / 2 + e.delta.dx) / size.width,
            (top + d / 2 + e.delta.dy) / size.height,
          )),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: rec.facecamRound ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: rec.facecamRound ? null : BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 2),
              boxShadow: AppTheme.shadowRaised,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(rec.facecamRound ? d : 16),
              child: frame == null
                  ? ColoredBox(
                      color: AppTheme.surface,
                      child: Icon(PIcons.videocam_rounded, color: AppTheme.textMuted, size: d / 3),
                    )
                  : RawImage(image: frame, fit: BoxFit.cover),
            ),
          ),
        ),
      ),
    );
  }
}
