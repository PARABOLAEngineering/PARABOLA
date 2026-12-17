import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import 'app_feedback.dart';

/// The `photo` of a chart record: an image in the case media plus its description.
class ChartPhotoRef {
  final String mediaId;
  final String altText;
  const ChartPhotoRef(this.mediaId, this.altText);

  static ChartPhotoRef? of(Map? chart) {
    final p = chart?['photo'];
    if (p is! Map) return null;
    final id = (p['mediaId'] as String?)?.trim() ?? '';
    if (id.isEmpty) return null;
    return ChartPhotoRef(id, ((p['altText'] as String?) ?? '').trim());
  }
}

/// Where a photo's pixels come from: a plain file, decrypted bytes, or nowhere (locked).
class _PhotoSource {
  final String? path;
  final Uint8List? bytes;
  const _PhotoSource({this.path, this.bytes});
  static const locked = _PhotoSource();
  bool get isLocked => path == null && bytes == null;
}

_PhotoSource? _resolvePhoto(
    String caseId, String mediaId, List<Map<String, dynamic>>? media) {
  if (!ParabolaBridge.isAvailable) return null;
  try {
    final items = media ?? asMapList(ParabolaBridge().getCase(caseId)?['media']);
    final item = items.where((m) => m['id'] == mediaId).firstOrNull;
    if (item == null) return null;
    if (item['isLocked'] == true) return _PhotoSource.locked;
    final abs = (item['absPath'] as String?) ?? '';
    if (item['isEncrypted'] != true && abs.isNotEmpty && File(abs).existsSync()) {
      return _PhotoSource(path: abs);
    }
    final bytes = ParabolaBridge().readCaseMediaBytes(caseId: caseId, mediaId: mediaId).bytes;
    return bytes.isEmpty ? null : _PhotoSource(bytes: bytes);
  } catch (e) {
    return '$e'.toLowerCase().contains('locked') ? _PhotoSource.locked : null;
  }
}

/// Up to two initials for a person's name: "Ada Lovelace" -> "AL".
String nameInitials(String name) {
  final parts = name.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1
          ? parts.first.substring(0, math.min(2, parts.first.length))
          : '${parts.first[0]}${parts.last[0]}')
      .toUpperCase();
}

/// A chart's photo as pixels, for printing; null when it has none, or it is
/// locked or unreadable.
Future<ui.Image?> loadChartPhoto(String caseId, Map<String, dynamic> chart,
    {List<Map<String, dynamic>>? media}) async {
  final ref = ChartPhotoRef.of(chart);
  final src = ref == null ? null : _resolvePhoto(caseId, ref.mediaId, media);
  if (src == null || src.isLocked) return null;
  try {
    final codec = await ui.instantiateImageCodec(
      src.bytes ?? await File(src.path!).readAsBytes(),
      targetWidth: 720,
      allowUpscaling: false,
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    return image;
  } catch (_) {
    return null; // not an image this device can decode
  }
}

/// A chart's photo cropped to a circle, or [fallback] (the usual initials or glyph)
/// when it has none. Decrypted bytes live only in this widget's state, never in a
/// global cache, so locking the vault and reloading drops them.
class ChartAvatar extends StatefulWidget {
  final String? caseId;
  final Map<String, dynamic>? chart;
  final double size;
  final Widget fallback;

  /// True where the chart's name is already read next to the avatar.
  final bool excludeSemantics;

  /// The case's media list, when the caller already has it (saves a case load).
  final List<Map<String, dynamic>>? media;

  const ChartAvatar({
    super.key,
    required this.caseId,
    required this.chart,
    required this.fallback,
    this.size = 36,
    this.excludeSemantics = false,
    this.media,
  });

  @override
  State<ChartAvatar> createState() => _ChartAvatarState();
}

class _ChartAvatarState extends State<ChartAvatar> {
  _PhotoSource? _src;
  String? _resolvedKey;

  /// A linked chart's photo is in its home case's media, not this case's.
  String? get _linkedHome => widget.chart?['linkedFromCaseId'] as String?;

  String? get _key {
    final ref = ChartPhotoRef.of(widget.chart);
    final cid = _linkedHome ?? widget.caseId;
    if (ref == null || cid == null || cid.isEmpty || widget.chart?['isLocked'] == true) {
      return null;
    }
    return '$cid/${ref.mediaId}';
  }

  void _resolve() {
    final key = _key;
    if (key == _resolvedKey) return;
    _resolvedKey = key;
    _src = key == null
        ? null
        : _resolvePhoto(_linkedHome ?? widget.caseId!, ChartPhotoRef.of(widget.chart)!.mediaId,
            _linkedHome == null ? widget.media : null);
  }

  @override
  void didUpdateWidget(covariant ChartAvatar old) {
    super.didUpdateWidget(old);
    _resolve();
  }

  @override
  Widget build(BuildContext context) {
    _resolve();
    final src = _src;
    if (src == null) return widget.fallback;
    final l10n = l10nOf(context);
    final s = widget.size;
    final label = (widget.chart?['label'] as String?)?.trim() ?? '';
    Widget child;
    String spoken;
    if (src.isLocked) {
      spoken = l10n.photoLocked;
      child = Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppTheme.surfaceHighlight,
          border: Border.all(color: AppTheme.border),
        ),
        child: Icon(PIcons.lock_outline_rounded, size: s * 0.5, color: AppTheme.textMuted),
      );
    } else {
      final alt = ChartPhotoRef.of(widget.chart)?.altText ?? '';
      spoken = alt.isNotEmpty ? alt : l10n.photoOf(label);
      final px = (s * MediaQuery.devicePixelRatioOf(context)).round();
      Widget err(BuildContext _, Object _, StackTrace? _) => widget.fallback;
      child = ClipOval(
        child: src.path != null
            ? Image.file(File(src.path!),
                width: s, height: s, fit: BoxFit.cover, cacheWidth: px, errorBuilder: err)
            : Image.memory(src.bytes!,
                width: s, height: s, fit: BoxFit.cover, cacheWidth: px, errorBuilder: err),
      );
    }
    return widget.excludeSemantics
        ? ExcludeSemantics(child: child)
        : Semantics(image: true, label: spoken, excludeSemantics: true, child: child);
  }
}

String _errText(Object e) => e is StateError ? e.message : '$e';

/// Asks for the photo's spoken description; null when cancelled.
Future<String?> promptChartPhotoDescription(BuildContext context, {String initial = ''}) async =>
    (await showDialog<String>(
      context: context,
      builder: (_) => _PhotoDescriptionDialog(initial: initial),
    ))
        ?.trim();

class _PhotoDescriptionDialog extends StatefulWidget {
  final String initial;
  const _PhotoDescriptionDialog({required this.initial});

  @override
  State<_PhotoDescriptionDialog> createState() => _PhotoDescriptionDialogState();
}

class _PhotoDescriptionDialogState extends State<_PhotoDescriptionDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(l10n.photoDescribeTitle, style: TextStyle(color: AppTheme.text)),
      content: TextField(
        key: const Key('chart_photo_alt_field'),
        controller: _ctrl,
        autofocus: true,
        maxLength: 300,
        maxLines: 3,
        minLines: 1,
        style: TextStyle(color: AppTheme.text),
        decoration: InputDecoration(labelText: l10n.photoDescribeLabel, hintText: l10n.photoDescribeHint),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.actionCancel, style: TextStyle(color: AppTheme.textMuted)),
        ),
        ElevatedButton(
          key: const Key('chart_photo_alt_save'),
          onPressed: () => Navigator.pop(context, _ctrl.text),
          child: Text(l10n.actionSave),
        ),
      ],
    );
  }
}

/// Add / change / describe / remove a chart's photo. [onChanged] gets the updated
/// case, also when a removal is undone; check `mounted` in it.
Future<void> showChartPhotoActions(
  BuildContext context, {
  required String caseId,
  required Map<String, dynamic> chart,
  required ValueChanged<Map<String, dynamic>> onChanged,
}) async {
  final l10n = l10nOf(context);
  final chartId = (chart['id'] as String?) ?? '';
  final label = (chart['label'] as String?) ?? '';
  final ref = ChartPhotoRef.of(chart);
  if (chartId.isEmpty || !ParabolaBridge.isAvailable) return;

  var choice = 'change';
  if (ref != null) {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (key, icon, text) in [
            ('change', PIcons.photo_camera_outlined, l10n.photoChange),
            ('describe', PIcons.edit_outlined, l10n.photoEditDescription),
            ('remove', PIcons.delete_outline_rounded, l10n.photoRemove),
          ])
            ListTile(
              key: Key('chart_photo_action_$key'),
              leading: Icon(icon, color: key == 'remove' ? AppTheme.error : AppTheme.primary),
              title: Text(text, style: TextStyle(color: AppTheme.text)),
              onTap: () => Navigator.pop(ctx, key),
            ),
        ]),
      ),
    );
    if (picked == null) return;
    choice = picked;
  }
  if (!context.mounted) return;

  Map<String, dynamic>? updated;
  String announce;
  try {
    switch (choice) {
      case 'remove':
        updated = ParabolaBridge().setChartPhoto(caseId: caseId, chartId: chartId);
        announce = l10n.photoRemoved;
      case 'describe':
        final alt = await promptChartPhotoDescription(context, initial: ref!.altText);
        if (alt == null) return;
        updated = ParabolaBridge()
            .setChartPhoto(caseId: caseId, chartId: chartId, mediaId: ref.mediaId, altText: alt);
        announce = l10n.photoDescriptionUpdated;
      default:
        final files = await ParabolaPlatformService.instance
            .pickMediaFiles(allowMultiple: false, mimeTypes: const ['image/*']);
        if (files.isEmpty || !context.mounted) return;
        final f = files.first;
        try {
          // Ask right away: blind users depend on the description.
          final alt = await promptChartPhotoDescription(context, initial: ref?.altText ?? '');
          if (alt == null) return;
          updated = ParabolaBridge().importChartPhoto(
              caseId: caseId, chartId: chartId, sourcePath: f.path, displayName: f.name, altText: alt);
        } finally {
          await ParabolaPlatformService.instance.safeDeleteTempFile(f);
        }
        announce = l10n.photoAddedFor(label);
    }
  } catch (e) {
    if (context.mounted) {
      final msg = l10n.photoFailed(_errText(e));
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
      announceForAccessibility(context, msg);
    }
    return;
  }
  if (updated != null) onChanged(updated);
  if (!context.mounted) return;
  if (choice != 'remove') return announceForAccessibility(context, announce);
  showUndoToast(context, announce, () {
    final back = ParabolaBridge().setChartPhoto(
        caseId: caseId, chartId: chartId, mediaId: ref!.mediaId, altText: ref.altText);
    if (back != null) onChanged(back);
  });
}
