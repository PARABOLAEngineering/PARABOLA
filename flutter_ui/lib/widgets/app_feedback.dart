import 'dart:async';

import 'package:flutter/material.dart';

import '../accessibility/astro_semantics.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

enum AppToastKind { info, success, warning, error }

/// One toast at a time, top-anchored, swipe-up to dismiss.
///
/// Apple's rule: alerts only for destructive/irreversible decisions; routine
/// results are transient and never block. Replaces the 72 bottom snackbars,
/// which put a failed save and a clipboard copy in the same place.
void showAppToast(
  BuildContext context,
  String message, {
  AppToastKind kind = AppToastKind.info,
  Duration duration = const Duration(seconds: 4),
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  _AppToastHost.show(
    overlay,
    message: message,
    kind: kind,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    reduceMotion: AppThemeController.instance.reduceMotionActive,
  );
}

/// Says what was removed or reset and offers to put it back, so deleting stays
/// one tap and a slip costs nothing. [onUndo] may run after the screen closed.
void showUndoToast(
  BuildContext context,
  String message,
  FutureOr<void> Function() onUndo,
) {
  final overlay = Overlay.of(context, rootOverlay: true);
  announceForAccessibility(context, message);
  showAppToast(
    context,
    message,
    duration: const Duration(seconds: 8),
    actionLabel: l10nOf(context).shellUndo,
    onAction: () async {
      try {
        await onUndo();
      } catch (e) {
        if (!overlay.mounted) return;
        _AppToastHost.show(
          overlay,
          message: e is StateError ? e.message : '$e',
          kind: AppToastKind.error,
          duration: const Duration(seconds: 8),
          reduceMotion: AppThemeController.instance.reduceMotionActive,
        );
      }
    },
  );
}

class _AppToastHost {
  static OverlayEntry? _entry;

  static void show(
    OverlayState overlay, {
    required String message,
    required AppToastKind kind,
    required Duration duration,
    String? actionLabel,
    VoidCallback? onAction,
    required bool reduceMotion,
  }) {
    _entry?.remove();
    _entry = null;

    final entry = OverlayEntry(
      builder: (context) => _AppToast(
        message: message,
        kind: kind,
        duration: duration,
        actionLabel: actionLabel,
        onAction: onAction,
        reduceMotion: reduceMotion,
        onClosed: () {
          _entry?.remove();
          _entry = null;
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

class _AppToast extends StatefulWidget {
  final String message;
  final AppToastKind kind;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool reduceMotion;
  final VoidCallback onClosed;

  const _AppToast({
    required this.message,
    required this.kind,
    required this.duration,
    required this.actionLabel,
    required this.onAction,
    required this.reduceMotion,
    required this.onClosed,
  });

  @override
  State<_AppToast> createState() => _AppToastState();
}

class _AppToastState extends State<_AppToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: widget.reduceMotion ? Duration.zero : AppMotion.base,
  );
  bool _closing = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _anim.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A screen reader user needs time to reach the action, so it stays.
    final stays = widget.onAction != null &&
        MediaQuery.maybeAccessibleNavigationOf(context) == true;
    if (!stays) _timer ??= Timer(widget.duration, _close);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    _anim.reverse().whenComplete(() {
      if (mounted) widget.onClosed();
    });
  }

  IconData get _icon {
    switch (widget.kind) {
      case AppToastKind.success:
        return PIcons.check_circle_rounded;
      case AppToastKind.warning:
        return PIcons.warning_amber_rounded;
      case AppToastKind.error:
        return PIcons.error_rounded;
      case AppToastKind.info:
        return PIcons.info_outline_rounded;
    }
  }

  Color get _accent {
    switch (widget.kind) {
      case AppToastKind.success:
        return AppTheme.success;
      case AppToastKind.warning:
        return AppTheme.warning;
      case AppToastKind.error:
        return AppTheme.error;
      case AppToastKind.info:
        return AppTheme.secondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.md,
            AppSpace.sm,
            AppSpace.md,
            0,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) {
                  final t = Curves.easeOutCubic.transform(_anim.value);
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, -14 * (1 - t)),
                      child: GestureDetector(
                        onVerticalDragEnd: (details) {
                          if ((details.primaryVelocity ?? 0) < 0) _close();
                        },
                        child: Material(
                          type: MaterialType.transparency,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: AppTheme.cardGradient,
                              borderRadius: BorderRadius.circular(
                                AppRadius.card,
                              ),
                              border: Border.all(
                                color: _accent.withValues(alpha: 0.45),
                              ),
                              boxShadow: AppTheme.shadowRaised,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpace.md,
                                AppSpace.md,
                                AppSpace.sm,
                                AppSpace.md,
                              ),
                              child: Row(
                                children: [
                                  Icon(_icon, size: 20, color: _accent),
                                  const SizedBox(width: AppSpace.md),
                                  Flexible(
                                    child: Text(
                                      widget.message,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.body(
                                        context,
                                      ).copyWith(color: AppTheme.text),
                                    ),
                                  ),
                                  if (widget.actionLabel != null &&
                                      widget.onAction != null)
                                    TextButton(
                                      onPressed: () {
                                        _close();
                                        widget.onAction!();
                                      },
                                      child: Text(
                                        widget.actionLabel!,
                                        style: AppText.caption(context)
                                            .copyWith(
                                              color: _accent,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: 'Dismiss',
                                    iconSize: 16,
                                    style: IconButton.styleFrom(
                                      minimumSize: const Size(32, 32),
                                    ),
                                    icon: Icon(
                                      PIcons.close_rounded,
                                      color: AppTheme.textMuted,
                                    ),
                                    onPressed: _close,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
