import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/parabola_l10n.dart';
import '../services/lan_sync_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../widgets/qr_themes.dart';
import '../icons/parabola_icons.dart';
import '../widgets/ios_chrome.dart';

/// Manage Desktop LAN WebSocket server, intentional short-TTL pairing QR/URIs,
/// unlimited paired PARABOLA instances with per-peer permissions, and encrypted
/// two-way Vault synchronization.
class LanSyncScreen extends StatefulWidget {
  const LanSyncScreen({super.key});

  @override
  State<LanSyncScreen> createState() => _LanSyncScreenState();
}

class _LanSyncScreenState extends State<LanSyncScreen> {
  final TextEditingController _deviceNameController = TextEditingController();
  final TextEditingController _portController = TextEditingController();
  final TextEditingController _pairUriController = TextEditingController();

  bool _busy = false;
  String? _statusMessage;
  String? _error;
  Timer? _ttlTimer;
  int _remainingSeconds = 0;

  @override
  void initState() {
    super.initState();
    LanSyncService.instance.addListener(_onServiceChanged);
    _refresh();
  }

  @override
  void dispose() {
    _ttlTimer?.cancel();
    LanSyncService.instance.removeListener(_onServiceChanged);
    _deviceNameController.dispose();
    _portController.dispose();
    _pairUriController.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    await LanSyncService.instance.refreshLocalAddresses();
    final st = LanSyncService.instance.refreshStatus();
    if (st != null && mounted) {
      if (_deviceNameController.text.isEmpty) {
        _deviceNameController.text = (st['deviceName'] as String?) ?? '';
      }
      if (_portController.text.isEmpty) {
        _portController.text =
            '${(st['listenPort'] as num?)?.toInt() ?? LanSyncService.defaultWsPort}';
      }
    }
  }

  void _startTtlTicker(String? expiresIso) {
    _ttlTimer?.cancel();
    if (expiresIso == null) {
      setState(() => _remainingSeconds = 0);
      return;
    }
    final exp = DateTime.tryParse(expiresIso);
    if (exp == null) return;
    _ttlTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final rem = exp.difference(DateTime.now().toUtc()).inSeconds;
      if (!mounted) return;
      if (rem <= 0) {
        _ttlTimer?.cancel();
        LanSyncService.instance.cancelPairingWindow();
        setState(() => _remainingSeconds = 0);
      } else {
        setState(() => _remainingSeconds = rem);
      }
    });
  }

  Future<void> _toggleServer(bool enable) async {
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      if (enable) {
        final desired = int.tryParse(_portController.text.trim()) ??
            LanSyncService.defaultWsPort;
        final boundPort = await LanSyncService.instance.startServer(port: desired);
        _statusMessage =
            l10nOf(context).setLanListening('$boundPort', '${LanSyncService.instance.advertisedWsUrl}');
      } else {
        await LanSyncService.instance.stopServer();
        _statusMessage = l10nOf(context).setLanServerStopped;
      }
    } catch (e) {
      _error = l10nOf(context).setLanServerError('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPairingSession() async {
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final offer = await LanSyncService.instance.openPairingWindow(ttlSecs: 120);
      _startTtlTicker(offer['expiresUtc'] as String?);
      _statusMessage =
          l10nOf(context).setLanPairingOpen('${offer['code']}');
    } catch (e) {
      _error = l10nOf(context).setLanPairingOpenFailed('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pairWithHostUri() async {
    final uri = _pairUriController.text.trim();
    if (uri.isEmpty) {
      setState(() => _error = l10nOf(context).setLanPastePairUri);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final peer = await LanSyncService.instance.pairWithUri(uri);
      _pairUriController.clear();
      _statusMessage =
          l10nOf(context).setLanPairedWith('${peer['deviceName']}', '${peer['fingerprint']}');
    } catch (e) {
      _error = l10nOf(context).setLanPairingFailed('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanPairingQr() async {
    final cap = await ParabolaPlatformService.instance.scanQrCode();
    if (cap != null &&
        cap.payloads.isNotEmpty &&
        cap.payloads.first.trim().isNotEmpty &&
        mounted) {
      _pairUriController.text = cap.payloads.first.trim();
      await _pairWithHostUri();
    }
  }

  Future<void> _twoWaySync(String peerId, String name) async {
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final res = await LanSyncService.instance.twoWaySyncWithPeer(peerId: peerId);
      _statusMessage =
          l10nOf(context).setLanSyncComplete(name, '${res.localMerge['restoredCases'] ?? 0}', '${res.remoteMerge['restoredCases'] ?? 0}');
    } catch (e) {
      _error = l10nOf(context).setLanSyncFailed('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lan = LanSyncService.instance;
    final status = lan.status;
    final offer = lan.activePairingOffer;
    final peers = lan.peers;
    final qrRows = (offer?['qrMatrix']?['rows'] as List?)
            ?.map((e) => '$e')
            .toList() ??
        const <String>[];
    final l10n = l10nOf(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.setLanTitle),
        actions: [
          const LanguageQuickToggleButton(),
          IconButton(
            tooltip: l10n.setLanRefreshTooltip,
            icon: const Icon(PIcons.refresh_rounded),
            onPressed: _refresh,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.error.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.error.withValues(alpha: 0.45)),
                ),
                child: Text(_error!, style: TextStyle(color: AppTheme.error)),
              ),
            ),
          if (_statusMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.success.withValues(alpha: 0.45)),
                ),
                child: Text(_statusMessage!, style: TextStyle(color: AppTheme.success)),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(PIcons.wifi_tethering_rounded, color: AppTheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.setLanServerTitle,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        key: const Key('lan_server_toggle'),
                        value: lan.isServerRunning,
                        onChanged: _busy ? null : _toggleServer,
                      ),
                    ],
                  ),
                  Text(
                    lan.isServerRunning
                        ? l10n.setLanListeningOn('${lan.advertisedWsUrl}')
                        : l10n.setLanServerStoppedHint,
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _deviceNameController,
                          decoration: InputDecoration(
                            labelText: l10n.setLanDeviceName,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _portController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: l10n.setLanWsPort,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () {
                          final port = int.tryParse(_portController.text.trim());
                          lan.setDeviceConfig(
                            deviceName: _deviceNameController.text.trim(),
                            listenPort: port,
                          );
                          setState(() => _statusMessage = l10n.setLanSettingsSaved);
                        },
                        child: Text(l10n.actionSave),
                      ),
                    ],
                  ),
                  if (status != null)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(l10n.setLanAutoStart),
                      value: status['autoStartOnDesktop'] != false,
                      onChanged: (v) => lan.setDeviceConfig(autoStartOnDesktop: v),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(PIcons.verified_user_outlined, color: AppTheme.secondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.setLanPairingTitle,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.setLanPairingClosedHint,
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 12),
                  if (offer == null)
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const Key('lan_open_pairing_btn'),
                        onPressed: _busy ? null : _openPairingSession,
                        icon: const Icon(PIcons.qr_code_2_rounded),
                        label: Text(l10n.setLanPairNewDevice),
                      ),
                    )
                  else ...[
                    Center(
                      child: Column(
                        children: [
                          if (qrRows.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: SizedBox(
                                width: 170,
                                height: 170,
                                child: CustomPaint(
                                  painter: ParabolaQrPainter(rows: qrRows),
                                ),
                              ),
                            ),
                          const SizedBox(height: 10),
                          Text(
                            _remainingSeconds > 0
                                ? l10n.setLanCodeLeft('${offer['code']}', _remainingSeconds)
                                : l10n.setLanCodeOpen('${offer['code']}'),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.primaryText,
                              letterSpacing: 1.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            '${offer['pairUri']}',
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: '${offer['pairUri']}'),
                              );
                              setState(() => _statusMessage = l10n.setLanCopiedUri);
                            },
                            icon: const Icon(PIcons.copy_rounded, size: 16),
                            label: Text(l10n.setLanCopyUri),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              _ttlTimer?.cancel();
                              lan.cancelPairingWindow();
                            },
                            icon: const Icon(PIcons.close_rounded, size: 16),
                            label: Text(l10n.setLanCloseWindow),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 8),
                  Text(
                    l10n.setLanPairAsClient,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('lan_client_uri_field'),
                          controller: _pairUriController,
                          decoration: const InputDecoration(
                            hintText: 'parabola-pair://v1?...',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: l10n.setLanScanQrTooltip,
                        icon: const Icon(PIcons.qr_code_scanner_rounded),
                        onPressed: _scanPairingQr,
                      ),
                      Flexible(
                        child: ElevatedButton(
                          key: const Key('lan_pair_connect_btn'),
                          onPressed: _busy ? null : _pairWithHostUri,
                          child: Text(l10n.setLanPair, textAlign: TextAlign.center),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(PIcons.devices_other_rounded, color: AppTheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.setLanPairedInstances(peers.length),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.setLanUnlimitedHint,
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 10),
                  if (peers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        l10n.setLanNoPeers,
                        style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                      ),
                    )
                  else
                    ...peers.map((p) {
                      final pid = '${p['peerId']}';
                      final name = '${p['deviceName']}';
                      return Container(
                        key: Key('lan_peer_card_$pid'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.background.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$name (${p['platform']})',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.text,
                                        ),
                                      ),
                                      Text(
                                        l10n.setLanKeyFingerprint('${p['fingerprint']}', '${p['wsUrl'] ?? l10n.setLanIncomingClient}'),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: Key('lan_revoke_$pid'),
                                  tooltip: l10n.setLanRevokeDevice,
                                  icon: Icon(PIcons.link_off_rounded, color: AppTheme.error),
                                  onPressed: () async {
                                    final ok = await confirmDestructiveAction(
                                      context,
                                      title: l10n.setLanRevokeDevice,
                                      message: l10n.setLanRevokeConfirm(name),
                                      confirmLabel: l10n.setLanRevokeDevice,
                                    );
                                    if (ok) await lan.revokePeer(pid);
                                  },
                                ),
                              ],
                            ),
                            SwitchListTile.adaptive(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(l10n.setLanAllowRemoteOpen),
                              value: p['allowOpenRemote'] != false,
                              onChanged: (v) => lan.updatePeerPermissions(
                                peerId: pid,
                                allowOpenRemote: v,
                              ),
                            ),
                            SwitchListTile.adaptive(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(l10n.setLanAllowVaultSync),
                              value: p['allowVaultSync'] != false,
                              onChanged: (v) => lan.updatePeerPermissions(
                                peerId: pid,
                                allowVaultSync: v,
                              ),
                            ),
                            if ((p['wsUrl'] as String?)?.isNotEmpty == true)
                              Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton.icon(
                                  key: Key('lan_sync_now_$pid'),
                                  onPressed: _busy ? null : () => _twoWaySync(pid, name),
                                  icon: const Icon(PIcons.sync_rounded, size: 16),
                                  label: Text(l10n.setLanTwoWaySync),
                                ),
                              ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            key: const Key('lan_collab_teaser_card'),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(PIcons.auto_awesome_rounded, color: AppTheme.secondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.setLanRoadmapTitle,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.setLanRoadmapBody,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textMuted,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
