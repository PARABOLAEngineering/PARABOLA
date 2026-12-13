import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

class EnableVaultEncryptionResult {
  final String mode; // 'platform' | 'passphrase' | 'both'
  final String? passphrase;
  final int autoLockMinutes;
  final bool encryptBackupsByDefault;

  const EnableVaultEncryptionResult({
    required this.mode,
    this.passphrase,
    required this.autoLockMinutes,
    required this.encryptBackupsByDefault,
  });
}

class ChangeVaultPassphraseResult {
  final String? newPassphrase;
  final bool clearPlatformLock;
  final int autoLockMinutes;
  final bool encryptBackupsByDefault;

  const ChangeVaultPassphraseResult({
    this.newPassphrase,
    this.clearPlatformLock = false,
    required this.autoLockMinutes,
    required this.encryptBackupsByDefault,
  });
}

class PassphrasePromptResult {
  final String passphrase;
  final String? hint;
  final bool usePlatform;

  const PassphrasePromptResult({
    this.passphrase = '',
    this.hint,
    this.usePlatform = false,
  });
}

class EncryptItemResult {
  final String mode; // 'vault_key' | 'platform' | 'passphrase'
  final String? passphrase;

  const EncryptItemResult({
    required this.mode,
    this.passphrase,
  });
}

Future<EnableVaultEncryptionResult?> showEnableVaultEncryptionDialog(
  BuildContext context, {
  required PlatformSecurityCapabilities platSecCaps,
}) {
  return showDialog<EnableVaultEncryptionResult>(
    context: context,
    builder: (_) => _EnableVaultEncryptionDialog(platSecCaps: platSecCaps),
  );
}

Future<ChangeVaultPassphraseResult?> showChangeVaultPassphraseDialog(
  BuildContext context, {
  required VaultSecurityStatus status,
  required PlatformSecurityCapabilities platSecCaps,
}) {
  return showDialog<ChangeVaultPassphraseResult>(
    context: context,
    builder: (_) => _ChangeVaultPassphraseDialog(
      status: status,
      platSecCaps: platSecCaps,
    ),
  );
}

Future<({String? passphrase})?> showDisableVaultEncryptionDialog(
  BuildContext context, {
  required VaultSecurityStatus status,
  required PlatformSecurityCapabilities platSecCaps,
}) {
  return showDialog<({String? passphrase})>(
    context: context,
    builder: (_) => _DisableVaultEncryptionDialog(
      status: status,
      platSecCaps: platSecCaps,
    ),
  );
}

Future<PassphrasePromptResult?> showPassphrasePromptDialog(
  BuildContext context, {
  Key? dialogKey,
  required String title,
  String? subtitle,
  String? keyHint,
  required String fieldLabel,
  required String submitLabel,
  Key? fieldKey,
  Key? submitKey,
  Key? platformBtnKey,
  bool showPlatformOption = false,
  String? platformLabel,
  bool includeHintField = false,
  String? initialPassphrase,
  String? initialHint,
  Key? hintFieldKey,
}) {
  return showDialog<PassphrasePromptResult>(
    context: context,
    builder: (_) => _PassphrasePromptDialog(
      dialogKey: dialogKey,
      title: title,
      subtitle: subtitle,
      keyHint: keyHint,
      fieldLabel: fieldLabel,
      submitLabel: submitLabel,
      fieldKey: fieldKey,
      submitKey: submitKey,
      platformBtnKey: platformBtnKey,
      showPlatformOption: showPlatformOption,
      platformLabel: platformLabel,
      includeHintField: includeHintField,
      initialPassphrase: initialPassphrase,
      initialHint: initialHint,
      hintFieldKey: hintFieldKey,
    ),
  );
}

Future<EncryptItemResult?> showEncryptItemDialog(
  BuildContext context, {
  required String scopeKind,
  required String label,
  required VaultSecurityStatus vaultStatus,
  required PlatformSecurityCapabilities platSecCaps,
}) {
  return showDialog<EncryptItemResult>(
    context: context,
    builder: (_) => _EncryptItemDialog(
      scopeKind: scopeKind,
      label: label,
      vaultStatus: vaultStatus,
      platSecCaps: platSecCaps,
    ),
  );
}

Future<String?> showManualPathDialog(
  BuildContext context, {
  required String title,
  required String label,
  required String initialPath,
  required String confirmText,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ManualPathDialog(
      title: title,
      label: label,
      initialPath: initialPath,
      confirmText: confirmText,
    ),
  );
}

Widget _inlineDialogErrorBanner(String error) {
  return Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: AppTheme.error.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: AppTheme.error.withValues(alpha: 0.45)),
    ),
    child: Text(
      error,
      style: TextStyle(color: AppTheme.error, fontSize: 12),
    ),
  );
}

InputDecoration _secretInputDecoration({
  required String labelText,
  required bool obscure,
  required VoidCallback onToggleObscure,
}) {
  return InputDecoration(
    labelText: labelText,
    suffixIcon: IconButton(
      tooltip: obscure ? 'Show passphrase' : 'Hide passphrase',
      icon: Icon(
        obscure ? PIcons.visibility_outlined : PIcons.visibility_off_outlined,
        size: 18,
      ),
      onPressed: onToggleObscure,
    ),
  );
}

class _VaultDialogShell extends StatelessWidget {
  final Key? dialogKey;
  final String title;
  final CrossAxisAlignment crossAxisAlignment;
  final List<Widget> children;
  final String? error;
  final Key? submitKey;
  final String submitLabel;
  final VoidCallback onSubmit;

  const _VaultDialogShell({
    this.dialogKey,
    required this.title,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    required this.children,
    this.error,
    this.submitKey,
    required this.submitLabel,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: dialogKey,
      backgroundColor: AppTheme.surface,
      title: Text(title, style: TextStyle(color: AppTheme.text, fontSize: 16)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: crossAxisAlignment,
          children: [
            ...children,
            if (error != null) _inlineDialogErrorBanner(error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: submitKey,
          onPressed: onSubmit,
          child: Text(submitLabel),
        ),
      ],
    );
  }
}

class _PassphraseField extends StatelessWidget {
  final Key? fieldKey;
  final TextEditingController controller;
  final String label;
  final bool obscure;
  final VoidCallback? onToggleObscure;
  final VoidCallback onClearError;
  final VoidCallback? onSubmit;

  const _PassphraseField({
    this.fieldKey,
    required this.controller,
    required this.label,
    required this.obscure,
    this.onToggleObscure,
    required this.onClearError,
    this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      obscureText: obscure,
      onSubmitted: onSubmit == null ? null : (_) => onSubmit!(),
      onChanged: (_) => onClearError(),
      decoration: onToggleObscure != null
          ? _secretInputDecoration(
              labelText: label,
              obscure: obscure,
              onToggleObscure: onToggleObscure!,
            )
          : InputDecoration(labelText: label),
    );
  }
}

class _VaultPolicyControls extends StatelessWidget {
  final int autoLockMinutes;
  final String autoLockLabel;
  final List<int> choices;
  final ValueChanged<int> onAutoLockChanged;
  final bool encryptBackupsDefault;
  final String encryptBackupsLabel;
  final ValueChanged<bool> onEncryptBackupsChanged;

  const _VaultPolicyControls({
    required this.autoLockMinutes,
    required this.autoLockLabel,
    this.choices = const [0, 5, 15, 30],
    required this.onAutoLockChanged,
    required this.encryptBackupsDefault,
    required this.encryptBackupsLabel,
    required this.onEncryptBackupsChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<int>(
          value: autoLockMinutes,
          decoration: InputDecoration(labelText: autoLockLabel),
          items: choices
              .map(
                (m) => DropdownMenuItem<int>(
                  value: m,
                  child: Text(m == 0 ? 'Off' : '$m minutes'),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) onAutoLockChanged(v);
          },
        ),
        CheckboxListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(encryptBackupsLabel),
          value: encryptBackupsDefault,
          onChanged: (v) => onEncryptBackupsChanged(v != false),
        ),
      ],
    );
  }
}

class _ModeChoiceGroup extends StatelessWidget {
  final String selectedMode;
  final List<(String, String)> options;
  final ValueChanged<String> onSelected;

  const _ModeChoiceGroup({
    required this.selectedMode,
    required this.options,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: options
          .map(
            (opt) => ChoiceChip(
              label: Text(opt.$2),
              selected: selectedMode == opt.$1,
              onSelected: (_) => onSelected(opt.$1),
            ),
          )
          .toList(),
    );
  }
}

class _EnableVaultEncryptionDialog extends StatefulWidget {
  final PlatformSecurityCapabilities platSecCaps;

  const _EnableVaultEncryptionDialog({required this.platSecCaps});

  @override
  State<_EnableVaultEncryptionDialog> createState() =>
      _EnableVaultEncryptionDialogState();
}

class _EnableVaultEncryptionDialogState
    extends State<_EnableVaultEncryptionDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  late String _mode;
  int _autoLockMinutes = 15;
  bool _encryptBackupsDefault = true;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.platSecCaps.supported ? 'both' : 'passphrase';
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_mode == 'passphrase' || _mode == 'both') {
      if (_passCtrl.text.isEmpty) {
        setState(() => _error = 'Enter a non-empty Vault passphrase.');
        return;
      }
      if (_passCtrl.text != _confirmCtrl.text) {
        setState(() => _error = 'Passphrases do not match.');
        return;
      }
    }
    Navigator.pop(
      context,
      EnableVaultEncryptionResult(
        mode: _mode,
        passphrase:
            (_mode == 'passphrase' || _mode == 'both') ? _passCtrl.text : null,
        autoLockMinutes: _autoLockMinutes,
        encryptBackupsByDefault: _encryptBackupsDefault,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    void clearErr() {
      if (_error != null) setState(() => _error = null);
    }

    return _VaultDialogShell(
      dialogKey: const Key('enable_vault_encryption_dialog'),
      title: 'Enable Full-Vault Encryption',
      crossAxisAlignment: CrossAxisAlignment.start,
      error: _error,
      submitKey: const Key('vault_enable_submit_btn'),
      submitLabel: 'Encrypt Vault',
      onSubmit: _submit,
      children: [
        if (widget.platSecCaps.supported) ...[
          _ModeChoiceGroup(
            selectedMode: _mode,
            options: const [
              ('platform', 'Biometric / Lock Only'),
              ('both', 'Both (Recommended)'),
              ('passphrase', 'Passphrase Only'),
            ],
            onSelected: (m) => setState(() {
              _mode = m;
              _error = null;
            }),
          ),
          const SizedBox(height: 10),
        ] else ...[
          Text(
            'Secured with Argon2id key derivation and XChaCha20-Poly1305 authenticated encryption.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 8),
        ],
        if (_mode == 'passphrase' || _mode == 'both') ...[
          _PassphraseField(
            fieldKey: const Key('vault_enable_pass_field'),
            controller: _passCtrl,
            label: 'Vault Passphrase',
            obscure: _obscure,
            onToggleObscure: () => setState(() => _obscure = !_obscure),
            onClearError: clearErr,
          ),
          const SizedBox(height: 8),
          _PassphraseField(
            fieldKey: const Key('vault_enable_confirm_field'),
            controller: _confirmCtrl,
            label: 'Confirm Passphrase',
            obscure: _obscure,
            onClearError: clearErr,
            onSubmit: _submit,
          ),
        ],
        const SizedBox(height: 10),
        _VaultPolicyControls(
          autoLockMinutes: _autoLockMinutes,
          autoLockLabel: 'Auto-lock on background',
          onAutoLockChanged: (v) => setState(() => _autoLockMinutes = v),
          encryptBackupsDefault: _encryptBackupsDefault,
          encryptBackupsLabel: 'Encrypt new backups by default',
          onEncryptBackupsChanged: (v) =>
              setState(() => _encryptBackupsDefault = v),
        ),
      ],
    );
  }
}

class _ChangeVaultPassphraseDialog extends StatefulWidget {
  final VaultSecurityStatus status;
  final PlatformSecurityCapabilities platSecCaps;

  const _ChangeVaultPassphraseDialog({
    required this.status,
    required this.platSecCaps,
  });

  @override
  State<_ChangeVaultPassphraseDialog> createState() =>
      _ChangeVaultPassphraseDialogState();
}

class _ChangeVaultPassphraseDialogState
    extends State<_ChangeVaultPassphraseDialog> {
  final TextEditingController _newPassCtrl = TextEditingController();
  final TextEditingController _confirmPassCtrl = TextEditingController();
  late int _autoLockMinutes;
  late bool _encryptBackupsDefault;
  bool _clearPlatformLock = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _autoLockMinutes = widget.status.autoLockMinutes;
    _encryptBackupsDefault = widget.status.encryptBackupsByDefault;
  }

  @override
  void dispose() {
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final newPass = _newPassCtrl.text;
    if (newPass.isNotEmpty && newPass != _confirmPassCtrl.text) {
      setState(() => _error = 'New passphrases do not match.');
      return;
    }
    if (!widget.status.hasPassphraseUnlock &&
        newPass.isEmpty &&
        _clearPlatformLock) {
      setState(() => _error =
          'Set a custom passphrase before removing platform unlock.');
      return;
    }
    Navigator.pop(
      context,
      ChangeVaultPassphraseResult(
        newPassphrase: newPass.isEmpty ? null : newPass,
        clearPlatformLock: _clearPlatformLock,
        autoLockMinutes: _autoLockMinutes,
        encryptBackupsByDefault: _encryptBackupsDefault,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canOfferClearPlatform = widget.status.hasPlatformUnlock &&
        !widget.platSecCaps.supported &&
        (widget.status.hasPassphraseUnlock || _newPassCtrl.text.isNotEmpty);
    final timeoutChoices = <int>{0, 5, 15, 30, _autoLockMinutes}.toList()
      ..sort();
    void clearErr() => setState(() => _error = null);

    return _VaultDialogShell(
      dialogKey: const Key('change_vault_passphrase_dialog'),
      title: 'Update Vault Passphrase & Policy',
      error: _error,
      submitKey: const Key('vault_change_submit_btn'),
      submitLabel: 'Save Changes',
      onSubmit: _submit,
      children: [
        _PassphraseField(
          fieldKey: const Key('vault_change_pass_field'),
          controller: _newPassCtrl,
          label: 'New Passphrase (leave empty to keep current)',
          obscure: _obscure,
          onToggleObscure: () => setState(() => _obscure = !_obscure),
          onClearError: clearErr,
        ),
        const SizedBox(height: 8),
        _PassphraseField(
          fieldKey: const Key('vault_change_confirm_field'),
          controller: _confirmPassCtrl,
          label: 'Confirm New Passphrase',
          obscure: _obscure,
          onClearError: clearErr,
          onSubmit: _submit,
        ),
        const SizedBox(height: 8),
        _VaultPolicyControls(
          autoLockMinutes: _autoLockMinutes,
          autoLockLabel: 'Auto-lock timeout',
          choices: timeoutChoices,
          onAutoLockChanged: (v) => setState(() => _autoLockMinutes = v),
          encryptBackupsDefault: _encryptBackupsDefault,
          encryptBackupsLabel: 'Encrypt backups by default',
          onEncryptBackupsChanged: (v) =>
              setState(() => _encryptBackupsDefault = v),
        ),
        if (canOfferClearPlatform)
          CheckboxListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Remove legacy platform keyring unlock'),
            value: _clearPlatformLock,
            onChanged: (v) => setState(() => _clearPlatformLock = v == true),
          ),
      ],
    );
  }
}

class _DisableVaultEncryptionDialog extends StatefulWidget {
  final VaultSecurityStatus status;
  final PlatformSecurityCapabilities platSecCaps;

  const _DisableVaultEncryptionDialog({
    required this.status,
    required this.platSecCaps,
  });

  @override
  State<_DisableVaultEncryptionDialog> createState() =>
      _DisableVaultEncryptionDialogState();
}

class _DisableVaultEncryptionDialogState
    extends State<_DisableVaultEncryptionDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.status.hasPassphraseUnlock && _passCtrl.text.isEmpty) {
      setState(() => _error = 'Enter your Vault passphrase to decrypt.');
      return;
    }
    Navigator.pop(
      context,
      (passphrase: _passCtrl.text.isEmpty ? null : _passCtrl.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.status;
    return _VaultDialogShell(
      dialogKey: const Key('disable_vault_encryption_dialog'),
      title: 'Decrypt & Disable Vault Encryption?',
      error: _error,
      submitKey: const Key('vault_disable_submit_btn'),
      submitLabel: 'Disable Encryption',
      onSubmit: _submit,
      children: [
        Text(
          'All Vault files will be verified and rewritten as unencrypted JSON/media.',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
        if (s.hasPassphraseUnlock) ...[
          const SizedBox(height: 10),
          _PassphraseField(
            fieldKey: const Key('vault_disable_pass_field'),
            controller: _passCtrl,
            label: 'Verify Vault Passphrase',
            obscure: _obscure,
            onToggleObscure: () => setState(() => _obscure = !_obscure),
            onClearError: () {
              if (_error != null) setState(() => _error = null);
            },
            onSubmit: _submit,
          ),
        ] else if (s.hasPlatformUnlock && !widget.platSecCaps.supported) ...[
          const SizedBox(height: 10),
          Text(
            s.unlocked
                ? 'This Vault will be decrypted using your active unlocked session key.'
                : 'Your platform keyring will be checked to verify decryption.',
            style: TextStyle(color: AppTheme.warning, fontSize: 11.5),
          ),
        ],
      ],
    );
  }
}

class _PassphrasePromptDialog extends StatefulWidget {
  final Key? dialogKey;
  final String title;
  final String? subtitle;
  final String? keyHint;
  final String fieldLabel;
  final String submitLabel;
  final Key? fieldKey;
  final Key? submitKey;
  final Key? platformBtnKey;
  final bool showPlatformOption;
  final String? platformLabel;
  final bool includeHintField;
  final String? initialPassphrase;
  final String? initialHint;
  final Key? hintFieldKey;

  const _PassphrasePromptDialog({
    this.dialogKey,
    required this.title,
    this.subtitle,
    this.keyHint,
    required this.fieldLabel,
    required this.submitLabel,
    this.fieldKey,
    this.submitKey,
    this.platformBtnKey,
    this.showPlatformOption = false,
    this.platformLabel,
    this.includeHintField = false,
    this.initialPassphrase,
    this.initialHint,
    this.hintFieldKey,
  });

  @override
  State<_PassphrasePromptDialog> createState() =>
      _PassphrasePromptDialogState();
}

class _PassphrasePromptDialogState extends State<_PassphrasePromptDialog> {
  late final TextEditingController _passCtrl;
  late final TextEditingController _hintCtrl;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _passCtrl = TextEditingController(text: widget.initialPassphrase ?? '');
    _hintCtrl = TextEditingController(text: widget.initialHint ?? '');
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    _hintCtrl.dispose();
    super.dispose();
  }

  void _submitPassphrase() {
    if (_passCtrl.text.isEmpty) {
      setState(() => _error = 'Enter a non-empty passphrase.');
      return;
    }
    final trimmedHint = _hintCtrl.text.trim();
    Navigator.pop(
      context,
      PassphrasePromptResult(
        passphrase: _passCtrl.text,
        hint: trimmedHint.isEmpty ? null : trimmedHint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _VaultDialogShell(
      dialogKey: widget.dialogKey,
      title: widget.title,
      error: _error,
      submitKey: widget.submitKey,
      submitLabel: widget.submitLabel,
      onSubmit: _submitPassphrase,
      children: [
        if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
          Text(
            widget.subtitle!,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 8),
        ],
        if (widget.keyHint != null && widget.keyHint!.trim().isNotEmpty) ...[
          Text(
            'Key Hint: ${widget.keyHint}',
            style: TextStyle(color: AppTheme.gold, fontSize: 12),
          ),
          const SizedBox(height: 8),
        ],
        if (widget.showPlatformOption) ...[
          ElevatedButton.icon(
            key: widget.platformBtnKey,
            onPressed: () => Navigator.pop(
              context,
              const PassphrasePromptResult(usePlatform: true),
            ),
            icon: const Icon(PIcons.fingerprint_rounded),
            label: Text(
              'Unlock with ${widget.platformLabel ?? "Device Lock"}',
            ),
          ),
          const SizedBox(height: 10),
        ],
        _PassphraseField(
          fieldKey: widget.fieldKey,
          controller: _passCtrl,
          label: widget.fieldLabel,
          obscure: _obscure,
          onToggleObscure: () => setState(() => _obscure = !_obscure),
          onClearError: () {
            if (_error != null) setState(() => _error = null);
          },
          onSubmit: _submitPassphrase,
        ),
        if (widget.includeHintField) ...[
          const SizedBox(height: 8),
          TextField(
            key: widget.hintFieldKey,
            controller: _hintCtrl,
            decoration: const InputDecoration(labelText: 'Optional Key Hint'),
          ),
        ],
      ],
    );
  }
}

class _EncryptItemDialog extends StatefulWidget {
  final String scopeKind;
  final String label;
  final VaultSecurityStatus vaultStatus;
  final PlatformSecurityCapabilities platSecCaps;

  const _EncryptItemDialog({
    required this.scopeKind,
    required this.label,
    required this.vaultStatus,
    required this.platSecCaps,
  });

  @override
  State<_EncryptItemDialog> createState() => _EncryptItemDialogState();
}

class _EncryptItemDialogState extends State<_EncryptItemDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  late String _mode;
  bool _obscure = true;
  String? _error;

  bool get _canUseVaultKey =>
      widget.vaultStatus.vaultEncrypted && widget.vaultStatus.unlocked;

  @override
  void initState() {
    super.initState();
    _mode = _canUseVaultKey
        ? 'vault_key'
        : (widget.platSecCaps.supported ? 'platform' : 'passphrase');
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_mode == 'passphrase') {
      if (_passCtrl.text.isEmpty) {
        setState(() => _error = 'Enter a non-empty passphrase.');
        return;
      }
      if (_confirmCtrl.text.isNotEmpty &&
          _passCtrl.text != _confirmCtrl.text) {
        setState(() => _error = 'Passphrases do not match.');
        return;
      }
    }
    Navigator.pop(
      context,
      EncryptItemResult(
        mode: _mode,
        passphrase: _mode == 'passphrase' ? _passCtrl.text : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    void clearErr() {
      if (_error != null) setState(() => _error = null);
    }

    return _VaultDialogShell(
      dialogKey: const Key('encrypt_item_dialog'),
      title: 'Encrypt ${widget.label}',
      crossAxisAlignment: CrossAxisAlignment.start,
      error: _error,
      submitKey: const Key('encrypt_item_confirm_btn'),
      submitLabel: 'Encrypt',
      onSubmit: _submit,
      children: [
        Text(
          'Encrypt this ${widget.scopeKind} independently from the rest of the Vault.',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        _ModeChoiceGroup(
          selectedMode: _mode,
          options: [
            if (_canUseVaultKey) ('vault_key', 'Vault Key'),
            if (widget.platSecCaps.supported)
              ('platform', widget.platSecCaps.label),
            ('passphrase', 'Passphrase'),
          ],
          onSelected: (m) => setState(() {
            _mode = m;
            _error = null;
          }),
        ),
        if (_mode == 'passphrase') ...[
          const SizedBox(height: 10),
          _PassphraseField(
            fieldKey: const Key('encrypt_item_passphrase_field'),
            controller: _passCtrl,
            label: 'Item Passphrase',
            obscure: _obscure,
            onToggleObscure: () => setState(() => _obscure = !_obscure),
            onClearError: clearErr,
          ),
          const SizedBox(height: 8),
          _PassphraseField(
            fieldKey: const Key('encrypt_item_confirm_field'),
            controller: _confirmCtrl,
            label: 'Confirm Passphrase (optional)',
            obscure: _obscure,
            onClearError: clearErr,
            onSubmit: _submit,
          ),
        ],
      ],
    );
  }
}

class _ManualPathDialog extends StatefulWidget {
  final String title;
  final String label;
  final String initialPath;
  final String confirmText;

  const _ManualPathDialog({
    required this.title,
    required this.label,
    required this.initialPath,
    required this.confirmText,
  });

  @override
  State<_ManualPathDialog> createState() => _ManualPathDialogState();
}

class _ManualPathDialogState extends State<_ManualPathDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialPath);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _VaultDialogShell(
      title: widget.title,
      submitKey: const Key('backup_manual_path_confirm_btn'),
      submitLabel: widget.confirmText,
      onSubmit: () => Navigator.pop(context, _ctrl.text.trim()),
      children: [
        TextField(
          key: const Key('backup_manual_path_field'),
          controller: _ctrl,
          style: TextStyle(color: AppTheme.text, fontSize: 12),
          decoration: InputDecoration(labelText: widget.label),
        ),
      ],
    );
  }
}
