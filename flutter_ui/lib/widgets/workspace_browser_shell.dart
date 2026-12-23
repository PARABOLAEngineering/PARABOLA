import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/platform_service.dart';
import '../services/user_location_service.dart';
import '../services/workspace_tab_manager.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

/// Top-level browser-like workspace chrome hosting 1..N live persistent
/// tab [Navigator]s, an optional side-by-side Split View with draggable sash,
/// time-sync controls, biwheel comparison launcher, and desktop pop-out windows.
class ParabolaWorkspaceShell extends StatefulWidget {
  final Route<dynamic>? Function(RouteSettings settings) onGenerateRoute;

  const ParabolaWorkspaceShell({
    super.key,
    required this.onGenerateRoute,
  });

  @override
  State<ParabolaWorkspaceShell> createState() => _ParabolaWorkspaceShellState();
}

class _ParabolaWorkspaceShellState extends State<ParabolaWorkspaceShell> {
  final WorkspaceTabManager _mgr = WorkspaceTabManager.instance;
  final FocusNode _shortcutFocusNode = FocusNode(debugLabel: 'ws_shortcuts');

  @override
  void initState() {
    super.initState();
    _mgr.ensureInitialized(
      startupSpec: ParabolaPlatformService.instance.startupWindowSpec,
    );
    _mgr.addListener(_onStateChanged);
    AppThemeController.instance.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _mgr.removeListener(_onStateChanged);
    AppThemeController.instance.removeListener(_onStateChanged);
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Color? _parseHexColor(String? hex) {
    if (hex == null || hex.trim().isEmpty) return null;
    return ParabolaThemePalette.parseHex(hex, AppTheme.primary);
  }

  IconData _iconForTab(WorkspaceTab tab) {
    switch (tab.kind) {
      case 'home':
        return PIcons.auto_awesome_mosaic_rounded;
      case 'biwheel':
        return PIcons.donut_large_rounded;
      case 'chart':
        return PIcons.track_changes_rounded;
      case 'case':
        return PIcons.folder_special_rounded;
      case 'planetarium':
        return PIcons.public_rounded;
      case 'timeline':
        return PIcons.linear_scale_rounded;
      case 'patterns':
        return PIcons.manage_search_rounded;
      case 'knowledge':
        return PIcons.menu_book_rounded;
      case 'sidereal':
        return PIcons.auto_awesome_rounded;
      case 'import':
        return PIcons.upload_file_rounded;
      case 'new_tab':
        return PIcons.add_circle_outline_rounded;
      default:
        return PIcons.tab_rounded;
    }
  }

  AppLocalizations get _l10n => l10nOf(context);
  String _title(WorkspaceTab t) => WorkspaceTabManager.displayTitle(_l10n, t.title);

  Future<void> _showGroupPickerDialog(WorkspaceTab tab) async {
    final l10n = _l10n;
    final ctrl = TextEditingController(text: tab.groupLabel ?? '');
    String selectedColor =
        tab.groupColorHex ?? WorkspaceTabManager.kGroupColorPalette.first;

    final result = await showDialog<(String?, String?)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(l10n.shellAssignTabGroupTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: ctrl,
                decoration: InputDecoration(
                  labelText: l10n.shellGroupNameLabel,
                  hintText: l10n.shellGroupNameHint,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: WorkspaceTabManager.kGroupColorPalette.map((hex) {
                  final color = ParabolaThemePalette.parseHex(hex, AppTheme.primary);
                  final isSel = hex == selectedColor;
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setModalState(() => selectedColor = hex),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSel ? AppTheme.text : Colors.transparent,
                          width: 2.2,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, ('', null)),
              child: Text(l10n.shellClearGroup),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.actionCancel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, (ctrl.text, selectedColor)),
              child: Text(l10n.shellApply),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (result != null && mounted) {
      _mgr.setTabGroup(
        tab.id,
        groupLabel: result.$1,
        groupColorHex: result.$2,
      );
    }
  }

  Future<void> _showBiwheelComparePicker(WorkspaceTab sourceTab) async {
    final others = _mgr.tabs
        .where((t) => t.id != sourceTab.id && (t.isChartLike || t.route == '/'))
        .toList();
    if (others.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_l10n.shellBiwheelNeedsAnotherTab),
          ),
        );
      }
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _l10n.shellCompareWith(_title(sourceTab)),
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: others.length,
                  itemBuilder: (_, i) {
                    final target = others[i];
                    return ListTile(
                      leading: Icon(PIcons.donut_large_rounded,
                          color: AppTheme.secondary),
                      title: Text(_title(target), overflow: TextOverflow.ellipsis),
                      subtitle: Text(target.route,
                          style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                      onTap: () {
                        Navigator.pop(ctx);
                        _mgr.compareTabsInBiwheel(sourceTab.id, target.id);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ctxSheetTile(
    BuildContext ctx, {
    Key? key,
    required IconData icon,
    Color? iconColor,
    required String label,
    String? subtitle,
    Color? textColor,
    required VoidCallback onTap,
  }) =>
      ListTile(
        key: key,
        dense: true,
        leading: Icon(icon, color: iconColor),
        title: Text(
          label,
          style: textColor == null ? null : TextStyle(color: textColor),
        ),
        subtitle: subtitle == null
            ? null
            : Text(subtitle,
                style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
        onTap: () {
          Navigator.pop(ctx);
          onTap();
        },
      );

  Widget _compactBarIcon({
    Key? key,
    required String tooltip,
    required Widget icon,
    required VoidCallback onPressed,
    bool mini = false,
  }) =>
      IconButton(
        key: key,
        tooltip: tooltip,
        visualDensity: AppDensity.compact,
        constraints: BoxConstraints(
          minWidth: mini ? 26 : 30,
          minHeight: mini ? 26 : 34,
        ),
        padding: mini ? EdgeInsets.zero : const EdgeInsets.all(4),
        icon: icon,
        onPressed: onPressed,
      );

  Future<void> _showTabContextSheet(WorkspaceTab tab, int index) async {
    final canPopOut = ParabolaPlatformService.instance.supportsMultiWindow &&
        AppThemeController.instance.multiWindowEnabled;
    final canCompare =
        tab.isChartLike && _mgr.tabs.any((t) => t.id != tab.id && t.isChartLike);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    Icon(_iconForTab(tab), color: AppTheme.primary, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _title(tab),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (tab.groupLabel != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: (_parseHexColor(tab.groupColorHex) ??
                                  AppTheme.primary)
                              .withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          tab.groupLabel!,
                          style: TextStyle(
                            color: _parseHexColor(tab.groupColorHex) ??
                                AppTheme.primaryText,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(),
              _ctxSheetTile(
                ctx,
                key: const Key('ws_ctx_duplicate'),
                icon: PIcons.control_point_duplicate_rounded,
                iconColor: AppTheme.primary,
                label: _l10n.shellDuplicateTab,
                onTap: () => _mgr.duplicateTab(tab.id),
              ),
              _ctxSheetTile(
                ctx,
                key: const Key('ws_ctx_pin'),
                icon: tab.pinned ? PIcons.push_pin : PIcons.push_pin_outlined,
                iconColor: AppTheme.secondary,
                label: tab.pinned ? _l10n.shellUnpinTab : _l10n.shellPinTab,
                onTap: () => _mgr.togglePinTab(tab.id),
              ),
              _ctxSheetTile(
                ctx,
                key: const Key('ws_ctx_group'),
                icon: PIcons.label_outline_rounded,
                iconColor: AppTheme.gold,
                label: _l10n.shellEditTabGroup,
                onTap: () => _showGroupPickerDialog(tab),
              ),
              if (tab.isChartLike)
                _ctxSheetTile(
                  ctx,
                  key: const Key('ws_ctx_link_time'),
                  icon: tab.linkedTime
                      ? PIcons.link_rounded
                      : PIcons.link_off_rounded,
                  iconColor:
                      tab.linkedTime ? AppTheme.success : AppTheme.textMuted,
                  label: tab.linkedTime
                      ? _l10n.shellUnlinkEpochSync
                      : _l10n.shellLinkEpochSync,
                  subtitle: _l10n.shellLinkEpochSyncHint,
                  onTap: () => _mgr.toggleTabLinkedTime(tab.id),
                ),
              _ctxSheetTile(
                ctx,
                key: const Key('ws_ctx_split'),
                icon: PIcons.vertical_split_rounded,
                iconColor: AppTheme.secondary,
                label: _l10n.shellOpenInSplitView,
                onTap: () {
                  if (index == _mgr.activeIndex) {
                    _mgr.toggleSplitView();
                  } else {
                    _mgr.setSecondarySplitIndex(index);
                  }
                },
              ),
              if (canCompare)
                _ctxSheetTile(
                  ctx,
                  key: const Key('ws_ctx_biwheel'),
                  icon: PIcons.donut_large_rounded,
                  iconColor: AppTheme.primary,
                  label: _l10n.shellCompareInBiwheel,
                  onTap: () => _showBiwheelComparePicker(tab),
                ),
              if (canPopOut)
                _ctxSheetTile(
                  ctx,
                  key: const Key('ws_ctx_popout'),
                  icon: PIcons.open_in_new_rounded,
                  iconColor: AppTheme.secondary,
                  label: _l10n.shellPopOutWindow,
                  onTap: () => _mgr.popOutTabToNewWindow(tab.id),
                ),
              if (index > 0 || index < _mgr.tabs.length - 1)
                _ctxSheetTile(
                  ctx,
                  icon: PIcons.swap_horiz_rounded,
                  iconColor: AppTheme.textMuted,
                  label: index > 0 ? _l10n.shellMoveTabLeft : _l10n.shellMoveTabRight,
                  onTap: () => _mgr.moveTab(
                    index,
                    index > 0 ? index - 1 : index + 1,
                  ),
                ),
              const Divider(),
              _ctxSheetTile(
                ctx,
                key: const Key('ws_ctx_close'),
                icon: PIcons.close_rounded,
                iconColor: AppTheme.error,
                label: _l10n.shellCloseTab,
                textColor: AppTheme.error,
                onTap: () => _mgr.closeTab(tab.id, force: true),
              ),
              if (_mgr.tabs.length > 1)
                _ctxSheetTile(
                  ctx,
                  key: const Key('ws_ctx_close_others'),
                  icon: PIcons.clear_all_rounded,
                  iconColor: AppTheme.textMuted,
                  label: _l10n.shellCloseOtherTabs,
                  onTap: () => _mgr.closeOtherTabs(tab.id),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showTabOverviewSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.78,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(PIcons.tab_rounded, color: AppTheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _l10n.shellWorkspaceTabsCount(_mgr.tabs.length),
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _mgr.openNewStartTab();
                      },
                      icon: const Icon(PIcons.add_rounded, size: 17),
                      label: Text(_l10n.shellTabNewTab),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (int i = 0; i < _mgr.tabs.length; i++) ...[
                        Builder(builder: (_) {
                          final t = _mgr.tabs[i];
                          final selected = i == _mgr.activeIndex;
                          final groupCol = _parseHexColor(t.groupColorHex);
                          return ListTile(
                            dense: true,
                            selected: selected,
                            selectedTileColor:
                                AppTheme.primary.withValues(alpha: 0.12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            leading: Icon(
                              _iconForTab(t),
                              size: 19,
                              color: selected
                                  ? AppTheme.primary
                                  : (groupCol ?? AppTheme.textMuted),
                            ),
                            title: Row(
                              children: [
                                if (t.pinned) ...[
                                  Icon(PIcons.push_pin,
                                      size: 13, color: AppTheme.secondary),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    _title(t),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (t.groupLabel != null)
                                  Container(
                                    margin: const EdgeInsets.only(left: 6),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: (groupCol ?? AppTheme.primary)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      t.groupLabel!,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        color: groupCol ?? AppTheme.primaryText,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              t.route,
                              style: TextStyle(
                                  fontSize: 11, color: AppTheme.textMuted),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: _l10n.shellTabOptions,
                                  icon: const Icon(PIcons.more_horiz_rounded,
                                      size: 18),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _showTabContextSheet(t, i);
                                  },
                                ),
                                IconButton(
                                  tooltip: _l10n.shellCloseTabTooltip,
                                  icon: const Icon(PIcons.close_rounded, size: 17),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _mgr.closeTab(t.id, force: true);
                                  },
                                ),
                              ],
                            ),
                            onTap: () {
                              _mgr.setActiveIndex(i);
                              Navigator.pop(ctx);
                            },
                          );
                        }),
                      ],
                      if (_mgr.recentlyClosed.isNotEmpty) ...[
                        const Divider(),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Text(
                            _l10n.shellRecentlyClosedHeading,
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        for (final closed in _mgr.recentlyClosed.take(6))
                          ListTile(
                            dense: true,
                            leading: Icon(PIcons.history_rounded,
                                size: 18, color: AppTheme.textMuted),
                            title: Text(_title(closed),
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(closed.route,
                                style: TextStyle(
                                    fontSize: 11, color: AppTheme.textMuted)),
                            trailing: TextButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _mgr.openTab(
                                  route: closed.route,
                                  title: closed.title,
                                  kind: closed.kind,
                                  args: closed.args,
                                  forceNew: true,
                                );
                              },
                              child: Text(_l10n.shellReopen),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar(bool bottomPosition) {
    final tabs = _mgr.tabs;
    final activeIdx = _mgr.activeIndex;
    final splitIdx = _mgr.secondarySplitIndex;
    final canPopOut = ParabolaPlatformService.instance.supportsMultiWindow &&
        AppThemeController.instance.multiWindowEnabled;
    final glass = AppTheme.isGlassTheme;
    final hacker = AppTheme.isHackerTheme;
    final pillRadius = hacker ? AppTheme.cornerRadius.clamp(4.0, 14.0) : 14.0;
    final stripBg = AppTheme.isLiquidGlass
        ? AppTheme.appBarSurface.withValues(alpha: 0.68)
        : AppTheme.isHeavyFrosted
            ? AppTheme.appBarSurface.withValues(alpha: 0.76)
            : AppTheme.appBarSurface;
    final stripBorder = glass
        ? Colors.white.withValues(alpha: AppTheme.isLiquidGlass ? 0.24 : 0.78)
        : hacker
            ? AppTheme.primary.withValues(alpha: 0.42)
            : AppTheme.border;

    final tabStrip = SafeArea(
      top: !bottomPosition,
      bottom: bottomPosition,
      left: false,
      right: false,
      child: Container(
        key: const Key('workspace_tab_bar'),
        height: 44,
        decoration: BoxDecoration(
          color: stripBg,
          border: Border(
            top: bottomPosition
                ? BorderSide(color: stripBorder)
                : BorderSide.none,
            bottom: !bottomPosition
                ? BorderSide(color: stripBorder)
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                itemCount: tabs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, idx) {
                  final tab = tabs[idx];
                  final isActive = idx == activeIdx;
                  final isSplitPane = _mgr.splitViewEnabled && idx == splitIdx;
                  final groupColor = _parseHexColor(tab.groupColorHex);
                  final borderColor = isActive
                      ? AppTheme.primary
                      : isSplitPane
                          ? AppTheme.secondary
                          : (groupColor ?? AppTheme.border)
                              .withValues(alpha: groupColor != null ? 0.65 : 1);

                  return Material(
                    color: isActive
                        ? AppTheme.primary.withValues(alpha: 0.18)
                        : isSplitPane
                            ? AppTheme.secondary.withValues(alpha: 0.12)
                            : AppTheme.surface,
                    borderRadius: BorderRadius.circular(pillRadius),
                    child: InkWell(
                      key: Key('workspace_tab_${tab.id}'),
                      borderRadius: BorderRadius.circular(pillRadius),
                      onTap: () => _mgr.setActiveIndex(idx),
                      onLongPress: () => _showTabContextSheet(tab, idx),
                      onSecondaryTapDown: (_) =>
                          _showTabContextSheet(tab, idx),
                      child: Container(
                        padding: EdgeInsets.only(
                          left: 9,
                          right: tab.pinned ? 9 : 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(pillRadius),
                          border: Border.all(
                            color: borderColor,
                            width: isActive || isSplitPane ? 1.25 : 0.9,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (groupColor != null) ...[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: groupColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Icon(
                              _iconForTab(tab),
                              size: 14,
                              color: isActive
                                  ? AppTheme.primary
                                  : isSplitPane
                                      ? AppTheme.secondary
                                      : AppTheme.textMuted,
                            ),
                            if (tab.pinned) ...[
                              const SizedBox(width: 3),
                              Icon(PIcons.push_pin,
                                  size: 10.5, color: AppTheme.secondary),
                            ],
                            if (tab.linkedTime) ...[
                              const SizedBox(width: 3),
                              Icon(PIcons.link_rounded,
                                  size: 11.5, color: AppTheme.success),
                            ],
                            const SizedBox(width: 5),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: tab.pinned ? 82 : 136,
                              ),
                              child: Text(
                                _title(tab),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isActive
                                      ? AppTheme.primaryText
                                      : AppTheme.text,
                                  fontSize: 11.5,
                                  fontWeight: isActive
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (!tab.pinned) ...[
                              const SizedBox(width: 2),
                              InkWell(
                                key: Key('workspace_close_tab_${tab.id}'),
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _mgr.closeTab(tab.id, force: true),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    PIcons.close_rounded,
                                    size: 13,
                                    color: AppTheme.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            _compactBarIcon(
              key: const Key('workspace_new_tab_btn'),
              tooltip: _l10n.shellTabNewTab,
              icon: Icon(PIcons.add_rounded, color: AppTheme.text, size: 19),
              onPressed: _mgr.openNewStartTab,
            ),
            _compactBarIcon(
              key: const Key('workspace_split_view_btn'),
              tooltip: _l10n.shellToggleSplitView,
              icon: Icon(
                PIcons.vertical_split_rounded,
                color: _mgr.splitViewEnabled
                    ? AppTheme.secondary
                    : AppTheme.textMuted,
                size: 18,
              ),
              onPressed: _mgr.toggleSplitView,
            ),
            _compactBarIcon(
              key: const Key('workspace_tab_overview_btn'),
              tooltip: _l10n.shellAllTabsTooltip(tabs.length),
              onPressed: _showTabOverviewSheet,
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(PIcons.layers_rounded,
                      color: AppTheme.textMuted, size: 18),
                  Positioned(
                    right: -5,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 3.5, vertical: 0.5),
                      decoration: BoxDecoration(
                        color: AppTheme.primary,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        '${tabs.length}',
                        style: TextStyle(
                          color: AppTheme.onPrimary,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (canPopOut)
              _compactBarIcon(
                key: const Key('workspace_new_window_btn'),
                tooltip: _l10n.shellOpenNewWindow,
                icon: Icon(PIcons.open_in_new_rounded,
                    color: AppTheme.secondary, size: 17),
                onPressed: () {
                  ParabolaPlatformService.instance.openNewDesktopWindow(
                    route: '/new_tab',
                    title: _l10n.shellNewWindow,
                  );
                },
              ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
    if (!glass) return tabStrip;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: tabStrip,
      ),
    );
  }

  Widget _buildTabNavigator(WorkspaceTab tab) {
    return Navigator(
      key: tab.navigatorKey,
      initialRoute: tab.route,
      observers: [
        tab.heroController,
        _TabRouteSyncObserver(
          tabId: tab.id,
          onRouteActive: (routeName, argsMap) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _mgr.updateTabMetadata(
                tab.id,
                route: routeName,
                title: WorkspaceTabManager.inferTitleForRoute(routeName, argsMap),
                args: argsMap,
              );
            });
          },
        ),
      ],
      onGenerateInitialRoutes: (navState, initialRouteName) {
        final target = RouteSettings(
          name: initialRouteName,
          arguments: {
            if (tab.args != null) ...tab.args!,
            'workspaceTabId': tab.id,
          },
        );
        final generated = widget.onGenerateRoute(target);
        if (generated != null) return [generated];
        return [
          widget.onGenerateRoute(
            RouteSettings(name: '/', arguments: tab.args),
          )!,
        ];
      },
      onGenerateRoute: (settings) {
        final mergedArgs = settings.arguments is Map
            ? <String, dynamic>{
                ...(settings.arguments as Map).cast<String, dynamic>(),
                'workspaceTabId': tab.id,
              }
            : <String, dynamic>{'workspaceTabId': tab.id};
        return widget.onGenerateRoute(
          RouteSettings(
            name: settings.name,
            arguments: settings.name == '/chart_view' ||
                    settings.name == '/case_workspace' ||
                    settings.name == '/new_tab'
                ? mergedArgs
                : settings.arguments,
          ),
        );
      },
    );
  }

  Widget _buildSplitActionBanner(WorkspaceTab leftTab, WorkspaceTab rightTab) {
    final bothCharts = leftTab.isChartLike && rightTab.isChartLike;
    return Container(
      key: const Key('workspace_split_banner'),
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          Icon(PIcons.vertical_split_rounded,
              size: 14, color: AppTheme.secondary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _l10n.shellSplitBanner(_title(leftTab), _title(rightTab)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (bothCharts) ...[
            TextButton.icon(
              key: const Key('workspace_split_biwheel_btn'),
              onPressed: () =>
                  _mgr.compareTabsInBiwheel(leftTab.id, rightTab.id),
              style: TextButton.styleFrom(
                visualDensity: AppDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              icon: const Icon(PIcons.donut_large_rounded, size: 13),
              label: Text(_l10n.shellBiwheel, style: const TextStyle(fontSize: 11)),
            ),
            _compactBarIcon(
              key: const Key('workspace_split_link_time_btn'),
              tooltip: _l10n.shellSyncPanesTooltip,
              mini: true,
              icon: Icon(
                (leftTab.linkedTime && rightTab.linkedTime)
                    ? PIcons.link_rounded
                    : PIcons.link_off_rounded,
                size: 15,
                color: (leftTab.linkedTime && rightTab.linkedTime)
                    ? AppTheme.success
                    : AppTheme.textMuted,
              ),
              onPressed: () {
                final targetState = !(leftTab.linkedTime && rightTab.linkedTime);
                if (leftTab.linkedTime != targetState) {
                  _mgr.toggleTabLinkedTime(leftTab.id);
                }
                if (rightTab.linkedTime != targetState) {
                  _mgr.toggleTabLinkedTime(rightTab.id);
                }
              },
            ),
          ],
          _compactBarIcon(
            key: const Key('workspace_split_swap_btn'),
            tooltip: _l10n.shellSwapPanes,
            mini: true,
            icon: Icon(PIcons.swap_horiz_rounded, size: 16, color: AppTheme.text),
            onPressed: _mgr.swapSplitPanes,
          ),
          _compactBarIcon(
            key: const Key('workspace_split_close_btn'),
            tooltip: _l10n.shellExitSplitView,
            mini: true,
            icon: Icon(PIcons.close_rounded, size: 15, color: AppTheme.textMuted),
            onPressed: () => _mgr.toggleSplitView(),
          ),
        ],
      ),
    );
  }

  Widget _buildViewportArea() {
    final tabs = _mgr.tabs;
    final activeIdx = _mgr.activeIndex;
    final isSplit = _mgr.splitViewEnabled;
    final splitIdx = _mgr.secondarySplitIndex;

    return Column(
      children: [
        if (isSplit && splitIdx != null && splitIdx < tabs.length)
          _buildSplitActionBanner(tabs[activeIdx], tabs[splitIdx]),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalW = constraints.maxWidth;
              final totalH = constraints.maxHeight;
              final leftPaneW =
                  isSplit ? ((totalW - 8.0) * _mgr.splitRatio) : totalW;
              final rightPaneW =
                  isSplit ? math.max(80.0, totalW - 8.0 - leftPaneW) : 0.0;

              return Stack(
                children: [
                  for (int idx = 0; idx < tabs.length; idx++)
                    Builder(
                      key: ValueKey('ws_tab_slot_${tabs[idx].id}'),
                      builder: (_) {
                        final tab = tabs[idx];
                        final isPrimary = idx == activeIdx;
                        final isSecondary = isSplit && idx == splitIdx;
                        final visible = isPrimary || isSecondary;

                        final navChild = TickerMode(
                          enabled: visible,
                          child: Offstage(
                            offstage: !visible,
                            child: _buildTabNavigator(tab),
                          ),
                        );

                        if (!isSplit || !visible) {
                          return Positioned.fill(child: navChild);
                        }
                        if (isPrimary) {
                          return Positioned(
                            left: 0,
                            top: 0,
                            width: leftPaneW,
                            height: totalH,
                            child: navChild,
                          );
                        }
                        return Positioned(
                          left: leftPaneW + 8.0,
                          top: 0,
                          width: rightPaneW,
                          height: totalH,
                          child: navChild,
                        );
                      },
                    ),
                  if (isSplit)
                    Positioned(
                      left: leftPaneW,
                      top: 0,
                      width: 8.0,
                      height: totalH,
                      child: GestureDetector(
                        key: const Key('workspace_split_sash'),
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (d) {
                          if (totalW <= 8.0) return;
                          final nextRatio =
                              (leftPaneW + d.delta.dx) / (totalW - 8.0);
                          _mgr.setSplitRatio(nextRatio);
                        },
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: Container(
                            color: AppTheme.border.withValues(alpha: 0.45),
                            child: Center(
                              child: Container(
                                width: 3,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: AppTheme.secondary.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Map<ShortcutActivator, VoidCallback> _buildShortcuts() {
    final isMac = !kIsWeb && Platform.isMacOS;
    void openSlot(int slot) {
      if (slot < _mgr.tabs.length) {
        _mgr.setActiveIndex(slot);
      }
    }

    const digitKeys = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];

    return {
      SingleActivator(LogicalKeyboardKey.keyT,
          control: !isMac, meta: isMac): _mgr.openNewStartTab,
      SingleActivator(LogicalKeyboardKey.keyW,
          control: !isMac, meta: isMac): () {
        final cur = _mgr.activeTab;
        if (cur != null) _mgr.closeTab(cur.id, force: true);
      },
      SingleActivator(LogicalKeyboardKey.keyT,
          shift: true, control: !isMac, meta: isMac): _mgr.reopenLastClosedTab,
      SingleActivator(LogicalKeyboardKey.backslash,
          control: !isMac, meta: isMac): _mgr.toggleSplitView,
      SingleActivator(LogicalKeyboardKey.keyN,
          control: !isMac, meta: isMac): () {
        if (ParabolaPlatformService.instance.supportsMultiWindow &&
            AppThemeController.instance.multiWindowEnabled) {
          ParabolaPlatformService.instance.openNewDesktopWindow(
            route: '/new_tab',
            title: _l10n.shellNewWindow,
          );
        }
      },
      for (var i = 0; i < digitKeys.length; i++)
        SingleActivator(digitKeys[i], control: !isMac, meta: isMac): () =>
            openSlot(i),
    };
  }

  @override
  Widget build(BuildContext context) {
    final pos = AppThemeController.instance.workspacePreferences.tabBarPosition;
    final bottom = pos == 'bottom';

    return CallbackShortcuts(
      bindings: _buildShortcuts(),
      child: Focus(
        focusNode: _shortcutFocusNode,
        autofocus: true,
        skipTraversal: true, // holds the keys for the page; not a stop itself
        child: Scaffold(
          key: const Key('parabola_workspace_shell'),
          backgroundColor: AppTheme.background,
          body: Column(
            children: [
              if (!bottom) _buildTabBar(false),
              Expanded(child: _buildViewportArea()),
              if (bottom) _buildTabBar(true),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabRouteSyncObserver extends NavigatorObserver {
  final String tabId;
  final void Function(String routeName, Map<String, dynamic>? args) onRouteActive;

  _TabRouteSyncObserver({
    required this.tabId,
    required this.onRouteActive,
  });

  void _sync(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (name == null || name.isEmpty) return;
    final args = route?.settings.arguments;
    onRouteActive(
      name,
      args is Map ? args.cast<String, dynamic>() : null,
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) {
      _sync(route);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) {
      _sync(previousRoute);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) {
      _sync(newRoute);
    }
  }
}

/// Browser-style Start / New Tab landing screen (`route: '/new_tab'`)
/// with instant launch tiles for Charts, Cases, Planetarium, Timelines,
/// Mass Import, and one-tap Recently Closed / New Window actions.
class WorkspaceNewTabScreen extends StatelessWidget {
  const WorkspaceNewTabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final mgr = WorkspaceTabManager.instance;
    final l10n = l10nOf(context);
    final canPopOut = ParabolaPlatformService.instance.supportsMultiWindow &&
        AppThemeController.instance.multiWindowEnabled;

    final tiles = <({
      Key key,
      String title,
      String subtitle,
      IconData icon,
      Color color,
      VoidCallback onTap,
    })>[
      (
        key: const Key('new_tab_tile_live_sky'),
        title: l10n.shellNewTabLiveSky,
        subtitle: l10n.shellNewTabLiveSkySub,
        icon: PIcons.track_changes_rounded,
        color: AppTheme.secondary,
        onTap: () {
          final jdNow = nowUtcJd();
          final loc = UserLocationService.instance.currentLocation;
          Navigator.pushReplacementNamed(
            context,
            '/chart_view',
            arguments: {
              'label': loc.isFallback
                  ? 'LIVE SKY (UTC)'
                  : 'HERE & NOW — ${loc.locationName}',
              'date': formatJdUtc(jdNow),
              'location': loc.locationName,
              'timezone': loc.timezone,
              'hasLocation': true,
              'locationKnown': true,
              'type': 'event',
              'isLiveSky': true,
              'chartData': {
                'jdUt': jdNow,
                'lat': loc.lat,
                'lon': loc.lon,
                'timezone': loc.timezone,
              },
            },
          );
        },
      ),
      (
        key: const Key('new_tab_tile_create_case'),
        title: l10n.shellNewTabCastChart,
        subtitle: l10n.shellNewTabCastChartSub,
        icon: PIcons.add_circle_outline_rounded,
        color: AppTheme.primary,
        onTap: () => Navigator.pushReplacementNamed(context, '/create_case'),
      ),
      (
        key: const Key('new_tab_tile_cases'),
        title: l10n.shellNewTabCasesVault,
        subtitle: l10n.shellNewTabCasesVaultSub,
        icon: PIcons.auto_awesome_mosaic_rounded,
        color: AppTheme.gold,
        onTap: () => Navigator.pushReplacementNamed(context, '/'),
      ),
      (
        key: const Key('new_tab_tile_planetarium'),
        title: l10n.shellNewTabPlanetarium,
        subtitle: l10n.shellNewTabPlanetariumSub,
        icon: PIcons.public_rounded,
        color: AppTheme.success,
        onTap: () {
          final loc = UserLocationService.instance.currentLocation;
          Navigator.pushReplacementNamed(
            context,
            '/planetarium',
            arguments: {
              'jdUt': nowUtcJd(),
              'lat': loc.lat,
              'lon': loc.lon,
              'locationName': loc.locationName,
              'timezone': loc.timezone,
              'label': loc.isFallback
                  ? 'LIVE SKY'
                  : 'HERE & NOW — ${loc.locationName}',
            },
          );
        },
      ),
      (
        key: const Key('new_tab_tile_timeline'),
        title: l10n.shellNewTabTimeline,
        subtitle: l10n.shellNewTabTimelineSub,
        icon: PIcons.linear_scale_rounded,
        color: AppTheme.primary,
        onTap: () => Navigator.pushReplacementNamed(context, '/timeline'),
      ),
      (
        key: const Key('new_tab_tile_sky_calendar'),
        title: l10n.shellTabSkyCalendar,
        subtitle: l10n.shellNewTabSkyCalendarSub,
        icon: PIcons.calendar_month_rounded,
        color: AppTheme.gold,
        onTap: () => Navigator.pushReplacementNamed(context, '/sky_calendar'),
      ),
      (
        key: const Key('new_tab_tile_stargazing'),
        title: l10n.stargazeTitle,
        subtitle: l10n.stargazeToolSub,
        icon: PIcons.nights_stay_rounded,
        color: AppTheme.secondary,
        onTap: () => Navigator.pushReplacementNamed(context, '/stargazing'),
      ),
      (
        key: const Key('new_tab_tile_patterns'),
        title: l10n.shellTabPatternSearch,
        subtitle: l10n.shellNewTabPatternsSub,
        icon: PIcons.manage_search_rounded,
        color: AppTheme.secondary,
        onTap: () => Navigator.pushReplacementNamed(context, '/pattern_search'),
      ),
      (
        key: const Key('new_tab_tile_mass_import'),
        title: l10n.shellTabMassImport,
        subtitle: l10n.shellNewTabMassImportSub,
        icon: PIcons.upload_file_rounded,
        color: AppTheme.warning,
        onTap: () => Navigator.pushReplacementNamed(context, '/mass_import'),
      ),
      (
        key: const Key('new_tab_tile_knowledgebase'),
        title: l10n.navKnowledgebase,
        subtitle: l10n.shellNewTabKbSub,
        icon: PIcons.menu_book_rounded,
        color: AppTheme.gold,
        onTap: () => Navigator.pushReplacementNamed(context, '/knowledgebase'),
      ),
      (
        key: const Key('new_tab_tile_sidereal'),
        title: l10n.shellTabSiderealLab,
        subtitle: l10n.shellNewTabSiderealSub,
        icon: PIcons.auto_awesome_rounded,
        color: AppTheme.secondary,
        onTap: () =>
            Navigator.pushReplacementNamed(context, '/sidereal_observatory'),
      ),
    ];

    List<Map<String, dynamic>> recentCases = const [];
    if (ParabolaBridge.isAvailable &&
        (!Platform.environment.containsKey('FLUTTER_TEST') ||
            Platform.environment.containsKey('PARABOLA_VAULT_DIR'))) {
      try {
        recentCases = ParabolaBridge().listCases().take(6).toList();
      } catch (_) {}
    }

    return Scaffold(
      key: const Key('workspace_new_tab_screen'),
      backgroundColor: AppTheme.background,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          // Heading first, button at the end; long translations or large
          // text move the button to the next line instead of overflowing.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PIcons.explore_rounded, color: AppTheme.secondary, size: 22),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.shellNewTabHeading,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                ],
              ),
              if (canPopOut)
                OutlinedButton.icon(
                  key: const Key('new_tab_popout_window_btn'),
                  onPressed: () {
                    ParabolaPlatformService.instance.openNewDesktopWindow(
                      route: '/new_tab',
                      title: l10n.shellNewWindow,
                    );
                  },
                  icon: const Icon(PIcons.open_in_new_rounded, size: 15),
                  label: Text(l10n.shellNewWindow),
                  style: OutlinedButton.styleFrom(
                    visualDensity: AppDensity.compact,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 760
                  ? 3
                  : (constraints.maxWidth >= 460 ? 2 : 1);
              final itemW =
                  (constraints.maxWidth - (cols - 1) * 10.0) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: tiles.map((tile) {
                  return SizedBox(
                    width: itemW,
                    child: Material(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: tile.key,
                        borderRadius: BorderRadius.circular(14),
                        onTap: tile.onTap,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: tile.color.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(tile.icon,
                                    color: tile.color, size: 18),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      tile.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppTheme.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      tile.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          if (mgr.recentlyClosed.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              l10n.shellRecentlyClosedTabsHeading,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: mgr.recentlyClosed.take(6).map((closed) {
                return ActionChip(
                  avatar: Icon(PIcons.history_rounded,
                      size: 15, color: AppTheme.secondary),
                  label: Text(WorkspaceTabManager.displayTitle(l10n, closed.title)),
                  onPressed: () => Navigator.pushReplacementNamed(
                    context,
                    closed.route,
                    arguments: closed.args,
                  ),
                );
              }).toList(),
            ),
          ],
          if (recentCases.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              l10n.shellRecentCasesHeading,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 8),
            ...recentCases.map((c) {
              final cid = c['id'] as String? ?? '';
              final title = (c['title'] as String?) ?? cid;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(PIcons.folder_special_rounded,
                      color: AppTheme.primary),
                  title: Text(title, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    l10n.shellRecentCaseSubtitle('${c['category'] ?? 'case'}', (c['chartCount'] as num? ?? 1).toInt()),
                    style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                  ),
                  trailing: canPopOut
                      ? IconButton(
                          tooltip: l10n.shellOpenCaseInNewWindow,
                          icon: const Icon(PIcons.open_in_new_rounded, size: 18),
                          onPressed: () => ParabolaPlatformService.instance
                              .openNewDesktopWindow(
                            route: '/case_workspace',
                            title: title,
                            args: {'caseId': cid},
                            caseId: cid,
                          ),
                        )
                      : null,
                  onTap: () => Navigator.pushReplacementNamed(
                    context,
                    '/case_workspace',
                    arguments: {'caseId': cid},
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
