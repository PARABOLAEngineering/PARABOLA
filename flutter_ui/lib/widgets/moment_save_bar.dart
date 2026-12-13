import 'package:flutter/material.dart';

import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/user_location_service.dart';
import '../services/voice_actions.dart';
import '../theme.dart';

OverlayEntry? _bar;

/// The name a moment gets when nobody renames it, as the core names it.
String defaultMomentName(DateTime local, String place) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int v) => v.toString().padLeft(2, '0');
  final at = place.trim().isEmpty ? '' : ' · ${place.trim()}';
  return 'Moment ${local.day} ${months[local.month - 1]} ${local.year}, '
      '${two(local.hour)}:${two(local.minute)}$at';
}

/// Offers to save the chart of this moment, and the name can be changed first.
/// With [autoSave] (an explicit "save moment" request) it saves itself after a
/// few seconds unless cancelled; without it (just opening Here & Now) the offer
/// goes away unsaved. With a screen reader on there is no timer; it waits for
/// Save or Cancel.
void showMomentSaveBar(BuildContext context,
    {double? jdUt, bool autoSave = true, void Function(Map<String, dynamic> saved)? onSaved}) {
  hideMomentSaveBar();
  final overlay = Overlay.of(context, rootOverlay: true);
  final loc = UserLocationService.instance.currentLocation;
  final entry = OverlayEntry(
    builder: (ctx) => _MomentSaveBar(
      initialName: defaultMomentName(DateTime.now(), loc.isFallback ? '' : loc.locationName),
      timed: !(MediaQuery.maybeAccessibleNavigationOf(ctx) ?? false),
      autoSave: autoSave,
      onDone: (name) {
        hideMomentSaveBar();
        if (name == null) return;
        final res = saveMomentNow(name: name, jdUt: jdUt);
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.showSnackBar(SnackBar(content: Text(res.message)));
        if (res.caseData case final c?) onSaved?.call(c);
      },
    ),
  );
  _bar = entry;
  overlay.insert(entry);
}

void hideMomentSaveBar() {
  final e = _bar;
  _bar = null;
  if (e != null && e.mounted) e.remove();
}

class _MomentSaveBar extends StatefulWidget {
  final String initialName;
  final bool timed;
  /// Whether the countdown ends in a save (true) or a quiet dismissal.
  final bool autoSave;
  /// The name to save under, or null when cancelled.
  final void Function(String? name) onDone;
  const _MomentSaveBar({required this.initialName, required this.timed, this.autoSave = true, required this.onDone});

  @override
  State<_MomentSaveBar> createState() => _MomentSaveBarState();
}

class _MomentSaveBarState extends State<_MomentSaveBar> with SingleTickerProviderStateMixin {
  static const _wait = Duration(seconds: 6);
  late final _name = TextEditingController(text: widget.initialName);
  late final _focus = FocusNode()..addListener(_onFocus);
  late final _timer = AnimationController(vsync: this, duration: _wait)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.autoSave ? _save() : _cancel();
    });
  bool _done = false;

  @override
  void initState() {
    super.initState();
    if (widget.timed) _timer.forward();
  }

  // Renaming pauses the countdown; the user saves when ready.
  void _onFocus() {
    if (_focus.hasFocus) _timer.stop();
  }

  void _save() {
    if (_done) return;
    _done = true;
    final n = _name.text.trim();
    widget.onDone(n.isEmpty ? widget.initialName : n);
  }

  void _cancel() {
    if (_done) return;
    _done = true;
    widget.onDone(null);
  }

  @override
  void dispose() {
    _timer.dispose();
    _focus.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final bottom = MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom;
    return Positioned(
      left: 12,
      right: 12,
      bottom: bottom + 76,
      child: Material(
        key: const Key('moment_save_bar'),
        color: AppTheme.surface,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppTheme.secondary.withValues(alpha: 0.5)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.timed)
            AnimatedBuilder(
              animation: _timer,
              builder: (_, _) => LinearProgressIndicator(
                value: 1 - _timer.value,
                minHeight: 3,
                color: AppTheme.secondary,
                backgroundColor: Colors.transparent,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
            child: Row(children: [
              Icon(PIcons.bookmark_add_outlined, size: 20, color: AppTheme.secondary),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('moment_save_name'),
                  controller: _name,
                  focusNode: _focus,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  style: TextStyle(color: AppTheme.text, fontSize: 14),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    labelText: widget.autoSave ? l10n.shellMomentSavingAs : l10n.shellMomentSaveAsQuestion,
                    labelStyle: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
                ),
              ),
              TextButton(
                key: const Key('moment_save_cancel'),
                onPressed: _cancel,
                child: Text(l10n.actionCancel),
              ),
              FilledButton(
                key: const Key('moment_save_confirm'),
                onPressed: _save,
                child: Text(l10n.actionSave),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
