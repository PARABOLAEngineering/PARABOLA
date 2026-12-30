import '../services/suggestion_service.dart';
import '../widgets/suggestion_spot.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../utils/civil_time.dart';
import 'collab_session_sheet.dart';
import '../services/report_diagnostics.dart';
import '../services/report_service.dart';
import '../models/case_categories.dart';
import '../widgets/chart_avatar.dart';
import '../widgets/report_problem_sheet.dart';
import '../app_version.dart';
import '../accessibility/astro_semantics.dart';
import '../feature_gates.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../monetization/ad_bridge.dart' show AdEditionPolicy;
import 'aphelion_console_screen.dart';
import 'backup_sync_screen.dart';
import 'chart_wheel_painter.dart';
import 'create_case_screen.dart';
import '../ffi_bridge.dart';
import '../services/lan_sync_service.dart';
import '../services/notification_bus_service.dart';
import '../services/incoming_link_router.dart';
import '../services/platform_service.dart';
import '../services/feature_route_dispatcher.dart';
import '../services/voice_actions.dart';
import 'welcome_flow_screen.dart';
import 'chart_view_screen.dart';
import '../widgets/moment_save_bar.dart';
import '../widgets/app_shortcuts.dart';
import '../services/user_location_service.dart';
import '../services/widget_sync_service.dart';
import '../services/chart_wheel_widget_sync.dart';
import '../services/workspace_tab_manager.dart';
import '../widgets/app_feedback.dart';
import '../monetization/ad_banner.dart';
import '../monetization/ad_slot.dart';
import '../monetization/edition.dart';
import '../monetization/sponsor_opt_in.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/cast_remote_sheet.dart';
import '../widgets/connections_sheet.dart';
import '../widgets/chart_context_selector_bar.dart';
import '../widgets/dashboard/pinned_features_strip.dart';
import '../widgets/dashboard/universal_search_sheet.dart';
import '../widgets/investigator_profile_sheet.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/qr_import_sheet.dart';
import '../widgets/qr_share_sheet.dart';
import '../widgets/support_parabola_sheet.dart';
import '../widgets/vault_lock_gate.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

Map<String, dynamic> _computeCurrentSkyIsolate(Map<String, dynamic> req) {
  final jdNow = (req['jdNow'] as num).toDouble();
  final lat = (req['lat'] as num?)?.toDouble() ?? 51.4779;
  final lon = (req['lon'] as num?)?.toDouble() ?? -0.0015;
  final hsys = (req['hsys'] as String?) ?? 'W';
  final bridge = ParabolaBridge();
  final analysis = bridge.getChartAnalysis(
    jdUt: jdNow,
    lat: lat,
    lon: lon,
    hsys: hsys,
  );
  final lunCtx = bridge.getLunationContext(
    jdEvent: jdNow,
    daysBefore: 35.0,
    daysAfter: 35.0,
  );
  return {
    'jdUt': jdNow,
    'analysis': analysis,
    'lunationContext': lunCtx,
  };
}

class DashboardScreen extends StatefulWidget {
  final bool debugEmptyVault;
  final bool forceFirstRunPrompt;
  final bool forceWelcomeFlow;

  const DashboardScreen({
    super.key,
    this.debugEmptyVault = false,
    this.forceFirstRunPrompt = false,
    this.forceWelcomeFlow = false,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  AppLocalizations get _l => l10nOf(context);
  /// 0 cases, 1 knowledge, 2 tools, 3 settings; -1 the Here & Now tab
  /// (only when it is the home page).
  late int _selectedNavTab =
      AppThemeController.instance.workspacePreferences.homeIsHereAndNow ? -1 : 0;
  /// Bumped to recast the Here & Now tab at the current moment.
  int _nowEpoch = 0;
  bool get _homeIsNow =>
      AppThemeController.instance.workspacePreferences.homeIsHereAndNow;
  int _kbSubTab = 0;
  List<Map<String, dynamic>> _cases = [];
  bool _loading = true;
  String _searchQuery = '';
  String _typeFilter = 'all'; // all, natal, event
  bool _firstRunPromptTriggered = false;

  // Current Sky state
  bool _skyLoading = true;
  bool _daemonConnected = false;
  Map<String, dynamic>? _skyData;
  String? _skyError;
  late final Future<void> Function(IncomingPlatformPayload) _incomingHandler =
      _handleIncomingPayload;
  bool _handlingIncoming = false;
  double? _lastSkyLat;
  double? _lastSkyLon;

  final _searchFocus = FocusNode(debugLabel: 'case search');

  late final Map<String, VoidCallback> _shortcuts = {
    'app.here_and_now': _openLiveSkyChart,
    'app.tab_now': () => _homeIsNow ? setState(() => _selectedNavTab = -1) : _openLiveSkyChart(),
    'app.tab_cases': () => setState(() => _selectedNavTab = 0),
    'app.tab_knowledge': () => setState(() => _selectedNavTab = 1),
    'app.tab_tools': () => setState(() => _selectedNavTab = 2),
    'app.tab_settings': () => setState(() => _selectedNavTab = 3),
    'app.tab_prev': () => _stepTab(-1),
    'app.tab_next': () => _stepTab(1),
    'app.search': () {
      setState(() => _selectedNavTab = 0);
      _searchFocus.requestFocus();
    },
  };

  void _stepTab(int by) {
    if (ModalRoute.of(context)?.isCurrent == false) return; // covered by another screen
    final first = _homeIsNow ? -1 : 0;
    setState(() => _selectedNavTab = first + (_selectedNavTab - first + by) % (4 - first));
  }

  @override
  void initState() {
    appShortcutHandlers.addAll(_shortcuts);
    super.initState();
    UserLocationService.instance.addListener(_onUserLocationChanged);
    _loadCases();
    _loadCurrentSky();
    _initPlatformIntents();
    UserLocationService.instance.ensureDetected();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerCrashReport());
  }

  /// If the last run ended with errors (likely a crash), offer once to send
  /// them. Ignoring it is fine: nothing is sent and it won't ask again.
  void _offerCrashReport() {
    final diag = ReportDiagnostics.instance;
    if (!mounted || !diag.crashPromptPending) return;
    final count = diag.previousSessionErrors.length;
    diag.clearPreviousSessionPrompt();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const Key('crash_report_offer'),
      duration: const Duration(seconds: 10),
      content: Text(_l.shellCrashPrompt(count)),
      action: SnackBarAction(
        label: _l.shellReport,
        onPressed: () => showReportProblemSheet(context,
            initialKind: ReportKind.bug, includeErrors: true),
      ),
    ));
  }

  @override
  void dispose() {
    _shortcuts.keys.forEach(appShortcutHandlers.remove);
    _searchFocus.dispose();
    UserLocationService.instance.removeListener(_onUserLocationChanged);
    IncomingLinkRouter.instance.unregister(_incomingHandler);
    super.dispose();
  }

  void _onUserLocationChanged() {
    if (!mounted) return;
    final loc = UserLocationService.instance.currentLocation;
    if (_lastSkyLat == null ||
        _lastSkyLon == null ||
        (loc.lat - _lastSkyLat!).abs() > 1e-4 ||
        (loc.lon - _lastSkyLon!).abs() > 1e-4) {
      _loadCurrentSky();
    } else {
      setState(() {});
    }
  }

  void _initPlatformIntents() {
    // App-lifetime router: any link that arrived before this screen mounted
    // (vault lock, startup route, background resume) is replayed here.
    IncomingLinkRouter.instance.register(_incomingHandler);
    unawaited(WidgetSyncService.instance.attachWatch());
    // Home-screen chart wheel: Android redraws (now with the vault open), iOS re-renders its timeline.
    unawaited(ChartWheelWidgetSync.instance.refresh().catchError((_) => false));
  }

  /// A case exported offline by the browser extension, with its notes and images.
  Map<String, dynamic>? _importReconDossier(String rawText) {
    if (!ParabolaBridge.isAvailable) return null;
    // Always a new case: a file must not overwrite one that is already here.
    final dossier = Map<String, dynamic>.from((jsonDecode(rawText) as Map)['dossier'] as Map)
      ..['caseId'] = null;
    final res = ParabolaBridge().dispatchIntent({
      'SaveReconDossier': {'dossier': dossier},
    });
    final saved = ((res as Map?)?['ReconDossierSaved'] as Map?)?['result'] as Map?;
    return (saved?['case'] as Map?)?.cast<String, dynamic>();
  }

  Future<void> _handleIncomingPayload(IncomingPlatformPayload payload) async {
    if (_handlingIncoming || !mounted) return;
    _handlingIncoming = true;
    try {
      if (payload.type == 'share_payload' && payload.shareText != null) {
        final rawShare = payload.shareText!.trim();
        // Links that only open a screen don't wait for it to close: waiting
        // kept [_handlingIncoming] set and dropped the next request.
        // Assistant "open <feature>" requests, including a saved chart by name.
        if (rawShare.startsWith('parabola://v1/search')) {
          final q = Uri.tryParse(rawShare)?.queryParameters['q'] ?? '';
          unawaited(showUniversalSearchSheet(context, initialQuery: q.trim()));
          return;
        }
        if (rawShare.startsWith('parabola://v1/open')) {
          final q = Uri.tryParse(rawShare)?.queryParameters ?? const <String, String>{};
          final feature =
              (q['feature'] ?? q['name'] ?? q['chart'] ?? q['case'] ?? '').trim();
          switch (feature.toLowerCase()) {
            case 'here_and_now':
            case 'here and now':
            case 'now':
            case 'live':
            case 'live sky':
            case 'current sky':
              _openLiveSkyChart();
            case 'tonight':
            case "tonight's sky":
            case 'stargazing':
              unawaited(Navigator.pushNamed(context, '/stargazing'));
            case 'moon':
            case 'the moon':
              unawaited(Navigator.pushNamed(context, '/lunations_view'));
              await VoiceActions.handle(context, 'parabola://v1/voice/moon');
            case 'almanac':
              unawaited(Navigator.pushNamed(context, '/almanac'));
            case 'knowledge':
            case 'knowledgebase':
            case 'knowledge base':
              setState(() => _selectedNavTab = 1);
            case 'people':
            case 'cases':
            case 'charts':
            case '':
              setState(() => _selectedNavTab = 0);
            default:
              final found = ParabolaBridge().findCase(feature);
              if (found != null) {
                _openCaseById(
                  found['id'] as String,
                  found['primaryChartId'] as String?,
                );
              } else {
                setState(() => _selectedNavTab = 0);
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                  content: Text(_l.shellNoChartMatches(feature)),
                ));
              }
          }
          return;
        }
        if (VoiceActions.handles(rawShare)) {
          await VoiceActions.handle(
            context,
            rawShare,
            openHereAndNow: _openLiveSkyChart,
            openCase: _openCaseById,
          );
          if (mounted) await _loadCases();
          return;
        }
        if (rawShare.startsWith('parabola://v1/knowledge/') ||
            rawShare.startsWith('kb://')) {
          unawaited(showKnowledgebaseArticleSheet(context, slug: rawShare));
          return;
        }
        if (rawShare.startsWith('parabola://v1/stargazing')) {
          unawaited(Navigator.pushNamed(context, '/stargazing'));
          return;
        }
        if (rawShare.startsWith('parabola://v1/patterns')) {
          unawaited(Navigator.pushNamed(context, '/pattern_search'));
          return;
        }
        if (rawShare.startsWith('parabola://v1/almanac')) {
          final q = Uri.tryParse(rawShare)?.queryParameters ?? const {};
          unawaited(Navigator.pushNamed(context, '/almanac', arguments: q));
          return;
        }
        // Alert digests open the full list, grouped by person.
        if (rawShare.startsWith('parabola://v1/notifications')) {
          unawaited(Navigator.pushNamed(context, '/notifications'));
          return;
        }
        final parsedUri = Uri.tryParse(rawShare);
        if (parsedUri != null &&
            parsedUri.scheme == 'parabola' &&
            parsedUri.host == 'v1' &&
            parsedUri.pathSegments.length >= 2 &&
            parsedUri.pathSegments.first == 'observatory') {
          final featureId =
              Uri.decodeComponent(parsedUri.pathSegments[1]).trim();
          if (featureId.isNotEmpty) {
            unawaited(FeatureRouteDispatcher.dispatch(
              context,
              'observatory:$featureId',
            ));
            return;
          }
        }
        if (parsedUri != null &&
            parsedUri.scheme == 'parabola' &&
            parsedUri.host == 'v1' &&
            parsedUri.pathSegments.length >= 2 &&
            (parsedUri.pathSegments.first == 'case' ||
                parsedUri.pathSegments.first == 'cases')) {
          final caseId = Uri.decodeComponent(parsedUri.pathSegments[1]).trim();
          var chartId = parsedUri.queryParameters['chart']?.trim();
          if ((chartId == null || chartId.isEmpty) &&
              parsedUri.pathSegments.length >= 4 &&
              parsedUri.pathSegments[2] == 'charts') {
            chartId = Uri.decodeComponent(parsedUri.pathSegments[3]).trim();
          }
          if (caseId.isNotEmpty) {
            unawaited(Navigator.pushNamed(
              context,
              '/case_workspace',
              arguments: {
                'caseId': caseId,
                if (chartId != null && chartId.isNotEmpty)
                  'openChartId': chartId,
                // Alert links carry the event moment: open the transits then.
                if (double.tryParse(parsedUri.queryParameters['jd'] ?? '')
                    case final jd?)
                  'transitFocusJd': jd,
              },
            ).then((_) {
              if (mounted) _loadCases();
            }));
            return;
          }
        }
        if (rawShare.startsWith('parabola://v1/wheel-widget')) {
          unawaited(Navigator.pushNamed(context, '/wheel_widget'));
          return;
        }
        if (rawShare.startsWith('parabola://v1/timeline')) {
          unawaited(Navigator.pushNamed(context, '/timeline'));
          return;
        }
        if (rawShare.startsWith('parabola://v1/widget/')) {
          final uri = Uri.tryParse(rawShare);
          final wid = (uri != null && uri.pathSegments.length >= 2)
              ? Uri.decodeComponent(uri.pathSegments[1]).trim()
              : null;
          unawaited(Navigator.pushNamed(
            context,
            '/widget_studio',
            arguments: {
              if (wid != null && wid.isNotEmpty) 'initialWidgetId': wid,
            },
          ));
          return;
        }
        if (rawShare.contains('parabola://v1/cast') ||
            rawShare.contains('parabola://v1/import') ||
            rawShare.contains('parabola://v1/extract') ||
            rawShare.contains('"parabola-extract-v1"')) {
          await Navigator.pushNamed(
            context,
            '/mass_import',
            arguments: {
              'initialText': rawShare,
              'initialTabIndex': 1,
            },
          );
          if (mounted) await _loadCases();
          return;
        }
        final imported = await showQrImportSheet(
          context,
          initialPayloads: [rawShare],
        );
        if (imported != null && mounted) {
          await _loadCases();
          if (!mounted) return;
          Navigator.pushNamed(
            context,
            '/case_workspace',
            arguments: {'caseId': imported['id'], 'caseData': imported},
          );
        }
        return;
      }

      if (payload.type == 'assistant_text' && payload.shareText != null) {
        await Navigator.pushNamed(
          context,
          '/mass_import',
          arguments: {
            'initialText': payload.shareText!,
            'initialTabIndex': 2,
          },
        );
        if (mounted) await _loadCases();
        return;
      }

      if (payload.type == 'import_files' && payload.files.isNotEmpty) {
        await Navigator.pushNamed(
          context,
          '/mass_import',
          arguments: {
            'initialFiles': payload.files,
            'initialTabIndex': 0,
          },
        );
        if (mounted) await _loadCases();
        return;
      }

      final file = payload.mediaFile;
      if (payload.type == 'media_file' && file != null) {
        final lowerName = file.name.toLowerCase();
        bool isVaultBackup = lowerName.endsWith('.parabola-backup') ||
            file.mimeType == 'application/vnd.parabola.backup+json';
        if (!isVaultBackup &&
            (lowerName.endsWith('.json') || lowerName.endsWith('.parabola'))) {
          try {
            final head = await File(file.path)
                .openRead(0, 512)
                .transform(utf8.decoder)
                .join();
            if (head.contains('parabola-vault-backup-v1')) {
              isVaultBackup = true;
            }
          } catch (_) {}
        }
        if (isVaultBackup) {
          final stageDir =
              Directory.systemTemp.createTempSync('parabola_incoming_bak_');
          final stagedCopy =
              '${stageDir.path}${Platform.pathSeparator}${file.name}';
          await File(file.path).copy(stagedCopy);
          await ParabolaPlatformService.instance.safeDeleteTempFile(file);
          if (!mounted) return;
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  BackupAndSyncScreen(initialRestoreFilePath: stagedCopy),
            ),
          );
          if (mounted) {
            await _loadCases();
          }
          return;
        }
        if (file.name.toLowerCase().endsWith('.parabola') ||
            file.mimeType == 'application/vnd.parabola+json') {
          try {
            final rawText = (await File(file.path).readAsString()).trim();
            await ParabolaPlatformService.instance.safeDeleteTempFile(file);
            if (!mounted || rawText.isEmpty) return;
            final imported = rawText.contains('"parabola-recon-dossier-v1"')
                ? _importReconDossier(rawText)
                : await showQrImportSheet(
                    context,
                    initialPayloads: [rawText],
                  );
            if (imported != null && mounted) {
              await _loadCases();
              if (!mounted) return;
              Navigator.pushNamed(
                context,
                '/case_workspace',
                arguments: {'caseId': imported['id'], 'caseData': imported},
              );
            }
          } catch (_) {}
          return;
        }
        if (file.mimeType.startsWith('image/') && ParabolaBridge.isAvailable) {
          final qrRes = ParabolaBridge().decodeQrImageDetailed(file.path);
          if (qrRes.payloads.any((p) => p.contains('parabola://v1/'))) {
            await ParabolaPlatformService.instance.safeDeleteTempFile(file);
            if (!mounted) return;
            final imported = await showQrImportSheet(
              context,
              initialPayloads: qrRes.payloads,
            );
            if (imported != null && mounted) {
              await _loadCases();
            }
            return;
          }
        }
        const rivalExts = [
          '.chd',
          '.qck',
          '.aaf',
          '.as',
          '.zbs',
          '.sfcht',
          '.xml',
          '.json',
          '.csv',
          '.tsv',
          '.html',
          '.htm',
        ];
        if (rivalExts.any(lowerName.endsWith)) {
          if (!mounted) return;
          await Navigator.pushNamed(
            context,
            '/mass_import',
            arguments: {
              'initialFiles': [file],
              'initialTabIndex': 0,
            },
          );
          if (mounted) await _loadCases();
          return;
        }
        await _promptAttachIncomingFile(file);
      }
    } finally {
      _handlingIncoming = false;
    }
  }

  Future<void> _promptAttachIncomingFile(PickedMediaFile file) async {
    if (_cases.isEmpty) {
      await _loadCases();
    }
    if (!mounted) return;
    final seenCaseIds = <String>{};
    final validCases = [
      for (final c in _cases)
        if (c['id'] is String &&
            (c['id'] as String).trim().isNotEmpty &&
            seenCaseIds.add(c['id'] as String))
          c,
    ];
    String? targetCaseId =
        validCases.isNotEmpty ? validCases.first['id'] as String : null;
    final captionCtrl = TextEditingController();
    final newCaseTitleCtrl = TextEditingController();
    bool createNew = validCases.isEmpty;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(_l.shellAttachFileTitle,
              style: TextStyle(color: AppTheme.text, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${file.name} (${(file.sizeBytes / 1024.0).toStringAsFixed(1)} KB)',
                  style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                if (validCases.isNotEmpty)
                  CheckboxListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: createNew,
                    title: Text(_l.shellAttachCreateNewCase,
                        style: TextStyle(color: AppTheme.text, fontSize: 13)),
                    onChanged: (v) =>
                        setDialogState(() => createNew = v ?? false),
                  ),
                if (createNew)
                  TextField(
                    controller: newCaseTitleCtrl,
                    style: TextStyle(color: AppTheme.text),
                    decoration: InputDecoration(
                      labelText: _l.shellAttachNewCaseTitle,
                      hintText: _l.shellAttachNewCaseHint,
                    ),
                  )
                else if (validCases.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: (targetCaseId != null &&
                            validCases.any((c) => c['id'] == targetCaseId))
                        ? targetCaseId
                        : validCases.first['id'] as String,
                    isExpanded: true,
                    menuMaxHeight: 360,
                    dropdownColor: AppTheme.surfaceHighlight,
                    decoration: InputDecoration(labelText: _l.shellAttachTargetCase),
                    items: validCases
                        .map(
                          (c) => DropdownMenuItem<String>(
                            value: c['id'] as String,
                            child: Text(
                              (c['label'] as String?) ??
                                  (c['id'] as String),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: AppTheme.text, fontSize: 13),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setDialogState(() => targetCaseId = v),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: captionCtrl,
                  style: TextStyle(color: AppTheme.text),
                  decoration: InputDecoration(
                    labelText: _l.shellAttachCaption,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_l.actionCancel,
                  style: TextStyle(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_l.shellAttach),
            ),
          ],
        ),
      ),
    );

    final cap = captionCtrl.text.trim();
    final newTitle = newCaseTitleCtrl.text.trim();
    captionCtrl.dispose();
    newCaseTitleCtrl.dispose();

    try {
      if (confirmed == true && ParabolaBridge.isAvailable) {
        String? cid = targetCaseId;
        if (createNew || cid == null) {
          final created = ParabolaBridge().createCase(
            title: newTitle.isNotEmpty ? newTitle : file.name,
            category: 'investigation',
            summary: 'Created from shared file',
          );
          cid = created?['id'] as String?;
        }
        if (cid != null) {
          ParabolaBridge().attachCaseMedia(
            caseId: cid,
            sourcePath: file.path,
            caption: cap,
            displayName: file.name,
          );
          await _loadCases();
          if (mounted) {
            showAppToast(
              context,
              _l.shellAttachedToCase(file.name),
              kind: AppToastKind.success,
            );
          }
        }
      }
    } finally {
      await ParabolaPlatformService.instance.safeDeleteTempFile(file);
    }
  }

  Future<void> _openQrImporter() async {
    final imported = await showQrImportSheet(context);
    if (imported == null || !mounted) return;
    await _loadCases();
    if (!mounted) return;
    Navigator.pushNamed(
      context,
      '/case_workspace',
      arguments: {'caseId': imported['id'], 'caseData': imported},
    );
  }

  Future<void> _openMassImport() async {
    await Navigator.pushNamed(context, '/mass_import');
    if (mounted) _loadCases();
  }

  /// After the first-open welcome flow, invite the user to import charts from
  /// rival apps and tell them where to find the feature later.
  void _showWelcomeImportInvite(BuildContext context) {
    final l10n = l10nOf(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const Key('welcome_import_invite'),
        duration: const Duration(seconds: 8),
        // With VoiceOver or TalkBack on, a snack bar stays until dismissed.
        showCloseIcon: true,
        closeIconColor: AppTheme.textMuted,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.welcomeImportInviteTitle,
              style: TextStyle(
                color: AppTheme.text,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.welcomeImportInviteBody,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 11.5,
                height: 1.35,
              ),
            ),
            // In the column, not a SnackBarAction: beside the close icon it overflows narrow phones.
            TextButton(
              onPressed: () {
                ScaffoldMessenger.of(context).hideCurrentSnackBar();
                _openMassImport();
              },
              child: Text(l10n.shellMenuMassImport),
            ),
          ],
        ),
        backgroundColor: AppTheme.surface,
      ),
    );
  }

  Future<void> _loadCurrentSky() async {
    setState(() {
      _skyLoading = true;
      _skyError = null;
    });
    try {
      final daemonAvailable = await DaemonClient().isDaemonAvailable();
      if (!ParabolaBridge.isAvailable) {
        if (!mounted) return;
        setState(() {
          _daemonConnected = daemonAvailable;
          _skyLoading = false;
          _skyError = 'Native engine not loaded in current environment';
        });
        return;
      }

      final jdNow = nowUtcJd();
      final loc = UserLocationService.instance.currentLocation;
      _lastSkyLat = loc.lat;
      _lastSkyLon = loc.lon;
      final data = await compute(_computeCurrentSkyIsolate, {
        'jdNow': jdNow,
        'lat': loc.lat,
        'lon': loc.lon,
        'hsys': AppThemeController.instance.defaultChartSettings.houseSystem,
      });
      if (!mounted) return;
      setState(() {
        _daemonConnected = daemonAvailable;
        _skyData = data;
        _skyLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _skyLoading = false;
        _skyError = e.toString();
      });
    }
  }

  Directory _resolveVaultCasesDir() => resolveLocalVaultCasesDir();

  Future<void> _moveDirToLocalTrash(Directory srcDir, String caseId) async {
    final trashRoot = Directory(
      '${resolveLocalVaultRoot().path}${Platform.pathSeparator}trash',
    );
    await trashRoot.create(recursive: true);
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final dest = Directory(
      '${trashRoot.path}${Platform.pathSeparator}${ts}_case_$caseId',
    );
    try {
      await srcDir.rename(dest.path);
    } catch (_) {
      await dest.create(recursive: true);
      await for (final entity in srcDir.list(recursive: false)) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (entity is File) {
          await entity.copy('${dest.path}${Platform.pathSeparator}$name');
        }
      }
      await srcDir.delete(recursive: true);
    }
  }

  Future<void> _openInvestigatorProfileSheet({bool isFirstRun = false}) async {
    final res = await showInvestigatorProfileSheet(
      context,
      isFirstRun: isFirstRun,
      existingCases: _cases,
    );
    if (res != null && mounted) {
      await _loadCases();
    }
  }

  /// One entry point for share, cast and LAN pairing. Settings decides which
  /// of the three the user sees, so none of them crowds the others.
  void _openConnectionsSheet() {
    showConnectionsSheet(
      context,
      onShare: _shareDashboardContext,
      onOpenSettings: () {
        if (mounted) setState(() => _selectedNavTab = 3);
      },
    );
  }

  /// On Home the useful thing to share is the investigator profile (with their
  /// natal case). If none is set up, open the profile sheet instead of sharing
  /// something meaningless.
  void _shareDashboardContext() {
    final prof = AppThemeController.instance.investigatorProfile;
    final caseId = prof.caseId;
    if (caseId == null || caseId.isEmpty) {
      _openInvestigatorProfileSheet(isFirstRun: !prof.hasProfile);
      return;
    }
    final name =
        prof.displayName.trim().isNotEmpty ? prof.displayName.trim() : _l.shellProfile;
    showQrShareSheet(
      context,
      caseId: caseId,
      chartId: prof.chartId,
      fallbackTitle: name,
    );
  }

  void _setAutoReconnect(bool enabled) {
    final ctrl = AppThemeController.instance;
    ctrl.updateWorkspacePreferences(
      ctrl.workspacePreferences.copyWith(autoReconnectPairedDevices: enabled),
    );
    LanSyncService.instance.configureAutoReconnect(enabled: enabled);
  }

  void _maybePromptInvestigatorProfile() {
    if (!mounted || _firstRunPromptTriggered) return;
    final inTest = Platform.environment.containsKey('FLUTTER_TEST');
    if (inTest && !widget.forceFirstRunPrompt && !widget.forceWelcomeFlow) {
      return;
    }
    final ctrl = AppThemeController.instance;
    if (ctrl.investigatorProfile.promptCompleted ||
        ctrl.investigatorProfile.caseId != null ||
        _cases.isNotEmpty) {
      // Not a first run: still ask the ad opt-in once (e.g. after an update).
      _firstRunPromptTriggered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) maybeAskSponsorOptIn(context);
      });
      return;
    }
    _firstRunPromptTriggered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final showTour = !ctrl.investigatorProfile.welcomeCompleted &&
          (!inTest || widget.forceWelcomeFlow);
      if (showTour) {
        await showWelcomeFlow(context, force: true);
        if (!mounted) return;
        ctrl.markWelcomeCompleted();
        if (!mounted) return;
        _showWelcomeImportInvite(context);
      }
      if (!mounted) return;
      await maybeAskSponsorOptIn(context);
      if (!mounted) return;
      _openInvestigatorProfileSheet(isFirstRun: true);
    });
  }

  Future<void> _loadCases() async {
    if (widget.debugEmptyVault) {
      if (mounted) {
        setState(() {
          _cases = [];
          _loading = false;
        });
        _maybePromptInvestigatorProfile();
      }
      return;
    }
    final vaultDir = _resolveVaultCasesDir();
    List<Map<String, dynamic>> loadedCases = [];
    final bridgeAvailable = ParabolaBridge.isAvailable;

    if (bridgeAvailable) {
      try {
        final summaries = ParabolaBridge().listCases();
        for (final s in summaries) {
          final category = ((s['category'] as String?) ?? 'person').toLowerCase();
          final primaryChart = s['primaryChart'] as Map<String, dynamic>?;
          final mappedType = category == 'event'
              ? 'event'
              : (isPersonLikeCategory(category) ? 'natal' : category);
          loadedCases.add({
            'id': s['id'],
            'label': (s['title'] as String?) ?? (s['id'] as String?) ?? 'Case',
            'category': category,
            'type': mappedType,
            'summary': (s['summary'] as String?) ?? '',
            'tags': s['tags'] ?? const [],
            'date': (s['primaryDate'] as String?) ?? '',
            'location': (s['primaryLocation'] as String?)?.isNotEmpty == true
                ? s['primaryLocation']
                : ((s['chartCount'] as num?)?.toInt() == 0
                    ? 'Empty Case'
                    : 'Unknown Location'),
            'chartCount': (s['chartCount'] as num?)?.toInt() ?? 0,
            'noteCount': (s['noteCount'] as num?)?.toInt() ?? 0,
            'zrCount': (s['zrCount'] as num?)?.toInt() ?? 0,
            'mediaCount': (s['mediaCount'] as num?)?.toInt() ?? 0,
            'primaryChart': primaryChart,
            'hasHouses': primaryChart?['hasHouses'] ?? true,
            'hasLocation': primaryChart?['locationKnown'] ?? true,
            'datePrecision': primaryChart?['datePrecision'] ?? 'exact_date',
            'year': primaryChart?['year'],
            'month': primaryChart?['month'],
            'day': primaryChart?['day'],
            'timeType': primaryChart?['timeType'] ?? 'EXACT',
            'pronouns': primaryChart?['pronouns'] ?? '',
            'subjectDesignation':
                primaryChart?['subjectDesignation'] ?? 'personal',
            'isEncrypted': s['isEncrypted'] == true,
            'isLocked': s['isLocked'] == true,
            if (primaryChart != null)
              'chartData': {
                'jdUt': primaryChart['jdUt'] ?? 2451545.0,
                'lat': primaryChart['lat'] ?? 0.0,
                'lon': primaryChart['lon'] ?? 0.0,
                'timezone': primaryChart['timezone'] ?? 'UTC',
                'hasHouses': primaryChart['hasHouses'] ?? true,
              },
          });
        }
        if (mounted) {
          setState(() {
            _cases = loadedCases;
            _loading = false;
          });
          _maybePromptInvestigatorProfile();
        }
        return;
      } catch (e) {
        debugPrint('Bridge listCases fallback to filesystem: $e');
        loadedCases.clear();
      }
    }

    if (await vaultDir.exists()) {
      final subdirs = await vaultDir.list().toList();
      for (var dir in subdirs) {
        if (dir is Directory) {
          final caseName = dir.path.split('/').last;
          final files = await dir.list().toList();
          File? tomlFile;

          for (final name in [
            'natal_v2.toml',
            'natal.toml',
            'event_v2.toml',
            'event.toml',
          ]) {
            final f = File('${dir.path}/$name');
            if (await f.exists()) {
              tomlFile = f;
              break;
            }
          }

          if (tomlFile == null) {
            for (var f in files) {
              if (f is File && f.path.endsWith('.toml')) {
                tomlFile = f;
                break;
              }
            }
          }

          if (tomlFile != null) {
            try {
              final content = await tomlFile.readAsString();
              final document = parseSimpleVaultToml(content);
              final birth = (document['birth'] as Map?) ?? {};
              final dateStr = (birth['date'] as String?) ?? '';
              final timeStr = (birth['time'] as String?) ?? '12:00 pm';
              final timeType =
                  ((birth['time_type'] as String?) ?? 'EXACT').toUpperCase();
              final location = (birth['location'] as String?) ?? '';
              double lat = (birth['lat'] as num?)?.toDouble() ?? 0.0;
              double lon = (birth['lon'] as num?)?.toDouble() ?? 0.0;
              final storedJdUt = (birth['jd_ut'] as num?)?.toDouble();
              final pronouns = (document['pronouns'] as String?) ?? '';

              final isApproximateTime =
                  timeType != 'EXACT' ||
                  const {'sunrise', 'noon', 'unknown'}
                      .contains(timeStr.trim().toLowerCase());
              final parsedDate = parseLegacyVaultDateTimeUtc(
                dateStr,
                isApproximateTime ? null : timeStr,
              );

              double jdUt = storedJdUt ?? 2451545.0;
              if (storedJdUt == null && parsedDate != null) {
                final resolved = (location.isEmpty || !bridgeAvailable)
                    ? null
                    : ParabolaBridge().resolveLocalDateTime(
                        year: parsedDate.year,
                        month: parsedDate.month,
                        day: parsedDate.day,
                        hour: parsedDate.hour,
                        minute: parsedDate.minute,
                        second: parsedDate.second,
                        locationName: location,
                      );
                if (resolved != null) {
                  jdUt = resolved.jdUt;
                  lat = resolved.lat;
                  lon = resolved.lon;
                } else {
                  jdUt =
                      parsedDate.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
                }
              }

              final editDateStr = parsedDate != null
                  ? formatIsoDateTime(parsedDate,
                      includeSeconds: parsedDate.second != 0)
                  : '';

              loadedCases.add({
                'id': caseName,
                'label': (document['name'] as String?) ?? caseName,
                'date': dateStr,
                'time': timeStr,
                'timeType': timeType,
                'pronouns': pronouns,
                'location': location.isNotEmpty ? location : 'Unknown Location',
                'chartData': {
                  'jdUt': jdUt,
                  'lat': lat,
                  'lon': lon,
                  'timezone': birth['timezone'] ?? '',
                },
                'type': ((document['type'] as String?) ?? 'natal').toLowerCase(),
                'editDateStr': editDateStr,
              });
            } catch (e) {
              debugPrint('Error loading case $caseName: $e');
            }
          }
        }
      }
    }

    loadedCases.sort((a, b) => (a['label'] as String)
        .toLowerCase()
        .compareTo((b['label'] as String).toLowerCase()));

    if (!mounted) return;
    setState(() {
      _cases = loadedCases;
      _loading = false;
    });
    _maybePromptInvestigatorProfile();
  }

  List<Map<String, dynamic>> get _filteredCases {
    final q = _searchQuery.trim().toLowerCase();
    return _cases.where((c) {
      final type = (c['type'] as String? ?? 'natal').toLowerCase();
      if (_typeFilter != 'all' && type != _typeFilter) return false;
      if (q.isEmpty) return true;
      final label = (c['label'] as String? ?? '').toLowerCase();
      final loc = (c['location'] as String? ?? '').toLowerCase();
      final date = (c['date'] as String? ?? '').toLowerCase();
      return label.contains(q) || loc.contains(q) || date.contains(q);
    }).toList();
  }

  Future<void> _openCaseWorkspace(Map<String, dynamic> c) async {
    await Navigator.pushNamed(
      context,
      '/case_workspace',
      arguments: {'caseId': c['id']},
    );
    _loadCases();
  }

  Future<void> _addChartToExistingCase(Map<String, dynamic> c) async {
    final caseCharts = (c['charts'] is List && (c['charts'] as List).isNotEmpty)
        ? (c['charts'] as List)
        : [
            if (c['primaryChart'] is Map)
              c['primaryChart']
            else if (c['chartData'] is Map)
              {
                ...(c['chartData'] as Map),
                if (c['location'] != null) 'locationName': c['location'],
                if (c['hasLocation'] != null) 'locationKnown': c['hasLocation'],
              },
          ];
    final recentLoc =
        UserLocationService.mostRecentChartLocationInCase(caseCharts);
    await Navigator.pushNamed(
      context,
      '/create_case',
      arguments: {
        'caseId': c['id'],
        'caseTitle': c['label'],
        'caseRecentLocation': ?recentLoc,
      },
    );
    _loadCases();
  }

  void _openPrimaryChartDirect(Map<String, dynamic> c) {
    final pc = c['primaryChart'] as Map<String, dynamic>?;
    if (pc != null && pc['datePrecision'] == 'year_only') {
      Navigator.pushNamed(
        context,
        '/year_ephemeris',
        arguments: {
          'year': (pc['year'] as num?)?.toInt() ?? DateTime.now().year,
          if (pc['locationKnown'] == true) 'locationName': pc['locationName'],
          if (pc['locationKnown'] == true && pc['lat'] != null)
            'lat': (pc['lat'] as num).toDouble(),
          if (pc['locationKnown'] == true && pc['lon'] != null)
            'lon': (pc['lon'] as num).toDouble(),
          'caseId': c['id'],
          'caseTitle': c['label'],
        },
      );
      return;
    }
    Navigator.pushNamed(
      context,
      '/chart_view',
      arguments: {
        ...c,
        'caseId': c['id'],
        if (pc != null) 'chartId': pc['id'],
      },
    );
  }

  Future<void> _editCase(Map<String, dynamic> c) async {
    final pc = c['primaryChart'];
    final args = (pc is Map && c['id'] is String)
        ? buildEditChartRouteArgs(
            caseId: c['id'] as String,
            caseTitle: (c['label'] ?? c['title']) as String?,
            chartRecord: pc.cast<String, dynamic>(),
          )
        : <String, dynamic>{
            'folderName': c['id'],
            'label': c['label'],
            'editDateStr': c['editDateStr'],
            'location': c['location'],
            'type': c['type'],
            'pronouns': c['pronouns'],
            'timeType': c['timeType'],
          };
    await Navigator.pushNamed(context, '/create_case', arguments: args);
    _loadCases();
  }

  Future<void> _confirmDeleteCase(Map<String, dynamic> c) async {
    final caseTitle =
        (c['label'] ?? c['title'] ?? c['name'] ?? _l.shellThisCase).toString();
    final confirmed = await confirmDestructiveAction(
      context,
      title: _l.shellMoveCaseToBinTitle(caseTitle),
      message: _l.shellMoveCaseToBinMessage,
      confirmLabel: _l.shellMoveToRecoveryBin,
    );
    if (!confirmed) return;

    String? undoTrashId;
    try {
      bool deletedViaBridge = false;
      final caseId = c['id'] as String?;
      if (ParabolaBridge.isAvailable && caseId != null) {
        deletedViaBridge = ParabolaBridge().deleteCase(caseId);
        if (deletedViaBridge) {
          final trash = ParabolaBridge().listTrash();
          for (final item in trash) {
            if (item['kind'] == 'case' && item['caseId'] == caseId) {
              undoTrashId = item['trashId'] as String?;
              break;
            }
          }
        }
      }
      if (!deletedViaBridge && caseId != null) {
        final dir = Directory('${_resolveVaultCasesDir().path}/$caseId');
        if (await dir.exists()) {
          await _moveDirToLocalTrash(dir, caseId);
        }
      }
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, _l.shellCouldNotDeleteCase('$e'),
          kind: AppToastKind.error);
      return;
    }
    if (!mounted) return;
    _loadCases();
    showAppToast(
      context,
      _l.shellMovedCaseToBin(caseTitle),
      kind: AppToastKind.success,
      actionLabel: undoTrashId == null ? null : _l.shellUndo,
      onAction: undoTrashId == null
          ? null
          : () {
              try {
                ParabolaBridge().restoreTrashItem(undoTrashId!);
                if (mounted) _loadCases();
              } catch (_) {}
            },
    );
  }

  void _openPlanetariumNow() {
    final jdNow = (_skyData?['jdUt'] as num?)?.toDouble() ?? nowUtcJd();
    final loc = UserLocationService.instance.currentLocation;
    Navigator.pushNamed(
      context,
      '/planetarium',
      arguments: {
        'jdUt': jdNow,
        'lat': loc.lat,
        'lon': loc.lon,
        'locationName': loc.locationName,
        'timezone': loc.timezone,
        'label': loc.isFallback ? 'LIVE SKY' : 'HERE & NOW — ${loc.locationName}',
      },
    );
  }

  Map<String, dynamic> _liveSkyArgs(double jdNow) {
    final loc = UserLocationService.instance.currentLocation;
    return {
        'label': loc.isFallback ? 'LIVE SKY (UTC)' : 'HERE & NOW — ${loc.locationName}',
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
      };
  }

  /// Opens the chart of this moment and offers to save it. Only an offer:
  /// arriving here (tab, shortcut, voice, link) must never save by itself.
  void _openLiveSkyChart() {
    final jdNow = (_skyData?['jdUt'] as num?)?.toDouble() ?? nowUtcJd();
    if (_homeIsNow) {
      setState(() {
        _selectedNavTab = -1;
        _nowEpoch++;
      });
    } else {
      Navigator.pushNamed(context, '/chart_view', arguments: _liveSkyArgs(jdNow));
    }
    showMomentSaveBar(context, jdUt: jdNow, autoSave: false, onSaved: (_) => _loadCases());
  }

  /// Opens a saved case, optionally straight to one of its charts.
  void _openCaseById(String caseId, String? chartId) {
    Navigator.pushNamed(
      context,
      '/case_workspace',
      arguments: {
        'caseId': caseId,
        if (chartId != null && chartId.isNotEmpty) 'openChartId': chartId,
      },
    );
  }

  void _openSystemIntentSheet() {
    showSystemDiagnosticsSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final visibleCases = _filteredCases;

    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final devEnabled = AppThemeController.instance.developerOptionsEnabled;
        final l10n = l10nOf(context);
        final navTitles = [
          l10n.appBrandHeader,
          l10n.navKnowledgebase,
          l10n.navTools,
          l10n.navSettings,
        ];
        return Scaffold(
          appBar: AppBar(
            title: _selectedNavTab == 0
                ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Image.asset(
                    'assets/images/parabola_logo.png',
                    width: 26,
                    height: 26,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      PIcons.auto_awesome,
                      size: 20,
                      color: AppTheme.secondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    l10n.appBrandHeader,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            )
                : Text(
                    // -1 is the Here & Now tab, which has no entry in navTitles.
                    _selectedNavTab < 0 ? l10n.navHereAndNow : navTitles[_selectedNavTab],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.title(context).copyWith(
                      color: AppTheme.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
            actions: [
              const LanguageQuickToggleButton(),
              ListenableBuilder(
                listenable: Listenable.merge([
                  NotificationBusService.instance,
                  VaultSecurityController.instance,
                ]),
                builder: (context, _) {
                  final alertCount =
                      NotificationBusService.instance.activeAlertCount;
                  final canLock =
                      VaultSecurityController.instance.status.vaultEncrypted;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _dashBarBtn(
                        key: const Key('dashboard_notifications_btn'),
                        tooltip: l10n.dashNotificationsTooltip,
                        onPressed: () =>
                            Navigator.pushNamed(context, '/notifications'),
                        icon: Badge(
                          isLabelVisible: alertCount > 0,
                          label: Text('$alertCount'),
                          child: Icon(
                            PIcons.notifications_outlined,
                            color: AppTheme.secondary,
                          ),
                        ),
                      ),
                      if (canLock)
                        _dashBarBtn(
                          key: const Key('dashboard_lock_vault_btn'),
                          tooltip: l10n.dashLockVaultTooltip,
                          icon: Icon(
                            PIcons.lock_outline_rounded,
                            color: AppTheme.warning,
                          ),
                          onPressed: () {
                            NotificationBusService.instance.stop();
                            NotificationBusService.instance.clearCachedState();
                            VaultSecurityController.instance.lockVaultNow();
                          },
                        ),
                    ],
                  );
                },
              ),
              _dashBarBtn(
                key: const Key('dashboard_appearance_btn'),
                tooltip: l10n.shellAppearanceTooltip,
                icon: Icon(
                  PIcons.palette_outlined,
                  color: AppTheme.secondary,
                ),
                onPressed: () => Navigator.pushNamed(context, '/appearance'),
              ),
              if (devEnabled)
                _dashBarBtn(
                  key: const Key('dashboard_diagnostics_btn'),
                  tooltip: l10n.shellDiagnosticsTooltip,
                  icon: Icon(
                    PIcons.terminal_rounded,
                    color:
                        _daemonConnected ? AppTheme.success : AppTheme.secondary,
                  ),
                  onPressed: _openSystemIntentSheet,
                ),
              _dashBarBtn(
                key: const Key('dashboard_universal_search_btn'),
                tooltip: l10n.dashSearchTooltip,
                icon: Icon(PIcons.search_rounded, color: AppTheme.secondary),
                onPressed: () => showUniversalSearchSheet(context),
              ),
              _dashBarBtn(
                key: const Key('dashboard_connections_btn'),
                tooltip: l10n.shellSetConnectionsHeader,
                icon: Icon(PIcons.devices_rounded, color: AppTheme.secondary),
                onPressed: _openConnectionsSheet,
              ),
              const SizedBox(width: 2),
              PopupMenuButton<String>(
                key: const Key('dashboard_more_menu_btn'),
                tooltip: l10n.shellMoreOptionsTooltip,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 40,
                  minHeight: 40,
                ),
                icon: Icon(
                  PIcons.more_horiz_rounded,
                  color: AppTheme.secondary,
                  size: 19,
                ),
                color: AppTheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: AppTheme.border),
                ),
                onSelected: (value) {
                  switch (value) {
                    case 'donate':
                      showSupportParabolaSheet(context);
                      break;
                    case 'qr_import':
                      _openQrImporter();
                      break;
                    case 'mass_import':
                      _openMassImport();
                      break;
                    case 'investigator_profile':
                      _openInvestigatorProfileSheet();
                      break;
                    case 'chart_defaults':
                      Navigator.pushNamed(context, '/chart_defaults');
                      break;
                    case 'lenses':
                      showTraditionLensesSheet(context);
                      break;
                    case 'wallpaper':
                      showChartWallpaperSheet(context);
                      break;
                    case 'cast':
                      showCastConnectSheet(context);
                      break;
                    case 'media_studio':
                      Navigator.pushNamed(context, '/content_studio');
                      break;
                    case 'report_problem':
                      showReportProblemSheet(context);
                      break;
                    case 'contribute':
                      showKnowledgeEntryEditorSheet(context);
                      break;
                    case 'backup':
                      Navigator.pushNamed(context, '/backup')
                          .then((_) { if (mounted) _loadCases(); });
                      break;
                    case 'recovery_bin':
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const BackupAndSyncScreen(
                            initialTab: 3,
                          ),
                        ),
                      ).then((_) { if (mounted) _loadCases(); });
                      break;
                    case 'appearance':
                      Navigator.pushNamed(context, '/appearance');
                      break;
                    case 'toggle_multi_tab':
                      AppThemeController.instance.setMultiTabEnabled(
                        !AppThemeController.instance.multiTabEnabled,
                      );
                      break;
                    case 'new_window':
                      ParabolaPlatformService.instance.openNewDesktopWindow(
                        route: '/new_tab',
                        title: l10n.shellNewWindow,
                      );
                      break;
                    case 'intent':
                      _openSystemIntentSheet();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  themedMenuItem(
                    value: 'investigator_profile',
                    icon: PIcons.badge_outlined,
                    iconColor: AppTheme.secondary,
                    label: l10n.dashToolsProfile,
                  ),
                  themedMenuItem(
                    value: 'media_studio',
                    icon: PIcons.auto_awesome_rounded,
                    iconColor: AppTheme.primary,
                    label: l10n.shellMenuCreateShare,
                  ),
                  themedMenuItem(
                    value: 'report_problem',
                    icon: PIcons.bug_report_outlined,
                    iconColor: AppTheme.warning,
                    label: l10n.shellMenuReportProblem,
                  ),
                  if (!AppEdition.isSteam)
                    themedMenuItem(
                      value: 'donate',
                      icon: PIcons.volunteer_activism_rounded,
                      iconColor: AppTheme.secondary,
                      label: l10n.shellSupportParabola,
                    ),
                  themedMenuItem(
                    value: 'qr_import',
                    icon: PIcons.qr_code_scanner_rounded,
                    iconColor: AppTheme.secondary,
                    label: l10n.shellMenuQrImport,
                  ),
                  themedMenuItem(
                    value: 'mass_import',
                    icon: PIcons.upload_file_rounded,
                    iconColor: AppTheme.secondary,
                    label: l10n.shellMenuMassImport,
                  ),
                  themedMenuItem(
                    value: 'chart_defaults',
                    icon: PIcons.tune_rounded,
                    iconColor: AppTheme.primary,
                    label: l10n.dashToolsChartDefaults,
                  ),
                  if (ParabolaFeatureGates.castingEnabled &&
                      AppThemeController.instance.workspacePreferences.showCastIcon)
                    themedMenuItem(
                      value: 'cast',
                      icon: PIcons.cast_rounded,
                      iconColor: AppTheme.secondary,
                      label: l10n.shellMenuCast,
                    ),
                  const PopupMenuDivider(),
                  themedMenuItem(
                    value: 'lenses',
                    icon: PIcons.filter_alt_outlined,
                    iconColor: AppTheme.secondary,
                    label: l10n.kbTraditionLensesTitle,
                  ),
                  themedMenuItem(
                    value: 'wallpaper',
                    icon: PIcons.wallpaper_rounded,
                    iconColor: AppTheme.primary,
                    label: l10n.shellMenuWallpaper,
                  ),
                  themedMenuItem(
                    value: 'contribute',
                    icon: PIcons.edit_note_rounded,
                    iconColor: AppTheme.secondary,
                    label: l10n.shellMenuContribute,
                  ),
                  const PopupMenuDivider(),
                  themedMenuItem(
                    value: 'backup',
                    icon: PIcons.cloud_done_outlined,
                    iconColor: AppTheme.text,
                    label: l10n.shellMenuBackup,
                  ),
                  themedMenuItem(
                    value: 'recovery_bin',
                    icon: PIcons.restore_from_trash_outlined,
                    iconColor: AppTheme.secondary,
                    label: l10n.shellRecoveryBin,
                  ),
                  themedMenuItem(
                    value: 'appearance',
                    icon: PIcons.palette_outlined,
                    iconColor: AppTheme.text,
                    label: l10n.shellMenuThemes,
                  ),
                  themedMenuItem(
                    key: const Key('dashboard_menu_toggle_multi_tab'),
                    value: 'toggle_multi_tab',
                    icon: AppThemeController.instance.multiTabEnabled
                        ? PIcons.tab_rounded
                        : PIcons.tab_unselected_rounded,
                    iconColor: AppThemeController.instance.multiTabEnabled
                        ? AppTheme.secondary
                        : AppTheme.textMuted,
                    label: AppThemeController.instance.multiTabEnabled
                        ? l10n.shellMenuDisableMultiTab
                        : l10n.shellMenuEnableMultiTab,
                  ),
                  if (ParabolaPlatformService.instance.supportsMultiWindow &&
                      AppThemeController.instance.multiWindowEnabled)
                    themedMenuItem(
                      key: const Key('dashboard_menu_new_window'),
                      value: 'new_window',
                      icon: PIcons.open_in_new_rounded,
                      iconColor: AppTheme.secondary,
                      label: l10n.shellMenuNewDesktopWindow,
                    ),
                  if (devEnabled)
                    themedMenuItem(
                      value: 'intent',
                      icon: PIcons.terminal_rounded,
                      iconColor: AppTheme.textMuted,
                      label: l10n.shellMenuIntentBus,
                    ),
                ],
              ),
            ],
          ),
      body: IndexedStack(
        index: _homeIsNow ? _selectedNavTab + 1 : _selectedNavTab.clamp(0, 3),
        children: [
          if (_homeIsNow) _buildHereAndNowTab(),
          RefreshIndicator(
        onRefresh: () async {
          await Future.wait([_loadCases(), _loadCurrentSky()]);
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildCurrentSkyBanner(),
                    const PinnedFeaturesStrip(),
                    const SizedBox(height: 10),
                    if (AppThemeController.instance.investigatorProfile.hasProfile) ...[
                      _buildInvestigatorProfileCard(AppThemeController.instance),
                      const SizedBox(height: 12),
                    ] else ...[
                      FilledButton.tonalIcon(
                        key: const Key('dashboard_my_chart_setup_btn'),
                        onPressed: () => _openInvestigatorProfileSheet(),
                        icon: const Icon(PIcons.badge_outlined, size: 18),
                        label: Text(l10n.shellMyChartSetUp),
                        style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48)),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _buildExploreToolsSection(),
                    const SizedBox(height: 14),
                    _buildSearchAndFilters(),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const Key('dashboard_how_cases_work_btn'),
                        onPressed: () => showKnowledgebaseArticleSheet(context,
                            slug: 'kb://guides/cases'),
                        icon: const Icon(PIcons.info_outline_rounded, size: 16),
                        label: Text(l10n.caseHowCasesWork),
                      ),
                    ),
                    if (!_loading && visibleCases.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 24, 8, 32),
                          child: _cases.isEmpty
                              ? ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 420),
                                  child: Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surface,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(color: AppTheme.border),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          PIcons.folder_open_rounded,
                                          color: AppTheme.secondary,
                                          size: 40,
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          l10n.shellEmptyVaultTitle,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: AppTheme.text,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          l10n.shellEmptyVaultBody,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: AppTheme.textMuted,
                                            fontSize: 13,
                                            height: 1.4,
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                        Wrap(
                                          spacing: 10,
                                          runSpacing: 10,
                                          alignment: WrapAlignment.center,
                                          children: [
                                            ElevatedButton.icon(
                                              key: const Key('empty_vault_create_btn'),
                                              onPressed: () {
                                                Navigator.pushNamed(
                                                  context,
                                                  '/create_case',
                                                ).then((_) {
                                                  if (mounted) _loadCases();
                                                });
                                              },
                                              icon: const Icon(PIcons.add_rounded),
                                              label: Text(l10n.shellCreateFirstChart),
                                            ),
                                            OutlinedButton.icon(
                                              key: const Key('empty_vault_restore_btn'),
                                              onPressed: () {
                                                Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        const BackupAndSyncScreen(
                                                      initialTab: 0,
                                                    ),
                                                  ),
                                                ).then((_) {
                                                  if (mounted) _loadCases();
                                                });
                                              },
                                              icon: const Icon(
                                                  PIcons.restore_page_outlined),
                                              label: Text(l10n.shellRestoreBackup),
                                            ),
                                            OutlinedButton.icon(
                                              key: const Key(
                                                  'empty_vault_investigator_btn'),
                                              onPressed: () =>
                                                  _openInvestigatorProfileSheet(),
                                              icon: const Icon(PIcons.badge_outlined),
                                              label: Text(
                                                  l10n.shellSetUpProfile),
                                            ),
                                            OutlinedButton.icon(
                                              key: const Key(
                                                  'empty_vault_mass_import_btn'),
                                              onPressed: () =>
                                                  Navigator.pushNamed(
                                                          context, '/mass_import')
                                                      .then((_) {
                                                if (mounted) _loadCases();
                                              }),
                                              icon: const Icon(
                                                  PIcons.upload_file_rounded),
                                              label:
                                                  Text(l10n.shellImportRivalCharts),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : Text(
                                  l10n.shellNoCasesMatch(_searchQuery),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: AppTheme.textMuted),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(child: SkeletonCaseList())
            else if (visibleCases.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _buildCaseCard(visibleCases[index]),
                    childCount: visibleCases.length,
                  ),
                ),
              ),
            if (AdEditionPolicy.adsAllowed)
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: AdBannerSlot(slot: AdSlot.dashboardFooter),
                ),
              ),
          ],
        ),
      ),
          _buildDashboardKnowledgeTab(),
          _buildToolsTabBody(devEnabled),
          _buildSettingsTabBody(devEnabled),
        ],
      ),
      floatingActionButton: _buildDashboardFab(),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IosFrostedNavBar(
            key: const Key('parabola_bottom_nav_bar'),
            currentIndex:
                _homeIsNow ? _selectedNavTab + 1 : _selectedNavTab.clamp(0, 3),
            onTap: (idx) {
              final tab = _homeIsNow ? idx - 1 : idx;
              // Tapping Here & Now casts this moment and offers to save it.
              if (tab == -1) return _openLiveSkyChart();
              setState(() => _selectedNavTab = tab);
            },
            items: [
              if (_homeIsNow)
                IosNavItem(
                  key: const Key('nav_tab_here_and_now'),
                  icon: PIcons.public_rounded,
                  activeIcon: PIcons.public_rounded,
                  label: l10n.shellNavNow,
                ),
              IosNavItem(
                key: const Key('nav_tab_cases'),
                icon: PIcons.auto_awesome_mosaic_outlined,
                activeIcon: PIcons.auto_awesome_mosaic_rounded,
                label: l10n.navCases,
              ),
              IosNavItem(
                key: const Key('nav_tab_knowledge'),
                icon: PIcons.menu_book_outlined,
                activeIcon: PIcons.menu_book_rounded,
                label: AppThemeController.instance.activeLanguageCode == 'en'
                    ? 'Knowledge'
                    : l10n.navKnowledgebase,
              ),
              IosNavItem(
                key: const Key('nav_tab_tools'),
                icon: PIcons.explore_outlined,
                activeIcon: PIcons.explore_rounded,
                label: AppThemeController.instance.activeLanguageCode == 'en'
                    ? 'Tools'
                    : l10n.navTools,
              ),
              IosNavItem(
                key: const Key('nav_tab_settings'),
                icon: PIcons.tune_outlined,
                activeIcon: PIcons.tune_rounded,
                label: l10n.navSettings,
              ),
            ],
          ),
        ],
      ),
        );
      },
    );
  }

  /// App-bar action with a >=40 pt visual box. Material's padded tap target
  /// supplies the 48 pt hit region without inflating the row further.
  Widget _dashBarBtn({
    Key? key,
    required Widget icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.padded,
        minimumSize: const Size(40, 40),
        padding: EdgeInsets.zero,
        iconSize: 19,
      ),
      icon: icon,
      onPressed: onPressed,
    );
  }

  Widget? _buildDashboardFab() {
    if (_selectedNavTab == 0) {
      return FloatingActionButton(
        key: const Key('dashboard_new_case_fab'),
        tooltip: _l.shellNewCaseTooltip,
        onPressed: () async {
          await Navigator.pushNamed(context, '/create_case');
          _loadCases();
        },
        backgroundColor: AppTheme.primary,
        elevation: AppDepth.fab,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        child: Icon(PIcons.add, size: 26, color: AppTheme.onPrimary),
      );
    }
    if (_selectedNavTab == 1 && _kbSubTab == 0) {
      return FloatingActionButton(
        key: const Key('kb_fab_contribute_btn'),
        tooltip: _l.shellContributeEntry,
        onPressed: () => showKnowledgeEntryEditorSheet(context),
        backgroundColor: AppTheme.secondary,
        elevation: AppDepth.fab,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        child: Icon(PIcons.edit_note_rounded, size: 24, color: AppTheme.onSecondary),
      );
    }
    return null;
  }

  Widget _buildDashboardKnowledgeTab() {
    final showLibrary =
        ParabolaFeatureGates.knowledgeLibraryEnabled && _kbSubTab == 1;
    return Column(
      key: const Key('dashboard_kb_tab_view'),
      children: [
        if (ParabolaFeatureGates.knowledgeLibraryEnabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: AppDensity.compact,
                selectedBackgroundColor:
                    AppTheme.primary.withValues(alpha: 0.2),
                selectedForegroundColor: AppTheme.secondary,
              ),
              segments: [
                ButtonSegment<int>(
                  value: 0,
                  label: Text(
                    _l.shellKbArticlesLenses,
                    key: const Key('dashboard_kb_seg_articles'),
                  ),
                ),
                ButtonSegment<int>(
                  value: 1,
                  label: Text(
                    _l.kbTabClassicalLibrary,
                    key: const Key('dashboard_kb_seg_library'),
                  ),
                ),
              ],
              selected: {_kbSubTab},
              onSelectionChanged: (sel) =>
                  setState(() => _kbSubTab = sel.first),
            ),
          ),
        Expanded(
          child: showLibrary
              ? const PublicDomainLibraryView()
              : const KnowledgebaseBrowserView(),
        ),
      ],
    );
  }

  /// The live chart of this moment here, with its own navigation so the
  /// bottom bar stays.
  Widget _buildHereAndNowTab() {
    final jdNow = nowUtcJd();
    // The app's own route table, so pushes inside the tab work as anywhere.
    final appRoutes = Navigator.of(context, rootNavigator: true).widget.onGenerateRoute;
    return Navigator(
      key: ValueKey('here_and_now_$_nowEpoch'),
      onGenerateRoute: (settings) => settings.name == '/'
          ? MaterialPageRoute<void>(
              settings: RouteSettings(name: '/chart_view', arguments: _liveSkyArgs(jdNow)),
              builder: (_) => const ChartViewScreen(),
            )
          : appRoutes?.call(settings),
    );
  }

  Widget _buildToolsTabBody(bool devEnabled) {
    final ctrl = AppThemeController.instance;
    final lenses = ctrl.knowledgeLenses;
    final appearance = ctrl.chartAppearance;
    final lensSummary = lenses.showAllLenses
        ? _l.shellAllTraditionsShown
        : _l.shellLensesActive(lenses.enabledLenses.length);
    final wallpaperTitle = kChartWallpaperPresets
        .firstWhere(
          (p) => p.id == appearance.wallpaperPresetId,
          orElse: () => kChartWallpaperPresets.first,
        )
        .title;

    return ListView(
      key: const Key('dashboard_tools_tab_view'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        IosGroupedCard(
          header: _l.shellToolsEphemerisHeader,
          children: [
            IosGroupedRow(
              icon: PIcons.public_rounded,
              iconBgColor: AppTheme.secondary,
              title: _l.shellToolHereNow,
              subtitle: _l.shellToolHereNowSub,
              onTap: _openLiveSkyChart,
            ),
            IosGroupedRow(
              icon: PIcons.travel_explore_rounded,
              iconBgColor: AppTheme.primary,
              title: _l.shellNewTabPlanetarium,
              subtitle: _l.shellToolPlanetariumSub,
              onTap: _openPlanetariumNow,
            ),
            IosGroupedRow(
              key: const Key('tools_sky_calendar_row'),
              icon: PIcons.calendar_month_rounded,
              iconBgColor: AppTheme.gold,
              title: _l.shellTabSkyCalendar,
              subtitle: _l.shellNewTabSkyCalendarSub,
              onTap: () => Navigator.pushNamed(context, '/sky_calendar'),
            ),
            IosGroupedRow(
              key: const Key('tools_almanac_row'),
              icon: PIcons.nights_stay_rounded,
              iconBgColor: AppTheme.success,
              title: _l.almTitle,
              subtitle: _l.almFeatureSub,
              onTap: () => Navigator.pushNamed(context, '/almanac'),
            ),
            IosGroupedRow(
              key: const Key('tools_stargazing_row'),
              icon: PIcons.nights_stay_rounded,
              iconBgColor: const Color(0xFF2E3A7A),
              title: _l.stargazeTitle,
              subtitle: _l.stargazeToolSub,
              onTap: () => Navigator.pushNamed(context, '/stargazing'),
            ),
            IosGroupedRow(
              key: const Key('tools_progressions_row'),
              icon: PIcons.trending_up_rounded,
              iconBgColor: const Color(0xFFFF9F0A),
              title: _l.progTitle,
              subtitle: _l.progCardHint,
              onTap: () => Navigator.pushNamed(context, '/progressions'),
            ),
            IosGroupedRow(
              icon: PIcons.linear_scale_rounded,
              iconBgColor: const Color(0xFF0A84FF),
              title: _l.shellNewTabTimeline,
              subtitle: _l.shellToolTimelineSub,
              onTap: () => Navigator.pushNamed(context, '/timeline'),
            ),
            IosGroupedRow(
              icon: PIcons.manage_search_rounded,
              iconBgColor: const Color(0xFF30D158),
              title: _l.shellToolPatterns,
              subtitle: _l.shellToolPatternsSub,
              onTap: () => Navigator.pushNamed(context, '/pattern_search'),
            ),
            IosGroupedRow(
              icon: PIcons.auto_awesome_rounded,
              iconBgColor: const Color(0xFFBF5AF2),
              title: _l.shellToolSidereal,
              subtitle: _l.shellToolSiderealSub,
              onTap: () => Navigator.pushNamed(context, '/sidereal_observatory'),
            ),
            IosGroupedRow(
              key: const Key('tools_observatory_hub_row'),
              icon: PIcons.auto_awesome_mosaic_rounded,
              iconBgColor: const Color(0xFF5E5CE6),
              title: _l.shellToolObservatory,
              subtitle: _l.shellToolObservatorySub,
              onTap: () {
                final ctx = resolveSmartChartFallback();
                Navigator.pushNamed(
                  context,
                  '/observatory',
                  arguments: ctx.toObservatoryArgs(),
                );
              },
            ),
            IosGroupedRow(
              key: const Key('tools_content_studio_row'),
              icon: PIcons.auto_awesome_rounded,
              iconBgColor: const Color(0xFFBF5AF2),
              title: _l.shellToolCreateShare,
              subtitle: _l.shellToolCreateShareSub,
              onTap: () => Navigator.pushNamed(context, '/content_studio'),
            ),
            IosGroupedRow(
              key: const Key('tools_widget_studio_row'),
              icon: PIcons.widgets_rounded,
              iconBgColor: const Color(0xFFFF9F0A),
              title: _l.shellToolWidgets,
              subtitle: _l.shellToolWidgetsSub,
              onTap: () => Navigator.pushNamed(context, '/widget_studio'),
            ),
            IosGroupedRow(
              key: const Key('tools_circles_row'),
              icon: PIcons.people_outline_rounded,
              iconBgColor: const Color(0xFFFF375F),
              title: _l.shellToolCircles,
              subtitle: _l.shellToolCirclesSub,
              onTap: () => Navigator.pushNamed(context, '/circles'),
            ),
            IosGroupedRow(
              key: const Key('tools_synastry_row'),
              icon: PIcons.auto_awesome_rounded,
              iconBgColor: const Color(0xFFFF9F0A),
              title: _l.shellToolSynastry,
              subtitle: _l.shellToolSynastrySub,
              onTap: () => Navigator.pushNamed(context, '/synastry'),
            ),
            IosGroupedRow(
              key: const Key('tools_live_session_row'),
              icon: PIcons.videocam_rounded,
              iconBgColor: const Color(0xFFBF5AF2),
              title: _l.sessTitle,
              subtitle: _l.sessEntrySub,
              onTap: () => showCollabSessionSheet(context),
            ),
            IosGroupedRow(
              key: const Key('tools_multi_wheel_row'),
              icon: PIcons.grid_view_rounded,
              iconBgColor: AppTheme.primary,
              title: _l.shellToolMultiWheel,
              subtitle: _l.shellToolMultiWheelSub,
              onTap: () => Navigator.pushNamed(context, '/multi_wheel'),
            ),
            IosGroupedRow(
              icon: PIcons.calendar_month_outlined,
              iconBgColor: const Color(0xFFFF9F0A),
              title: _l.shellToolYearEphemeris,
              subtitle: _l.shellToolYearEphemerisSub,
              onTap: () => Navigator.pushNamed(context, '/year_ephemeris'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSetConnectionsHeader,
          children: [
            IosGroupedRow(
              key: const Key('tools_connections_row'),
              icon: PIcons.devices_rounded,
              iconBgColor: const Color(0xFF0A84FF),
              title: _l.connSheetTitle,
              subtitle: _l.connToolsSub,
              onTap: _openConnectionsSheet,
            ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellToolsKnowledgeHeader,
          children: [
            IosGroupedRow(
              icon: PIcons.filter_alt_outlined,
              iconBgColor: const Color(0xFF5E5CE6),
              title: _l.kbTraditionLensesTitle,
              subtitle: lensSummary,
              onTap: () => showTraditionLensesSheet(context),
            ),
            IosGroupedRow(
              icon: PIcons.edit_note_rounded,
              iconBgColor: const Color(0xFFFF375F),
              title: _l.shellContributeEntry,
              subtitle: _l.shellToolContributeSub,
              onTap: () => showKnowledgeEntryEditorSheet(context),
            ),
            IosGroupedRow(
              icon: PIcons.wallpaper_rounded,
              iconBgColor: const Color(0xFF64D2FF),
              title: _l.shellWallpaperSheetTitle,
              subtitle: appearance.wheelFrostedGlass
                  ? _l.shellFrostedWheelOn(wallpaperTitle)
                  : wallpaperTitle,
              onTap: () => showChartWallpaperSheet(context),
            ),
            if (devEnabled)
              IosGroupedRow(
                icon: PIcons.input_rounded,
                iconBgColor: const Color(0xFF8E8E93),
                title: _l.shellToolIntentBus,
                subtitle: _l.shellToolIntentBusSub,
                onTap: _openSystemIntentSheet,
              ),
            if (devEnabled)
              IosGroupedRow(
                key: const Key('tools_scripting_studio_row'),
                icon: PIcons.code_rounded,
                iconBgColor: const Color(0xFF5E5CE6),
                title: _l.shellToolPowerGlove,
                subtitle: _l.shellToolPowerGloveSub,
                onTap: () => showSystemDiagnosticsSheet(context, initialTab: 1),
              ),
            if (devEnabled)
              IosGroupedRow(
                key: const Key('tools_script_guide_row'),
                icon: PIcons.menu_book_rounded,
                iconBgColor: const Color(0xFF30D158),
                title: _l.shellToolPowerGloveGuide,
                subtitle: _l.shellToolPowerGloveGuideSub,
                onTap: () => Navigator.pushNamed(context, '/script_guide'),
              ),
          ],
        ),
      ],
    );
  }

  /// The profile's chart, as far as the loaded case summaries know it (their primary chart).
  Map<String, dynamic>? _selfChartOf(String? caseId, String? chartId) {
    final pc = _cases.where((c) => c['id'] == caseId).firstOrNull?['primaryChart'];
    if (pc is! Map<String, dynamic>) return null;
    return chartId == null || pc['id'] == chartId ? pc : null;
  }

  Widget _buildInvestigatorProfileCard(AppThemeController ctrl) {
    final prof = ctrl.investigatorProfile;
    final defs = ctrl.defaultChartSettings;
    final cleanName = prof.displayName.trim().isNotEmpty
        ? prof.displayName.trim()
        : _l.dashToolsProfile;
    final initials = cleanName
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();
    final traditionLabel = prof.focusTradition.isEmpty
        ? _l.shellEclectic
        : prof.focusTradition.toUpperCase();

    return Container(
      key: const Key('dashboard_investigator_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ChartAvatar(
                key: const Key('dashboard_investigator_avatar'),
                caseId: prof.caseId,
                chart: _selfChartOf(prof.caseId, prof.chartId),
                size: 36,
                excludeSemantics: true,
                fallback: CircleAvatar(
                  radius: 18,
                  backgroundColor: AppTheme.primary.withValues(alpha: 0.18),
                  child: Text(
                    initials.isEmpty ? 'I' : initials,
                    style: TextStyle(
                      color: AppTheme.primaryText,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            cleanName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                        if (prof.pronouns.trim().isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(
                            '(${prof.pronouns.trim()})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      defs.summaryLabel(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.secondary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: AppTheme.secondary.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  traditionLabel,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (prof.caseId != null)
                FilledButton.tonalIcon(
                  key: const Key('dashboard_my_chart_btn'),
                  onPressed: () {
                    // Beginners mostly want their own wheel: open it directly when there is one.
                    final own = _cases
                        .where((c) => c['id'] == prof.caseId)
                        .firstOrNull;
                    if (own != null && own['primaryChart'] is Map) {
                      _openPrimaryChartDirect(own);
                      return;
                    }
                    Navigator.pushNamed(
                      context,
                      '/case_workspace',
                      arguments: {'caseId': prof.caseId},
                    ).then((_) {
                      if (mounted) _loadCases();
                    });
                  },
                  icon: const Icon(PIcons.auto_graph_rounded, size: 15),
                  label: Text(_l.shellMyChart, style: const TextStyle(fontSize: 12)),
                  style: FilledButton.styleFrom(
                    visualDensity: AppDensity.compact,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.pushNamed(context, '/chart_defaults'),
                icon: const Icon(PIcons.tune_rounded, size: 15),
                label: Text(_l.shellTabChartDefaults,
                    style: const TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('dashboard_investigator_edit_btn'),
                onPressed: () => _openInvestigatorProfileSheet(),
                icon: const Icon(PIcons.edit_outlined, size: 15),
                label: Text(_l.shellEditProfile,
                    style: const TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsTabBody(bool devEnabled) {
    final ctrl = AppThemeController.instance;
    final prof = ctrl.investigatorProfile;
    final appearance = ctrl.chartAppearance;
    final lenses = ctrl.knowledgeLenses;
    final wallpaperTitle = appearance.wallpaperKind == 'custom_file'
        ? _l.shellCustomPhoto
        : kChartWallpaperPresets
            .firstWhere(
              (p) => p.id == appearance.wallpaperPresetId,
              orElse: () => kChartWallpaperPresets.first,
            )
            .title;

    return ListView(
      key: const Key('dashboard_settings_tab_view'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        IosGroupedCard(
          header: _l.shellSettingsHomeHeader,
          children: [
            IosGroupedRow(
              key: const Key('settings_keyboard_shortcuts'),
              icon: PIcons.keyboard_rounded,
              iconBgColor: const Color(0xFF636366),
              title: _l.shellSetKeyboard,
              subtitle: _l.shellSetKeyboardSub,
              onTap: () => Navigator.pushNamed(context, '/keyboard_shortcuts'),
            ),
            IosGroupedRow(
              key: const Key('settings_link'),
              icon: PIcons.link_rounded,
              iconBgColor: const Color(0xFF5856D6),
              title: _l.shellSetLink,
              subtitle: _l.shellSetLinkSub,
              onTap: () => Navigator.pushNamed(context, '/link'),
            ),
            IosGroupedRow(
              key: const Key('settings_home_here_and_now'),
              icon: PIcons.public_rounded,
              iconBgColor: AppTheme.secondary,
              title: _l.shellSetHomeNow,
              subtitle: _l.shellSetHomeNowSub,
              trailing: Switch.adaptive(
                key: const Key('settings_home_here_and_now_switch'),
                value: _homeIsNow,
                onChanged: (on) {
                  final ctrl = AppThemeController.instance;
                  ctrl.updateWorkspacePreferences(ctrl.workspacePreferences
                      .copyWith(homePage: on ? 'here_and_now' : 'cases'));
                  setState(() => _selectedNavTab = 3); // stay on Settings
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSetConnectionsHeader,
          children: [
            IosGroupedRow(
              key: const Key('settings_share_action_switch'),
              icon: PIcons.ios_share_rounded,
              iconBgColor: const Color(0xFF30D158),
              title: _l.connShareTitle,
              subtitle: _l.connShareSub,
              trailing: Switch.adaptive(
                value: ctrl.workspacePreferences.showShareIcon,
                onChanged: (v) => ctrl.updateWorkspacePreferences(
                  ctrl.workspacePreferences.copyWith(showShareIcon: v),
                ),
              ),
              onTap: () => ctrl.updateWorkspacePreferences(
                ctrl.workspacePreferences.copyWith(
                  showShareIcon: !ctrl.workspacePreferences.showShareIcon,
                ),
              ),
            ),
            if (ParabolaFeatureGates.castingEnabled)
              IosGroupedRow(
                key: const Key('settings_cast_action_switch'),
                icon: PIcons.cast_rounded,
                iconBgColor: const Color(0xFF5E5CE6),
                title: _l.shellMenuCast,
                subtitle: _l.connCastSub,
                trailing: Switch.adaptive(
                  value: ctrl.workspacePreferences.showCastIcon,
                  onChanged: (v) => ctrl.updateWorkspacePreferences(
                    ctrl.workspacePreferences.copyWith(showCastIcon: v),
                  ),
                ),
                onTap: () => ctrl.updateWorkspacePreferences(
                  ctrl.workspacePreferences.copyWith(
                    showCastIcon: !ctrl.workspacePreferences.showCastIcon,
                  ),
                ),
              ),
            IosGroupedRow(
              key: const Key('settings_lan_action_switch'),
              icon: PIcons.devices_rounded,
              iconBgColor: const Color(0xFF0A84FF),
              title: _l.shellToolLanSync,
              subtitle: _l.shellToolLanSyncSub,
              trailing: Switch.adaptive(
                value: ctrl.workspacePreferences.showLanSyncIcon,
                onChanged: (v) => ctrl.updateWorkspacePreferences(
                  ctrl.workspacePreferences.copyWith(showLanSyncIcon: v),
                ),
              ),
              onTap: () => ctrl.updateWorkspacePreferences(
                ctrl.workspacePreferences.copyWith(
                  showLanSyncIcon: !ctrl.workspacePreferences.showLanSyncIcon,
                ),
              ),
            ),
            IosGroupedRow(
              key: const Key('settings_auto_reconnect_switch'),
              icon: PIcons.sync_rounded,
              iconBgColor: const Color(0xFF64D2FF),
              title: _l.shellSetAutoReconnect,
              subtitle: _l.shellSetAutoReconnectSub,
              trailing: Switch.adaptive(
                key: const Key('settings_auto_reconnect_toggle'),
                value: ctrl.workspacePreferences.autoReconnectPairedDevices,
                onChanged: _setAutoReconnect,
              ),
              onTap: () => _setAutoReconnect(
                !ctrl.workspacePreferences.autoReconnectPairedDevices,
              ),
            ),
            IosGroupedRow(
              key: const Key('settings_manage_peers_row'),
              icon: PIcons.hub_rounded,
              iconBgColor: const Color(0xFF0A84FF),
              title: _l.connManagePeers,
              subtitle: _l.connManagePeersSub,
              onTap: () => Navigator.pushNamed(context, '/lan_sync'),
            ),
            IosGroupedRow(
              icon: PIcons.cloud_done_outlined,
              iconBgColor: const Color(0xFF64D2FF),
              title: _l.shellSetBackup,
              subtitle: _l.shellSetBackupSub,
              onTap: () => Navigator.pushNamed(context, '/backup')
                  .then((_) { if (mounted) _loadCases(); }),
            ),
            IosGroupedRow(
              key: const Key('settings_recovery_bin_row'),
              icon: PIcons.restore_from_trash_outlined,
              iconBgColor: const Color(0xFFFF9F0A),
              title: _l.shellRecoveryBin,
              subtitle: _l.shellSetRecoveryBinSub,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const BackupAndSyncScreen(initialTab: 3),
                ),
              ).then((_) { if (mounted) _loadCases(); }),
            ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSettingsAppearanceHeader,
          children: [
            IosGroupedRow(
              icon: PIcons.palette_outlined,
              iconBgColor: AppTheme.primary,
              title: _l.shellSetThemes,
              subtitle: _l.shellSetThemesSub,
              onTap: () => Navigator.pushNamed(context, '/appearance'),
            ),
            IosGroupedRow(
              icon: PIcons.wallpaper_rounded,
              iconBgColor: const Color(0xFF0A84FF),
              title: _l.shellWallpaperSheetTitle,
              subtitle: appearance.wheelFrostedGlass
                  ? _l.shellWallpaperBlurSummary(wallpaperTitle, appearance.wheelBlurSigma.round())
                  : wallpaperTitle,
              onTap: () => showChartWallpaperSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSettingsKnowledgeHeader,
          children: [
            IosGroupedRow(
              icon: PIcons.filter_alt_outlined,
              iconBgColor: const Color(0xFF5E5CE6),
              title: _l.kbTraditionLensesTitle,
              subtitle: lenses.showAllLenses
                  ? _l.shellAllLensesEnabled
                  : lenses.enabledLenses.join(', '),
              onTap: () => showTraditionLensesSheet(context),
            ),
            IosGroupedRow(
              icon: PIcons.menu_book_outlined,
              iconBgColor: const Color(0xFF30D158),
              title: _l.shellSetOpenKb,
              subtitle: _l.shellSetOpenKbSub,
              onTap: () => Navigator.pushNamed(context, '/knowledgebase'),
            ),
            IosGroupedRow(
              key: const Key('settings_notifications_row'),
              icon: PIcons.notifications_active_outlined,
              iconBgColor: const Color(0xFFFF453A),
              title: _l.shellSetNotifications,
              subtitle: _l.shellSetNotificationsSub,
              onTap: () => Navigator.pushNamed(context, '/notifications'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSettingsDevHeader,
          children: [
            IosGroupedRow(
              icon: PIcons.developer_mode_rounded,
              iconBgColor: const Color(0xFF8E8E93),
              title: _l.shellSetDevOptions,
              subtitle: _l.shellSetDevOptionsSub,
              trailing: Switch.adaptive(
                key: const Key('settings_tab_dev_options_switch'),
                value: devEnabled,
                onChanged: (v) => ctrl.setDeveloperOptionsEnabled(v),
              ),
              onTap: () => ctrl.setDeveloperOptionsEnabled(!devEnabled),
            ),
            if (devEnabled)
              IosGroupedRow(
                icon: PIcons.terminal_rounded,
                iconBgColor: const Color(0xFFFF9F0A),
                title: _l.shellSetIntentConsole,
                subtitle: _l.shellSetIntentConsoleSub,
                onTap: _openSystemIntentSheet,
              ),
            if (devEnabled)
              IosGroupedRow(
                key: const Key('settings_scripting_studio_row'),
                icon: PIcons.code_rounded,
                iconBgColor: const Color(0xFF5E5CE6),
                title: _l.shellSetPowerGlove,
                subtitle: _l.shellSetPowerGloveSub,
                onTap: () => showSystemDiagnosticsSheet(context, initialTab: 1),
              ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSettingsInvestigatorHeader,
          children: [
            IosGroupedRow(
              key: const Key('settings_investigator_profile_row'),
              icon: PIcons.badge_outlined,
              iconBgColor: const Color(0xFFFF9F0A),
              title: _l.dashToolsProfile,
              subtitle: prof.hasProfile
                  ? '${prof.displayName.isNotEmpty ? prof.displayName : _l.shellProfile} • ${prof.focusTradition}'
                  : _l.shellSetProfileSub,
              onTap: () => _openInvestigatorProfileSheet(),
            ),
            IosGroupedRow(
              key: const Key('settings_chart_defaults_row'),
              icon: PIcons.tune_rounded,
              iconBgColor: const Color(0xFFBF5AF2),
              title: _l.dashToolsChartDefaults,
              subtitle: ctrl.defaultChartSettings.summaryLabel(),
              onTap: () => Navigator.pushNamed(context, '/chart_defaults'),
            ),
            Builder(
              builder: (_) {
                final userLoc = UserLocationService.instance.currentLocation;
                return IosGroupedRow(
                  key: const Key('settings_user_location_row'),
                  icon: PIcons.my_location_rounded,
                  iconBgColor: const Color(0xFF0A84FF),
                  title: _l.shellSetLocation,
                  subtitle: '${userLoc.locationName} (${userLoc.source})',
                  onTap: () => UserLocationService.instance.ensureDetected(
                    forceRefresh: true,
                    promptPermission: true,
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSettingsWorkspaceHeader,
          children: [
            IosGroupedRow(
              icon: PIcons.tab_rounded,
              iconBgColor: AppTheme.primary,
              title: _l.shellSetMultiTab,
              subtitle: _l.shellSetMultiTabSub,
              trailing: Switch.adaptive(
                key: const Key('settings_multi_tab_switch'),
                value: ctrl.multiTabEnabled,
                onChanged: (v) => ctrl.setMultiTabEnabled(v),
              ),
              onTap: () => ctrl.setMultiTabEnabled(!ctrl.multiTabEnabled),
            ),
            IosGroupedRow(
              icon: PIcons.open_in_new_rounded,
              iconBgColor: const Color(0xFF30D158),
              title: _l.shellSetMultiWindow,
              subtitle: _l.shellSetMultiWindowSub,
              trailing: Switch.adaptive(
                key: const Key('settings_multi_window_switch'),
                value: ctrl.multiWindowEnabled,
                onChanged: (v) => ctrl.setMultiWindowEnabled(v),
              ),
              onTap: () => ctrl.setMultiWindowEnabled(!ctrl.multiWindowEnabled),
            ),
            IosGroupedRow(
              icon: PIcons.restore_rounded,
              iconBgColor: const Color(0xFF64D2FF),
              title: _l.shellSetReopenTabs,
              subtitle: _l.shellSetReopenTabsSub,
              trailing: Switch.adaptive(
                key: const Key('settings_reopen_tabs_switch'),
                value: ctrl.workspacePreferences.reopenTabsOnStartup,
                onChanged: (v) => ctrl.updateWorkspacePreferences(
                  ctrl.workspacePreferences.copyWith(reopenTabsOnStartup: v),
                ),
              ),
              onTap: () => ctrl.updateWorkspacePreferences(
                ctrl.workspacePreferences.copyWith(
                  reopenTabsOnStartup:
                      !ctrl.workspacePreferences.reopenTabsOnStartup,
                ),
              ),
            ),
            if (ctrl.multiTabEnabled)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Icon(PIcons.view_stream_rounded,
                        size: 18, color: AppTheme.textMuted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _l.shellSetTabBarPosition,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    ChoiceChip(
                      key: const Key('settings_tab_bar_top_chip'),
                      label: Text(_l.shellTop),
                      selected:
                          ctrl.workspacePreferences.tabBarPosition != 'bottom',
                      onSelected: (_) => ctrl.updateWorkspacePreferences(
                        ctrl.workspacePreferences
                            .copyWith(tabBarPosition: 'top'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      key: const Key('settings_tab_bar_bottom_chip'),
                      label: Text(_l.shellBottom),
                      selected:
                          ctrl.workspacePreferences.tabBarPosition == 'bottom',
                      onSelected: (_) => ctrl.updateWorkspacePreferences(
                        ctrl.workspacePreferences
                            .copyWith(tabBarPosition: 'bottom'),
                      ),
                    ),
                  ],
                ),
              ),
            if (ParabolaPlatformService.instance.supportsMultiWindow &&
                ctrl.multiWindowEnabled)
              IosGroupedRow(
                key: const Key('settings_open_new_window_btn'),
                icon: PIcons.add_to_queue_rounded,
                iconBgColor: const Color(0xFFFF9F0A),
                title: _l.shellOpenNewWindow,
                subtitle: _l.shellSetNewWindowSub,
                onTap: () =>
                    ParabolaPlatformService.instance.openNewDesktopWindow(
                  route: '/new_tab',
                  title: _l.shellNewWindow,
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        IosGroupedCard(
          header: _l.shellSettingsAboutHeader,
          children: [
            if (!AppEdition.isSteam)
              IosGroupedRow(
                key: const Key('settings_support_row'),
                icon: PIcons.volunteer_activism_rounded,
                iconBgColor: const Color(0xFFFF375F),
                title: _l.shellSupportParabola,
                subtitle: _l.shellSetSupportSub,
                onTap: () => showSupportParabolaSheet(context),
              ),
            // The reasoning for ads lives on the website, not in the app (ad
            // network rules forbid in-app "support us" wording near ads).
            if (AppEdition.isStore && !AdEditionPolicy.inIndia)
              IosGroupedRow(
                key: const Key('settings_why_ads_row'),
                icon: PIcons.info_outline_rounded,
                iconBgColor: const Color(0xFF8E8E93),
                title: l10nOf(context).adsWhyAdsTitle,
                subtitle: l10nOf(context).adsWhyAdsSubtitle,
                onTap: () => ParabolaPlatformService.instance
                    .openExternalUrl('https://deptoftheunseen.science/parabola/why-ads/'),
              ),
            IosGroupedRow(
              key: const Key('settings_report_problem_row'),
              icon: PIcons.bug_report_outlined,
              iconBgColor: const Color(0xFFFF9500),
              title: _l.shellSetReport,
              subtitle: _l.shellSetReportSub,
              onTap: () => showReportProblemSheet(context),
            ),
            IosGroupedRow(
              key: const Key('settings_version_row'),
              icon: PIcons.info_outline_rounded,
              iconBgColor: const Color(0xFF8E8E93),
              title: _l.shellVersion,
              subtitle: appVersionLabel,
            ),
            IosGroupedRow(
              key: const Key('settings_licenses_row'),
              icon: PIcons.gavel_rounded,
              iconBgColor: const Color(0xFF5E5CE6),
              title: _l.shellSetLicenses,
              subtitle: 'Apache-2.0 • Laminar One (JPL DE441 & NASA AST300) • NASA • Texts',
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'PARABOLA',
                applicationVersion: appVersionLabel,
                applicationLegalese:
                    'Apache-2.0 • Laminar One (Rust + JPL DE441 & NASA AST300) • GeoNames CC BY 4.0 • NASA Imagery (public domain; Jupiter image CC BY Kevin M. Gill) • Pre-1929 Public Domain Classical Texts',
              ),
            ),
          ],
        ),
        // App Store Guideline 1.4.1-style note, shown in every edition.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            _l.shellAboutAstrologyNote,
            key: const Key('settings_astrology_note'),
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.35),
          ),
        ),
      ],
    );
  }

  Widget _heroShell({required Widget child}) {
    final radius = BorderRadius.circular(AppRadius.card);
    const heroKey = Key('dashboard_current_chart_hero');
    if (AppTheme.isLiquidGlass) {
      return LiquidGlassSurface(
        key: heroKey,
        borderRadius: radius,
        blurSigma: 16,
        refraction: 12,
        band: 16,
        specular: 0.45,
        tint: AppTheme.surfaceHighlight,
        tintAmount: 0.26,
        animateSheen: true,
        shadow: AppTheme.shadowRaised,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: child,
        ),
      );
    }
    return Container(
      key: heroKey,
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        gradient: AppTheme.heroGradient,
        borderRadius: radius,
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.22)),
        boxShadow: AppTheme.shadowRaised,
      ),
      child: child,
    );
  }

  Widget _buildCurrentSkyBanner() {
    final analysis = _skyData?['analysis'] as Map<String, dynamic>?;
    final lunCtx = _skyData?['lunationContext'] as Map<String, dynamic>?;
    final rawPlanets = (analysis?['planets'] as List?) ?? const [];
    final isVoc = lunCtx?['isMoonVoidOfCourse'] as bool? ?? false;
    final phaseName = lunCtx?['moonPhaseName'] as String? ?? '';
    final jdNow = (_skyData?['jdUt'] as num?)?.toDouble();
    final currentLoc = UserLocationService.instance.currentLocation;

    final enrichedPlanets = rawPlanets
        .whereType<Map>()
        .map((raw) {
          final p = raw.cast<String, dynamic>();
          final name = (p['name'] as String?) ?? '?';
          return <String, dynamic>{
            ...p,
            'glyph': (p['glyph'] as String?) ?? bodyGlyph(name),
          };
        })
        .toList();
    final cusps = ((analysis?['cusps'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toDouble())
        .toList();
    final asc = (analysis?['asc'] as num?)?.toDouble() ?? 0.0;
    final mc = (analysis?['mc'] as num?)?.toDouble() ?? 270.0;
    final chartDefs = AppThemeController.instance.defaultChartSettings;

    // The seven classic bodies only: the same seven in the wheel and the chips.
    final topBodies = enrichedPlanets
        .where((p) => const {
              'Sun',
              'Moon',
              'Mercury',
              'Venus',
              'Mars',
              'Jupiter',
              'Saturn',
            }.contains(p['name']))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Primary Hero: Current Sky Chart ───────────────────────────────
        _heroShell(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(PIcons.track_changes, color: AppTheme.secondary, size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l10nOf(context).dashLiveSkyBannerTitle.toUpperCase(),
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                          ),
                        ),
                        if (phaseName.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.surface,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Text(
                                isVoc ? '$phaseName • VoC' : phaseName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isVoc ? AppTheme.error : AppTheme.textMuted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: AppDensity.compact,
                    icon: Icon(PIcons.refresh, size: 16, color: AppTheme.textMuted),
                    tooltip: _l.shellRefreshSky,
                    onPressed: _loadCurrentSky,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 560;
                  final wheelDim = wide ? 210.0 : 144.0;
                  final wheel = Semantics(
                        button: true,
                        label: _l.shellOpenLiveSkyWheel,
                        child: InkWell(
                          key: const Key('dashboard_live_sky_wheel_preview'),
                          onTap: _openLiveSkyChart,
                          borderRadius: BorderRadius.circular(wheelDim / 2),
                          child: Container(
                            width: wheelDim,
                            height: wheelDim,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppTheme.surface.withValues(alpha: 0.72),
                              border: Border.all(
                                color: AppTheme.primary.withValues(alpha: 0.35),
                              ),
                            ),
                            child: topBodies.isNotEmpty
                                ? ClipOval(
                                    child: CustomPaint(
                                      size: Size(wheelDim, wheelDim),
                                      painter: ChartWheelPainter(
                                        topBodies,
                                        cusps,
                                        ascOverride: cusps.length > 1 ? asc : 0.0,
                                        mcOverride: cusps.length > 1 ? mc : 270.0,
                                        drawInnerPlanetGlyphs: true,
                                        showAspects: false,
                                        showLots: false,
                                        showDegreeIndicators: false,
                                        wheelOrientation:
                                            chartDefs.wheelOrientation,
                                        wheelRotationOffsetDeg:
                                            chartDefs.wheelRotationOffsetDeg,
                                        clockwise:
                                            chartDefs.wheelDirection == 'clockwise',
                                        zodiacRingStyle: chartDefs.zodiacRingStyle,
                                      ),
                                    ),
                                  )
                                : Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          PIcons.donut_large_rounded,
                                          size: 36,
                                          color: AppTheme.secondary,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _l.chartNowButton,
                                          style: TextStyle(
                                            color: AppTheme.textMuted,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.0,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      );
                  final place = Text(
                              jdNow != null
                                  ? '${currentLoc.locationName} • ${formatJdLocal(jdNow)}'
                                  : _l.shellLiveTransitMoment(currentLoc.locationName),
                              key: const Key('dashboard_current_sky_location'),
                              maxLines: wide ? 1 : 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            );
                  final positions = _skyLoading
                            ?
                              // Static placeholder: an indeterminate
                              // progress bar keeps frames scheduled until the
                              // sky isolate returns, which never settles under
                              // `pumpAndSettle` in widget tests (see
                              // `SkeletonBox`).
                              const SkeletonBox(
                                width: double.infinity,
                                height: 2,
                                radius: BorderRadius.all(
                                  Radius.circular(1),
                                ),
                              )
                            : _skyError != null ?
                              Text(
                                _skyError!,
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 11.5,
                                ),
                              )
                            : topBodies.isNotEmpty ?
                              Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: topBodies.map((p) {
                                  final name = p['name'] as String;
                                  final deg = (p['deg'] as num).toInt();
                                  final min = (p['min'] as num).toInt();
                                  final signIdx =
                                      (p['signIndex'] as num).toInt().clamp(0, 11);
                                  final rx =
                                      p['isRetrograde'] == true ? ' ℞' : '';
                                  final spoken =
                                      formatSpokenPlanet(p, includeClock: false);
                                  return Semantics(
                                    label: spoken,
                                    excludeSemantics: true,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: AppTheme.surface
                                            .withValues(alpha: 0.78),
                                        borderRadius: BorderRadius.circular(8),
                                        border:
                                            Border.all(color: AppTheme.border),
                                      ),
                                      child: Text(
                                        '${bodyGlyph(name)} $deg°${min.toString().padLeft(2, '0')}\' ${kSignShortNames[signIdx]}$rx',
                                        style: TextStyle(
                                          color: AppTheme.text,
                                          fontSize: 11,
                                          fontFamily: 'AstroSymbols',
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              )
                            :
                              Text(
                                _l.shellInspectTransitsHint,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 11.5,
                                ),
                              );
                  final open = SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const Key('dashboard_live_sky_btn'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.primary,
                                  foregroundColor: AppTheme.onPrimary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _openLiveSkyChart,
                                icon: const Icon(PIcons.track_changes, size: 16),
                                label: Text(
                                  AppThemeController.instance.activeLanguageCode == 'en'
                                      ? 'LIVE SKY CHART'
                                      : l10nOf(context).dashOpenLiveSkyButton.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                              ),
                            );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          wheel,
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                place,
                                if (wide) ...[
                                  const SizedBox(height: 6),
                                  positions,
                                ],
                                const SizedBox(height: 10),
                                open,
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!wide) ...[const SizedBox(height: 10), positions],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // ── Subordinate Companion (~60% weight): Live Planetarium ─────────
        Container(
          key: const Key('dashboard_planetarium_card'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppTheme.border.withValues(alpha: 0.8),
            ),
          ),
          child: Row(
            children: [
              Icon(
                PIcons.auto_awesome_rounded,
                color: AppTheme.secondary.withValues(alpha: 0.85),
                size: 15,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _l.shellPlanetariumCardHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const Key('dashboard_planetarium_btn'),
                style: OutlinedButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  foregroundColor: AppTheme.secondary,
                  backgroundColor: Colors.transparent,
                  side: BorderSide(
                    color: AppTheme.secondary.withValues(alpha: 0.38),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                onPressed: _openPlanetariumNow,
                child: Text(
                  _l.shellPlanetariumButton,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        // The Stargazing lens, once switched on, puts tonight's sky one tap from the chart.
        if (AppThemeController.instance.knowledgeLenses.isLensActive('stargazing')) ...[
          const SizedBox(height: 8),
          Material(
            key: const Key('dashboard_stargazing_card'),
            color: const Color(0xFF10172F),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.pushNamed(context, '/stargazing'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    const ExcludeSemantics(
                      child: Icon(PIcons.nights_stay_rounded, color: Color(0xFFF2C46D), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _l.stargazeLensHint,
                        style: const TextStyle(color: Color(0xFFEDF0FF), fontSize: 13),
                      ),
                    ),
                    const ExcludeSemantics(
                      child: Icon(PIcons.chevron_right_rounded, color: Color(0xFFADB6DB)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildExploreToolsSection() {
    final items = <({
      Key key,
      String title,
      String subtitle,
      IconData icon,
      Color color,
      VoidCallback onTap,
    })>[
      (
        key: const Key('dashboard_knowledgebase_btn'),
        title: _l.navKnowledgebase,
        subtitle: ParabolaFeatureGates.knowledgeLibraryEnabled
            ? _l.shellExploreKbSubBooks
            : _l.shellExploreKbSub,
        icon: PIcons.menu_book_rounded,
        color: AppTheme.gold,
        onTap: () => Navigator.pushNamed(context, '/knowledgebase'),
      ),
      (
        key: const Key('dashboard_library_btn'),
        title: _l.shellExploreLibrary,
        subtitle: _l.shellExploreLibrarySub,
        icon: PIcons.collections_bookmark_rounded,
        color: AppTheme.secondary,
        onTap: () => Navigator.pushNamed(context, '/library'),
      ),
      (
        key: const Key('dashboard_timeline_pill_btn'),
        title: _l.shellExploreTimeScrubber,
        subtitle: _l.shellExploreTimeScrubberSub,
        icon: PIcons.linear_scale_rounded,
        color: AppTheme.primary,
        onTap: () => Navigator.pushNamed(context, '/timeline'),
      ),
      (
        key: const Key('dashboard_aspect_search_btn'),
        title: _l.shellExploreAspectSearch,
        subtitle: _l.shellExploreAspectSearchSub,
        icon: PIcons.saved_search_rounded,
        color: AppTheme.secondary,
        onTap: () => Navigator.pushNamed(context, '/pattern_search'),
      ),
      (
        key: const Key('dashboard_backup_pill_btn'),
        title: _l.shellTabBackupSync,
        subtitle: _l.shellExploreBackupSub,
        icon: PIcons.cloud_done_rounded,
        color: AppTheme.success,
        onTap: () => Navigator.pushNamed(context, '/backup').then((_) {
          if (mounted) _loadCases();
        }),
      ),
      (
        key: const Key('dashboard_appearance_pill_btn'),
        title: _l.shellTabAppearance,
        subtitle: _l.shellExploreAppearanceSub,
        icon: PIcons.tune_rounded,
        color: AppTheme.warning,
        onTap: () => Navigator.pushNamed(context, '/appearance'),
      ),
      (
        key: const Key('dashboard_mass_import_btn'),
        title: _l.shellTabMassImport,
        subtitle: _l.shellExploreMassImportSub,
        icon: PIcons.auto_awesome_rounded,
        color: AppTheme.primary,
        onTap: () => Navigator.pushNamed(context, '/mass_import').then((_) {
          if (mounted) _loadCases();
        }),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            _l.shellExploreHeader,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900
                ? 6
                : (constraints.maxWidth >= 560 ? 3 : 2);
            final rowCount = (items.length + cols - 1) ~/ cols;
            return Column(
              children: List.generate(rowCount, (r) {
                return Padding(
                  padding: EdgeInsets.only(bottom: r + 1 < rowCount ? 8 : 0),
                  child: Row(
                    children: List.generate(cols, (c) {
                      final idx = r * cols + c;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: c + 1 < cols ? 8 : 0),
                          child: idx < items.length
                              ? _buildIosExploreTile(items[idx])
                              : const SizedBox.shrink(),
                        ),
                      );
                    }),
                  ),
                );
              }),
            );
          },
        ),
      ],
    );
  }

  Widget _buildIosExploreTile(
    ({
      Key key,
      String title,
      String subtitle,
      IconData icon,
      Color color,
      VoidCallback onTap,
    }) item,
  ) {
    return Semantics(button: true, child: Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: item.key,
        borderRadius: BorderRadius.circular(14),
        onTap: item.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(item.icon, size: 16, color: item.color),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                PIcons.chevron_right_rounded,
                size: 16,
                color: AppTheme.textMuted,
              ),
            ],
          ),
        ),
      ),
    ));
  }

  Widget _buildSearchAndFilters() {
    return Column(
      children: [
        ListenableBuilder(listenable: SuggestionService.instance, builder: (_, __) => TextField(
          focusNode: _searchFocus,
          onChanged: (v) => setState(() => _searchQuery = v),
          style: TextStyle(color: AppTheme.text, fontSize: 14),
          decoration: InputDecoration(
            hintText: suggestionHint(_l, SuggestionService.instance.current) ??
                _l.shellSearchCasesHint,
            hintStyle: TextStyle(color: AppTheme.textMuted, fontSize: 13),
            suffixIcon: SuggestionService.instance.current == null
                ? null
                : const SuggestionHintButton(),
            prefixIcon: Icon(PIcons.search, color: AppTheme.textMuted, size: 18),
            filled: true,
            fillColor: AppTheme.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.primary),
            ),
          ),
        )),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip('all', _l.shellFilterAll(_cases.length)),
                const SizedBox(width: 8),
                _filterChip(
                  'natal',
                  _l.shellFilterNatal(_cases.where((c) => c['type'] == 'natal').length),
                ),
                const SizedBox(width: 8),
                _filterChip(
                  'event',
                  _l.shellFilterEvent(_cases.where((c) => c['type'] == 'event').length),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String value, String label) {
    final selected = _typeFilter == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : AppTheme.textMuted,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      selected: selected,
      selectedColor: AppTheme.primary,
      backgroundColor: AppTheme.surface,
      side: BorderSide(color: selected ? AppTheme.primary : AppTheme.border),
      onSelected: (_) => setState(() => _typeFilter = value),
    );
  }

  Widget _buildCaseCard(Map<String, dynamic> c) {
    final type = (c['category'] as String? ?? c['type'] as String? ?? 'natal')
        .toUpperCase();
    final isEvent = type == 'EVENT' || type == 'MUNDANE';
    final isPersonLike = isPersonLikeCategory(c['category'] as String?);
    final isLocked = c['isLocked'] == true || c['isEncrypted'] == true;
    final chartCount = (c['chartCount'] as num?)?.toInt() ?? 1;
    final noteCount = (c['noteCount'] as num?)?.toInt() ?? 0;
    final zrCount = (c['zrCount'] as num?)?.toInt() ?? 0;
    final mediaCount = (c['mediaCount'] as num?)?.toInt() ?? 0;
    final hasPrimary = c['primaryChart'] != null || c['chartData'] != null;
    final hasPhoto =
        ChartPhotoRef.of(c['primaryChart'] as Map?) != null;
    final showPortrait = !isLocked && (isPersonLike || hasPhoto);

    final label = c['label'] as String? ?? '';
    final rawDate = c['date'] as String? ?? '';
    final parsedDate = DateTime.tryParse(rawDate);
    final dateText = (parsedDate != null &&
            parsedDate.year >= 1 &&
            c['datePrecision'] == 'exact_date')
        ? formatCivilDate(parsedDate, context: context, weekday: false)
        : rawDate;
    final placeText = c['location'] as String? ?? '';
    final subtitleParts = <String>[
      if (dateText.isNotEmpty) dateText,
      if (placeText.isNotEmpty) placeText,
    ];
    final subtitle = subtitleParts.join(' · ');

    final counts = <String>[
      _l.shellChartCount(chartCount),
      if (noteCount > 0) _l.shellNoteCount(noteCount),
      if (zrCount > 0) _l.shellZrCount(zrCount),
      if (mediaCount > 0) _l.shellMediaCount(mediaCount),
    ].join(' · ');

    final radius = BorderRadius.circular(AppRadius.card);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppTheme.shadowSoft,
        ),
        child: Material(
          color: AppTheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: AppTheme.cardBorderSide,
          ),
          child: InkWell(
            onTap: () => _openCaseWorkspace(c),
            borderRadius: radius,
            child: Ink(
              decoration: BoxDecoration(
                gradient: AppTheme.cardGradient,
                borderRadius: radius,
              ),
              child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 80, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showPortrait) ...[
                        ChartAvatar(
                          key: Key('dashboard_case_avatar_${c['id']}'),
                          caseId: c['id'] as String?,
                          chart: c['primaryChart'] as Map<String, dynamic>?,
                          size: 48,
                          excludeSemantics: true,
                          fallback: Container(
                            width: 48,
                            height: 48,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: (isEvent
                                      ? AppTheme.secondary
                                      : AppTheme.primary)
                                  .withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              nameInitials(label),
                              style: TextStyle(
                                color: isEvent
                                    ? AppTheme.secondary
                                    : AppTheme.primaryText,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (!isPersonLike) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (isEvent
                                              ? AppTheme.secondary
                                              : AppTheme.primary)
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      type,
                                      style: TextStyle(
                                        color: isEvent
                                            ? AppTheme.secondary
                                            : AppTheme.primaryText,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                if (c['subjectDesignation'] == 'client') ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppTheme.gold
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      _l.shellClientBadge,
                                      style: TextStyle(
                                        color: AppTheme.gold,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                if (isLocked) ...[
                                  Icon(
                                    c['isLocked'] == true
                                        ? PIcons.lock_rounded
                                        : PIcons.lock_open_rounded,
                                    size: 14,
                                    color: c['isLocked'] == true
                                        ? AppTheme.warning
                                        : AppTheme.success,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                              ],
                            ),
                            if (!isPersonLike ||
                                c['subjectDesignation'] == 'client' ||
                                isLocked)
                              const SizedBox(height: 6),
                            Text(
                              label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isLocked
                                  ? _l.shellLockedCaseHint
                                  : subtitle,
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              counts,
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasPrimary)
                        IconButton(
                          tooltip: _l.shellOpenPrimaryChart,
                          icon: Icon(PIcons.donut_large_rounded,
                              color: AppTheme.secondary, size: 19),
                          onPressed: () => _openPrimaryChartDirect(c),
                        ),
                      PopupMenuButton<String>(
                        icon: Icon(PIcons.more_vert,
                            color: AppTheme.textMuted),
                        color: AppTheme.surface,
                        onSelected: (value) {
                          if (value == 'workspace') {
                            _openCaseWorkspace(c);
                          } else if (value == 'open_tab') {
                            WorkspaceTabManager.instance.openTab(
                              route: '/case_workspace',
                              kind: 'case',
                              title: (c['label'] as String?) ?? 'Case',
                              args: {'caseId': c['id']},
                            );
                          } else if (value == 'new_window') {
                            ParabolaPlatformService.instance
                                .openNewDesktopWindow(
                              route: '/case_workspace',
                              title: (c['label'] as String?) ?? 'Case',
                              caseId: c['id'] as String?,
                              args: {'caseId': c['id']},
                            );
                          } else if (value == 'add_chart') {
                            _addChartToExistingCase(c);
                          } else if (value == 'share_qr') {
                            final pc = c['primaryChart'] as Map<String, dynamic>?;
                            final cd = c['chartData'] as Map<String, dynamic>?;
                            showQrShareSheet(
                              context,
                              caseId: c['id'] as String?,
                              fallbackTitle: c['label'] as String? ?? 'Case',
                              stickerContext: (pc != null || cd != null)
                                  ? {
                                      ...?cd,
                                      ...?pc,
                                      'title': pc?['label'] ?? c['label'] ?? 'Case',
                                      'hasLocation': pc?['locationKnown'] ??
                                          c['hasLocation'] ??
                                          true,
                                    }
                                  : null,
                            );
                          } else if (value == 'edit') {
                            _editCase(c);
                          } else if (value == 'delete') {
                            _confirmDeleteCase(c);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                              value: 'workspace',
                              child: Text(_l.shellOpenCaseWorkspace)),
                          if (AppThemeController.instance.multiTabEnabled)
                            PopupMenuItem(
                              key: Key('case_card_open_tab_${c['id']}'),
                              value: 'open_tab',
                              child: Text(_l.shellOpenInBrowserTab),
                            ),
                          if (ParabolaPlatformService
                                  .instance.supportsMultiWindow &&
                              AppThemeController.instance.multiWindowEnabled)
                            PopupMenuItem(
                              key: Key('case_card_new_window_${c['id']}'),
                              value: 'new_window',
                              child: Text(_l.shellOpenInNewWindow),
                            ),
                          PopupMenuItem(
                              value: 'add_chart',
                              child: Text(_l.shellAddChartToCase)),
                          if (AppThemeController.instance
                              .workspacePreferences.showShareIcon)
                            PopupMenuItem(
                                value: 'share_qr',
                                child: Text(_l.shellShareViaQr)),
                          PopupMenuItem(
                              value: 'edit', child: Text(_l.shellEditLegacyEntry)),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(_l.actionDelete,
                                style: TextStyle(color: AppTheme.error)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }

}

// ─── Developer Diagnostics, Intent Console & PowerGlove Studio Screen ─────────

/// Opens the developer-only Aphelion Developer Console (`Intent Bus & Debug`
/// + `PARABOLA PowerGlove Studio`), gated behind Developer Options.
Future<void> showSystemDiagnosticsSheet(
  BuildContext context, {
  int initialTab = 0,
  String? initialScript,
  String? caseId,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => AphelionConsoleScreen(
        initialTab: initialTab,
        initialScript: initialScript,
        targetCaseId: caseId,
      ),
    ),
  );
}
