import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/parabola_l10n.dart';
import '../services/lan_sync_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../widgets/qr_themes.dart';
import '../icons/parabola_icons.dart';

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
            'LAN WebSocket listening on port $boundPort (${LanSyncService.instance.advertisedWsUrl})';
      } else {
        await LanSyncService.instance.stopServer();
        _statusMessage = 'LAN WebSocket server stopped.';
      }
    } catch (e) {
      _error = 'Server error: $e';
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
          'Pairing window open for 120s — verification code ${offer['code']}';
    } catch (e) {
      _error = 'Could not open pairing window: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pairWithHostUri() async {
    final uri = _pairUriController.text.trim();
    if (uri.isEmpty) {
      setState(() => _error = 'Paste a parabola-pair://v1 URI or scan the host QR.');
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
          'Paired with ${peer['deviceName']} (${peer['fingerprint']})';
    } catch (e) {
      _error = 'Pairing failed: $e';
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
          '2-Way Sync with $name complete (local +${res.localMerge['restoredCases'] ?? 0} cases, remote +${res.remoteMerge['restoredCases'] ?? 0} cases)';
    } catch (e) {
      _error = 'Vault sync failed: $e';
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('LAN Sync & Unlimited Device Pairing'),
        actions: [
          const LanguageQuickToggleButton(),
          IconButton(
            tooltip: 'Refresh LAN Status',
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
                          'Local-Network WebSocket Server',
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
                        ? 'Listening on ${lan.advertisedWsUrl}'
                        : 'Server stopped. Paired devices require this server running to push charts or sync Vaults.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _deviceNameController,
                          decoration: const InputDecoration(
                            labelText: 'This Device Name',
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
                          decoration: const InputDecoration(
                            labelText: 'WS Port',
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
                          setState(() => _statusMessage = 'Saved LAN device settings.');
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                  if (status != null)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Auto-start WebSocket server on desktop launch'),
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
                          'Intentional Zero-Trust Device Pairing',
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
                    'Pairing is strictly CLOSED unless you explicitly open a temporary single-use window below — preventing unauthorized LAN vault access.',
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
                        label: const Text('Pair New Device (Open Temporary Window)'),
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
                            'Code: ${offer['code']} • ${_remainingSeconds > 0 ? '${_remainingSeconds}s left' : 'Open'}',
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
                              setState(() => _statusMessage = 'Copied pairing URI');
                            },
                            icon: const Icon(PIcons.copy_rounded, size: 16),
                            label: const Text('Copy URI'),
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
                            label: const Text('Close Window'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 8),
                  Text(
                    'Pair This Instance as Client',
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
                        tooltip: 'Scan Host QR',
                        icon: const Icon(PIcons.qr_code_scanner_rounded),
                        onPressed: _scanPairingQr,
                      ),
                      ElevatedButton(
                        key: const Key('lan_pair_connect_btn'),
                        onPressed: _busy ? null : _pairWithHostUri,
                        child: const Text('Pair'),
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
                      Text(
                        'Paired PARABOLA Instances (${peers.length})',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.text,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Unlimited paired instances supported — each peer holds its own independent 256-bit XChaCha20-Poly1305 shared key and permissions.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 10),
                  if (peers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No paired instances yet.',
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
                                        'Key Fingerprint: ${p['fingerprint']} • ${p['wsUrl'] ?? 'incoming client'}',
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
                                  tooltip: 'Revoke Device',
                                  icon: Icon(PIcons.link_off_rounded, color: AppTheme.error),
                                  onPressed: () => lan.revokePeer(pid),
                                ),
                              ],
                            ),
                            SwitchListTile.adaptive(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Allow remote open on this screen'),
                              value: p['allowOpenRemote'] != false,
                              onChanged: (v) => lan.updatePeerPermissions(
                                peerId: pid,
                                allowOpenRemote: v,
                              ),
                            ),
                            SwitchListTile.adaptive(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Allow Vault synchronization'),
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
                                  label: const Text('2-Way Vault Sync'),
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
                          'On the roadmap: live collaboration',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Paired devices already exchange sealed chart handoffs and '
                          'Vault snapshots over this session channel. Next it grows '
                          'into shared live charts, co-edited notes and research '
                          'boards, and integrated content creation — your '
                          'observatory, occupied.',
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
