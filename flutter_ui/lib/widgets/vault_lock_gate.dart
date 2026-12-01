import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Shared controller tracking Vault encryption/lock status so the global
/// lock gate, Dashboard quick-lock button, and Backup & Security screen
/// stay synchronized.
class VaultSecurityController extends ChangeNotifier {
  VaultSecurityController._internal();

  static final VaultSecurityController instance =
      VaultSecurityController._internal();

  VaultSecurityStatus _status = const VaultSecurityStatus();

  VaultSecurityStatus get status => _status;
  bool get isLocked => _status.vaultEncrypted && !_status.unlocked;

  VaultSecurityStatus refreshStatus() {
    if (!ParabolaBridge.isAvailable) return _status;
    try {
      _status = ParabolaBridge().getVaultSecurityStatus();
      notifyListeners();
    } catch (_) {}
    return _status;
  }

  void setStatus(VaultSecurityStatus updated) {
    _status = updated;
    notifyListeners();
  }

  VaultSecurityStatus lockVaultNow() {
    if (!ParabolaBridge.isAvailable) return _status;
    try {
      _status = ParabolaBridge().lockVault();
      notifyListeners();
    } catch (_) {}
    return _status;
  }
}

/// Full-screen security gate displayed whenever Vault Encryption is enabled
/// and the Vault keyring is currently locked. Supports OS biometrics/screen
/// lock and/or a custom Vault passphrase.
class VaultLockGate extends StatefulWidget {
  final VaultSecurityStatus status;
  final void Function(VaultSecurityStatus unlockedStatus) onUnlocked;
  final Future<VaultSecurityStatus> Function({
    String? passphrase,
    String? platformKeyB64,
  })? unlockOverrideForTest;

  const VaultLockGate({
    super.key,
    required this.status,
    required this.onUnlocked,
    this.unlockOverrideForTest,
  });

  @override
  State<VaultLockGate> createState() => _VaultLockGateState();
}

class _VaultLockGateState extends State<VaultLockGate> {
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  void _completeUnlock(VaultSecurityStatus updated) {
    if (updated.vaultEncrypted && !updated.unlocked) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'Vault remains locked. Verify your credentials and try again.';
        });
      }
      return;
    }
    if (mounted) {
      _passCtrl.clear();
      setState(() => _busy = false);
      widget.onUnlocked(updated);
      if (!VaultSecurityController.instance.status.unlocked ||
          VaultSecurityController.instance.status.vaultEncrypted !=
              updated.vaultEncrypted) {
        VaultSecurityController.instance.setStatus(updated);
      }
    }
  }

  Future<void> _unlockWithPlatform({bool legacyLinuxLookup = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final keyId = widget.status.platformKeyAlias?.trim().isNotEmpty == true
          ? widget.status.platformKeyAlias!.trim()
          : 'parabola_vault_default';
      final keyB64 = legacyLinuxLookup
          ? await ParabolaPlatformService.instance
              .tryLegacyLinuxSecretLookup(keyId: keyId)
          : await ParabolaPlatformService.instance
              .authenticateAndGetPlatformKey(
              keyId: keyId,
              reason: 'Unlock your encrypted PARABOLA Vault',
            );
      if (keyB64 == null || keyB64.isEmpty) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = legacyLinuxLookup
                ? 'No saved key found in the Linux Keyring for this Vault.'
                : 'Device authentication was cancelled or unavailable. Try your passphrase if configured.';
          });
        }
        return;
      }
      final updated = widget.unlockOverrideForTest != null
          ? await widget.unlockOverrideForTest!(platformKeyB64: keyB64)
          : await ParabolaBridge().unlockVaultAsync(platformKeyB64: keyB64);
      _completeUnlock(updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  Future<void> _unlockWithPassphrase() async {
    if (_busy) return;
    final pass = _passCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = 'Enter your Vault passphrase.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = widget.unlockOverrideForTest != null
          ? await widget.unlockOverrideForTest!(passphrase: pass)
          : await ParabolaBridge().unlockVaultAsync(passphrase: pass);
      _completeUnlock(updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.status;
    final isLinuxDesktop = !kIsWeb &&
        Platform.isLinux &&
        !ParabolaPlatformService.instance.hasPlatformKeyTestOverride;
    final showPlatformBtn = s.hasPlatformUnlock && !isLinuxDesktop;
    final showLegacyLinuxRecovery =
        s.hasPlatformUnlock && !s.hasPassphraseUnlock && isLinuxDesktop;
    final showPassphraseForm = s.hasPassphraseUnlock || !showPlatformBtn;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      PIcons.lock_outline_rounded,
                      size: 48,
                      color: AppTheme.primary,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'PARABOLA Vault Locked',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'All cases, natal charts, notes, Zodiacal Releasing sessions, and vault preferences are encrypted at rest.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (showPlatformBtn) ...[
                      ElevatedButton.icon(
                        key: const Key('vault_gate_platform_unlock_btn'),
                        onPressed: _busy ? null : _unlockWithPlatform,
                        icon: const Icon(PIcons.fingerprint_rounded),
                        label: const Text('Unlock with Biometrics / Screen Lock'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: AppTheme.onPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (showPassphraseForm) ...[
                      if (showLegacyLinuxRecovery) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.warning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppTheme.warning.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            'Linux uses custom passphrases for Vault encryption. If this Vault was previously locked with the legacy Linux Keyring, you can try a read-only keyring lookup below and then add a passphrase in Backup & Security.',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          key: const Key('vault_gate_legacy_linux_unlock_btn'),
                          onPressed: _busy
                              ? null
                              : () =>
                                  _unlockWithPlatform(legacyLinuxLookup: true),
                          icon: const Icon(PIcons.vpn_key_outlined, size: 18),
                          label: const Text(
                            'Try Legacy Linux Keyring Unlock',
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextField(
                        key: const Key('vault_gate_passphrase_field'),
                        controller: _passCtrl,
                        obscureText: _obscure,
                        enabled: !_busy,
                        onSubmitted: (_) => _unlockWithPassphrase(),
                        style: TextStyle(color: AppTheme.text),
                        decoration: InputDecoration(
                          labelText: 'Vault Passphrase',
                          labelStyle: TextStyle(color: AppTheme.textMuted),
                          prefixIcon: const Icon(PIcons.key_rounded),
                          suffixIcon: IconButton(
                            tooltip:
                                _obscure ? 'Show passphrase' : 'Hide passphrase',
                            icon: Icon(
                              _obscure
                                  ? PIcons.visibility_outlined
                                  : PIcons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                          filled: true,
                          fillColor: AppTheme.surfaceHighlight,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        key: const Key('vault_gate_passphrase_unlock_btn'),
                        onPressed: _busy ? null : _unlockWithPassphrase,
                        icon: const Icon(PIcons.lock_open_rounded),
                        label: _busy
                            ? const Text('Decrypting Vault...')
                            : const Text('Unlock Vault'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: showPlatformBtn
                              ? AppTheme.secondary
                              : AppTheme.primary,
                          foregroundColor: showPlatformBtn
                              ? AppTheme.onSecondary
                              : AppTheme.onPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.error.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.error.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          _error!,
                          key: const Key('vault_gate_error_text'),
                          style: TextStyle(color: AppTheme.error, fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
