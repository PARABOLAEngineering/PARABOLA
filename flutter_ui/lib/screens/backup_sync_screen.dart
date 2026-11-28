import 'dart:io';

import 'package:flutter/material.dart';

import '../accessibility/astro_semantics.dart';
import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/cloud_backup_service.dart';
import '../services/notification_bus_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/vault_lock_gate.dart';
import '../widgets/vault_security_dialogs.dart';

/// Unified Apple HIG Backup & Cloud Sync Studio supporting:
/// 1. Manual offline `.parabola-backup` file export/import & local snapshot rotation
/// 2. Apple iCloud Drive / Ubiquity Container backup & restore (iOS & macOS)
/// 3. Google Drive (100% FOSS OAuth 2.0 PKCE + REST v3 API, and Android SAF /
///    desktop synced Google Drive folders)
class BackupAndSyncScreen extends StatefulWidget {
  final String? initialRestoreFilePath;
  final int initialTab;

  const BackupAndSyncScreen({
    super.key,
    this.initialRestoreFilePath,
    this.initialTab = 0,
  });

  @override
  State<BackupAndSyncScreen> createState() => _BackupAndSyncScreenState();
}

class _BackupAndSyncScreenState extends State<BackupAndSyncScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  late final TextEditingController _clientIdCtrl;

  Map<String, dynamic>? _status;
  Map<String, dynamic> _icloudStatus = const {};
  List<CloudBackupItem> _icloudBackups = const [];
  Map<String, dynamic> _safStatus = const {};
  List<Map<String, dynamic>> _safBackups = const [];
  List<CloudBackupItem> _gdriveBackups = const [];
  List<Map<String, dynamic>> _trashItems = const [];
  VaultSecurityStatus _secStatus = const VaultSecurityStatus();
  PlatformSecurityCapabilities _platSecCaps =
      const PlatformSecurityCapabilities();
  List<Map<String, dynamic>> _vaultCases = const [];

  bool _includeMedia = true;
  bool _autoIcloudBackup = false;
  bool _gdriveAppData = false;
  bool _encryptArchive = false;
  bool _secDefaultSynced = false;
  String _archiveAuthSource = 'vault_key'; // 'vault_key' | 'platform' | 'passphrase'
  String? _archiveCustomPassphrase;
  String? _archiveKeyHint;
  bool _selectiveScope = false;
  final Set<String> _selectedCaseIds = <String>{};
  final Set<String> _selectedChartIds = <String>{};
  final Set<String> _selectedNoteIds = <String>{};
  final Set<String> _selectedZrIds = <String>{};
  bool _includePrefsInSelective = true;
  bool _busy = false;
  String? _busyMessage;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
    _clientIdCtrl = TextEditingController(
      text: CloudBackupService.instance.defaultGoogleDriveClientId,
    );
    _refreshAll();
    if (widget.initialRestoreFilePath != null &&
        widget.initialRestoreFilePath!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _previewAndRestoreFile(widget.initialRestoreFilePath!);
        }
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _clientIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshAll() async {
    final svc = CloudBackupService.instance;
    final st = svc.loadVaultStatus();
    if (st != null) {
      final cfg = (st['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
      _includeMedia = cfg['includeMedia'] != false;
      _autoIcloudBackup =
          cfg['preferredProvider'] == 'icloud' && cfg['autoBackupEnabled'] == true;
      _gdriveAppData = cfg['googleDriveUseAppData'] == true;
      final savedCid = (cfg['googleDriveClientId'] as String?)?.trim() ?? '';
      if (savedCid.isNotEmpty && _clientIdCtrl.text.trim().isEmpty) {
        _clientIdCtrl.text = savedCid;
      }
    }

    final icStatus = await ParabolaPlatformService.instance.getICloudStatus();
    final icList = await svc.listICloudBackups();
    final safSt = await ParabolaPlatformService.instance.getCloudFolderStatus();
    final safList = safSt['configured'] == true
        ? await ParabolaPlatformService.instance.listCloudFolderBackups()
        : const <Map<String, dynamic>>[];

    List<CloudBackupItem> gdList = const [];
    if (svc.googleDrive.isSignedIn) {
      try {
        gdList = await svc.googleDrive.listBackups();
      } catch (_) {}
    }

    List<Map<String, dynamic>> trashList = const [];
    VaultSecurityStatus secStatus = _secStatus;
    List<Map<String, dynamic>> vaultCases = _vaultCases;
    if (ParabolaBridge.isAvailable) {
      try {
        trashList = ParabolaBridge().listTrash();
      } catch (_) {}
      try {
        secStatus = VaultSecurityController.instance.refreshStatus();
      } catch (_) {}
      try {
        vaultCases = ParabolaBridge().listCases();
      } catch (_) {}
    }
    final platCaps = await ParabolaPlatformService.instance
        .getPlatformSecurityCapabilities();

    if (!mounted) return;
    setState(() {
      _status = st;
      _icloudStatus = icStatus;
      _icloudBackups = icList;
      _safStatus = safSt;
      _safBackups = safList;
      _gdriveBackups = gdList;
      _trashItems = trashList;
      _secStatus = secStatus;
      _platSecCaps = platCaps;
      _vaultCases = vaultCases;
      if (!_secDefaultSynced) {
        _secDefaultSynced = true;
        _encryptArchive = secStatus.encryptBackupsByDefault;
        _archiveAuthSource = secStatus.vaultEncrypted
            ? 'vault_key'
            : (platCaps.supported ? 'platform' : 'passphrase');
      }
    });
  }

  void _saveSettingsPatch({
    String? preferredProvider,
    bool? autoBackupEnabled,
    bool? includeMedia,
    String? cloudFolderPath,
    String? googleDriveClientId,
    bool? googleDriveUseAppData,
  }) {
    final cur =
        (_status?['settings'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final next = <String, dynamic>{
      ...cur,
      if (preferredProvider != null) 'preferredProvider': preferredProvider,
      if (autoBackupEnabled != null) 'autoBackupEnabled': autoBackupEnabled,
      if (includeMedia != null) 'includeMedia': includeMedia,
      if (cloudFolderPath != null) 'cloudFolderPath': cloudFolderPath,
      if (googleDriveClientId != null) 'googleDriveClientId': googleDriveClientId,
      if (googleDriveUseAppData != null)
        'googleDriveUseAppData': googleDriveUseAppData,
    };
    try {
      final updated = CloudBackupService.instance.updateSettings(next);
      if (updated != null && mounted) {
        setState(() => _status = updated);
      }
    } catch (_) {}
  }

  void _showMessage(String msg, {bool isError = false}) {
    if (!mounted) return;
    announceForAccessibility(context, msg);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppTheme.error : null,
      ),
    );
  }

  Future<String?> _promptManualPathDialog({
    required String title,
    required String label,
    required String initialPath,
    required String confirmText,
  }) {
    return showManualPathDialog(
      context,
      title: title,
      label: label,
      initialPath: initialPath,
      confirmText: confirmText,
    );
  }

  Future<void> _runBusy(
    String message,
    String errorPrefix,
    Future<String?> Function() action,
  ) async {
    setState(() {
      _busy = true;
      _busyMessage = message;
    });
    try {
      final successMsg = await action();
      await _refreshAll();
      if (successMsg != null) _showMessage(successMsg);
    } catch (e) {
      _showMessage('$errorPrefix: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportManualBackupFile() async {
    final opts = await _prepareWriteBackupOptions();
    if (opts == null || !mounted) return;
    await _runBusy(
      'Packaging & computing BLAKE3 digest...',
      'Manual backup export failed',
      () async {
        final result = await CloudBackupService.instance.exportManualBackupToFile(
          options: opts,
          onNeedManualPath: (suggestedPath, fileName) async {
            if (!mounted) return null;
            return _promptManualPathDialog(
              title: 'Save Backup Archive',
              label: 'Destination .parabola-backup File Path',
              initialPath: suggestedPath,
              confirmText: 'Save Backup',
            );
          },
        );
        final hash8 = result.summary['hash8'] ?? '';
        final dest = result.exportedDestination;
        return (dest != null && dest.isNotEmpty)
            ? 'Exported backup (BLAKE3 $hash8) to $dest'
            : 'Local snapshot saved (BLAKE3 $hash8); external Save-As cancelled.';
      },
    );
  }

  Future<void> _shareBackupArchiveFile([String? existingPath]) async {
    final opts =
        existingPath == null ? await _prepareWriteBackupOptions() : null;
    if (existingPath == null && (opts == null || !mounted)) return;
    await _runBusy('Preparing shareable archive...', 'Share failed', () async {
      var path = existingPath;
      if (path == null && opts != null) {
        final snap = await CloudBackupService.instance.createLocalSnapshot(
          label: 'Shared Backup',
          options: opts,
        );
        path = snap['path'] as String?;
      }
      if (path == null) throw StateError('No backup archive available.');
      final ok = await ParabolaPlatformService.instance.shareNearby(
        path,
        mimeType: 'application/vnd.parabola.backup+json',
        title: 'Share PARABOLA Vault Backup',
      );
      return ok
          ? 'Opened OS share sheet for backup archive.'
          : 'Saved snapshot at $path';
    });
  }

  Future<void> _pickAndRestoreManualFile() async {
    String? path;
    final picked = await ParabolaPlatformService.instance.pickMediaFiles(
      allowMultiple: false,
    );
    if (picked.isNotEmpty) {
      path = picked.first.path;
    } else if (mounted) {
      path = await _promptManualPathDialog(
        title: 'Open Backup File',
        label: 'Path to .parabola-backup archive',
        initialPath: '',
        confirmText: 'Inspect Backup',
      );
    }
    if (path == null || path.trim().isEmpty) return;
    await _previewAndRestoreFile(path.trim());
  }

  Future<void> _previewAndRestoreFile(String archivePath) async {
    setState(() {
      _busy = true;
      _busyMessage = 'Verifying BLAKE3 checksum & archive structure...';
    });
    Map<String, dynamic> inspected;
    String? restorePassphrase;
    String? restorePlatformKeyB64;
    try {
      inspected = await CloudBackupService.instance.inspectBackupFileAsync(
        archivePath,
      );
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _showMessage('Backup verification failed: $e', isError: true);
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);

    while (inspected['locked'] == true) {
      final summaryHint = ((inspected['summary'] as Map?)?['keyHint'] as String?);
      final auth = await _promptEncryptedBackupAuthDialog(
        archivePath: archivePath,
        keyHint: summaryHint,
      );
      if (auth == null || !mounted) return;
      restorePassphrase = auth.passphrase;
      restorePlatformKeyB64 = auth.platformKeyB64;
      setState(() {
        _busy = true;
        _busyMessage = 'Decrypting and verifying encrypted backup...';
      });
      try {
        inspected = await CloudBackupService.instance.inspectBackupFileAsync(
          archivePath,
          passphrase: restorePassphrase,
          platformKeyB64: restorePlatformKeyB64,
        );
      } catch (e) {
        if (mounted) setState(() => _busy = false);
        _showMessage(
          e.toString().replaceFirst('Bad state: ', ''),
          isError: true,
        );
        continue;
      }
      if (!mounted) return;
      setState(() => _busy = false);
    }

    final summary =
        (inspected['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    final caseTitles = ((inspected['caseTitles'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    String selectedMode = 'merge';

    final confirmedMode = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          key: const Key('backup_restore_confirm_dialog'),
          backgroundColor: AppTheme.surface,
          title: Row(
            children: [
              Icon(Icons.verified_user_rounded, color: AppTheme.success, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Verified Vault Backup',
                  style: TextStyle(color: AppTheme.text, fontSize: 16),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pillBadge(
                      'BLAKE3 ${summary['hash8'] ?? ''}',
                      AppTheme.success,
                    ),
                    if (summary['encrypted'] == true)
                      _pillBadge(
                        'Encrypted (${summary['encryptionMode'] ?? 'passphrase'})',
                        AppTheme.warning,
                      ),
                    if (summary['selective'] == true)
                      _pillBadge(
                        summary['scopeSummary'] as String? ?? 'Selective Scope',
                        AppTheme.gold,
                      ),
                    _pillBadge(
                      '${summary['caseCount'] ?? 0} Cases • ${summary['chartCount'] ?? 0} Charts',
                      AppTheme.primary,
                    ),
                    _pillBadge(
                      '${summary['customThemeCount'] ?? 0} Themes • ${summary['mediaFileCount'] ?? 0} Media',
                      AppTheme.secondary,
                    ),
                    _pillBadge(
                      '${summary['userKnowledgeCount'] ?? 0} Custom KB • ${summary['userFactoidCount'] ?? 0} Notes',
                      AppTheme.gold,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'File: ${summary['fileName'] ?? archivePath}',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                if (caseTitles.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Cases included: ${caseTitles.take(8).join(', ')}${caseTitles.length > 8 ? '…' : ''}',
                    style: TextStyle(color: AppTheme.text, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Restore Strategy',
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('restore_mode_merge_chip'),
                      label: const Text('Merge (Safe)'),
                      selected: selectedMode == 'merge',
                      onSelected: (_) => setDlgState(() => selectedMode = 'merge'),
                    ),
                    ChoiceChip(
                      key: const Key('restore_mode_replace_chip'),
                      label: const Text('Replace All (Snapshots First)'),
                      selected: selectedMode == 'replace',
                      onSelected: (_) => setDlgState(() => selectedMode = 'replace'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  selectedMode == 'merge'
                      ? 'Keeps your existing Cases & custom themes and merges non-colliding entries from the backup.'
                      : 'Saves a local pre-restore safety snapshot first, then replaces your Vault with the backup contents.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              key: const Key('backup_confirm_restore_btn'),
              onPressed: () => Navigator.pop(ctx, selectedMode),
              icon: const Icon(Icons.restore_rounded, size: 17),
              label: const Text('Restore Vault'),
            ),
          ],
        ),
      ),
    );

    if (confirmedMode == null) return;
    setState(() {
      _busy = true;
      _busyMessage = 'Restoring Vault data ($confirmedMode mode)...';
    });
    try {
      final report = await CloudBackupService.instance.restoreFromBackupFileAsync(
        archivePath,
        mode: confirmedMode,
        passphrase: restorePassphrase,
        platformKeyB64: restorePlatformKeyB64,
      );
      AppThemeController.instance.syncFromRust();
      VaultSecurityController.instance.refreshStatus();
      await NotificationBusService.instance.evaluateNow(dispatchOsAlerts: false);
      await _refreshAll();
      final cCount = report['restoredCases'] ?? 0;
      final chCount = report['restoredCharts'] ?? 0;
      final kbCount = report['restoredUserKnowledge'] ?? 0;
      _showMessage(
        'Restored $cCount cases, $chCount charts & $kbCount custom KB entries ($confirmedMode mode).',
      );
    } catch (e) {
      _showMessage('Restore failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createLocalSnapshot() async {
    final opts = await _prepareWriteBackupOptions();
    if (opts == null || !mounted) return;
    await _runBusy('Creating local Vault snapshot...', 'Snapshot failed',
        () async {
      final snap = await CloudBackupService.instance.createLocalSnapshot(
        options: opts,
      );
      return 'Created local snapshot ${snap['fileName']} (BLAKE3 ${snap['hash8']}).';
    });
  }

  Future<void> _runICloudBackup() async {
    final opts = await _prepareWriteBackupOptions();
    if (opts == null || !mounted) return;
    await _runBusy(
        'Uploading Vault backup to iCloud...', 'iCloud backup unavailable',
        () async {
      await CloudBackupService.instance.backupToICloud(options: opts);
      return 'Backed up Vault to Apple iCloud.';
    });
  }

  Future<void> _restoreICloudItem(CloudBackupItem item) async {
    setState(() {
      _busy = true;
      _busyMessage = 'Fetching "${item.name}" from iCloud...';
    });
    try {
      final localPath = await CloudBackupService.instance
          .downloadICloudBackupForRestore(item);
      if (mounted) setState(() => _busy = false);
      await _previewAndRestoreFile(localPath);
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _showMessage('Could not download iCloud backup: $e', isError: true);
    }
  }

  Future<void> _pickDriveSyncFolder() async {
    if (ParabolaPlatformService.instance.isAndroid) {
      final res = await ParabolaPlatformService.instance.pickCloudFolder();
      if (res != null) {
        await _refreshAll();
        _showMessage('Linked Android Drive / Cloud Folder: ${res['name']}');
      }
      return;
    }
    final chosen = await ParabolaPlatformService.instance.pickDirectory();
    if (chosen != null && chosen.isNotEmpty) {
      _saveSettingsPatch(
        preferredProvider: 'cloud_folder',
        cloudFolderPath: chosen,
      );
      await _refreshAll();
      _showMessage('Linked sync folder: $chosen');
    } else if (mounted) {
      final manual = await _promptManualPathDialog(
        title: 'Set Google Drive Sync Folder',
        label: 'Local Google Drive / Sync Directory Path',
        initialPath: '',
        confirmText: 'Link Folder',
      );
      if (manual != null && manual.isNotEmpty) {
        _saveSettingsPatch(
          preferredProvider: 'cloud_folder',
          cloudFolderPath: manual,
        );
        await _refreshAll();
      }
    }
  }

  Future<void> _syncToDriveFolder() async {
    final opts = await _prepareWriteBackupOptions();
    if (opts == null || !mounted) return;
    await _runBusy(
        'Writing backup to Drive sync folder...', 'Folder sync failed',
        () async {
      if (ParabolaPlatformService.instance.isAndroid &&
          _safStatus['configured'] == true) {
        await CloudBackupService.instance.backupToAndroidSafCloudFolder(
          options: opts,
        );
        return 'Saved backup to Android Storage Access Framework folder.';
      }
      if (opts.encrypt || _selectiveScope) {
        final folder =
            (_status?['settings'] as Map?)?['cloudFolderPath'] as String?;
        final targetPath = (folder != null && folder.trim().isNotEmpty)
            ? '${folder.trim()}${Platform.pathSeparator}parabola_drive_${DateTime.now().toUtc().millisecondsSinceEpoch}.parabola-backup'
            : null;
        final snap = ParabolaBridge().createVaultBackup(
          outputPath: targetPath,
          providerTag: 'google_drive',
          includeMedia: opts.includeMedia,
          encrypt: opts.encrypt,
          passphrase: opts.passphrase,
          useVaultKey: opts.useVaultKey,
          platformKeyB64: opts.platformKeyB64,
          keyHint: opts.keyHint,
          caseIds: opts.caseIds,
          chartIds: opts.chartIds,
          noteIds: opts.noteIds,
          zrIds: opts.zrIds,
          includePreferences: opts.includePreferences,
        );
        return 'Synced backup ${snap?['fileName'] ?? ''} (BLAKE3 ${snap?['hash8'] ?? ''}).';
      }
      final summary = ParabolaBridge().syncCloudFolderBackup(
        providerTag: 'google_drive',
        includeMedia: _includeMedia,
      );
      return 'Synced backup ${summary?['fileName'] ?? ''} (BLAKE3 ${summary?['hash8'] ?? ''}).';
    });
  }

  Future<void> _connectGoogleDriveOAuth() async {
    final cid = _clientIdCtrl.text.trim();
    if (cid.isEmpty) {
      _showMessage(
        'Enter your Google OAuth 2.0 Client ID or use "Paste OAuth Token" / Sync Folder.',
        isError: true,
      );
      return;
    }
    _saveSettingsPatch(
      googleDriveClientId: cid,
      googleDriveUseAppData: _gdriveAppData,
    );
    await _runBusy('Waiting for Google Drive browser authorization...',
        'Google Drive sign-in failed', () async {
      await CloudBackupService.instance.googleDrive.signInWithLoopbackPkce(
        clientId: cid,
        useAppDataFolder: _gdriveAppData,
      );
      return 'Connected Google Drive via OAuth 2.0 PKCE.';
    });
  }

  Future<void> _connectGoogleDriveManualToken() async {
    final tok = await _promptManualPathDialog(
      title: 'Paste Google Drive OAuth Access Token',
      label: 'Bearer Access Token (ya29...)',
      initialPath: '',
      confirmText: 'Connect',
    );
    if (tok == null || tok.isEmpty) return;
    CloudBackupService.instance.googleDrive.connectWithAccessToken(
      accessToken: tok,
      clientId: _clientIdCtrl.text.trim(),
      useAppDataFolder: _gdriveAppData,
    );
    await _refreshAll();
    _showMessage('Connected Google Drive session token.');
  }

  Future<void> _uploadToGoogleDriveApi() async {
    final opts = await _prepareWriteBackupOptions();
    if (opts == null || !mounted) return;
    await _runBusy(
        'Uploading Vault backup to Google Drive...', 'Google Drive upload failed',
        () async {
      final uploaded = await CloudBackupService.instance
          .uploadBackupToGoogleDriveApi(options: opts);
      return 'Uploaded ${uploaded.name} to Google Drive (${uploaded.blake3Hash8 ?? "verified"}).';
    });
  }

  Future<void> _restoreFromGoogleDriveApi(CloudBackupItem item) async {
    setState(() {
      _busy = true;
      _busyMessage = 'Downloading "${item.name}" from Google Drive...';
    });
    try {
      final tmpPath = await CloudBackupService.instance.googleDrive
          .downloadBackupToTemp(item.id, item.name);
      if (mounted) setState(() => _busy = false);
      await _previewAndRestoreFile(tmpPath);
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _showMessage('Google Drive download failed: $e', isError: true);
    }
  }

  Widget _pillBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildVaultHeaderCard() {
    final st = _status;
    final cases = st?['caseCount'] ?? 0;
    final charts = st?['chartCount'] ?? 0;
    final notes = st?['noteCount'] ?? 0;
    final media = st?['mediaFileCount'] ?? 0;
    final themes = st?['customThemeCount'] ?? 0;
    final watches = st?['patternWatchCount'] ?? 0;
    final customKb = st?['userKnowledgeCount'] ?? 0;
    final customFactoids = st?['userFactoidCount'] ?? 0;
    final settings = (st?['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final lastUtc = settings['lastBackupUtc'] as String?;
    final lastProvider = settings['lastBackupProvider'] as String?;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'PARABOLA VAULT INVENTORY',
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _pillBadge('$cases Cases', AppTheme.primary),
                _pillBadge('$charts Charts', AppTheme.secondary),
                _pillBadge('$notes Notes', AppTheme.success),
                _pillBadge('$media Media Files', AppTheme.gold),
                _pillBadge('$themes Themes • $watches Watches', AppTheme.textMuted),
                _pillBadge('$customKb Custom KB • $customFactoids KB Notes', AppTheme.primary),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Includes cases, charts, themes, tradition lenses, wallpapers & custom Knowledgebase entries.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
            ),
            if (lastUtc != null && lastUtc.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Last backup: $lastUtc (${lastProvider ?? "local"})',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
            ],
            const SizedBox(height: 4),
            SwitchListTile(
              key: const Key('backup_include_media_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Include Case Media Attachments',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Turn off for fast chart/theme-only archives.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
              value: _includeMedia,
              onChanged: (v) {
                setState(() => _includeMedia = v);
                _saveSettingsPatch(includeMedia: v);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManualFileTab() {
    final locals = ((_status?['localBackups'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();

    return SingleChildScrollView(
      key: const Key('backup_manual_tab_list'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildVaultHeaderCard(),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'OFFLINE MANUAL FILE BACKUP',
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Export your entire Vault—Cases, charts, notes, ZR logs, custom themes, pattern watches, and optional media—to a single BLAKE3-verified .parabola-backup file with zero cloud account required.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        key: const Key('manual_export_file_btn'),
                        onPressed: _busy ? null : _exportManualBackupFile,
                        icon: const Icon(Icons.save_alt_rounded, size: 18),
                        label: const Text('Export Backup to File'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('manual_import_file_btn'),
                        onPressed: _busy ? null : _pickAndRestoreManualFile,
                        icon: const Icon(Icons.restore_page_rounded, size: 18),
                        label: const Text('Restore from File'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('manual_share_file_btn'),
                        onPressed: _busy ? null : () => _shareBackupArchiveFile(),
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: Text(ParabolaPlatformService.instance.nearbyShareLabel),
                      ),
                      OutlinedButton.icon(
                        key: const Key('local_snapshot_create_btn'),
                        onPressed: _busy ? null : _createLocalSnapshot,
                        icon: const Icon(Icons.inventory_2_outlined, size: 18),
                        label: const Text('Quick Local Snapshot'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          _buildVaultSecurityCard(),
          const SizedBox(height: 10),
          _buildBackupArchiveOptionsCard(),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('backup_open_lan_sync_card'),
              leading: Icon(Icons.devices_rounded, color: AppTheme.primary),
              title: Text(
                'LAN Sync & Unlimited Device Pairing',
                style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Pair any number of devices with PARABOLA installed — phones, '
                'tablets, desktops and servers — over local WebSocket for remote '
                'chart open and two-way Vault sync. Coming next: live '
                'collaboration and integrated content creation across paired devices.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pushNamed(context, '/lan_sync'),
            ),
          ),
          const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            'LOCAL SNAPSHOTS (${locals.length})',
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (locals.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'No local snapshots yet. Tap "Export Backup to File" or "Quick Local Snapshot".',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ),
          )
        else
          ...locals.map((b) {
            final path = (b['path'] as String?) ?? '';
            final name = (b['fileName'] as String?) ?? 'backup.parabola-backup';
            final hash8 = (b['hash8'] as String?) ?? '';
            final kb = (((b['sizeBytes'] as num?)?.toInt() ?? 0) / 1024.0)
                .toStringAsFixed(1);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.archive_rounded, color: AppTheme.primary, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            name,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        _pillBadge(hash8, AppTheme.success),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${b['caseCount'] ?? 0} cases • ${b['chartCount'] ?? 0} charts • $kb KB • ${b['createdUtc'] ?? ''}',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _previewAndRestoreFile(path),
                          icon: const Icon(Icons.restore_rounded, size: 15),
                          label: const Text('Restore'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _shareBackupArchiveFile(path),
                          icon: const Icon(Icons.share_rounded, size: 15),
                          label: const Text('Share'),
                        ),
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final name =
                                      path.split('/').last.split('\\').last;
                                  final confirmed =
                                      await confirmDestructiveAction(
                                    context,
                                    title: 'Delete Local Snapshot?',
                                    message:
                                        'Permanently delete backup archive "$name"?',
                                    confirmLabel: 'Delete Permanently',
                                    isPermanent: true,
                                  );
                                  if (!confirmed) return;
                                  ParabolaBridge().deleteLocalBackup(path);
                                  await _refreshAll();
                                },
                          icon: Icon(Icons.delete_outline, color: AppTheme.error, size: 16),
                          label: Text('Delete', style: TextStyle(color: AppTheme.error)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildICloudTab() {
    final signedIn = _icloudStatus['signedIn'] == true;
    final available = _icloudStatus['available'] == true;
    final containerPath = (_icloudStatus['containerPath'] as String?) ?? '';

    return ListView(
      key: const Key('backup_icloud_tab_list'),
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud_done_rounded, color: AppTheme.secondary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'APPLE ICLOUD DRIVE',
                        style: TextStyle(
                          color: AppTheme.secondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    _pillBadge(
                      signedIn || _icloudBackups.isNotEmpty
                          ? 'Available'
                          : (ParabolaPlatformService.instance.isApple
                              ? 'Picker Fallback'
                              : 'Apple Devices / Sync Folder'),
                      available ? AppTheme.success : AppTheme.warning,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  ParabolaPlatformService.instance.isApple
                      ? (containerPath.isNotEmpty
                          ? 'Private iCloud container active ($containerPath). Backups sync automatically across your signed-in iPhone, iPad, and Mac.'
                          : 'On iOS/macOS without a provisioned iCloud entitlement, backing up opens the native Files / iCloud Drive Save sheet directly.')
                      : 'On non-Apple OSes you can mirror backups to an exported .parabola-backup file or configure PARABOLA_ICLOUD_DIR, then restore seamlessly on iOS/macOS.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  key: const Key('icloud_auto_backup_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Prefer iCloud as Auto-Backup Destination',
                    style: TextStyle(color: AppTheme.text, fontSize: 13),
                  ),
                  value: _autoIcloudBackup,
                  onChanged: (v) {
                    setState(() => _autoIcloudBackup = v);
                    _saveSettingsPatch(
                      preferredProvider: v ? 'icloud' : 'none',
                      autoBackupEnabled: v,
                    );
                  },
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  key: const Key('icloud_backup_now_btn'),
                  onPressed: _busy ? null : _runICloudBackup,
                  icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                  label: const Text('Back Up Vault to iCloud Now'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            'ICLOUD ARCHIVES (${_icloudBackups.length})',
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_icloudBackups.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'No iCloud backups listed yet.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ),
          )
        else
          ...List.generate(_icloudBackups.length, (i) {
            final item = _icloudBackups[i];
            final kb = (item.sizeBytes / 1024.0).toStringAsFixed(1);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.cloud_rounded, color: AppTheme.primary),
                title: Text(
                  item.name,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '$kb KB • ${item.modifiedUtc}',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    IconButton(
                      key: Key('icloud_restore_$i'),
                      tooltip: 'Download & Restore',
                      icon: Icon(Icons.restore_rounded, color: AppTheme.success),
                      onPressed: _busy ? null : () => _restoreICloudItem(item),
                    ),
                    IconButton(
                      key: Key('icloud_delete_$i'),
                      tooltip: 'Delete iCloud Archive',
                      icon: Icon(Icons.delete_outline, color: AppTheme.error),
                      onPressed: _busy
                          ? null
                          : () async {
                              final confirmed = await confirmDestructiveAction(
                                context,
                                title: 'Delete iCloud Archive?',
                                message:
                                    'Permanently delete "${item.name}" from iCloud Drive?',
                                confirmLabel: 'Delete Permanently',
                                isPermanent: true,
                              );
                              if (!confirmed) return;
                              await ParabolaPlatformService.instance
                                  .deleteICloudBackup(item.id);
                              await _refreshAll();
                            },
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildGoogleDriveTab() {
    final svc = CloudBackupService.instance;
    final gdClient = svc.googleDrive;
    final detected = ((_status?['detectedCloudFolders'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();
    final configuredFolder =
        ((_status?['settings'] as Map?)?['cloudFolderPath'] as String?) ?? '';
    final safConfigured = _safStatus['configured'] == true;

    return ListView(
      key: const Key('backup_gdrive_tab_list'),
      padding: const EdgeInsets.all(16),
      children: [
        // Option A: Android SAF Drive / Desktop Google Drive Folder Sync
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SYNC FOLDER (SAF / NEXTCLOUD / DRIVE — FOSS)',
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  ParabolaPlatformService.instance.isAndroid
                      ? 'Uses standard Android Storage Access Framework (F-Droid compliant). Select "My Drive" in Google Drive or any cloud provider folder.'
                      : 'Works automatically with Google Drive for Desktop, Nextcloud, Syncthing, or any synced directory.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                if (safConfigured)
                  Text(
                    'SAF Folder Linked: ${_safStatus['name'] ?? _safStatus['uri']}',
                    style: TextStyle(color: AppTheme.success, fontSize: 12),
                  )
                else if (configuredFolder.isNotEmpty)
                  Text(
                    'Linked Folder: $configuredFolder',
                    style: TextStyle(color: AppTheme.success, fontSize: 12),
                  )
                else if (detected.isNotEmpty)
                  Text(
                    'Detected: ${detected.map((d) => d['path']).join(', ')}',
                    style: TextStyle(color: AppTheme.primaryText, fontSize: 12),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('gdrive_pick_folder_btn'),
                      onPressed: _busy ? null : _pickDriveSyncFolder,
                      icon: const Icon(Icons.folder_open_rounded, size: 17),
                      label: const Text('Choose Drive / Sync Folder'),
                    ),
                    ElevatedButton.icon(
                      key: const Key('gdrive_folder_backup_btn'),
                      onPressed: _busy ? null : _syncToDriveFolder,
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: const Text('Sync to Folder Now'),
                    ),
                  ],
                ),
                if (_safBackups.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ...List.generate(_safBackups.length, (i) {
                    final sb = _safBackups[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        (sb['name'] as String?) ?? 'backup.parabola-backup',
                        style: TextStyle(color: AppTheme.text, fontSize: 12),
                      ),
                      trailing: TextButton(
                        key: Key('gdrive_folder_restore_$i'),
                        onPressed: _busy
                            ? null
                            : () async {
                                final staged = await ParabolaPlatformService
                                    .instance
                                    .stageCloudFolderBackup(
                                  documentId: (sb['identifier'] as String?) ?? '',
                                  fileName:
                                      (sb['name'] as String?) ?? 'restore.parabola-backup',
                                );
                                if (staged != null) {
                                  await _previewAndRestoreFile(staged);
                                }
                              },
                        child: const Text('Restore'),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Option B: Direct Google Drive REST API v3 with OAuth 2.0 PKCE
        if (ParabolaFeatureGates.directCloudOAuthEnabled)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.add_to_drive_rounded,
                          color: AppTheme.primary, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'DIRECT GOOGLE DRIVE API (OAUTH 2.0 PKCE)',
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ),
                      _pillBadge(
                        gdClient.isSignedIn ? 'Connected' : 'Disconnected',
                        gdClient.isSignedIn
                            ? AppTheme.success
                            : AppTheme.textMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('gdrive_client_id_field'),
                    controller: _clientIdCtrl,
                    style: TextStyle(color: AppTheme.text, fontSize: 12),
                    decoration: const InputDecoration(
                      labelText:
                          'Google OAuth 2.0 Client ID (Desktop / Loopback)',
                      hintText: 'xxxxxxx.apps.googleusercontent.com',
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    key: const Key('gdrive_appdata_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Use Hidden App Data Folder (drive.appdata)',
                      style: TextStyle(color: AppTheme.text, fontSize: 12),
                    ),
                    subtitle: Text(
                      'Off = stores inside visible "PARABOLA Backups" Drive folder (drive.file).',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                    value: _gdriveAppData,
                    onChanged: (v) {
                      setState(() => _gdriveAppData = v);
                      _saveSettingsPatch(googleDriveUseAppData: v);
                    },
                  ),
                  const SizedBox(height: 8),
                  if (!gdClient.isSignedIn)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          key: const Key('gdrive_oauth_connect_btn'),
                          onPressed: _busy ? null : _connectGoogleDriveOAuth,
                          icon: const Icon(Icons.login_rounded, size: 17),
                          label: const Text('Connect Google Drive'),
                        ),
                        OutlinedButton.icon(
                          key: const Key('gdrive_manual_token_btn'),
                          onPressed:
                              _busy ? null : _connectGoogleDriveManualToken,
                          icon: const Icon(Icons.key_rounded, size: 17),
                          label: const Text('Paste OAuth Token'),
                        ),
                      ],
                    )
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          key: const Key('gdrive_api_upload_btn'),
                          onPressed: _busy ? null : _uploadToGoogleDriveApi,
                          icon:
                              const Icon(Icons.cloud_upload_rounded, size: 17),
                          label: const Text('Upload Vault to Google Drive'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _refreshAll,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('Refresh List'),
                        ),
                        TextButton(
                          key: const Key('gdrive_sign_out_btn'),
                          onPressed: _busy
                              ? null
                              : () {
                                  gdClient.signOut();
                                  _refreshAll();
                                },
                          child: Text(
                            'Disconnect',
                            style: TextStyle(color: AppTheme.error),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'REMOTE GOOGLE DRIVE BACKUPS (${_gdriveBackups.length})',
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_gdriveBackups.isEmpty)
                      Text(
                        'No remote backups found yet.',
                        style:
                            TextStyle(color: AppTheme.textMuted, fontSize: 12),
                      )
                    else
                      ..._gdriveBackups.map((item) {
                        final kb = (item.sizeBytes / 1024.0).toStringAsFixed(1);
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.cloud_queue_rounded,
                              color: AppTheme.primary),
                          title: Text(
                            item.name,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '$kb KB • ${item.blake3Hash8 ?? "verified"} • ${item.modifiedUtc}',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 11),
                          ),
                          trailing: Wrap(
                            spacing: 2,
                            children: [
                              IconButton(
                                key: Key('gdrive_restore_${item.id}'),
                                tooltip: 'Download & Restore',
                                icon: Icon(Icons.restore_rounded,
                                    color: AppTheme.success),
                                onPressed: _busy
                                    ? null
                                    : () => _restoreFromGoogleDriveApi(item),
                              ),
                              IconButton(
                                key: Key('gdrive_delete_${item.id}'),
                                tooltip: 'Delete Remote Backup',
                                icon: Icon(Icons.delete_outline,
                                    color: AppTheme.error),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        final confirmed =
                                            await confirmDestructiveAction(
                                          context,
                                          title: 'Delete Remote Backup?',
                                          message:
                                              'Permanently delete "${item.name}" from Google Drive?',
                                          confirmLabel: 'Delete Permanently',
                                          isPermanent: true,
                                        );
                                        if (!confirmed) return;
                                        await gdClient
                                            .deleteRemoteBackup(item.id);
                                        await _refreshAll();
                                      },
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _formatTrashKindLabel(String kind) {
    switch (kind) {
      case 'case':
        return 'CASE';
      case 'chart':
        return 'CHART';
      case 'chart_revision':
        return 'REVISION';
      case 'note':
        return 'NOTE';
      case 'zr_page':
        return 'ZR';
      case 'media':
        return 'MEDIA';
      default:
        return kind.toUpperCase();
    }
  }

  Color _trashKindColor(String kind) {
    switch (kind) {
      case 'case':
        return AppTheme.primary;
      case 'chart':
        return AppTheme.secondary;
      case 'chart_revision':
        return const Color(0xFFFF9F0A);
      case 'note':
        return const Color(0xFF30D158);
      case 'zr_page':
        return const Color(0xFF5E5CE6);
      case 'media':
        return const Color(0xFF64D2FF);
      default:
        return AppTheme.textMuted;
    }
  }

  String _formatBytesCompact(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  Future<void> _restoreFromTrash(Map<String, dynamic> item) async {
    final trashId = item['trashId'] as String? ?? '';
    final label = (item['itemLabel'] as String?) ?? 'Item';
    if (trashId.isEmpty || !ParabolaBridge.isAvailable) return;
    try {
      final res = ParabolaBridge().restoreTrashItem(trashId);
      await _refreshAll();
      if (!mounted) return;
      final renamed = res?['renamedDueToConflict'] == true;
      final msg = renamed
          ? 'Restored "$label" as a new copy (${res?['restoredItemId']}) to preserve existing data.'
          : 'Restored "$label" back into the Vault.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Restore failed: $e')));
    }
  }

  Future<void> _confirmAndRun({
    required String title,
    required String message,
    required String confirmLabel,
    required String errorPrefix,
    required String? Function() run,
  }) async {
    final confirmed = await confirmDestructiveAction(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      isPermanent: true,
    );
    if (!confirmed) return;
    try {
      final msg = run();
      await _refreshAll();
      if (!mounted || msg == null) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$errorPrefix: $e')));
    }
  }

  Future<void> _purgeFromTrash(Map<String, dynamic> item) async {
    final trashId = item['trashId'] as String? ?? '';
    final label = (item['itemLabel'] as String?) ?? 'Item';
    if (trashId.isEmpty || !ParabolaBridge.isAvailable) return;
    await _confirmAndRun(
      title: 'Delete "$label" Permanently?',
      message:
          'This removes "$label" from the Recovery Bin permanently and cannot be undone.',
      confirmLabel: 'Delete Permanently',
      errorPrefix: 'Purge failed',
      run: () {
        ParabolaBridge().purgeTrashItem(trashId);
        return null;
      },
    );
  }

  Future<void> _emptyAllTrash() async {
    if (_trashItems.isEmpty || !ParabolaBridge.isAvailable) return;
    await _confirmAndRun(
      title: 'Empty Recovery Bin permanently?',
      message:
          'Permanently erase all ${_trashItems.length} item(s) currently stored in the Recovery Bin? This cannot be undone.',
      confirmLabel: 'Empty Permanently',
      errorPrefix: 'Empty Bin failed',
      run: () {
        final count = ParabolaBridge().emptyTrash();
        return 'Emptied Recovery Bin ($count item(s)).';
      },
    );
  }

  Widget _buildRecoveryBinTab() {
    return ListView(
      key: const Key('recovery_bin_tab_view'),
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: AppTheme.surface,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.restore_from_trash_outlined,
                      color: AppTheme.secondary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Vault Recovery Bin',
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('trash_empty_all_btn'),
                      onPressed:
                          (_busy || _trashItems.isEmpty) ? null : _emptyAllTrash,
                      icon: Icon(
                        Icons.delete_forever_outlined,
                        size: 16,
                        color: _trashItems.isEmpty
                            ? AppTheme.textMuted
                            : AppTheme.error,
                      ),
                      label: Text(
                        'Empty Bin',
                        style: TextStyle(
                          color: _trashItems.isEmpty
                              ? AppTheme.textMuted
                              : AppTheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Deleted cases, charts, notes, ZR pages, and media are moved here instead of being erased. Overwritten charts also keep up to 50 automatic prior revisions.',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_trashItems.isEmpty)
          Card(
            color: AppTheme.surface,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: AppTheme.secondary,
                    size: 36,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Recovery Bin is Empty',
                    style: TextStyle(
                      color: AppTheme.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Deleted charts, notes, and pre-overwrite chart revisions will appear here automatically.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
          )
        else
          ...List.generate(_trashItems.length, (i) {
            final item = _trashItems[i];
            final kind = (item['kind'] as String?) ?? 'item';
            final label = (item['itemLabel'] as String?) ?? 'Untitled';
            final caseTitle = (item['caseTitle'] as String?) ?? '';
            final reason = (item['reason'] as String?) ?? 'deleted';
            final deletedUtc = (item['deletedUtc'] as String?) ?? '';
            final sizeBytes = (item['sizeBytes'] as num?)?.toInt() ?? 0;
            final badgeColor = _trashKindColor(kind);

            return Card(
              key: Key('trash_card_$i'),
              color: AppTheme.surface,
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _formatTrashKindLabel(kind),
                            style: TextStyle(
                              color: badgeColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (caseTitle.isNotEmpty && kind != 'case')
                          'Case: $caseTitle',
                        if (reason == 'overwritten')
                          'Prior revision snapshot'
                        else
                          'Soft-deleted',
                        _formatBytesCompact(sizeBytes),
                        if (deletedUtc.isNotEmpty) deletedUtc,
                      ].join(' • '),
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          key: Key('trash_restore_$i'),
                          onPressed:
                              _busy ? null : () => _restoreFromTrash(item),
                          icon: Icon(
                            Icons.restore_rounded,
                            size: 16,
                            color: AppTheme.success,
                          ),
                          label: const Text('Restore'),
                        ),
                        TextButton.icon(
                          key: Key('trash_purge_$i'),
                          onPressed: _busy ? null : () => _purgeFromTrash(item),
                          icon: Icon(
                            Icons.delete_outline,
                            size: 16,
                            color: AppTheme.error,
                          ),
                          label: Text(
                            'Purge',
                            style: TextStyle(color: AppTheme.error),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('backup_sync_screen'),
      appBar: AppBar(
        title: const Text('BACKUP & CLOUD SYNC'),
        actions: const [LanguageQuickToggleButton()],
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            const Tab(text: 'Manual File'),
            const Tab(text: 'iCloud'),
            Tab(
              text: ParabolaFeatureGates.directCloudOAuthEnabled
                  ? 'Google Drive'
                  : 'Sync Folder',
            ),
            Tab(
              text: _trashItems.isEmpty
                  ? 'Recovery Bin'
                  : 'Recovery Bin (${_trashItems.length})',
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_busy) ...[
            const LinearProgressIndicator(minHeight: 2),
            if (_busyMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _busyMessage!,
                        style: TextStyle(color: AppTheme.secondary, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildManualFileTab(),
                _buildICloudTab(),
                _buildGoogleDriveTab(),
                _buildRecoveryBinTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVaultSecurityCard() {
    final s = _secStatus;
    final encrypted = s.vaultEncrypted;
    final platDisplayLabel =
        _platSecCaps.supported ? _platSecCaps.label : 'Platform Lock';
    final authSummary = !encrypted
        ? 'Unencrypted (Plaintext Vault)'
        : s.hasPlatformUnlock && s.hasPassphraseUnlock
            ? '$platDisplayLabel + Custom Passphrase'
            : s.hasPlatformUnlock
                ? platDisplayLabel
                : 'Custom Passphrase (Argon2id + XChaCha20)';

    return Card(
      key: const Key('vault_security_card'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  encrypted
                      ? Icons.enhanced_encryption_rounded
                      : Icons.no_encryption_gmailerrorred_outlined,
                  color: encrypted ? AppTheme.success : AppTheme.warning,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'VAULT ENCRYPTION & SECURITY',
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                _pillBadge(
                  encrypted ? (s.unlocked ? 'UNLOCKED' : 'LOCKED') : 'OFF',
                  encrypted ? AppTheme.success : AppTheme.textMuted,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Mode: $authSummary • Auto-lock: ${s.autoLockMinutes == 0 ? "Off" : "${s.autoLockMinutes}m"}',
              style: TextStyle(color: AppTheme.text, fontSize: 12.5),
            ),
            const SizedBox(height: 4),
            Text(
              _platSecCaps.supported
                  ? 'Encrypt the full Vault using ${_platSecCaps.label} and/or a custom passphrase, or encrypt individual cases, charts, notes, calculations, ZR pages, and media inside any workspace.'
                  : 'Encrypt the full Vault using a custom passphrase (Argon2id + XChaCha20-Poly1305), or encrypt individual cases, charts, notes, calculations, ZR pages, and media inside any workspace.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!encrypted)
                  ElevatedButton.icon(
                    key: const Key('enable_vault_encryption_btn'),
                    onPressed: _busy ? null : _showEnableVaultEncryptionDialog,
                    icon: const Icon(Icons.lock_outline_rounded, size: 17),
                    label: const Text('Enable Vault Encryption'),
                  )
                else ...[
                  ElevatedButton.icon(
                    key: const Key('backup_lock_vault_now_btn'),
                    onPressed: _busy
                        ? null
                        : () {
                            NotificationBusService.instance.stop();
                            NotificationBusService.instance.clearCachedState();
                            final locked =
                                VaultSecurityController.instance.lockVaultNow();
                            if (mounted) setState(() => _secStatus = locked);
                          },
                    icon: const Icon(Icons.lock_clock_outlined, size: 17),
                    label: const Text('Lock Vault Now'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('change_vault_passphrase_btn'),
                    onPressed: _busy ? null : _showChangePassphraseDialog,
                    icon: const Icon(Icons.key_rounded, size: 17),
                    label: const Text('Change Passphrase / Mode'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('disable_vault_encryption_btn'),
                    onPressed: _busy ? null : _showDisableVaultEncryptionDialog,
                    icon: Icon(Icons.lock_open_rounded,
                        size: 17, color: AppTheme.error),
                    label: Text(
                      'Disable Encryption',
                      style: TextStyle(color: AppTheme.error),
                    ),
                  ),
                ],
              ],
            ),
            if (s.protectedItems.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Selectively Encrypted Items (${s.protectedItems.length})',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              ...s.protectedItems.map((item) {
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item.unlocked ? Icons.lock_open : Icons.lock_rounded,
                    size: 18,
                    color: item.unlocked ? AppTheme.success : AppTheme.warning,
                  ),
                  title: Text(
                    item.labelHint ?? '${item.scopeKind}: ${item.scopeKey}',
                    style: TextStyle(color: AppTheme.text, fontSize: 12.5),
                  ),
                  subtitle: Text(
                    '${item.scopeKind} • ${item.authMode} • ${item.unlocked ? "Unlocked in session" : "Locked"}',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  ),
                  trailing: TextButton(
                    key: Key('protected_item_btn_${item.scopeKey}'),
                    onPressed: _busy
                        ? null
                        : () async {
                            if (item.unlocked) {
                              ParabolaBridge().lockVaultItem(
                                scopeKind: item.scopeKind,
                                caseId: item.caseId,
                                itemId: item.itemId,
                              );
                              await _refreshAll();
                            } else {
                              await _unlockProtectedItemFlow(item);
                            }
                          },
                    child: Text(item.unlocked ? 'Lock' : 'Unlock'),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBackupArchiveOptionsCard() {
    final canUseVaultKey = _secStatus.vaultEncrypted && _secStatus.unlocked;
    final availableAuthSources = <String>[
      if (canUseVaultKey) 'vault_key',
      if (_platSecCaps.supported) 'platform',
      'passphrase',
    ];
    final safeAuthSource = availableAuthSources.contains(_archiveAuthSource)
        ? _archiveAuthSource
        : availableAuthSources.first;

    return Card(
      key: const Key('backup_encryption_scope_card'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ARCHIVE ENCRYPTION & SELECTIVE BACKUP SCOPE',
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              key: const Key('backup_encrypt_archive_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Encrypt Created Backups (.parabola-backup)',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Seals archive contents with XChaCha20-Poly1305 and strips plaintext case titles.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
              ),
              value: _encryptArchive,
              onChanged: (v) => setState(() => _encryptArchive = v),
            ),
            if (_encryptArchive) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (canUseVaultKey)
                    ChoiceChip(
                      key: const Key('backup_auth_vault_chip'),
                      label: const Text('Use Vault Key'),
                      selected: safeAuthSource == 'vault_key',
                      onSelected: (_) =>
                          setState(() => _archiveAuthSource = 'vault_key'),
                    ),
                  if (_platSecCaps.supported)
                    ChoiceChip(
                      key: const Key('backup_auth_platform_chip'),
                      label: Text(_platSecCaps.label),
                      selected: safeAuthSource == 'platform',
                      onSelected: (_) =>
                          setState(() => _archiveAuthSource = 'platform'),
                    ),
                  ChoiceChip(
                    key: const Key('backup_auth_passphrase_chip'),
                    label: const Text('Backup Passphrase'),
                    selected: safeAuthSource == 'passphrase',
                    onSelected: (_) =>
                        setState(() => _archiveAuthSource = 'passphrase'),
                  ),
                ],
              ),
              if (safeAuthSource == 'passphrase' &&
                  _archiveCustomPassphrase != null &&
                  _archiveCustomPassphrase!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      'Passphrase set (${_archiveKeyHint != null && _archiveKeyHint!.isNotEmpty ? "hint: $_archiveKeyHint" : "no hint"})',
                      style: TextStyle(color: AppTheme.success, fontSize: 11.5),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _promptSetArchivePassphraseDialog,
                      child: const Text('Change'),
                    ),
                  ],
                ),
              ],
            ],
            const Divider(height: 16),
            SwitchListTile(
              key: const Key('backup_selective_scope_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Selective Backup (Specific Cases, Charts, Notes or ZR)',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                _selectiveScope
                    ? '${_selectedCaseIds.length} cases, ${_selectedChartIds.length} charts, ${_selectedNoteIds.length} notes, ${_selectedZrIds.length} ZR selected'
                    : 'Currently backing up the complete Vault.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
              ),
              value: _selectiveScope,
              onChanged: (v) => setState(() => _selectiveScope = v),
            ),
            if (_selectiveScope) ...[
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Include UI themes, knowledge & pattern watches',
                  style: TextStyle(color: AppTheme.text, fontSize: 12.5),
                ),
                value: _includePrefsInSelective,
                onChanged: (v) =>
                    setState(() => _includePrefsInSelective = v != false),
              ),
              if (_vaultCases.isEmpty)
                Text(
                  'No unlocked cases available for selection.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                )
              else
                ..._vaultCases.map((summary) {
                  final cid = (summary['id'] as String?) ?? '';
                  final title = (summary['title'] as String?) ?? cid;
                  final caseChecked = _selectedCaseIds.contains(cid);
                  return ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(left: 16),
                    leading: Checkbox(
                      key: Key('selective_case_cb_$cid'),
                      value: caseChecked,
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _selectedCaseIds.add(cid);
                          } else {
                            _selectedCaseIds.remove(cid);
                          }
                        });
                      },
                    ),
                    title: Text(
                      title,
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                    ),
                    subtitle: Text(
                      '${summary['chartCount'] ?? 0} charts • ${summary['noteCount'] ?? 0} notes • ${summary['zrCount'] ?? 0} ZR',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                    children: _buildSelectiveSubItemsForCase(cid),
                  );
                }),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSelectiveSubItemsForCase(String caseId) {
    final fullCase = ParabolaBridge.isAvailable
        ? ParabolaBridge().getCase(caseId)
        : null;
    if (fullCase == null) {
      return [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Unlock case to select individual charts/notes/ZR pages.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
          ),
        ),
      ];
    }
    final charts = ((fullCase['charts'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final notes = ((fullCase['notes'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final zrs = ((fullCase['zrPages'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();

    return [
      ..._buildSelectiveCheckboxes('Chart', charts, 'label', _selectedChartIds),
      ..._buildSelectiveCheckboxes('Note', notes, 'title', _selectedNoteIds),
      ..._buildSelectiveCheckboxes('ZR', zrs, 'title', _selectedZrIds),
    ];
  }

  Iterable<Widget> _buildSelectiveCheckboxes(
    String kind,
    List<Map<String, dynamic>> items,
    String titleKey,
    Set<String> selectedIds,
  ) =>
      items.map((item) => CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              '$kind: ${item[titleKey] ?? item['id']}',
              style: TextStyle(color: AppTheme.text, fontSize: 12),
            ),
            value: selectedIds.contains(item['id']),
            onChanged: (v) {
              final id = item['id'] as String?;
              if (id == null) return;
              setState(() {
                if (v == true) {
                  selectedIds.add(id);
                } else {
                  selectedIds.remove(id);
                }
              });
            },
          ));

  Future<BackupWriteOptions?> _prepareWriteBackupOptions() async {
    if (_selectiveScope &&
        _selectedCaseIds.isEmpty &&
        _selectedChartIds.isEmpty &&
        _selectedNoteIds.isEmpty &&
        _selectedZrIds.isEmpty) {
      _showMessage(
        'Select at least one case, chart, note, or ZR page for selective backup (or turn off Selective Backup).',
        isError: true,
      );
      return null;
    }

    String? passphrase;
    bool useVaultKey = false;
    String? platformKeyB64;
    String? keyHint = _archiveKeyHint;

    if (_encryptArchive) {
      final canUseVaultKey = _secStatus.vaultEncrypted && _secStatus.unlocked;
      if (_archiveAuthSource == 'vault_key' && canUseVaultKey) {
        useVaultKey = true;
      } else if (_archiveAuthSource == 'platform' && _platSecCaps.supported) {
        final keyId = _secStatus.platformKeyAlias?.trim().isNotEmpty == true
            ? _secStatus.platformKeyAlias!.trim()
            : 'parabola_backup_default';
        platformKeyB64 = await ParabolaPlatformService.instance
            .authenticateAndGetPlatformKey(
          keyId: keyId,
          reason: 'Authenticate to encrypt this PARABOLA backup archive',
        );
        if (platformKeyB64 == null || platformKeyB64.isEmpty) {
          _showMessage('Device lock authentication was cancelled.',
              isError: true);
          return null;
        }
      } else {
        if ((_archiveCustomPassphrase ?? '').isEmpty) {
          final ok = await _promptSetArchivePassphraseDialog();
          if (!ok) return null;
        }
        passphrase = _archiveCustomPassphrase;
        keyHint = _archiveKeyHint;
      }
    }

    return BackupWriteOptions(
      includeMedia: _includeMedia,
      encrypt: _encryptArchive,
      passphrase: passphrase,
      useVaultKey: useVaultKey,
      platformKeyB64: platformKeyB64,
      keyHint: keyHint,
      caseIds: _selectiveScope && _selectedCaseIds.isNotEmpty
          ? _selectedCaseIds.toList()
          : null,
      chartIds: _selectiveScope && _selectedChartIds.isNotEmpty
          ? _selectedChartIds.toList()
          : null,
      noteIds: _selectiveScope && _selectedNoteIds.isNotEmpty
          ? _selectedNoteIds.toList()
          : null,
      zrIds: _selectiveScope && _selectedZrIds.isNotEmpty
          ? _selectedZrIds.toList()
          : null,
      includePreferences: _selectiveScope ? _includePrefsInSelective : null,
    );
  }

  Future<bool> _promptSetArchivePassphraseDialog() async {
    final res = await showPassphrasePromptDialog(
      context,
      title: 'Backup Passphrase',
      fieldLabel: 'Passphrase',
      submitLabel: 'Use Passphrase',
      fieldKey: const Key('backup_create_passphrase_field'),
      submitKey: const Key('backup_create_passphrase_confirm_btn'),
      hintFieldKey: const Key('backup_create_hint_field'),
      includeHintField: true,
      initialPassphrase: _archiveCustomPassphrase,
      initialHint: _archiveKeyHint,
    );
    if (res == null || !mounted) return false;
    setState(() {
      _archiveCustomPassphrase = res.passphrase;
      _archiveKeyHint = res.hint;
    });
    return true;
  }

  Future<({String? passphrase, String? platformKeyB64})?>
      _promptEncryptedBackupAuthDialog({
    required String archivePath,
    String? keyHint,
  }) async {
    while (mounted) {
      final res = await showPassphrasePromptDialog(
        context,
        dialogKey: const Key('backup_unlock_dialog'),
        title: 'Unlock Encrypted Backup',
        keyHint: keyHint,
        fieldLabel: 'Backup Passphrase',
        submitLabel: 'Decrypt Archive',
        fieldKey: const Key('backup_unlock_passphrase_field'),
        submitKey: const Key('backup_unlock_passphrase_btn'),
        platformBtnKey: const Key('backup_unlock_platform_btn'),
        showPlatformOption: _platSecCaps.supported,
        platformLabel: _platSecCaps.label,
      );
      if (res == null || !mounted) return null;
      if (!res.usePlatform) {
        return (passphrase: res.passphrase, platformKeyB64: null);
      }
      final keyId = _secStatus.platformKeyAlias?.trim().isNotEmpty == true
          ? _secStatus.platformKeyAlias!.trim()
          : 'parabola_backup_default';
      final k = await ParabolaPlatformService.instance
          .authenticateAndGetPlatformKey(
        keyId: keyId,
        reason: 'Decrypt PARABOLA backup archive',
      );
      if (k != null && k.isNotEmpty) {
        return (passphrase: null, platformKeyB64: k);
      }
      _showMessage('Device authentication was cancelled.', isError: true);
    }
    return null;
  }

  Future<void> _showEnableVaultEncryptionDialog() async {
    if (_busy) return;
    final dlgRes = await showEnableVaultEncryptionDialog(
      context,
      platSecCaps: _platSecCaps,
    );
    if (dlgRes == null || !mounted) return;

    String? platKey;
    const alias = 'parabola_vault_default';
    if (dlgRes.mode == 'platform' || dlgRes.mode == 'both') {
      platKey = await ParabolaPlatformService.instance
          .authenticateAndGetPlatformKey(
        keyId: alias,
        reason: 'Bind PARABOLA Vault encryption key to your device lock',
      );
      if (!mounted) return;
      if (platKey == null || platKey.isEmpty) {
        _showMessage('Device authentication cancelled.', isError: true);
        return;
      }
    }

    setState(() {
      _busy = true;
      _busyMessage = 'Encrypting PARABOLA Vault at rest...';
    });
    try {
      final updated = await ParabolaBridge().enableVaultEncryptionAsync(
        passphrase: (dlgRes.mode == 'passphrase' || dlgRes.mode == 'both')
            ? dlgRes.passphrase
            : null,
        platformKeyB64: platKey,
        platformKeyAlias: platKey != null ? alias : null,
        encryptBackupsByDefault: dlgRes.encryptBackupsByDefault,
        autoLockMinutes: dlgRes.autoLockMinutes,
      );
      if (!mounted) return;
      VaultSecurityController.instance.setStatus(updated);
      _encryptArchive = dlgRes.encryptBackupsByDefault;
      await _refreshAll();
      _showMessage('Full-Vault encryption enabled.');
    } catch (e) {
      _showMessage('Failed enabling Vault encryption: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showChangePassphraseDialog() async {
    if (_busy) return;
    final dlgRes = await showChangeVaultPassphraseDialog(
      context,
      status: _secStatus,
      platSecCaps: _platSecCaps,
    );
    if (dlgRes == null || !mounted) return;

    final oldAlias = _secStatus.platformKeyAlias;
    setState(() {
      _busy = true;
      _busyMessage = 'Updating Vault passphrase & policy...';
    });
    try {
      final updated = await ParabolaBridge().changeVaultPassphraseAsync(
        newPassphrase: dlgRes.newPassphrase,
        clearPlatformLock: dlgRes.clearPlatformLock,
        autoLockMinutes: dlgRes.autoLockMinutes,
        encryptBackupsByDefault: dlgRes.encryptBackupsByDefault,
      );
      if (dlgRes.clearPlatformLock &&
          oldAlias != null &&
          oldAlias.trim().isNotEmpty) {
        await ParabolaPlatformService.instance
            .deletePlatformKey(keyId: oldAlias.trim());
      }
      if (!mounted) return;
      VaultSecurityController.instance.setStatus(updated);
      await _refreshAll();
      _showMessage('Updated Vault security settings.');
    } catch (e) {
      _showMessage('Update failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showDisableVaultEncryptionDialog() async {
    if (_busy) return;
    final dlgRes = await showDisableVaultEncryptionDialog(
      context,
      status: _secStatus,
      platSecCaps: _platSecCaps,
    );
    if (dlgRes == null || !mounted) return;

    String? platKey;
    final passphrase = dlgRes.passphrase;
    if (_secStatus.hasPassphraseUnlock) {
      if (passphrase == null || passphrase.isEmpty) {
        _showMessage('Vault passphrase is required to decrypt.', isError: true);
        return;
      }
    } else if (_secStatus.hasPlatformUnlock) {
      final alias = _secStatus.platformKeyAlias?.trim().isNotEmpty == true
          ? _secStatus.platformKeyAlias!.trim()
          : 'parabola_vault_default';
      if (_platSecCaps.supported) {
        platKey = await ParabolaPlatformService.instance
            .authenticateAndGetPlatformKey(
          keyId: alias,
          reason: 'Verify device lock to disable Vault encryption',
        );
        if (!mounted) return;
        if (platKey == null || platKey.isEmpty) {
          _showMessage(
            'Device authentication cancelled; Vault remains encrypted.',
            isError: true,
          );
          return;
        }
      } else if (Platform.isLinux) {
        platKey = await ParabolaPlatformService.instance
            .tryLegacyLinuxSecretLookup(keyId: alias);
        if (!mounted) return;
        if ((platKey == null || platKey.isEmpty) && !_secStatus.unlocked) {
          _showMessage(
            'No Linux Keyring key found and Vault session is locked.',
            isError: true,
          );
          return;
        }
      }
    }

    final oldAlias = _secStatus.platformKeyAlias;
    setState(() {
      _busy = true;
      _busyMessage = 'Verifying & decrypting Vault files to plaintext...';
    });
    try {
      final updated = await ParabolaBridge().disableVaultEncryptionAsync(
        passphrase: passphrase,
        platformKeyB64: platKey,
      );
      if (oldAlias != null && oldAlias.trim().isNotEmpty) {
        await ParabolaPlatformService.instance
            .deletePlatformKey(keyId: oldAlias.trim());
      }
      if (!mounted) return;
      VaultSecurityController.instance.setStatus(updated);
      _encryptArchive = updated.encryptBackupsByDefault;
      await _refreshAll();
      _showMessage('Disabled Vault encryption.');
    } catch (e) {
      _showMessage(
        'Could not disable encryption: ${e.toString().replaceFirst("Bad state: ", "")}',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlockProtectedItemFlow(ProtectedItemStatus item) async {
    if (_busy) return;
    String? platKey;
    String? passphrase;
    final canPlatformUnlock = _platSecCaps.supported && item.supportsPlatformAuth;
    if (canPlatformUnlock) {
      platKey =
          await ParabolaPlatformService.instance.authenticateAndGetPlatformKey(
        keyId: item.platformKeyAlias ?? 'parabola_item_${item.scopeKey}',
        reason: 'Unlock ${item.labelHint ?? item.scopeKey}',
      );
      if (!mounted) return;
    } else if (item.supportsPlatformAuth &&
        !item.supportsPassphraseAuth &&
        Platform.isLinux) {
      platKey = await ParabolaPlatformService.instance
          .tryLegacyLinuxSecretLookup(
        keyId: item.platformKeyAlias ?? 'parabola_item_${item.scopeKey}',
      );
      if (!mounted) return;
    }

    if ((platKey == null || platKey.isEmpty) && item.supportsPassphraseAuth) {
      final res = await showPassphrasePromptDialog(
        context,
        dialogKey: const Key('unlock_item_dialog'),
        title: 'Unlock ${item.labelHint ?? item.scopeKind}',
        fieldLabel: 'Item Passphrase',
        submitLabel: 'Unlock',
        fieldKey: const Key('unlock_item_passphrase_field'),
        submitKey: const Key('unlock_item_passphrase_btn'),
      );
      if (res == null || !mounted) return;
      passphrase = res.passphrase;
    }

    if ((platKey == null || platKey.isEmpty) &&
        (passphrase == null || passphrase.isEmpty)) {
      _showMessage(
        'Authentication unavailable or cancelled for ${item.labelHint ?? item.scopeKind}.',
        isError: true,
      );
      return;
    }

    setState(() {
      _busy = true;
      _busyMessage = 'Decrypting ${item.labelHint ?? item.scopeKind}...';
    });
    try {
      final st = await ParabolaBridge().unlockVaultItemAsync(
        scopeKind: item.scopeKind,
        caseId: item.caseId,
        itemId: item.itemId,
        passphrase: passphrase,
        platformKeyB64: platKey,
      );
      if (!mounted) return;
      VaultSecurityController.instance.setStatus(st);
      await _refreshAll();
    } catch (e) {
      _showMessage(
        'Unlock failed: ${e.toString().replaceFirst("Bad state: ", "")}',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
