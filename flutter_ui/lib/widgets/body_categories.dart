// Body categories (src/body_categories.rs): built-in families and the user's
// own groups, used to show, hide or isolate bodies in a selection. All
// changes go through intents, so scripts can do everything this UI does.

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../theme.dart';
import '../l10n/parabola_l10n.dart';
import 'app_feedback.dart';

class BodyCategory {
  final String id;
  final String name;
  final bool custom;
  final List<int> bodyIds;
  const BodyCategory(this.id, this.name, this.custom, this.bodyIds);

  factory BodyCategory.fromJson(Map m) => BodyCategory(
        m['id'] as String,
        m['name'] as String,
        m['custom'] == true,
        [for (final v in (m['body_ids'] as List? ?? const [])) (v as num).toInt()],
      );
}

dynamic _field(dynamic res, String variant, String key) {
  final v = res is Map ? res[variant] : null;
  return v is Map ? v[key] : null;
}

String? _error(dynamic res) =>
    res is Map && res['Error'] is Map ? res['Error']['reason'] as String? : null;

/// Built-in and custom categories; `extra` puts those midpoints and
/// asteroids into the built-in families too.
List<BodyCategory> loadBodyCategories(Iterable<int> extra) {
  final res = ParabolaBridge().dispatchIntent({
    'ListBodyCategories': {'body_ids': extra.toList()}
  });
  final list = _field(res, 'BodyCategories', 'categories');
  return [for (final c in (list as List? ?? const [])) BodyCategory.fromJson(c as Map)];
}

/// The selection after applying a category: 'only', 'add', 'remove' or 'toggle'.
List<int>? applyBodyCategory(String id, String mode, Iterable<int> selection) {
  final res = ParabolaBridge().dispatchIntent({
    'ApplyBodyCategory': {'id': id, 'mode': mode, 'body_ids': selection.toList()}
  });
  final ids = _field(res, 'BodySelection', 'body_ids');
  return ids is List ? [for (final v in ids) (v as num).toInt()] : null;
}

/// Creates (no [id]) or edits a custom category; returns an error message or null.
String? saveBodyCategory({
  String? id,
  String? name,
  List<int>? bodyIds,
  List<int> add = const [],
  List<int> remove = const [],
}) =>
    _error(ParabolaBridge().dispatchIntent({
      'SaveBodyCategory': {
        if (id != null) 'id': id,
        if (name != null) 'name': name,
        if (bodyIds != null) 'body_ids': bodyIds,
        'add': add,
        'remove': remove,
      }
    }));

String? deleteBodyCategory(String id) =>
    _error(ParabolaBridge().dispatchIntent({
      'DeleteBodyCategory': {'id': id}
    }));

Future<String?> _askName(BuildContext context, String title, [String initial = '']) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('body_category_name'),
        controller: ctl,
        autofocus: true,
        maxLength: 48,
        decoration: const InputDecoration(hintText: 'e.g. Fate points'),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Save')),
      ],
    ),
  );
}

void _snack(BuildContext context, String msg) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));

/// One chip per category. Tap shows or hides the whole category; long-press
/// offers "Show only these" (exclusive view) and, for custom categories,
/// rename, update and delete. Hidden bodies come back by tapping a category
/// again or selecting them one by one.
class BodyCategoryBar extends StatelessWidget {
  final List<BodyCategory> categories;
  final Set<int> selection;
  final ValueChanged<Set<int>> onSelection;

  /// Called after a custom category was created, edited or deleted.
  final VoidCallback onCategoriesChanged;

  const BodyCategoryBar({
    super.key,
    required this.categories,
    required this.selection,
    required this.onSelection,
    required this.onCategoriesChanged,
  });

  void _apply(BuildContext context, BodyCategory c, String mode) {
    final next = applyBodyCategory(c.id, mode, selection);
    if (next == null) return;
    if (next.isEmpty) {
      _snack(context, 'A chart needs at least one body.');
      return;
    }
    onSelection(next.toSet());
  }

  Future<void> _menu(BuildContext context, BodyCategory c) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${c.bodyIds.length} bodies'),
          ),
          ListTile(
            key: const Key('body_category_only'),
            leading: const Icon(PIcons.visibility_rounded),
            title: const Text('Show only these'),
            subtitle: const Text('Hides everything else; add bodies back any time'),
            onTap: () => Navigator.pop(ctx, 'only'),
          ),
          ListTile(
            leading: const Icon(PIcons.add),
            title: const Text('Show all'),
            onTap: () => Navigator.pop(ctx, 'add'),
          ),
          ListTile(
            leading: const Icon(PIcons.visibility_off_rounded),
            title: const Text('Hide all'),
            onTap: () => Navigator.pop(ctx, 'remove'),
          ),
          if (c.custom) ...[
            const Divider(),
            ListTile(
              leading: const Icon(PIcons.edit_outlined),
              title: const Text('Rename'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(PIcons.refresh),
              title: const Text('Set to the current selection'),
              onTap: () => Navigator.pop(ctx, 'replace'),
            ),
            ListTile(
              leading: const Icon(PIcons.delete_outline),
              title: const Text('Delete category'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ]),
      ),
    );
    if (action == null || !context.mounted) return;
    String? err;
    switch (action) {
      case 'rename':
        final name = await _askName(context, 'Rename category', c.name);
        if (name == null || name.trim().isEmpty) return;
        err = saveBodyCategory(id: c.id, name: name);
      case 'replace':
        err = saveBodyCategory(id: c.id, bodyIds: selection.toList());
      case 'delete':
        err = deleteBodyCategory(c.id);
      default:
        _apply(context, c, action);
        return;
    }
    if (!context.mounted) return;
    if (err != null) _snack(context, err);
    onCategoriesChanged();
    if (action == 'delete' && err == null) {
      showUndoToast(context, l10nOf(context).shellRemovedNamed(c.name), () {
        final failed = saveBodyCategory(name: c.name, bodyIds: c.bodyIds);
        if (failed != null) throw StateError(failed);
        if (context.mounted) onCategoriesChanged();
      });
    }
  }

  Future<void> _create(BuildContext context) async {
    final name = await _askName(context, 'New category from the current selection');
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    final err = saveBodyCategory(name: name, bodyIds: selection.toList());
    if (err != null) _snack(context, err);
    onCategoriesChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final c in categories)
          GestureDetector(
            onLongPress: () => _menu(context, c),
            child: FilterChip(
              key: Key('body_category_${c.id}'),
              label: Text(
                '${c.name} ${c.bodyIds.where(selection.contains).length}/${c.bodyIds.length}',
                style: const TextStyle(fontSize: 11),
              ),
              avatar: c.custom ? const Icon(PIcons.label_outline_rounded, size: 14) : null,
              // No tooltip: it would swallow the long-press.
              selected: c.bodyIds.isNotEmpty && c.bodyIds.every(selection.contains),
              selectedColor: AppTheme.primary.withValues(alpha: 0.35),
              onSelected: (_) => _apply(context, c, 'toggle'),
            ),
          ),
        ActionChip(
          key: const Key('body_category_new'),
          avatar: const Icon(PIcons.add, size: 16),
          label: const Text('New category', style: TextStyle(fontSize: 11)),
          onPressed: () => _create(context),
        ),
      ],
    );
  }
}

/// Sorts one body into or out of custom categories (long-press on a body chip).
Future<void> showBodyCategoryMembership(
  BuildContext context,
  int bodyId,
  String bodyName,
  VoidCallback onChanged,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
      final customs = loadBodyCategories([bodyId]).where((c) => c.custom).toList();
      return SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text('Sort $bodyName into…',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          for (final c in customs)
            CheckboxListTile(
              key: Key('body_membership_${c.id}'),
              title: Text(c.name),
              value: c.bodyIds.contains(bodyId),
              onChanged: (on) {
                saveBodyCategory(
                    id: c.id,
                    add: on == true ? [bodyId] : const [],
                    remove: on == true ? const [] : [bodyId]);
                setSheet(() {});
                onChanged();
              },
            ),
          ListTile(
            leading: const Icon(PIcons.add),
            title: const Text('New category with this body'),
            onTap: () async {
              final name = await _askName(ctx, 'New category');
              if (name == null || name.trim().isEmpty) return;
              saveBodyCategory(name: name, bodyIds: [bodyId]);
              setSheet(() {});
              onChanged();
            },
          ),
        ]),
      );
    }),
  );
}

/// A body picker for any feature: the category bar over every point,
/// grouped by family. Returns the chosen IDs, or null when dismissed.
/// [maxCount] caps the selection (e.g. widget slots).
Future<Set<int>?> showBodySelectionSheet(
  BuildContext context, {
  required Iterable<int> initial,
  String title = 'Choose bodies',
  int? maxCount,
  bool allowEmpty = false,
}) {
  var selection = initial.toSet();
  final seen = {...selection};
  var cats = loadBodyCategories(seen);
  final bridge = ParabolaBridge();
  return showModalBottomSheet<Set<int>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
      void select(Set<int> next) => setSheet(() {
            selection = next;
            seen.addAll(next);
          });
      final over = maxCount != null && selection.length > maxCount;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Row(children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              FilledButton(
                key: const Key('body_selection_done'),
                onPressed: over || (!allowEmpty && selection.isEmpty)
                    ? null
                    : () => Navigator.pop(ctx, selection),
                child: Text(maxCount == null
                    ? 'Done'
                    : 'Done (${selection.length}/$maxCount)'),
              ),
            ]),
            const SizedBox(height: 10),
            BodyCategoryBar(
              categories: cats,
              selection: selection,
              onSelection: select,
              onCategoriesChanged: () =>
                  setSheet(() => cats = loadBodyCategories(seen)),
            ),
            for (final cat in cats.where((c) => !c.custom)) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 6),
                child: Text(cat.name.toUpperCase(),
                    style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8)),
              ),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final id in cat.bodyIds)
                  GestureDetector(
                    onLongPress: () => showBodyCategoryMembership(
                        ctx,
                        id,
                        bridge.bodyName(id),
                        () => setSheet(() => cats = loadBodyCategories(seen))),
                    child: FilterChip(
                      key: Key('body_select_$id'),
                      label: Text(bridge.bodyName(id),
                          style: const TextStyle(fontSize: 11)),
                      selected: selection.contains(id),
                      onSelected: (on) => select(on
                          ? {...selection, id}
                          : ({...selection}..remove(id))),
                    ),
                  ),
              ]),
            ],
          ],
        ),
      );
    }),
  );
}
