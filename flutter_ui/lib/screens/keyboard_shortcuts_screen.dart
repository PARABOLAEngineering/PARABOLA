import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/astro_semantics.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/keymap.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../design_tokens.dart';

/// Every keyboard shortcut, rebindable, with export and import.
class KeyboardShortcutsScreen extends StatelessWidget {
  const KeyboardShortcutsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final km = KeymapController.instance;
    final l10n = l10nOf(context);
    return Scaffold(
      key: const Key('keyboard_shortcuts_screen'),
      appBar: AppBar(
        title: Text(l10n.setKeysTitle),
        actions: [
          IconButton(
            key: const Key('keymap_export'),
            tooltip: l10n.setKeysExportTooltip,
            icon: const Icon(PIcons.ios_share_rounded),
            onPressed: () => _export(context),
          ),
          IconButton(
            key: const Key('keymap_import'),
            tooltip: l10n.setKeysImportTooltip,
            icon: const Icon(PIcons.file_download_outlined),
            onPressed: () => _import(context),
          ),
          PopupMenuButton<String>(
            tooltip: l10n.setMoreTooltip,
            onSelected: (v) {
              if (v == 'reset') _say(context, km.resetAll() ?? l10n.setKeysResetAllDone);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'reset', child: Text(l10n.setKeysResetAll)),
            ],
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: km,
        builder: (context, _) {
          final groups = <String, List<KeyAction>>{};
          for (final a in kKeyActions) {
            groups
                .putIfAbsent('${a.scope == KeyScope.chart ? l10n.setKeysChartGroupPrefix : ''}${a.group}', () => [])
                .add(a);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(
                l10n.setKeysIntro,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
              ),
              for (final g in groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 4),
                  child: Semantics(
                    header: true,
                    child: Text(g.key.toUpperCase(),
                        style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                  ),
                ),
                for (final a in g.value) _ActionRow(action: a),
              ],
            ],
          );
        },
      ),
    );
  }

  static void _say(BuildContext context, String text) {
    announceForAccessibility(context, text);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _export(BuildContext context) async {
    final json = KeymapController.instance.exportJson();
    await Clipboard.setData(ClipboardData(text: json));
    var shared = false;
    if (!Platform.isLinux) {
      try {
        final f = File('${Directory.systemTemp.path}/parabola-keymap.json');
        await f.writeAsString(json);
        shared = await ParabolaPlatformService.instance
            .shareFile(f.path, mimeType: 'application/json', title: 'PARABOLA keyboard shortcuts');
      } catch (_) {}
    }
    if (context.mounted) {
      final l10n = l10nOf(context);
      _say(context, shared ? l10n.setKeysExportedShared : l10n.setKeysExportedClipboard);
    }
  }

  Future<void> _import(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('keymap_import_file'),
            leading: const Icon(PIcons.folder_open_rounded),
            title: Text(l10nOf(ctx).setKeysFromFile),
            onTap: () => Navigator.pop(ctx, 'file'),
          ),
          ListTile(
            key: const Key('keymap_import_clipboard'),
            leading: const Icon(PIcons.content_paste_rounded),
            title: Text(l10nOf(ctx).setKeysFromClipboard),
            onTap: () => Navigator.pop(ctx, 'clipboard'),
          ),
        ]),
      ),
    );
    String? raw;
    if (choice == 'clipboard') {
      raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } else if (choice == 'file') {
      final files = await ParabolaPlatformService.instance
          .pickMediaFiles(allowMultiple: false, mimeTypes: const ['application/json']);
      if (files.isNotEmpty) raw = await File(files.first.path).readAsString();
    }
    if (raw == null || !context.mounted) return;
    final err = KeymapController.instance.importJson(raw);
    _say(context, err ?? l10nOf(context).setKeysImported);
  }
}

class _ActionRow extends StatelessWidget {
  final KeyAction action;
  const _ActionRow({required this.action});

  @override
  Widget build(BuildContext context) {
    final km = KeymapController.instance;
    final keys = km.bindingsFor(action.id);
    final l10n = l10nOf(context);
    final spoken = keys.isEmpty ? l10n.setKeysNoShortcut : keys.map(KeyBinding.describe).join(l10n.setKeysOrSeparator);
    return Semantics(
      container: true,
      label: '${action.label}: $spoken',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
            child: ExcludeSemantics(
              child: Text(action.label,
                  style: TextStyle(
                      color: AppTheme.text,
                      fontWeight: km.isCustomised(action.id) ? FontWeight.w700 : FontWeight.w400)),
            ),
          ),
          Expanded(
            flex: 2,
            child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
            for (final k in keys)
              InputChip(
                key: Key('keymap_chip_${action.id}_$k'),
                label: Text(KeyBinding.describe(k)),
                visualDensity: AppDensity.compact,
                deleteButtonTooltipMessage: l10n.setKeysRemoveTooltip(KeyBinding.describe(k)),
                onDeleted: () => km.setBindings(action.id, [...keys]..remove(k)),
              ),
            IconButton(
              key: Key('keymap_add_${action.id}'),
              tooltip: l10n.setKeysAddTooltip(action.label),
              icon: const Icon(PIcons.add, size: 18),
              onPressed: () => _record(context),
            ),
            if (km.isCustomised(action.id))
              IconButton(
                key: Key('keymap_reset_${action.id}'),
                tooltip: l10n.setKeysResetActionTooltip(action.label),
                icon: const Icon(PIcons.replay_rounded, size: 18),
                onPressed: () => km.resetAction(action.id),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _record(BuildContext context) async {
    final km = KeymapController.instance;
    final binding = await showDialog<String>(
      context: context,
      builder: (ctx) => _RecordDialog(action: action),
    );
    if (binding == null || !context.mounted) return;
    final clash = km.conflicts(action.id, binding);
    if (clash.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10nOf(ctx).setKeysInUseTitle),
          content: Text(l10nOf(ctx).setKeysInUseBody(
              KeyBinding.describe(binding), clash.map((c) => c.label).join(', '))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10nOf(ctx).actionCancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10nOf(ctx).setKeysUseIt)),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
    }
    final err = km.setBindings(action.id, [...km.bindingsFor(action.id), binding]);
    if (context.mounted) {
      KeyboardShortcutsScreen._say(
          context, err ?? l10nOf(context).setKeysAdded(action.label, KeyBinding.describe(binding)));
    }
  }
}

/// Captures the next key combination.
class _RecordDialog extends StatefulWidget {
  final KeyAction action;
  const _RecordDialog({required this.action});

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  String? _got;

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent) return KeyEventResult.handled;
          final b = KeyBinding.fromEvent(e, HardwareKeyboard.instance);
          if (b != null) {
            setState(() => _got = b);
            announceForAccessibility(context, KeyBinding.describe(b));
          }
          return KeyEventResult.handled;
        },
        child: AlertDialog(
          key: const Key('keymap_record_dialog'),
          title: Text(l10nOf(context).setKeysRecordTitle(widget.action.label)),
          content: Semantics(
            liveRegion: true,
            child: Text(
              _got == null ? l10nOf(context).setKeysPressNow : KeyBinding.describe(_got!),
              key: const Key('keymap_record_value'),
              style: TextStyle(color: AppTheme.text, fontSize: _got == null ? 14 : 24, fontWeight: FontWeight.w700),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10nOf(context).actionCancel)),
            FilledButton(
              key: const Key('keymap_record_save'),
              onPressed: _got == null ? null : () => Navigator.pop(context, _got),
              child: Text(l10nOf(context).actionSave),
            ),
          ],
        ),
      );
}
