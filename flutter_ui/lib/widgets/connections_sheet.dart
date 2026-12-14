import 'package:flutter/material.dart';

import '../feature_gates.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/lan_sync_service.dart';
import '../theme.dart';
import 'cast_remote_sheet.dart';
import 'ios_chrome.dart';

/// One place for the three "send PARABOLA somewhere else" features: sharing
/// (QR / chart code), casting to a TV, and LAN device pairing. The Settings
/// toggles decide which rows appear, so people who never cast or sync never
/// see the controls. [onShare] shares the profile on Home; chart and case
/// screens keep their own contextual share actions.
Future<void> showConnectionsSheet(
  BuildContext context, {
  required VoidCallback onShare,
  required VoidCallback onOpenSettings,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    showDragHandle: true,
    builder: (sheetContext) => _ConnectionsSheet(
      rootContext: context,
      onShare: onShare,
      onOpenSettings: onOpenSettings,
    ),
  );
}

class _ConnectionsSheet extends StatelessWidget {
  final BuildContext rootContext;
  final VoidCallback onShare;
  final VoidCallback onOpenSettings;

  const _ConnectionsSheet({
    required this.rootContext,
    required this.onShare,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final castAvailable = ParabolaFeatureGates.castingEnabled;

    return ListenableBuilder(
      listenable: Listenable.merge([
        AppThemeController.instance,
        LanSyncService.instance,
      ]),
      builder: (context, _) {
        final prefs = AppThemeController.instance.workspacePreferences;
        final peers = LanSyncService.instance.peers;
        final showShare = prefs.showShareIcon;
        final showCast = castAvailable && prefs.showCastIcon;
        final showLan = prefs.showLanSyncIcon;
        final anyVisible = showShare || showCast || showLan;

        return SingleChildScrollView(
          key: const Key('connections_sheet'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    PIcons.devices_rounded,
                    color: AppTheme.secondary,
                    size: 22,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      l.shellSetConnectionsHeader,
                      style: AppText.title(context).copyWith(
                        color: AppTheme.text,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (anyVisible) ...[
                IosGroupedCard(
                  children: [
                    if (showShare)
                      IosGroupedRow(
                        key: const Key('connections_share_row'),
                        icon: PIcons.ios_share_rounded,
                        iconBgColor: const Color(0xFF30D158),
                        title: l.connShareTitle,
                        subtitle: l.connShareSub,
                        onTap: () {
                          Navigator.pop(context);
                          onShare();
                        },
                      ),
                    if (showCast)
                      IosGroupedRow(
                        key: const Key('connections_cast_row'),
                        icon: PIcons.cast_rounded,
                        iconBgColor: const Color(0xFF5E5CE6),
                        title: l.shellMenuCast,
                        subtitle: l.connCastSub,
                        onTap: () {
                          Navigator.pop(context);
                          showCastConnectSheet(rootContext);
                        },
                      ),
                    if (showLan)
                      IosGroupedRow(
                        key: const Key('connections_lan_row'),
                        icon: PIcons.devices_rounded,
                        iconBgColor: const Color(0xFF0A84FF),
                        title: l.shellToolLanSync,
                        subtitle: peers.isEmpty
                            ? l.shellToolLanSyncSub
                            : l.connPeersPaired(peers.length),
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(rootContext, '/lan_sync');
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 18),
              ] else
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Text(
                    l.connAllHidden,
                    style: AppText.body(
                      context,
                    ).copyWith(color: AppTheme.textMuted, height: 1.4),
                  ),
                ),
              IosGroupedCard(
                header: l.shellSetConnectionsHeader,
                children: [
                  IosGroupedRow(
                    key: const Key('connections_auto_reconnect_row'),
                    icon: PIcons.sync_rounded,
                    iconBgColor: const Color(0xFF64D2FF),
                    title: l.shellSetAutoReconnect,
                    subtitle: l.shellSetAutoReconnectSub,
                    trailing: Switch.adaptive(
                      key: const Key('connections_auto_reconnect_switch'),
                      value: prefs.autoReconnectPairedDevices,
                      onChanged: (on) => _setAutoReconnect(on),
                    ),
                    onTap: () =>
                        _setAutoReconnect(!prefs.autoReconnectPairedDevices),
                  ),
                  IosGroupedRow(
                    key: const Key('connections_settings_row'),
                    icon: PIcons.tune_rounded,
                    iconBgColor: const Color(0xFF8E8E93),
                    title: l.connOpenSettings,
                    subtitle: l.connOpenSettingsSub,
                    onTap: () {
                      Navigator.pop(context);
                      onOpenSettings();
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _setAutoReconnect(bool on) {
    final ctrl = AppThemeController.instance;
    ctrl.updateWorkspacePreferences(
      ctrl.workspacePreferences.copyWith(autoReconnectPairedDevices: on),
    );
    if (!on) {
      LanSyncService.instance.configureAutoReconnect(enabled: false);
    } else {
      LanSyncService.instance.configureAutoReconnect(enabled: true);
    }
  }
}
